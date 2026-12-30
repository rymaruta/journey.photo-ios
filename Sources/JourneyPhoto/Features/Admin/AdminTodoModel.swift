import SwiftUI

/// 届いた1件のうち、「今日やること」が使うもの（受けた時刻と、返信の希望）。**本文は持たない**
struct AdminArrival: Equatable, Sendable {
    /// 受けた時刻。読めない件は、その日の初め（日本の暦）。日も無ければ nil（数えない）
    let at: Date?
    var wantsReply = false

    init(at: Date?, wantsReply: Bool = false) {
        self.at = at
        self.wantsReply = wantsReply
    }

    init(createdAt: String?, day: String?, wantsReply: Bool = false) {
        self.init(at: createdAt.flatMap(ServerDate.parse) ?? day.flatMap(AdminInboxSeen.startOfDay), wantsReply: wantsReply)
    }
}

extension AdminReportItem {
    var arrival: AdminArrival { AdminArrival(createdAt: createdAt, day: day) }
}

extension AdminFeedbackItem {
    var arrival: AdminArrival { AdminArrival(createdAt: createdAt, day: day, wantsReply: wantsReply) }
}

/// 管理トップの「今日やること」に出す、通報、ご意見、AI の費用（管理者だけ・読むだけ）。写真の分は `AdminPhotosModel`。
///
/// 2026-12-30 判断（計画「管理画面の次の直し」の1）:
/// - 新しい通報とご意見は、**この端末で前に見た分（`AdminInboxSeen`）より後に受けた物**だけを数える。
///   一覧を読み終えたとき（前に見た所まで読めたとき）に、見た時刻を進めて札を消す（`markRead`）
/// - 口は1回に14日分、50件まで。前に見た所に届くまで続けて読み、50件を超えたら「50件以上」で止める
/// - 読めなかったものは `failed`。**0 とも「無い」とも言わない**
@MainActor
final class AdminTodoModel: ObservableObject {

    enum Read<Value: Equatable>: Equatable {
        case loading, failed
        case loaded(Value)

        var value: Value? {
            if case .loaded(let value) = self { return value }
            return nil
        }
    }

    /// まだ見ていない件の数
    struct News: Equatable {
        var count = 0
        /// ほかにもある（数えるのを `maxCount` で止めた）
        var hasMore = false
        var wantsReply = 0
    }

    /// AI の費用の知らせ（枠が近い、上限に達した）
    struct AiAlert: Equatable {
        let ratio: Double
        let level: AdminAiUsageLevel
    }

    /// 数える上限（口の1回の最大と同じ）
    nonisolated static let maxCount = 50
    /// 前に見た所に届くまで読む回数の上限。意見箱の365日を14日ずつ読んでも足りる数（終わらない口を読み続けない）
    nonisolated static let maxReads = 30

    @Published private(set) var reports: Read<News> = .loading
    @Published private(set) var feedback: Read<News> = .loading
    /// 知らせることが無ければ `.loaded(nil)`
    @Published private(set) var ai: Read<AiAlert?> = .loading
    @Published private(set) var isRetrying = false

    private let inbox: any AdminInboxServing
    private let usage: any AdminAiUsageServing
    private let store: AdminDeviceStore
    private var seen: [AdminInboxKind: AdminInboxSeen] = [:]
    /// いちばん新しい読み込みだけが答えを書く
    private var tokens: [AdminInboxKind: Int] = [:]
    private var aiToken = 0

    init(inbox: any AdminInboxServing, usage: any AdminAiUsageServing, store: AdminDeviceStore, now: Date = Date()) {
        self.inbox = inbox
        self.usage = usage
        self.store = store
        for kind in AdminInboxKind.allCases {
            let mark = store.inboxSeen(kind, now: now)
            seen[kind] = mark
            store.save(mark, kind)   // 初めての端末は位置を決めて残す（開くたびに動かさない）
        }
    }

    /// 3つとも、読めたか読めなかったかが決まった
    var isSettled: Bool { reports != .loading && feedback != .loading && ai != .loading }

    // MARK: - 読み込み

    /// 3つを同時に読む。`force` なしでは、読めているものは読み直さない（子の画面から戻るたびに読まない）
    func load(force: Bool = false) async {
        async let reports: Void = loadInbox(.reports, force: force)
        async let feedback: Void = loadInbox(.feedback, force: force)
        async let ai: Void = loadAi(force: force)
        _ = await (reports, feedback, ai)
    }

    /// 「もう一度」。読めなかったものだけを読み直す（読む間も、出ている札は消さない）
    func retry() async {
        guard !isRetrying else { return }
        isRetrying = true
        defer { isRetrying = false }
        await load()
    }

