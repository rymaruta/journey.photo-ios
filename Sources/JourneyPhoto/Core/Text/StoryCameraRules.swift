import Foundation

/// ストーリーを撮る入口の決まり（アイコン長押しの「ストーリーを撮る」と、写真の許可の段）。
/// 画面から出しておく——Linux の `swift test` で確かめられるように。
enum StoryCameraRules {

    // MARK: - 写真の許可

    /// 写真ライブラリの許可（`PHAuthorizationStatus` を画面の外で扱える形に）
    enum LibraryAccess: Equatable {
        case authorized, limited, denied, restricted, notDetermined

        /// 読める広さ（0 読めない、1 一部、2 全部）。撮影地の候補を、広がったときだけ探し直すのに比べる
        var breadth: Int {
            switch self {
            case .authorized: return 2
            case .limited: return 1
            case .denied, .restricted, .notDetermined: return 0
            }
        }
    }

    /// 「写真から選ぶ」でカメラを閉じたあと、作る画面が写真選びを開くか。**まだ1枚も無ければ開かない**
    /// ——作る画面の下にもう最近の写真の格子（埋め込みの写真選び）が出ているので、閉じるだけで格子に戻る
    static func opensLibraryAfterCamera(shotCount: Int) -> Bool { shotCount > 0 }

    // MARK: - アプリのアイコン長押し

    /// ホーム画面のアイコン長押しの項目の種類（`project.yml` の `UIApplicationShortcutItems` と同じ文字）
    static let shortcutType = "photo.journey.shortcut.storyCamera"

    // MARK: - 起動直後

    /// 起動の時刻（`AppDelegate` が起動の早い時期に触って固定する）
    static let launchedAt = Date()
    /// 起動してから、アイコン長押しを受けるまで待つ秒数（起動直後の約1秒は処理が詰まる・#435 の計測で最大 1.6 秒）
    static let settleSeconds: TimeInterval = 2.0

    /// 起動からの経過に対して、あと何秒待つか（0 以下なら待たない）
    static func settleWait(sinceLaunch: TimeInterval) -> TimeInterval {
        max(0, settleSeconds - max(0, sinceLaunch))
    }

    /// アイコン長押しの「ストーリーを撮る」を、いま受けてよいか。
    ///
    /// 2026-11-08 判断（札 #500・#435）: 起動直後の約1秒はメインスレッドが止まりやすく（最大 1.6 秒・#435 の計測）、
    /// 起動直後に画面を重ねる設計は競合しうる。**タブが出て、ログインが済み、ほかの画面（投稿・お知らせ・
    /// 規約など）が出ていないときだけ**受け、それまでは**持ち越す**（捨てない）。タブの選択（`selection`）には触らない
    static func canOpenCamera(signedIn: Bool, tabsShown: Bool, anotherScreenShown: Bool) -> Bool {
        signedIn && tabsShown && !anotherScreenShown
    }
}
