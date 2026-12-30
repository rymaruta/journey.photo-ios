import Foundation

/// 「いまから回る」（近くの観光スポットの一覧の頭から）の、画面を持たない決まり。
///
/// 現在地と今の時刻と日の入りから、今日回れる所を選んで順番にする。通信も AI も使わない（端末の中だけ）。
///
/// - 近い所から選ぶ。まず 15km、足りなければ 30km まで。行きたい場所に入れている所を先に
/// - 移動と滞在の見込み（`TripTimes` と同じ数）を足して、日の入りを過ぎる分は入れない
/// - 最後は、日の入りごろに着ける「夕方」「日没後」「夜」の案内がある所。無ければふつうの所で終わる
/// - 日の入りのあとは、「夜」の案内がある所を 1〜3 か所。無ければ明日の朝から始める
/// - 時刻は「旅のいま」と同じ積み方（`TripTimes.schedule`）。Apple の見込みが返っていれば、これで作ったプランを開いても同じ時刻になる
///   （返るまでの目安は、ここは近い区間を歩き、日程の画面は車で見る）
///
/// 台帳に開いている時間は無いので、画面はいつも `hoursNote` を添える。画面は `Features/Search/NowRouteView.swift`
enum NowRoute {

    /// はじめに探す広さと、足りないときの広さ（km・まっすぐの距離）
    static let nearKm = 15.0
    static let farKm = 30.0
    /// これより少なければ、広げて探し直す
    static let wantedStops = 3
    static let maxStops = 5
    static let maxNightStops = 3
    /// 夜の所に着いてよい、いちばん遅い時刻（22:00）
    static let nightLast = 22 * 60
    /// 日の入りごろと言える幅: 斜光の始まりの30分前から、日の入りの10分後まで
    static let sunsetEarly = 30
    static let sunsetGrace = 10
    /// 最後の所で日の入りを待たせる長さの上限（分）
    static let longestWait = 90
    /// 1か所だけのときに、日の入りまでに居たい長さ（分）
    static let shortestStay = 30
    /// 選ぶときに、車の区間へ足しておく分。まっすぐの距離の目安は町なかで短めに出るので、Apple の見込みに
    /// 書き換わったときに日の入りを過ぎないように（画面の時刻には足さない）
    static let driveSlack = 5
    /// いま行くのに勧めない種類。
    /// その日だけの催しといつ起きるか分からない現象は見られない。山は支度が要り、日の短い午後に勧めると危ない。
    /// 島は船の時刻しだいで、まっすぐの距離では着く時刻が言えない
    static let skippedCategories: Set<String> = ["祭り", "自然現象", "山岳", "火山", "島"]

    // MARK: - 材料

    struct Input: Equatable, Sendable {
        let here: Photo.Coords
        /// 今日の 0:00 からの分
        let now: Int
        let today: String
        let tomorrow: String
        let sunrise: Int?
        let light: TripTimes.Light?
        let tomorrowLight: TripTimes.Light?
        /// 行きたい場所に入れている観光スポット（slug）
        var wished: Set<String> = []

        var month: Int { TakenDay.ymd(today)?.1 ?? 1 }
    }

    static func input(here: Photo.Coords, at date: Date, zone: TimeZone, wished: Set<String>) -> Input {
        let today = TripPlanText.ymd(pickedIn: zone, date)
        let tomorrow = TripPlanText.date(fromYMD: today)
            .flatMap { TripPlanText.calendar.date(byAdding: .day, value: 1, to: $0) }
            .map { TripPlanText.ymd($0) } ?? today
        let sun = SunTimes.compute(today, lat: here.lat, lng: here.lng)
        return Input(here: here, now: TripTimes.minuteOfDay(date, zone: zone) ?? TripTimes.defaultStart,
                     today: today, tomorrow: tomorrow,
                     sunrise: TripTimes.lightMinute(sun?.sunrise, zone: zone),
                     light: light(sun, zone: zone),
                     tomorrowLight: light(SunTimes.compute(tomorrow, lat: here.lat, lng: here.lng), zone: zone),
                     wished: wished)
    }