    private func loadInbox(_ kind: AdminInboxKind, force: Bool) async {
        if !force, state(kind).value != nil { return }
        let mine = (tokens[kind] ?? 0) + 1
        tokens[kind] = mine
        let since = mark(kind)
        do {
            let found = try await arrivals(kind, since: since)
            guard mine == tokens[kind] else { return }
            // 読む間に一覧を見終わっていたら、見た分は数えない
            let latest = mark(kind)
            let fresh = found.items.filter { !latest.isSeen($0.at) }
            set(kind, .loaded(News(count: min(fresh.count, Self.maxCount), hasMore: found.hasMore && latest == since,
                                   wantsReply: fresh.filter(\.wantsReply).count)))
        } catch {
            // 途中でやめた回（子の画面へ進んだ）は決めない。戻ったときに読み直す
            guard mine == tokens[kind], !Task.isCancelled, !(error is CancellationError) else { return }
            set(kind, .failed)
        }
    }

    /// 前に見た所に届くまで読む。届かないまま `maxCount` 件を超えたら `hasMore`
    private func arrivals(_ kind: AdminInboxKind, since: AdminInboxSeen) async throws -> (items: [AdminArrival], hasMore: Bool) {
        var found: [AdminArrival] = []
        var cursor: String?
        for _ in 0..<Self.maxReads {
            let page = try await page(kind, before: cursor)
            found += page.items.filter { !since.isSeen($0.at) }
            if since.isReached(last: page.items.last?.at, next: page.next) || page.next == cursor { return (found, false) }
            if found.count >= Self.maxCount { return (found, true) }
            cursor = page.next
        }
        // 前に見た所まで読めていない。少ない数を正しい数のように出さない
        throw APIError.unreachable
    }

    private func page(_ kind: AdminInboxKind, before: String?) async throws -> (items: [AdminArrival], next: String?) {
        switch kind {
        case .reports:
            let page = try await inbox.reports(before: before, limit: Self.maxCount)
            return (page.items.map(\.arrival), page.next)
        case .feedback:
            let page = try await inbox.feedback(before: before, limit: Self.maxCount)
            return (page.items.map(\.arrival), page.next)
        }
    }

    /// 今月の全体の費用。普通のときは何も出さない。`force` は、上限を変える画面から戻ったときにも使う
    func loadAi(force: Bool) async {
        if !force, case .loaded = ai { return }
        aiToken += 1
        let mine = aiToken
        do {
            let answer = try await usage.load(people: false)
            guard mine == aiToken else { return }
            ai = Self.alert(answer.thisMonth)
        } catch {
            guard mine == aiToken, !Task.isCancelled, !(error is CancellationError) else { return }
            ai = .failed
        }
    }

    /// 月の行が無いのは「まだ使っていない」。行があるのに割合が読めないのは「分からない」（無いとは言わない）
    nonisolated static func alert(_ month: AdminAiUsage.Month?) -> Read<AiAlert?> {
        guard let month else { return .loaded(nil) }
        let level = AdminAiUsageText.level(ratio: month.usedRatio)
        switch level {
        case .unknown: return .failed
        case .normal: return .loaded(nil)
        case .near, .reached: return .loaded(AiAlert(ratio: month.usedRatio ?? 0, level: level))
        }
    }

    // MARK: - 見た

    /// 一覧（意見箱、通報）が読めたら呼ぶ。**前に見た所まで読めたときだけ**、見た時刻を進めて札を消す
    /// （件が多く、続きを読み込んでいない間は残す）
    func markRead(_ kind: AdminInboxKind, _ items: [AdminArrival], next: String?) {
        var mark = mark(kind)
        guard mark.isReached(last: items.last?.at, next: next) else { return }
        if let newest = items.compactMap(\.at).max(), newest > mark.at {
            mark.at = newest
            seen[kind] = mark
            store.save(mark, kind)
        }
        set(kind, .loaded(News()))
    }

    private func mark(_ kind: AdminInboxKind) -> AdminInboxSeen { seen[kind] ?? .initial(now: Date()) }

    private func state(_ kind: AdminInboxKind) -> Read<News> { kind == .reports ? reports : feedback }

    private func set(_ kind: AdminInboxKind, _ value: Read<News>) {
        switch kind {
        case .reports: reports = value
        case .feedback: feedback = value
        }
    }
}

/// 「今日やること」に並べる札（上から大事な順）。**有る物だけ**を出す
enum AdminTodoItem: Equatable {
    /// 確認待ちの写真。nil は読めなかった（「—」）
    case pending(Int?)
    case reports(AdminTodoModel.News)
    case feedback(AdminTodoModel.News)
    case ai(AdminTodoModel.AiAlert)
    case staleDrafts(Int)

