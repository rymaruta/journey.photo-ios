import Foundation

/// 撮影地の欄の候補の1行（観光スポット、Apple の地図の地点、地名）
struct PlaceChoice: Identifiable, Equatable, Sendable {
    enum Source: Int, Sendable { case spot, place, apple }

    let source: Source
    let name: String
    /// どこの（小さい順）
    let area: [String]
    /// 2行目
    let region: String?
    /// 選んだときに欄に入れる字
    let label: String
    /// 約1kmに丸めた位置
    let coords: Photo.Coords
    /// 観光スポットの行だけ
    var spot: OfficialSpot?

    var id: String { "\(source.rawValue)|\(spot?.spotId ?? "")|\(name)|\(region ?? "")|\(coords.lat)|\(coords.lng)" }

    init?(spot: OfficialSpot) {
        guard let coords = spot.coords else { return nil }
        source = .spot
        name = spot.name
        area = [spot.region?.city, spot.region?.prefecture].compactMap { $0 }.filter { !$0.isEmpty }
            + (spot.isAbroad ? [spot.region?.country].compactMap { $0 } : [])
        region = LocationMatch.regionLine(area)
        label = spot.name
        self.coords = coords
        self.spot = spot
    }

    /// 地名の検索の答え。前のサーバーの長い住所も、同じ形に直す
    init(place: DiscoveryService.Place) {
        let address = LocationMatch.address(place.label)
        source = .place
        name = place.name ?? address?.name ?? place.label
        // サーバーは「山梨県富士吉田市」と続けて返す。欄の字の決まり（`LocationMatch.fieldText`）に合わせて市と県に分ける
        area = place.region.map { region in
            guard let prefecture = RegionList.prefectures.first(where: { region != $0 && region.hasPrefix($0) }) else { return [region] }
            return [String(region.dropFirst(prefecture.count)), prefecture]
        } ?? address?.area ?? []
        region = LocationMatch.regionLine(area)
        label = place.name == nil ? LocationMatch.fieldText(answer: place.label) : place.label
        coords = place.coords
    }

    /// Apple の地図の地点。市や県は、どこの、を添える（施設は名前だけ）
    init(apple name: String, area: [String?], coords: Photo.Coords) {
        let names = area.compactMap { $0 }.filter { !$0.isEmpty }
        source = .apple
        self.name = name
        self.area = names.filter { $0 != name }
        region = LocationMatch.regionLine(self.area)
        label = names.contains(name) ? LocationMatch.fieldText(name, area: self.area) : name
        self.coords = PhotoPlaceHints.rounded(coords)
    }

    /// 同じ所か。名前が同じで、どこの、が同じか 3km 以内
    func isSamePlace(as other: PlaceChoice) -> Bool {
        guard OfficialSpotIndex.spotName(name) == OfficialSpotIndex.spotName(other.name) else { return false }
        return region != nil && region == other.region || TravelDistance.kilometers(from: coords, to: other.coords) <= 3
    }

    /// 打った語との合い方（`OfficialSpotIndex.PlaceQuery`）。市や県は「富士吉田」でもぴったりに数える
    func rank(_ query: OfficialSpotIndex.PlaceQuery) -> Int? {
        let short = LocationMatch.isAdministrative(name) ? [String(name.dropLast())] : []
        return query.rank(names: [name] + short, area: area)
    }
}

/// 撮影地の欄の候補の並び。観光スポット（端末の中）をすぐ出し、地名と Apple の地図の答えは届いてから**下に**足す
/// （出ている行は動かさない。押し間違えないように）。同じ所は、先に出ている方だけ
struct PlaceChoices {
    /// はじめに見せる数（続きは「もっと見る」）
    static let firstCount = 8
    /// 答えを待つ間に出す観光スポットの数。残りは、答えと合い方を比べてから足す
    static let earlySpots = 4
    /// 1つの語で出す観光スポットの数
    static let spotLimit = 12

    private(set) var rows: [PlaceChoice] = []
    private var heldSpots: [Ranked] = []
    private var query: OfficialSpotIndex.PlaceQuery?
    private var near: Photo.Coords?

    private struct Ranked {
        let rank: Int
        let distance: Double
        let choice: PlaceChoice

        static func isBetter(_ a: Ranked, _ b: Ranked) -> Bool {
            if a.rank != b.rank { return a.rank < b.rank }
            return a.distance != b.distance ? a.distance < b.distance : a.choice.source.rawValue < b.choice.source.rawValue
        }
    }

    init() {}

