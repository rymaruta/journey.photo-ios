import Foundation

/// お知らせの1行に出す文言・経過時間・まとめ方（板 15）。
///
/// **サーバーが返していないものはここで作らない。** 写真へのコメントの本文は
/// 2026-11-18 から抜粋（`text`）が届くので、板の「：「[コメント本文]」」を出す（案 B4）。
/// 抜粋を持たない古い行と、ストーリー返信の本文（`storyReplies.ts` が焼き込んでいない）は出さない。
enum NotificationText {

    /// 押した写真が一覧に無かった（消された・見られなくなった・2026-11-30 判断。前は通信の失敗と同じ「今は開けません」だった）
    static var photoGoneMessage: String {
        L("この写真は削除されたか、見られなくなりました", "This photo was deleted or is no longer available")
    }
    /// 押した写真を読めなかった（通信の失敗・圏外）。知らせに「もう一度」を添える
    static var photoOpenFailedMessage: String { L("写真を開けませんでした", "Couldn't open the photo") }

    /// 画面の1行。いいねは同じ写真のぶんを1行にまとめるので、
    /// 先頭（いちばん新しい）1件と「ほか何人」を持つ。
    struct Entry: Identifiable, Equatable {
        /// いちばん新しい1件。時刻・相手・写真・行き先はこれを使う
        let lead: AppNotification
        /// 先頭の人を除いた、別の人の数（同じ人の重複は数えない）
        let others: Int
        /// まとめた中に未読が1件でもあるか
        let unread: Bool
        /// まとめた中に、その人にとって初めてのいいね・コメントが在るか（2026-11-08・`FirstReaction`）
        var firstReaction: FirstReaction.Kind? = nil
        /// まとめた行の id（押したら全部を既読にする・最高の案「新しい案」5）
        var memberIds: [String] = []
        /// まとめた行の2人目（先頭とは別の人の、いちばん新しい1件）。顔を2つ重ねて出す（2026-12-28 判断・板 Notifications）。
        /// 1人だけの行は nil
        var second: AppNotification? = nil

        var id: String { lead.id }
    }

    /// 名前（太字）と、そのあとの文。**名前だけ太くする**ために分けて返す
    struct Line: Equatable {
        let who: String
        let rest: String
        /// コメントの本文（かぎかっこ付き）。「だれが」の下の行に分けて出す（2026-12-23 判断・札 #1055 の行11。
        /// 前は全角コロンでつないだ長い1文で、だれが何をしたかを先に読めなかった）
        var quote: String? = nil
        /// 読み上げの1文（見た目は2行でも、押せる行としては1つ）
        var plain: String { who + rest + (quote.map { L("：", ": ") + $0 } ?? "") }
    }

    /// コメントの本文の段数の上限（抜粋は 80 字まで届く・案 B4）
    static let quoteLineLimit = 3

    // MARK: - 未読

    /// 未読の行の id。
    ///
    /// **サーバーの `unread` は「先頭から何件」という位置の数**
    /// （`api-user/src/notify.ts` の `visibleUnread`: 追記は先頭へ、
    /// 既読化は数を 0 にするだけ）。行ごとの既読の印は持っていないので、
    /// 先頭の `unread` 件を未読として扱う。ブロックした相手のぶんは
    /// サーバーが一覧と数の両方から先に抜いているので、位置はずれない。
    static func unreadIds(_ rows: [AppNotification], unread: Int) -> Set<String> {
        Set(rows.prefix(max(0, unread)).map(\.id))
    }

    /// 一覧の終わりの一言（最高の案「新しい案」5・2026-12-21）。サーバーは新しい方から50件だけ持つ（`notify.ts` の `NOTIFS_MAX`）。
    /// 下まで見た人に、まだ続きがあるのか分からないままにしない
    static var endOfList: String { L("これより前のお知らせはありません", "No earlier activity") }

    // MARK: - まとめ

    /// **同じ写真へのいいねを1行にまとめる**（板の「[user] ほか N人 が
    /// いいねしました」）。並びは変えない——まとめた行は、その中で
    /// いちばん新しい1件の位置に出る。
    ///
    /// まとめるのは**いいねだけ**。コメント・返信は1件ずつ言葉が違い
    /// （本文をサーバーが載せるようになったときに畳むと読めなくなる）、
    /// フォローは写真を伴わない。写真の id が空のいいねもまとめない。
    static func collapse(_ rows: [AppNotification], unreadIds: Set<String> = [],
                         firstReactions: [String: FirstReaction.Kind] = [:]) -> [Entry] {
        var order: [String] = []
        var leads: [String: AppNotification] = [:]
        var people: [String: [String]] = [:]
        var unread: [String: Bool] = [:]
        var firsts: [String: FirstReaction.Kind] = [:]
        var members: [String: [String]] = [:]
        var seconds: [String: AppNotification] = [:]
        for row in rows {
            let key: String
            if row.kind == .like, let photo = row.photoId, !photo.isEmpty {
                key = "like|\(photo)"
            } else {
                key = "row|\(row.id)|\(order.count)"
            }
            if leads[key] == nil {
                order.append(key)
                leads[key] = row
                people[key] = []
            }
            let person = personKey(row)
            if !(people[key]?.contains(person) ?? false) {
                people[key]?.append(person)
                if people[key]?.count == 2 { seconds[key] = row }
            }
            unread[key] = (unread[key] ?? false) || unreadIds.contains(row.id)
            members[key, default: []].append(row.id)
            if let first = firstReactions[row.id] { firsts[key] = first }
        }
        return order.compactMap { key in
            guard let lead = leads[key] else { return nil }
            return Entry(lead: lead, others: max(0, (people[key]?.count ?? 1) - 1),
                         unread: unread[key] ?? false, firstReaction: firsts[key], memberIds: members[key] ?? [lead.id],
                         second: seconds[key])
        }
    }

