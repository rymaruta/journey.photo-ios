import XCTest
import CoreLocation

/// **利用者の大事な流れを、画面を押して確かめる**（2026-10-22）。
///
/// `ScreenshotTests` は「出なければ撮らずに抜ける」決まりで、押した結果が画面に出たかは見ていない。
/// ここは逆に、**押せない・結果が出ないなら必ず落とす**:
///
///   1. 投稿: 写真を選ぶ → 題・撮影地 → 投稿 → マイページに並ぶ
///   2. いいね・保存: 押して数と印が変わる → もう一度で戻る
///   3. コメント: 書いて送る → 一覧に出る（送れなかった知らせは `PhotoDetailViewModel` の単体テストが見る）
///   4. ログアウト → ログイン（見本の認証）→ マイページに戻れる
///
/// 2026-10-22 判断: **書き込みは端末の中だけ**（`-JPPreviewLocalBackend`・`PreviewBackend`）。CI は資格情報を
/// 持たないので staging の試験用の利用者でも入れず、持たせるには Actions の秘密に触る。鍵の要る口だけを端末の中で答え、
/// 画面・ViewModel・Service・`APIClient` は本物の道を通る。**サーバー（staging・本番）には何も書かない**——読むのは
/// 公開の一覧・いいね数だけ（`ScreenshotTests` と同じ本番の公開の口）。後片付けも要らない（アプリを終えると消える）。
///
/// 手順は `ScreenshotTests` の private の道具と似ているが、あちらは「出なければ抜ける」、こちらは「出なければ落とす」で
/// 決まりが逆なので使い回さない
final class CriticalFlowTests: JPUITestCase {

    /// 見本の利用者（`ScreenshotTests.previewUserId` と同じ・公開 API が誰にでも返している値で資格情報ではない）
    private static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"
    /// 見本の認証で通るメールアドレスとパスワード（`PreviewBackend.email`・`password`。端末の中だけ）
    private static let previewEmail = "preview@journey-photo.test"
    private static let previewPassword = "Preview-1234"
    /// 投稿のあとのカードを閉じた回数の鍵（`PostedCardHabit.defaultsKey` と同じ・UI テストはアプリの型を読めない）
    static let postedCardHabitKey = "postedCard.closedWithoutSharing"

    override func setUp() {
        continueAfterFailure = false
    }

