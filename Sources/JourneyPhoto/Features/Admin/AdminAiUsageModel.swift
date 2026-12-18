import SwiftUI

/// 「AI の使用量」の画面が持つ状態（管理者だけ）。
///
/// 2026-12-18 判断: 通常の読み込み（全体の月と日の行だけ。安い）と、利用者の内訳（`?people=1`・表を Scan する重い読み取り）を
/// **別の状態**にする。内訳は運営が押したときだけ読み、引いて更新・「もう一度」では読み直さない（押し直してもらう）。
/// 権限が無い（サーバーが 404 / 403）ときは、どちらの読み込みでも画面ごと `unavailable` にして中身を出さない。
/// 読めなかったときは数を 0 にせず「—」と「もう一度」を出す
@MainActor
final class AdminAiUsageModel: ObservableObject {

    enum Phase: Equatable {
        case loading
        case loaded(AdminAiUsage)
        case failed(String)
        /// 権限が無い。**何も出さない**
        case unavailable
    }

    enum PeoplePhase: Equatable {
        /// まだ押していない
        case idle
        case loading
        case loaded(AdminAiUsage.People)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var peoplePhase: PeoplePhase = .idle

    private let service: any AdminAiUsageServing
    /// いちばん新しい読み込みだけが答えを書く
    private var loadToken = 0
    private var peopleToken = 0

    init(service: any AdminAiUsageServing) {
        self.service = service
    }

    var usage: AdminAiUsage? {
        if case .loaded(let usage) = phase { return usage }
        return nil
    }

    /// 全体の使用量を読む。**読み直すと、内訳は未取得に戻す**（古い内訳を新しい月の数のように見せない）
    func load(force: Bool = false) async {
        if !force, case .loaded = phase { return }
        loadToken += 1
        peopleToken += 1
        let token = loadToken
        if case .loaded = phase {} else { phase = .loading }
        peoplePhase = .idle
        do {
            let usage = try await service.load(people: false)
            guard token == loadToken else { return }
            phase = .loaded(usage)
        } catch is CancellationError {
            // 画面を閉じた・引いた手を離した。失敗にはしない（引き直しの最中なら、新しい読み込みが書く）
            return
        } catch {
            guard token == loadToken else { return }
            phase = AdminAccess.isUnavailable(error) ? .unavailable : .failed(AdminAccess.failureMessage(error))
        }
    }

    /// 利用者の内訳を読む（重い読み取り。押したときだけ）。二度押しは受けない
    func loadPeople() async {
        if case .loading = peoplePhase { return }
        guard case .loaded = phase else { return }
        peopleToken += 1
        let token = peopleToken
        peoplePhase = .loading
        do {
            let usage = try await service.load(people: true)
            guard token == peopleToken else { return }
            // 答えに people が無いのは数えられなかったのと同じ（0 人と見せない）
            peoplePhase = .loaded(usage.people ?? AdminAiUsage.People(available: false))
        } catch is CancellationError {
            guard token == peopleToken else { return }
            peoplePhase = .idle
        } catch {
            guard token == peopleToken else { return }
            if AdminAccess.isUnavailable(error) {
                phase = .unavailable
                peoplePhase = .idle
            } else {
                peoplePhase = .failed(AdminAccess.failureMessage(error))
            }
        }
    }
}

/// 使った割合の段（色だけでなく、印と文でも分ける）
enum AdminAiUsageLevel: Equatable {
    /// 割合が分からない（行が無い・欠けている）
    case unknown
    case normal
    /// 上限が近い
    case near
    /// 上限に達した（サーバーの AI は止まる）
    case reached
}

/// 1日ぶんの枠（記録の無い日は `entry` が nil。0 にしない）
struct AdminAiDaySlot: Equatable {
    let day: Int
    let entry: AdminAiUsage.Day?
}

/// 画面の文と数の整え方（試験で確かめるため、ここに置く）。**金額の上限はここに書かない**——サーバーが返した値だけを出す
enum AdminAiUsageText {

    /// この割合から「上限が近い」と知らせる
    static let nearRatio = 0.8

