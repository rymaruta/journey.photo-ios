import UIKit
import UserNotifications

/// UIKit を繋ぐのはここ1本だけ。
///
/// **APNs のトークンは `UIApplicationDelegate` にしか返ってこない。**
/// SwiftUI の `App` には受け口が無いので、`@UIApplicationDelegateAdaptor` で
/// この1つだけ繋ぐ（画面まわりは全部 SwiftUI のまま）。
final class AppDelegate: NSObject, UIApplicationDelegate {

    /// アプリ本体が持っている受け口。**`AppDelegate` は SwiftUI の
    /// `@StateObject` を作れない**ので、起動後に本体から渡してもらう。
    /// 渡る前に APNs が返ってきた回のために、トークンは取っておく。
    nonisolated(unsafe) static var push: PushCenter? {
        didSet {
            guard let pending = pendingToken, let push else { return }
            pendingToken = nil
            Task { @MainActor in push.accept(deviceToken: pending) }
        }
    }
    nonisolated(unsafe) private static var pendingToken: Data?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // **押したときの行き先のために、自分を受け手にしておく。**
        // 許可を取るのは設定画面（`PushCenter.enable`）——起動時に聞かない
        UNUserNotificationCenter.current().delegate = self
        // 知らせを押さえたときのボタン（返信、フォローを返すなど・2026-12-21・最高の案 21b・`NotificationActions`）。
        // 許可を聞くことはしない（許可が無ければ知らせ自体が来ない）
        UNUserNotificationCenter.current().setNotificationCategories(NotificationActions.categories())
        // **クラッシュ・ハング・起動時間の診断を受け取って端末のログに出す**（2026-11-07・`MetricKitReceiver`）。
        // OS は起動の早い時期に登録した購読者へ届けるので、ここで登録する。サーバーには送らない
        MetricKitReceiver.shared.start()
        // **前回、前に居るまま終わったか**を見て、その最後の段を残す（札 #596・2026-11-14・`ExitTrail`）。
        // OS に起こされた起動（画面を作らない Bluetooth の復元）でも、前回の足跡は「背面」なので残さない
        ExitTrail.launched()
        // 起動の時刻を固定する（アイコン長押しの受け口が「起動直後の約2秒は待つ」ために使う・`StoryCameraRules.settleWait`）
        _ = StoryCameraRules.launchedAt
        // **前の起動の写真の転送を繋ぎ直す**（`BackgroundTransfer.reconnect`）。待つ人の
        // 居ない転送は止め、その鍵はログインしているときに片付ける
        BackgroundTransfer.shared.reconnect()
        // **すれちがいの電波を戻す**（オンにしていた人だけ・2026-10-16）。Bluetooth の知らせで OS に
        // 起こされた起動（画面は作られない）でも、ここで同じ復元の識別子の管理者を作り直すと続きを受け取れる
        MainActor.assumeIsolated { PassCoordinator.shared.launch() }
        // 登録の確認の控えの鍵を、メールアドレスそのまま（前の形）からハッシュへ移す（2026-10-16）
        PendingVerificationStore().migrateLegacyKeys()
        // 期限（24時間）を過ぎた登録の続きを、ログインの画面を開かなくても端末から消す
        MainActor.assumeIsolated { _ = SignUpResumeStore.shared.current() }
        return true
    }

    /// 日付や時間帯が変わった（裏に居る間の分は、前面に戻ったときに届く）
    func applicationSignificantTimeChange(_ application: UIApplication) {
        MainActor.assumeIsolated { PassCoordinator.shared.dayChanged() }
    }

    #if canImport(Darwin)
    /// アイコン長押しの「ストーリーを撮る」（札 #500）。**場面の係を指定する**——起動のときに選ばれた項目は
    /// ここ（`options.shortcutItem`）に来て、起動中に選ばれた項目は `StorySceneDelegate` に来る
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem, item.type == StoryCameraRules.shortcutType {
            Task { @MainActor in StoryShortcutCenter.shared.request() }
        }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = StorySceneDelegate.self
        return configuration
    }
    #endif

    /// 写真の本体の転送（背景の URLSession）が終わって、OS に起こされた。
    /// **預かった `completionHandler` は、渡し終えたら呼ぶ**（`urlSessionDidFinishEvents`）
    /// ——呼ばないと OS は次から起こすのを渋る
    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        BackgroundTransfer.shared.handleEvents(identifier: identifier, completion: completionHandler)
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        if let push = Self.push {
            Task { @MainActor in push.accept(deviceToken: deviceToken) }
        } else {
            Self.pendingToken = deviceToken
        }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // 実機以外では必ずここに来る（シミュレータは APNs に繋がらない）
        Task { @MainActor in Self.push?.acceptFailure(error) }
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {

    /// **アプリを開いている間も出す。** 出さないと、見ている画面と関係のない
    /// 出来事（別の写真へのコメント）に気づけない。
    // 2026-11-25（Swift 6）: 通知の受け手は通知の側の糸から呼ばれる。アプリの物に触るところは `MainActor.run` で渡る
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // **ベルの数も合わせる。** バナーだけ出してベルが古い数のままだと、
        // 前面に戻るかお知らせを開くまで届いたことが数に出なかった。
        // 見頃のお知らせ・ストーリーが消える前の知らせ（端末の中の予約）はお知らせの出来事ではないので数え直さない
        let kind = notification.request.content.userInfo["kind"] as? String
        // メッセージ（2026-11-10 札 #505）: **その会話を開いている間は帯を出さず**、会話がすぐ読み直す。
        // ほかの画面にいるときは帯を出す（受信箱の点・アイコンの数字は `noteArrival` の読み直しで合う）
        if let conversationId = NotificationRouter.dmConversationId(notification.request.content.userInfo) {
            let showing = await MainActor.run { () -> Bool in
                NotificationRouter.shared.noteArrival()
                return NotificationRouter.shared.noteDMArrival(conversationId)
            }
            return NotificationRouter.presentation(forDMWhileShowing: showing)
        }
        // すれちがいの束が前面で届いた: ホームの札を「いま」で出し直す
        if kind == PassBundleNotifier.kind { await MainActor.run { PassStore.shared.noteArrival() } }
        if NotificationTap.countsAsActivity(kind: kind) {
            await MainActor.run { NotificationRouter.shared.noteArrival() }
        }
        // メダルが前面で届いた: いまの段を確かめて、新しい段なら1度だけ全画面で見せる
        if notification.request.content.userInfo["type"] as? String == "badge" {
            await MainActor.run { MedalEarnedCenter.shared.requestCheck() }
        }
        return [.banner, .list, .sound, .badge]
    }

    /// 通知を押した。**お知らせ画面を開き、その上にその写真・その人を積む**（2026-09-30）。
    ///
    /// 写真の個別画面へ直接飛ばすには写真そのものを引く必要があり、
    /// 圏外や削除済みだと**押しても何も起きない**に落ちる。だから着く先は
    /// 今までどおりお知らせ画面で、そこが読み終えてから、**一覧の行を押したのと
    /// 同じ決まり**（`NotificationsViewModel.route(for:)`）で行き先を積む。
    /// 引けない写真・ストーリーの返信は一覧に留まる（空振りを作らない）。戻れば一覧
    ///
    /// 🔴 **終わりの合図（`completionHandler`）は主スレッドで呼ぶ**（2026-12-22）。前は `async` の形で受けていて、合図が
    /// 主スレッドの外で返っていた。UIKit はそこで画面の控えを撮り直すので「Call must be made on main thread」で落ちる
    /// 報告がある（Apple の開発者フォーラム 709563）。知らせのボタンは毎回ここを通る
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let received = ReceivedResponse(actionIdentifier: response.actionIdentifier,
                                        typed: (response as? UNTextInputNotificationResponse)?.userText,
                                        userInfo: response.notification.request.content.userInfo,
                                        done: completionHandler)
        Task { @MainActor in
            await Self.handle(received)
            received.done()
        }
    }

    /// 通知の側の糸から主スレッドへ渡す中身。作ったあとは読むだけで、`done` は主スレッドで1回だけ呼ぶ
    private struct ReceivedResponse: @unchecked Sendable {
        let actionIdentifier: String
        let typed: String?
        let userInfo: [AnyHashable: Any]
        let done: () -> Void
    }

    @MainActor
    private static func handle(_ received: ReceivedResponse) async {
        let userInfo = received.userInfo
        // 知らせを押さえて出したボタン（返信、コメントにいいね、フォローを返す・2026-12-21・最高の案 21b）。
        // アプリを開かずに送り、送れなければ端末の中の知らせで伝える（押すと元の知らせと同じ所が開く）
        let step = NotificationActions.step(actionIdentifier: received.actionIdentifier, userInfo: userInfo,
                                            text: received.typed)
        switch step {
        case .open:
            NotificationActions.restoreReply(userInfo)
        case .none:
            return
        default:
            // アプリを開かずに送るので、裏で動ける時間をもらう（電波が弱いと、答えを待つ間に止められる）
            let window = BackgroundWindow(name: "notification-action")
            defer { window.end() }
            let failureInfo = NotificationActions.failureUserInfo(userInfo, step: step)
            let sentAt = Date()
            // ⚠️ catch の中で await しない（Xcode 26.3 のコンパイラが落ちる）
            var failure: Error?
            do {
                try await NotificationActionPerformer.perform(step)
            } catch {
                failure = error
            }
            if let failure {
                let info = NotificationActions.markingUnsure(failureInfo, error: failure, sentAt: sentAt)
                await NotificationActionPerformer.noteFailure(step, userInfo: info)
                return
            }
            // 返信できたら、アイコンの数字と同じ会話の知らせを合わせる。**送れたことを先に確定する**ので、終わりの合図を
            // 待たせず、別の窓で行う（時間切れなら途中でやめるだけ・次に開いたときに合う）
            let settling = BackgroundWindow(name: "notification-action-badge")
            Task { @MainActor in
                defer { settling.end() }
                await NotificationActionPerformer.settleAfterReply(step)
            }
            return
        }
        // どこへ行くかの順番と判断は `NotificationTap.resolve`（値で試験している）。ここは行き先を開くだけ
        switch NotificationTap.resolve(userInfo) {
        case .seasonReminder(let destination):
            TabRouter.shared.openSeasonReminder(destination)
        case .tripReminder(let destination):
            TabRouter.shared.openTripReminder(destination)
        case .storyKeepReminder:
            TabRouter.shared.openHome()
        case .uploadStopped:
            TabRouter.shared.openHome()
        case .uploadDone(let tab):
            TabRouter.shared.openMyPage(.tab(tab))
        case .passBundle:
            TabRouter.shared.openHome()
            PassStore.shared.requestOpen()
        case .signinMethods:
            NotificationRouter.shared.openSigninMethods()
        case .conversation(let conversationId):
            NotificationRouter.shared.openConversation(conversationId)
        case .activity(let target):
            NotificationRouter.shared.openActivity(target: target)
        }
    }
}