    /// 見本の利用者・見本の通信で起動し、同意を済ませてタブまで出す
    private func launch(_ extra: [String] = [], environment: [String: String] = [:]) -> XCUIApplication {
        let app = configuredApp(["-legal.consent.version", "0"] + extra)
        for (key, value) in environment { app.launchEnvironment[key] = value }
        let launched = Date()
        app.launch()
        attachPerfProbeOnFailure(app)
        // 規約の同意は 60 秒まで待ち、同意の画面が消えるまで 3 回まで押し直す（`ScreenshotTests.agreeToTerms` と同じ考え方・
        // 2026-10-22: Mac で起動から同意の画面まで 20 秒を超える回があり、30 秒で切ると別の所で落ちた・run 686・689）
        let agree = app.buttons["legal.agree"]
        XCTAssertTrue(agree.waitForExistence(timeout: 60),
                      "起動から \(Int(Date().timeIntervalSince(launched))) 秒たっても同意の画面が出ない（落ちている可能性）")
        var taps = 0
        while agree.exists, taps < 3 {
            if agree.isHittable { agree.tap() } else { agree.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            taps += 1
            let gone = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: agree)], timeout: 5)
            if gone == .completed { break }
        }
        XCTAssertFalse(agree.exists, "規約の同意を押しても同意の画面が消えない（押した回数 \(taps)）")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20), "タブが出ない")
        return app
    }

    /// 見本の利用者・見本の通信・動きの記録を付けたアプリ（起動はまだ）
    private func configuredApp(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        // 公開のいいね数を読む口（読むだけ。書く口は `PreviewBackend` が端末の中で答える）
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES"]
        // 投稿のあとの共有カードを、閉じた回数に関係なく毎回出す（`PostedCardHabit`）。引数の値は起動の間ずっと
        // 端末に覚えた回数より先に読まれる——同じ模擬機で投稿を3回するとカードが出ず知らせだけになる道をふさぐ
        app.launchArguments += ["-\(Self.postedCardHabitKey)", "0"]
        app.launchArguments += extra
        // 起動直後の動きの記録（失敗したら終わりにログと添付へ残す・札 #435・`PerfProbeSupport`）
        enablePerfProbe(app)
        return app
    }

    private func tab(_ app: XCUIApplication, _ index: Int) {
        let button = app.tabBars.firstMatch.buttons.element(boundBy: index)
        XCTAssertTrue(button.waitForExistence(timeout: 10), "タブ \(index) が無い")
        button.tap()
    }

    /// `element` が押せるまで、勢いの付かない短い引きで送る（上限あり）。押せなければ落とす
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, _ what: String, pushes: Int = 8) {
        var n = 0
        while !(element.exists && element.isHittable), n < pushes {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            from.press(forDuration: 0.05, thenDragTo: to)
            waitUntilStill(element, timeout: 1, stablePolls: 2, hittable: true)
            n += 1
        }
        XCTAssertTrue(element.exists && element.isHittable, "\(what) まで送っても押せない")
    }

    /// 欄を押し、**その欄に**キーボードの焦点が来てから打つ。来なければ押し直す（最長 `timeout` 秒）。
    ///
    /// 2026-10-22 判断: PR の検証で、題を打った直後に撮影地の欄を押しても焦点が移らず、
    /// `typeText` が「Neither element nor any descendant has keyboard focus」で落ちた
    /// （鍵盤が出てくる途中で画面がずれ、押した所が欄から外れる）。2つ目の欄では
    /// 「鍵盤が出ている」は焦点の手がかりにならないので、欄そのものの `hasKeyboardFocus` を見る。
    /// 非公開の属性なので**在るときだけ**読む（無い名前を KVC で読むと ObjC の例外で落ちる・
    /// `ScreenshotTests.waitForKeyboardFocus` と同じ扱い）。読めない環境では今までどおり押してすぐ打つ
    private func enter(_ text: String, into field: XCUIElement, _ what: String, timeout: TimeInterval = 8) {
        let readable = field.responds(to: NSSelectorFromString("hasKeyboardFocus"))
        func focused() -> Bool { (field.value(forKey: "hasKeyboardFocus") as? Bool) == true }
        field.tap()
        if readable {
            let deadline = Date().addingTimeInterval(timeout)
            while !focused(), Date() < deadline {
                Thread.sleep(forTimeInterval: 0.5)
                if !focused(), field.isHittable { field.tap() }
            }
            XCTAssertTrue(focused(), "\(what) を押しても焦点が来ない")
        }
        field.typeText(text)
    }

    /// ホームの1枚目の写真を開く
    private func openFirstFeedPhoto(_ app: XCUIApplication) {
        tab(app, 0)
        let photo = app.buttons["feed.photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30), "ホームに写真が出ない")
        reveal(photo, in: app, "ホームの1枚目")
        photo.tap()
        XCTAssertTrue(app.buttons["photo.like"].firstMatch.waitForExistence(timeout: 15), "写真の詳細が開かない")
    }

    // MARK: - グループの DM（2026-11-20・札 #582）

    /// グループの DM: 新しいメッセージで2人選ぶ →「グループで話す」→ 空の会話の候補を押すと欄に入る → 送る →
    /// 詳しい画面で人を足す → 4人になる → 抜ける → 受信箱に戻る。見本の通信（`-JPPreviewGroups`・`PreviewBackend.groupReply`）。
    /// **どこかが出ない・押せないなら落とす**
    func testGroupCreateSendAddLeave() {
        let app = launch(["-JPPreviewDM", "YES", "-JPPreviewGroups", "YES"])
        let bubble = app.buttons["header.messages"].firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 20), "見出しの吹き出しが無い")
        bubble.tap()
        XCTAssertTrue(app.descendants(matching: .any)["dm.inbox"].firstMatch.waitForExistence(timeout: 15), "受信箱が出ない")
        // グループの一覧が読めると、受信箱にグループの行が出る（入口を出してよい合図）
        XCTAssertTrue(app.buttons["dm.group"].firstMatch.waitForExistence(timeout: 15), "受信箱にグループが出ない")

        // 新しいメッセージ → 2人選ぶ →「グループで話す」
        let open = app.buttons["dm.new.open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let people = app.buttons.matching(identifier: "dm.new.person")
        XCTAssertTrue(people.firstMatch.waitForExistence(timeout: 15), "新しいメッセージの一覧が出ない")
        XCTAssertGreaterThanOrEqual(people.count, 2, "選べる人が2人いない")
        people.element(boundBy: 0).tap()
        let go = app.buttons["group.pick.go"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 5), "主ボタンが出ない")
        XCTAssertTrue(waitForPredicate(go, "label == %@", ["メッセージを送る"], timeout: 5), "1人で「メッセージを送る」にならない: \(go.label)")
        people.element(boundBy: 1).tap()
        XCTAssertTrue(waitForPredicate(go, "label == %@", ["グループで話す"], timeout: 5), "2人で「グループで話す」にならない: \(go.label)")
        go.tap()

        // 作った直後の空の会話: 候補を押すと欄に入るだけ → 送る
        let conversation = app.descendants(matching: .any)["group.conversation"].firstMatch
        XCTAssertTrue(conversation.waitForExistence(timeout: 20), "グループの会話が開かない")
        let starter = app.buttons["group.starter"].firstMatch
        XCTAssertTrue(starter.waitForExistence(timeout: 10), "空の会話に一言の候補が出ない")
        let probe = app.descendants(matching: .any)["group.probe"].firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: 5))
        let before = (probe.value as? String) ?? ""
        starter.tap()
        let field = app.descendants(matching: .any)["dm.field"].firstMatch
        XCTAssertTrue(waitForPredicate(field, "value CONTAINS %@", ["どこ行く"], timeout: 5), "候補を押しても欄に入らない: \(String(describing: field.value))")
        XCTAssertEqual((probe.value as? String) ?? "", before, "候補を押しただけで送った・読み直した")
        let send = app.buttons["dm.send"].firstMatch
        XCTAssertTrue(waitForPredicate(send, "isEnabled == true", timeout: 5), "送るが押せない")
        send.tap()
        XCTAssertTrue(waitForPredicate(probe, "value CONTAINS %@", ["sends=1"], timeout: 10), "送っていない: \(String(describing: probe.value))")
        XCTAssertTrue(waitForPredicate(probe, "value CONTAINS %@", ["count=2"], timeout: 10), "送った1通が会話に出ない: \(String(describing: probe.value))")
        XCTAssertFalse(app.buttons["dm.retry"].firstMatch.exists, "送れなかった")

        // 詳しい画面 → 人を足す → 4人
        let info = app.buttons["group.info"].firstMatch
        XCTAssertTrue(info.waitForExistence(timeout: 5), "詳しい画面の入口が無い")
        info.tap()
        XCTAssertTrue(app.descendants(matching: .any)["group.detail"].firstMatch.waitForExistence(timeout: 10), "詳しい画面が開かない")
        let members = app.descendants(matching: .any).matching(identifier: "group.member")
        XCTAssertTrue(waitForPredicate(members.firstMatch, "exists == true", timeout: 10))
        XCTAssertEqual(members.count, 3, "作ったグループが3人でない")
        let add = app.buttons["group.add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "人を足すが無い")
        add.tap()
        XCTAssertTrue(people.firstMatch.waitForExistence(timeout: 15), "人を足す一覧が出ない")
        people.element(boundBy: 0).tap()
        XCTAssertTrue(waitForPredicate(go, "label == %@", ["1人を足す"], timeout: 5), "「1人を足す」にならない: \(go.label)")
        go.tap()
        XCTAssertTrue(waitForPredicate(members.element(boundBy: 3), "exists == true", timeout: 15), "足した人が詳しい画面に出ない（\(members.count)人）")

        // 抜ける（確かめを出す）→ 受信箱に戻る
        let leave = app.buttons["group.leave"].firstMatch
        reveal(leave, in: app, "グループを抜ける")
        leave.tap()
        let confirm = app.alerts.buttons["抜ける"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "抜ける確かめが出ない")
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any)["dm.inbox"].firstMatch.waitForExistence(timeout: 15), "抜けたあと受信箱に戻らない")
        XCTAssertTrue(waitForPredicate(conversation, "exists == false", timeout: 10), "抜けたグループの会話が残っている")
    }

    // MARK: - 2. いいね・保存

    /// いいねを押すと♥が灯って数が1増え、もう一度で元に戻る。保存も押すと印が付き、もう一度で外れる
    func testLikeAndSaveToggleAndRevert() {
        let app = launch()
        openFirstFeedPhoto(app)

        let like = app.buttons["photo.like"].firstMatch
        reveal(like, in: app, "いいね")
        // 数の読み込みを待つ（公開の数・読めない写真もある——そのときは印だけ見る）
        waitForPredicate(like, "value != ''", timeout: 10)
        let likedBefore = like.isSelected
        let countBefore = Int(like.value as? String ?? "")
        like.tap()
        XCTAssertTrue(waitForPredicate(like, "selected == %@", [!likedBefore]), "いいねを押しても♥が変わらない")
        if let countBefore {
            let expected = countBefore + (likedBefore ? -1 : 1)
            XCTAssertTrue(waitForPredicate(like, "value == %@", ["\(expected)"]),
                          "いいねの数が \(countBefore) → \(expected) にならない（今は \(String(describing: like.value))）")
        }
        like.tap()
        XCTAssertTrue(waitForPredicate(like, "selected == %@", [likedBefore]), "もう一度押しても♥が戻らない")
        if let countBefore {
            XCTAssertTrue(waitForPredicate(like, "value == %@", ["\(countBefore)"]),
                          "もう一度押しても数が \(countBefore) に戻らない（今は \(String(describing: like.value))）")
        }

        let save = app.buttons["photo.save"].firstMatch
        reveal(save, in: app, "保存")
        let savedBefore = save.isSelected
        save.tap()
        XCTAssertTrue(waitForPredicate(save, "selected == %@", [!savedBefore]), "保存を押しても印が変わらない")
        // 送れなかった回は印が戻る（`toggleSave`）。答えが届いた後も変わったままか
        XCTAssertTrue(holdsFor(seconds: 3) { save.isSelected == !savedBefore }, "保存の印が送ったあとに戻った（送れていない）")
        save.tap()
        XCTAssertTrue(waitForPredicate(save, "selected == %@", [savedBefore]), "もう一度押しても保存の印が戻らない")
        XCTAssertTrue(holdsFor(seconds: 3) { save.isSelected == savedBefore }, "保存を外したあとに印が戻った（送れていない）")
    }

    // MARK: - 3. コメント

    /// コメントを書いて送ると、欄が空になり一覧に出る
    func testCommentPostsAndAppearsInList() {
        let app = launch()
        openFirstFeedPhoto(app)

        // 打つ文は1語（自動の直しが効かない形・英字の鍵盤でも日本語の鍵盤でも同じ字になる）
        let text = "CF\(Int(Date().timeIntervalSince1970) % 1_000_000)"
        let field = app.descendants(matching: .any).matching(identifier: "photo.commentField").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "コメントの欄が無い（ログイン中なのに）")
        enter(text, into: field, "コメントの欄")
        let send = app.buttons["photo.commentSend"].firstMatch
        XCTAssertTrue(waitForPredicate(send, "enabled == true", timeout: 5), "書いたのに送信が押せない")
        send.tap()

        let row = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        var pushes = 0
        while !row.waitForExistence(timeout: 3), pushes < 6 {
            app.swipeUp()
            pushes += 1
        }
        XCTAssertTrue(row.exists, "送ったコメント「\(text)」が一覧に出ない")
        XCTAssertFalse((field.value as? String ?? "").contains(text), "送ったのに欄に文が残っている")
    }

    // MARK: - 1. 投稿

    /// 見本の1枚を選んだ投稿画面で、題と撮影地を打って投稿 → 画面が閉じ、マイページの格子にその題の1枚が並ぶ
    func testPostPhotoAppearsOnMyPage() {
        let app = launch(["-JPPreviewUploadSample", "YES"])
        // 🔴 マイページを**出したまま**「投稿」を押す（2026-10-22 確かめ役の指摘）。投稿はシートで、閉じたとき出ている
        // マイページが上がった写真を先に並べる（`MyPageView` の `postSheetsClosed` → `showPosted`・`justPosted`）。
        // 後から開くと公開の一覧の読み直しの順番次第になり、並ぶ所が決まらない
        tab(app, 4)
        XCTAssertTrue(app.descendants(matching: .any)["mypage.nameLine"].firstMatch.waitForExistence(timeout: 20),
                      "ログイン中のマイページが出ない")
        // 札 #435（2026-11-14）: 起動直後にマイページを押した回の selection の履歴を、通った回も残す（冷えた起動の比べる元）
        notePerfProbe(app, label: "mypageShown")
        tab(app, 2)
        // 2026-11-18（案 B1）: 下の「投稿」で写真の一覧が開き、見本の1枚（`-JPPreviewUploadSample`）はそのまま欄の段に入る
        // （前の選ぶシートの「写真を投稿」を押す手は無くなった）
        let thumb = app.buttons["upload.thumb.0"].firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 20), "見本の1枚が投稿画面に入らない")
        // 2026-11-14（#188）: 「投稿する」は下の帯の主ボタン（板の投稿画面）。キーボードが出る前に、画面の下の方に
        // 幅いっぱい・高さ 44 以上で在るかを見る（右上の字に戻ると落ちる）
        let bottomSubmit = app.buttons["upload.submit"].firstMatch
        XCTAssertTrue(bottomSubmit.waitForExistence(timeout: 5), "下の「投稿する」が無い")
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThan(bottomSubmit.frame.minY, screen.height * 0.8,
                             "「投稿する」が下に無い（frame \(bottomSubmit.frame)・画面 \(screen)）")
        // 2026-11-15（札 #409・案A）: 主ボタンの左に線の副ボタン「プレビュー」。帯の2つで幅いっぱい、主ボタンが広い方
        let preview = app.buttons["upload.preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "下の帯に「プレビュー」が無い")
        let barWidth = max(preview.frame.maxX, bottomSubmit.frame.maxX) - min(preview.frame.minX, bottomSubmit.frame.minX)
        XCTAssertGreaterThan(barWidth, screen.width * 0.8,
                             "下の帯が幅いっぱいでない（投稿 \(bottomSubmit.frame)・プレビュー \(preview.frame)）")
        XCTAssertGreaterThan(bottomSubmit.frame.width, preview.frame.width,
                             "「投稿する」が「プレビュー」より狭い（\(bottomSubmit.frame)・\(preview.frame)）")
        XCTAssertGreaterThanOrEqual(bottomSubmit.frame.height, 44, "「投稿する」の的が 44pt 未満")
        XCTAssertTrue(bottomSubmit.label.contains("投稿する"), "「投稿する」の字が違う（\(bottomSubmit.label)）")

        let title = "JP\(Int(Date().timeIntervalSince1970) % 1_000_000)"
        let titleField = app.textFields["upload.title"].firstMatch
        reveal(titleField, in: app, "題の欄")
        enter(title, into: titleField, "題の欄")
        let place = app.textFields["upload.place"].firstMatch
        reveal(place, in: app, "撮影地の欄")
        enter("Kagawa", into: place, "撮影地の欄")

        let submit = app.buttons["upload.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 5), "「投稿する」が無い")
        XCTAssertTrue(waitForPredicate(submit, "enabled == true", timeout: 15), "題と撮影地を入れても「投稿する」が押せない")
        submit.tap()
        // 2026-11-18（案 B2・owner 採用）: 「投稿する」で画面がすぐ閉じ、裏の係（`PostUploadCenter`）が送る。
        // 上がったら知らせ「投稿しました　カードにする」（共有カードは画面いっぱいに出さない・1.1.83 の決めを置き換えた）
        // run 1465: 知らせの入れ物（`toast`）の label は空で、字は子の StaticText「投稿しました」（要素の木で確かめた）。
        // 字そのものを、押した直後から見る（知らせは6秒で消える）
        // 2026-11-23（札 #710 の案1・7）: 1行目は場所で「行きたい場所に行けました」「〇〇の最初の1枚になりました」に替わる。
        // どれでも「上がった」知らせとして待つ（文が替わっても落ちない）
        let postedText = app.staticTexts.matching(NSPredicate(
            format: "label == %@ OR label == %@ OR label ENDSWITH %@",
            "投稿しました", "行きたい場所に行けました", "の最初の1枚になりました")).firstMatch
        let toastShown = postedText.waitForExistence(timeout: 60)
        print("[postedToast] shown=\(toastShown) uploadOpen=\(thumb.exists) card=\(app.buttons["toast.action"].exists)")
        XCTAssertTrue(toastShown, "裏で送っても「投稿しました」が出ない（上がっていない）")
        XCTAssertTrue(thumb.waitForNonExistence(timeout: 15), "「投稿する」で投稿の画面が閉じない（送り終えるのを待っている）")
        XCTAssertFalse(app.buttons["postedCard.close"].exists, "共有カードを画面いっぱいに出した")

        // 本体が空なら見本の答え手が 400 で断り、投稿画面は閉じない（`PreviewBackend.PreviewTransfer`）——上で落ちる
        let posted = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'mypage.photo' AND label CONTAINS %@", title)).firstMatch
        if !posted.waitForExistence(timeout: 20) {
            // 2026-11-13（PR #589 で4番目に流れて落ちた・最初に流れた回はいつも通る）: 推定で直さず、並ばなかったときの
            // マイページの姿を値で残す——格子の数と先頭の題・位置、下の札、区分の札、名前の行、投稿の画面が残っていないか
            let cells = app.descendants(matching: .any).matching(identifier: "mypage.photo")
            let first = cells.allElementsBoundByIndex.prefix(10).map { "\($0.label)@\(Int($0.frame.minY))" }
            let tabs = app.tabBars.firstMatch.buttons.allElementsBoundByIndex.map { "\($0.label)=\($0.isSelected)" }
            let posts = app.buttons["profile.tab.posts"].firstMatch
            let name = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
            let line = "[postProbe] title=\(title) cells=\(cells.count) first=\(first) tabs=\(tabs)"
                + " postsTab=\(posts.exists ? "\(posts.isSelected)@\(Int(posts.frame.minY))" : "none")"
                + " nameLine=\(name.exists ? "\(name.frame)" : "none")"
                + " postedCard=\(app.buttons["postedCard.close"].exists) uploadOpen=\(app.buttons["upload.submit"].exists)"
            print(line)
            let note = XCTAttachment(string: line)
            note.name = "postProbe"
            note.lifetime = .keepAlways
            add(note)
        }
        XCTAssertTrue(posted.exists, "投稿した「\(title)」がマイページに並ばない")
    }

    /// 2026-11-14（#188・点検「直すべき 1」）: 書きかけ（見本の1枚を選んだ）の投稿画面を下へ払うと、跳ね返るだけでなく
    /// 左上の「キャンセル」と同じ閉じる確認が出る。画面は閉じない（書きかけが消えない）
    func testSwipeDownOnUploadDraftAsksBeforeClosing() {
        let app = launch(["-JPPreviewUploadSample", "YES"])
        // 2026-11-18（案 B1）: 下の「投稿」は画面いっぱいの覆い（払って閉じない）になったので、払って閉じるシートの投稿画面は
        // 今週のお題の「参加する」から開く（`RootView.uploadSheet`・シートのまま）。見本の1枚がそのまま入る
        tab(app, 0)
        let join = app.buttons["参加する"].firstMatch
        XCTAssertTrue(join.waitForExistence(timeout: 20), "ホームに今週のお題の「参加する」が無い")
        join.tap()
        let thumb = app.buttons["upload.thumb.0"].firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 20), "見本の1枚が投稿画面に入らない")
        waitUntilStill(thumb)

        // 上のバー（題「新規投稿」の辺り）から下へ大きく払う
        var log: [String] = []
        defer { attachSwipeLog(log, "uploadDraft") }
        swipeSheetDown(app, log: &log, "書きかけの投稿")
        let bar = app.navigationBars.firstMatch

        let stop = app.buttons["投稿をやめる"].firstMatch
        let asked = stop.waitForExistence(timeout: 5)
        if !asked {
            // 推定で直さないための記録: 払ったあとの姿（画面が残ったか・どの確かめが出たか・バーの位置）
            let line = "[swipeProbe] uploadOpen=\(thumb.exists) sheets=\(app.sheets.count) alerts=\(app.alerts.count)"
                + " buttons=\(app.sheets.firstMatch.buttons.allElementsBoundByIndex.map(\.label))"
                + " bar=\(bar.exists ? "\(bar.frame)" : "none")"
            print(line)
            let note = XCTAttachment(string: line)
            note.name = "swipeProbe"
            note.lifetime = .keepAlways
            add(note)
        }
        XCTAssertTrue(asked, "書きかけの投稿画面を下へ払っても閉じる確認が出ない")
        XCTAssertTrue(app.buttons["下書きに保存"].firstMatch.exists, "閉じる確認が「キャンセル」と違う（下書きに保存が無い）")
        XCTAssertTrue(thumb.exists, "払っただけで書きかけの投稿画面が閉じた")
        // 「書き続ける」で確かめを閉じると、書きかけのまま画面に戻る
        let keep = app.buttons["書き続ける"].firstMatch
        if keep.exists {
            keep.tap()
            XCTAssertTrue(stop.waitForNonExistence(timeout: 5), "「書き続ける」で確かめが閉じない")
            XCTAssertTrue(thumb.exists, "「書き続ける」なのに書きかけが消えた")
        }
    }

    // MARK: - 1c. 書きかけの無いシートは、払えば閉じて開き直せる（#599 の見直し）
    //
    // 払うのを受ける中継ぎ（`SheetSwipeRelay`）は、SwiftUI がもともと持つ受け手へ知らせを回す（`forwardingTarget`）。
    // 回らないと、払って閉じても `isPresented` が戻らず onDismiss も走らず、**同じ所から開き直せない**。
    // 3種のシート（投稿・意見・名前の横）で「払って閉じる → 開き直せる」を見る。各段の値は `swipeLog` に残す

    /// 投稿画面: 見本の1枚を外して書きかけを無くすと写真の一覧に戻り、閉じる。もう一度「投稿」から開ける
    func testClosingEmptyUploadReturnsAndReopens() {
        let app = launch(["-JPPreviewUploadSample", "YES"])
        var log: [String] = []
        defer { attachSwipeLog(log, "upload") }
        tab(app, 2)
        // 2026-11-18（案 B1）: 下の「投稿」で写真の一覧が開き、見本の1枚（`-JPPreviewUploadSample`）はそのまま欄の段に入る
        // （前の選ぶシートの「写真を投稿」を押す手は無くなった）
        let thumb = app.buttons["upload.thumb.0"].firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 20), "見本の1枚が投稿画面に入らない")
        let remove = app.buttons["1枚目を外す"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "1枚目を外す丸が無い")
        remove.tap()
        XCTAssertTrue(thumb.waitForNonExistence(timeout: 10), "外しても1枚目が残る")
        let submit = app.buttons["upload.submit"].firstMatch
        log.append("外した後: thumb=\(thumb.exists) submit=\(submit.exists ? "\(submit.isEnabled)" : "none")"
                   + " reason=\(app.staticTexts["upload.submitReason"].firstMatch.exists)")

        // 2026-11-18（案 B1）: 投稿の入口は画面いっぱいの覆い（払って閉じるシートではない）。写真を全部外すと
        // **写真の一覧の段に戻り**、左上のガラスの丸の「閉じる」で確認なしに閉じる（書きかけが無い）
        let close = app.buttons["post.library.close"].firstMatch
        let backToLibrary = close.waitForExistence(timeout: 10)
        log.append("外した後: library=\(backToLibrary) switcher=\(app.buttons["post.choice.story"].firstMatch.exists)")
        XCTAssertTrue(backToLibrary, "写真を全部外しても一覧の段に戻らない")
        close.tap()
        let stop = app.buttons["投稿をやめる"].firstMatch
        log.append("閉じた後: dialog=\(stop.exists) close=\(close.exists)")
        XCTAssertFalse(stop.exists, "書きかけが無いのに閉じる確認が出た")
        XCTAssertTrue(close.waitForNonExistence(timeout: 10), "書きかけの無い投稿の入口を閉じられない")

        // 開き直す（`isPresented` が戻っていないと、押しても開かない）。見本の1枚がまた入る
        tab(app, 2)
        let reopened = app.buttons["upload.thumb.0"].firstMatch.waitForExistence(timeout: 20)
            || submit.waitForExistence(timeout: 5)
        log.append("開き直し: upload=\(reopened)")
        XCTAssertTrue(reopened, "閉じた投稿の入口を、同じ所から開き直せない")
    }

    /// 意見を送るシート（送っている最中だけ止めるシート）: 払うと閉じ、設定の行から開き直せる
    func testSwipeClosesFeedbackAndReopens() {
        let app = launch()
        var log: [String] = []
        defer { attachSwipeLog(log, "feedback") }
        tab(app, 4)
        XCTAssertTrue(app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20), "マイページが出ない")
        let gear = app.buttons["設定"].firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 5), "設定の印が無い")
        gear.tap()
        let row = app.buttons["settings.feedback"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "設定に「意見を送る」が無い")
        reveal(row, in: app, "意見を送るの行")
        row.tap()
        let send = app.buttons["feedback.send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 10), "意見のシートが開かない")
        waitUntilStill(send)
        swipeSheetDown(app, log: &log, "意見")
        let closed = send.waitForNonExistence(timeout: 10)
        log.append("払った後: closed=\(closed) row=\(row.exists)")
        XCTAssertTrue(closed, "意見のシートを払っても閉じない")
        reveal(row, in: app, "意見を送るの行（開き直し）")
        row.tap()
        let reopened = send.waitForExistence(timeout: 10)
        log.append("開き直し: sheet=\(reopened)")
        XCTAssertTrue(reopened, "払って閉じた意見のシートを開き直せない")
    }

    /// 名前の横のシート（つまみのあるシート・保存中だけ止める）: 払うと閉じ、名前の行から開き直せる
    func testSwipeClosesNameSideAndReopens() {
        let app = launch()
        var log: [String] = []
        defer { attachSwipeLog(log, "nameSide") }
        tab(app, 4)
        let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
        XCTAssertTrue(nameLine.waitForExistence(timeout: 20), "マイページの名前の行が無い")
        nameLine.tap()
        let save = app.descendants(matching: .any)["nameSide.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "名前の横のシートが開かない")
        waitUntilStill(save)
        swipeSheetDown(app, log: &log, "名前の横")
        let closed = save.waitForNonExistence(timeout: 10)
        log.append("払った後: closed=\(closed) nameLine=\(nameLine.exists)")
        XCTAssertTrue(closed, "名前の横のシートを払っても閉じない")
        nameLine.tap()
        let reopened = save.waitForExistence(timeout: 10)
        log.append("開き直し: sheet=\(reopened)")
        XCTAssertTrue(reopened, "払って閉じた名前の横のシートを開き直せない")
    }

    /// **値を取るだけ（合否なし・名指しした回だけ・`pick-ui-tests.py` の `ONLY_WHEN_NAMED`）**。
    /// 書きかけの投稿画面から親しい友達（同じシートに積む画面）を開き、何も変えずに払ったときに何が起きるか
    /// （跳ね返る・閉じる・どの確かめが出る）を記録する。`SheetSwipeRelay` の注記の「奥の書きかけ」を決める材料
    func testMeasuresUploadStackedSwipe() {
        let app = launch(["-JPPreviewUploadSample", "YES"])
        var log: [String] = []
        defer { attachSwipeLog(log, "stacked") }
        // 2026-11-18（案 B1）: 払って閉じるシートの投稿画面は、今週のお題の「参加する」から開く（下の「投稿」は覆い）
        tab(app, 0)
        let join = app.buttons["参加する"].firstMatch
        guard join.waitForExistence(timeout: 20) else { log.append("参加するが無い"); return }
        join.tap()
        let thumb = app.buttons["upload.thumb.0"].firstMatch
        guard thumb.waitForExistence(timeout: 20) else { log.append("見本の1枚が入らない"); return }
        let details = app.buttons["upload.details"].firstMatch
        for _ in 0..<4 where !(details.exists && details.isHittable) { app.swipeUp(); waitUntilStill(details, timeout: 1, stablePolls: 2, hittable: true) }
        guard details.exists, details.isHittable else { log.append("詳しい設定が無い"); return }
        details.tap()
        let audience = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "公開範囲")).firstMatch
        for _ in 0..<4 where !(audience.exists && audience.isHittable) { app.swipeUp(); waitUntilStill(audience, timeout: 1, stablePolls: 2, hittable: true) }
        guard audience.exists, audience.isHittable else { log.append("公開範囲の行が無い"); return }
        audience.tap()
        let close = app.buttons["親しい友達"].firstMatch
        guard close.waitForExistence(timeout: 5) else { log.append("公開範囲のメニューに親しい友達が無い"); return }
        close.tap()
        let pick = app.buttons["親しい友達を選ぶ"].firstMatch
        for _ in 0..<4 where !(pick.exists && pick.isHittable) { app.swipeUp(); waitUntilStill(pick, timeout: 1, stablePolls: 2, hittable: true) }
        guard pick.exists, pick.isHittable else { log.append("親しい友達を選ぶの行が無い"); return }
        // いちばん下にある上のバー＝いちばん上に積んだシートのバー。`firstMatch` はシートの下の画面のバーに当たり、動かないので待ちにならない
        func lowestBar() -> XCUIElement? {
            app.navigationBars.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }.max { $0.frame.minY < $1.frame.minY }
        }
        let barsBefore = app.navigationBars.count
        pick.tap()
        // 積んだ画面のバーが増えるのを待ち、そのバーが動き終わるまで待つ
        pollUntil(timeout: 2, what: "積んだ画面のバーが出る") { app.navigationBars.count > barsBefore }
        if let stacked = lowestBar() { waitUntilStill(stacked, timeout: 2) }
        log.append("積んだ後: bar=\(app.navigationBars.firstMatch.identifier) thumb=\(thumb.exists)")
        // 払う前に、払うシート側のバーを掴んでおく（払ったあと、それが消える・動き終わるのを待つ）
        let sheetBar = lowestBar()
        swipeSheetDown(app, log: &log, "積んだ親しい友達")
        if let sheetBar { waitUntilStill(sheetBar, timeout: 2, orGone: true) } else { waitUntilStill(app.windows.firstMatch, timeout: 2) }
        log.append("払った後: stop=\(app.buttons["投稿をやめる"].firstMatch.exists)"
                   + " back=\(app.buttons["保存せずに戻る"].firstMatch.exists)"
                   + " sheets=\(app.sheets.firstMatch.buttons.allElementsBoundByIndex.map(\.label))"
                   + " uploadOpen=\(app.buttons["upload.submit"].firstMatch.exists)"
                   + " bar=\(app.navigationBars.firstMatch.exists ? app.navigationBars.firstMatch.identifier : "none")")
    }

    /// シートの上の端（シートの上のバー＝いちばん下にある上のバーの真ん中、無ければ画面の上 12%）から下へ大きく払う。
    /// シートの後ろの画面のバー（上に少し覗く）を掴まないよう、いちばん下のバーを選ぶ。払う前の姿を記録に足す
    private func swipeSheetDown(_ app: XCUIApplication, log: inout [String], _ what: String) {
        let bars = app.navigationBars.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        let bar = bars.max { $0.frame.minY < $1.frame.minY }
        let from = bar.map { $0.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
            ?? app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        log.append("\(what) 払う前: bars=\(bars.map { "\($0.frame)" }) chose=\(bar.map { "\($0.frame)" } ?? "none")"
                   + " window=\(app.windows.firstMatch.frame)")
        from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        // 払ったあとの動き（戻る、閉じる）が止まるまで。払った部品が消えたら止まったと見る
        if let bar { waitUntilStill(bar, timeout: 1.5, orGone: true) } else { waitUntilStill(app.windows.firstMatch, timeout: 1.5) }
    }

    /// 払う試験の各段の値を、ログと添付に残す（推定で直さないため）
    private func attachSwipeLog(_ log: [String], _ name: String) {
        let text = log.map { "[swipeLog \(name)] \($0)" }.joined(separator: "\n")
        print(text)
        let note = XCTAttachment(string: text)
        note.name = "swipeLog-\(name)"
        note.lifetime = .keepAlways
        add(note)
    }

    // MARK: - 1b. 投稿 → ストーリーに載せる → 見る（札 #596・2026-11-13）

    /// **owner の報告（1.1.85〜1.1.87）: 写真を投稿してストーリーに載せ、そのストーリーを開いた瞬間に落ちる。
    /// ホームの輪からでもマイページの顔からでも落ちる。** その道を見本の通信（`-JPPreviewLocalBackend`・
    /// `-JPPreviewStories`）でそのまま通す。ストーリーの本体と行は端末の中の答え手が受けて覚える
    /// （`PreviewBackend` の `POST /stories`）——**サーバーには何も書かない**。
    ///
    /// 2026-11-14 owner の追加の事実: 「投稿 → ストーリーで共有、を**2回くらい**。その後どの画面からでもストーリーを押すと落ちる」
    /// 「載せた写真は iPhone のカメラで撮ったそのままの写真（HEIC）」。だから 2 本載せる形（同じ投稿から2回・別の投稿を1回ずつ）と、
    /// 実寸の HEIC（向きの情報つき・`-JPPreviewUploadSampleKind`）の種を足した。
    ///
    /// 落ちたかは `app.state` で見る（落ちると `.notRunning`）。各段で `[storyCrash]` の行を出し、画面の木は添付に残す。
    /// 閲覧画面の中身（id の並び・位置・メモリ）は見えない要素 `story.viewer.probe`、ホームの輪が読んだ並びは
    /// `stories.probe` に出る（`-JPPreviewFeedProbe`・Debug のみ）。
    /// 落ちたときの積みは、XCTest の失敗の文と `Tools/sim-crash-summary.py`（`[simCrash]` の行）に出る
    func testPostedPhotoStoryOpensFromHomeRing() {
        let app = launchForStory()
        postAndShare(app, shares: 1, tag: "a")
        openFromHomeRing(app)
    }

    /// 同じ道を**マイページの顔の輪**から開く（`MyPageView.avatar` → `StoryAvatar` → `StoryReelView`）
    func testPostedPhotoStoryOpensFromMyPage() {
        let app = launchForStory()
        postAndShare(app, shares: 1, tag: "a")
        openFromMyPage(app)
    }

    /// **同じ投稿から2回**ストーリーに載せる（共有カードの「ストーリーに載せる」を2回）→ ホームの輪 → マイページ。
    /// 写真は 48MP の HEIC（8064×6048・向き 6）。owner の「2回くらい」の形
    func testPostedPhotoSharedTwiceFromSameCardOpens() {
        let app = launchForStory(kind: "heic48")
        postAndShare(app, shares: 2, tag: "a")
        openFromHomeRing(app)
        openFromMyPage(app)
        assertNoStoryProblems()
    }

    /// **別の投稿を1回ずつ**ストーリーに載せる（2本）→ ホームの輪 → マイページ。写真は 12MP の HEIC（4032×3024・向き 6）
    func testTwoPostsSharedToStoryOpen() {
        let app = launchForStory(kind: "heic12")
        postAndShare(app, shares: 1, tag: "a")
        postAndShare(app, shares: 1, tag: "b")
        openFromHomeRing(app)
        openFromMyPage(app)
        assertNoStoryProblems()
    }

    /// 開く途中の不備（輪がもう一度押せない・「写真を見る」が出ない）は**その場で止めず**、最後にまとめて落とす。
    /// `continueAfterFailure = false` の組なので、途中で落とすとマイページから開く記録が残らなかった（run 1272）。
    /// アプリが落ちた（前に居ない）ときだけはその場で落とす
    private var storyProblems: [String] = []

    private func storyProblem(_ text: String) {
        print("[storyCrash] problem: \(text)")
        storyProblems.append(text)
    }

    private func assertNoStoryProblems() {
        XCTAssertTrue(storyProblems.isEmpty, storyProblems.joined(separator: " / "))
    }

    /// 大きい写真の種類ごとに1本ずつ載せて開く（メモリを `[storyCrash] … mem=` で残す）。
    /// パノラマ（16000×3000）・縦長の HEIC（3024×4032 向き 1）・大きい PNG（6000×4000）
    func testLargePhotoPanoramaSharedToStoryOpens() { largeKind("pano") }
    func testLargePhotoPortraitSharedToStoryOpens() { largeKind("portrait") }
    func testLargePhotoPNGSharedToStoryOpens() { largeKind("png") }

    private func largeKind(_ kind: String) {
        let app = launchForStory(kind: kind)
        postAndShare(app, shares: 1, tag: kind)
        openFromHomeRing(app)
    }

    private func launchForStory(kind: String? = nil) -> XCUIApplication {
        // 投稿 → 載せる → 見る、を2回まで通すので、1つの試験の持ち時間（既定 5 分・run 1272 で打ち切られた）を延ばす
        executionTimeAllowance = 900
        var extra = ["-JPPreviewUploadSample", "YES", "-JPPreviewStories", "YES", "-JPPreviewFeedProbe", "YES"]
        if let kind { extra += ["-JPPreviewUploadSampleKind", kind] }
        // 事実取り（札 #972）: 主スレッドの積みを、画面の木を読まずにファイルへ書かせ、落ちたら終わりにログへ出す。
        // 主スレッドが止まると UI の問い合わせが時間切れになる（Mac の回 2612・2613・2623）ので、画面の木には頼らない
        let base = ProcessInfo.processInfo.environment["SIMULATOR_SHARED_RESOURCES_DIRECTORY"] ?? NSTemporaryDirectory()
        let samplePath = (base as NSString).appendingPathComponent("jp-main-samples-story-\(perfTestName).txt")
        try? FileManager.default.removeItem(atPath: samplePath)
        extra += ["-JPMainSampleFile", samplePath]
        addTeardownBlock { [weak self] in
            guard let run = self?.testRun, run.totalFailureCount > 0 else { return }
            Self.logMainSamples(samplePath)
        }
        let app = launch(extra)
        storyCrashStep(app, "launched kind=\(kind ?? "asset")")
        return app
    }

    /// 事実取り（札 #972）: アプリの通しの記録（`perf.timeline`・`PerfTimeline`）の止まり（`st=`）・メモリ（`mem=`）・
    /// 止まっている最中の積み（`rs=`）を `[timeline] <段>` の行に出す。読めなければ「読めない」と書く（落とさない）
    private func noteTimeline(_ app: XCUIApplication, _ step: String) {
        guard app.state == .runningForeground else { return print("[timeline] \(step) state=\(app.state.rawValue)") }
        let element = app.descendants(matching: .any)["perf.timeline"].firstMatch
        let value = ((try? element.snapshot())?.value as? String) ?? "読めない"
        // 記録の行は Mac のログで 570 字ほどで切れるので、数にまとめて短く出す（全部は添付の木には残らない）
        func list(_ key: String) -> [String] {
            guard let part = value.components(separatedBy: " | ").first(where: { $0.hasPrefix(key + "=[") }) else { return [] }
            return part.dropFirst(key.count + 2).dropLast().split(separator: ",").map(String.init)
        }
        func pairs(_ key: String) -> [(at: Int, v: Int)] {
            list(key).compactMap { item in
                let kv = item.split(separator: ":")
                guard kv.count == 2, let a = Int(kv[0]), let v = Int(kv[1]) else { return nil }
                return (a, v)
            }
        }
        let stalls = pairs("st"), memory = pairs("mem")
        let top = stalls.sorted { $0.v > $1.v }.prefix(5).map { "\($0.at):\($0.v)" }.joined(separator: ",")
        let recent = stalls.suffix(4).map { "\($0.at):\($0.v)" }.joined(separator: ",")
        let t = value.components(separatedBy: " | ").first { $0.hasPrefix("t=") } ?? "t=?"
        let line = "[timeline] \(step) \(t) stalls=\(stalls.count)/\(stalls.reduce(0) { $0 + $1.v })ms top=[\(top)] recent=[\(recent)]"
            + " memMax=\(memory.map(\.v).max() ?? 0) memLast=\(memory.last.map { "\($0.at):\($0.v)" } ?? "-")"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
    }

    /// 主スレッドの積みのファイル（`-JPMainSampleFile`・`PerfMainSampler`）を、短い行にしてログへ出す。
    /// 行数、返事が 200ms 以上遅い行（pending 含む）の数、その行のこのアプリの段の上位、遅い行の時刻（壁時計）の幅
    private static func logMainSamples(_ path: String) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return print("[mainSamples] ファイルが読めない \(path)")
        }
        let lines = text.split(separator: "\n").map(String.init)
        let slow = lines.filter { line in
            guard let ping = line.components(separatedBy: "ping=").dropFirst().first?.split(separator: " ").first else { return false }
            return ping == "pending" || (Int(ping) ?? 0) >= 200
        }
        var counts: [String: Int] = [:]
        for line in slow {
            let frames = (line.components(separatedBy: " | ").dropFirst().first ?? "").components(separatedBy: " ; ")
            for frame in Set(frames) where frame.hasPrefix("JourneyPhoto") { counts[String(frame.prefix(120)), default: 0] += 1 }
        }
        print("[mainSamples] 行=\(lines.count) 遅い行=\(slow.count) 最初=\(slow.first.map { String($0.prefix(90)) } ?? "-") 最後=\(slow.last.map { String($0.prefix(90)) } ?? "-")")
        for (i, item) in counts.sorted(by: { $0.value > $1.value }).prefix(15).enumerated() {
            print("[mainSamples] 段 \(i + 1): \(item.value)x \(item.key)")
        }
        for line in slow.suffix(3) { print("[mainSamples] 遅い行の最後: \(String(line.prefix(480)))") }
    }

    /// 見本の1枚を投稿 → 共有カードの「ストーリーに載せる」→ 作る画面の「載せる」を `shares` 回 → カードを閉じる、まで。
    /// どの段も**出なければ落とす**（この組の決まり）
    private func postAndShare(_ app: XCUIApplication, shares: Int, tag: String) {
        noteTimeline(app, "\(tag).beforeUploadTab")
        tab(app, 2)
        // 2026-11-18（案 B1）: 下の「投稿」で写真の一覧が開き、見本の1枚（`-JPPreviewUploadSample`）はそのまま欄の段に入る
        // （前の選ぶシートの「写真を投稿」を押す手は無くなった）
        let thumb = app.buttons["upload.thumb.0"].firstMatch
        // 実寸の HEIC は作って整えるのに数秒かかる
        // 2026-12-17 事実取り（札 #972・Mac の回 2612・2613）: 2回目の投稿でここを60秒待って「UI の問い合わせが時間切れ」になる。
        // 待つ上限は同じ60秒のまま、5秒ごとに止まりとメモリの記録（`perf.timeline`）を読んで残す
        var thumbShown = false
        for slice in 1...12 where !thumbShown {
            thumbShown = thumb.waitForExistence(timeout: 5)
            if !thumbShown { noteTimeline(app, "\(tag).waitThumb\(slice * 5)s") }
        }
        XCTAssertTrue(thumbShown, "見本の1枚が投稿画面に入らない")
        storyCrashStep(app, "\(tag).upload.thumb")
        let titleField = app.textFields["upload.title"].firstMatch
        reveal(titleField, in: app, "題の欄")
        enter("SC\(tag)\(Int(Date().timeIntervalSince1970) % 1_000_000)", into: titleField, "題の欄")
        let place = app.textFields["upload.place"].firstMatch
        reveal(place, in: app, "撮影地の欄")
        enter("Kagawa", into: place, "撮影地の欄")
        let submit = app.buttons["upload.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 5), "「投稿する」が無い")
        XCTAssertTrue(waitForPredicate(submit, "enabled == true", timeout: 30), "題と撮影地を入れても「投稿する」が押せない")
        submit.tap()
        // 2026-11-18（案 B2）: 画面はすぐ閉じ、上がったら知らせの「カードにする」から共有カードを開く。
        // 知らせは6秒で消えるので、押した直後から待つ。run 1472: 押した直後の記録（`storyCrashStep`・要素の木を全部書く）に
        // 7秒かかり（押した t=59.55s、記録の終わり t=66.56s）、その間に見本の送信が終わって（10:55:57 の記録で uploading=false）
        // 知らせが消えていた。run 1477: 見つけてから記録して押すと、記録の7秒（11:38:07 → 11:38:15）で消えていた。
        // **見つけたらすぐ押し、記録はそのあと**。run 1511: 在るのを見た（t=47.59s）あと、押す前に投稿の画面が開いているかを
        // 見ていて（t=51.19s）、押した t=52.72s には知らせが消えていた。投稿の画面を見るのも押したあとにする
        let makeCard = app.buttons["toast.action"].firstMatch
        let card = makeCard.waitForExistence(timeout: 90)
        if card { makeCard.tap() }
        let uploadOpen = thumb.exists
        storyCrashStep(app, "\(tag).upload.submitted toast card=\(card) uploadOpen=\(uploadOpen)")
        XCTAssertTrue(card, "裏で送っても「SNS に載せる」の知らせが出ない")
        XCTAssertFalse(uploadOpen, "「投稿する」で投稿の画面が閉じない")

        let toStory = app.buttons["postedCard.story"].firstMatch
        XCTAssertTrue(toStory.waitForExistence(timeout: 90), "投稿しても共有カード（ストーリーに載せる）が出ない")
        storyCrashStep(app, "\(tag).postedCard.shown")
        for round in 1...shares {
            XCTAssertTrue(toStory.waitForExistence(timeout: 15) && waitForPredicate(toStory, "hittable == true", timeout: 10),
                          "\(round)回目: カードの「ストーリーに載せる」が押せない")
            toStory.tap()
            // 作る画面（`StoryComposerView(sharing:)`）。札の絵が入ると「載せる」が押せる
            let share = app.buttons.matching(NSPredicate(format: "label == %@", "載せる")).firstMatch
            XCTAssertTrue(share.waitForExistence(timeout: 30), "\(round)回目: 「ストーリーに載せる」で作る画面が開かない")
            XCTAssertTrue(waitForPredicate(share, "enabled == true", timeout: 30),
                          "\(round)回目: 作る画面の「載せる」が押せるようにならない（札の絵が入らない）")
            storyCrashStep(app, "\(tag).composer\(round).ready")
            share.tap()
            // 押すと作る画面が閉じ、カードの画面に戻る（送るのは裏の係）
            XCTAssertTrue(share.waitForNonExistence(timeout: 30), "\(round)回目: 「載せる」を押しても作る画面が閉じない")
            storyCrashStep(app, "\(tag).composer\(round).shared")
        }
        let close = app.buttons["postedCard.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 15), "作る画面を閉じたあとにカードの「閉じる」が無い")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 30), "カードの「閉じる」で閉じない")
        storyCrashStep(app, "\(tag).postedCard.closed")
        // 裏の送信（`StoryUploadCenter`）が済むまで待つ（輪が「送信中」から「あなたのストーリー」に替わる・`StoriesRow`）
        tab(app, 0)
        let uploading = app.descendants(matching: .any)["stories.uploading"].firstMatch
        if uploading.exists { _ = uploading.waitForNonExistence(timeout: 90) }
        _ = app.buttons.matching(NSPredicate(format: "label == %@", "あなたのストーリー")).firstMatch
            .waitForExistence(timeout: 30)
        storyCrashStep(app, "\(tag).afterUpload uploadingLeft=\(uploading.exists)")
    }

    private func openFromHomeRing(_ app: XCUIApplication, reopen: Bool = true) {
        tab(app, 0)
        let ring = app.buttons.matching(NSPredicate(format: "label == %@", "あなたのストーリー")).firstMatch
        let ringShown = ring.waitForExistence(timeout: 30)
        storyCrashStep(app, "home.ring ringShown=\(ringShown)")
        guard ringShown else { return storyProblem("ストーリーを出したのに、ホームに自分の輪（あなたのストーリー）が出ない") }
        ring.tap()
        watchStoryViewer(app, entry: "home", rounds: reopen ? 2 : 1) {
            app.buttons.matching(NSPredicate(format: "label == %@", "あなたのストーリー")).firstMatch
        }
    }

    private func openFromMyPage(_ app: XCUIApplication) {
        tab(app, 4)
        XCTAssertTrue(app.descendants(matching: .any)["mypage.nameLine"].firstMatch.waitForExistence(timeout: 20),
                      "ログイン中のマイページが出ない")
        let ring = app.buttons["story.avatar.ring"].firstMatch
        let ringShown = ring.waitForExistence(timeout: 30)
        storyCrashStep(app, "mypage.ring ringShown=\(ringShown)")
        guard ringShown else { return storyProblem("ストーリーを出したのに、マイページの顔に輪が出ない") }
        ring.tap()
        watchStoryViewer(app, entry: "mypage", rounds: 2) { app.buttons["story.avatar.ring"].firstMatch }
    }

    /// 開いたストーリーを、開いた瞬間・見終わるまで・**もう一度開いた瞬間**（2回目は「見た」の輪）と区切って見張る。
    /// 落ちていたら（`app.state != .runningForeground`）その段の名前で落とす。
    ///
    /// 2026-11-14（Mac run 1236）: 前の版は開いて5秒たってから「写真を見る」を探していた。出した1本は5秒で終わり、
    /// 束が1本だけなので閲覧画面が閉じていた。**開いている間に**探す。
    /// 閲覧画面の中身は 0.5 秒ごとに `story.viewer.probe`（id の並び・位置・メモリ）を読み、変わったら `[storyCrash]` の行に出す
    private func watchStoryViewer(_ app: XCUIApplication, entry: String, rounds: Int, ring: () -> XCUIElement) {
        let viewPhoto = app.buttons["story.viewer.sharedPhoto"].firstMatch
        let probe = app.descendants(matching: .any)["story.viewer.probe"].firstMatch
        // 閲覧画面が閉じる瞬間に `value` を読むと試験が落ちる（run 1272 のマイページ「No matches found」）。
        // `snapshot()` は見つからなければ投げるだけなので、無ければ "-" にする
        func probeValue() -> String { ((try? probe.snapshot())?.value as? String) ?? "-" }
        for round in 1...rounds {
            let label = "\(entry).open\(round)"
            print("[storyCrash] \(label).tapped state=\(app.state.rawValue)")
            // 紹介の札のストーリーには「写真を見る」が付く（`StoryViewerView.sharedPhotoButton`）。開いた瞬間に描く所
            let seen = viewPhoto.waitForExistence(timeout: 3)
            print("[storyCrash] \(label).first sharedPhotoButton=\(seen) state=\(app.state.rawValue) probe=\(probeValue())")
            if app.state != .runningForeground {
                storyCrashStep(app, "\(label).crashed")
                return XCTFail("[storyCrash] \(entry) から\(round)回目に開いた直後にアプリが前に居ない（state=\(app.state.rawValue)・落ちた可能性）")
            }
            if !seen { storyProblem("\(entry) から\(round)回目に開いても、出したばかりの紹介のストーリー（「写真を見る」）が出ない") }
            // 見終わるまで（出した1本は5秒ずつ・束の終わりで次の人へ送るか閉じる）0.5 秒刻みで見る
            var lastProbe = ""
            for tick in 1...28 {
                // 0.5 秒の間、アプリが前に居続けるかを見る（落ちたらその場で次の行が拾う）。眠りでも時間切れの記録でもない
                _ = holdsFor(seconds: 0.5, interval: 0.1) { app.state == .runningForeground }
                if app.state != .runningForeground {
                    storyCrashStep(app, "\(label).crashed+\(Double(tick) * 0.5)s lastProbe=\(lastProbe)")
                    return XCTFail("[storyCrash] \(entry) から\(round)回目に開いて \(Double(tick) * 0.5) 秒でアプリが前に居ない（state=\(app.state.rawValue)・最後の中身 \(lastProbe)）")
                }
                let value = probeValue()
                if value != lastProbe {
                    print("[storyCrash] \(label).t=\(Double(tick) * 0.5)s probe=\(value)")
                    lastProbe = value
                }
                // 閉じた、または自分の束を見終わって人の束へ進んだら、それ以上は見ない
                if value == "-" && tick > 2 { break }
                if value != "-", !value.contains("user=\(Self.previewUserId)") { break }
            }
            storyCrashStep(app, "\(label).played")
            // 閲覧画面が閉じるまで（人の束へ続いたら下へ払って閉じる）。run 1272: 人の束には「…」（`story.viewer.more`）が
            // 無く、閉じずに輪が押せなかった。閲覧画面の印（`story.viewer.probe`）で見る
            for _ in 1...3 where probeValue() != "-" {
                app.swipeDown(velocity: .fast)
                pollUntil(timeout: 1.5, what: "閲覧画面の印が消える") { probeValue() == "-" }
            }
            // 2026-12-17 判断（札 #961）: 印が消えたのは閉じる動きの途中のことがある（元は 1.5 秒の固定待ちが動きの終わりまで待っていた）。
            // 次に押す下のタブの帯が、押せる状態で止まるまで待ってから進む。
            // 🔴 「ログイン中のマイページが出ない」（`openFromMyPage`）で `testTwoPostsSharedToStoryOpen`・`testPostedPhotoSharedTwiceFromSameCardOpens`
            // が落ちる原因は、この待ちではない: 同じ 2 本は origin/main（f242bb1b・run 2602）でも同じ文で落ちる。ホームの輪から開いた閲覧画面で
            // 印（`story.viewer.probe`）が読めず「写真を見る」も出ない（`home.open1.first sharedPhotoButton=false probe=-`）ため、閉じる払いが
            // 行われず、閲覧画面が下のタブを覆ったまま（タブの帯は 3 秒、輪は 10 秒待っても押せない）。直すのは別の仕事
            waitUntilStill(app.tabBars.firstMatch, timeout: 3, hittable: true)
            print("[storyCrash] \(label).closed probe=\(probeValue()) state=\(app.state.rawValue)")
            if app.state != .runningForeground {
                storyCrashStep(app, "\(label).crashedAfterClose")
                return XCTFail("[storyCrash] \(entry) で見終わるまでにアプリが前に居ない（state=\(app.state.rawValue)）")
            }
            guard round < rounds else { break }
            // もう一度（今度は「見た」の輪から）。前の要素を使い回さず、探し直す
            let again = ring()
            let ready = again.waitForExistence(timeout: 15) && waitForPredicate(again, "hittable == true", timeout: 10)
            storyCrashStep(app, "\(entry).beforeReopen ready=\(ready)")
            guard ready else {
                // 押せない理由を値で残す（何が上に居るか）
                print("[storyCrash] \(entry).reopenBlocked tree:\n\(app.debugDescription.prefix(6000))")
                return storyProblem("\(entry) の輪にもう一度押せない")
            }
            again.tap()
        }
    }

    /// `[storyCrash] <段> state=<数>` の行をログ（xcodebuild のログ）に、その時の画面の木を添付に残す。
    /// state: 1 = 動いていない（落ちた）・4 = 前に居る（`XCUIApplication.State`）。
    /// ホームの輪が読んだ並び（`stories.probe`）が見えていれば行に添える
    private func storyCrashStep(_ app: XCUIApplication, _ step: String) {
        let state = app.state
        var line = "[storyCrash] \(step) state=\(state.rawValue) t=\(ISO8601DateFormatter().string(from: Date()))"
        if state == .runningForeground {
            let rows = app.descendants(matching: .any)["stories.probe"].firstMatch
            if rows.exists { line += " rows=\(rows.value as? String ?? "?")" }
        }
        print(line)
        guard state == .runningForeground else { return }
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = "storyCrash-\(step)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - 4. ログアウト → ログイン

    /// メニューからログアウトし、マイページがログイン画面になるまで。マイページの名前の行とログインの欄の入れ物を返す
    private func signOutToForm(_ app: XCUIApplication) -> (nameLine: XCUIElement, form: XCUIElement) {
        tab(app, 4)
        let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
        XCTAssertTrue(nameLine.waitForExistence(timeout: 20), "ログイン中のマイページが出ない")

        tab(app, 0)
        let menu = app.buttons["header.menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "見出しにメニューが無い")
        menu.tap()
        let logout = app.buttons["menu.logout"].firstMatch
        XCTAssertTrue(logout.waitForExistence(timeout: 10), "メニューにログアウトが無い（ログイン中なのに）")
        var pushes = 0
        while !logout.isHittable, pushes < 5 {
            app.swipeUp()
            pushes += 1
        }
        logout.tap()
        XCTAssertTrue(logout.waitForNonExistence(timeout: 10), "ログアウトを押してもメニューが閉じない")

        tab(app, 4)
        let form = app.descendants(matching: .any)["signin.form"].firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 30), "ログアウトしてもマイページがログイン画面にならない")
        XCTAssertFalse(nameLine.exists, "ログアウトしたのにマイページの中身が残っている")
        return (nameLine, form)
    }

    /// メニューからログアウトするとマイページがログイン画面になり、見本の認証でログインすると元のマイページに戻る
    func testSignOutThenSignInReturnsToMyPage() {
        let app = launch()
        let (nameLine, form) = signOutToForm(app)

        let email = app.textFields["signin.email"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 5), "メールアドレスの欄が無い")
        enter(Self.previewEmail, into: email, "メールアドレスの欄")
        let password = app.secureTextFields["signin.password"].firstMatch
        XCTAssertTrue(password.waitForExistence(timeout: 5), "パスワードの欄が無い")
        enter(Self.previewPassword, into: password, "パスワードの欄")
        let submit = app.buttons["signin.submit"].firstMatch
        XCTAssertTrue(waitForPredicate(submit, "enabled == true", timeout: 5), "入れてもログインが押せない")
        submit.tap()

        XCTAssertTrue(nameLine.waitForExistence(timeout: 30), "ログインしてもマイページに戻らない")
        XCTAssertTrue(form.waitForNonExistence(timeout: 10), "ログインしたのにログイン画面が残っている")
    }

    /// **キーボードの右下のキーだけでログインできる**（2026-11-14 判断・`AuthFieldFlow`）:
    /// メールを打って右下のキー → パスワードの欄に焦点が移る → 打って右下のキー → ログインしてマイページに戻る。
    /// 前は右下のキーを押してもキーボードが閉じるだけで、パスワードの欄へ指で移り「ログイン」を押していた
    func testSignInMovesWithReturnKey() {
        let app = launch()
        let (nameLine, form) = signOutToForm(app)

        let email = app.textFields["signin.email"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 5), "メールアドレスの欄が無い")
        enter(Self.previewEmail + "\n", into: email, "メールアドレスの欄")
        let password = app.secureTextFields["signin.password"].firstMatch
        XCTAssertTrue(password.waitForExistence(timeout: 5), "パスワードの欄が無い")
        // 右下のキーで焦点がパスワードの欄へ移ったか（読めない環境では、続けて打てるかで見る）
        if password.responds(to: NSSelectorFromString("hasKeyboardFocus")) {
            XCTAssertTrue(waitForPredicate(password, "hasKeyboardFocus == true", timeout: 5),
                          "メールの欄で右下のキーを押しても、パスワードの欄に焦点が移らない")
        }
        XCTAssertTrue(app.keyboards.firstMatch.exists, "メールの欄で右下のキーを押したらキーボードが閉じた（次の欄へ進まない）")
        // 押さずに続けて打つ（焦点が移っていなければ typeText が落ちる）
        app.typeText(Self.previewPassword + "\n")

        XCTAssertTrue(nameLine.waitForExistence(timeout: 30), "パスワードの欄で右下のキーを押してもログインしない")
        XCTAssertTrue(form.waitForNonExistence(timeout: 10), "ログインしたのにログイン画面が残っている")
    }

    /// **確認コードは6桁そろったら自動で確かめる**（2026-11-23・模型 NL2x「登録の確認コード」・`VerificationCodeEntry`）。
    /// 見本の認証で登録の確認コードの画面から開き（`-JPPreviewVerificationCode`・見本のコードは `PreviewBackend.verificationCode`）:
    /// 違う6桁 → 押さずに確かめて「コードが違います」が箱の上に出る → 箱が空に戻る → 正しい6桁 → 押さずに確かめてログインし、
    /// マイページに戻る（「登録を完了する」のボタンは無い）
    func testVerificationCodeConfirmsAtSixDigits() {
        let app = launch(["-JPPreviewVerificationCode", "YES"])
        let (nameLine, form) = signOutToForm(app)

        let field = app.textFields["signin.code"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "確認コードの画面が開かない")
        XCTAssertFalse(app.buttons["登録を完了する"].exists, "「登録を完了する」のボタンが残っている")
        enter("000000", into: field, "確認コードの欄")
        let error = app.descendants(matching: .any)["signin.code.error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 15), "違う6桁で押さずに確かめない（失敗の文が出ない）")
        // 箱が空に戻る（揺らしてから 0.6 秒）。欄の読み上げの値は、空のとき「空」（`VerificationCodeField.spokenValue`）
        pollUntil(timeout: 3) { let v = (field.value as? String) ?? ""; return v.isEmpty || v == "空" }
        let emptied = (field.value as? String) ?? ""
        XCTAssertTrue(emptied.isEmpty || emptied == "空", "違うコードのあと箱が空に戻らない（\(emptied)）")
        field.typeText("4829")
        XCTAssertTrue(error.waitForNonExistence(timeout: 5), "打ち直しても違うコードの文が残る")
        field.typeText("13")
        XCTAssertTrue(nameLine.waitForExistence(timeout: 30), "正しい6桁で押さずに確かめてログインしない")
        XCTAssertTrue(form.waitForNonExistence(timeout: 10), "ログインしたのに確認コードの画面が残っている")
    }

    /// **確認コードを入れる前にアプリが終わっても、続きから登録できる**（2026-12-26・`SignUpResume`）。
    /// 登録の続きが端末に残った形で、ログインしていないまま起動する（`-JPPreviewResumeSignUp`）: マイページを開くと確認コードの
    /// 画面 → 正しい6桁 → 失敗の文を出さずに、メールの入ったログインの欄へ移り、パスワードの欄を打てる
    func testRelaunchResumesSignUpAtTheCode() {
        let app = launch(["-JPPreviewResumeSignUp", "YES"])
        tab(app, 4)
        let field = app.textFields["signin.code"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "登録の続きがあるのに、確認コードの画面から始まらない")
        XCTAssertTrue(app.staticTexts["登録の続きです。届いているコードを使えます。"].exists, "続きだと言っていない")
        XCTAssertTrue(app.buttons["signin.code.resend"].exists, "5分前のコードなのに、送り直せない")
        attach(app, "登録の続き（確認コード）")
        enter("482913", into: field, "確認コードの欄")

        let email = app.textFields["signin.email"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 15), "コードが通ったのに、ログインの欄へ移らない")
        XCTAssertEqual(email.value as? String, Self.previewEmail, "メールを打ち直すことになる")
        XCTAssertTrue(app.staticTexts["確認できました。パスワードを入れてログインしてください。"].exists, "次に何をするか言っていない")
        XCTAssertFalse(app.descendants(matching: .any)["signin.error"].exists, "パスワードを入れる前に失敗の文が出た")
        let password = app.secureTextFields["signin.password"].firstMatch
        if password.responds(to: NSSelectorFromString("hasKeyboardFocus")) {
            XCTAssertTrue(waitForPredicate(password, "hasKeyboardFocus == true", timeout: 8), "パスワードの欄に焦点が来ない")
        }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "キーボードが出ない")
        let submit = app.buttons["signin.submit"].firstMatch
        XCTAssertTrue(waitUntilStill(submit, timeout: 5, hittable: true), "ログインのボタンがキーボードに隠れた")
        attach(app, "登録の続き（パスワードを入れる）")
        app.typeText(Self.previewPassword)
        XCTAssertTrue(waitForPredicate(submit, "enabled == true", timeout: 5), "パスワードを入れてもログインを押せない")
    }

    /// **続きから開いた確認コードの画面で、出口が無くならない**（2026-12-26 確かめ役の指摘）。画面いっぱいのストーリーの側で
    /// 「閉じる」が押せて、閉じても続きは残る。「ログイン」を押すとログインの欄へ移り、先に開いていたマイページもそろう
    func testResumedSignUpKeepsCloseAndSignIn() {
        let app = launch(["-JPPreviewResumeSignUp", "YES"])
        let code = app.textFields["signin.code"].firstMatch
        let email = app.textFields["signin.email"].firstMatch
        tab(app, 4)
        XCTAssertTrue(code.waitForExistence(timeout: 20), "確認コードの画面から始まらない")
        XCTAssertFalse(app.buttons["signin.code.back"].exists, "続きの画面に左上の丸が出ている")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "開いただけでキーボードが下のタブを隠した")
        attach(app, "登録の続き（マイページ）")

        for closes in [true, false] {
            tab(app, 2)
            let story = app.descendants(matching: .any)["post.choice.story"].firstMatch
            XCTAssertTrue(story.waitForExistence(timeout: 15), "投稿とストーリーの切り替えが無い")
            story.tap()
            let close = app.navigationBars.buttons["閉じる"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 10), "画面いっぱいの確認コードの画面に「閉じる」が無い")
            XCTAssertTrue(close.isHittable)
            if closes {
                attach(app, "登録の続き（画面いっぱい）")
            } else {
                XCTAssertTrue(code.exists, "閉じただけで続きが消えた")
                let signIn = app.buttons["signin.switch"].firstMatch
                XCTAssertTrue(signIn.waitForExistence(timeout: 5), "ログインの欄へ行く口が無い")
                signIn.tap()
                XCTAssertTrue(email.waitForExistence(timeout: 10), "「ログイン」を押してもログインの欄へ移らない")
            }
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 10), "「閉じる」を押しても閉じない")
        }
        tab(app, 4)
        XCTAssertTrue(email.waitForExistence(timeout: 10), "続きをやめたのに、マイページに確認コードの画面が残っている")
        XCTAssertFalse(code.exists)
    }

    /// **ログインに失敗した文は、欄のすぐ上に見える所で出る**（2026-11-23・模型 NL2x「失敗の文が下端より下に押し出されて見えない」）。
    /// 違うパスワードでログイン → 失敗の文（`signin.error`）が出る・キーボードを下ろした1画面で送らずに見える・メールの欄のすぐ上・
    /// 主ボタンも1画面に残る。
    /// 標準の字と大きい字（アクセシビリティ XL）の両方で見る。375×667 の寸法は単体テスト（`SignInLayoutTests`）の見積もりで見る
    func testSignInFailureIsVisibleAboveFields() {
        for (extra, tag) in [([String](), ""), (["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"], "（大きい字）")] {
            let app = launch(extra)
            _ = signOutToForm(app)

            let email = app.textFields["signin.email"].firstMatch
            XCTAssertTrue(email.waitForExistence(timeout: 5), "メールアドレスの欄が無い\(tag)")
            enter(Self.previewEmail, into: email, "メールアドレスの欄")
            let password = app.secureTextFields["signin.password"].firstMatch
            XCTAssertTrue(password.waitForExistence(timeout: 5), "パスワードの欄が無い\(tag)")
            enter("Wrong-0000", into: password, "パスワードの欄")
            let submit = app.buttons["signin.submit"].firstMatch
            XCTAssertTrue(waitForPredicate(submit, "enabled == true", timeout: 5), "入れてもログインが押せない\(tag)")
            submit.tap()

            let error = app.descendants(matching: .any)["signin.error"].firstMatch
            XCTAssertTrue(error.waitForExistence(timeout: 15), "違うパスワードでも失敗の文が出ない\(tag)")
            // キーボードを下ろして（下ろした状態の1画面で見えるか）
            if app.keyboards.firstMatch.exists { app.descendants(matching: .any)["signin.form"].firstMatch.swipeDown(velocity: .slow) }
            pollUntil(timeout: 2) { !app.keyboards.firstMatch.exists }
            waitUntilStill(error, timeout: 2)
            let window = app.windows.firstMatch.frame
            let keyboard = app.keyboards.firstMatch
            print("[signin-error]\(tag) window=\(window) error=\(error.frame) email=\(email.frame) submit=\(submit.frame) "
                  + "keyboard=\(keyboard.exists ? "\(keyboard.frame)" : "無し")")
            XCTAssertTrue(error.isHittable, "失敗の文が画面の外にある\(tag)（\(error.frame)）")
            XCTAssertLessThanOrEqual(error.frame.maxY, window.maxY, "失敗の文が下端より下\(tag)")
            // 測るのは欄のまとまり（欄の名前の行＋箱・`signin.email.field`）の上端。箱の内側の打つ所（`signin.email`）を測ると、
            // 模型 NL2x どおりの間 12 でも名前の行と箱の内側の余白が足されて 47.67pt になる（Mac run 1769・2026-11-23）
            let field = app.descendants(matching: .any)["signin.email.field"].firstMatch
            XCTAssertTrue(field.exists, "メールの欄のまとまりが無い\(tag)")
            print("[signin-error]\(tag) field=\(field.frame)")
            XCTAssertLessThanOrEqual(error.frame.maxY, field.frame.minY + 1, "失敗の文が欄のすぐ上にない\(tag)")
            XCTAssertLessThanOrEqual(field.frame.minY - error.frame.maxY, 20, "失敗の文が欄から離れている\(tag)（模型の間は 12）")
            XCTAssertTrue(submit.isHittable, "失敗の文が出て主ボタンが画面の外へ押し出された\(tag)")
            XCTAssertLessThanOrEqual(submit.frame.maxY, window.maxY, "主ボタンが下端より下\(tag)")
            // 違った欄の赤い縁（札 #1055 の行10）は絵で見る
            let attach = { (name: String) in
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = name
                shot.lifetime = .keepAlways
                self.add(shot)
            }
            attach("N10-ログインの失敗（欄の赤い縁）\(tag)")
            // 再設定の最初の画面に題がある
            let forgot = app.buttons["パスワードを忘れた"].firstMatch
            XCTAssertTrue(forgot.waitForExistence(timeout: 5), "「パスワードを忘れた」が無い\(tag)")
            forgot.tap()
            let title = app.staticTexts["signin.reset.title"].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 5), "再設定の最初の画面に題が無い\(tag)")
            XCTAssertEqual(title.label, "パスワードを再設定")
            attach("N10-パスワードの再設定（最初の画面）\(tag)")
            app.terminate()
        }
    }

    // MARK: - 4b. 探す: 最近の検索

    /// **前に探した言葉が欄の下に残り、押すとその言葉で探せる。1つずつ消せる**（2026-11-14 判断・`RecentSearchesStore`）
    func testSearchRemembersRecentWords() {
        let app = launch()
        tab(app, 1)
        let field = app.textFields["search.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "探すの欄が無い")
        // 前の回の言葉と重ならない言葉（同じ模擬機で流し直しても先頭に上がるだけ）
        let word = "Recent\(Int(Date().timeIntervalSince1970) % 100000)"
        enter(word + "\n", into: field, "探すの欄")
        let clear = app.buttons["search.clear"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5), "打っても欄の「消す」が出ない")
        clear.tap()
        // 2026-12-02（札 #797・案A）: 最近の検索は欄を押した後の候補の中に出す
        field.tap()

        let recent = app.buttons["\(word)で探す"].firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 5), "探した言葉が、欄を空にして押しても最近の検索に出ない")
        // 候補のいちばん上に在る（キーボードの裏に隠れない・札 #1055 の行14）
        let near = app.buttons["search.suggest.near"].firstMatch
        XCTAssertTrue(near.waitForExistence(timeout: 5), "候補に「近くの観光スポット」が無い")
        XCTAssertLessThanOrEqual(recent.frame.maxY, near.frame.minY, "最近の検索が候補のいちばん上に無い")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "最近の検索"
        shot.lifetime = .keepAlways
        add(shot)
        recent.tap()
        XCTAssertTrue(waitForPredicate(field, "value == %@", [word], timeout: 5), "最近の言葉を押しても、その言葉で探さない")

        clear.tap()
        field.tap()
        let remove = app.buttons["「\(word)」を最近の検索から消す"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "最近の言葉に消す印が無い")
        remove.tap()
        XCTAssertTrue(recent.waitForNonExistence(timeout: 5), "消す印を押しても最近の言葉が残る")
    }

    // MARK: - 4b2. 探す: AI に頼む（札 #652）

    /// **ホーム → 上の帯の「✦ AI に頼む」→ 例の札を押す → 送る → 答え**（札 #675・2026-11-21 判断・案1）。
    /// 例の札は欄に入れるだけで、送るのは送信のボタン。答えの上に残りの回数、続けて作りの質問を送ると断りの1行（回数を使わない）。
    /// 見本の口（`-JPAskFixture`・サーバーへは送らず、端末の AI も呼ばない）で流す
    func testSearchAskOpensFromHomeAndAnswers() {
        let app = launch(["-JPAskFixture", "YES"])
        let entry = app.buttons["header.ask"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "ホームの上の帯に「AI に頼む」が無い")
        XCTAssertEqual(entry.label, "AI に頼む", "入口の読み上げが違う")
        entry.tap()
        let field = app.textFields["ask.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "AI に頼むの画面が開かない")
        let starter = app.buttons["ask.starter"].firstMatch
        XCTAssertTrue(starter.waitForExistence(timeout: 5), "何も頼んでいない画面に例の札が無い")
        starter.tap()
        let answer = app.descendants(matching: .any)["search.ask.answer"].firstMatch
        // 例の札は欄に入れるだけ（押しただけでは AI を呼ばない）
        XCTAssertFalse(answer.waitForExistence(timeout: 2), "例の札を押しただけで答えが出た")
        XCTAssertFalse((field.value as? String ?? "").isEmpty, "例の札を押しても欄に入らない")
        let send = app.buttons["ask.send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5), "欄の右に送信のボタンが無い")
        XCTAssertEqual(send.label, "AI に送る", "送信のボタンの読み上げが違う")
        send.tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 30), "送信のボタンを押しても AI の答えが出ない")
        let usage = app.staticTexts["ask.usage"].firstMatch
        XCTAssertTrue(usage.waitForExistence(timeout: 5), "残りの回数の行が無い")
        XCTAssertTrue(usage.label.contains("今日はあと2回"), "残りの回数の文が違う: \(usage.label)")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AI に頼む（答え）"
        shot.lifetime = .keepAlways
        add(shot)
        // 答えの形（札 #675・版3）: 一手と次に頼めることはアプリが出す。次に頼めることは欄に入るだけ（AI を呼ばない）
        XCTAssertTrue(app.buttons["ask.act.share"].firstMatch.waitForExistence(timeout: 5), "答えの下に「仲間に送る」が無い")
        let chip = app.buttons["ask.next"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "答えの下に次に頼めることが無い")
        let chipText = chip.label
        if !chip.isHittable { app.swipeUp() }
        chip.tap()
        XCTAssertTrue(waitForPredicate(field, "value == %@", [chipText], timeout: 5), "次に頼めることを押しても欄に入らない")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "search.ask.answer").count, 1,
                       "次に頼めることを押しただけで AI に頼んだ")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: chipText.count + 2))
        // 続けて聞く: 作りの質問は断りの1行（AI を呼ばない）
        enter("このアプリの作りを教えて", into: field, "AI の欄")
        send.tap()
        let refusal = app.descendants(matching: .any)["search.ask.refusal"].firstMatch
        XCTAssertTrue(refusal.waitForExistence(timeout: 10), "作りの質問を断っていない")
        XCTAssertTrue(app.staticTexts["この質問にはお答えできません。旅や写真、アプリの使い方のことなら聞いてください。"].firstMatch.exists,
                      "断りの1行が違う")
        // 前の答えは「質問と中身の1行」に畳む。断りには一手も次に頼めることも出さない
        XCTAssertTrue(app.buttons["ask.fold"].firstMatch.waitForExistence(timeout: 5), "前の答えを畳んでいない")
        XCTAssertFalse(app.buttons["ask.next"].firstMatch.exists, "断りの答えに次に頼めることを出した")
        // 閉じると元の画面へ
        app.buttons["ask.close"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "閉じても AI の画面が残る")
    }

    /// **探すで頼みの形を打つ → 結果の上に「✦ AI に頼む」の1行 → 押すと AI の画面に字を持って移る**（札 #675）。
    /// 探すは打つたびに結果を出し、AI は呼ばない。AI の画面でも送るまでは答えを出さない
    func testSearchAskRowCarriesTheWords() {
        let app = launch(["-JPAskFixture", "YES"])
        tab(app, 1)
        let field = app.textFields["search.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "探すの欄が無い")
        XCTAssertFalse(app.buttons["search.send"].firstMatch.exists, "探すの欄に送信のボタンが残っている")
        let words = "近くで夕日がきれいな所は？"
        enter(words, into: field, "探すの欄")
        let row = app.buttons["search.askRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "頼みの形を打っても「AI に頼む」の1行が出ない")
        XCTAssertFalse(app.descendants(matching: .any)["search.ask.answer"].firstMatch.exists, "探すで AI の答えが出た")
        row.tap()
        let askField = app.textFields["ask.field"].firstMatch
        XCTAssertTrue(askField.waitForExistence(timeout: 10), "1行を押しても AI の画面が開かない")
        XCTAssertEqual(askField.value as? String, words, "打った字を持って移らない")
        XCTAssertFalse(app.descendants(matching: .any)["search.ask.answer"].firstMatch.waitForExistence(timeout: 2),
                       "送る前に AI の答えが出た")
        XCTAssertTrue(app.buttons["ask.send"].firstMatch.exists, "AI の画面に送信のボタンが無い")
    }

    /// 今日の分を使い切ったら、答えの上に帯1本（確かめのダイアログは出さない）。答えは言葉の表で出し続ける
    /// **ログインしていない人の旅行プランの頼み**（札 #675・確かめ役の指摘）: シートの「この内容で作る」で黙って止まらず、
    /// 今のログインの画面で案内する。打った字は欄に残る。押しても AI は呼ばない
    func testSearchAskTripPlanSignedOutShowsSignIn() {
        let app = launch(["-JPAskFixture", "YES"])
        _ = signOutToForm(app)
        tab(app, 0)
        let entry = app.buttons["header.ask"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "上の帯に「AI に頼む」が無い")
        entry.tap()
        let field = app.textFields["ask.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "AI に頼むの画面が開かない")
        let words = "京都で2日の旅行プランにして"
        enter(words, into: field, "AI の欄")
        let send = app.buttons["ask.send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5), "欄の右に送信のボタンが無い")
        send.tap()
        XCTAssertTrue(app.staticTexts["旅行プランを作るにはログインしてください"].firstMatch.waitForExistence(timeout: 10),
                      "ログインしていないのに旅行プランの頼みでログインの案内が出ない")
        XCTAssertTrue(app.descendants(matching: .any)["signin.form"].firstMatch.exists, "ログインの画面が開かない")
        XCTAssertFalse(app.descendants(matching: .any)["search.ask.loading"].firstMatch.exists, "ログインしていないのに旅行プランを作り始めた")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AI に頼む（ログインしていない旅行プランの頼み）"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSearchAskUsedUpShowsOneBand() {
        let app = launch(["-JPAskFixture", "YES", "-JPAskFixtureMode", "usedUpDay"])
        let entry = app.buttons["header.ask"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "上の帯に「AI に頼む」が無い")
        entry.tap()
        let field = app.textFields["ask.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "AI に頼むの画面が開かない")
        // 前の試験と同じ頼みだと、同じ日の控え（回数を使わない）から答えて帯が出ない（run 1608）。毎回ちがう頼みにする
        enter("金沢でおすすめの観光スポットを教えて \(Int(Date().timeIntervalSince1970) % 100000)", into: field, "AI の欄")
        let send = app.buttons["ask.send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5), "欄の右に送信のボタンが無い")
        send.tap()
        let answer = app.descendants(matching: .any)["search.ask.answer"].firstMatch
        let stage = app.descendants(matching: .any)["search.ask.stage"].firstMatch
        func stageText() -> String { stage.exists ? (stage.value as? String ?? "-") : "missing" }
        XCTAssertTrue(answer.waitForExistence(timeout: 30), "使い切ったときに答えが出ない（段: \(stageText())）")
        let band = app.buttons["search.ask.band"].firstMatch
        XCTAssertTrue(band.waitForExistence(timeout: 5), "使い切っても帯が出ない（段: \(stageText())）")
        // 無料の1日の上限（`AskLimits.freeDay`。2026-12-15 に 3 → 20、札 #935）
        XCTAssertTrue(band.label.contains("今日の AI は20回使いました"), "帯の文が違う: \(band.label)")
        XCTAssertEqual(app.alerts.count, 0, "確かめのダイアログを出した")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AI に頼む（今日の分を使い切った）"
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: - 4b3. AI に頼む: 会話を残す（札 #678）

    /// 上の帯から AI の画面を開く
    private func openAsk(_ app: XCUIApplication) -> XCUIElement {
        let entry = app.buttons["header.ask"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "上の帯に「AI に頼む」が無い")
        entry.tap()
        let field = app.textFields["ask.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "AI に頼むの画面が開かない")
        return field
    }

    /// 欄に打って送信のボタンで頼み、その頼みの吹き出しが出るまで待つ
    private func askAndWait(_ app: XCUIApplication, _ words: String, field: XCUIElement) {
        enter(words, into: field, "AI の欄")
        let send = app.buttons["ask.send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5), "欄の右に送信のボタンが無い")
        send.tap()
        XCTAssertTrue(app.descendants(matching: .any)["search.ask.answer"].firstMatch.waitForExistence(timeout: 30),
                      "送信のボタンを押しても答えが出ない")
        XCTAssertTrue(askQuestion(app, words).waitForExistence(timeout: 5), "頼みの吹き出しが出ない: \(words)")
    }

    /// 会話に出ている頼みの吹き出し（前の答えを畳んだ行も含む）
    private func askQuestion(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// **無料: 頼む → 閉じる → 開く → 会話が残る → 新しく頼む（確かめ）→ 空に戻る → 開き直しても空**（札 #678）。
    /// owner「閉じたら AI との会話履歴消えちゃうんだね」（2026-11-21）。見本の口（`-JPAskFixture`）で、無料の見本の利用者
    func testSearchAskKeepsConversationFreeNewClears() {
        let app = launch(["-JPAskFixture", "YES"])
        var field = openAsk(app)
        let words = "金沢でおすすめの観光スポットを教えて"
        askAndWait(app, words, field: field)
        app.buttons["ask.close"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "閉じても AI の画面が残る")
        // 探すの最近の検索には AI に頼んだ文を出さない（2026-11-21 owner「探すの方にまで AI で頼んだ履歴出てくるのいやだな」）
        tab(app, 1)
        let searchField = app.textFields["search.field"].firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 20), "探すの欄が無い")
        searchField.tap()
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "search.recent.word", words))
                        .firstMatch.waitForExistence(timeout: 2), "探すの最近の検索に AI に頼んだ文が出た")
        tab(app, 0)

        field = openAsk(app)
        XCTAssertTrue(app.descendants(matching: .any)["search.ask.answer"].firstMatch.waitForExistence(timeout: 5),
                      "閉じて開き直したら会話が消えた")
        XCTAssertTrue(askQuestion(app, words).exists, "開き直した会話が前の頼みと違う")
        XCTAssertFalse(app.buttons["ask.starter"].firstMatch.exists, "会話があるのに例の札を出した")
        let new = app.buttons["ask.new"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 5), "上の帯に「新しく頼む」が無い")
        XCTAssertEqual(new.label, "新しく頼む", "「新しく頼む」の読み上げが違う")
        new.tap()
        // 無料: 今の会話が消えるので1回だけ確かめる（Pro の案内を並べる）
        let confirm = app.staticTexts["無料プランでは会話を1つだけ残せます。新しく頼むと今の会話は消えます"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "無料で新しく頼むのに確かめが出ない")
        XCTAssertTrue(app.buttons["Pro で会話を分けて残す"].firstMatch.exists, "確かめに Pro の案内が無い")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AI に頼む（無料の新しく頼む）"
        shot.lifetime = .keepAlways
        add(shot)
        let sheetButton = app.sheets.buttons["新しく頼む"].firstMatch
        if sheetButton.exists {
            sheetButton.tap()
        } else {
            app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "新しく頼む", "ask.new")).firstMatch.tap()
        }
        XCTAssertTrue(app.buttons["ask.starter"].firstMatch.waitForExistence(timeout: 5), "新しく頼んでも何も頼んでいない画面に戻らない")
        XCTAssertFalse(app.descendants(matching: .any)["search.ask.answer"].firstMatch.exists, "新しく頼んでも前の答えが残る")
        XCTAssertFalse(app.buttons["ask.conversation"].firstMatch.exists, "無料で前の会話の一覧を出した")

        app.buttons["ask.close"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "閉じても AI の画面が残る")
        field = openAsk(app)
        XCTAssertTrue(app.buttons["ask.starter"].firstMatch.waitForExistence(timeout: 5), "無料で消した会話が開き直すと戻った")
        XCTAssertFalse(app.descendants(matching: .any)["search.ask.answer"].firstMatch.exists, "無料で消した会話が開き直すと戻った")
    }

    /// **Pro: 頼む → 新しく頼む（確かめなし）→ 前の会話に残る → 別の頼み → 閉じて開くと続き → 上の帯の「前の会話」から前の会話を開く**（札 #678）。
    /// 見本の Pro（`-JPPreviewPro`、回数の見本も `pro`）
    func testSearchAskProKeepsConversations() {
        let app = launch(["-JPAskFixture", "YES", "-JPAskFixtureMode", "pro", "-JPPreviewPro", "YES"])
        var field = openAsk(app)
        let first = "金沢でおすすめの観光スポットを教えて"
        askAndWait(app, first, field: field)
        let new = app.buttons["ask.new"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 5), "上の帯に「新しく頼む」が無い")
        new.tap()
        XCTAssertTrue(app.buttons["ask.starter"].firstMatch.waitForExistence(timeout: 5), "新しく頼んでも何も頼んでいない画面に戻らない")
        XCTAssertEqual(app.sheets.count, 0, "Pro なのに確かめを出した")
        let row = app.buttons["ask.conversation"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Pro なのに前の会話が一覧に無い")
        XCTAssertTrue(row.label.contains(first), "前の会話の行が違う: \(row.label)")
        let listShot = XCTAttachment(screenshot: app.screenshot())
        listShot.name = "AI に頼む（Pro の前の会話）"
        listShot.lifetime = .keepAlways
        add(listShot)

        let second = "京都で紅葉がきれいな所は？"
        askAndWait(app, second, field: field)
        app.buttons["ask.close"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "閉じても AI の画面が残る")
        field = openAsk(app)
        XCTAssertTrue(askQuestion(app, second).waitForExistence(timeout: 5), "閉じて開き直したら最後の会話が出ない")

        let list = app.buttons["ask.conversations"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5), "上の帯に「前の会話」が無い")
        XCTAssertEqual(list.label, "前の会話", "「前の会話」の読み上げが違う")
        list.tap()
        let saved = app.buttons["ask.conversation"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "前の会話の一覧が開かない")
        saved.tap()
        XCTAssertTrue(askQuestion(app, first).waitForExistence(timeout: 5), "前の会話を選んでも、その会話が出ない")
        XCTAssertFalse(askQuestion(app, second).exists, "前の会話を開いたのに今の会話が混ざった")

        // 前の会話は AI の画面の一覧で消す（長押しで1つ）
        new.tap()
        let rows = app.buttons.matching(identifier: "ask.conversation")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "前の会話の一覧が無い")
        let before = rows.count
        rows.firstMatch.press(forDuration: 1.2)
        let delete = app.buttons["削除"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "長押しで「削除」が出ない")
        delete.tap()
        XCTAssertTrue(waitForPredicate(rows.firstMatch, "exists == true"), "消したら一覧が全部消えた")
        pollUntil(timeout: 5) { rows.count == before - 1 }
        XCTAssertEqual(rows.count, before - 1, "長押しの「削除」で前の会話が消えない")
    }

    // MARK: - 4c. 見つける（使い勝手の見直し 2026-11-16 A1・A4・A7・A9・A10。A1 は 2026-11-18 に2回たたくいいねだけ）

    /// A1: 写真を2回たたくといいね（大きく見る画面は開かない）、1回押すと今までどおり大きく見る。
    /// （2026-11-18 owner の判断で、操作の段を写真のすぐ下へ移す案は取りやめ。並びは板どおり）
    func testDetailDoubleTapLikes() {
        let app = launch()
        openFirstFeedPhoto(app)
        let like = app.buttons["photo.like"].firstMatch
        let hero = app.buttons["detail.hero"].firstMatch
        // 調べ（2026-11-16 run 1419 で `buttons["detail.hero"]` が見つからなかった）: 同じ名前の要素の種類と枠を失敗の文に出す
        let anyHero = app.descendants(matching: .any).matching(identifier: "detail.hero")
        _ = anyHero.firstMatch.waitForExistence(timeout: 10)
        let heroProbe = anyHero.allElementsBoundByIndex.map { "type=\($0.elementType.rawValue) frame=\($0.frame) label=\($0.label)" }
        print("measured detailHero \(heroProbe)")
        XCTAssertTrue(hero.waitForExistence(timeout: 5), "写真の詳細の写真が Button として無い（同じ名前の要素: \(heroProbe)）")
        // いいね済みなら一度外してから（2回たたくのは付けるだけ・外さない）。段は題・作者の下なので送って押し、写真まで戻す
        waitForPredicate(like, "value != ''", timeout: 10)
        if like.isSelected {
            reveal(like, in: app, "いいね")
            like.tap()
            XCTAssertTrue(waitForPredicate(like, "selected == false"), "いいねを外せない")
            var backs = 0
            while !hero.isHittable, backs < 6 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
                waitUntilStill(hero, timeout: 1, stablePolls: 2, hittable: true)
                backs += 1
            }
            XCTAssertTrue(hero.isHittable, "写真まで戻せない")
        }
        hero.doubleTap()
        XCTAssertTrue(waitForPredicate(like, "selected == true", timeout: 10), "写真を2回たたいても、いいねが付かない")
        XCTAssertFalse(app.buttons["viewer.close"].firstMatch.waitForExistence(timeout: 2),
                       "2回たたいたら大きく見る画面が開いた")
        // もう一度2回たたいても外れない
        hero.doubleTap()
        XCTAssertTrue(holdsFor(seconds: 2) { like.isSelected }, "2回たたき直したら、いいねが外れた")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "A1-写真の詳細（2回たたいていいね）"
        shot.lifetime = .keepAlways
        add(shot)
        // 1回押すと大きく見る
        hero.tap()
        XCTAssertTrue(app.buttons["viewer.close"].firstMatch.waitForExistence(timeout: 10), "1回押しても大きく見る画面が開かない")
    }

    /// A4: **ログインしていなくてもフォローが出る。** いいねを押すと登録の側でログインの画面が開き、
    /// ログインできたら押したいいねまで済む（押し直さない）
    func testSignedOutLikeFinishesAfterSignIn() {
        let app = launch()
        _ = signOutToForm(app)
        openFirstFeedPhoto(app)
        XCTAssertTrue(app.buttons["photo.follow"].firstMatch.waitForExistence(timeout: 10),
                      "ログインしていない人の写真の詳細にフォローが無い")
        let like = app.buttons["photo.like"].firstMatch
        XCTAssertFalse(like.isSelected, "ログインしていないのにいいね済み")
        like.tap()
        XCTAssertTrue(app.staticTexts["登録すると、いいねできます"].firstMatch.waitForExistence(timeout: 10),
                      "いいねを押しても登録の側のログインの画面が開かない")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "A4-いいねから登録の画面"
        shot.lifetime = .keepAlways
        add(shot)
        switchToLoginAndSignIn(app)
        XCTAssertTrue(app.staticTexts["登録すると、いいねできます"].firstMatch.waitForNonExistence(timeout: 30),
                      "ログインしてもログインの画面が閉じない")
        XCTAssertTrue(waitForPredicate(like, "selected == true", timeout: 20), "ログインしても、押したいいねが済んでいない（押し直しが要る）")
    }

    /// 大きく見る画面でも、ログインしていない人にハートが出て、押すと登録の側のログインの画面が開く（2026-12-28）
    func testSignedOutViewerHeartAsksToSignIn() {
        let app = launch()
        _ = signOutToForm(app)
        openFirstFeedPhoto(app)
        let hero = app.buttons["detail.hero"].firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 15), "写真の詳細の写真が押せない")
        hero.tap()
        let heart = app.buttons["viewer.like"].firstMatch
        XCTAssertTrue(heart.waitForExistence(timeout: 10), "ログインしていないと、大きく見る画面にハートが無い")
        heart.tap()
        XCTAssertTrue(app.staticTexts["登録すると、いいねできます"].firstMatch.waitForExistence(timeout: 10),
                      "ハートを押しても登録の側のログインの画面が開かない")
    }

    /// ホームの「登録するとできること」の「写真を載せる」から入ると、押し直さずに写真の一覧が開く（2026-12-25・`SignUpNextStep`）
    func testHomeBenefitOpensLibraryAfterSignIn() {
        let app = launch()
        _ = signOutToForm(app)
        tab(app, 0)
        let card = app.buttons["home.signUpBenefit.post"].firstMatch
        reveal(card, in: app, "「写真を載せる」の札", pushes: 24)
        card.tap()
        XCTAssertTrue(app.staticTexts["登録すると、写真を載せられます"].firstMatch.waitForExistence(timeout: 10),
                      "札を押しても登録の側のログインの画面が開かない")
        switchToLoginAndSignIn(app)
        // 写真の許可の前なら許可の行、許可のあとならカメラのマスが出る
        let library = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["post.library.allow", "post.library.camera"])).firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 25), "ログインしても、押した札の写真の一覧が開かない")
    }

    /// 登録の側で開いたログインの画面を、ログインの側に替えて見本の認証で入る
    private func switchToLoginAndSignIn(_ app: XCUIApplication) {
        // 2026-11-23: 枠つきの「ログインに戻る」をやめ、切り替えの一行（「アカウントをお持ちの方は ログイン」）に
        let back = app.buttons["signin.switch"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "登録の画面に切り替えの一行（ログイン）が無い")
        back.tap()
        let email = app.textFields["signin.email"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 5), "メールアドレスの欄が無い")
        enter(Self.previewEmail, into: email, "メールアドレスの欄")
        let password = app.secureTextFields["signin.password"].firstMatch
        XCTAssertTrue(password.waitForExistence(timeout: 5), "パスワードの欄が無い")
        enter(Self.previewPassword, into: password, "パスワードの欄")
        let submit = app.buttons["signin.submit"].firstMatch
        XCTAssertTrue(waitForPredicate(submit, "enabled == true", timeout: 5), "入れてもログインが押せない")
        submit.tap()
    }

    /// マップで名前を打ち間違えても、「もしかして」を1回押せばその所の札が開く（2026-12-26・`MapDidYouMean`）
    func testMapDidYouMeanOpensSpotCard() {
        let app = launch()
        tab(app, 3)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.alerts.firstMatch.waitForExistence(timeout: 5) {
            springboard.alerts.firstMatch.buttons.element(boundBy: 0).tap()
        }
        let field = app.textFields["map.search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "マップの探す欄が無い")
        enter("兼六縁", into: field, "マップの探す欄")
        let row = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "map.didYouMean", "兼六園")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25), "打ち間違えても「もしかして」に兼六園が出ない")
        XCTAssertGreaterThanOrEqual(row.frame.height, 44, "「もしかして」の行の当たりが 44pt 未満")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "マップのもしかして"
        shot.lifetime = .keepAlways
        add(shot)
        row.tap()
        let card = app.descendants(matching: .any).matching(identifier: "map.officialCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "「もしかして」を押しても観光スポットの札が開かない")
        XCTAssertEqual(field.value as? String, "兼六園", "欄の字が直っていない")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "札がキーボードの裏に隠れる")
    }

    /// A7・A9: 一覧は地図の下の「リストで見る」（2026-12-11 札 #875 の案4）。「このエリアを検索」は地図を動かした後だけ。
    /// 観光スポットの札に「行きたい」があり、押すと入る。札の × は無く、地図を押すと閉じる
    func testMapSpotCardWishAndTapMapToClose() {
        if #available(iOS 16.4, *) {
            XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 33.17, longitude: 131.18))
        }
        let app = launch()
        // ログインしていない人で見る（行きたい場所は端末に残るだけ・見本の通信は保存の口を持たない）
        _ = signOutToForm(app)
        tab(app, 3)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.alerts.firstMatch.waitForExistence(timeout: 5) {
            let alert = springboard.alerts.firstMatch
            let allow = ["アプリの使用中は許可", "Allow While Using App", "1度だけ許可", "Allow Once"]
                .map { alert.buttons[$0] }.first { $0.exists }
            (allow ?? alert.buttons.element(boundBy: 0)).tap()
        }
        // 2026-12-11（札 #875 の案4）: 上の「地図 / スポット / リスト」の札はやめ、地図の下の「リストで見る」にまとめた
        let listButton = app.buttons["map.listButton"].firstMatch
        XCTAssertTrue(listButton.waitForExistence(timeout: 20), "マップの「リストで見る」が無い")
        XCTAssertEqual(listButton.label, "リストで見る")
        XCTAssertFalse(app.buttons["map.mode.list"].firstMatch.exists, "上の切り替えの札が残っている")
        XCTAssertTrue(holdsFor(seconds: 3) { !app.buttons["map.searchArea"].firstMatch.exists },
                      "地図を動かす前から「このエリアを検索」が出ている")

        let field = app.textFields["map.search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "マップの探す欄が無い")
        enter("鍋ヶ滝\n", into: field, "マップの探す欄")
        let pin = app.buttons["鍋ヶ滝"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 20), "「鍋ヶ滝」と打っても観光スポットのピンが出ない")
        waitUntilStill(pin, timeout: 3)
        pin.tap()
        let card = app.descendants(matching: .any).matching(identifier: "map.officialCard").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "ピンを押しても観光スポットの札が出ない")
        XCTAssertFalse(card.buttons["閉じる"].exists, "札に × が残っている")
        let wish = app.buttons["map.officialCard.wish"].firstMatch
        // 調べ（2026-11-16 run 1419 で見つからないか押せなかった）: 有無・押せるか・枠と札の枠・同じ名前の要素を失敗の文に出す
        let wishExists = wish.waitForExistence(timeout: 5)
        let anyWish = app.descendants(matching: .any).matching(identifier: "map.officialCard.wish").allElementsBoundByIndex
            .map { "type=\($0.elementType.rawValue) frame=\($0.frame)" }
        let wishProbe = "exists=\(wishExists) hittable=\(wishExists && wish.isHittable) frame=\(wish.frame) card=\(card.frame) "
            + "window=\(app.windows.firstMatch.frame) any=\(anyWish) cardButtons=\(card.buttons.allElementsBoundByIndex.map { "\($0.identifier)|\($0.label)|\($0.frame)" })"
        print("measured mapCardWish \(wishProbe)")
        XCTAssertTrue(wishExists && wish.isHittable, "札に「行きたい」が無いか押せない（\(wishProbe)）")
        XCTAssertTrue(app.buttons["map.officialCard.directions"].firstMatch.exists, "札に「経路」が無い")
        XCTAssertTrue(app.buttons["map.officialCard.open"].firstMatch.exists, "札に「スポットを見る」が無い")
        print("measured mapCard wish=\(wish.frame) directions=\(app.buttons["map.officialCard.directions"].firstMatch.frame) open=\(app.buttons["map.officialCard.open"].firstMatch.frame)")
        XCTAssertGreaterThanOrEqual(wish.frame.height, 44, "「行きたい」の当たりが 44pt 未満")
        let wantedBefore = wish.isSelected
        wish.tap()
        XCTAssertTrue(waitForPredicate(wish, "selected == %@", [!wantedBefore], timeout: 10), "「行きたい」を押しても入らない")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "A7-地図の観光スポットの札（行きたい）"
        shot.lifetime = .keepAlways
        add(shot)
        wish.tap()
        XCTAssertTrue(waitForPredicate(wish, "selected == %@", [wantedBefore], timeout: 10), "もう一度押しても「行きたい」が戻らない")

        // 地図の空いている所（ピンの上 150pt）を押すと札が閉じる
        let empty = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: pin.frame.midX, dy: max(pin.frame.midY - 150, 260)))
        empty.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "地図を押しても札が閉じない")
        // ピンを押し直すと、また開く（押したそばから閉じない）
        pin.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 10), "ピンを押し直しても札が開かない")
        XCTAssertTrue(holdsFor(seconds: 1.5) { card.exists }, "ピンを押して開いた札が、すぐ閉じた")
        // 札の名前がボタンに付いていない（入れ物にして読み上げの「閉じる」を足した後も、行きたいが名前で見つかる）
        XCTAssertTrue(wish.waitForExistence(timeout: 5), "読み上げの閉じるを足したら、札の「行きたい」の名前が消えた")

        // 地図を2回たたいて寄せても札は閉じない（1回目で閉じる予約、2回目で取り消す）
        let probe = app.descendants(matching: .any).matching(identifier: "map.cardCloseProbe").firstMatch
        // 🔴 **iOS が2回押しと認めた回だけで確かめる**（2026-11-18 run 1454: シミュレーターの2回たたきが、iOS の2回押しに
        // ならなかった——2回押しの合図 double が増えず、1回押しが2回届いた。iOS から見て2回の別々の押しなので、札が閉じるのは
        // 決まりどおり）。認められなかった回は札を開き直して、3回までたたき直す。gapMs は2回の押しの合図の間（ms）
        func doubles(_ value: String) -> Int {
            guard let range = value.range(of: #"double=(\d+)"#, options: .regularExpression) else { return -1 }
            return Int(value[range].dropFirst("double=".count)) ?? -1
        }
        var recognized = false
        var attempts: [String] = []
        for attempt in 1...3 {
            if !card.exists {
                pin.tap()
                XCTAssertTrue(card.waitForExistence(timeout: 10), "ピンを押し直しても札が開かない（たたき直し \(attempt) 回目）")
                waitUntilStill(card, timeout: 2)
            }
            let probeBefore = (probe.value as? String) ?? "(なし)"
            empty.doubleTap()
            // 2回たたきと分かるのは、2回押しの数（`doubles`）が増えたとき。1回押しの数だけ先に変わっても返さない
            pollUntil(timeout: 1.5) { doubles((probe.value as? String) ?? "(なし)") > doubles(probeBefore) }
            let probeAfter = (probe.value as? String) ?? "(なし)"
            let line = "attempt=\(attempt) before=\(probeBefore) after=\(probeAfter) cardExists=\(card.exists)"
            attempts.append(line)
            print("measured mapDoubleTap \(line)")
            if doubles(probeAfter) > doubles(probeBefore) {
                recognized = true
                XCTAssertTrue(holdsFor(seconds: 1.5) { card.exists }, "地図を2回たたいて寄せたら札が閉じた（\(line)）")
                break
            }
        }
        XCTAssertTrue(recognized, "シミュレーターの2回たたきが、3回とも iOS の2回押しにならなかった（\(attempts)）")

        // 指で地図を動かすと「このエリアを検索」が出る
        empty.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "寄せた後に地図を押しても札が閉じない")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)))
        XCTAssertTrue(app.buttons["map.searchArea"].firstMatch.waitForExistence(timeout: 5),
                      "地図を動かしても「このエリアを検索」が出ない")

        // Apple の地点の札も × が無く、地図を押せば閉じる。地点が画面に無い回は数だけ残す（地図の中身は Apple 次第）
        // 地点が出始めた時点で返さない。出た数が 2 回続けて同じになるまで待つ（出なければ元の 2 秒）
        var lastFeatures = -1, sameFeatures = 0
        pollUntil(timeout: 2, what: "地図の地点の数が落ち着く") {
            let n = app.otherElements.matching(identifier: "VKPointFeature").count
            sameFeatures = (n == lastFeatures && n > 0) ? sameFeatures + 1 : 0
            lastFeatures = n
            return sameFeatures >= 2
        }
        let window = app.windows.firstMatch.frame
        let features = app.otherElements.matching(identifier: "VKPointFeature").allElementsBoundByIndex
            .filter { $0.isHittable && $0.frame.minY > window.minY + 220 && $0.frame.maxY < window.maxY - 260 }
        print("measured mapPlaceFeatures count=\(features.count) frames=\(features.prefix(5).map(\.frame))")
        if let feature = features.first {
            feature.tap()
            let placeCard = app.descendants(matching: .any).matching(identifier: "map.placeCard").firstMatch
            if placeCard.waitForExistence(timeout: 8) {
                XCTAssertFalse(placeCard.buttons["閉じる"].exists, "地点の札に × が残っている")
                let away = app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: window.midX,
                                         dy: feature.frame.midY > window.midY ? feature.frame.midY - 140 : feature.frame.midY + 140))
                away.tap()
                XCTAssertTrue(placeCard.waitForNonExistence(timeout: 5), "地図を押しても地点の札が閉じない")
            } else {
                print("measured mapPlaceCard notShown afterTap=\(feature.frame)")
            }
        }
    }

    /// A10: 探すの範囲のチップは字を打ってから出る。明朝の「探す」は字を打つと畳む。
    /// 0件は「見つかりませんでした」と「地図で撮影地を探す」。
    /// 2026-12-02（札 #797・案A）: 打っている間は候補（「合う場所と観光スポットはありません」と出口）。
    /// キーボードの「検索」で送ると、今までの結果（0件の文と地図への出口・範囲のチップ）
    func testSearchHeaderAndZeroHit() {
        let app = launch()
        tab(app, 1)
        let field = app.textFields["search.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "探すの欄が無い")
        let title = app.staticTexts["search.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "頭にいる間は明朝の「探す」を出す")
        XCTAssertFalse(app.buttons["search.scope.people"].firstMatch.exists, "字を打つ前から範囲のチップが出ている")
        enter("zzzz-no-photo-result", into: field, "探すの欄")
        XCTAssertTrue(app.descendants(matching: .any)["search.suggest.empty"].firstMatch.waitForExistence(timeout: 20),
                      "打っている間に合う物が無いと言わない")
        XCTAssertTrue(app.buttons["search.suggest.empty.prefectures"].firstMatch.exists, "0件の候補に47都道府県への出口が無い")
        XCTAssertFalse(app.buttons["search.scope.people"].firstMatch.exists, "打っている間に範囲のチップを出した")
        field.typeText("\n")
        let toMap = app.buttons["search.emptyMap"].firstMatch
        XCTAssertTrue(toMap.waitForExistence(timeout: 20), "0件でも「地図で撮影地を探す」が出ない")
        XCTAssertTrue(app.buttons["search.scope.people"].firstMatch.waitForExistence(timeout: 5), "字を打っても範囲のチップが出ない")
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "字を打っても明朝の「探す」が残る")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            print("measured searchZeroHit mapMaxY=\(toMap.frame.maxY) keyboardMinY=\(keyboard.frame.minY)")
            XCTAssertLessThan(toMap.frame.maxY, keyboard.frame.minY, "「地図で撮影地を探す」がキーボードの裏にある")
        }
        XCTAssertGreaterThanOrEqual(toMap.frame.height, 44, "「地図で撮影地を探す」の当たりが 44pt 未満")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "A10-探す（0件）"
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: - 探す: 場所から探す（札 #797・2026-12-02・案A）

    /// 積んだ画面から1つ戻る（標準の戻るボタン → 左端から払う）
    private func goBack(_ app: XCUIApplication) {
        let standard = app.navigationBars.buttons["BackButton"].firstMatch
        if standard.exists, standard.isHittable {
            standard.tap()
            return
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
    }

    /// 探すから県の一覧を開く。最初の画面の札に無い月は「47都道府県から選ぶ」から
    private func openPrefecture(_ app: XCUIApplication, _ prefecture: String) {
        tab(app, 1)
        let tile = app.buttons["search.place.\(prefecture)"].firstMatch
        if tile.waitForExistence(timeout: 20), tile.isHittable {
            tile.tap()
        } else {
            let all = app.buttons["search.prefectures"].firstMatch
            XCTAssertTrue(all.waitForExistence(timeout: 10), "「47都道府県から選ぶ」が無い")
            reveal(all, in: app, "「47都道府県から選ぶ」")
            all.tap()
            let grid = app.buttons["prefectures.tile.\(prefecture)"].firstMatch
            XCTAssertTrue(grid.waitForExistence(timeout: 15), "47都道府県の画面に\(prefecture)の札が無い")
            grid.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["placeList.header"].firstMatch.waitForExistence(timeout: 30),
                      "\(prefecture)の札を押しても県の一覧が開かない")
    }

    /// **探す → 北海道 → 冬 → 観光スポット → 行きたい → 戻る**（札 #797）。
    /// 戻ったら、選んだ季節のチップと見ていた行がそのまま。行きたいは「行きたい場所に入れました」と「見る」、
    /// もう一度押すと「元に戻す」（確かめのダイアログは出さない）
    func testSearchPlaceToWishAndBack() {
        let app = launch()
        // ログインしていない人で見る（行きたい場所は端末に残るだけ・見本の通信は保存の口を持たない。地図の札の試験と同じ・回 2080）
        _ = signOutToForm(app)
        openPrefecture(app, "北海道")
        let row = app.buttons.matching(identifier: "placeList.row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "北海道の一覧に観光スポットが並ばない")
        let winter = app.buttons["placeList.chip.season.winter"].firstMatch
        XCTAssertTrue(winter.waitForExistence(timeout: 10), "冬のチップが無い（冬の案内がある観光スポットが0件？）")
        winter.tap()
        XCTAssertTrue(waitForPredicate(winter, "isSelected == true", timeout: 5), "冬のチップを押しても選ばれない")
        let picked = app.buttons.matching(identifier: "placeList.row").firstMatch
        XCTAssertTrue(picked.waitForExistence(timeout: 10), "冬で絞ると行が無い")
        let name = picked.label
        picked.tap()

        let wish = app.buttons["spot.official.wish"].firstMatch
        XCTAssertTrue(wish.waitForExistence(timeout: 20), "観光スポットの頁に「行きたい」が無い")
        wish.tap()
        let added = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "行きたい場所に入れました")).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 10), "「行きたい場所に入れました」と知らせない")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'toast.action' AND label == '見る'")).firstMatch.exists,
                      "知らせに「見る」が無い")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "探す-行きたい（入れた）"
        shot.lifetime = .keepAlways
        add(shot)
        // もう一度押すと外れ、「元に戻す」（ダイアログは出さない）
        wish.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'toast.undo' AND label == '元に戻す'"))
            .firstMatch.waitForExistence(timeout: 10), "外したのに「元に戻す」が無い")
        XCTAssertEqual(app.alerts.count, 0, "確かめのダイアログを出した")

        goBack(app)
        XCTAssertTrue(app.descendants(matching: .any)["placeList.header"].firstMatch.waitForExistence(timeout: 10), "一覧に戻らない")
        XCTAssertTrue(app.buttons["placeList.chip.season.winter"].firstMatch.isSelected, "戻ったら冬のチップが外れた")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'placeList.row' AND label BEGINSWITH %@", name))
            .firstMatch.exists, "戻ったら見ていた行が無い")

        // 一覧の行の旗だけを押す: 頁は開かず、その場で「行きたい」に入る。もう一度押すと外れる（2026-12-22）
        let flag = app.buttons.matching(identifier: "spotRow.wish").firstMatch
        XCTAssertTrue(flag.waitForExistence(timeout: 10), "一覧の行に「行きたい」の旗が無い")
        flag.tap()
        XCTAssertTrue(waitForPredicate(flag, "value == '保存済み'", timeout: 10), "旗を押しても入らない")
        XCTAssertFalse(app.buttons["spot.official.wish"].firstMatch.exists, "旗を押したのに観光スポットの頁が開いた")
        flag.tap()
        XCTAssertTrue(waitForPredicate(flag, "value == '未保存'", timeout: 10), "もう一度押しても外れない")
    }

    // MARK: - 測り用の枝だけ: 県の一覧から頁を開く所のくり返し（2026-12-27・main に入れない）

    /// 1周: 起動 → 北海道 → 冬 → いちばん上の行 → 「行きたい」が出るまで。毎回起動し直す（固まった2回とも、起動して最初に
    /// 頁を開いた時だった）。5つの形（`PlaceListForm`）を B C D E F の3回と B C D の18周で回す。押してから一覧の body が
    /// 50回を超えたら描き直しの輪、30秒を超えたら固まりと数え、45秒で止める。
    /// 17分たったら次の周を始めない（1本の上限は20分）。数はアプリが書くファイルから読む。**測るだけで、輪では落とさない**
    func testPlaceListOpenLoop() {
        executionTimeAllowance = 1200
        continueAfterFailure = true
        let started = Date()
        var order = PlaceListForm.order
        var rounds: [PlaceListRound] = []
        var variable = PlaceListForm.layoutsVariable
        while Date().timeIntervalSince(started) < 17 * 60, rounds.count < order.count {
            let round = placeListRound(rounds.count + 1, order[rounds.count], variable: variable)
            rounds.append(round)
            print("measured [placeLoop] \(round.line) 経過=\(Int(Date().timeIntervalSince(started)))s")
            for line in round.details { print("measured [placeLoop] 周=\(round.number) 形=\(round.form.rawValue) \(line)") }
            fflush(nil)
            // 1周目で、切り替えの変数の名前が現物にあるかを見る。読めたのに無ければ、C の番は B と D に分ける
            guard rounds.count == 1, let names = round.layoutNames else { continue }
            if let found = names.first(where: { $0.hasSuffix("ASYNC_LAYOUTS") && !$0.contains(" ") }) {
                variable = found
            } else {
                order = PlaceListForm.withoutC(order)
                print("measured [placeLoop] 変数の名前が無いので、C の4周は B と D に2周ずつ回す")
            }
        }
        for form in PlaceListForm.allCases {
            let group = rounds.filter { $0.form == form }
            let reached = group.filter { $0.openMs != nil }
            let opened = group.compactMap(\.answeredMs).sorted()
            print("measured [placeLoop] まとめ 形=\(form.rawValue)（\(form.title)） 周=\(group.count) 押せた=\(reached.count) 開けた=\(opened.count) "
                  + "輪=\(group.filter(\.looped).count) 固まり=\(group.filter(\.hung).count) 止めた=\(group.filter(\.killed).count) "
                  + "押してからの一覧=\(reached.map { $0.added("list") }) 押す前の行=\(reached.map { $0.before("row") }) "
                  + "押す前の一覧の同じ=\(reached.map { $0.before("e.list.same") }) "
                  + "開くまで 中央=\(opened.isEmpty ? -1 : opened[opened.count / 2])ms 最長=\(opened.last ?? -1)ms")
        }
        XCTAssertTrue(rounds.contains { $0.openMs != nil }, "1周も頁を開く所まで行けず、何も測れていない")
    }

    private func placeListRound(_ number: Int, _ form: PlaceListForm, variable: String) -> PlaceListRound {
        let path = ScreenshotTests.mainSamplePath("placeLoop\(number)")
        let notes = ScreenshotTests.mainSamplePath("placeLoop\(number)-notes")
        let arguments = form.arguments + ["-JPMainSampleFile", path, "-JPPlaceListNotes", notes]
        let environment = form == .c ? [variable: "0"] : [:]
        var round = PlaceListRound(number: number, form: form, path: path, notesPath: notes)
        // 見張りは起動の前から（F は起動のあと、試験が画面に触らない）
        let watch = PlaceListWatch(number: number, path: path)
        let app = form == .f ? launchUntouched(arguments) : launch(arguments, environment: environment)
        defer { JPAppClose.close(app) }
        watch.start(pid: JPAppClose.processID(of: app))
        defer { watch.stop() }
        /// 行を押す所まで行けなかった周（そこまでの数だけ残す）
        func unopened() -> PlaceListRound {
            round.finish(killed: watch.killed)
            return round
        }
        if form == .f {
            // アプリが自分で開くまで待つ（起動 → 8秒 → 探す → 4秒 → 北海道 → 4秒 → 冬 → 4秒 → 行）
            for step in ["searchBody", "list", "open"] {
                let reached = pollUntil(timeout: 25, interval: 0.5, what: "アプリが自分で \(step) まで進む") {
                    PlaceListRound.read(path).lines.last?.counts[step] != nil
                }
                guard reached else { return unopened() }
            }
        } else {
            openPrefecture(app, "北海道")
            let winter = app.buttons["placeList.chip.season.winter"].firstMatch
            guard winter.waitForExistence(timeout: 25) else { return unopened() }
            winter.tap()
            guard waitForPredicate(winter, "isSelected == true", timeout: 15) else { return unopened() }
            let picked = app.buttons.matching(identifier: "placeList.row").firstMatch
            guard picked.waitForExistence(timeout: 20) else { return unopened() }
            picked.tap()
            _ = app.buttons["spot.official.wish"].firstMatch.waitForExistence(timeout: 20)
        }
        guard PlaceListRound.read(path).open != nil else { return unopened() }
        // 開くまで見る。開かなければ、見張りが押してから45秒で止める（見張れないときも60秒でやめる）
        let waiting = Date()
        while !watch.killed, PlaceListRound.read(path).answered == nil, Date().timeIntervalSince(waiting) < 60 {
            pollUntil(timeout: 5, interval: 0.5, what: "固まりが解ける") { watch.killed || PlaceListRound.read(path).answered != nil }
        }
        // 開いたあとの描き直しも数えるために、2秒ぶん待ってから読む
        pollUntil(timeout: 10, interval: 0.5, what: "頁が開いて2秒たつ") {
            let now = PlaceListRound.read(path)
            guard let answered = now.answered, let last = now.lines.last else { return watch.killed }
            return watch.killed || last.t >= answered + 2000
        }
        // 輪の周は、別の糸が `_printChanges` の答え（見つけて1秒後）を書き終えるまで待つ
        round.finish(killed: watch.killed)
        if round.looped {
            pollUntil(timeout: 10, interval: 0.5, what: "理由を書き終える") { watch.killed || round.notes.contains { $0.hasPrefix("理由") } }
        }
        // 塞ぎの終わり（押して15秒後）まで見る: やめた後に == が呼ばれ始めるか
        if form.starves, round.looped {
            pollUntil(timeout: 20, interval: 0.5, what: "塞ぎが終わる") {
                watch.killed || (PlaceListRound.read(path).lines.last?.counts["starve"]?.last ?? 0) > 0
            }
        }
        round.finish(killed: watch.killed)
        return round
    }

    /// 起動だけして、同意もタブも押さない（F・アプリが自分で開く）。同意と「新しくなったこと」は済んだことにして渡す
    private func launchUntouched(_ extra: [String]) -> XCUIApplication {
        let app = configuredApp(extra)
        app.launchArguments += ["-legal.consent.version", "2", "-whatsNew.seenVersion", "999.0.0"]
        app.launch()
        return app
    }

    /// 跳ぶチップの帯を左へ送り、`chip` を画面の中へ出す（押さない）。送った回数を返す。
    /// 画面の外のチップは `isHittable` が落ちる（回 2080）ので、枠で見る
    private func bringChipOnScreen(_ chip: XCUIElement, _ app: XCUIApplication, identifiers: String) -> Int {
        let width = app.windows.firstMatch.frame.width
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", identifiers))
        var pushes = 0
        while chip.frame.maxX > width, pushes < 5 {
            // 画面の中にあるチップの上で左へ払う（帯ごと送る）
            if let visible = chips.allElementsBoundByIndex.first(where: { $0.frame.minX >= 0 && $0.frame.maxX <= width }) {
                let start = visible.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -200, dy: 0)))
            }
            waitUntilStill(chip, timeout: 1)
            pushes += 1
        }
        // 帯が止まってから押す（流れている帯への1回目の指は、帯を止めるだけでボタンに届かない）
        waitUntilStill(chip, timeout: 2)
        return pushes
    }

    /// **探す → 海外の国と地域から選ぶ → アジアへ跳ぶ → 台湾 → 種類で絞る → 地図で見る**（2026-12-23）。
    /// 海外は「47都道府県」の中に入れず、探すの「場所から探す」に別の入口を持つ（札 #1057）。
    /// 国の札は「国の名前、観光スポット◯件」と読み、国の一覧は「観光スポット一覧」と種類のチップを持つ
    func testOverseasCountries() {
        let app = launch()
        tab(app, 1)
        let countries = app.buttons["search.countries"].firstMatch
        XCTAssertTrue(countries.waitForExistence(timeout: 20), "「海外の国と地域から選ぶ」が無い")
        reveal(countries, in: app, "「海外の国と地域から選ぶ」")
        attach(app, "海外-探すの入口")
        countries.tap()

        let header = app.descendants(matching: .any)["countries.header"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 15), "国の一覧が開かない")
        let europe = app.buttons["countries.jump.ヨーロッパ"].firstMatch
        XCTAssertTrue(europe.waitForExistence(timeout: 15), "地域へ跳ぶチップが無い")
        XCTAssertTrue(europe.isSelected, "開いたときにヨーロッパのチップに印が無い")
        let france = app.buttons["countries.tile.フランス"].firstMatch
        XCTAssertTrue(france.waitForExistence(timeout: 10), "フランスの札が無い")
        XCTAssertTrue(france.label.hasPrefix("フランス、観光スポット") && france.label.hasSuffix("か所"), "札の読み上げ: \(france.label)")
        attach(app, "海外-国の一覧")

        let asia = app.buttons["countries.jump.アジア"].firstMatch
        _ = bringChipOnScreen(asia, app, identifiers: "countries.jump.")
        asia.tap()
        let taiwan = app.buttons["countries.tile.台湾"].firstMatch
        XCTAssertTrue(waitUntilStill(taiwan, timeout: 10, hittable: true), "アジアのチップで台湾の札へ跳ばない")
        XCTAssertTrue(waitForPredicate(asia, "isSelected == true", timeout: 5), "アジアのチップに印が移らない")
        taiwan.tap()

        let place = app.descendants(matching: .any)["placeList.header"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 20), "台湾の札を押しても一覧が開かない")
        XCTAssertTrue(waitForPredicate(place, "label CONTAINS '観光スポット一覧'", timeout: 10), "頭に「観光スポット一覧」が無い: \(place.label)")
        let rows = app.buttons.matching(identifier: "placeList.row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 20), "台湾の一覧に行が無い")
        attach(app, "海外-国の画面（台湾）")
        // 種類のチップ（「すべて」の次）で絞る
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'placeList.chip.'"))
        XCTAssertGreaterThan(chips.count, 2, "種類のチップが並ばない")
        XCTAssertTrue(chips.element(boundBy: 0).isSelected, "「すべて」が選ばれていない")
        let kind = chips.element(boundBy: 1)
        let kindName = kind.label
        kind.tap()
        XCTAssertTrue(waitForPredicate(kind, "isSelected == true", timeout: 5), "種類のチップを押しても選ばれない")
        XCTAssertTrue(waitForPredicate(rows.firstMatch, "label CONTAINS %@", [kindName], timeout: 10),
                      "「\(kindName)」で絞ったのに、ほかの種類の行が先頭: \(rows.firstMatch.label)")
        app.buttons["placeList.map"].firstMatch.tap()
        XCTAssertTrue(waitUntilGone(rows.firstMatch, timeout: 10), "「地図で見る」で地図が開かない")
        attach(app, "海外-国の地図（種類で絞った）")
    }

    /// 画面の絵を残す
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// **47都道府県 → 地方のチップ「沖縄」→ 沖縄県 → 一覧**。流すと今の地方のチップに印が移る（札 #797）
    func testPrefectureGridJumpsToOkinawa() {
        let app = launch()
        tab(app, 1)
        let all = app.buttons["search.prefectures"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 20), "「47都道府県から選ぶ」が無い")
        reveal(all, in: app, "「47都道府県から選ぶ」")
        all.tap()
        let hokkaido = app.buttons["prefectures.jump.北海道"].firstMatch
        XCTAssertTrue(hokkaido.waitForExistence(timeout: 15), "地方へ跳ぶチップが無い")
        XCTAssertTrue(hokkaido.isSelected, "開いたときに北海道のチップに印が無い")
        // 指で下へ流すと、印が北海道から次の地方へ移る
        for _ in 0..<3 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(waitForPredicate(hokkaido, "isSelected == false", timeout: 5), "流しても印が北海道に残る")
        // 地方のチップ「沖縄」で跳ぶ
        let okinawaChip = app.buttons["prefectures.jump.沖縄"].firstMatch
        XCTAssertTrue(okinawaChip.waitForExistence(timeout: 5))
        let pushes = bringChipOnScreen(okinawaChip, app, identifiers: "prefectures.jump.")
        let tileQuery = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'prefectures.tile.'"))
        func tilePlaces() -> [String] {
            tileQuery.allElementsBoundByIndex.map { "\($0.identifier)@\(Int($0.frame.minY))" }
        }
        // 押す前と押した後の札の位置を数で残す（回 2107、2122 で外した・CLAUDE.md の直し方）
        print("measured prefectureJump chip=\(okinawaChip.frame) pushes=\(pushes) before=\(tilePlaces())")
        okinawaChip.tap()
        let okinawa = app.buttons["prefectures.tile.沖縄県"].firstMatch
        let window = app.windows.firstMatch.frame
        // 地方の段は遅延させない並びなので、沖縄県の札は画面の外でも木にある。**画面の中に来たか**で着いたかを見る
        let onScreen = NSPredicate { _, _ in
            okinawa.exists && window.contains(CGPoint(x: okinawa.frame.midX, y: okinawa.frame.midY))
        }
        let arrived = XCTWaiter().wait(for: [expectation(for: onScreen, evaluatedWith: NSObject())], timeout: 10) == .completed
        print("measured prefectureJump arrived=\(arrived) selected=\(okinawaChip.isSelected) after=\(tilePlaces())")
        XCTAssertTrue(arrived, "沖縄のチップで沖縄県の札へ跳ばない")
        waitUntilStill(okinawa, timeout: 3)
        XCTAssertTrue(window.contains(CGPoint(x: okinawa.frame.midX, y: okinawa.frame.midY)), "沖縄県の札が画面に出ない")
        XCTAssertTrue(waitForPredicate(okinawaChip, "isSelected == true", timeout: 5), "沖縄へ跳んでも沖縄のチップに印が移らない")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "探す-47都道府県（沖縄へ跳んだ）"
        shot.lifetime = .keepAlways
        add(shot)
        okinawa.tap()
        XCTAssertTrue(app.descendants(matching: .any)["placeList.header"].firstMatch.waitForExistence(timeout: 20),
                      "沖縄県の札を押しても一覧が開かない")
    }

    /// 大きな文字では場所の札を2列にして、名前を切らない（札 #797・案の「大きな文字」）
    func testPlaceTilesTwoColumnsWithLargeText() {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"])
        tab(app, 1)
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.place.'"))
        XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 20), "場所の札が無い")
        let first = tiles.element(boundBy: 0).frame, second = tiles.element(boundBy: 1).frame
        let third = tiles.element(boundBy: 2).frame
        print("measured placeTiles large first=\(first) second=\(second) third=\(third)")
        XCTAssertEqual(first.minY, second.minY, accuracy: 1, "1段目に2枚並ばない")
        XCTAssertGreaterThan(third.minY, first.maxY - 1, "大きな文字でも3列のまま")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "探す-場所の札（大きな文字）"
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: - 人間工学の見直し（2026-11-25・案 1 と案 4）

    /// **AI に頼むを下へ引いて閉じる**（案 1）。少し引いて止めて離すと戻り（閉じない）、大きく引くと閉じる。× も残す
    func testErgo1125AskPullDownCloses() {
        // `-JPPreviewPullProbe`: 離したときの量・速さ・閉じると決めたか（`detail.pull.probe`・Mac の回 1796 で外したあとの事実取り）
        let app = launch(["-JPAskFixture", "YES", "-JPPreviewPullProbe", "YES"])
        // 試験の側の時刻（端末が起きてからの ms）。アプリの probe の `originUp` と同じ時計なので、試験の道具が画面を読んだ時刻と
        // アプリの止まり（timeline の hitch）を並べて見られる（2026-12-04 札 #837・試験の前提「読む間、アプリの合図が止まる」を数で確かめる）
        var clock: [String] = []
        func note(_ label: String) { clock.append("\(label)@\(Int((ProcessInfo.processInfo.systemUptime * 1000).rounded()))") }
        func probe() -> String {
            note("probe<")
            defer { note("probe>") }
            let element = app.descendants(matching: .any)["detail.pull.probe"].firstMatch
            return (element.exists ? element.value as? String : nil) ?? "-"
        }
        // 開いてから操作できるまで（試験の側: 押してから欄が出るまで。アプリの側: probe の timeline の open、loadEnd、hitch）
        let entry = app.buttons["header.ask"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "上の帯に「AI に頼む」が無い")
        let tapped = Date()
        note("tap<")
        entry.tap()
        note("tap>")
        let field = app.textFields["ask.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "AI に頼むの画面が開かない")
        note("field")
        let opened = probe()
        print("measured askOpen tapToFieldMs=\(Int(Date().timeIntervalSince(tapped) * 1000)) clock=\(clock) probe=\(opened)")
        XCTAssertTrue(app.buttons["ask.close"].firstMatch.exists, "左上の × を外した")
        // 少しだけ（50pt）ゆっくり引いて 1.5 秒止めて離す: 戻る（写真の詳細の `testDetailPull…` の「少し引いて離す」と同じ指）。
        // Mac の回 1798: 正規の座標どうしの引き＋0.5 秒では probe が moves=2;moveAgeMs=0;endVy=235 で、止めた指になっていなかった
        // （止めずに 235pt/秒で払った指は、写真の詳細と同じく 40 + 235 × 0.499 ≒ 157pt で閉じる＝正しい）。
        // 写真の詳細と同じ「座標からのずらし」で引き、止めた指になったか（moveAgeMs > 100・endVy=0）を先に確かめる
        // 2026-12-01〜02（AI に頼むの枝の回 2020、2025、2031、2051）: 止めた指の知らせが離す直前にまとめて届き、止めた指にならない回があった。
        // 回 2051 では3回とも、引いた直後にメインの流れの合図が 1.7〜3.1 秒止まっていた（hitchMs）。
        // 回 2066 の timeline で見ると、守りの判定（`AskGuard`）は開くときも引くときも走っていない（送るときだけ。今は裏の流れ）。
        // 長い止まり（開いた直後 3.6 秒、離した直後 2.8 秒、1字打つごとに 0.9〜2.4 秒）は、この試験が画面の要素を読みに行く
        // 時（欄を待つ、probe を読む、字を打つ）に重なっていた。
        // 2026-12-04（札 #837・回 2179 と 2181 の timeline と、試験の側の時刻 clock）: 1〜3 秒の止まりの正体は試験の道具ではなく、
        // 画面の body で行き先の札（6,043 件の台帳を読む）を作り直していたこと（描き直すたびに 0.9〜1.3 秒）。メインの外に移して、
        // 1回目で止めた指になった（moveAgeMs=1523、endVy=0）。試験の道具が押す前に画面を読む間の止まりは 100〜250ms ずつ
        // （回 2181: press< から touch までの 1.6 秒に hitch178〜242 が続く）。引き直しは残し、1回目で止めた指になることを最後に確かめる
        var small = "-"
        func number(_ key: String) -> Int? {
            small.components(separatedBy: ";").first { $0.hasPrefix(key + "=") }.flatMap { Int($0.dropFirst(key.count + 1)) }
        }
        var attempts = 0
        for attempt in 1...3 {
            attempts = attempt
            // 前の回で閉じていたら（止めた指にならず払った指で閉じた）、開き直す
            clock = []
            if attempt > 1, field.waitForNonExistence(timeout: 3) { _ = openAsk(app) }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            note("press<")
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 50)),
                        withVelocity: .slow, thenHoldForDuration: 1.5)
            note("press>")
            pollUntil(timeout: 1.5) { !field.exists }
            small = probe()
            print("measured askPull small attempt=\(attempt) clock=\(clock) probe=\(small)")
            // 捨てる回も、アプリが「閉じる」と決めたか（probe の endCloses）と、画面が本当に閉じたかが合うかを確かめる
            // （決めた値どうしを比べるのでなく、画面の結果と比べる。待ちのあとなので閉じる動きは終わっている）
            if let closes = number("endCloses") {
                XCTAssertEqual(field.exists, closes == 0, "閉じると決めた値と画面が合わない（attempt=\(attempt) probe=\(small)）")
            } else {
                XCTFail("probe が読めない（attempt=\(attempt) probe=\(small)）")
            }
            if (number("moveAgeMs") ?? 0) > 100 { break }
        }
        XCTAssertGreaterThan(number("moveAgeMs") ?? 0, 100,
                             "\(attempts) 回引き直しても、試験の指が止まってから離れていない（probe=\(small)）")
        XCTAssertEqual(attempts, 1, "1回目の指が止めた指にならず、引き直した（probe=\(small)）")
        XCTAssertEqual(number("endVy"), 0, "止めて離した指に速さが残っている（probe=\(small)）")
        XCTAssertTrue(field.exists, "少し引いて止めただけで閉じた（probe=\(small)）")
        guard field.exists else { return }
        // 大きく引く: 閉じる
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "下へ引いても AI に頼むの画面が閉じない")
        XCTAssertTrue(app.buttons["header.ask"].firstMatch.waitForExistence(timeout: 5), "閉じた後に元の画面へ戻らない")
        // 字を打つごとの時間（試験の側の1字ごとの ms と、アプリの側の timeline の key と hitch）
        let typing = openAsk(app)
        typing.tap()
        var perKey: [Int] = []
        for ch in "京都の紅葉の名所" {
            let at = Date()
            typing.typeText(String(ch))
            perKey.append(Int(Date().timeIntervalSince(at) * 1000))
        }
        waitUntilStill(typing, timeout: 1)
        print("measured askTyping perKeyMs=\(perKey) probe=\(probe())")
    }

    /// **探すの欄は下**（案 4）。下のタブのすぐ上にあり、打ち始めるとキーボードのすぐ上に乗る
    func testErgo1125SearchFieldAtBottom() {
        let app = launch()
        tab(app, 1)
        let field = app.textFields["search.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "探すの欄が無い")
        let window = app.windows.firstMatch.frame
        let tabBar = app.tabBars.firstMatch.frame
        print("measured searchField field=\(field.frame) tabBar=\(tabBar) window=\(window)")
        XCTAssertGreaterThan(field.frame.minY, window.height * 0.6, "探すの欄が画面の下に無い")
        XCTAssertLessThanOrEqual(field.frame.maxY, tabBar.minY + 1, "探すの欄が下のタブに重なる")
        XCTAssertGreaterThanOrEqual(field.frame.height, 44, "探すの欄の当たりが 44pt 未満")
        field.tap()
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: 5) {
            waitUntilStill(keyboard, timeout: 2)
            print("measured searchField typing field=\(field.frame) keyboard=\(keyboard.frame)")
            XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY + 1, "打つ間、探すの欄がキーボードの裏に隠れる")
            XCTAssertLessThan(keyboard.frame.minY - field.frame.maxY, 60, "打つ間、探すの欄がキーボードから離れている")
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Ergo1125-探す（欄は下）"
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// 測る形（測り用の枝だけ・`PlaceListProbe.Form`）
private enum PlaceListForm: String, CaseIterable {
    case b = "B", c = "C", d = "D", e = "E", f = "F"

    /// 直しの候補 D を続けて14周、そのあと今の形 B を3周（B で固まってアプリを止めると、試験ごと終わることがあるので最後）
    static let order: [PlaceListForm] = Array(repeating: .d, count: 14) + [.b, .b, .b]
    /// 型の比べ方の表をその場で作らせる変数（公開の書き起こしからの見込み。現物にあるかは1周目に見る）
    static let layoutsVariable = "AG_ASYNC_LAYOUTS"

    /// C の番を、順に B と D に替える
    static func withoutC(_ order: [PlaceListForm]) -> [PlaceListForm] {
        var turn = 0
        return order.map { form in
            guard form == .c else { return form }
            turn += 1
            return turn % 2 == 1 ? .b : .d
        }
    }

    var title: String {
        switch self {
        case .b: return "塞ぐ、比べる"
        case .c: return "塞ぐ、表をその場で作る"
        case .d: return "塞ぐ、参照1つの薄い画面"
        case .e: return "比べない、path"
        case .f: return "比べない、試験は触らない"
        }
    }

    var starves: Bool { self == .b || self == .c || self == .d }

    var arguments: [String] {
        switch self {
        case .b, .c: return ["-JPPlaceListStarve", "YES"]
        case .d: return ["-JPPlaceListStarve", "YES", "-JPPlaceListThin", "YES"]
        case .e: return ["-JPPlaceListNoCompare", "YES", "-JPPlaceListPath", "YES"]
        case .f: return ["-JPPlaceListNoCompare", "YES", "-JPPlaceListAuto", "YES"]
        }
    }
}

/// 1周の見張り（測り用の枝だけ）。記録のファイルだけを見る。輪を見つけたら `Tools/hang-sample.sh` に全部の糸の積みを取らせる行を出し、
/// 押してから45秒たっても頁が開かなければアプリを止める
private final class PlaceListWatch: @unchecked Sendable {
    private let number: Int
    private let path: String
    private let lock = NSLock()
    private var stopped = false
    private var didKill = false

    init(number: Int, path: String) {
        self.number = number
        self.path = path
    }

    var killed: Bool { lock.lock(); defer { lock.unlock() }; return didKill }
    private var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }

    func stop() { lock.lock(); stopped = true; lock.unlock() }

    func start(pid: pid_t?) {
        guard let pid else { return print("measured [placeLoop] 周=\(number) pid が分からないので見張れない") }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var asked = false
            while !isStopped {
                _ = DispatchSemaphore(value: 0).wait(timeout: .now() + 0.5) // 見張りの糸の間隔
                let now = PlaceListRound.read(path)
                guard let open = now.open, let last = now.lines.last else { continue }
                let passed = last.t - open
                if !asked, passed >= 3000, PlaceListRound.added("list", last.counts) > 50 {
                    asked = true
                    print("measured [placeLoop] 輪を見つけた 周=\(number) pid=\(pid)")
                    fflush(nil)
                }
                if now.answered == nil, passed > 45_000 {
                    lock.lock(); didKill = true; lock.unlock()
                    print("measured [placeLoop] 周=\(number) 45秒たっても開かない。アプリを止める pid=\(pid)")
                    kill(pid, SIGKILL)
                    return
                }
            }
        }
    }
}

