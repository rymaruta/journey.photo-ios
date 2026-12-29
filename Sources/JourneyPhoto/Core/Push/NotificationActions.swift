import Foundation
import UserNotifications

/// 知らせを押さえたときのボタン（2026-12-21・最高の案 21b・ひゃんさんの「まかせる」）。
///
/// アプリを開かずに、ロック画面や通知センターから、その場で返せるようにする:
/// - コメント（コメント、返信、呼ばれた）: 返信、コメントにいいね、写真を開く
/// - フォロー: フォローを返す、プロフィールを開く
/// - メッセージ: 返信、会話を開く
///
/// どのボタンを出すかは、サーバーが付ける種類の名前（`aps.category`・`notify.ts` の `PUSH_CATEGORIES`）で決まる。
/// 名前は表に出ないので、ここの値とサーバーの値は同じ綴りのまま変えない。
/// ボタンの先に要る値（写真とコメントの id、相手の id、会話の id）が知らせに無ければ、何もしない（`step`）。
/// 送るボタンは、端末のロックを外してから動く（`.authenticationRequired`。ロック中の端末で他人に返されない）
enum NotificationActions {

    /// 種類の名前（サーバーの `PUSH_CATEGORIES` と同じ綴り）
    enum Category {
        static let comment = "JP_COMMENT"
        static let follow = "JP_FOLLOW"
        static let dm = "JP_DM"
    }

    /// ボタンの名前（端末の中だけで使う）
    enum ActionID {
        static let replyComment = "jp.comment.reply"
        static let likeComment = "jp.comment.like"
        static let openPhoto = "jp.comment.open"
        static let followBack = "jp.follow.back"
        static let openProfile = "jp.follow.open"
        static let replyDM = "jp.dm.reply"
        static let openConversation = "jp.dm.open"
    }

    /// 返信の文の長さの上限（コメントは `PostLimits.comment`、メッセージは `DMRules.textMax`。どちらも UTF-16 で 500）
    static func textMax(forDM: Bool) -> Int { forDM ? DMRules.textMax : PostLimits.comment }

    /// 起動のときに端末へ渡す種類の一覧
    static func categories() -> Set<UNNotificationCategory> {
        let unlock: UNNotificationActionOptions = [.authenticationRequired]
        let open: UNNotificationActionOptions = [.foreground]
        let comment = UNNotificationCategory(identifier: Category.comment, actions: [
            UNTextInputNotificationAction(identifier: ActionID.replyComment, title: L("返信", "Reply"), options: unlock,
                                          icon: UNNotificationActionIcon(systemImageName: "arrowshape.turn.up.left"),
                                          textInputButtonTitle: L("送信", "Send"),
                                          textInputPlaceholder: L("返信を書く", "Write a reply")),
            UNNotificationAction(identifier: ActionID.likeComment, title: L("コメントにいいね", "Like comment"), options: unlock,
                                 icon: UNNotificationActionIcon(systemImageName: "heart")),
            UNNotificationAction(identifier: ActionID.openPhoto, title: L("写真を開く", "Open photo"), options: open,
                                 icon: UNNotificationActionIcon(systemImageName: "photo")),
        ], intentIdentifiers: [], options: [])
        let follow = UNNotificationCategory(identifier: Category.follow, actions: [
            UNNotificationAction(identifier: ActionID.followBack, title: L("フォローを返す", "Follow back"), options: unlock,
                                 icon: UNNotificationActionIcon(systemImageName: "person.badge.plus")),
            UNNotificationAction(identifier: ActionID.openProfile, title: L("プロフィールを開く", "Open profile"), options: open,
                                 icon: UNNotificationActionIcon(systemImageName: "person.crop.circle")),
        ], intentIdentifiers: [], options: [])
        let dm = UNNotificationCategory(identifier: Category.dm, actions: [
            UNTextInputNotificationAction(identifier: ActionID.replyDM, title: L("返信", "Reply"), options: unlock,
                                          icon: UNNotificationActionIcon(systemImageName: "arrowshape.turn.up.left"),
                                          textInputButtonTitle: L("送信", "Send"),
                                          textInputPlaceholder: L("メッセージ", "Message")),
            UNNotificationAction(identifier: ActionID.openConversation, title: L("会話を開く", "Open chat"), options: open,
                                 icon: UNNotificationActionIcon(systemImageName: "bubble.left")),
        ], intentIdentifiers: [], options: [])
        return [comment, follow, dm]
    }

    /// 押されたボタンで何をするか
    enum Step: Equatable {
        /// ふつうに押したのと同じ（行き先を開く・`NotificationTap.resolve`）
        case open
        /// 何もしない（値が足りない、空の返信）
        case none
        case replyComment(photoId: String, commentId: String, text: String)
        case likeComment(photoId: String, commentId: String)
        case followBack(userId: String)
        case replyDM(conversationId: String, text: String)
    }

