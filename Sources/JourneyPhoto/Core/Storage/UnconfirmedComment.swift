import Foundation

/// 送れたか分からないコメント（返事だけが届かなかったかもしれない回・2026-12-28）。
///
/// サーバーは送り直しを見分けないので、同じ文を送り直す前に、もう届いていないかを確かめる（`PhotoDetailViewModel.submitComment`）。
/// 覚えは書きかけの文と同じ所（`TypingDrafts`）に、写真、文、返信の相手ごとに持つ——画面に1つだと、別の写真や別の文を
/// 送っただけで消え、書きかけだけが欄に戻って、確かめずに2件目を送っていた
struct UnconfirmedComment: Equatable {
    struct Key: Hashable {
        let photoId: String
        let text: String
        let replyTo: String?
    }

    let key: Key
    /// 送る前に、もう知っていたコメント（同じ文を前にも書いていた回と取り違えない）
    let known: Set<String>
    let sentAt: Date

    /// 端末とサーバーの時計のずれの見込み
    private static let clockSlack: TimeInterval = 5 * 60

    /// 読み直した一覧にある、この1件
    func arrived(in comments: [PhotoComment], by me: String?) -> PhotoComment? {
        comments.first { comment in
            comment.uid == me && comment.text == key.text && comment.replyTo?.id == key.replyTo && !known.contains(comment.id)
                && (comment.t.flatMap(ServerDate.parse).map { $0 > sentAt.addingTimeInterval(-Self.clockSlack) } ?? true)
        }
    }
}