    private static func light(_ sun: SunTimes?, zone: TimeZone) -> TripTimes.Light? {
        guard let set = TripTimes.eveningMinute(sun?.sunset, sunrise: sun?.sunrise, zone: zone) else { return nil }
        return TripTimes.Light(sunset: set, goldenStart: TripTimes.eveningMinute(sun?.eveningGolden.start,
                                                                                 sunrise: sun?.sunrise, zone: zone))
    }

    /// いつ回るか
    enum When: Equatable, Sendable {
        /// 今から日の入りまで
        case today
        /// 日の入りのあと
        case tonight
        /// まだ夜明け前。今日の朝から
        case morning
        /// 今日はもう回れない。明日の朝から
        case tomorrow

        /// 着く時刻が「今」から動くか（朝から始める日は 9:00 のまま）
        var followsNow: Bool { self == .today || self == .tonight }
    }

    // MARK: - 選んだ順番

    struct Route: Equatable, Sendable {
        let when: When
        /// 回る日
        let ymd: String
        /// 選んだときの出発の時刻（分）
        let start: Int
        let here: Photo.Coords
        let light: TripTimes.Light?
        private(set) var stops: [OfficialSpot]
        /// 替える候補（30km 以内）
        fileprivate let pool: [OfficialSpot]
        /// 初めに選んだ所（近さはここから測る。替えるたびに遠くへ流れない）
        fileprivate let origins: [OfficialSpot]
        /// 場所ごとの、もう見せた候補
        fileprivate var shown: [Set<String>]

        fileprivate init(when: When, ymd: String, start: Int, here: Photo.Coords, light: TripTimes.Light?,
                         stops: [OfficialSpot], pool: [OfficialSpot]) {
            self.when = when
            self.ymd = ymd
            self.start = start
            self.here = here
            self.light = light
            self.stops = stops
            self.pool = pool
            self.origins = stops
            self.shown = stops.map { [$0.spotId] }
        }

        /// `index` 番目を、近い別の所に替える。押すたびに次の候補へ進み、一巡したら初めの所に戻る。
        /// 替えられる所が無ければ false（そのまま）
        /// - Parameter now: 今の出発の時刻（画面を開いたまま時間がたっていても、間に合う所だけを出す）
        mutating func swap(at index: Int, now: Int? = nil) -> Bool {
            guard stops.indices.contains(index) else { return false }
            var next = NowRoute.replacement(for: index, in: self, start: now ?? start, skipping: shown[index])
            if next == nil, stops[index].spotId != origins[index].spotId {
                next = origins[index]
                shown[index] = []
            }
            guard let next else { return false }
            stops[index] = next
            shown[index].insert(next.spotId)
            return true
        }

        /// 時間がたって、この順番ではもう回れないか（日付が変わった、今から出ても日の入りや夜の終わりに間に合わない）
        func isStale(today: String, now: Int) -> Bool {
            switch when {
            case .today, .tonight: return today != ymd || !NowRoute.stillFits(self, start: now)
            case .morning: return today != ymd || now > start
            case .tomorrow: return today >= ymd
            }
        }
    }

    /// 日の入りが計算できない日（白夜など）に使う時刻
    static let usualSunset = 18 * 60

    // MARK: - 選ぶ

