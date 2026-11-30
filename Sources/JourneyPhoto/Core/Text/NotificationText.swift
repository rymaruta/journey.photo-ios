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

        var id: String { lead.id }
    }

    /// 名前（太字）と、そのあとの文。**名前だけ太くする**ために分けて返す
    struct Line: Equatable {
        let who: String
        let rest: String
        var plain: String { who + rest }
        /// 行の段数の上限。コメントの本文を出す行だけ 3 段で切る（抜粋は 80 字まで届く・案 B4）
        var lineLimit: Int? = nil
    }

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
            if !(people[key]?.contains(person) ?? false) { people[key]?.append(person) }
            unread[key] = (unread[key] ?? false) || unreadIds.contains(row.id)
            if let first = firstReactions[row.id] { firsts[key] = first }
        }
        return order.compactMap { key in
            guard let lead = leads[key] else { return nil }
            return Entry(lead: lead, others: max(0, (people[key]?.count ?? 1) - 1),
                         unread: unread[key] ?? false, firstReaction: firsts[key])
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
        var rest: String
        switch row.kind {
        case .like:
            if entry.others > 0 {
                rest = L(" ほか\(entry.others)人 がいいねしました",
                         entry.others == 1 ? " and 1 other liked your photo"
                                           : " and \(entry.others) others liked your photo")
            } else {
                rest = L(" があなたの写真にいいねしました", " liked your photo")
            }
        case .comment:
            rest = L(" がコメントしました", " commented on your photo")
            // 本文の1行（板 Notifications「霧の人 がコメントしました：「稜線の色がきれいですね」」・案 B4）
            if let text = row.commentText {
                rest += L("：「\(text)」", ": “\(text)”")
                return Line(who: who, rest: rest, lineLimit: 3)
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

    // MARK: - 経過時間

    /// 「何分前」の書き方はアプリで1つ（2026-11-30 判断）。今日は「12分前」「3時間前」、昨日は「昨日」、
    /// 6日前までは「3日前」、それより前は「9月12日」（今年）か「2025年9月12日」（`TakenDay.label`）。
    ///
    /// 使う所: お知らせ、DM の受信箱とリクエスト（`DMText.listTime`）、写真のコメント、ホームの大きい札。
    /// Web のコメント（`lib/utils/relativeTime.ts`）も同じ決まり。
    /// 前はコメントだけ「24時間で昨日」「2026.09.12」、お知らせと DM は「10/9」と、画面ごとに割れていた。
    ///
    /// 今日のうちは分・時間で（`elapsed`）、それより前は**暦の日数**で数える——見出し
    /// （`NotificationGroups` の今日／昨日／今週＝7日未満）と食い違わないように。
    /// 端末の時計より先の時刻（サーバーの時計が少し進んでいる）は「たった今」——見出しはその行を
    /// 「今日」に入れるので、何も出さないと時刻の無い行になっていた（2026-11-12 判断）。
    /// 読めない時刻は何も出さない。
    static func ago(_ iso: String?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let iso, let date = NotificationGroups.parse(iso) else { return nil }
        if date > now { return L("たった今", "just now") }
        if calendar.isDate(date, inSameDayAs: now) {
            return elapsed(now.timeIntervalSince(date))
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 1 { return L("昨日", "yesterday") }
        if days <= 6 { return L("\(days)日前", "\(days)d ago") }
        return TakenDay.label(date, now: now, calendar: calendar)
    }

    /// 経った時間の書き方（「たった今」「12分前」「3時間前」「2日前」）。`ago` の今日の分と、
    /// 24時間で消えるストーリーの時刻（`StoryPlayback.ago`。暦の日をまたいでも「20時間前」）が使う
    static func elapsed(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 1 { return L("たった今", "just now") }
        if minutes < 60 { return L("\(minutes)分前", "\(minutes)m ago") }
        let hours = minutes / 60
        if hours < 24 { return L("\(hours)時間前", "\(hours)h ago") }
        return L("\(hours / 24)日前", "\(hours / 24)d ago")
    }

    /// 行の読み上げの文。未読・初めての印を足す。（ビューの中で変数を書き換えないよう、ここに出してある）
    static func spokenLabel(_ plain: String, unread: Bool, first: FirstReaction.Kind?) -> String {
        let base = unread ? L("未読、", "Unread, ") + plain : plain
        guard let first else { return base }
        return first.eyebrow + "。" + first.note + "。" + base
    }
}