    /// 押されたボタンと知らせの中身から、することを決める（値で試験する）
    static func step(actionIdentifier: String, userInfo: [AnyHashable: Any], text: String?) -> Step {
        func safe(_ key: String) -> String? {
            guard let value = userInfo[key] as? String, PathID.isSafe(value) else { return nil }
            return value
        }
        switch actionIdentifier {
        case ActionID.replyComment:
            guard let photoId = safe("photoId"), let commentId = safe("commentId"),
                  let text = replyText(text, limit: textMax(forDM: false)) else { return .none }
            return .replyComment(photoId: photoId, commentId: commentId, text: text)
        case ActionID.likeComment:
            guard let photoId = safe("photoId"), let commentId = safe("commentId") else { return .none }
            return .likeComment(photoId: photoId, commentId: commentId)
        case ActionID.followBack:
            guard let userId = safe("byId") else { return .none }
            return .followBack(userId: userId)
        case ActionID.replyDM:
            guard let id = NotificationRouter.dmConversationId(userInfo),
                  let text = replyText(text, limit: textMax(forDM: true)) else { return .none }
            return .replyDM(conversationId: id, text: text)
        default:
            // 写真を開く、プロフィールを開く、会話を開く、ふつうに押した: どれも今までの行き先へ
            return .open
        }
    }

    /// 返信の文を整える。前後の空白を落とし、空なら送らない。長すぎれば上限で切る（入力欄と同じ切り方・`PostLimits.clamp`）
    static func replyText(_ text: String?, limit: Int) -> String? {
        let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return PostLimits.clamp(trimmed, limit: limit)
    }

    /// 送れなかったときの知らせの文（押すと元の知らせと同じ所が開く）
    static func failureBody(_ step: Step) -> String? {
        switch step {
        case .replyComment: return L("返信を送れませんでした。押すと写真が開き、送り直せます",
                                     "Your reply wasn't sent. Tap to open the photo and try again")
        case .replyDM: return L("メッセージを送れませんでした。押すと会話が開き、送り直せます",
                                "Your message wasn't sent. Tap to open the chat and try again")
        case .likeComment: return L("コメントにいいねできませんでした。押すと写真が開きます",
                                    "Couldn't like the comment. Tap to open the photo")
        case .followBack: return L("フォローできませんでした。押すとプロフィールが開きます",
                                   "Couldn't follow. Tap to open the profile")
        case .open, .none: return nil
        }
    }

    /// 送れなかったときの知らせに載せる中身。元の知らせの行き先の値だけを写す（`aps` は写さない）
    /// 送れなかったコメントの返信は、打った文も載せる（押して写真を開いたときに欄へ戻す・`restoreReply`）
    static func failureUserInfo(_ userInfo: [AnyHashable: Any], step: Step = .none) -> [String: String] {
        var copy: [String: String] = [:]
        for key in ["type", "photoId", "commentId", "byId", "targetUserId", "convId"] {
            if let value = userInfo[key] as? String { copy[key] = value }
        }
        if case let .replyComment(_, _, text) = step { copy[replyTextKey] = text }
        return copy
    }

    /// 送れなかった返信の文（端末の中の知らせにだけ載せる）
    static let replyTextKey = "jpReplyText"
    /// 届いたか分からない返信を送った時刻（同上。はっきり断られた回は載せない）
    static let unsureSentAtKey = "jpUnsureSentAt"

    /// コメントの返信が、返事だけ届かなかったのかもしれない回は、送った時刻を載せる（2026-12-29。押して欄に戻した文を
    /// 送り直すと、確かめずに送って、届いていた返信が2件になっていた）
    static func markingUnsure(_ info: [String: String], error: Error, sentAt: Date) -> [String: String] {
        guard info[replyTextKey] != nil, NameFieldRetry.mayHaveSucceeded(error) else { return info }
        return info.merging([unsureSentAtKey: ServerDate.string(sentAt)]) { $1 }
    }

    /// 「返信を送れませんでした」の知らせを押した: 打った文と返信の相手を、写真のコメントの欄の書きかけに戻す（2026-12-22。
    /// 前は「送り直せます」と言いながら、開いた欄が空だった）。もう別の文を打ちかけていたら触らない
    static func restoreReply(_ userInfo: [AnyHashable: Any], in store: Locked<TypingDrafts> = TypingDrafts.session) {
        guard let text = userInfo[replyTextKey] as? String, TypingDrafts.hasText(text),
              let photoId = userInfo["photoId"] as? String, PathID.isSafe(photoId),
              let commentId = userInfo["commentId"] as? String, PathID.isSafe(commentId) else { return }
        if let sentAt = (userInfo[unsureSentAtKey] as? String).flatMap(ServerDate.parse) {
            let key = UnconfirmedComment.Key(photoId: photoId, text: text, replyTo: commentId)
            store.withLock { $0.unconfirmedComments[key] = UnconfirmedComment(key: key, known: [], sentAt: sentAt) }
        }
        let place = TypingDrafts.Place.comment(photoId)
        guard TypingDrafts.recalled(place, from: store).isEmpty else { return }
        TypingDrafts.remember(text, on: place, in: store)
        TypingDrafts.rememberReply(commentId, on: place, in: store)
    }
}