/// 通知を押したときに、どの画面へ行くか。
///
/// **画面の外から画面を動かす唯一の口**。`RootView` がこれを見てタブを変える。
@MainActor
final class NotificationRouter: ObservableObject {
    static let shared = NotificationRouter()
    /// 押されるたびに増える。**真偽値にしない**——2回続けて押したときに
    /// 「変わっていない」と見なされて2回目が効かなくなる
    @Published private(set) var openActivityRequests = 0
    /// 押されたが、まだ画面が受け取っていない。
    ///
    /// **数の変化だけに頼らない。** 起動の途中（冷えた状態から押した回）や
    /// 規約の同意画面が出ている間は、数を見ている画面がまだ居ないので、
    /// 変化を見逃して押したことが落ちていた。画面が出てきたときに取りに来る
    private(set) var hasPendingActivity = false
    /// アプリを開いている間に届いた通知の数（ベルの数え直しの合図）
    @Published private(set) var arrivals = 0

    /// 押された通知の行き先（お知らせ画面が取りに来る）。
    /// **最後に押したものだけ**を持つ——続けて2つ押したら後の方へ行く
    private(set) var pendingTarget: AppNotification?
    /// 押した時刻。**古い行き先は使わない**（`targetLifetime`）
    private var pendingTargetAt: Date?
    /// 押してから、お知らせ画面が行き先を受け取るまでに待てる長さ。
    /// 🔴 これを過ぎた行き先・待つのをやめた回の行き先を残すと、何時間も後にベルから
    /// 開いたお知らせが、その写真・その人の画面を勝手に積んでいた（88a8e7e の回帰）。
    /// 開くのをあきらめた回は捨てている（`dropPendingTarget`）ので、ここは念のための上限。
    /// 冷えた起動で規約の同意を読む時間を含めて10分（2分では落ちていた）
    static let targetLifetime: TimeInterval = 600

