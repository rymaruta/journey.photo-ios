import Foundation

/// 管理画面が**この端末だけ**に覚えるもの（確認の位置、通報とご意見を見た時刻、最近の操作）。端末の外へは送らない。
///
/// 2026-12-18 判断（案 `iOS 管理画面案`）: サーバーに「確認済み」の欄は無い（足すのは DB の変更で承認が要る）。
/// 運営が2人いると、確認待ちの数は端末ごとに別になる。同じ写真を2人が確認することはありうるが、害はない。
/// 覚えるのは写真の ID と時刻と操作の種類だけ（題、投稿した人、場所は入れない）

/// 確認待ちの数え方。**ここまで確認した位置（baseline）より新しい公開の写真のうち、確認済みに入れていないもの**。
/// 自分の写真は入れない（自分で出した物を自分で確かめる手間を作らない・2026-12-30）。
/// 初めて開いた端末は、7日前を位置にする（全部の写真を確認待ちにしない）
struct AdminReviewState: Codable, Equatable {

    /// この時刻以前の投稿は確認済みとみなす
    var baseline: Date
    /// 位置より新しい投稿のうち、確認済みにした写真の ID（順に確認しなくてもよいので集まりで持つ）
    var reviewed: Set<String>

    /// 初めての端末の位置（日数）
    static let firstWindowDays = 7

    static func initial(now: Date) -> AdminReviewState {
        AdminReviewState(baseline: now.addingTimeInterval(-Double(firstWindowDays) * 86_400), reviewed: [])
    }

    func isPending(_ row: AdminPhotoRow) -> Bool {
        guard row.isPublic, !row.isOwn, let date = row.createdDate else { return false }
        return date > baseline && !reviewed.contains(row.id)
    }

    mutating func markReviewed(_ ids: [String]) { reviewed.formUnion(ids) }

    /// 確認済みを取り消す。位置を進めていない（`compact` は次の読み込みのときだけ）ので、いつでも戻せる
    mutating func unmark(_ ids: [String]) { reviewed.subtract(ids) }

    /// 位置を進めて、覚える数を増やさない。まだの写真のいちばん古いものの直前まで進める
    /// （それより前の写真は、確認済みか、もう公開でない）。まだの写真が無ければ、いちばん新しい公開の写真まで進める
    mutating func compact(_ rows: [AdminPhotoRow]) {
        let dated = rows.filter(\.isPublic).compactMap { row in row.createdDate.map { (row, $0) } }
        let pending = dated.filter { isPending($0.0) }
        if let oldest = pending.map(\.1).min() {
            baseline = max(baseline, oldest.addingTimeInterval(-0.001))
        } else if let newest = dated.map(\.1).max() {
            baseline = max(baseline, newest)
        }
        let kept = Set(dated.filter { $0.1 > baseline }.map { $0.0.id })
        reviewed = reviewed.intersection(kept)
    }
}

/// 届く物の種類（管理トップの「今日やること」が、見たかどうかを分けて覚える）
enum AdminInboxKind: String, CaseIterable, Sendable { case reports, feedback }

/// 通報とご意見を、この端末で**どこまで見たか**。覚えるのは受けた時刻だけ（番号は日の中の位置なので、新しい件が来るとずれる）。
/// 初めて開いた端末は7日前（確認待ちと同じ。昔の分を全部「新しい」にしない）
struct AdminInboxSeen: Codable, Equatable {

    /// この時刻までに受けた件は見た
    var at: Date

    static func initial(now: Date) -> AdminInboxSeen {
        AdminInboxSeen(at: AdminReviewState.initial(now: now).baseline)
    }

    /// 新しい順に読んできて、前に見た所まで届いたか。`last` は読んだ最後の件の時刻、`next` は続きの目印（無ければ終わり）。
    /// 続きにあるのは、目印の日（日本の暦）と、それより前の件だけ
    func isReached(last: Date?, next: String?) -> Bool {
        guard let next else { return true }
        if let last, isSeen(last) { return true }
        guard let day = Self.startOfDay(String(next.prefix(10))) else { return false }
        return at >= day.addingTimeInterval(86_400)
    }

