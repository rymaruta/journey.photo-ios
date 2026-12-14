import Foundation

/// 「旅のいま」（2026-12-14・デザインの頁23の案3・owner「3つとも作る」）の、画面を持たない決まり。
///
/// 旅の日にホームの「旅の途中」の札を押すと開く1枚。**次に行く場所を大きく1つ**、その下に今日の予定を並べる。
/// 「着いた」を押すと次の場所へ進む（進み具合は端末にだけ残す・`TripNowProgress`）。
///
/// 時刻と移動は**端末で計算する目安**（`TripTimes` と同じ見積もり）。サーバーもプランの形も変えない。
/// 画面は `Features/Trips/TripNowView.swift`
enum TripNow {

    /// 今日の1か所
    struct Stop: Equatable, Identifiable {
        /// `SavedSpotsTrip.itemKey`（同じ日に同じ場所が2回あっても行を分けるため、画面では番号と組にする）
        let key: String
        let name: String
        let coords: Photo.Coords?
        /// 滞在の目安（分・`TripTimes.stayMinutes`）
        let stay: Int
        /// 時間帯の案内（`TripTimes.Stop.times` と同じ綴り）
        let times: [String]

        var id: String { key }

        init(key: String, name: String, coords: Photo.Coords?, stay: Int = TripTimes.defaultStay, times: [String] = []) {
            self.key = key
            self.name = name
            self.coords = coords
            self.stay = stay
            self.times = times
        }
    }

    /// 今日の予定の行の印（模型の「済」「次」「これから」）
    enum Mark: Equatable {
        case done, next, later

        var label: String {
            switch self {
            case .done: return L("済", "Done")
            case .next: return L("次", "Next")
            case .later: return L("これから", "Later")
            }
        }
    }

    struct Row: Equatable, Identifiable {
        let index: Int
        let stop: Stop
        /// 着く時刻の目安（分）。移動の分からない区間より後は nil
        let arrive: Int?
        let mark: Mark

        var id: Int { index }
    }

    // MARK: - 進み具合

    /// 「着いた」を押した数を、今日の場所の数に収める（日程が減ったあとに大きいまま残っていても崩さない）
    static func clamp(_ arrived: Int, count: Int) -> Int {
        min(max(0, arrived), max(0, count))
    }

    /// 次の場所（0 から）。全部着いたら nil
    static func nextIndex(arrived: Int, count: Int) -> Int? {
        let done = clamp(arrived, count: count)
        return done < count ? done : nil
    }

    /// 今日の予定の行（着く時刻の目安と印）。時刻は `TripTimes.schedule` と同じ積み方（出発の時刻から、滞在と移動を足す）
    static func rows(_ stops: [Stop], arrived: Int, start: Int) -> [Row] {
        let done = clamp(arrived, count: stops.count)
        let arrive = arrivals(stops, start: start)
        return stops.enumerated().map { i, stop in
            let mark: Mark = i < done ? .done : (i == done ? .next : .later)
            return Row(index: i, stop: stop, arrive: arrive.indices.contains(i) ? arrive[i] : nil, mark: mark)
        }
    }

    /// 着く時刻の目安（分）。1か所目は出発の時刻。**座標の分からない区間・遠い区間より後は nil**
    /// （`TripTimes.scheduleMoveMinutes` が nil を返す所から先は時刻を言わない）
    static func arrivals(_ stops: [Stop], start: Int) -> [Int?] {
        let moves: [Int?] = stops.indices.map { i in
            i == 0 ? 0 : TripTimes.scheduleMoveMinutes(stops[i - 1].coords, stops[i].coords)
        }
        let day = TripTimes.schedule(start: start,
                                     stops: stops.map { TripTimes.Stop(name: $0.name, stay: $0.stay, times: $0.times) },
                                     moves: moves, light: nil)
        return day.rows.map(\.arrive)
    }

    // MARK: - 言葉

    /// 「11:00ごろの予定」。時刻の分からない場所は nil（作り話をしない）
    static func plannedLine(_ arrive: Int?) -> String? {
        guard let arrive else { return nil }
        return L("\(TripTimes.clock(arrive))ごろの予定", "Planned around \(TripTimes.clock(arrive))")
    }

    /// 歩く速さ（時速 km）。道のりはまっすぐの 1.3 倍（`TripTimes.roughMoveMinutes` と同じ）
    static let walkKmPerHour = 4.5
    /// 歩いて行ける目安（分）。これより長ければ乗り物の目安を出す
    static let walkLimit = 25