    /// 選ぶ計算の1か所（種類や時間帯を、何度も読み直さない）
    fileprivate struct Candidate {
        let spot: OfficialSpot
        let coords: Photo.Coords
        let km: Double
        let stay: Int
        let times: [String]
        let wished: Bool
        /// 季節の案内があるのに、今の季節が入っていない
        let offSeason: Bool

        init?(_ spot: OfficialSpot, input: Input) {
            guard !spot.isDraft, let coords = spot.coords,
                  !NowRoute.skippedCategories.contains(spot.category ?? "") else { return nil }
            let km = TripAICandidates.km(input.here, coords)
            guard km <= NowRoute.farKm else { return nil }
            self.init(spot, coords: coords, km: km, input: input)
        }

        init(_ spot: OfficialSpot, coords: Photo.Coords, km: Double, input: Input?) {
            self.spot = spot
            self.coords = coords
            self.km = km
            stay = TripTimes.stayMinutes(for: spot)
            times = spot.timeKeys
            wished = input?.wished.contains(spot.slug) ?? false
            let seasons = spot.seasonKeys
            offSeason = input.map { !seasons.isEmpty && !seasons.contains(SpotBodyText.season(ofMonth: $0.month, latitude: coords.lat)) } ?? false
        }

        var isSunset: Bool { NowRoute.isSunset(times) }
        var isNight: Bool { times.contains("night") }
    }

    /// 選ぶときの一日（出発、光、いる所）
    fileprivate struct Frame {
        let here: Photo.Coords
        let start: Int
        let light: TripTimes.Light?
        var sunset: Int { light?.sunset ?? NowRoute.usualSunset }
    }

    /// 近くに選べる所が1つも無ければ nil
    static func make(_ spots: [OfficialSpot], input: Input) -> Route? {
        let all = spots.compactMap { Candidate($0, input: input) }.sorted(by: nearer)
        guard !all.isEmpty else { return nil }
        func route(_ when: When, _ picked: [Candidate], _ frame: Frame, ymd: String) -> Route {
            Route(when: when, ymd: ymd, start: frame.start, here: frame.here, light: frame.light,
                  stops: picked.map(\.spot), pool: all.map(\.spot))
        }
        // 夜明け前に開いたら、暗いうちから回らせない
        if let sunrise = input.sunrise, input.now < sunrise - 30 {
            let frame = Frame(here: input.here, start: TripTimes.defaultStart, light: input.light)
            let picked = daylight(all, frame)
            return picked.isEmpty ? nil : route(.morning, picked, frame, ymd: input.today)
        }
        let now = Frame(here: input.here, start: input.now, light: input.light)
        if input.now < now.sunset {
            let picked = daylight(all, now)
            if !picked.isEmpty { return route(.today, picked, now, ymd: input.today) }
        }
        let tonight = night(all, now)
        if !tonight.isEmpty { return route(.tonight, tonight, now, ymd: input.today) }
        let next = Frame(here: input.here, start: TripTimes.defaultStart, light: input.tomorrowLight)
        let picked = daylight(all, next)
        return picked.isEmpty ? nil : route(.tomorrow, picked, next, ymd: input.tomorrow)
    }

    private static func nearer(_ a: Candidate, _ b: Candidate) -> Bool {
        a.km == b.km ? a.spot.spotId < b.spot.spotId : a.km < b.km
    }

    /// 日の入りまで。15km で足りなければ 30km まで広げ、増えたときだけそちらを使う
    private static func daylight(_ all: [Candidate], _ frame: Frame) -> [Candidate] {
        widened(all, enough: wantedStops) { daylightPick($0, frame) }
    }

    private static func widened(_ all: [Candidate], enough: Int, pick: ([Candidate]) -> [Candidate]) -> [Candidate] {
        let near = all.filter { $0.km <= nearKm }
        let first = pick(near)
        guard first.count < enough, near.count < all.count else { return first }
        let wide = pick(all)
        return wide.count > first.count ? wide : first
    }

