import XCTest

/// UI テストで起動するアプリ。**`XCUIApplication()` を直に作らず、`XCUIApplication.jp()` を使う。**
///
/// 🔴 **ログを標準エラーに写さない**（`OS_ACTIVITY_DT_MODE=NO`）。iOS 27.2 のシミュレーターでは、XCTest が
/// アプリの中で画面を読むたびに大量の記録を書く（run 1594 で、DM の試験の途中までに 105331 行・13265533 バイト。
/// ほとんどが `Got attributes…` `Fetching AX attributes…`）。これが標準エラーへ写され、読む人のいない書き出しが
/// 詰まると、書いたスレッドが止まる。run 1592 では、画面の問い合わせを処理するアプリの中のスレッドが
/// `_os_log_impl_mirror_to_stderr` → `writev` → `spec_write` → `lck_mtx_sleep` で止まり、同じ確かめが1回 31秒かかって
/// 3回とも返らず、DM の試験が 5分の上限を超えた（アプリの主スレッドは待っているだけ）。
/// 写しを止めた run 1596 では、同じ確かめが約 1.5秒で返り、DM の2本とも通った
extension XCUIApplication {
    static func jp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["OS_ACTIVITY_DT_MODE"] = "NO"
        // システムの通知の窓口に触らせない（`PendingNotificationRemoval.disabled`）。iOS 27.2 のシミュレーターで窓口の
        // 最初の呼び出しが 44〜120秒戻らず、DM の試験のあとでアプリを終わらせる操作が 71〜216秒戻らない回があった。UI
        // テストは通知の許可を出さないので、確かめる画面は変わらない
        app.launchArguments += ["-JPNoSystemNotifications", "YES"]
        // 効果音を鳴らさない（`SoundEffects.muteArgument`・カプセルが開く音など）。試験の間に Mac のスピーカーから
        // 鳴らさない
        app.launchArguments += ["-JPNoSounds", "YES"]
        // ホームは今までの一覧で開く（`PreviewSession.homeSide`・2026-12-16 頁31。発見フィードの試験は `feed` に替える）
        app.launchArguments += ["-JPHomeSide", "list"]
        // 「留守の間に」の札を出さない（`AwayDigestGate`）。上の見出しや切り替えを押す試験をふさがない
        app.launchArguments += ["-JPNoAwayDigest", "YES"]
        // 「下見」の地図を自動で回さない（`SpotLook.stillArgument`）。動き続ける画面は、落ち着くのを待つ試験が進まない
        app.launchArguments += ["-JPNoSpotLookSpin", "YES"]
        // 投稿の「写真を押すと編集できます」の案内（端末に1回だけ・`UploadEditHintMemory`）は出したことにする。出る回と
        // 出ない回で投稿の欄の高さが 58pt 違い、どの試験が先に流れたかで絵と押す所が変わる。案内そのものは
        // `CriticalFlowTests.testUploadEditHintDoesNotMoveFieldsByItself` が出して見る
        app.launchArguments += ["-\(uploadEditHintKey)", "YES"]
        // 自分の試験で起動したアプリは自分の試験の終わりに閉じる（次の試験の launch に閉じる仕事を残さない）
        JPUITestCase.running?.closeAtEnd(app)
        return app
    }

    /// 写真とプロフィールを本番から読む、日本語の端末としての起動。ログインはしていない。
    ///
    /// Debug は staging の設定で、staging には写真も見本の利用者もいないので、読む先だけ本番に向ける。鍵を持たないので、
    /// 叩けるのは公開の GET だけ（書き込む口は 401 で断られる）。`userApi: false` は利用者の口を staging のままにする。
    /// 言葉を日本語にするのは、CI のシミュレータが英語で「戻る」などの OS の字まで英語になるため
    static func jpSite(userApi: Bool = true) -> XCUIApplication {
        let app = jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        if userApi {
            app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        }
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        return app
    }

    /// `jpSite` に、鍵を持たないログイン（Debug のみ・`AuthStore.restore()`）を足した起動。トークンは作らないので、
    /// 鍵の要る口は 401 になり、画面はその「取れなかった」側を出す（嘘の中身は出ない）。
    /// 🔴 初期ユーザー章の贈り物（`FoundingGiftGate`）は必ず一緒に止める。止めないと、新しいシミュレータの最初の
    /// 3回の起動で全画面が被さり、タブも押せなくなる
    static func jpPreview(userApi: Bool = true) -> XCUIApplication {
        let app = jpSite(userApi: userApi)
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        return app
    }

    /// 絵を撮るときに「この人」として見る利用者。公開 API が誰にでも返す `userId` で、資格情報ではない。
    /// この人の公開写真が並ぶので、マイページが空の枠ではなく実物で撮れる
    static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"

    /// 投稿の編集の案内を出した覚え（`UploadEditHintMemory.key` と同じ。UI テストはアプリの型を読めない）
    static let uploadEditHintKey = "journey-photo-upload-edit-hint-shown"
}
