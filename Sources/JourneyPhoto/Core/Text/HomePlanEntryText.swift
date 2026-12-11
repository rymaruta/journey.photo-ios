import Foundation

/// ホームの先頭の旅行プランの札（`HomeTopCard.PlanEntry`・2026-12-11 札 #875 の3）の言葉。
/// 言葉は案の頁「使いづらい画面の案」の 3 の模型のまま（そのままアプリに出せる言葉）
enum HomePlanEntryText {

    /// 眉。出発前・旅の途中の札（今の「旅行プラン」）と同じ
    static var eyebrow: String { L("旅行プラン", "TRIP PLAN") }
    static var eyebrowSpoken: String { L("旅行プラン", "Trip plan") }

    /// 行きたい場所がある: 「行きたい場所 6か所」
    static func createTitle(_ wishCount: Int) -> String {
        L("行きたい場所 \(wishCount)か所", wishCount == 1 ? "1 place to go" : "\(wishCount) places to go")
    }

    static var createLine: String { L("日付を選ぶと、日ごとの日程ができます", "Pick dates to get a day-by-day plan") }
    static var createAction: String { L("旅行プランを作る", "Make a trip plan") }

    /// 行きたい場所が無い
    static var exploreTitle: String { L("次の旅を決めよう", "Plan your next trip") }
    static var exploreLine: String { L("「行きたい」を押した場所から作れます", "Make one from places you mark as want to go") }
    static var exploreAction: String { L("観光スポットを探す", "Find spots") }

    /// プランを持つ人（日付の無いプラン・過ぎた旅だけ）。1つならそのプランを開く
    static func existingTitle(plan: TripPlan?, count: Int) -> String {
        guard let plan else { return L("旅行プラン \(count)件", count == 1 ? "1 trip plan" : "\(count) trip plans") }
        let title = plan.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? L("旅行プラン", "Trip plan") : title
    }

    static func existingLine(plan: TripPlan?) -> String {
        guard let plan else { return L("作ったプランの一覧を開きます", "Opens the trips you made") }
        return plan.startDate == nil ? L("日付はまだ決めていません", "No dates yet") : L("前の旅のプランです", "A plan from a past trip")
    }

    static func existingAction(plan: TripPlan?) -> String {
        plan == nil ? L("一覧を開く", "Open the list") : L("開く", "Open")
    }

    /// 札の中身（題・一行・ボタン）。読んでいる間は nil（骨組み）
    static func face(_ entry: HomeTopCard.PlanEntry) -> (title: String, line: String, action: String)? {
        switch entry {
        case .loading: return nil
        case .create(let n): return (createTitle(n), createLine, createAction)
        case .explore: return (exploreTitle, exploreLine, exploreAction)
        case .existing(let plan, let count): return (existingTitle(plan: plan, count: count), existingLine(plan: plan),
                                                     existingAction(plan: plan))
        }
    }

    /// 読み上げ: 「旅行プラン、行きたい場所 6か所、日付を選ぶと…、旅行プランを作る」
    static func spoken(_ entry: HomeTopCard.PlanEntry) -> String {
        guard let face = face(entry) else { return L("旅行プランを読み込み中", "Loading trip plans") }
        return [eyebrowSpoken, face.title, face.line, face.action].joined(separator: L("、", ", "))
    }
}