    private static func daylightPick(_ pool: [Candidate], _ frame: Frame) -> [Candidate] {
        // 日の入りや斜光を待つ所は、途中に入れない（途中で何時間も空く）。遠い順に多くは要らない
        let ordered = pool.filter(\.wished) + pool.filter { !$0.wished }
        let middle = Array(ordered.filter { TripTimes.waitTarget($0.times, light: frame.light) == nil }.prefix(80))
        let plain = fill(middle, last: nil, frame)
        var best: [Candidate] = []
        let evenings = pool.filter(\.isSunset) + pool.filter { !$0.isSunset && $0.isNight }
        for last in (evenings.filter(\.wished) + evenings.filter { !$0.wished }).prefix(12) {
            let picked = fill(middle.filter { $0.spot.spotId != last.spot.spotId }, last: last, frame)
            guard endsAtSunset(picked, frame), picked.count > best.count else { continue }
            best = picked
            if best.count >= wantedStops { break }
        }
        // 夕日のために回れる数が大きく減るなら、ふつうの順番にする
        return !best.isEmpty && best.count >= min(wantedStops, plain.count) - 1 ? best : plain
    }

    /// 近い所を1つずつ足す。最後の所（`last`）に日の入りまでに着けるだけ
    private static func fill(_ pool: [Candidate], last: Candidate?, _ frame: Frame) -> [Candidate] {
        let tail = last.map { [$0] } ?? []
        guard tail.isEmpty || fits(tail, frame) else { return [] }
        var chosen: [Candidate] = []
        var rest = pool
        while chosen.count + tail.count < maxStops {
            let from = chosen.last?.coords ?? frame.here
            let categories = Set(chosen.compactMap(\.spot.category))
            let costs = rest.map { cost($0, from: from, seen: categories, frame) }
            let order = rest.indices.sorted { a, b in
                if rest[a].wished != rest[b].wished { return rest[a].wished }
                return costs[a] == costs[b] ? rest[a].spot.spotId < rest[b].spot.spotId : costs[a] < costs[b]
            }
            // 2か所目からは、前の場所から 15km まで（1か所のために長く走らせない）
            guard let next = order.first(where: { i in
                (chosen.isEmpty || TripAICandidates.km(from, rest[i].coords) <= nearKm)
                    && fits(chosen + [rest[i]] + tail, frame)
            }) else { break }
            chosen.append(rest.remove(at: next))
        }
        return shortest(chosen, tail: tail, frame)
    }

    /// 近さ（km）に、いま行くには向かない所の分を足した数。小さい方から選ぶ
    private static func cost(_ c: Candidate, from: Photo.Coords, seen: Set<String>, _ frame: Frame) -> Double {
        var v = TripAICandidates.km(from, c.coords)
        if c.offSeason { v += 5 }
        if frame.start > TripTimes.morningLate, TripTimes.morningLabel(c.times) != nil { v += 5 }
        if !c.spot.hasPhoto { v += 1 }
        // 同じ種類が続かないように
        if let category = c.spot.category, seen.contains(category) { v += 1 }
        return v
    }

    /// 選んだ所を、道のりがいちばん短い順に並べ直す（行きたい場所を先に選ぶので、行ったり来たりになることがある）。
    /// 分ではなく距離で比べる（歩ける近さを車の数分に負けさせない）
    private static func shortest(_ chosen: [Candidate], tail: [Candidate], _ frame: Frame) -> [Candidate] {
        guard chosen.count > 1 else { return chosen + tail }
        func length(_ order: [Candidate]) -> Double {
            zip([frame.here] + order.map(\.coords), order.map(\.coords)).reduce(0) { $0 + TripAICandidates.km($1.0, $1.1) }
        }
        let base = chosen + tail
        var best = (route: base, length: length(base))
        for order in permutations(chosen) {
            let route = order + tail
            let n = length(route)
            if n < best.length, fits(route, frame) { best = (route, n) }
        }
        return best.route
    }

    private static func permutations(_ list: [Candidate]) -> [[Candidate]] {
        guard list.count > 1 else { return [list] }
        return list.indices.flatMap { i -> [[Candidate]] in
            var rest = list
            let head = rest.remove(at: i)
            return permutations(rest).map { [head] + $0 }
        }
    }

