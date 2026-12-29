import Foundation

/// 通知から会話を開く・会話を読み直す、の判断（値で試験する）。
///
/// 2026-12-17 判断（札 #816・#961）: `RootView` と `DMConversationView` の中の `guard` を、元のファイルの
/// 文字を読む試験で見張っていた。判断だけをここに出して、値で試験する。画面は結果を使うだけ
enum DMOpenRules {

    /// 受信箱がもう出ているときに、通知の会話を積んでよいか。**今ログインしている人の会話だけ**
    /// （ログアウト・切り替えの前に届いた前の人の通知を、次の人で開かない）
    static func opensInInbox(conversationId: String, currentUser: String?) -> Bool {
        guard let me = currentUser else { return false }
        return GroupText.opens(conversationId, me: me)
    }

    /// 待ったあとに、通知の会話を開いてよいか。ログインしていない・待っている間に人が替わった・
    /// ほかの画面がまだ出ている・今の人の会話でない回は開かない（吹き出しから見られる）
    static func opensAfterWaiting(conversationId: String, ownerWhenTapped: String?, currentUser: String?,
                                  otherScreenShowing: Bool) -> Bool {
        guard let owner = ownerWhenTapped, currentUser == owner, !otherScreenShowing else { return false }
        return GroupText.opens(conversationId, me: owner)
    }

    /// 知らせの会話が、受信箱に積んだ会話としてもう目の前に出ているか（出ていれば開き直さない）。
    /// - `routeConversation` は受信箱に積んでいる会話、`showing` はいま画面に出ている会話（`NotificationRouter.openConversationId`）
    /// - 会話から人の頁や写真へ進んでいる間は `showing` が空なので、開き直す
    /// - 受信箱の下のタブで同じ会話を開いているだけの回（`routeConversation` が違う）も、受信箱に積む
    static func isAlreadyShowing(_ id: String, routeConversation: String?, showing: String?) -> Bool {
        routeConversation == id && showing == id
    }

    /// 待ったあとにすること
    enum AfterWaiting: Equatable {
        case open
        /// 遅くなったので突然は開かず、吹き出しから見られると知らせる
        case hint
        /// ログインが切れていた
        case signIn
        /// 何も言わない（前の人あての通知、何分も後）
        case nothing
    }

    /// ほかの画面が閉じたあとに、通知の会話をどうするか（お知らせの `takeActivityRequest` と同じ決まり・2026-12-21）。
    /// - `openLimit` までに閉じられた回だけ開く。`hintLimit` までなら一言、それより後は何も言わない（何のことか分からない）
    /// - 待っている間にログインした回は、開かずに一言だけ（今の人の会話のときだけ）
    static func afterWaiting(conversationId: String, ownerWhenTapped: String?, currentUser: String?,
                             waited: TimeInterval, openLimit: TimeInterval, hintLimit: TimeInterval) -> AfterWaiting {
        guard let me = currentUser else {
            return ownerWhenTapped == nil && waited <= hintLimit ? .signIn : .nothing
        }
        if waited <= openLimit,
           opensAfterWaiting(conversationId: conversationId, ownerWhenTapped: ownerWhenTapped, currentUser: me,
                             otherScreenShowing: false) { return .open }
        guard ownerWhenTapped == nil || ownerWhenTapped == me, GroupText.opens(conversationId, me: me),
              waited <= hintLimit else { return .nothing }
        return .hint
    }

    /// 開いている会話を10秒ごとに読み直してよいか（読み込み済みで、圏外でないとき）。
    /// 前面でない間は読み直しの輪そのものを回さない（`pollTaskKey`）
    static func refreshesNow(loaded: Bool, offline: Bool) -> Bool { loaded && !offline }

    /// 読み直しの仕事の鍵。**前面かどうかが鍵に入る**ので、裏へ回ると仕事が止まり、戻ると始め直す
    static func pollTaskKey(conversationId: String, foreground: Bool) -> String { "\(conversationId)#\(foreground)" }

    /// 欄の文が変わったときの、断りの文と「戻した本文」の印の扱い
    struct FieldEdit: Equatable {
        /// 戻した本文の印を残すか（戻した変化そのものでは外さない）
        var keepsRestoredMark: Bool
        /// 断りの文を消すか
        var clearsRefusal: Bool
    }

    /// 断られて欄に本文を戻したとき、**戻した変化で断りの文を消さない**（run 937: 送った 1・断られた 1・消えた 1）。
    /// 戻した本文と違う文に変わったときだけ、印を外し、空でない新しい文なら断りの文を消す
    static func fieldEdit(old: String, new: String, restoredDraft: String?, hasRefusal: Bool) -> FieldEdit {
        if new == restoredDraft { return FieldEdit(keepsRestoredMark: true, clearsRefusal: false) }
        return FieldEdit(keepsRestoredMark: false, clearsRefusal: hasRefusal && !new.isEmpty && new != old)
    }
}

/// 開いている会話を読み直す輪（1対1、グループ、旅行プランの会話で同じ・2026-12-28）。
///
/// 前面に戻った回は、間を置かずに1回読む。裏にいる間に届いた通は `dmArrival` が進まないので、前は通知から戻っても、
/// 届いた1通が次の回（10〜15秒後）まで出なかった。はじめて開いた回は読み込みが別に走るので、すぐには読まない
@MainActor
final class ChatPolling {
    /// 前面でなくなった（戻った回にすぐ読む）
    private var wentAway = false

    /// - Parameter read: 読み直してよければ読む（圏外、読み込む前などは中で抜ける）。前面に戻った回は真を渡す
    func run(foreground: Bool, every interval: Duration,
             pause: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) },
             read: @MainActor (_ returned: Bool) async -> Void) async {
        guard foreground else { wentAway = true; return }
        if wentAway {
            wentAway = false
            await read(true)
        }
        while !Task.isCancelled {
            await pause(interval)
            guard !Task.isCancelled else { return }
            await read(false)
        }
    }
}