    func openActivity(target: AppNotification? = nil, now: Date = Date()) {
        pendingTarget = target
        pendingTargetAt = target == nil ? nil : now
        hasPendingActivity = true
        openActivityRequests += 1
    }

    /// 押された通知の行き先を受け取る。**受け取るのは1回だけ**。古いものは nil
    func takePendingTarget(now: Date = Date()) -> AppNotification? {
        defer { dropPendingTarget() }
        guard let target = pendingTarget, let at = pendingTargetAt,
              now.timeIntervalSince(at) <= Self.targetLifetime else { return nil }
        return target
    }

    /// 行き先を捨てる（お知らせを開くのを待つのをやめた・人が替わった）
    func dropPendingTarget() {
        pendingTarget = nil
        pendingTargetAt = nil
    }

    /// 押された分を受け取る。**受け取るのは1回だけ**（2回目は false）
    func takePendingActivity() -> Bool {
        defer { hasPendingActivity = false }
        return hasPendingActivity
    }

    func noteArrival() { arrivals += 1 }

    // MARK: - メッセージ（2026-11-10 札 #505）

    /// 前面で届いたメッセージの通知（会話が見て読み直す）。**押した回数と同じく数で伝える**
    struct DMArrival: Equatable {
        let conversationId: String
        let serial: Int
    }
    @Published private(set) var dmArrival = DMArrival(conversationId: "", serial: 0)
    /// いま画面に出ている会話（`DMConversationView` が出たとき・消えたときに置く）
    private(set) var openConversationId: String?