    /// 日の入りまでに回れるか。最後が夕方か夜の所なら、日の入りごろに着けばよい
    private static func fits(_ list: [Candidate], _ frame: Frame) -> Bool {
        let rows = schedule(list, frame, slack: driveSlack).rows
        for (i, row) in rows.enumerated() {
            guard let arrive = row.arrive else { return false }
            let c = list[i]
            if i == list.count - 1, c.isSunset || c.isNight, arrive <= frame.sunset + sunsetGrace { continue }
            let stay = list.count == 1 ? min(c.stay, shortestStay) : c.stay
            guard arrive + stay <= frame.sunset else { return false }
        }
        return true
    }

    /// 最後の所に、日の入りごろに着くか（早すぎない、長く待たせない）
    private static func endsAtSunset(_ list: [Candidate], _ frame: Frame) -> Bool {
        guard let last = list.last, last.isSunset || last.isNight, let row = schedule(list, frame).rows.last,
              let arrive = row.arrive else { return false }
        return isAroundSunset(arrive, light: frame.light) && row.wait <= longestWait
    }

    /// 夕方の光の案内がある所か（夕方の斜光、日没後）
    private static func isSunset(_ times: [String]) -> Bool {
        times.contains("goldenHour") || times.contains("dusk")
    }

    private static func isAroundSunset(_ arrive: Int, light: TripTimes.Light?) -> Bool {
        let sunset = light?.sunset ?? usualSunset
        return arrive >= (light?.goldenStart ?? sunset - 60) - sunsetEarly && arrive <= sunset + sunsetGrace
    }

    /// 日の入りのあと。「夜」の案内がある所だけを近い順に
    private static func night(_ all: [Candidate], _ frame: Frame) -> [Candidate] {
        widened(all.filter(\.isNight), enough: 1) { pool in
            var chosen: [Candidate] = []
            var rest = pool
            while chosen.count < maxNightStops {
                let from = chosen.last?.coords ?? frame.here
                let order = rest.indices.sorted { a, b in
                    if rest[a].wished != rest[b].wished { return rest[a].wished }
                    let (x, y) = (TripAICandidates.km(from, rest[a].coords), TripAICandidates.km(from, rest[b].coords))
                    return x == y ? rest[a].spot.spotId < rest[b].spot.spotId : x < y
                }
                guard let next = order.first(where: { fitsNight(chosen + [rest[$0]], frame) }) else { break }
                chosen.append(rest.remove(at: next))
            }
            return chosen
        }
    }

    private static func fitsNight(_ list: [Candidate], _ frame: Frame) -> Bool {
        // 夜だけの所に、待ちきれないほど早く着く順番は作らない（朝に「今夜」と言わない）
        schedule(list, frame).rows.allSatisfy { row in
            guard let arrive = row.arrive else { return false }
            return arrive >= frame.sunset - sunsetEarly && arrive <= nightLast
        }
    }

    /// 今から出ても、全部の所に間に合うか（日の入り、夜は `nightLast` まで）
    fileprivate static func stillFits(_ route: Route, start: Int) -> Bool {
        let frame = Frame(here: route.here, start: start, light: route.light)
        let last = route.when == .tonight ? nightLast : frame.sunset + sunsetGrace
        let list = route.stops.compactMap { stop in
            stop.coords.map { Candidate(stop, coords: $0, km: 0, input: nil) }
        }
        return start <= last && schedule(list, frame).rows.allSatisfy { ($0.arrive ?? .max) <= last }
    }

    // MARK: - 替える

