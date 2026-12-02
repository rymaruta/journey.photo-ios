import Foundation

/// 観光スポットの見どころ（桜、紅葉、雪景色・札 #797・2026-12-02）。
///
/// 探すの最初の画面の「季節で探す」の札と、県の一覧の季節のチップに使う。
/// - 印は索引の `sights`（`OfficialSpot.sightKinds`）。配る側が季節の案内の文から作って載せる（データベースの変更は要らない）
/// - **今の索引には印が無い**（2026-12-02）。印の無い行は、詳細を重ねた後の季節の案内の文から読む（`sights(of:)`）。
///   索引だけの行は文を持たないので、印が届くまでは数がほとんど0になり、0件の札とチップは出さない（壊れた形にはならない）
enum SpotSight: String, CaseIterable, Identifiable, Hashable {
    case snow, sakura, koyo

    var id: String { rawValue }

    /// 画面の名前
    var label: String {
        switch self {
        case .snow: return L("雪景色", "Snow")
        case .sakura: return L("桜", "Cherry blossoms")
        case .koyo: return L("紅葉", "Autumn leaves")
        }
    }

    /// 打っている途中の候補で当てる字（日本語の名前・読み・別の言い方）
    var words: [String] {
        switch self {
        case .snow: return ["雪景色", "ゆきげしき", "雪", "ゆき"]
        case .sakura: return ["桜", "さくら", "サクラ"]
        case .koyo: return ["紅葉", "こうよう", "もみじ"]
        }
    }

    /// 読み（平仮名）
    var reading: String { words[1] }

    /// 季節の案内の文で、この見どころを指す字（印が無い行を読むとき）
    private var textMarks: [String] {
        switch self {
        case .snow: return ["雪景色", "雪化粧", "樹氷", "雪の"]
        case .sakura: return ["桜", "さくら", "サクラ"]
        case .koyo: return ["紅葉", "もみじ", "黄葉"]
        }
    }

    /// その見どころが読める季節（印が無い行は、その季節の案内の文だけを見る）
    private var season: String {
        switch self {
        case .snow: return "winter"
        case .sakura: return "spring"
        case .koyo: return "autumn"
        }
    }

    /// 観光スポットの見どころ。**索引の印があれば印だけ**。無ければ季節の案内の文から読む
    static func sights(of spot: OfficialSpot) -> Set<SpotSight> {
        if let marks = spot.sightKinds?.value {
            return Set(marks.compactMap(SpotSight.init(rawValue:)))
        }
        var out = Set<SpotSight>()
        for sight in allCases {
            if spot.seasons.contains(where: { $0.season == sight.season && sight.textMarks.contains(where: $0.text.contains) }) {
                out.insert(sight)
            }
        }
        return out
    }

    /// 並び。**次に見頃が来る順**（月で回す）: 冬（12〜2月）は 雪景色 → 桜 → 紅葉、春は 桜 → 紅葉 → 雪景色、
    /// 夏と秋は 紅葉 → 雪景色 → 桜。2026-12-02 判断: 案の模型は12月の並び（雪景色、桜、紅葉）。月で回して、
    /// いま見られるものをいつも先に置く
    static func ordered(month: Int) -> [SpotSight] {
        switch SpotBodyText.season(ofMonth: month) {
        case "spring": return [.sakura, .koyo, .snow]
        case "summer", "autumn": return [.koyo, .snow, .sakura]
        default: return [.snow, .sakura, .koyo]
        }
    }
}

/// 観光スポットの一覧の絞り込み（季節のチップ・札 #797）。季節（春夏秋冬の案内がある）と見どころ（桜、紅葉、雪景色）
enum SpotListFilter: Hashable, Identifiable {
    case season(ShootingTime.Season)
    case sight(SpotSight)

    var id: String {
        switch self {
        case .season(let s): return "season.\(s.rawValue)"
        case .sight(let s): return "sight.\(s.rawValue)"
        }
    }

