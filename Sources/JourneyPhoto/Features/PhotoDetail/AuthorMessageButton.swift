import SwiftUI

/// 写真の頁の作者の行の「メッセージ」（2026-12-11 owner 決定・札 #875 の 2・#767）。
///
/// 前は名前を押して人の頁へ行き、「メッセージ」を押す 2回で、会話にこの写真は出なかった。
/// 作者の行から 1回で、この写真の札が欄の上に入った会話を開く（`DMPhotoDraft`）。
///
/// 出す決まりは**今の DM の決まりのまま**（`DMStart.showsMessageButton`・人の頁と同じ）: ログイン中で、自分の写真ではなく、
/// ブロックの関係になく、フォローしていると分かっているときだけ（サーバーは相手をフォローしている人からの新しい会話しか
/// 受けない。分からない間は出さない＝押して断られる体験を作らない）
enum AuthorMessage {

    static func shows(postPreview: Bool, viewerId: String?, ownerId: String, isMine: Bool,
                      isFollowing: Bool?, blocked: Set<String>) -> Bool {
        guard !postPreview, !isMine else { return false }
        return DMStart.showsMessageButton(viewerId: viewerId, userId: ownerId, isFollowing: isFollowing == true,
                                          blocked: blocked)
    }

    /// 会話に持っていく写真の札。**全体に公開した写真だけ**（今の「送る」と同じ・`canSendPhoto`）。
    /// それ以外の写真では札を付けずに会話だけ開く。題が無い写真は撮影地の短い呼び名で呼ぶ（`DMPhotoDraftRules.lead`）
    static func draft(photoId: String, title: String, location: String?, imageURL: URL?, canQuote: Bool) -> DMPhotoDraft? {
        guard canQuote, !photoId.isEmpty else { return nil }
        return DMPhotoDraft(photoId: photoId, photoTitle: title, location: location, imageURL: imageURL)
    }

    /// 読み上げのヒント（押すと何が起きるかを言う）
    static func hint(quoting: Bool) -> String {
        quoting ? L("この写真を付けて、この人とのメッセージを開きます", "Opens your messages with this person, with this photo attached")
                : DMStart.messageHint(fromConversation: false)
    }
}

/// 「メッセージ」の丸い札（隣の「フォロー中」と同じ線の形・見た目 36・当たり 44・`FollowPill`）。
/// 押すとこの人との会話を積む（人の頁の「メッセージ」と同じ画面・`DMConversationView`）
struct AuthorMessageButton: View {

    let me: String?
    let ownerId: String
    let ownerName: String?
    let ownerUsername: String?
    let draft: DMPhotoDraft?

    var body: some View {
        if let id = DMStart.conversationId(me: me, peer: ownerId) {
            NavigationLink {
                DMConversationView(conversationId: id,
                                   startingWith: DMPeerSeed(id: ownerId, name: ownerName, username: ownerUsername),
                                   quoting: draft)
            } label: {
                FollowPill(title: DMText.messageButtonTitle, isFollowing: true, systemImage: "bubble.left")
            }
            .buttonStyle(.plain)
            .accessibilityHint(AuthorMessage.hint(quoting: draft != nil))
            .accessibilityIdentifier("photo.message")
        }
    }
}