    /// 同じ人かどうか。**id が無ければ名前、名前も無ければ別人として数える**
    private static func personKey(_ row: AppNotification) -> String {
        if let id = row.byId, !id.isEmpty { return "id:\(id)" }
        if let name = row.byName, !name.isEmpty { return "name:\(name)" }
        return "row:\(row.id)"
    }

    // MARK: - 文言

    /// 行に出す名前。退会した人は伏せ、名前の無い古い通知は「だれか」で補う
    static func who(_ row: AppNotification) -> String {
        (row.deleted == true) ? Labels.Common.deletedUser : (row.byName ?? L("だれか", "Someone"))
    }

    /// 左のアイコン（プロフィールを開く）の読み上げ。**名前は行と同じ `who` で補う**
    /// ——素のまま埋めると、名前の無い通知で「 のプロフィールを開く」と読まれる
    static func openProfileLabel(_ row: AppNotification) -> String {
        let name = who(row)
        return L("\(name) のプロフィールを開く", "Open \(name)'s profile")
    }

    /// 右の小窓の画像。**ストーリーへの返信は出さない**（Web の `NotificationsBell` と同じ）
    /// ——`photoSrc` は24時間で消えるストーリーの画像や動画で、小窓が壊れた画像になる
    static func thumbnailURL(_ row: AppNotification) -> URL? {
        // メダルは左にメダルの絵を出す（右の小窓は使わない）
        guard row.kind != .storyreply, row.kind != .storymention, row.kind != .badge, let src = row.photoSrc else { return nil }
        return URL(string: src)
    }

    /// 板の文言（「[user] があなたの写真にいいねしました」）。
    /// 種類の分からないものは nil——**既定の文言で嘘を出さない**。
    static func line(for entry: Entry) -> Line? {
        let row = entry.lead
        if row.kind == .badge { return badgeLine(row) }
        let who = self.who(row)
        let rest: String
        switch row.kind {
        case .like:
            if entry.others > 0 {
                rest = L(" ほか\(entry.others)人がいいねしました",
                         entry.others == 1 ? " and 1 other liked your photo"
                                           : " and \(entry.others) others liked your photo")
            } else {
                rest = L(" があなたの写真にいいねしました", " liked your photo")
            }
        case .comment:
            rest = L(" がコメントしました", " commented on your photo")
            if let text = row.commentText {
                return Line(who: who, rest: rest, quote: L("「\(text)」", "“\(text)”"))
            }
        case .follow: rest = L(" があなたをフォローしました", " followed you")
        case .storyreply: rest = L(" がストーリーに返信しました", " replied to your story")
        // 文言は Web の `NotificationsBell` と同じ（プッシュの `NOTIF_INSPIRED` とも同じ）
        case .inspired: rest = L(" があなたの写真を見て撮影しました", " took a photo inspired by yours")
        // 文言はプッシュの `NOTIF_STORY_MENTION` と同じ
        case .storymention: rest = L(" がストーリーであなたをメンションしました", " mentioned you in a story")
        // 文言はプッシュの `NOTIF_STORY_SHARE`・`NOTIF_COMMENT_REPLY` と同じ（札 #541）
        // 2026-11-30 確かめた: `storyshare` は 2026-11-12 から作られない（#577・`stories.ts`）が、お知らせは日数では消えず、
        // 1人につき新しい方から50件まで残る（`notify.ts` の `NOTIFS_MAX`）。11-11〜12 に届いた行は、その人に新しいお知らせが
        // 50件届くまで一覧に残るので、行の文言と行き先（紹介された自分の写真）は残す。消してよいのは、そのころの行が
        // 押し出されたと言えるとき（サーバーで古い `storyshare` を消す作業をしたときなど）
        case .storyshare: rest = L(" があなたの写真をストーリーで紹介しました", " shared your photo in a story")
        case .commentreply: rest = L(" があなたのコメントに返信しました", " replied to your comment")
        // 文言はプッシュの `NOTIF_COMMENT_MENTION` と同じ（#901）
        case .commentmention: rest = L(" がコメントであなたをメンションしました", " mentioned you in a comment")
        // 光と天気の知らせは一覧の行にならない（プッシュだけ）
        case .badge, .light, .none: return nil
        }
        return Line(who: who, rest: rest)
    }

    /// 新しいメダル（板 15・2026-10-09）: 「**朝の光**のメダルを手に入れました · 銅」。
    /// 太字はメダルの名前。**知らない鍵（絵の無いバッジ）は出さない**——既定の文言で嘘を出さない
    static func badgeLine(_ row: AppNotification) -> Line? {
        guard let key = row.key, BadgeCatalog.isKnown(key) else { return nil }
        let name = BadgeCatalog.name(key)
        let tier = BadgeCatalog.hasTiers(key)
            ? "\u{2002}" + BadgeCatalog.tierWord(key, row.tier ?? 1) : ""
        return Line(who: name, rest: L("のメダルを手に入れました", " medal earned") + tier)
    }

    /// 行の読み上げの文。未読・初めての印を足す。（ビューの中で変数を書き換えないよう、ここに出してある）
    static func spokenLabel(_ plain: String, unread: Bool, first: FirstReaction.Kind?) -> String {
        let base = unread ? L("未読、", "Unread, ") + plain : plain
        guard let first else { return base }
        return first.eyebrow + "。" + first.note + "。" + base
    }
}