    /// 近い順で、時間に収まる次の所。日の入りごろの所を替えるときは、同じころに着ける夕方の所、夜の所を先に
    fileprivate static func replacement(for index: Int, in route: Route, start: Int,
                                        skipping shown: Set<String>) -> OfficialSpot? {
        let frame = Frame(here: route.here, start: start, light: route.light)
        let used = shown.union(route.stops.map(\.spotId))
        let isLast = index == route.stops.count - 1
        let pool = route.pool.filter { spot in
            route.when != .tonight || spot.timeKeys.contains("night")
        }
        let near = TripAISwap.choices(for: route.origins[index], candidates: pool, used: used, limit: pool.count)
        func replaced(_ spot: OfficialSpot) -> [Candidate] {
            route.stops.enumerated().compactMap { i, stop in
                let s = i == index ? spot : stop
                return s.coords.map { Candidate(s, coords: $0, km: 0, input: nil) }
            }
        }
        if route.when == .tonight { return near.first { fitsNight(replaced($0), frame) } }
        if isLast, endsAtSunset(replaced(route.origins[index]), frame) {
            let evenings = near.filter { isSunset($0.timeKeys) } + near.filter { !isSunset($0.timeKeys) }
            let found = evenings.first { spot in
                let list = replaced(spot)
                return fits(list, frame) && endsAtSunset(list, frame)
            }
            if let found { return found }
        }
        // 日の入りや斜光を待つ所は、最後で、ちょうどそのころに着くときだけ
        return near.first { spot in
            let list = replaced(spot)
            let waits = TripTimes.waitTarget(spot.timeKeys, light: route.light) != nil
            return fits(list, frame) && (!waits || isLast && endsAtSunset(list, frame))
        }
    }

    // MARK: - 時刻

    /// まっすぐの距離から移動の分。歩いて 25 分までは歩き、遠ければ車（`TripNow.moveLine` と同じ分け方）
    static func minutes(_ a: Photo.Coords, _ b: Photo.Coords) -> Int {
        if a == b { return 0 }
        let walk = TripNow.walkMinutes(a, b)
        return walk <= TripNow.walkLimit ? TripTimes.ceil5(walk) : TripTimes.roughMoveMinutes(a, b)
    }

    /// - `slack`: 車の区間に足す分（`driveSlack`。時間に収まるかを見るときだけ）
    private static func schedule(_ list: [Candidate], _ frame: Frame, slack: Int = 0) -> TripTimes.Day {
        guard let first = list.first else { return TripTimes.Day(rows: [], end: nil) }
        func move(_ a: Photo.Coords, _ b: Photo.Coords) -> Int {
            minutes(a, b) + (TripNow.walkMinutes(a, b) > TripNow.walkLimit ? slack : 0)
        }
        let moves = list.indices.map { i -> Int? in i == 0 ? 0 : move(list[i - 1].coords, list[i].coords) }
        return TripTimes.schedule(start: TripTimes.ceil5(frame.start + move(frame.here, first.coords)),
                                  stops: list.map { TripTimes.Stop(name: $0.spot.name, stay: $0.stay, times: $0.times) },
                                  moves: moves, light: frame.light)
    }

    /// 1か所目に着く時刻（5分の単位）。「旅のいま」の出発の時刻（1か所目の時刻）として覚える
    static func firstArrival(start: Int, here: Photo.Coords, first: Photo.Coords?) -> Int {
        TripTimes.ceil5(start + (first.map { minutes(here, $0) } ?? 0))
    }

    /// 画面に出す1か所
    struct Row: Equatable, Identifiable {
        let index: Int
        let spot: OfficialSpot
        let arrive: Int?
        /// 前の場所からの移動の字（「歩いて約18分」）。1か所目は nil
        let move: String?
        /// 着く時刻に添える字（「夕日のころ」）
        let note: String?

        var id: Int { index }
    }

    static func stops(_ route: Route) -> [TripNow.Stop] {
        route.stops.map { spot in
            TripNow.Stop(key: SavedSpotsTrip.itemKey(.spot(spotId: spot.spotId, note: nil)), name: spot.name, coords: spot.coords,
                         stay: TripTimes.stayMinutes(for: spot), times: spot.timeKeys, country: TripTravel.country(of: spot))
        }
    }