    /// 写真の近くの観光スポット（欄が空のとき）
    init(nearby spots: [OfficialSpot]) {
        rows = spots.compactMap(PlaceChoice.init(spot:))
    }

    /// 打った字が変わった。前の語の答えのうち、まだ合う行は残す（打つたびに消えたり出たりしない）
    mutating func start(_ text: String, near: Photo.Coords?, index: OfficialSpotIndex.Prepared?, awaitsMore: Bool) {
        self.near = near
        query = OfficialSpotIndex.PlaceQuery(text)
        guard let query else {
            self = PlaceChoices()
            return
        }
        let kept = rows.filter { $0.spot == nil && $0.rank(query) != nil }.map(ranked)
        let spots = ranked(index)
        let early = awaitsMore ? Array(spots.prefix(while: { $0.rank < 4 }).prefix(Self.earlySpots)) : spots
        heldSpots = Array(spots.dropFirst(early.count))
        rows = []
        append(kept + early)
    }

    /// 観光スポットの索引が、打ったあとに届いた
    mutating func addSpots(_ index: OfficialSpotIndex.Prepared) { append(ranked(index)) }

    /// 地名と Apple の地図の答えが届いた（届かなかった回は空。残していた観光スポットを足す）
    mutating func add(_ found: [PlaceChoice]) {
        append(heldSpots + found.map(ranked))
        heldSpots = []
    }

    /// 選んだときに欄に入れる字。同じ名前のほかの所も出ていれば、どこの、を添える
    func label(for choice: PlaceChoice) -> String {
        guard choice.spot == nil, choice.label == choice.name, rows.contains(where: { $0.id != choice.id && $0.name == choice.name })
        else { return choice.label }
        return LocationMatch.fieldText(choice.name, area: choice.area)
    }

    private mutating func append(_ more: [Ranked]) {
        // 並べ替えは、同じ合い方なら渡された順を保つ
        let sorted = more.enumerated().sorted {
            Ranked.isBetter($0.element, $1.element) || (!Ranked.isBetter($1.element, $0.element) && $0.offset < $1.offset)
        }
        for choice in sorted.map(\.element.choice) where !rows.contains(where: choice.isSamePlace) { rows.append(choice) }
    }

    /// 合う観光スポットを、合い方のよい順に
    private func ranked(_ index: OfficialSpotIndex.Prepared?) -> [Ranked] {
        guard let index, let query else { return [] }
        let found = index.places(query).compactMap { rank, spot in
            // 地域だけが合う所は、地図の答えより下
            PlaceChoice(spot: spot).map { Ranked(rank: rank == 4 ? 5 : rank, distance: distance(to: $0), choice: $0) }
        }
        return Array(found.sorted(by: Ranked.isBetter).prefix(Self.spotLimit))
    }

    /// 地図の答え。字で合わない答え（読みや英語で当たった所）も残す
    private func ranked(_ choice: PlaceChoice) -> Ranked {
        Ranked(rank: query.flatMap(choice.rank) ?? 4, distance: distance(to: choice), choice: choice)
    }

    /// 写真からの距離（km）。写真の位置が無ければ、よく知られた観光スポットを先に
    private func distance(to choice: PlaceChoice) -> Double {
        near.map { TravelDistance.kilometers(from: $0, to: choice.coords) } ?? -Double(choice.spot?.fame?.value ?? 0)
    }
}

extension PlaceChoices {
    /// 地名の検索と Apple の地図に同時に聞く。そろったら1度に見せ、`patience` 待っても来ない分は、届いてから見せる。
    /// 片方が引けなくても、もう片方は見せる。止められたら（字が変わった）見せない
    /// - Returns: 引けなかった数
    @MainActor
    static func gather(_ sources: [@Sendable () async -> [PlaceChoice]?], patience: Duration = .milliseconds(1200),
                       show: ([PlaceChoice]) -> Void) async -> Int {
        await withTaskGroup(of: (found: [PlaceChoice]?, isTimer: Bool).self) { group in
            for source in sources { group.addTask { (await source(), false) } }
            group.addTask {
                try? await Task.sleep(for: patience)
                return (nil, true)
            }
            var held: [PlaceChoice] = [], left = sources.count, failures = 0, isLate = false
            for await answer in group {
                if Task.isCancelled { break }
                if answer.isTimer {
                    isLate = true
                } else {
                    left -= 1
                    held += answer.found ?? []
                    if answer.found == nil { failures += 1 }
                }
                if left == 0 || isLate {
                    show(held)
                    held = []
                }
                if left == 0 { break }
            }
            group.cancelAll()
            return failures
        }
    }
}