    /// 画面に出す形
    struct Board: Equatable {
        var items: [AdminTodoItem] = []
        /// 読めなかったものの名前（通報、ご意見、AI の費用）
        var failed: [String] = []
        /// 形が読めず、数に入っていない写真の枚数（確認待ちが混じっているかもしれない）
        var unreadable = 0
        /// 全部読めて、何も無い。**1つでも読めていなければ言わない**
        var isAllClear: Bool { items.isEmpty && failed.isEmpty && unreadable == 0 }
    }

    /// そろうまでは nil（骨組みを出す。1つずつ届くたびに下を押し下げない）
    @MainActor
    static func board(phase: AdminPhotosModel.Phase, summary: AdminSummary?, todo: AdminTodoModel) -> Board? {
        guard phase != .loading, todo.isSettled else { return nil }
        var board = Board()
        if let summary {
            if summary.pending > 0 { board.items.append(.pending(summary.pending)) }
        } else {
            board.items.append(.pending(nil))
        }
        if let news = todo.reports.value, news.count > 0 { board.items.append(.reports(news)) }
        if let news = todo.feedback.value, news.count > 0 { board.items.append(.feedback(news)) }
        if case .loaded(let alert?) = todo.ai { board.items.append(.ai(alert)) }
        if let stale = summary?.staleDrafts, stale > 0 { board.items.append(.staleDrafts(stale)) }
        if case .loaded(let book) = phase { board.unreadable = book.dropped }
        if todo.reports == .failed { board.failed.append(AdminTodoText.reportsName) }
        if todo.feedback == .failed { board.failed.append(AdminTodoText.feedbackName) }
        if todo.ai == .failed { board.failed.append(AdminTodoText.aiName) }
        return board
    }

    var title: String {
        switch self {
        case .pending: return AdminText.pendingTitle
        case .reports: return L("新しい通報", "New reports")
        case .feedback: return L("新しいご意見", "New feedback")
        case .ai: return AdminTodoText.aiName
        case .staleDrafts: return AdminText.staleTitle
        }
    }

    var detail: String {
        switch self {
        case .pending: return AdminText.pendingDetail
        case .reports(let news): return AdminTodoText.newsDetail(news)
        case .feedback(let news): return AdminTodoText.newsDetail(news)
        case .ai(let alert): return AdminAiUsageText.levelText(alert.level) ?? ""
        case .staleDrafts: return AdminText.staleDetail(days: AdminPhotoFilter.staleDraftDays)
        }
    }

    /// 左の大きな数
    var number: String {
        switch self {
        case .pending(let count): return count?.formatted() ?? "—"
        case .reports(let news), .feedback(let news): return news.hasMore ? "\(news.count)+" : news.count.formatted()
        case .ai(let alert): return AdminAiUsageText.percent(alert.ratio)
        case .staleDrafts(let count): return count.formatted()
        }
    }

    /// 数の読み上げ（「50+」を記号で読ませない・「—」は読めなかったと言う）
    var spokenNumber: String {
        switch self {
        case .pending(nil): return AdminInboxText.failedTitle
        case .reports(let news), .feedback(let news):
            return news.hasMore ? L("\(news.count)件以上", "\(news.count) or more") : number
        default: return number
        }
    }

    /// 読めなかった数は灰
    var isKnown: Bool { self != .pending(nil) }

    /// 急がない札（左の線を真鍮にしない）
    var isCalm: Bool {
        if case .staleDrafts = self { return true }
        return false
    }

    var identifier: String {
        switch self {
        case .pending: return "admin.todo.pending"
        case .reports: return "admin.todo.reports"
        case .feedback: return "admin.todo.feedback"
        case .ai: return "admin.todo.ai"
        case .staleDrafts: return "admin.todo.stale"
        }
    }
}

/// 「今日やること」の文
enum AdminTodoText {
    static var allClear: String { L("今日やることはありません", "Nothing to do today") }
    static var reportsName: String { L("通報", "Reports") }
    static var feedbackName: String { L("ご意見", "Feedback") }
    static var aiName: String { L("AI の費用", "AI cost") }

    static func newsDetail(_ news: AdminTodoModel.News) -> String {
        var lines: [String] = []
        if news.hasMore { lines.append(L("\(news.count)件以上あります", "\(news.count) or more")) }
        if news.wantsReply > 0 { lines.append(L("\(news.wantsReply)件は返信を希望", "\(news.wantsReply) want a reply")) }
        return lines.isEmpty ? L("この端末でまだ見ていない分", "Not yet seen on this device") : lines.joined(separator: "、")
    }

    static func failed(_ names: [String]) -> String {
        L("\(names.joined(separator: "、"))を読み込めませんでした", "Couldn't load: \(names.joined(separator: ", "))")
    }
}