    var label: String {
        switch self {
        case .season(let s): return s.label
        case .sight(let s): return s.label
        }
    }

    func matches(_ spot: OfficialSpot) -> Bool {
        switch self {
        case .season(let s): return spot.hasSeason(s.rawValue)
        case .sight(let s): return SpotSight.sights(of: spot).contains(s)
        }
    }

    /// チップの並び: **今の季節から**4つの季節、その後に見どころ（`SpotSight.ordered`）。
    /// 12月なら 冬、春、夏、秋、雪景色、桜、紅葉
    static func order(month: Int) -> [SpotListFilter] {
        let seasons = ShootingTime.Season.allCases
        let now = ShootingTime.Season(rawValue: SpotBodyText.season(ofMonth: month)) ?? .winter
        let start = seasons.firstIndex(of: now) ?? 0
        let rotated = (0..<seasons.count).map { seasons[(start + $0) % seasons.count] }
        return rotated.map(SpotListFilter.season) + SpotSight.ordered(month: month).map(SpotListFilter.sight)
    }
}

/// 観光スポットの一覧の並び（札 #797）。どれも端末の中で並べる
enum SpotListSort: String, CaseIterable, Identifiable {
    /// 写真がある → いまの季節の案内がある → 読みの順
    case recommended
    /// いる所から近い順（位置を許していないときは、選んだときに許可を聞く）
    case nearest
    /// 読みの あいうえお順
    case name

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recommended: return L("おすすめ", "Recommended")
        case .nearest: return L("近い順", "Nearest")
        case .name: return L("名前順", "A to Z")
        }
    }

    /// メニューの2行目（何で並ぶか）
    var detail: String {
        switch self {
        case .recommended: return L("写真がある所、いまの季節の案内がある所から", "Places with photos and seasonal notes first")
        case .nearest: return L("いる所から近い順", "Closest to you first")
        case .name: return L("読みの あいうえお順", "By name")
        }
    }
}

/// 観光スポットの一覧の決まり（チップ・並べ方・絞り方）。画面を持たない層（`SpotListRulesTests`）
enum SpotListRules {

    /// 季節のチップ1つ（`filter` が nil は「すべて」）
    struct Chip: Equatable, Identifiable {
        let filter: SpotListFilter?
        let count: Int
        var id: String { filter?.id ?? "all" }
        var label: String { filter?.label ?? L("すべて", "All") }
    }

    /// 一覧の行（距離は起点があるときだけ）
    struct Row: Equatable, Identifiable {
        let spot: OfficialSpot
        let km: Double?
        var id: String { spot.spotId }
    }

    /// 季節のチップ。先頭は「すべて」。**0件のチップは出さない**。行が無ければ空（チップの帯を置かない）
    static func chips(_ spots: [OfficialSpot], month: Int) -> [Chip] {
        guard !spots.isEmpty else { return [] }
        let counted = SpotListFilter.order(month: month).compactMap { filter -> Chip? in
            let n = spots.reduce(0) { $0 + (filter.matches($1) ? 1 : 0) }
            return n > 0 ? Chip(filter: filter, count: n) : nil
        }
        return [Chip(filter: nil, count: spots.count)] + counted
    }

    /// 名前で絞る（名前・読み・英語名・別名。地図と同じ当て方 `OfficialSpotIndex.matches`）。空の語は絞らない
    static func named(_ spots: [OfficialSpot], query: String, aliases: [String: [String]] = [:]) -> [OfficialSpot] {
        guard !OfficialSpotIndex.spotName(query).isEmpty else { return spots }
        let hit = Set(OfficialSpotIndex.matches(spots, query: query, aliases: aliases).map(\.spotId))
        return spots.filter { hit.contains($0.spotId) }
    }