    func conversationOpened(_ id: String) { openConversationId = id }
    func conversationClosed(_ id: String) {
        if openConversationId == id { openConversationId = nil }
    }

    /// 前面でメッセージの通知が届いた。その会話を開いているか（開いていれば帯を出さない）を返す
    func noteDMArrival(_ id: String) -> Bool {
        dmArrival = DMArrival(conversationId: id, serial: dmArrival.serial + 1)
        return openConversationId == id
    }

    /// 前面で届いたメッセージの通知の出し方。開いている会話の分は何も出さない
    nonisolated static func presentation(forDMWhileShowing showing: Bool) -> UNNotificationPresentationOptions {
        showing ? [] : [.banner, .list, .sound, .badge]
    }

    /// 「サインインの方法」の知らせを押した回数（`RootView` がその画面を出す・札 #601）
    @Published private(set) var signinMethodsRequests = 0
    /// 押したがまだ画面が受け取っていない（冷えた起動で押した回）
    private(set) var hasPendingSigninMethods = false

    func openSigninMethods() {
        hasPendingSigninMethods = true
        signinMethodsRequests += 1
    }

    /// 受け取る（1回だけ）
    func takeSigninMethods() -> Bool {
        defer { hasPendingSigninMethods = false }
        return hasPendingSigninMethods
    }

    /// 「サインインの方法」を開く知らせか（サーバーの `PUSH_TYPE`）
    nonisolated static func isSigninMethods(_ userInfo: [AnyHashable: Any]) -> Bool {
        (userInfo["type"] as? String) == signinMethodsPushType
    }

    nonisolated static let signinMethodsPushType = "signin_methods"

    /// メッセージの通知を押した回数（`RootView` が受信箱を出して、その会話を積む）
    @Published private(set) var conversationRequests = 0
    /// 押した通知の会話。**最後に押したものだけ**・受け取るのは1回
    private(set) var pendingConversation: String?
    private var pendingConversationAt: Date?

    func openConversation(_ id: String, now: Date = Date()) {
        pendingConversation = id
        pendingConversationAt = now
        conversationRequests += 1
    }