    /// 前の場所からの移動の目安。「ひがし茶屋街から歩いて約15分」「金沢城公園から車で約25分」。
    /// 座標が分からない・遠すぎる（`TripTimes.roughKm` より先）・同じ場所なら nil
    static func moveLine(from previous: Stop?, to stop: Stop) -> String? {
        guard let previous, let a = previous.coords, let b = stop.coords, a != b else { return nil }
        let km = TripAICandidates.km(a, b)
        let walk = max(1, Int((km * 1.3 / walkKmPerHour * 60).rounded()))
        if walk <= walkLimit {
            return L("\(previous.name)から歩いて約\(walk)分", "About \(walk) min on foot from \(previous.name)")
        }
        guard km <= TripTimes.roughKm else { return nil }
        let ride = TripTimes.roughMoveMinutes(a, b)
        return L("\(previous.name)から車で約\(TripTimes.duration(ride))",
                 "About \(TripTimes.duration(ride)) by car from \(previous.name)")
    }

    /// 日の入りの言い方。3時間より前は時刻、3時間を切ったら残り、沈んだあとは言わない
    static let sunsetCountdown = 3 * 60

    /// 次の場所の光の一行。`now` と `sunset` はその日の 0:00 からの分（端末の時計）
    static func lightLine(now: Int, sunset: Int?) -> String? {
        guard let sunset, now < sunset else { return nil }
        let left = sunset - now
        if left <= sunsetCountdown {
            return L("日の入りまであと\(TripTimes.duration(left))", "\(TripTimes.duration(left)) until sunset")
        }
        return L("今日の日の入りは\(TripTimes.clock(sunset))", "Sunset today at \(TripTimes.clock(sunset))")
    }

    /// 全部着いたあとの、明日の一行。「明日は9:00ごろに白山へ向かう予定です」。明日の予定が無ければ nil
    static func tomorrowLine(firstName: String?, start: Int) -> String? {
        guard let firstName, !firstName.isEmpty else { return nil }
        return L("明日は\(TripTimes.clock(start))ごろに\(firstName)へ向かう予定です",
                 "Tomorrow you head to \(firstName) around \(TripTimes.clock(start)).")
    }

    /// 見出しの眉（「旅の途中　2日目」）
    static func eyebrow(dayNumber: Int) -> String {
        L("旅の途中\u{2002}\(dayNumber)日目", "On a trip\u{2002}Day \(dayNumber)")
    }

    /// 次の場所の読み上げ（「次の場所、兼六園、11時ごろの予定」）
    static func spokenNext(_ row: Row, move: String?, light: String?) -> String {
        var parts = [L("次の場所", "Next stop"), row.stop.name]
        if let arrive = row.arrive { parts.append(L("\(TripTimes.spokenClock(arrive))ごろの予定", "planned around \(TripTimes.clock(arrive))")) }
        if let move { parts.append(move) }
        if let light { parts.append(light) }
        return parts.joined(separator: L("、", ", "))
    }

    static var doneTitle: String { L("今日の予定はここまで", "That's everything for today") }
    static var emptyTitle: String { L("今日の予定はまだありません", "Nothing planned for today yet") }
    static var offlineNote: String {
        L("圏外でも、この画面と今日の予定は見られます", "You can see this screen and today's plan without a signal.")
    }
    static var estimateNote: String {
        L("時刻と移動の時間は目安です", "Times and travel times are estimates.")
    }
}

/// 「着いた」を押した数（端末にだけ残す。プランと日付ごと）。サーバーには送らない
@MainActor
final class TripNowProgress {
    /// 見本のプラン（`-JPTripPlanFixture`）の間は、開くたびに初めから（UI テストを何度流しても同じ画面になるように）
    static let shared: TripNowProgress = {
        guard TripPlanFixture.isOn, let fixture = UserDefaults(suiteName: fixtureSuite) else { return TripNowProgress() }
        fixture.removePersistentDomain(forName: fixtureSuite)
        return TripNowProgress(defaults: fixture)
    }()
    nonisolated static let fixtureSuite = "JPTripNowFixture"

    nonisolated static let defaultsKey = "tripNowArrived.v1"
    /// 古い日の分を残さない数（旅は長くても数十日）
    nonisolated static let keep = 60

    private let defaults: UserDefaults
    private var values: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.values = (defaults.dictionary(forKey: Self.defaultsKey) as? [String: Int]) ?? [:]
    }

    nonisolated static func key(planId: String, ymd: String) -> String { "\(planId)|\(ymd)" }

    func arrived(planId: String, ymd: String) -> Int {
        values[Self.key(planId: planId, ymd: ymd)] ?? 0
    }

    func set(_ arrived: Int, planId: String, ymd: String) {
        let k = Self.key(planId: planId, ymd: ymd)
        values[k] = arrived > 0 ? arrived : nil
        // 日付の古い順に落とす（鍵の後ろが YYYY-MM-DD）
        if values.count > Self.keep {
            let sorted = values.keys.sorted { ($0.split(separator: "|").last ?? "") < ($1.split(separator: "|").last ?? "") }
            for old in sorted.prefix(values.count - Self.keep) { values[old] = nil }
        }
        defaults.set(values, forKey: Self.defaultsKey)
    }
}
