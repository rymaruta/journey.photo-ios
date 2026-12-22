import Foundation

/// 「途中で寄れる所」（旅行プランの日程の、場所と場所の間の行から）の、画面を持たない決まり。
///
/// 2点の間で遠回りの少ない公開済みの観光スポットを選び、入れる位置と、増える車の時間の目安を出す。
/// 通信も AI も使わない（端末の中だけ）。画面は `Features/Trips/TripViaViews.swift`
///
/// - 遠回り = 前の場所から寄って次の場所へ行く距離と、まっすぐ行く距離の差（まっすぐの距離で比べる）
/// - 増える時間は、区間の行に出ている車の見込みと同じ速さで数える。まだ返らない近い区間は日程の時刻と同じ
///   見積もり（`TripTimes.roughDriveMinutes`）。候補ごとに Apple のマップへは聞かない
/// - 出さない区間: 歩ける近さ、国をまたぐ、遠い、前の日からの移動、車で行けない（船で渡る島など）
///
/// `TripQuickReplan` の「もっとゆっくり」は、入っている場所から遠回りの大きい所を外す。こちらはその逆で、
/// 遠回りの小さい所を足す。遠回りの数え方は1つ（`TripQuickReplan.detour`）
enum TripVia {

    /// 並べる数の上限
    static let maxCount = 6
    /// これより遠い区間には出さない（km・まっすぐの距離）。車で3時間ほどを超えると新幹線や飛行機の移動が多く、途中で寄れない
    static let maxLegKm = 150.0
    /// 遠回りの上限。区間の3割まで、ただし 1〜15km（座標は約1kmに丸めてあるので、1km より細かくは絞れない）
    static let detourShare = 0.3
    static let detourMinKm = 1.0
    static let detourMaxKm = 15.0
    /// 両端に近い所は「途中」ではない（街の中の場所で一覧が埋まらないように）。区間の1割、少なくとも 1km は離れた所だけ
    static let endShare = 0.1
    static let endMinKm = 1.0
    /// 増える時間の下限（分）。座標が約1kmに丸めてあるので、これより短くは言わない
    static let minExtraMinutes = 5

    // MARK: - 探す

    struct Candidate: Equatable, Sendable {
        let spot: OfficialSpot
        let detourKm: Double
    }

    /// 探す材料。同じなら探し直さない
    struct Key: Equatable, Sendable {
        /// 探す区間だけ
        let legs: [TripTravel.Leg]
        let index: [OfficialSpot]
        /// もうこのプランに入っている観光スポット
        let used: Set<String>

        init(legs: [TripTravel.Leg], index: [OfficialSpot], days: [TripDay]) {
            self.legs = legs.filter(TripVia.considers)
            self.index = index
            used = TripPlanEdit.spotIds(in: days)
        }
    }

    /// 寄る所を探す区間か（歩ける近さ、国をまたぐ、遠い、前の日からの移動は探さない。前の日からの移動は間に宿がある）
    static func considers(_ leg: TripTravel.Leg) -> Bool {
        !leg.crossesDay && !TripTravel.skipsDirections(leg)
            && leg.kilometers > TripTravel.walkFirstKm && leg.kilometers <= maxLegKm
    }

    /// 区間の鍵（`TripTravel.Leg.key`）ごとの寄れる所。1つも無い区間は入らない。
    /// 台帳は数千件あるので、主スレッドの外で呼ぶ
    static func find(_ key: Key) -> [String: [Candidate]] {
        var out: [String: [Candidate]] = [:]
        for leg in key.legs where out[leg.key] == nil {
            if Task.isCancelled { return [:] }
            let found = candidates(for: leg, in: key.index, used: key.used)
            if !found.isEmpty { out[leg.key] = found }
        }
        return out
    }