    /// 押した会話を受け取る。古い（`targetLifetime` を過ぎた）ものは nil
    func takePendingConversation(now: Date = Date()) -> String? {
        defer { pendingConversation = nil; pendingConversationAt = nil }
        guard let id = pendingConversation, let at = pendingConversationAt,
              now.timeIntervalSince(at) <= Self.targetLifetime else { return nil }
        return id
    }

    /// メッセージの通知の中身から会話 id を読む（`notify.ts` の `pushDmMessage`: `{type: "dm", convId, byId}`）。
    /// **ストーリーへの文字の返信が受信箱に入った通知**（`{type: "storyreply", convId}`・2026-11-10）も会話へ。
    /// 会話 id の形でなければ nil（パスに入れない値は受け取らない・`PathID`）
    nonisolated static func dmConversationId(_ userInfo: [AnyHashable: Any]) -> String? {
        let type = userInfo["type"] as? String
        // 旅行プランの会話・共有の知らせ（`{type: "tripchat"|"tripshare", planId}`・2026-11-12）は `trip_<planId>`
        if let trip = TripShareText.conversationId(push: userInfo) { return trip }
        // グループの会話の知らせ（`{type: "group", groupId}`・束は `aps.thread-id`・2026-11-20 札 #582）は `group_<groupId>`
        if let group = GroupText.conversationId(push: userInfo) { return group }
        guard type == "dm" || type == "storyreply", let id = userInfo["convId"] as? String,
              id.contains("_"), PathID.isSafe(id) else { return nil }
        return id
    }

    /// お知らせを既読にできた回（またはサーバーの未読がもう 0 だった回）の数（ベルを 0 にする合図）。
    /// **閉じたときの数え直しが圏外で落ちても、ベルが読む前の数のまま残らない**
    @Published private(set) var readMarks = 0
    /// 既読にした人。**替わった後に前の人の合図で次の人のベルを消さない**
    private(set) var readOwner: String?
    func noteRead(owner: String?) {
        readOwner = owner
        readMarks += 1
    }
}

/// いま何かが画面の上に出ているか（シート・確認の枠）。
///
/// **SwiftUI はシートを1つずつしか出せない。** 出ている間にお知らせを
/// 出そうとしても黙って無視されるので、閉じられたかをここで確かめる。
/// **読むだけで、閉じはしない**——書きかけを抱えたシート（投稿・ストーリー・
/// 写真の編集）を勝手に閉じると、書いたものが消える
@MainActor
enum ModalProbe {
    static func isPresenting() -> Bool {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            // **キーの窓だけに絞らない。** 前面に戻る途中などでキーが外れている
            // 間に「何も出ていない」と答えると、出せないシートを true にしてしまう
            for window in windowScene.windows {
                if window.rootViewController?.presentedViewController != nil { return true }
            }
        }
        return false
    }

    /// 出ている画面（シート）の上に、さらに画面が出ているか（お知らせから開いた写真の編集など）。
    /// 下のシートを閉じると上の書きかけごと消えるので、閉じる前に見る（2026-12-21）
    static func isStacked() -> Bool {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                if window.rootViewController?.presentedViewController?.presentedViewController != nil { return true }
            }
        }
        return false
    }

    /// 画面の上に重なっている数（シート、確認の枠、共有の画面）。シートの中の画面が「自分の上に何か出たか」を知るには、
    /// `isPresenting`（自分のシートも数える）ではなく、ふだんの数と比べる（2026-12-28）
    static func depth() -> Int {
        var deepest = 0
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                var count = 0
                var controller = window.rootViewController?.presentedViewController
                while let current = controller {
                    count += 1
                    controller = current.presentedViewController
                }
                deepest = max(deepest, count)
            }
        }
        return deepest
    }

    /// 画面を出す・下ろす動きの最中か(札 #500: カメラを先頭に出すのを、動きが終わるまで待つ)。
    /// 読むだけ。出ている画面の鎖を最後までたどり、1つでも動いていれば true
    static func isTransitioning() -> Bool {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    if current.isBeingPresented || current.isBeingDismissed || current.transitionCoordinator != nil {
                        return true
                    }
                    controller = current.presentedViewController
                }
            }
        }
        return false
    }
}
