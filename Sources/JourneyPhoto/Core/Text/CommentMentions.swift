import Foundation

/// **コメントで @ を打って人を呼ぶ**（2026-12-14・札 #901）。
///
/// 欄で `@` を打つと候補（この写真にコメントした人、写真を投稿した人、フォロー中の人）が出て、
/// 選ぶと本文に `@名前 ` が入る。誰を呼んだかは id で別に送り（`SocialService.postComment` の `mentions`）、
/// 呼べる人かどうかはサーバーが決める（呼べない人は黙って落とす・`commentMentions.ts`）。
/// 本文の分け方は Web の `lib/utils/commentMentions.ts` と同じ決まり（2か所で変えるときは両方）
enum CommentMentions {

    /// 1つのコメントで呼べる人数（サーバーの `COMMENT_MENTIONS_MAX` と同じ）
    static let max = 5
    /// 候補の行の数の上限（欄の上に出す。多すぎると写真が隠れる）
    static let candidateLimit = 4
    /// サーバーが表示名の無い人に付ける名前（`notify.ts` の `DEFAULT_NAME`）。この名前では呼べない
    static let serverDefaultName = "名前未設定さん"

    /// 選んだ人
    struct Pick: Equatable {
        let uid: String
        let name: String
    }

    /// 候補の1人
    struct Candidate: Identifiable, Equatable {
        enum Reason: Equatable { case commenter, owner, following }
        let uid: String
        let name: String
        let username: String?
        let reason: Reason
        var id: String { uid }

        /// 行の2行目（v2 の模型: 12 の白 60%）
        var reasonLabel: String {
            switch reason {
            case .commenter: return L("この写真にコメントした人", "Commented on this photo")
            case .owner: return L("写真を投稿した人", "Posted this photo")
            case .following: return L("フォロー中", "Following")
            }
        }
    }

    /// 本文を分けた1切れ。`uid` があれば呼んだ人（真鍮で出し、押すとプロフィール）
    struct Segment: Equatable {
        let text: String
        let uid: String?
    }

    // MARK: - 欄

    /// 欄の終わりで打ちかけの `@…` の、`@` の後ろ。打ちかけでなければ nil。
    /// `@` は文の頭か空白の直後だけ（メールの宛先のような `a@b` では出さない）。`@` の後ろに空白が来たら終わり
    static func activeQuery(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at > text.startIndex {
            let before = text[text.index(before: at)]
            guard before.isWhitespace else { return nil }
        }
        let query = text[text.index(after: at)...]
        guard !query.contains(where: \.isWhitespace), query.count <= 30 else { return nil }
        return String(query)
    }

    /// 打ちかけの `@…` を `@名前 ` に置き換える。打ちかけが無ければ後ろに足す
    static func insert(_ name: String, into text: String) -> String {
        guard activeQuery(in: text) != nil, let at = text.lastIndex(of: "@") else {
            let spacer = text.isEmpty || text.last?.isWhitespace == true ? "" : " "
            return text + spacer + "@\(name) "
        }
        return String(text[..<at]) + "@\(name) "
    }

    /// 選んだ人のうち、本文にまだ `@名前` が残っている人だけ（消した人は呼ばない）。同じ人は1回、最大 `max` 人
    static func kept(_ picks: [Pick], in text: String) -> [Pick] {
        var seen: Set<String> = []
        var out: [Pick] = []
        for pick in picks where text.contains("@\(pick.name)") && !seen.contains(pick.uid) {
            seen.insert(pick.uid)
            out.append(pick)
            if out.count == max { break }
        }
        return out
    }

    /// 候補。**この写真にコメントした人 → 写真を投稿した人 → フォロー中** の順で、名前か @ユーザー名 に
    /// 打った文字を含む人だけ。自分、退会した人、名前を決めていない人、もう選んだ人は出さない
    static func candidates(query: String,
                           comments: [PhotoComment],
                           owner: UserProfile?,
                           following: [FollowUser],
                           me: String?,
                           picked: [Pick]) -> [Candidate] {
        guard picked.count < max else { return [] }
        let pool = pool(comments: comments, owner: owner, following: following, me: me, excluding: Set(picked.map(\.uid)))
        let q = query.lowercased()
        let hits = q.isEmpty ? pool : pool.filter {
            $0.name.lowercased().contains(q) || ($0.username?.lowercased().contains(q) ?? false)
        }
        return Array(hits.prefix(candidateLimit))
    }