    static var title: String { L("AI の使用量", "AI usage") }
    static var detail: String { L("今月の金額と回数、1日ごとの推移", "This month's cost and calls, day by day") }
    static var noRecord: String { L("記録がありません", "No records") }
    static var thisMonthHeader: String { L("今月の全体", "This month, all users") }
    static var dailyHeader: String { L("1日ごとの推移", "Day by day") }
    static var compareHeader: String { L("先月との比べ", "Compared with last month") }
    static var peopleHeader: String { L("利用者の内訳", "Users") }
    static var retry: String { L("もう一度", "Try again") }
    static var peopleFailedTitle: String { L("利用者の内訳を読み込めませんでした", "Couldn't load the user breakdown") }
    /// 「いつ時点の数か」（引いて更新で変わる）。読めない時刻は出さない
    static func asOf(_ generatedAt: String?) -> String? {
        guard let generatedAt, let date = ServerDate.parse(generatedAt) else { return nil }
        let f = DateFormatter()
        f.dateFormat = L("M月d日 H:mm", "M/d H:mm")
        f.timeZone = TimeZone(identifier: "Asia/Tokyo")
        return L("\(f.string(from: date)) 時点", "As of \(f.string(from: date))")
    }
    static var loadFailedTitle: String { L("AI の使用量を読み込めませんでした", "Couldn't load AI usage") }
    static var thisMonthSoFar: String { L("今月（ここまで）", "This month so far") }
    static var lastMonthLabel: String { L("先月", "Last month") }
    static var usedShare: String { L("月の上限に対する割合", "Share of the monthly limit") }
    static var calls: String { L("回数", "Calls") }
    /// 実際の止めは日割り（サーバーの `globalAllowance`）。アプリは日割りを計算せず、「止まっていない」とも言わない
    static var dailyStopNote: String {
        L("実際の止めは日割りなので、月の途中でも止まることがあります。",
          "The actual stop is prorated by day, so it can happen mid-month.")
    }
    static var gapNote: String { L("棒の無い日は、記録がありません", "Days without a bar have no records") }

    // 利用者の内訳
    static var loadPeople: String { L("利用者の内訳を読み込む", "Load the user breakdown") }
    static var loadPeopleNote: String {
        L("利用者ごとの記録を数えるため、時間がかかり、サーバーに負担がかかります。必要なときだけ押してください。",
          "This counts every user's records, so it takes a while and puts load on the server. Only use it when you need it.")
    }
    static var peopleUnavailable: String { L("今は数えられません", "Can't count right now") }
    static var peopleUnavailableDetail: String {
        L("記録が多すぎて、時間内に数え終わりませんでした。あとでもう一度お試しください。",
          "There are too many records to count in time. Try again later.")
    }
    static var usersWithUse: String { L("今月に使った人", "Users this month") }
    static var usersAtCostCap: String { L("1人の上限に届いた人", "Users at their own limit") }
    static var tripCalls: String { L("旅行プランの回数", "Trip plan calls") }
    static var askCalls: String { L("AI に頼むの回数", "Ask AI calls") }
    static var peopleNote: String {
        L("人数と回数の合計だけです。人ごとの記録は出ません。回数には、端末の AI の回も含みます。", "Totals only. Nothing per person. Calls include on-device AI.")
    }

    // MARK: 数

    /// 金額（円）。整数ならそのまま、小数があれば 1 桁。**nil は「—」**（0 円にしない）
    static func yen(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        let text = formatter.string(from: NSNumber(value: value)) ?? "\(value)"
        return L("\(text)円", "¥\(text)")
    }

    static func callCount(_ value: Int?) -> String {
        guard let value else { return "—" }
        return L("\(value.formatted())回", "\(Plural.count(value, "call"))")
    }

    static func peopleCount(_ value: Int?) -> String {
        guard let value else { return "—" }
        return L("\(value.formatted())人", "\(Plural.count(value, "user"))")
    }

    /// 割合（%）。nil は「—」
    static func percent(_ ratio: Double?) -> String {
        guard let ratio, ratio.isFinite else { return "—" }
        return "\(Int((ratio * 100).rounded()))%"
    }

    // MARK: 日付

    /// "2026-12" → 「12月」。読めなければそのまま
    static func monthName(_ month: String?) -> String {
        guard let month else { return "—" }
        let parts = month.split(separator: "-")
        guard parts.count == 2, let m = Int(parts[1]), (1...12).contains(m) else { return month }
        return L("\(m)月", "Month \(m)")
    }

    /// "2026-12-05" → 「12月5日」。読めなければそのまま
    static func dayName(_ date: String) -> String {
        let parts = date.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return date }
        return L("\(m)月\(d)日", "\(m)/\(d)")
    }

