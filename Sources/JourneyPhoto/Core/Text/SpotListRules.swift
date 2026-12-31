import Foundation

/// 観光スポットの見どころ（桜、紅葉、雪景色・札 #797・2026-12-02）。
///
/// 探すの最初の画面の「季節で探す」の札と、県の一覧の季節のチップに使う。
/// - 印は索引の `sights`（`OfficialSpot.sightKinds`）だけで読む。配る側が季節の案内の文から作って載せる（データベースの変更は要らない）
/// - **今の索引には印が無い**（2026-12-02）。印が無い間は、見どころの札とチップを出さない（0件は出さない）。
///   代わりに「季節で探す」は索引の季節の印（`seasonKinds`）で数える季節の札を出す（`SearchPlaceCounts.seasonTiles`）。
///   2026-12-02 判断（確かめ役の指摘）: 前は印の無い行を、詳細を重ねた後の季節の案内の文（「雪の」など）から読んでいた。
///   それだと、詳細を読んだ数で件数と一覧が変わる。索引だけで決まる数にそろえた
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

    /// その見どころの季節（印が無い間、候補の「紅葉」を「秋に楽しめる」に替えるとき）
    var season: ShootingTime.Season {
        switch self {
        case .snow: return .winter
        case .sakura: return .spring
        case .koyo: return .autumn
        }
    }

    /// 観光スポットの見どころ。**索引の印だけ**で読む（印が無ければ空）
    static func sights(of spot: OfficialSpot) -> Set<SpotSight> {
        Set((spot.sightKinds?.value ?? []).compactMap(SpotSight.init(rawValue:)))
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
enum SpotListFilter: Hashable, Identifiable, Sendable {
    case season(ShootingTime.Season)
    case sight(SpotSight)

    var id: String {
        switch self {
        case .season(let s): return "season.\(s.rawValue)"
        case .sight(let s): return "sight.\(s.rawValue)"
        }
    }

    /// チップの字（「冬」「雪景色」）
    var label: String {
        switch self {
        case .season(let s): return s.label
        case .sight(let s): return s.label
        }
    }

    /// 「季節で探す」の札の字（「冬に楽しめる」「雪景色」）。季節の案内があることを、何ができるかの言葉で言う
    var tileTitle: String {
        switch self {
        case .season(let s): return L("\(s.label)に楽しめる", "Enjoy in \(s.label.lowercased())")
        case .sight(let s): return s.label
        }
    }

    /// 当たるか。季節は**索引の季節の印**（`seasonKinds`）で見る。詳細を重ねたかどうかで答えを変えない
    /// （印の無い古い索引の行だけ、案内の文の季節で見る）
    func matches(_ spot: OfficialSpot) -> Bool {
        switch self {
        case .season(let s):
            return spot.listHasSeason(s.rawValue)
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
enum SpotListSort: String, CaseIterable, Identifiable, Sendable {
    /// 写真がある → いまの季節の案内がある → 読みの順
    case recommended
    /// 現在地から近い順（位置を許していないときは、選んだときに許可を聞く）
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
        case .nearest: return L("現在地から近い順", "Closest to you first")
        case .name: return L("読みの あいうえお順", "By name")
        }
    }
}

/// 観光スポットの一覧の決まり（チップ・並べ方・絞り方）。画面を持たない層（`SpotListRulesTests`）
enum SpotListRules {

    /// 読みの並べ方に使う決まり（並べるたびに作らない）
    static let japanese = Locale(identifier: "ja_JP")

    /// 絞り込みのチップ1つ。季節（`filter`）か種類（`category`）のどちらか。両方 nil は「すべて」
    struct Chip: Equatable, Identifiable, Sendable {
        var filter: SpotListFilter?
        var category: String?
        let count: Int
        var id: String { filter?.id ?? category ?? "all" }
        var label: String { filter?.label ?? category ?? L("すべて", "All") }
        var isAll: Bool { filter == nil && category == nil }
    }

    /// 一覧の行（距離は起点があるときだけ）
    struct Row: Equatable, Identifiable, Sendable {
        let spot: OfficialSpot
        let km: Double?
        var id: String { spot.spotId }
    }

    /// 県と近くの一覧のチップ。先頭は「すべて」、季節、その続きに種類（多い順。1種類しか無い範囲では出さない）。
    /// 季節と種類は1つずつ重ねて選べる。件数は**いまの相手と重ねて押したときの行の数**で、**0件のチップは出さない**
    /// （季節と種類の両方を選んで0か所にならない）。行が無ければ空（チップの帯を置かない）
    static func chips(_ spots: [OfficialSpot], state: SpotListState = SpotListState(), month: Int) -> [Chip] {
        guard !spots.isEmpty else { return [] }
        let ofCategory = inCategory(spots, state.category)
        let seasons = SpotListFilter.order(month: month).map { filter in
            Chip(filter: filter, count: ofCategory.reduce(0) { $0 + (filter.matches($1) ? 1 : 0) })
        }
        let kinds = categoryChips(spots).dropFirst()
        let inSeason = categoryCounts(state.filter.map { f in spots.filter(f.matches) } ?? spots)
        let categories = kinds.count > 1 ? kinds.map { Chip(category: $0.category, count: inSeason[$0.category ?? ""] ?? 0) } : []
        return [Chip(count: spots.count)] + (seasons + categories).filter { $0.count > 0 }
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
        func inSeason(_ spot: OfficialSpot) -> Bool {
            spot.listHasSeason(SpotBodyText.season(ofMonth: month, latitude: spot.coords?.lat))
        }
        func key(_ spot: OfficialSpot) -> String { spot.reading ?? spot.name }
        func byName(_ a: Row, _ b: Row) -> Bool {
            let order = key(a.spot).compare(key(b.spot), locale: japanese)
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
                // 2026-12-23 判断（札 #1057）: 詳細を重ねても変わらない印で並べる。`hasPhoto` と `hasSeason` は
                // 詳細を読むたびに答えが変わり、流している一覧の行が入れ替わっていた
                let (pa, pb) = (a.spot.listHasPhoto, b.spot.listHasPhoto)
                if pa != pb { return pa }
                let (sa, sb) = (inSeason(a.spot), inSeason(b.spot))
                if sa != sb { return sa }
                return byName(a, b)
            }
        }
    }

    /// 一覧に出す行（季節と種類のチップ → 名前で絞る → 並べる）。**下書きは出さない**
    static func rows(_ spots: [OfficialSpot], state: SpotListState, month: Int, here: Photo.Coords?,
                     aliases: [String: [String]] = [:]) -> [Row] {
        let published = spots.filter { !$0.isDraft }
        let chosen = state.filter.map { f in published.filter(f.matches) } ?? published
        return sorted(named(inCategory(chosen, state.category), query: state.name, aliases: aliases),
                      by: state.sort, month: month, here: here)
    }

    /// 国の一覧の種類のチップ。「すべて」が先、あとは**その範囲に多い順**（同じ数なら名前の順）
    static func categoryChips(_ spots: [OfficialSpot]) -> [Chip] {
        guard !spots.isEmpty else { return [] }
        return [Chip(count: spots.count)]
            + categoryCounts(spots).sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .map { Chip(category: $0.key, count: $0.value) }
    }

    private static func categoryCounts(_ spots: [OfficialSpot]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for spot in spots { if let category = categoryName(spot) { counts[category, default: 0] += 1 } }
        return counts
    }

    /// 種類で絞る（nil は絞らない）
    static func inCategory(_ spots: [OfficialSpot], _ category: String?) -> [OfficialSpot] {
        category.map { c in spots.filter { categoryName($0) == c } } ?? spots
    }

    /// 種類（空なら nil）
    static func categoryName(_ spot: OfficialSpot) -> String? {
        let name = spot.category?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : name
    }

    /// 国の一覧の行。種類で絞り、おすすめ順。**絞っていないときは代表の観光スポットを先頭に置く**
    /// （国の札の写真を押して来たので、その場所がすぐ見える）
    static func countryRows(_ spots: [OfficialSpot], country: String, category: String?, month: Int) -> [Row] {
        var rows = sorted(inCategory(spots, category), by: .recommended, month: month, here: nil)
        if category == nil, let cover = CountryCover.pick(spots, country: country),
           let i = rows.firstIndex(where: { $0.spot.spotId == cover.spotId }) {
            rows.insert(rows.remove(at: i), at: 0)
        }
        return rows
    }

    /// 季節の一覧の上の県のチップ1つ
    struct PrefectureChip: Equatable, Sendable {
        let prefecture: String
        let count: Int
    }

    /// 一覧の範囲（絞る前・下書きは除く）
    static func scoped(_ spots: [OfficialSpot], kind: SpotListKind, here: Photo.Coords?) -> [OfficialSpot] {
        let published = spots.filter { !$0.isDraft }
        switch kind {
        case .prefecture(let p, let city):
            return published.filter { spot in
                spot.japanPrefecture == p
                    && (city.map { c in spot.region?.city.map(cityName) == c } ?? true)
            }
        case .country(let country):
            return published.filter { $0.countryAbroad == country }
        case .filtered(let filter):
            return published.filter(filter.matches)
        case .near:
            guard let here else { return [] }
            return published.filter { spot in
                spot.coords.map { TravelDistance.kilometers(from: here, to: $0) <= OfficialSpotIndex.nearbyMaxKm } ?? false
            }
        case .matched(_, let slugs):
            let order = Dictionary(slugs.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            return published.filter { order[$0.slug] != nil }.sorted { (order[$0.slug] ?? 0) < (order[$1.slug] ?? 0) }
        }
    }

    /// 季節の一覧の上の県のチップ（多い県から8つ・同じなら北から）
    static func prefectureChips(_ spots: [OfficialSpot], limit: Int = 8) -> [PrefectureChip] {
        var counts: [String: Int] = [:]
        for spot in spots { if let p = spot.japanPrefecture { counts[p, default: 0] += 1 } }
        return counts.sorted { a, b in
            a.value != b.value ? a.value > b.value
                : (RegionList.prefectures.firstIndex(of: a.key) ?? 0) < (RegionList.prefectures.firstIndex(of: b.key) ?? 0)
        }
        .prefix(limit)
        .map { PrefectureChip(prefecture: $0.key, count: $0.value) }
    }

    /// 行の2行目「市町村　種類」。郡は落とす（「上川郡美瑛町」→「美瑛町」）。市町村が無ければ県
    static func subline(_ spot: OfficialSpot) -> String {
        let city = spot.region?.city.map(cityName) ?? ""
        let place = city.isEmpty ? (spot.region?.prefecture ?? spot.region?.country ?? "") : city
        return [place, categoryName(spot) ?? ""].filter { !$0.isEmpty }.joined(separator: "\u{3000}")
    }

    /// 国の一覧の行の2行目「種類　州や地方」。州や地方が無ければ市町村。国の名前と同じ字は出さない（香港など）
    static func countrySubline(_ spot: OfficialSpot) -> String {
        let place = [spot.region?.prefecture, spot.region?.city]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && $0 != spot.countryAbroad }
        return [categoryName(spot), place].compactMap { $0 }.joined(separator: "\u{3000}")
    }

    /// 市町村の名前から郡を落とす（「積丹郡積丹町」→「積丹町」）。郡だけの字はそのまま
    static func cityName(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = t.range(of: "郡"), range.upperBound < t.endIndex else { return t }
        return String(t[range.upperBound...])
    }
}

/// 観光スポットの一覧の種類（`PlaceSpotListView`）
enum SpotListKind: Hashable, Sendable {
    /// 県の一覧（市町村の候補からは、その市町村だけ）
    case prefecture(String, city: String? = nil)
    /// 海外の国と地域の一覧（国の札から・2026-12-23）
    case country(String)
    /// 季節の一覧（「季節で探す」の札・候補の季節から）
    case filtered(SpotListFilter)
    /// 近くの一覧
    case near
    /// 候補の観光スポットの「すべて見る」
    case matched(query: String, slugs: [String])

    /// 国の一覧か（行の形と、地図の枠の決め方が違う）
    var isCountry: Bool {
        if case .country = self { return true }
        return false
    }
}

/// 一覧の画面が出す物（範囲の件数・チップ・行）。**入力が替わったときだけ、主スレッドの外で作る**
/// （2026-12-02 判断・確かめ役の指摘。前は body のたびに、県の全件を絞って並べ直していた）
struct SpotListBuild: Equatable, Sendable {
    /// 絞る前の件数（題の下の「観光スポット 75件」）
    var total = 0
    /// 県と近くの一覧の季節と種類のチップ、国の一覧の種類のチップ
    var chips: [SpotListRules.Chip] = []
    /// 季節の一覧の県のチップ（多い県から8つ）
    var prefectureChips: [SpotListRules.PrefectureChip] = []
    var rows: [SpotListRules.Row] = []
    /// 近くの一覧で、いちばん近い所まで（季節と種類で絞る前。「いまから回る」は絞っても同じに出す）
    var nearestKm: Double?

    /// 作るときの入力（替わったら作り直す）
    struct Input: Equatable, Sendable {
        var kind: SpotListKind
        var state: SpotListState
        var prefectureChip: String?
        var month: Int
        var here: Photo.Coords?
        /// 索引が替わった回数（配列を比べずに替わったと分かる）。自分で読んだ索引と、探すから渡された索引
        var generation: Int
        var spotsGeneration: Int
        var hasSource: Bool
        var aliasesCount: Int
    }

    static func make(_ spots: [OfficialSpot], input: Input, aliases: [String: [String]]) -> SpotListBuild {
        let scope = SpotListRules.scoped(spots, kind: input.kind, here: input.here)
        var out = SpotListBuild(total: scope.count)
        var base = scope
        switch input.kind {
        case .prefecture:
            out.chips = SpotListRules.chips(scope, state: input.state, month: input.month)
            out.rows = SpotListRules.rows(base, state: input.state, month: input.month, here: input.here, aliases: aliases)
        case .country(let country):
            out.chips = SpotListRules.categoryChips(scope)
            out.rows = SpotListRules.countryRows(scope, country: country, category: input.state.category, month: input.month)
        case .filtered:
            out.prefectureChips = SpotListRules.prefectureChips(scope)
            if let p = input.prefectureChip { base = base.filter { $0.japanPrefecture == p } }
            out.rows = SpotListRules.rows(base, state: input.state, month: input.month, here: input.here, aliases: aliases)
        case .near:
            out.chips = SpotListRules.chips(scope, state: input.state, month: input.month)
            // 近くはいつも近い順（県の一覧で選んだ並びを持ち込まない）
            var state = input.state
            state.sort = .nearest
            out.rows = SpotListRules.rows(base, state: state, month: input.month, here: input.here, aliases: aliases)
            if let here = input.here {
                out.nearestKm = scope.compactMap { $0.coords.map { TravelDistance.kilometers(from: here, to: $0) } }.min()
            }
        case .matched:
            // 候補と同じ並び（名前の頭で当たった物から）
            out.rows = SpotListRules.named(base, query: input.state.name, aliases: aliases)
                .map { SpotListRules.Row(spot: $0, km: nil) }
        }
        return out
    }
}

/// 県、国、近くの一覧で選んでいるもの（季節や種類のチップ・名前で絞る字・並び）。**どれかを替えても、ほかは残す**。
/// 観光スポットの頁から戻ったときもそのまま（画面が持ち続ける・`SpotListRulesTests`）
struct SpotListState: Equatable, Sendable {
    var filter: SpotListFilter?
    /// 選んでいる種類（nil は絞らない）。県と近くの一覧では季節と重ねて選べる
    var category: String?
    var name: String = ""
    var sort: SpotListSort = .recommended

    /// 何も絞っていないか（季節、種類、名前）
    var isUnfiltered: Bool { filter == nil && category == nil && name.isEmpty }

    /// 絞り込みを外す（並びは残す・「絞り込みを外す」のボタン）
    mutating func clearFilters() {
        filter = nil
        category = nil
        name = ""
    }

    /// チップを押した。季節と種類はそれぞれ1つだけで、選んでいるチップをもう一度押すと外れる。「すべて」は両方を外す
    mutating func press(_ chip: SpotListRules.Chip) {
        if chip.isAll {
            filter = nil
            category = nil
        } else if let next = chip.filter {
            filter = filter == next ? nil : next
        } else {
            category = category == chip.category ? nil : chip.category
        }
    }

    /// いま選んでいるチップか
    func isChosen(_ chip: SpotListRules.Chip) -> Bool {
        if chip.isAll { return filter == nil && category == nil }
        return chip.filter != nil ? chip.filter == filter : chip.category == category
    }
}