    /// 送るときの呼ぶ人。選んだ人に加えて、**本文に `@名前 ` がそのまま残っている候補の人**も入れる
    /// （写真を替えて戻ったときや開き直したとき、本文は下書きから戻るが選んだ人は戻らない。
    /// 名前の後ろが空白か文の終わりの所だけ当てる。「@そらまめ」で「そら」を呼ばない）
    static func restored(_ picks: [Pick], in text: String,
                         comments: [PhotoComment], owner: UserProfile?, following: [FollowUser], me: String?) -> [Pick] {
        guard text.contains("@") else { return [] }
        let extra = pool(comments: comments, owner: owner, following: following, me: me, excluding: Set(picks.map(\.uid)))
            .filter { written($0.name, in: text) }
            .map { Pick(uid: $0.uid, name: $0.name) }
        return kept(picks + extra, in: text)
    }

    /// 本文に `@名前` が、後ろに空白か文の終わりを置いて書いてあるか
    static func written(_ name: String, in text: String) -> Bool {
        var rest = text[...]
        while let r = rest.range(of: "@\(name)") {
            if r.upperBound == rest.endIndex || rest[r.upperBound].isWhitespace { return true }
            rest = rest[r.upperBound...]
        }
        return false
    }

    /// 候補の元。名前は**今の名前**を先に使う（コメントの名前は書いた時点の写しで、名前を変えた人は
    /// 古いまま。サーバーは今の名前が本文にある人だけを呼ぶ・`commentMentions.ts`）
    private static func pool(comments: [PhotoComment], owner: UserProfile?, following: [FollowUser],
                             me: String?, excluding: Set<String>) -> [Candidate] {
        var seen = excluding
        if let me { seen.insert(me) }
        var current: [String: String] = [:]
        for user in following where user.deleted != true { if let name = user.name { current[user.id] = name } }
        if let owner, let name = owner.displayName { current[owner.userId] = name }
        var pool: [Candidate] = []
        func add(uid: String, name: String?, username: String?, reason: Candidate.Reason) {
            guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  name != serverDefaultName, name != Labels.Common.unnamedUser,
                  !seen.contains(uid) else { return }
            seen.insert(uid)
            pool.append(Candidate(uid: uid, name: name, username: username, reason: reason))
        }
        // 一覧は新しい順。最近話した人ほど上に
        for comment in comments where !comment.isFromDeletedUser {
            add(uid: comment.uid, name: current[comment.uid] ?? comment.name, username: nil, reason: .commenter)
        }
        if let owner {
            add(uid: owner.userId, name: owner.displayName, username: owner.username, reason: .owner)
        }
        for user in following where user.deleted != true {
            add(uid: user.id, name: user.name, username: user.username, reason: .following)
        }
        return pool
    }

    // MARK: - 本文

    /// 本文を、呼んだ人（`@名前`）とそれ以外に分ける。退会した人とサーバーが落とした人はふつうの文のまま。
    /// 長い名前から先に当てる（「そら」と「そらまめ」が両方いるとき「@そらまめ」を割らない）
    static func segments(_ text: String, mentions: [PhotoComment.Mention]) -> [Segment] {
        let live = mentions.filter { $0.deleted != true && !$0.name.isEmpty }
            .sorted { $0.name.count > $1.name.count }
        guard !live.isEmpty, text.contains("@") else { return [Segment(text: text, uid: nil)] }
        var out: [Segment] = []
        var plain = ""
        var i = text.startIndex
        while i < text.endIndex {
            let next = text.index(after: i)
            if text[i] == "@", let hit = live.first(where: { text[next...].hasPrefix($0.name) }) {
                if !plain.isEmpty { out.append(Segment(text: plain, uid: nil)) }
                plain = ""
                out.append(Segment(text: "@\(hit.name)", uid: hit.uid))
                i = text.index(next, offsetBy: hit.name.count)
            } else {
                plain.append(text[i])
                i = next
            }
        }
        if !plain.isEmpty { out.append(Segment(text: plain, uid: nil)) }
        return out
    }

    /// 呼んだ人の名前を押したときに開く先（本文の中のリンク）。画面の `openURL` で受けてプロフィールへ
    static let linkScheme = "journeyphoto-mention"

    static func link(_ uid: String) -> URL? {
        guard PathID.isSafe(uid) else { return nil }
        return URL(string: "\(linkScheme)://user/\(uid)")
    }

    /// `link` で作った URL から uid を取り出す。ほかの URL は nil
    static func uid(from url: URL) -> String? {
        let uid = url.lastPathComponent
        guard url.scheme == linkScheme, url.host == "user", PathID.isSafe(uid) else { return nil }
        return uid
    }
}