    /// 見た件か。時刻はサーバーのミリ秒までなので、端末に書いて読み戻したときの端数のずれ（1秒の数百万分の1）を許す
    /// （許さないと、読んだ件が次に開いたときに「新しい」へ戻ることがある）。時刻の分からない件は数えない
    func isSeen(_ date: Date?) -> Bool {
        guard let date else { return true }
        return date <= at.addingTimeInterval(0.0005)
    }

    /// "2026-12-18" の初め（口の日は日本の暦）
    static func startOfDay(_ day: String) -> Date? { ServerDate.parse("\(day)T00:00:00+09:00") }
}

/// 最近の操作の1件
struct AdminLogEntry: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case reviewed, hidden, republished, featured, unfeatured, deleted
    }

    let id: UUID
    let at: Date
    let kind: Kind
    /// まとめて操作した枚数
    let count: Int
    /// 1枚の操作のときの写真の ID（題は覚えない。開くときに一覧から引く）
    let photoId: String?

    /// 「3枚を非公開にしました」の形の一文（時刻は画面が別に出す）
    var text: String {
        let many = count > 1
        switch kind {
        case .reviewed: return many ? L("\(count)枚を確認済みにしました", "Reviewed \(Plural.count(count, "photo"))") : L("確認済みにしました", "Reviewed")
        case .hidden: return many ? L("\(count)枚を非公開にしました", "Made \(Plural.count(count, "photo")) private") : L("非公開にしました", "Made private")
        case .republished: return many ? L("\(count)枚を公開に戻しました", "Published \(Plural.count(count, "photo")) again") : L("公開に戻しました", "Published again")
        case .featured: return many ? L("\(count)枚をおすすめに出しました", "Featured \(Plural.count(count, "photo"))") : L("おすすめに出しました", "Added to featured")
        case .unfeatured: return many ? L("\(count)枚をおすすめから外しました", "Unfeatured \(Plural.count(count, "photo"))") : L("おすすめから外しました", "Removed from featured")
        case .deleted: return L("削除しました", "Deleted")
        }
    }
}

/// 最近の操作（新しい順・20件まで）
struct AdminActionLog: Codable, Equatable {
    private(set) var entries: [AdminLogEntry] = []

    static let limit = 20

    mutating func add(_ kind: AdminLogEntry.Kind, ids: [String], at: Date = Date()) {
        guard !ids.isEmpty else { return }
        entries.insert(AdminLogEntry(id: UUID(), at: at, kind: kind, count: ids.count,
                                     photoId: ids.count == 1 ? ids[0] : nil), at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    mutating func clear() { entries = [] }
}

/// 端末の中の置き場（`UserDefaults`）。ログインしている人ごとに分ける（同じ端末で別の運営が入っても混ざらない）
struct AdminDeviceStore {

    private let defaults: UserDefaults
    private let suffix: String

    init(defaults: UserDefaults = .standard, userId: String?) {
        self.defaults = defaults
        self.suffix = userId ?? "none"
    }

    private var reviewKey: String { "admin.review.v1.\(suffix)" }
    private var logKey: String { "admin.log.v1.\(suffix)" }
    private func inboxKey(_ kind: AdminInboxKind) -> String { "admin.inbox.v1.\(kind.rawValue).\(suffix)" }

    func review(now: Date = Date()) -> AdminReviewState {
        read(reviewKey) ?? .initial(now: now)
    }

    func save(_ review: AdminReviewState) { write(review, reviewKey) }

    func log() -> AdminActionLog { read(logKey) ?? AdminActionLog() }

    func save(_ log: AdminActionLog) { write(log, logKey) }

    func inboxSeen(_ kind: AdminInboxKind, now: Date = Date()) -> AdminInboxSeen {
        read(inboxKey(kind)) ?? .initial(now: now)
    }

    func save(_ seen: AdminInboxSeen, _ kind: AdminInboxKind) { write(seen, inboxKey(kind)) }

    /// 退会した人の控えを消す（`AccountLocalData`）
    static func removeData(for userId: String, defaults: UserDefaults = .standard) {
        let store = AdminDeviceStore(defaults: defaults, userId: userId)
        defaults.removeObject(forKey: store.reviewKey)
        defaults.removeObject(forKey: store.logKey)
        for kind in AdminInboxKind.allCases { defaults.removeObject(forKey: store.inboxKey(kind)) }
    }

    private func read<T: Decodable>(_ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ key: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = try? encoder.encode(value) { defaults.set(data, forKey: key) }
    }
}
