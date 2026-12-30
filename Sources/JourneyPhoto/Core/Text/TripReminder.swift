import Foundation

/// **旅の前の晩と、帰った次の日の知らせ**（2026-12-30 owner 承認の案 3）。日付を入れた旅行プランから、端末の中で予約する。
/// サーバーには何も送らない。予約の出し入れは `LocalReminderCenter`。
///
///  - 前の晩の20時:「金沢の旅」「明日は8時に出発。1か所目は兼六園」。押すと日程（旅の日になっていたら「旅のいま」）
///  - 帰った次の日の20時:「おかえりなさい」「「金沢の旅」の写真を見て、載せるものを選べます」。押すと旅の日の写真の見直し
///
/// 決まり:
///  - 1つの旅に1回ずつ。予約はそれぞれ1件だけ（いちばん近い旅）
///  - **出発の時刻は、本人が選んだときだけ言う。** 日程の画面の「出発 9:00」は、選んでいない人にも出る目安
///  - 場所を1つも入れていない旅は知らせない
///  - 帰った知らせは、その旅の日に撮った写真を1枚でも載せていたら出さない。ほかの旅の間と、次の旅の前の晩にも出さない。
///    ストーリーが消える前の知らせと同じ日になるなら1日遅らせる
enum TripReminder {

    struct Plan: Equatable {
        let planId: String
        /// 鳴らす日（`YYYY-MM-DD`・端末の時刻帯）
        let day: String
        let title: String
        let body: String
        /// 1つの旅の印（`Trip.key`）
        let tripKey: String

        var fireAt: DateComponents { LocalReminderTime.components(day: day, hour: hour) }
    }

    /// 通知の識別子（入れ替えるたびに前の予約を消す）と、通知の中身の印
    static let eveIdentifier = "journey-photo.trip-eve"
    static let backIdentifier = "journey-photo.trip-back"
    static let eveKind = "tripEveReminder"
    static let backKind = "tripBackReminder"
    static let planKey = "planId"
    /// 何時に鳴らすか（端末の時刻帯）。夜の知らせを止める 23 時より前
    static let hour = 20

    /// 押した先
    enum Destination: Equatable {
        /// 日程（旅の日なら「旅のいま」）
        case eve(planId: String)
        /// 帰着済みのプランと、旅の日の写真の見直し
        case back(planId: String)
        /// プランが分からない: 旅行プランの一覧
        case list
    }

    static func destination(_ userInfo: [AnyHashable: Any]) -> Destination? {
        guard let kind = userInfo["kind"] as? String, kind == eveKind || kind == backKind else { return nil }
        guard let planId = userInfo[planKey] as? String, PathID.isSafe(planId) else { return .list }
        return kind == eveKind ? .eve(planId: planId) : .back(planId: planId)
    }

    // MARK: - 旅の日

    /// 日付のそろった旅
    struct Trip: Equatable {
        let plan: TripPlan
        let start: String
        /// 帰る日。決まっていなければ nil（いつ帰るか分からない旅には、帰った知らせを出さない）
        let end: String?

        /// 1つの旅の印。**帰る日は入れない**——帰ってから帰る日を直した人に、もう一度「おかえりなさい」を鳴らさない
        var key: String { "\(plan.planId)@\(start)" }
        /// 前の晩
        var eve: String? { TripReminder.shift(start, by: -1) }
        func covers(_ day: String) -> Bool { start <= day && day <= end ?? start }
    }

    /// 知らせる旅（早い順。同じ日なら先に作ったプラン・ホームの札と同じ）
    static func trips(_ plans: [TripPlan]) -> [Trip] {
        plans.compactMap { plan -> Trip? in
            guard plan.itemCount > 0, let start = TripPlanText.date(fromYMD: plan.startDate).map(TripPlanText.ymd) else { return nil }
            if let end = TripPlanText.date(fromYMD: plan.endDate).map(TripPlanText.ymd) {
                return end >= start ? Trip(plan: plan, start: start, end: end) : nil
            }
            return Trip(plan: plan, start: start, end: plan.days.count <= 1 ? start : nil)
        }
        .sorted { a, b in
            if a.start != b.start { return a.start < b.start }
            return (a.plan.createdAt ?? a.plan.planId) < (b.plan.createdAt ?? b.plan.planId)
        }
    }

    static func shift(_ day: String, by days: Int) -> String? {
        TripPlanText.date(fromYMD: day)
            .flatMap { TripPlanText.calendar.date(byAdding: .day, value: days, to: $0) }
            .map(TripPlanText.ymd)
    }

    // MARK: - 前の晩

    /// 次の前の晩の知らせ。
    /// - `rung`: もう鳴った旅の印（鳴ったあとに時差で日付が戻る土地へ着くと、同じ晩がもう一度来る）
    /// - `start`: 本人が選んだ出発の時刻（分）。選んでいなければ nil
    /// - `name`: 1か所目の名前。引けなければ nil
    static func eve(_ trips: [Trip], now: Date, zone: TimeZone, rung: String?, start: (Trip) -> Int?,
                    name: (TripItem) -> String?) -> Plan? {
        for trip in trips where trip.key != rung {
            guard let day = trip.eve, isAhead(day, now: now, zone: zone), !isAway(trips, on: day, besides: trip) else { continue }
            let first = firstItem(of: trip.plan, on: trip.start).flatMap(name)
            let title = trip.plan.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return Plan(planId: trip.plan.planId, day: day, title: title.isEmpty ? L("旅行プラン", "Your trip") : title,
                        body: eveBody(start: start(trip), place: first), tripKey: trip.key)
        }
        return nil
    }