    /// 行。`start` は出発の時刻（今日は今、朝からの日は 9:00）。`estimates` は Apple のマップの見込み（まだなら空）
    static func rows(_ route: Route, start: Int, legs: [TripTravel.Leg],
                     estimates: (TripTravel.Leg) -> [TripTravel.Estimate] = { _ in [] },
                     settled: (TripTravel.Leg) -> Bool = { _ in false }) -> [Row] {
        let stops = Self.stops(route)
        guard let first = stops.first else { return [] }
        var moves: [Int?] = [0]
        var lines: [String?] = [nil]
        for i in stops.indices.dropFirst() {
            let leg = legs.first { $0.to.number == i + 1 }
            let estimate = leg.flatMap { estimates($0).first }
            let (before, stop) = (stops[i - 1], stops[i])
            let rough = before.coords.flatMap { a in stop.coords.map { minutes(a, $0) } }
            moves.append(estimate.map { TripTimes.minutes(seconds: $0.seconds) } ?? rough)
            if let leg, estimate == nil, settled(leg), TripNow.walkMinutes(leg.from.coords, leg.to.coords) > TripNow.walkLimit {
                // 聞いても返らなかった（船で渡る島など）。車の目安を言い切らない
                lines.append(L("行き方は地図で確かめてください", "Check the route in Maps"))
            } else {
                lines.append(TripNow.moveLine(from: before, to: stop, estimate: estimate, showsFrom: false)
                             ?? L("すぐ近く", "Right nearby"))
            }
        }
        let day = TripTimes.schedule(start: firstArrival(start: start, here: route.here, first: first.coords),
                                     stops: stops.map { TripTimes.Stop(name: $0.name, stay: $0.stay, times: $0.times) },
                                     moves: moves, light: route.light)
        return route.stops.enumerated().map { i, spot in
            let arrive = day.rows.indices.contains(i) ? day.rows[i].arrive : nil
            return Row(index: i, spot: spot, arrive: arrive, move: lines[i],
                       note: note(arrive, times: stops[i].times, light: route.light))
        }
    }

    /// 着く時刻に添える字。日の入りごろに着く夕方の所、夜の所、日の入りを過ぎてしまう所だけ
    static func note(_ arrive: Int?, times: [String], light: TripTimes.Light?) -> String? {
        guard let arrive, let sunset = light?.sunset else { return nil }
        if isSunset(times), isAroundSunset(arrive, light: light) { return L("夕日のころ", "Around sunset") }
        if times.contains("night"), arrive >= sunset - sunsetGrace { return L("夜におすすめ", "Good at night") }
        return arrive > sunset + sunsetGrace ? L("日の入りのあと", "After sunset") : nil
    }

    // MARK: - 言葉

    static var entryTitle: String { L("いまから回る", "Go now") }

    /// 一覧の頭の行の2行目。日の入りのあとに「日の入りまでに」と言わない
    static func entryLine(now: Int, sunset: Int?) -> String {
        if let sunset, now >= sunset {
            return L("今夜か明日に行ける所を、順番にします", "Puts places for tonight or tomorrow in order")
        }
        return L("日の入りまでに行ける所を、順番にします", "Puts places you can reach before sunset in order")
    }

    static var entryOffline: String { L("電波が戻ると使えます", "Available when you're back online") }

    /// 題の上の1行（「12月22日　いま 13:05」）。`date` は今（年が同じなら年を言わない）
    static func eyebrow(_ route: Route, now: Int, date: Date) -> String {
        let day = TakenDay.ymd(route.ymd).map { TakenDay.label(year: $0.0, month: $0.1, day: $0.2, now: date) } ?? ""
        let clock = route.when.followsNow
            ? L("いま \(TripTimes.clock(now))", "Now \(TripTimes.clock(now))")
            : L("朝\(TripTimes.clock(route.start))から", "From \(TripTimes.clock(route.start))")
        return "\(day)\u{3000}\(clock)"
    }

    static func title(_ route: Route) -> String {
        let n = route.stops.count
        let places = Plural.count(n, "place")
        switch route.when {
        case .today: return L("日の入りまで、\(n)か所", "\(places) before sunset")
        case .tonight: return L("今夜、\(n)か所", "\(places) tonight")
        case .morning: return L("今日、\(n)か所", "\(places) today")
        case .tomorrow: return L("明日、\(n)か所", "\(places) tomorrow")
        }
    }

