import Foundation

/// 「旅のいま」（2026-12-14・デザインの頁23の案3・owner「3つとも作る」）の、画面を持たない決まり。
///
/// 旅の日にホームの「旅の途中」の札を押すと開く1枚。**次に行く場所を大きく1つ**、その下に今日の予定を並べる。
/// 「着いた」を押すと、いま居る所の案内（「いま」の札）になり、次の場所はその下の1行に下がる
/// （2026-12-22・最高の案。前は「着いた」ですぐ次の場所の札に替わり、いま居る所の見どころも写真も出なかった）。
/// 着いた場所は端末にだけ残す（`TripNowProgress`）。「いま」の札の中身は `TripNowGuide`。
///
/// 時刻と移動は**端末で計算する目安**。日程の画面と同じ計算（`TripTimes.planDay`）に通し、同じ場所は同じ時刻になる
/// （2026-12-21 判断: 前は待ちと Apple の見込みを抜いた別の積み方で、日程の画面と違う時刻を出していた）。
/// サーバーもプランの形も変えない。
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
        /// 国（`TripTravel.country(of:)`・国をまたぐ区間を見分ける）。撮影地・端末に保存した中身は nil
        let country: String?

        var id: String { key }

        init(key: String, name: String, coords: Photo.Coords?, stay: Int = TripTimes.defaultStay, times: [String] = [],
             country: String? = nil) {
            self.key = key
            self.name = name
            self.coords = coords
            self.stay = stay
            self.times = times
            self.country = country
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

    // MARK: - 着いた場所
    //
    // 2026-12-21 判断: 着いた場所は**個数ではなく場所の鍵**で覚える。前は「着いた」を押した数だけを覚え、日程で場所を足す、
    // 外す、並べ替えると、着いていない場所が「済」になった。次の場所は、まだ着いていない最初の場所

    /// 着いた場所の鍵。同じ日に同じ場所が2回あるときのために、何回目かを添える（`TripShareText.keyed` と同じ考え）
    static func arrivedKeys(_ stops: [Stop]) -> [String] {
        var seen: [String: Int] = [:]
        return stops.map { stop in
            let n = seen[stop.key, default: 0]
            seen[stop.key] = n + 1
            return "\(stop.key)#\(n)"
        }
    }

    /// 前の版で覚えた数を、先頭からその数ぶんの場所に読み替える（日程が減ったあとの大きすぎる数は全部）
    static func arrived(count: Int, of stops: [Stop]) -> Set<String> {
        Set(arrivedKeys(stops).prefix(max(0, count)))
    }

    /// 次の場所（0 から）＝まだ着いていない最初の場所。全部着いたら nil
    static func nextIndex(_ stops: [Stop], arrived: Set<String>) -> Int? {
        arrivedKeys(stops).firstIndex { !arrived.contains($0) }
    }

    /// 「着いた」を押した
    static func arriving(at index: Int, _ stops: [Stop], arrived: Set<String>) -> Set<String> {
        let keys = arrivedKeys(stops)
        guard keys.indices.contains(index) else { return arrived }
        return arrived.union([keys[index]])
    }

    /// 行を押して、その場所を次にする。前の場所は着いたことにする。
    /// 着いた場所を押したとき（押しすぎて戻す・「最後の場所に戻す」）は、その場所から後ろを着いていないに戻す。
    /// まだの場所へ進むときは、後ろの着いた場所（並べ替えで後ろへ回った場所）をそのまま残す
    static func makingNext(_ index: Int, _ stops: [Stop], arrived: Set<String>) -> Set<String> {
        let keys = arrivedKeys(stops)
        guard keys.indices.contains(index), index != nextIndex(stops, arrived: arrived) else { return arrived }
        let before = arrived.union(keys[..<index])
        return arrived.contains(keys[index]) ? before.subtracting(keys[index...]) : before
    }

    // MARK: - どの札を出すか（2026-12-22）

    /// いま居る所＝最後に「着いた」を押した場所と、押した時刻。**位置は見ない**（「着いた」を押した所だけ）
    struct Here: Equatable {
        /// 着いた場所の鍵（`arrivedKeys` の1つ）
        let key: String
        let at: Date
    }

    /// 上に大きく出す札
    enum Card: Equatable {
        /// 今日の場所が無い
        case empty
        /// 次の場所（番号は 0 から）
        case next(Int)
        /// いま居る所の案内。次の場所は下の1行に下げる
        case here(Int)
        /// 全部着いた
        case done
    }

    /// 「いま」の札を出しておく長さ。**着いてから3時間**たったら、次の場所の札（最後の場所なら「今日はここまで」）に戻す。
    /// 1か所の滞在の目安は長くても2時間ほどで、それを過ぎて開いたときは、もう出ていることの方が多い
    static let hereLasts: TimeInterval = 3 * 60 * 60

    /// いま居る所の番号。着いた印を外した・日程から外した・3時間たったら nil
    static func hereIndex(_ stops: [Stop], arrived: Set<String>, here: Here?, now: Date) -> Int? {
        guard let here, arrived.contains(here.key), now.timeIntervalSince(here.at) < hereLasts else { return nil }
        return arrivedKeys(stops).firstIndex(of: here.key)
    }

    /// 出す札を決める。`hasGuide`: その場所に「いま」の札で見せるものがあるか（台帳に無くて写真も無い撮影地は false。
    /// 今までどおり次の場所の札にする）
    static func card(_ stops: [Stop], arrived: Set<String>, here: Here?, now: Date, hasGuide: (Stop) -> Bool) -> Card {
        guard !stops.isEmpty else { return .empty }
        if let i = hereIndex(stops, arrived: arrived, here: here, now: now), hasGuide(stops[i]) { return .here(i) }
        return nextIndex(stops, arrived: arrived).map(Card.next) ?? .done
    }

    // MARK: - 着く時刻

    /// 今日の予定の行（着く時刻の目安 `arrive` と印）
    static func rows(_ stops: [Stop], arrived: Set<String>, arrive: [Int?]) -> [Row] {
        let next = nextIndex(stops, arrived: arrived)
        let keys = arrivedKeys(stops)
        return stops.enumerated().map { i, stop in
            let mark: Mark = i == next ? .next : (arrived.contains(keys[i]) ? .done : .later)
            return Row(index: i, stop: stop, arrive: arrive.indices.contains(i) ? arrive[i] : nil, mark: mark)
        }
    }

    /// 今日の区間（場所と場所の間）。移動の見込みの控えは座標で引くので、日程の画面で聞いた答えがそのまま使える
    static func legs(_ stops: [Stop]) -> [TripTravel.Leg] {
        TripTravel.legs(stops.enumerated().map { i, stop in
            TripTravel.Stop(stop.name, stop.coords, i + 1, country: stop.country)
        })
    }

    /// 着く時刻の目安（分）。日程の画面と同じ計算（`TripTimes.planDay`）。1か所目は出発の時刻。
    /// **座標の分からない区間・遠い区間より後は nil**
    /// - `light`: その日の光の時刻（夜・夕方の場所で待つ先）。端末に保存した中身では分からないので nil（待たせない）
    /// - `estimates`・`settled`: 移動の見込みの控え（`TravelEstimator`）
    static func arrivals(_ stops: [Stop], start: Int, light: TripTimes.Light? = nil,
                         estimates: (TripTravel.Leg) -> [TripTravel.Estimate] = { _ in [] },
                         settled: (TripTravel.Leg) -> Bool = { _ in false }) -> [Int?] {
        let legs = Self.legs(stops)
        let day = TripTimes.planDay(start: start,
                                    stops: stops.map { TripTimes.Stop(name: $0.name, stay: $0.stay, times: $0.times) },
                                    numbers: stops.indices.map { $0 + 1 }, coords: stops.map(\.coords), legs: legs,
                                    estimates: legs.map(estimates), settled: legs.map(settled), light: light)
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

    /// 歩いて行く分の目安（1分から）
    static func walkMinutes(_ a: Photo.Coords, _ b: Photo.Coords) -> Int {
        max(1, Int((TripAICandidates.km(a, b) * 1.3 / walkKmPerHour * 60).rounded()))
    }

    /// 前の場所からの移動の目安。「ひがし茶屋街から歩いて約15分」「金沢城公園から車で約25分」。
    /// 座標が分からない・遠すぎる（`TripTimes.roughKm` より先）・同じ場所なら nil。
    /// - `estimate`: Apple のマップの見込みがあればそれで言う（着く時刻と日程の区間の行に使う数と同じ）
    /// - `showsFrom`: 前の場所の名前を頭に付ける。場所と場所の間に置く行（「いまから回る」）は付けない
    static func moveLine(from previous: Stop?, to stop: Stop, estimate: TripTravel.Estimate? = nil,
                         showsFrom: Bool = true) -> String? {
        guard let previous, let a = previous.coords, let b = stop.coords, a != b else { return nil }
        let ja = showsFrom ? "\(previous.name)から" : ""
        let en = showsFrom ? " from \(previous.name)" : ""
        if let estimate {
            let time = TripTravel.duration(estimate.seconds)
            switch estimate.mode {
            case .walking: return L("\(ja)歩いて\(time)", "On foot\(en), \(time)")
            case .automobile: return L("\(ja)車で\(time)", "By car\(en), \(time)")
            case .transit: return L("\(ja)電車などで\(time)", "By transit\(en), \(time)")
            }
        }
        let walk = walkMinutes(a, b)
        if walk <= walkLimit {
            return L("\(ja)歩いて約\(walk)分", "About \(walk) min on foot\(en)")
        }
        guard TripAICandidates.km(a, b) <= TripTimes.roughKm else { return nil }
        let ride = TripTimes.roughMoveMinutes(a, b)
        return L("\(ja)車で約\(TripTimes.duration(ride))", "About \(TripTimes.duration(ride)) by car\(en)")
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
        var parts = [nextLabel, row.stop.name]
        if let arrive = row.arrive { parts.append(L("\(TripTimes.spokenClock(arrive))ごろの予定", "planned around \(TripTimes.clock(arrive))")) }
        if let move { parts.append(move) }
        if let light { parts.append(light) }
        return parts.joined(separator: L("、", ", "))
    }

    static var doneTitle: String { L("今日はここまで", "That's everything for today") }
    static var nextLabel: String { L("次の場所", "Next stop") }
    /// 「いま」の札の眉
    static var hereLabel: String { L("いま", "You're here") }
    /// 「いま」の札の読み上げと、「着いた」を押したあとの知らせ（「いま、兼六園」）
    static func spokenHere(_ name: String) -> String { L("いま、\(name)", "You're here: \(name)") }

    static var emptyTitle: String { L("今日の予定はまだありません", "Nothing planned for today yet") }
    static var offlineNote: String {
        L("圏外でも、この画面と今日の予定は見られます", "You can see this screen and today's plan without a signal.")
    }
    static var estimateNote: String {
        L("時刻と移動の時間は目安です", "Times and travel times are estimates.")
    }
}

/// 着いた場所（端末にだけ残す。プランと日付ごと・場所の鍵 `TripNow.arrivedKeys`）。サーバーには送らない
@MainActor
final class TripNowProgress {
    /// 見本のプラン（`-JPTripPlanFixture`）の間は、開くたびに初めから（UI テストを何度流しても同じ画面になるように）
    static let shared: TripNowProgress = {
        guard TripPlanFixture.isOn, let fixture = UserDefaults(suiteName: fixtureSuite) else { return TripNowProgress() }
        fixture.removePersistentDomain(forName: fixtureSuite)
        return TripNowProgress(defaults: fixture)
    }()
    nonisolated static let fixtureSuite = "JPTripNowFixture"

    nonisolated static let defaultsKey = "tripNowArrived.v2"
    /// 「着いた」を押した数だけを覚えていた前の版。読んだときに場所の鍵へ読み替えて消す
    nonisolated static let oldDefaultsKey = "tripNowArrived.v1"
    /// 古い日の分を残さない数（旅は長くても数十日）
    nonisolated static let keep = 60
    /// いま居る所（`TripNow.Here`）。人が居るのは1か所だけなので、覚えるのも最後の1つだけ
    nonisolated static let hereKey = "tripNowHere.v1"

    private let defaults: UserDefaults
    private var values: [String: [String]]
    private var oldCounts: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.values = (defaults.dictionary(forKey: Self.defaultsKey) as? [String: [String]]) ?? [:]
        self.oldCounts = (defaults.dictionary(forKey: Self.oldDefaultsKey) as? [String: Int]) ?? [:]
    }

    nonisolated static func key(planId: String, ymd: String) -> String { "\(planId)|\(ymd)" }

    /// その日に着いた場所。前の版の数が残っていれば、`stops` の先頭からその数ぶんに読み替えて覚え直す
    func arrived(planId: String, ymd: String, stops: [TripNow.Stop]) -> Set<String> {
        let k = Self.key(planId: planId, ymd: ymd)
        if let saved = values[k] { return Set(saved) }
        guard let count = oldCounts[k], !stops.isEmpty else { return [] }
        let keys = TripNow.arrived(count: count, of: stops)
        set(keys, planId: planId, ymd: ymd)
        return keys
    }

    func set(_ arrived: Set<String>, planId: String, ymd: String) {
        let k = Self.key(planId: planId, ymd: ymd)
        values[k] = arrived.isEmpty ? nil : arrived.sorted()
        // 日付の古い順に落とす（鍵の後ろが YYYY-MM-DD）
        if values.count > Self.keep {
            let sorted = values.keys.sorted { ($0.split(separator: "|").last ?? "") < ($1.split(separator: "|").last ?? "") }
            for old in sorted.prefix(values.count - Self.keep) { values[old] = nil }
        }
        defaults.set(values, forKey: Self.defaultsKey)
        guard oldCounts.removeValue(forKey: k) != nil else { return }
        if oldCounts.isEmpty {
            defaults.removeObject(forKey: Self.oldDefaultsKey)
        } else {
            defaults.set(oldCounts, forKey: Self.oldDefaultsKey)
        }
    }

    /// 全部忘れる（ログアウトと退会。着いた場所と時刻を次の人の端末に残さない・2026-12-22）
    func forgetAll() {
        values = [:]
        oldCounts = [:]
        for key in [Self.defaultsKey, Self.oldDefaultsKey, Self.hereKey] { defaults.removeObject(forKey: key) }
    }

    // MARK: - いま居る所

    /// その日の、最後に「着いた」を押した場所。別の日・別のプランで押したものは nil
    func here(planId: String, ymd: String) -> TripNow.Here? {
        guard let saved = defaults.dictionary(forKey: Self.hereKey) as? [String: String],
              saved["day"] == Self.key(planId: planId, ymd: ymd),
              let key = saved["key"], let at = saved["at"].flatMap({ Double($0) }) else { return nil }
        return TripNow.Here(key: key, at: Date(timeIntervalSince1970: at))
    }

    /// 「着いた」を押した（nil は、行を押して次の場所を選び直した・着いた印を外した）
    func setHere(_ here: TripNow.Here?, planId: String, ymd: String) {
        guard let here else {
            defaults.removeObject(forKey: Self.hereKey)
            return
        }
        defaults.set(["day": Self.key(planId: planId, ymd: ymd), "key": here.key,
                      "at": String(here.at.timeIntervalSince1970)], forKey: Self.hereKey)
    }
}