/// くり返し1周の数（測り用の枝だけ）。時刻はどれもアプリの時計（起動からの ms）
private struct PlaceListRound {
    /// `名前:回数@初め/最後/押したあとの初め/押す前の回数`（`PlaceListProbe.summary`）
    struct Count {
        let count: Int
        let first: Int
        let last: Int
        let firstAfterOpen: Int
        let atOpen: Int

        init?(_ text: Substring) {
            let halves = text.split(separator: "@")
            guard halves.count == 2, let count = Int(halves[0]) else { return nil }
            let times = halves[1].split(separator: "/").compactMap { Int($0) }
            guard times.count == 4 else { return nil }
            self.count = count
            first = times[0]
            last = times[1]
            firstAfterOpen = times[2]
            atOpen = times[3]
        }
    }

    struct Line {
        let t: Int
        let pingMs: Int?
        let counts: [String: Count]
        let trace: PerfMainTraceLine
    }

    static let names = ["list", "row", "thin", "page", "e.list.same", "e.list.differ", "e.page.same", "e.page.differ",
                        "searchClosure", "listClosure", "host", "hostContent", "pageHost", "pageHostContent",
                        "searchBody", "pageMade", "rowAppear"]

    let number: Int
    let form: PlaceListForm
    let path: String
    let notesPath: String
    private(set) var openMs: Int?
    private(set) var wishMs: Int?
    /// 「行きたい」が出たあと、初めて主スレッドが返事をした時刻（押してからの ms）
    private(set) var answeredMs: Int?
    private(set) var longestStallMs = 0
    private(set) var killed = false
    private var counts: [String: Count] = [:]
    private var stuck: [Line] = []