    /// 題の下の1行。1か所目への行き方と日の入り。もう回れない時刻なら、そのわけ
    static func subline(_ route: Route, now: Int) -> String {
        let sunset = route.light?.sunset
        switch route.when {
        case .tomorrow:
            if let sunset, now < sunset {
                return L("今日はもうすぐ日が沈みます。明日の朝に回るときの順番です",
                         "The sun sets soon today. Here's an order for tomorrow morning.")
            }
            return L("今日はもう日が沈みました。明日の朝に回るときの順番です",
                     "The sun has set for today. Here's an order for tomorrow morning.")
        case .morning:
            return L("まだ日の出の前です。朝\(TripTimes.clock(route.start))に出る順番にしました",
                     "It's before sunrise, so this starts at \(TripTimes.clock(route.start)).")
        case .today, .tonight:
            let from = TripNow.Stop(key: "", name: L("いまいる所", "where you are"), coords: route.here)
            let head = stops(route).first.flatMap { TripNow.moveLine(from: from, to: $0) }
                ?? L("いまいる所のすぐ近くから", "Starts right near you")
            guard route.when == .today, let sunset, sunset > now else { return head }
            return L("\(head)。日の入りは\(TripTimes.clock(sunset))", "\(head). Sunset at \(TripTimes.clock(sunset))")
        }
    }

    /// 「13:20に着く」
    static func arriveLine(_ arrive: Int?) -> String {
        guard let arrive else { return L("着く時刻は分かりません", "Arrival time unknown") }
        return L("\(TripTimes.clock(arrive))に着く", "Arrive \(TripTimes.clock(arrive))")
    }

    /// 1か所の読み上げ（「1番目、ひがし茶屋街、13時20分に着く、夕日のころ」）
    static func spoken(_ row: Row) -> String {
        let arrive = row.arrive.map { L("\(TripTimes.spokenClock($0))に着く", "arrive \(TripTimes.clock($0))") }
        return ([L("\(row.index + 1)番目", "Stop \(row.index + 1)"), row.spot.name, arrive, row.note] as [String?])
            .compactMap { $0 }.joined(separator: L("、", ", "))
    }

    static func swapLabel(_ name: String) -> String {
        L("\(name)を別の場所に替える", "Swap \(name) for another place")
    }

    /// 下のボタン。今日はもう回れない時刻なら、旅行プランは作らず「行きたい場所」に入れる（2026-12-30 owner 承認）。
    /// 全部入ったあとは一覧へ戻る（押しても何も起きないボタンを残さない）
    /// - Parameter toWish: まだ「行きたい場所」に入っていない所の数
    static func goLabel(_ when: When, toWish: Int) -> String {
        guard when == .tomorrow else { return L("これで行く", "Let's go") }
        return toWish > 0 ? ScreenshotPlacesText.add(count: toWish) : backLabel
    }

    static var backLabel: String { L("近くの一覧に戻る", "Back to the list") }

    static var hoursNote: String {
        L("開いている時間は、公式サイトで確かめてください。", "Check opening hours on each official site.")
    }

    static var noSwap: String {
        L("時間に間に合う別の場所が、近くにありません", "No other place nearby fits the time")
    }

    /// 作る旅行プランの題（「金沢市を回る」）。市町村が分からなければ県、それも無ければ「近くを回る」
    static func planTitle(_ route: Route) -> String {
        let region = route.stops.first?.region
        let place = [region?.city.map(SpotListRules.cityName), region?.prefecture]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        return place.map { L("\($0)を回る", "Around \($0)") } ?? L("近くを回る", "Around here")
    }

    static func planDays(_ route: Route) -> [TripDay] {
        [TripDay(items: route.stops.map { .spot(spotId: $0.spotId, note: nil) })]
    }
}
