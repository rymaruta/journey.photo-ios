import Foundation

/// お知らせの「コメントに続けて返す」の決まり（2026-12-22・模型 Mr4New、Mr4New2）。画面の外の純関数だけ。
///
/// サーバーには何も足さない。**お知らせの一覧**から自分の写真に付いたコメントを拾い、その写真の**コメントの一覧**を
/// 読んで、自分の返信（`replyTo` がそのコメントで、書いたのが自分）が付いていないものを出す。
///
/// 出さないもの: 消えたコメント、見られなくなった写真、ブロックした人と退会した人のコメント、自分のコメント、
/// ほかのコメントへの返信（お礼への返事まで数えると、いつまでも終わらない）、もう返した・飛ばしたもの（`SettledComments`）
enum CommentAnswers {

    /// 読みに行く写真の数の上限（新しいコメントの付いた方から）
    static let maxPhotos = 10
    /// 入口の行を出す件数。1件なら、いつものお知らせの行から返せばよい
    static let minimum = 2

    /// コメントの付いた写真（`fromPublicFeed` は写真の詳細に渡す・`NotificationsViewModel.Destination`）
    struct Source: Equatable {
        let photo: Photo
        let fromPublicFeed: Bool
    }

    /// お知らせから拾った、まだ返したか分からないコメント
    struct Candidate: Equatable {
        let commentId: String
        let source: Source
    }

    /// 返せるコメント
    struct Item: Identifiable, Equatable {
        let comment: PhotoComment
        let source: Source
        var id: String { comment.id }
        var photo: Photo { source.photo }
        var candidate: Candidate { Candidate(commentId: comment.id, source: source) }
    }

    /// 写真1枚ぶんのコメントの一覧を読んだ結果
    enum Reading: Equatable {
        /// `isWhole`: 一覧に全部入っている（入っていなければ、見つからないコメントが消えたとは言えない）
        case comments([PhotoComment], isWhole: Bool = true)
        /// 写真が見られなくなった（消した・非公開にした）
        case gone
        /// 読めなかった（通信の失敗・圏外）
        case failed
    }

    struct Result: Equatable {
        /// まだ返していないコメント（お知らせの並び＝新しい順）
        var items: [Item] = []
        /// もう返した・数えないと分かったコメント（`SettledComments` に覚える）
        var settled: [String] = []
        /// 消された、退会した人のものになったコメント（もう返せないので、これも `SettledComments` に覚える。覚えないと開くたびに読みに行く）
        var missing: [String] = []
        /// 全部の写真を読めたか。読めない写真や上限で読まなかった写真があれば false——行に件数を書かない
        var isExact = true
    }

    /// お知らせの一覧から拾う。並びはお知らせのまま（新しい順）、同じコメントは1つ
    static func candidates(rows: [AppNotification], me: String?, blocked: Set<String>, gone: Set<String>,
                           settled: Set<String>, source: (AppNotification) -> Source?) -> [Candidate] {
        guard let me, !me.isEmpty else { return [] }
        var seen: Set<String> = []
        return rows.compactMap { row in
            guard row.kind == .comment, row.deleted != true, let commentId = row.commentId,
                  row.byId != me, !(row.byId.map { blocked.contains($0) } ?? false),
                  !settled.contains(commentId), !seen.contains(commentId),
                  let found = source(row), PhotoOwnership.isMine(photo: found.photo, me: me),
                  PhotoDetailRules.acceptsReactions(published: found.photo.published),
                  !gone.contains(found.photo.id)
            else { return nil }
            seen.insert(commentId)
            return Candidate(commentId: commentId, source: found)
        }
    }

    /// 読みに行く写真（重ねない・新しい方から `maxPhotos` 枚）
    static func photoIds(_ candidates: [Candidate]) -> [String] {
        var out: [String] = []
        for candidate in candidates where !out.contains(candidate.source.photo.id) {
            guard out.count < maxPhotos else { break }
            out.append(candidate.source.photo.id)
        }
        return out
    }

    /// 読めたコメントの一覧と突き合わせる。読んでいない写真は「分からない」（`isExact` が false）
    static func evaluate(_ candidates: [Candidate], readings: [String: Reading], me: String?,
                         blocked: Set<String>) -> Result {
        var result = Result()
        for candidate in candidates {
            switch readings[candidate.source.photo.id] {
            case .comments(let list, let isWhole):
                guard let comment = list.first(where: { $0.id == candidate.commentId }) else {
                    if isWhole { result.missing.append(candidate.commentId) }
                    continue
                }
                if comment.uid == me || comment.replyTo != nil || isAnswered(comment.id, by: me, in: list) {
                    result.settled.append(comment.id)
                } else if !blocked.contains(comment.uid) {
                    if CommentThreads.canReply(to: comment, viewerId: me, acceptsComments: true) {
                        result.items.append(Item(comment: comment, source: candidate.source))
                    } else {
                        result.missing.append(comment.id)
                    }
                }
            case .gone:
                continue
            case .failed, nil:
                result.isExact = false
            }
        }
        return result
    }