    /// 並べる。`here` が無ければ近い順は距離の分からない行と同じ扱い（読みの順）
    static func sorted(_ spots: [OfficialSpot], by sort: SpotListSort, month: Int,
                       here: Photo.Coords?) -> [Row] {
        let rows = spots.map { spot in
            Row(spot: spot, km: here.flatMap { h in spot.coords.map { TravelDistance.kilometers(from: h, to: $0) } })
        }
        let season = SpotBodyText.season(ofMonth: month)
        func key(_ spot: OfficialSpot) -> String { spot.reading ?? spot.name }
        func byName(_ a: Row, _ b: Row) -> Bool {
            let order = key(a.spot).compare(key(b.spot), locale: Locale(identifier: "ja_JP"))
            return order != .orderedSame ? order == .orderedAscending : a.spot.spotId < b.spot.spotId
        }
        switch sort {
        case .name:
            return rows.sorted(by: byName)
        case .nearest:
            return rows.sorted { a, b in
                switch (a.km, b.km) {
                case let (x?, y?) where x != y: return x < y
                case (.some, nil): return true
                case (nil, .some): return false
                default: return byName(a, b)
                }
            }
        case .recommended:
            return rows.sorted { a, b in
                let (pa, pb) = (a.spot.hasPhoto, b.spot.hasPhoto)
                if pa != pb { return pa }
                let (sa, sb) = (a.spot.hasSeason(season), b.spot.hasSeason(season))
                if sa != sb { return sa }
                return byName(a, b)
            }
        }
    }

    /// 一覧に出す行（季節のチップ → 名前で絞る → 並べる）。**下書きは出さない**
    static func rows(_ spots: [OfficialSpot], state: SpotListState, month: Int, here: Photo.Coords?,
                     aliases: [String: [String]] = [:]) -> [Row] {
        let published = spots.filter { !$0.isDraft }
        let chosen = state.filter.map { f in published.filter(f.matches) } ?? published
        return sorted(named(chosen, query: state.name, aliases: aliases), by: state.sort, month: month, here: here)
    }

    /// 見どころの一覧の上の県のチップ（多い県から8つ・同じなら北から）
    static func prefectureChips(_ spots: [OfficialSpot], limit: Int = 8) -> [(prefecture: String, count: Int)] {
        var counts: [String: Int] = [:]
        for spot in spots { if let p = spot.region?.prefecture, RegionList.prefectures.contains(p) { counts[p, default: 0] += 1 } }
        return counts.sorted { a, b in
            a.value != b.value ? a.value > b.value
                : (RegionList.prefectures.firstIndex(of: a.key) ?? 0) < (RegionList.prefectures.firstIndex(of: b.key) ?? 0)
        }
        .prefix(limit)
        .map { (prefecture: $0.key, count: $0.value) }
    }

    /// 行の2行目「市町村　種類」。郡は落とす（「上川郡美瑛町」→「美瑛町」）。市町村が無ければ県
    static func subline(_ spot: OfficialSpot) -> String {
        let city = spot.region?.city.map(cityName) ?? ""
        let place = city.isEmpty ? (spot.region?.prefecture ?? spot.region?.country ?? "") : city
        let kind = spot.category?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return [place, kind].filter { !$0.isEmpty }.joined(separator: "\u{3000}")
    }

    /// 市町村の名前から郡を落とす（「積丹郡積丹町」→「積丹町」）。郡だけの字はそのまま
    static func cityName(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = t.range(of: "郡"), range.upperBound < t.endIndex else { return t }
        return String(t[range.upperBound...])
    }
}

/// 県の一覧で選んでいるもの（季節のチップ・名前で絞る字・並び）。**どれかを替えても、ほかは残す**。
/// 観光スポットの頁から戻ったときもそのまま（画面が持ち続ける・`SpotListRulesTests`）
struct SpotListState: Equatable {
    var filter: SpotListFilter?
    var name: String = ""
    var sort: SpotListSort = .recommended

    /// 絞り込みを外す（並びは残す・「絞り込みを外す」のボタン）
    mutating func clearFilters() {
        filter = nil
        name = ""
    }

    /// チップを押した（1つだけ選ぶ。「すべて」は nil）
    mutating func choose(_ next: SpotListFilter?) {
        filter = next
    }
}
