import SwiftUI

/// 「意見箱」と「通報」の一覧が持つ状態（管理者だけ・読むだけ）。2つの一覧で同じ動きなので、型は1つ。
///
/// 2026-12-18 判断:
/// - **メモリだけ。** 読んだ意見と通報は、個人の文を含む。端末の記録、`UserDefaults`、ログには書かない。画面を閉じれば model ごと消える。
///   口は `no-store` を返す。権限が無い答え（404）が来たら、持っていた一覧も捨てて何も出さない
/// - 続きは前の答えの `next` をそのまま `before` に渡す。**同じ目印の件は2度並べない**（引いて更新と続きが重なっても重複しない）
/// - 読めなかったときは数や一覧を 0 件にせず、失敗の状態と「もう一度」を出す。一覧がすでにあるときの失敗は、一覧を残したまま知らせる
@MainActor
final class AdminInboxModel<Item: Identifiable & Equatable & Sendable>: ObservableObject where Item.ID == String {

    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
        /// 権限が無い。**何も出さない**
        case unavailable
    }

    typealias Fetch = @Sendable (_ before: String?) async throws -> AdminInboxPage<Item>
    /// 読めるたびに、いま持っている全部の件と続きの目印を渡す（管理トップの「新しい通報」などの札を消すのに使う）
    typealias OnRead = @MainActor (_ items: [Item], _ next: String?) -> Void

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var items: [Item] = []
    /// 続きの目印。nil なら終わり（読み込み前も nil）
    @Published private(set) var next: String?
    @Published private(set) var isLoadingMore = false
    /// 一覧がすでにあるときの失敗（引いて更新・続きの読み込み）。一覧は消さない
    @Published private(set) var notice: String?

    private let fetch: Fetch
    private let onRead: OnRead?
    /// いちばん新しい読み込みだけが答えを書く
    private var token = 0

    init(fetch: @escaping Fetch, onRead: OnRead? = nil) {
        self.fetch = fetch
        self.onRead = onRead
    }

    /// 空の答えに続きがあるとき、続けて読む回数の上限（口は1回に最大14日分しか見ない。直近が空でも、先に件がある）
    static var maxEmptyReads: Int { 6 }

    /// 先頭から読む。`force` なしでは、読めた一覧があれば読み直さない（戻ってきたときの無駄な通信を避ける）。
    /// 空で続きがあれば、上限まで続けて読む。**途中でやめたら、読む前の状態に戻す**（骨組みのまま止めない）。
    /// 失敗の状態から引いたときは、骨組みに替えない（失敗の文と「もう一度」を残したまま読み直す）
    func load(force: Bool = false) async {
        if !force, phase == .loaded { return }
        token += 1
        let mine = token
        let before = phase
        isLoadingMore = false
        if items.isEmpty, !isFailed(before) { phase = .loading }
        do {
            let result = try await read(from: nil, existing: [])
            guard mine == token else { return }
            items = result.items
            next = result.next
            notice = nil
            phase = .loaded
            onRead?(items, next)
        } catch {
            guard mine == token else { return }
            if Task.isCancelled || error is CancellationError {
                phase = before
                return
            }
            fail(error)
        }
    }

    /// 続きを読む。二度押しは受けない。空で続きがあれば、上限まで続けて読む
    func loadMore() async {
        guard phase == .loaded, !isLoadingMore, let cursor = next else { return }
        let mine = token
        isLoadingMore = true
        notice = nil
        defer { if mine == token { isLoadingMore = false } }
        do {
            let result = try await read(from: cursor, existing: items)
            guard mine == token else { return }
            items += result.items
            next = result.next
            onRead?(items, next)
        } catch {
            guard mine == token, !Task.isCancelled, !(error is CancellationError) else { return }
            fail(error)
        }
    }

    /// `cursor` から読み、件が1つも増えなければ上限まで次を読む。**同じ目印が返ったら終わり**（同じ所を読み続けない）
    private func read(from cursor: String?, existing: [Item]) async throws -> (items: [Item], next: String?) {
        var cursor = cursor
        var found: [Item] = []
        var next: String?
        for _ in 0...Self.maxEmptyReads {
            let page = try await fetch(cursor)
            found = Self.unique(page.items, after: existing)
            next = page.next == cursor ? nil : page.next
            guard found.isEmpty, let following = next else { break }
            cursor = following
        }
        return (found, next)
    }

    private func isFailed(_ phase: Phase) -> Bool {
        if case .failed = phase { return true }
        return false
    }

    private func fail(_ error: Error) {
        if AdminAccess.isUnavailable(error) {
            // 持っていた中身も捨てる（権限が外れた人に、前に読んだ文を見せ続けない）
            items = []
            next = nil
            notice = nil
            phase = .unavailable
        } else if items.isEmpty {
            phase = .failed(AdminAccess.failureMessage(error))
        } else {
            notice = AdminAccess.failureMessage(error)
        }
    }

    /// 同じ目印の件を落とす（答えの中の重なりも、すでにある件との重なりも）
    nonisolated static func unique(_ page: [Item], after existing: [Item]) -> [Item] {
        var seen = Set(existing.map(\.id))
        return page.filter { seen.insert($0.id).inserted }
    }
}

/// 通報の種類の絞り込み。口の `kind` を、運営が迷わない4つにまとめる
enum AdminReportFilter: CaseIterable, Equatable {
    case all, photo, user, story, message

    var title: String {
        switch self {
        case .all: return L("すべて", "All")
        case .photo: return L("写真", "Photos")
        case .user: return L("人", "People")
        case .story: return L("ストーリー", "Stories")
        case .message: return L("メッセージ", "Messages")
        }
    }