    /// 遠回りの少ない順
    static func candidates(for leg: TripTravel.Leg, in spots: [OfficialSpot], used: Set<String>) -> [Candidate] {
        guard considers(leg) else { return [] }
        let a = leg.from.coords, b = leg.to.coords
        let straight = TripQuickReplan.km(a, b)
        let limit = min(detourMaxKm, max(detourMinKm, straight * detourShare))
        let away = max(endMinKm, straight * endShare)
        // 撮影地の端は国が分からない（nil）。分かるときだけ、同じ国の所にする
        let country = leg.from.country ?? leg.to.country
        let near = spots.compactMap { spot -> Candidate? in
            guard let here = spot.coords, abs(here.lat - a.lat) < 2 else { return nil }
            let detour = TripQuickReplan.detour(here, from: a, to: b)
            guard detour <= limit, TripQuickReplan.km(a, here) >= away, TripQuickReplan.km(here, b) >= away,
                  !spot.isDraft, !used.contains(spot.spotId),
                  // 山や島はついでに寄れず、祭りはその日しか無い（「いまから回る」と同じ）
                  !NowRoute.skippedCategories.contains(spot.category ?? ""),
                  country == nil || TripTravel.country(of: spot) == country else { return nil }
            return Candidate(spot: spot, detourKm: detour)
        }
        var seen = Set<String>()
        return Array(near.sorted { $0.detourKm == $1.detourKm ? $0.spot.spotId < $1.spot.spotId : $0.detourKm < $1.detourKm }
            .filter { seen.insert($0.spot.spotId).inserted }
            .prefix(maxCount))
    }

    /// 行に「途中に3か所」を出してよいか。車の見込みを聞き終えて返らなかった区間（船で渡る島など）には出さない
    static func offers(_ leg: TripTravel.Leg, estimates: [TripTravel.Estimate], settled: Bool) -> Bool {
        considers(leg) && !(settled && car(estimates) == nil)
    }

    private static func car(_ estimates: [TripTravel.Estimate]) -> Int? {
        estimates.first { $0.mode == .automobile }?.seconds
    }

    /// 遠回り 1km あたりの車の分。言えなければ nil（見込みがまだ返らない遠い区間）
    static func minutesPerKm(_ leg: TripTravel.Leg, estimates: [TripTravel.Estimate], settled: Bool) -> Double? {
        let km = TripQuickReplan.km(leg.from.coords, leg.to.coords)
        guard km > 0, offers(leg, estimates: estimates, settled: settled) else { return nil }
        if let seconds = car(estimates) { return Double(seconds) / 60 / km }
        return km <= TripTimes.roughKm ? TripTimes.roughDriveMinutes(km: 1) : nil
    }

    // MARK: - 入れる

    /// 開いているシートの区間と候補。候補は開いたときのまま（入れても並びが動かない）
    struct Target: Identifiable, Equatable {
        let day: Int
        /// 前の場所の、開いたときの位置
        let from: Int
        let fromKey: String
        let toKey: String
        let leg: TripTravel.Leg
        let candidates: [Candidate]

        var id: String { "\(day):\(leg.id)" }
    }

    /// その日の日程（`items`・通し番号 `numbers`）の区間を、シートの対象にする。寄れる所が無ければ nil
    static func target(_ leg: TripTravel.Leg, day: Int, items: [TripItem], numbers: [Int],
                       candidates: [Candidate]) -> Target? {
        guard !candidates.isEmpty,
              let from = numbers.firstIndex(of: leg.from.number), items.indices.contains(from),
              let to = numbers.firstIndex(of: leg.to.number), items.indices.contains(to) else { return nil }
        return Target(day: day, from: from, fromKey: SavedSpotsTrip.itemKey(items[from]),
                      toKey: SavedSpotsTrip.itemKey(items[to]), leg: leg, candidates: candidates)
    }

    /// いまの日程での両端の位置。シートを開いている間に仲間が日程を変えて、どちらかが無くなっていれば nil
    static func span(_ target: Target, in days: [TripDay]) -> (from: Int, to: Int)? {
        guard days.indices.contains(target.day) else { return nil }
        let keys = days[target.day].items.map(SavedSpotsTrip.itemKey)
        // 同じ場所が1日に2回あるときは、開いたときの位置に近い方
        let starts = keys.indices.filter { keys[$0] == target.fromKey }
            .sorted { abs($0 - target.from) < abs($1 - target.from) }
        for from in starts {
            if let to = keys[(from + 1)...].firstIndex(of: target.toKey) { return (from, to) }
        }
        return nil
    }

    /// 入れる位置と遠回り。もう1か所入れたあとは、いちばん遠回りにならない間に入れる（行ったり来たりにしない）
    static func slot(_ spot: OfficialSpot, target: Target, in days: [TripDay],
                     coordsOf: (TripItem) -> Photo.Coords?) -> (at: Int, detourKm: Double)? {
        guard let here = spot.coords, let span = TripVia.span(target, in: days) else { return nil }
        let items = days[target.day].items
        // もう入れた所そのものは数えない（入れたあとも、寄る前と比べた数を出す）
        let between = ((span.from + 1)..<span.to).compactMap { i -> (at: Int, coords: Photo.Coords)? in
            if case .spot(let id, _) = items[i], id == spot.spotId { return nil }
            return coordsOf(items[i]).map { (at: i, coords: $0) }
        }
        let stops: [(at: Int, coords: Photo.Coords)] = [(at: span.from, coords: target.leg.from.coords)] + between
            + [(at: span.to, coords: target.leg.to.coords)]
        return zip(stops, stops.dropFirst())
            .map { (at: $1.at, detourKm: TripQuickReplan.detour(here, from: $0.coords, to: $1.coords)) }
            .min { $0.detourKm < $1.detourKm }
    }