/// ボタンを押したときに、アプリを開かずに送る所。`AppEnvironment` を受け取れないので、API の口を自分で作る
/// （`APIClient.app`・写真の詳細や通知と同じ）。ログインしていない、圏外などで送れなければ、端末の中の知らせで伝える
@MainActor
enum NotificationActionPerformer {
    /// 送れなければ、その失敗を投げる
    static func perform(_ step: NotificationActions.Step, api: APIClient = .app(),
                        outbox: DMOutbox = .shared,
                        currentUserId: () async -> String? = { try? await AuthGateway.currentUserId() }) async throws {
        switch step {
        case .open, .none:
            return
        case let .replyComment(photoId, commentId, text):
            _ = try await SocialService(api: api).postComment(photoId: photoId, text: text, replyTo: commentId)
        case let .likeComment(photoId, commentId):
            _ = try await SocialService(api: api).setCommentLike(photoId: photoId, commentId: commentId, liked: true)
        case let .followBack(userId):
            _ = try await SocialService(api: api).follow(userId: userId)
        case let .replyDM(conversationId, text):
            try await sendReply(text, to: conversationId, api: api, outbox: outbox, currentUserId: currentUserId)
        }
    }

    /// 会話の画面から送るのと同じく、送る1通を箱に覚えてから送る（2026-12-21）。送れなければ、会話を開くと
    /// 「送れませんでした」と「もう一度送る」で残っている。**鍵（`clientId`）が同じなので、答えだけ落ちていても二重に届かない**
    ///
    /// アプリの画面が無いまま起こされた回は、箱がまだ誰の物か知らない。本人の ID を教えて、終了しても残るようにする（2026-12-22）
    private static func sendReply(_ text: String, to conversationId: String, api: APIClient, outbox: DMOutbox,
                                  currentUserId: () async -> String?) async throws {
        let place = DMOutbox.Place.dm(conversationId)
        let clientId = DMRules.newClientId()
        outbox.put(DMOutgoing(clientId: clientId, text: text, createdAt: Date(), phase: .sending), on: place)
        if let me = await currentUserId() { outbox.userChanged(to: me) }
        do {
            let result = try await DMService(api: api).send(conversationId, text: text, clientId: clientId)
            outbox.delivered(clientId, on: place, message: result.message)
        } catch {
            outbox.failed(clientId, on: place,
                          reason: (error as? LocalizedError)?.errorDescription ?? DMText.sendFailed)
            throw error
        }
    }

    /// 知らせから会話に返信できたあとの片づけ（2026-12-25。前は、返信してもアイコンの数字と同じ会話の知らせが残った）。
    /// サーバーは送った人の側を既読にするので、同じ会話の届いた知らせを消し、メッセージとお知らせの未読を読んでアイコンの数字を置く。
    /// **どちらかでも読めなければ数字には触らない**（少ない数を正しい数のように置かない）。返信のほかのボタンでは何もしない
    static func settleAfterReply(_ step: NotificationActions.Step, api: APIClient = .app(),
                                 clearDelivered: @MainActor (String) async -> Void = { await PushCenter.clearDelivered(conversationId: $0) },
                                 placeBadge: @MainActor (Int) async -> Void = { await PushCenter.placeBadge($0) }) async {
        guard case let .replyDM(conversationId, _) = step else { return }
        await clearDelivered(conversationId)
        guard let inbox = try? await DMService(api: api).inbox(),
              let page = try? await NotificationService(api: api).fetch() else { return }
        // ブロックした相手の会話は、サーバーが一覧から外している（`dm.ts` の `listInbox`）
        await placeBadge(AppBadge.count(bellUnread: page.bellUnread, messagesUnread: inbox.unreadConversations()))
    }

    /// 送れなかったことを、端末の中の知らせで伝える（押すと元の知らせと同じ所が開く）
    static func noteFailure(_ step: NotificationActions.Step, userInfo: [String: String]) async {
        guard let body = NotificationActions.failureBody(step) else { return }
        let content = UNMutableNotificationContent()
        content.body = body
        content.sound = .default
        content.userInfo = userInfo
        let request = UNNotificationRequest(identifier: "jp.action.failed.\(UUID().uuidString)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
