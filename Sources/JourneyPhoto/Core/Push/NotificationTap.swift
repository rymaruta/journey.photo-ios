import Foundation

/// 通知を押したとき、どの画面へ行くか。**判断と順番だけ**を持つ（`AppDelegate` はこれを開くだけ）。
///
/// 2026-12-17 判断（札 #816・#961）: 以前は `AppDelegate` の `if` の並びで決めていて、「会話の通知がお知らせより先」
/// という順番を、元のファイルの文字の並びを読む試験で見張っていた。順番を値にして、押された通知の中身から
/// 行き先を返す形にした。順番は上から:
/// 見頃のお知らせ → 旅の前の晩と帰った次の日の知らせ → ストーリーが消える前の知らせ → 投稿の完了 → すれちがいの束 → サインインの方法 → メッセージの会話 → お知らせ
enum NotificationTap: Equatable {
    case seasonReminder(SeasonReminder.Destination)
    /// 旅の前の晩と、帰った次の日の知らせ（2026-12-30）
    case tripReminder(TripReminder.Destination)
    /// ストーリーが消える前の知らせ（`StoryKeepReminder`・2026-12-21）。ホームを開く（いちばん上に自分の輪がある）
    case storyKeepReminder
    case uploadDone(ProfileTab)
    /// 投稿が途中で止まった知らせ（2026-12-21）。ホームを開く（いちばん上の自分の輪から送り直せる）
    case uploadStopped
    case passBundle
    case signinMethods
    case conversation(String)
    case activity(AppNotification?)

    /// 前面で届いた知らせを、お知らせの未読（ベルの数）として数え直すか。**端末の中で予約した知らせ**
    /// （見頃・旅・ストーリーが消える前・投稿の完了と中断）と、すれちがいの束はお知らせの出来事ではないので数えない
    static func countsAsActivity(kind: String?) -> Bool {
        guard let kind else { return true }
        return ![SeasonReminder.kind, PassBundleNotifier.kind, UploadDoneNotifier.kind, UploadDoneNotifier.stoppedKind,
                 StoryKeepReminder.kind, TripReminder.eveKind, TripReminder.backKind].contains(kind)
    }

    static func resolve(_ userInfo: [AnyHashable: Any]) -> NotificationTap {
        if let destination = SeasonReminder.destination(userInfo) { return .seasonReminder(destination) }
        if let destination = TripReminder.destination(userInfo) { return .tripReminder(destination) }
        if StoryKeepReminder.isReminder(userInfo) { return .storyKeepReminder }
        if let tab = UploadDoneNotifier.tab(userInfo) { return .uploadDone(tab) }
        if userInfo["kind"] as? String == UploadDoneNotifier.stoppedKind { return .uploadStopped }
        if userInfo["kind"] as? String == PassBundleNotifier.kind { return .passBundle }
        if NotificationRouter.isSigninMethods(userInfo) { return .signinMethods }
        if let conversationId = NotificationRouter.dmConversationId(userInfo) { return .conversation(conversationId) }
        return .activity(AppNotification.fromPush(userInfo))
    }
}