    init(number: Int, form: PlaceListForm, path: String, notesPath: String) {
        self.number = number
        self.form = form
        self.path = path
        self.notesPath = notesPath
    }

    /// 押してから30秒を超えて開かなかった（開かないまま止めた分も）
    var hung: Bool { openMs != nil && (answeredMs ?? Int.max) > 30_000 }
    /// 描き直しの輪（押してから一覧の body が50回を超えた）
    var looped: Bool { added("list") > 50 }

    func before(_ name: String) -> Int { counts[name]?.atOpen ?? 0 }
    func added(_ name: String) -> Int { Self.added(name, counts) }
    static func added(_ name: String, _ counts: [String: Count]) -> Int { counts[name].map { $0.count - $0.atOpen } ?? 0 }

    /// アプリの別の糸が書いた記録（`PlaceListProbe.writeNotes`）
    var notes: [String] {
        ((try? String(contentsOfFile: notesPath, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    /// 現物にある `…_LAYOUTS` の名前。読めなかったら nil（無いとは言えない）
    var layoutNames: [String]? {
        guard let line = notes.first(where: { $0.hasPrefix("ag ") }), !line.contains("読めた=0 "),
              let names = line.components(separatedBy: "名前=").last?.components(separatedBy: " 環境=").first else { return nil }
        return names.components(separatedBy: ",")
    }

    static func read(_ path: String) -> (lines: [Line], open: Int?, wish: Int?, answered: Int?) {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n").compactMap { raw -> Line? in
            guard let trace = PerfMainTraceLine(String(raw)) else { return nil }
            var counts: [String: Count] = [:]
            let field = trace.raw.components(separatedBy: " | ")[0].split(separator: " ").first { $0.hasPrefix("body=") } ?? ""
            for pair in field.dropFirst(5).split(separator: ",") {
                let parts = pair.split(separator: ":")
                if parts.count == 2, let count = Count(parts[1]) { counts[String(parts[0])] = count }
            }
            return Line(t: trace.timelineMs, pingMs: trace.pingMs, counts: counts, trace: trace)
        }
        let open = lines.last?.counts["open"]?.first
        guard let wish = lines.last?.counts["wish"]?.first else { return (lines, open, nil, nil) }
        let answer = lines.first { $0.t >= wish && $0.pingMs != nil }
        return (lines, open, wish, answer.map { $0.t + ($0.pingMs ?? 0) })
    }

    mutating func finish(killed: Bool) {
        self.killed = killed
        let read = Self.read(path)
        counts = read.lines.last?.counts ?? [:]
        guard let open = read.open else { return }
        openMs = open
        wishMs = read.wish.map { $0 - open }
        answeredMs = read.answered.map { $0 - open }
        let later = read.lines.filter { $0.t >= open }
        var lastAnswer = open
        for line in later {
            guard let ping = line.pingMs else { continue }
            longestStallMs = max(longestStallMs, line.t + ping - lastAnswer)
            lastAnswer = line.t + ping
        }
        if let last = later.last { longestStallMs = max(longestStallMs, last.t - lastAnswer) }
        stuck = later.filter { $0.trace.isSlow }
    }

    /// 1行のまとめ
    var line: String {
        func ms(_ value: Int?) -> String { value.map { "\($0)ms" } ?? "無し" }
        let result = openMs == nil ? "押すまで行けず" : hung ? "固まり" : looped ? "輪のあと開いた" : answeredMs == nil ? "開かない" : "開いた"
        let starve = counts["starve"]
        let environment = notes.first { $0.hasPrefix("ag ") }?.components(separatedBy: " 環境=").last ?? "不明"
        return "周=\(number) 形=\(form.rawValue)（\(form.title)） 塞ぎ=\(starve?.count ?? 0)本 変数=\(environment) 結果=\(result) "
            + "行きたい=\(ms(wishMs)) 返事=\(ms(answeredMs)) 最長の止まり=\(longestStallMs)ms 止めた=\(killed) "
            + "押す前[" + Self.names.map { "\($0)=\(before($0))" }.joined(separator: " ") + "] "
            + "押してから[" + Self.names.map { "\($0)+\(added($0))" }.joined(separator: " ") + "]"
    }

    /// 2行目から: 時刻、アプリが書いた記録、輪の周は主スレッドの積みと増え方
    var details: [String] {
        var out: [String] = []
        if let openMs {
            // 押した時刻を0にした時刻（マイナスは押す前）
            func at(_ value: Int?) -> String { value.map { $0 == 0 ? "無し" : "\($0 - openMs)ms" } ?? "無し" }
            let events = ["e.list.same", "e.page.same", "list", "thin", "host", "pageHost", "searchClosure"].map { name in
                let count = counts[name]
                return "\(name) 初め=\(at(count?.first)) 押したあとの初め=\(at(count?.firstAfterOpen)) 最後=\(at(count?.last))"
            }
            let low = counts["low"]
            out.append("時刻 塞ぎ 始め=\(at(counts["starve"]?.first)) 終わり=\(at(counts["starve"]?.last)) / "
                       + "低い優先度の待ち 押す前=\(low?.first ?? 0)ms 押したあと=\(low?.count ?? 0)ms / " + events.joined(separator: " / "))
        }
        out += notes
        let off = counts.keys.filter { $0.hasPrefix("off.") }.sorted()
        if !off.isEmpty { out.append("主スレッドの外 " + off.map { "\($0)=\(counts[$0]?.count ?? 0)" }.joined(separator: " ")) }
        guard hung || looped else { return out }
        var stacks: [String: Int] = [:]
        for line in stuck {
            let own = line.trace.frames.filter { $0.hasPrefix("JourneyPhoto") }.prefix(6).map { String($0.prefix(120)) }
            stacks[(line.trace.frames.prefix(2).map { String($0.prefix(90)) } + ["…"] + own).joined(separator: " ; "), default: 0] += 1
        }
        for (stack, count) in stacks.sorted(by: { $0.value > $1.value }).prefix(15) { out.append("標本 \(count)回 \(stack)") }
        // 輪の間の増え方（どの型から順に止まったか）
        for line in stuck.enumerated().filter({ $0.offset % 10 == 0 }).map(\.element).prefix(16) {
            out.append("途中 押してから\(line.t - (openMs ?? 0))ms " + Self.names.filter { line.counts[$0] != nil }
                .map { "\($0)+\(Self.added($0, line.counts))" }.joined(separator: " "))
        }
        return out
    }
}