    /// 自分の返信がそのコメントに付いているか。`text` を渡したら、その文の返信だけを見る
    static func isAnswered(_ commentId: String, by me: String?, text: String? = nil, in comments: [PhotoComment]) -> Bool {
        guard let me else { return false }
        return comments.contains { $0.uid == me && $0.replyTo?.id == commentId && (text == nil || $0.text == text) }
    }

    /// 写真の高さ。ふだんは模型の 250。キーボードが出て狭いときは、下のコメントの文が見えるように縮める
    static func photoHeight(available: Double, textReserve: Double) -> Double {
        min(250, max(96, available - textReserve))
    }

    // MARK: - 画面の言葉

    static var title: String { L("コメントに続けて返す", "Reply to comments one by one") }

    /// 入口の行の2行目。**確かでない数は書かない**（`count` が nil）
    static func detail(count: Int?) -> String {
        guard let count else {
            return L("まだ返していないコメントがあります", "Some comments don't have a reply yet")
        }
        return L("まだ返していないコメントが\(count)件",
                 "\(Plural.count(count, "comment")) without a reply yet")
    }

    static var skip: String { L("この人には返さない", "Don't reply to this person") }
    /// もう返せていて、書き足した文だけが残っているとき
    static var next: String { L("次のコメントへ", "Next comment") }
    static var openPhoto: String { L("写真を開く", "Open photo") }
    static var undoSkip: String { L("ひとつ前のコメントに戻る", "Back to the previous comment") }
    static var placeholder: String { L("返信を書く", "Write a reply") }
    static var sendFailed: String { L("返信を送れませんでした", "Couldn't send your reply") }
    static var offlineNote: String {
        L("書いた文は残っています。電波の届く所でもう一度送ってください", "Your text is still here. Send it again where you have a signal.")
    }
    /// 送っている間に画面を閉じて、そのあと送れなかったとき
    static var sendFailedAfterClose: String {
        L("返信を送れませんでした。書いた文は残っています", "Couldn't send your reply. Your text is still there.")
    }

    /// 終わったときの一言（返した件数で責めない・急かさない）
    static func finished(sent: Int) -> (title: String, message: String) {
        guard sent > 0 else {
            return (L("ここまでです", "That's everything"),
                    L("返さなかったコメントも、お知らせからいつでも開けます。", "You can still open any comment from Activity."))
        }
        return (L("返信を送りました", "Your replies are sent"),
                L("それぞれの写真のコメント欄で読めます。", "You can read them in each photo's comments."))
    }
}

/// 1件ずつ返す順番（「コメントに続けて返す」の画面が持つ・2026-12-22）。
///
/// 「この人には返さない」は、**その人の、まだ返していないコメントをまとめて**飛ばす（同じ人がすぐ次に出てこない）。
/// あとから付いた新しいコメントは別に数える。飛ばしたのはひとつずつ戻せる（`undoSkip`）
struct CommentAnswerQueue: Equatable {

    private(set) var items: [CommentAnswers.Item]
    /// いま見せているコメント。nil なら終わり
    private(set) var currentId: String?
    private var answered: Set<String> = []
    /// 飛ばした順（1回で飛ばしたコメントの id をまとめて1つ・先頭が押したときに見せていたもの）
    private var skips: [[String]] = []

    init(_ items: [CommentAnswers.Item]) {
        self.items = items
        currentId = items.first?.id
    }

    var current: CommentAnswers.Item? { items.first { $0.id == currentId } }
    /// 何件目か（1 から）。終わっていれば nil
    var position: Int? { items.firstIndex { $0.id == currentId }.map { $0 + 1 } }
    /// まだ返しても飛ばしてもいないコメント
    var pending: [CommentAnswers.Item] { items.filter { isPending($0.id) } }
    var canUndoSkip: Bool { !skips.isEmpty }

    /// 返した（この画面から送った・写真の画面で返していた）
    mutating func answer(_ id: String) {
        answered.insert(id)
        if id == currentId { advance() }
    }

    /// いまの人を飛ばす。飛ばしたコメントの id を返す
    mutating func skipCurrentPerson() -> [String] {
        guard let uid = current?.comment.uid else { return [] }
        let ids = pending.filter { $0.comment.uid == uid }.map(\.id)
        skips.append(ids)
        advance()
        return ids
    }

    /// 直前に飛ばした所へ戻る。飛ばすのをやめたコメントの id を返す
    mutating func undoSkip() -> [String] {
        guard let ids = skips.popLast() else { return [] }
        currentId = ids.first
        return ids
    }

    /// 出せなくなったコメントを外す（消された・ブロックした・写真が見られなくなった）
    mutating func remove(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        if let currentId, ids.contains(currentId) {
            answered.formUnion(ids)
            advance()
        }
        items.removeAll { ids.contains($0.id) }
        skips = skips.map { $0.filter { !ids.contains($0) } }.filter { !$0.isEmpty }
    }

    private func isPending(_ id: String) -> Bool {
        !answered.contains(id) && !skips.contains { $0.contains(id) }
    }

    /// 次の、まだのコメントへ（無ければ終わり）
    private mutating func advance() {
        guard let index = items.firstIndex(where: { $0.id == currentId }) else { return }
        currentId = items[(index + 1)...].first { isPending($0.id) }?.id
    }
}