    static func dayNumber(_ date: String) -> Int? {
        let parts = date.split(separator: "-")
        guard parts.count == 3, let d = Int(parts[2]), (1...31).contains(d) else { return nil }
        return d
    }

    /// "2026-12" の日数。読めなければ nil
    static func daysInMonth(_ month: String?) -> Int? {
        guard let month else { return nil }
        let parts = month.split(separator: "-")
        guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        guard let first = calendar.date(from: DateComponents(year: y, month: m, day: 1)) else { return nil }
        return calendar.range(of: .day, in: .month, for: first)?.count
    }

    // MARK: 段

    static func level(ratio: Double?) -> AdminAiUsageLevel {
        guard let ratio, ratio.isFinite else { return .unknown }
        if ratio >= 1 { return .reached }
        if ratio >= nearRatio { return .near }
        return .normal
    }

    /// 段の文（色が見えなくても分かる）。普通のときは出さない
    static func levelText(_ level: AdminAiUsageLevel) -> String? {
        switch level {
        case .unknown, .normal: return nil
        case .near:
            return L("月の枠が近づいています（\(percent(nearRatio))を超えました）", "Close to the monthly limit (over \(percent(nearRatio)))")
        case .reached:
            return L("月の上限に達しました。サーバーの AI は止まっています", "The monthly limit is reached. Server AI is stopped.")
        }
    }

    /// 段の印（形でも分ける）
    static func levelSymbol(_ level: AdminAiUsageLevel) -> String? {
        switch level {
        case .unknown, .normal: return nil
        case .near: return "exclamationmark.triangle"
        case .reached: return "exclamationmark.octagon"
        }
    }

    // MARK: 上限

    /// 全体の月の上限（円）。**サーバーが返した limits を先に使う**。無ければ月の行の値
    static func globalCap(_ usage: AdminAiUsage, month: AdminAiUsage.Month? = nil) -> Double? {
        usage.limits?.globalMonthCapYen ?? month?.capYen ?? usage.thisMonth?.capYen
    }

    /// 上限の説明の文。**数はサーバーが返した値だけ**。欠けている数は「—」
    static func limitNote(_ limits: AdminAiUsage.Limits?, fallbackGlobal: Double?) -> String {
        let global = yen(limits?.globalMonthCapYen ?? fallbackGlobal)
        let user = yen(limits?.userMonthCapYen)
        return L("上限は、全体で月 \(global)、1人あたり月 \(user) です。全体の上限に達すると、サーバーの AI は止まります。",
                 "Limits: \(global) per month in total, \(user) per person. Server AI stops when the total limit is reached.")
    }

    // MARK: 1日ごとの推移

    /// 月の全部の日を並べる。記録の無い日は `entry` が nil
    static func slots(_ month: AdminAiUsage.Month) -> [AdminAiDaySlot] {
        var byDay: [Int: AdminAiUsage.Day] = [:]
        for day in month.days {
            guard let n = dayNumber(day.date) else { continue }
            byDay[n] = day
        }
        let count = max(daysInMonth(month.month) ?? 0, byDay.keys.max() ?? 0)
        return (0..<count).map { AdminAiDaySlot(day: $0 + 1, entry: byDay[$0 + 1]) }
    }

    /// 金額がいちばん多い日（同じなら早い日）。金額が読める日が無ければ nil
    static func peak(_ month: AdminAiUsage.Month) -> AdminAiUsage.Day? {
        month.days.filter { $0.costYen != nil }.sorted { $0.date < $1.date }
            .max { ($0.costYen ?? 0) < ($1.costYen ?? 0) }
    }

    /// 推移の読み上げと、棒の下の一行（色や高さが見えなくても分かる）
    static func chartSummary(_ month: AdminAiUsage.Month) -> String {
        guard !month.days.isEmpty else { return noRecord }
        let recorded = L("記録のある日 \(month.days.count)日", "\(Plural.count(month.days.count, "day")) with records")
        guard let peak = peak(month) else { return recorded }
        let peakText = L("いちばん多い日は \(dayName(peak.date))、\(yen(peak.costYen))、\(callCount(peak.calls))",
                         "Busiest day: \(dayName(peak.date)), \(yen(peak.costYen)), \(callCount(peak.calls))")
        return L("\(recorded)。\(peakText)", "\(recorded). \(peakText)")
    }
}