    /// 出発の日の1か所目（その日に場所を入れていなければ nil）
    static func firstItem(of plan: TripPlan, on start: String) -> TripItem? {
        plan.days.indices
            .first { TripPlanText.dayDate(index: $0, day: plan.days[$0], start: plan.startDate, end: plan.endDate) == start }
            .flatMap { plan.days[$0].items.first }
    }

    static func eveBody(start: Int?, place: String?) -> String {
        let leave = start.map { L("明日は\(TripTimes.spokenClock($0))に出発", "Leaving at \(TripTimes.clock($0)) tomorrow") }
            ?? L("明日は出発の日", "Your trip starts tomorrow")
        guard let place, !place.isEmpty else { return leave }
        return leave + L("。1か所目は\(place)", ". First stop: \(place)")
    }

    // MARK: - 帰った次の日

    enum Back: Equatable {
        case set(Plan?)
        /// 自分の写真をまだ読めていないので決められない。前の予約をそのままにする
        case keep
    }

    /// 次の「おかえりなさい」。
    /// - `rung`: もう鳴った旅の印
    /// - `posted`: その期間に撮った写真を載せたか。まだ読めていなければ nil
    /// - `stayedHome`: 端末の写真を見ると出かけていない（分からなければ false）
    static func back(_ trips: [Trip], now: Date, zone: TimeZone, storyDay: String?, rung: String?,
                     posted: (_ first: String, _ last: String) -> Bool?, stayedHome: (Trip) -> Bool) -> Back {
        let today = TripPlanText.ymd(pickedIn: zone, now)
        for trip in trips.sorted(by: { ($0.end ?? "") < ($1.end ?? "") }) {
            guard let end = trip.end, trip.key != rung, hasSpot(trip.plan),
                  let day = backDay(of: trip, in: trips, storyDay: storyDay), isAhead(day, now: now, zone: zone) else { continue }
            if trip.start <= today {
                guard let posted = posted(trip.start, end) else { return .keep }
                if posted { continue }
                if end < today, stayedHome(trip) { continue }
            }
            return .set(Plan(planId: trip.plan.planId, day: day, title: L("おかえりなさい", "Welcome back"),
                             body: backBody(title: trip.plan.title), tripKey: trip.key))
        }
        return .set(nil)
    }

    static func backBody(title: String) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return L("旅の写真を見て、載せるものを選べます", "Look back at your trip photos and pick some to post")
        }
        return L("「\(title)」の写真を見て、載せるものを選べます", "Look back at your photos from \(title) and pick some to post")
    }

    /// 観光スポットを入れているか（「おかえりなさい」の札が出るのは、写真の無い観光スポットがあるとき・`TripHomecoming`）
    private static func hasSpot(_ plan: TripPlan) -> Bool {
        plan.days.contains { day in
            day.items.contains { if case .spot = $0 { return true } else { return false } }
        }
    }

    /// 帰った知らせを鳴らす日。次の日が埋まっていればその次の日、そこも埋まっていれば nil
    static func backDay(of trip: Trip, in trips: [Trip], storyDay: String?) -> String? {
        guard let end = trip.end else { return nil }
        return [1, 2].compactMap { shift(end, by: $0) }.first { day in
            day != storyDay && !trips.contains { $0.key != trip.key && ($0.eve == day || $0.covers(day)) }
        }
    }

    /// 旅の知らせが鳴る日と旅の日。見頃のお知らせ（`SeasonReminder`）はこの日を避ける
    static func busyDays(_ trips: [Trip], storyDay: String?) -> Set<String> {
        var out = Set<String>()
        for trip in trips {
            if let eve = trip.eve { out.insert(eve) }
            if let back = backDay(of: trip, in: trips, storyDay: storyDay) { out.insert(back) }
            var day = trip.start
            // 日程の日数の上限までにする（帰る日を何年も先に入れたプランで回り続けない）
            for _ in 0..<TripPlanService.daysMax where day <= trip.end ?? trip.start {
                out.insert(day)
                guard let next = shift(day, by: 1) else { break }
                day = next
            }
        }
        return out
    }

    /// その日に、ほかの旅の途中か（帰る日は家に着くので数えない）
    private static func isAway(_ trips: [Trip], on day: String, besides trip: Trip) -> Bool {
        trips.contains { $0.key != trip.key && $0.start <= day && day < $0.end ?? $0.start }
    }

    /// その日の知らせがまだ先か（開いている最中に鳴らさないよう、1分は空ける）
    static func isAhead(_ day: String, hour: Int = hour, now: Date, zone: TimeZone) -> Bool {
        LocalReminderTime.date(day: day, hour: hour, zone: zone).map { $0.timeIntervalSince(now) >= 60 } ?? false
    }
}

/// 端末の中の知らせを鳴らす時刻
enum LocalReminderTime {
    /// 予約に渡す成分。**グレゴリオ暦を付け、時刻帯は付けない**——暦が無いと和暦や仏暦の端末で過去の年になって鳴らず、
    /// 時刻帯を付けると、アプリを開かずに旅先へ移ったときに深夜に鳴りうる（鳴る時点のその土地の時刻で鳴らす）。
    /// 暦の時刻帯も端末に追従するものにする。実機での確かめはまだ
    static func components(day: String, hour: Int) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        var parts = DateComponents()
        parts.calendar = calendar
        let ymd = TakenDay.ymd(day)
        parts.year = ymd?.0
        parts.month = ymd?.1
        parts.day = ymd?.2
        parts.hour = hour
        return parts
    }

    /// その日のその時の瞬間（鳴ったかどうかを決める）
    static func date(day: String, hour: Int, zone: TimeZone) -> Date? {
        guard let (y, m, d) = TakenDay.ymd(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))
    }
}