    /// 2点の間に入れた日程。いっぱいの日、もう入っている場所、両端が無くなった日程は nil
    static func inserting(_ spot: OfficialSpot, target: Target, in days: [TripDay],
                          coordsOf: (TripItem) -> Photo.Coords?) -> [TripDay]? {
        let item = TripItem.spot(spotId: spot.spotId, note: nil)
        guard TripPlanEdit.dayContaining(item, in: days) == nil,
              let slot = TripVia.slot(spot, target: target, in: days, coordsOf: coordsOf) else { return nil }
        return TripPlanEdit.adding(item, to: days, day: target.day, at: slot.at)
    }

    // MARK: - 行

    struct Row: Identifiable, Equatable {
        let spot: OfficialSpot
        /// 増える車の時間の目安（分）。言えなければ nil
        let extra: Int?

        var id: String { spot.spotId }
        var item: TripItem { .spot(spotId: spot.spotId, note: nil) }
    }

    /// シートの行。順番は開いたときのまま、増える時間はいまの日程で数え直す
    static func rows(_ target: Target, in days: [TripDay], minutesPerKm: Double?,
                     coordsOf: (TripItem) -> Photo.Coords?) -> [Row] {
        target.candidates.map { candidate in
            let km = slot(candidate.spot, target: target, in: days, coordsOf: coordsOf)?.detourKm ?? candidate.detourKm
            return Row(spot: candidate.spot, extra: minutesPerKm.map { extraMinutes(km: km, minutesPerKm: $0) })
        }
    }

    static func extraMinutes(km: Double, minutesPerKm: Double) -> Int {
        max(minExtraMinutes, Int((km * minutesPerKm).rounded()))
    }

    // MARK: - 言葉

    static func linkLabel(_ count: Int) -> String {
        L("途中に\(count)か所", "\(Plural.count(count, "place")) on the way")
    }

    static func linkSpoken(_ leg: TripTravel.Leg, count: Int) -> String {
        L("\(leg.from.name)から\(leg.to.name)の途中で寄れる所、\(count)か所",
          "\(Plural.count(count, "place")) on the way from \(leg.from.name) to \(leg.to.name)")
    }

    static var title: String { L("途中で寄れる所", "On the way") }

    static func lead(_ leg: TripTravel.Leg) -> String {
        L("\(leg.from.name)から\(leg.to.name)まで。遠回りの少ない順", "\(leg.from.name) to \(leg.to.name), smallest detour first")
    }

    static func extraLabel(_ minutes: Int) -> String {
        L("＋\(TripTimes.duration(minutes))", "+\(TripTimes.duration(minutes))")
    }

    /// 行の読み上げ（「秋芳洞、山口県 美祢市、寄ると約8分増えます」）
    static func spoken(_ row: Row) -> String {
        let extra = row.extra.map {
            L("寄ると約\(TripTimes.duration($0))増えます", "adds about \(TripTimes.duration($0))")
        }
        return [row.spot.name, row.spot.regionLabel, extra].compactMap { $0 }.joined(separator: L("、", ", "))
    }

    static func addHint(_ leg: TripTravel.Leg) -> String {
        L("押すと\(leg.from.name)と\(leg.to.name)の間に入ります", "Adds it between \(leg.from.name) and \(leg.to.name)")
    }

    static var extraNote: String {
        L("＋は、寄るときに増える車の時間の目安です。見て回る時間は入っていません。",
          "+ is the estimated extra driving time. Time spent there isn't included.")
    }

    static var fullNote: String {
        L("1日に入れられるのは\(TripPlanService.itemsPerDayMax)か所までです。ほかの場所を外すか別の日へ移すと、入れられます。",
          "The limit is \(TripPlanService.itemsPerDayMax) a day. Remove a place or move one to another day first.")
    }

    static var changedTitle: String { L("この区間の日程が変わりました", "This part of the plan changed") }
    static var changedNote: String {
        L("閉じて、日程からもう一度開いてください。", "Close this and open it again from the plan.")
    }
}