    func includes(_ item: AdminReportItem) -> Bool {
        switch (self, item.knownKind) {
        case (.all, _): return true
        case (.photo, .photo?), (.user, .user?), (.story, .storyReply?), (.story, .storyAnswer?),
             (.message, .dm?), (.message, .group?), (.message, .tripChat?): return true
        default: return false
        }
    }
}

/// 画面の文と整え方（試験で確かめるため、ここに置く）
enum AdminInboxText {

    // 管理トップの入口
    static var feedbackTitle: String { L("意見箱", "Feedback") }
    static var feedbackDetail: String { L("アプリから届いた意見を新しい順に読む", "Read feedback from the app, newest first") }
    static var reportsTitle: String { L("通報", "Reports") }
    static var reportsDetail: String { L("届いた通報を新しい順に読む", "Read incoming reports, newest first") }

    // 状態
    static var emptyTitle: String { L("この期間には届いていません", "Nothing in this period") }
    static var feedbackEmptyMessage: String {
        L("意見箱は、過去365日の分を読めます", "Feedback from the past 365 days can be read here.")
    }
    static var reportsEmptyMessage: String {
        L("通報は、過去90日の分を読めます。この機能を付ける前に届いた通報は出ません",
          "Reports from the past 90 days can be read here. Reports received before this feature was added don't appear.")
    }
    static var failedTitle: String { L("読み込めませんでした", "Couldn't load") }
    static var tryAgain: String { L("もう一度", "Try again") }
    static var loadMore: String { L("続きを読み込む", "Load more") }
    static var loadingMore: String { L("読み込んでいます", "Loading") }
    static var feedbackEnd: String { L("ここまでです。意見箱は過去365日の分を読めます", "That's all. Feedback from the past 365 days is shown.") }
    static var reportsEnd: String { L("ここまでです。通報は過去90日の分を読めます", "That's all. Reports from the past 90 days are shown.") }
    static var moreAhead: String { L("まだ読み込んでいない分があります", "There's more that hasn't been loaded yet") }
    static var filteredEmpty: String { L("読み込んだ分には、この種類はありません", "None of this type in what's loaded so far") }
    static var filteredMore: String { L("続きを読み込むと見つかるかもしれません", "Loading more may find some") }

    // 意見
    static var wantsReply: String { L("返信を希望", "Wants a reply") }
    static var hasPhoto: String { L("写真つき", "Has a photo") }
    static var photoNote: String { L("写真はこの画面では見られません", "The attached photo can't be viewed here") }
    static var truncated: String { L("全文ではありません", "Not the full text") }
    static var unknownDay: String { L("日付不明", "Date unknown") }
    static var noText: String { L("本文はありません", "No text") }

    // 通報
    static var noReason: String { L("理由は届いていません", "No reason given") }
    static var noteLabel: String { L("補足", "Note") }

    /// 通報の種類（口の `kind`）。知らない語は「その他」（口の生の語は出さない）
    static func kindLabel(_ kind: String) -> String {
        switch AdminReportKind(rawValue: kind) {
        case .photo?: return L("写真", "Photo")
        case .user?: return L("人（プロフィール）", "Person (profile)")
        case .storyReply?: return L("ストーリーの返信", "Story reply")
        case .storyAnswer?: return L("ストーリーの質問への答え", "Story question answer")
        case .dm?: return L("メッセージ", "Message")
        case .group?: return L("グループのメッセージ", "Group message")
        case .tripChat?: return L("旅行プランの会話", "Trip plan chat")
        case nil: return L("その他", "Other")
        }
    }

    /// 通報の理由（アプリの通報の画面と同じ文）。知らない語は「その他」
    static func reasonLabel(_ reason: String) -> String {
        if reason.isEmpty { return noReason }
        return ModerationService.ReportReason(rawValue: reason)?.label ?? ModerationService.ReportReason.other.label
    }

    /// 日付の見出し。「12月18日」（今年）。読めない日は nil
    static func dayLabel(_ day: String?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let (y, m, d) = TakenDay.ymd(day) else { return nil }
        return TakenDay.label(year: y, month: m, day: d, now: now, calendar: calendar)
    }

    /// 機種と版の行。「iOS 1.2.3 18.1」の形で、中黒では区切らない。無ければ nil
    static func deviceLine(platform: String?, appVersion: String?, os: String?) -> String? {
        let parts = [platform, appVersion, os].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// 時刻（その日の中の時分）。読めなければ nil
    /// 口の「日」は日本の暦なので、時刻も日本時間で出す（端末の時差に引かれて、日の見出しとずれない）
    static let displayZone = TimeZone(identifier: "Asia/Tokyo") ?? .current

    static func time(_ iso: String?, locale: Locale = .current) -> String? {
        guard let iso, let date = ServerDate.parse(iso) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = displayZone
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar,
                                     timeZone: displayZone)
        return date.formatted(style)
    }

    /// 日ごとのまとまり（新しい順のまま、同じ日が続く所をまとめる）。日が読めない件は前の日にくっつけず、日なしのまとまりにする
    static func groups<Item: Identifiable>(_ items: [Item], day: (Item) -> String?) -> [Group<Item>] {
        var out: [Group<Item>] = []
        for item in items {
            let key = day(item)
            if let last = out.last, last.day == key {
                out[out.count - 1].items.append(item)
            } else {
                out.append(Group(day: key, items: [item]))
            }
        }
        return out
    }

    struct Group<Item: Identifiable>: Identifiable {
        let day: String?
        var items: [Item]
        var id: String { (day ?? "none") + "/" + (items.first.map { "\($0.id)" } ?? "") }
    }
}
