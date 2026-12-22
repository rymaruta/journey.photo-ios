import Foundation

/// スクショの字から観光スポットを見つける決まり（2026-12-22 owner「iOS最高の案をさらに作って」・模型「スクショから見つける」）。
///
/// 画面も通信も持たない（Linux で試験する）。DM の吹き出しから拾う `DMTripPlaces.spotsInText` とは別に置く。
/// あちらは1つの文に3字以上の名前か別名が入っていれば拾うが、スクショには別の投稿、広告、時刻、ボタンの字まで写るので、
/// 同じ拾い方だと「山焼き」「五重塔」のような別名や、長い名前の途中の短い名前に当たる。ここでは次を守る。
///
/// - 長い名前を先に当て、その中の短い名前は拾わない。行で分かれた名前（「元乃隅」「神社」）は、4字以上なら続けて読む
/// - 3字以下の名前は、前後が切れている所だけ。同じ画像に県や市の名前があるか、同じ画像の確かな場所と同じ県なら選んでおき、
///   手がかりが無ければ選ばずに出す。画像の県と合わなければ出さない。2字の名前はいつも選ばずに出す
/// - 同じ名前の所がいくつもあるときは、画像の県にある方。決められなければどれも選ばずに出す
/// - 場所らしいのに見つからなかった字は、数行だけ出す
enum ScreenshotPlaces {

    /// 見つかった場所
    struct Found: Identifiable, Equatable, Sendable {
        var spot: OfficialSpot
        /// 名前から決められた（はじめから選んでおく）
        var isSure: Bool
        /// 観光スポットの名前と違う字で当たったときの、画像の字（「会津若松城」）
        let matched: String?

        var id: String { spot.spotId }
        var wishKey: String { SavedSpotKey.official(spot.slug) }
    }

    struct Result: Equatable, Sendable {
        var found: [Found] = []
        /// 場所らしいのに見つからなかった字
        var missed: [String] = []
        /// 字が1つも読めなかった
        var noText = false
    }

    /// 決められなかった場所を出す数
    static let unsureLimit = 6
    /// 見つからなかった字を出す行の数
    static let missedLimit = 3
    /// 貼り付けた文を読む長さ（字）
    static let textLimit = 20_000

    /// 貼り付けた文を、画像の行と同じ形に
    static func lines(from text: String) -> [ImageTextLine] {
        String(text.prefix(textLimit)).components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { ImageTextLine(texts: [$0], box: .zero) }
    }

    /// 画像ごとの行（`pages`）から場所を見つける。県の手がかりは画像ごとに見る
    static func find(pages: [[ImageTextLine]], in catalog: ScreenshotPlaceCatalog) -> Result {
        var result = Result()
        var order: [String] = []
        var byId: [String: Found] = [:]
        for lines in pages {
            let page = read(lines, in: catalog)
            for item in page.found {
                if let before = byId[item.id] {
                    if item.isSure, !before.isSure { byId[item.id] = item }
                } else {
                    order.append(item.id)
                    byId[item.id] = item
                }
            }
            for text in page.missed where !result.missed.contains(text) { result.missed.append(text) }
        }
        let all = order.compactMap { byId[$0] }
        result.found = all.filter(\.isSure) + all.filter { !$0.isSure }.prefix(unsureLimit)
        result.missed = Array(result.missed.prefix(missedLimit))
        result.noText = !pages.contains { $0.contains { line in line.texts.contains { !PlaceNameFold.key($0).isEmpty } } }
        return result
    }

    // MARK: - 1枚を読む

    private static func read(_ lines: [ImageTextLine], in catalog: ScreenshotPlaceCatalog) -> (found: [Found], missed: [String]) {
        let page = Page(lines.map { $0.texts.first ?? "" })
        let hits = page.hits(in: catalog)
        let clues = areas(mentionedIn: page, hits: hits, catalog: catalog)
        var verdicts = hits.flatMap { judge($0, areas: clues, areasAreWritten: true, catalog: catalog) }
        if clues.isEmpty {
            // 県の名前が無ければ、名前だけで決まった場所の県を手がかりに（「別府弁天池」の隣の「秋芳洞」）
            let known = Set(verdicts.filter(\.isSure).compactMap { catalog.areas[$0.spot] })
            if !known.isEmpty {
                verdicts = hits.flatMap { judge($0, areas: known, areasAreWritten: false, catalog: catalog) }
            }
        }
        // 1番目の読みで何も当たらなかった行は、2番目と3番目の読みも見る（読み違いの多い字）。確かな名前だけを取る
        let hitLines = Set(hits.flatMap { hit in hit.range.map { page.characters[$0].line } })
        var rescued = Set<Int>()
        for (number, line) in lines.enumerated() where !hitLines.contains(number) {
            for text in line.texts.dropFirst() {
                let more = Page([text]).hits(in: catalog)
                    .filter { PlaceNameFold.weight($0.key) >= 5 }
                    .flatMap { judge($0, areas: clues, areasAreWritten: true, catalog: catalog) }
                    .filter(\.isSure)
                guard !more.isEmpty else { continue }
                verdicts += more
                rescued.insert(number)
                break
            }
        }
        let found = verdicts.map { verdict -> Found in
            let spot = catalog.spots[verdict.spot]
            let isItsName = PlaceNameFold.key(spot.name).contains(verdict.key)
            return Found(spot: spot, isSure: verdict.isSure, matched: isItsName ? nil : verdict.text)
        }
        let taken = Set(hits.flatMap(\.range))
        let missed = page.runs.compactMap { run -> String? in
            guard !rescued.contains(page.characters[run.lowerBound].line), taken.isDisjoint(with: run) else { return nil }
            let key = page.key(run)
            return PlaceWords.isWorthShowing(key) && !catalog.regions.isRegion(key) ? page.text(run) : nil
        }
        return (found, missed)
    }

    // MARK: - 県の手がかり

    /// 画像に書いてある県と国（市町村の名前からも引く）。「京都清水寺」のように、県や市の名前のすぐ後に
    /// 場所の名前（`hits`）が続くときも、県や市の名前と読む
    static func areas(mentionedIn page: Page, hits: [Page.Hit], catalog: ScreenshotPlaceCatalog) -> Set<String> {
        let regions = catalog.regions
        let nameStarts = Set(hits.map { $0.range.lowerBound })
        func ends(_ range: Range<Int>) -> Bool { page.endsCleanly(range) || nameStarts.contains(range.upperBound) }
        var out: Set<String> = []
        for prefecture in regions.prefectures {
            let written = page.ranges(of: prefecture.full).contains { page.startsCleanly($0, regions: regions) }
                || page.ranges(of: prefecture.short).contains { range in
                    page.startsCleanly(range, regions: regions)
                        && (ends(range) || page.characters[range.upperBound].key.isRegionEnding)
                }
            if written { out.insert(prefecture.name) }
        }
        for country in regions.countries where page.ranges(of: country.key).contains(where: { page.edge($0, regions: regions) == .clean }) {
            out.insert(country.name)
        }
        // 長い名前から（「大和郡山市」の中の「郡山」を福島の郡山市と読まない）
        var taken = Set<Int>()
        for range in page.windows(2...8).sorted(by: { $0.count > $1.count }) where taken.isDisjoint(with: range) {
            let word = page.key(range)
            let short = regions.shortCities[word].flatMap { ends(range) ? $0 : nil }
            guard let prefecture = regions.cities[word] ?? short, page.startsCleanly(range, regions: regions) else { continue }
            taken.formUnion(range)
            out.insert(prefecture)
        }
        return out
    }

    // MARK: - どの所か、選んでおくか

    private struct Verdict {
        /// `ScreenshotPlaceCatalog.spots` の中の位置
        let spot: Int
        let isSure: Bool
        let key: String
        let text: String
    }

    /// 当たった名前1つを、どの観光スポットか決める。出さないなら空
    /// - `areasAreWritten`: 県の手がかりが画像に書いてあったものか（同じ画像の場所から推したものなら、違う県でも「合わない」とは見ない）
    private static func judge(_ hit: Page.Hit, areas: Set<String>, areasAreWritten: Bool,
                              catalog: ScreenshotPlaceCatalog) -> [Verdict] {
        let owners = catalog.owners[hit.key] ?? []
        let near = owners.filter { catalog.areas[$0.spot].map { areas.contains($0) } == true }
        let agrees = !near.isEmpty
        let pool = agrees ? near : owners
        guard let best = pool.map(\.tier).min() else { return [] }
        // 手がかりが無いのに、同じ名前で呼ばれる所がいくつもある
        let rivals = agrees ? [] : owners.filter { $0.tier <= .near }
        var chosen = pool.filter { $0.tier == best }
        if rivals.count > 1, rivals.count <= ScreenshotPlaceCatalog.maxOwners { chosen = rivals }
        guard chosen.count <= ScreenshotPlaceCatalog.maxOwners else { return [] }
        let conflicts = !agrees && !areas.isEmpty && areasAreWritten
        let isName = best <= .near
        let isWide = best == .other && PlaceWords.isWide(hit.key)
        let weight = PlaceNameFold.weight(hit.key)

        let sure: Bool
        switch weight {
        case 5...:
            guard agrees || best != .variant || !conflicts else { return [] }
            sure = isName || (agrees && !isWide)
        case 4:
            guard agrees || best != .variant else { return [] }
            sure = agrees ? !isWide : isName && !conflicts && hit.edge == .clean
        case 3:
            guard agrees || (isName && !conflicts) else { return [] }
            sure = agrees && isName
        case 2:
            guard agrees, best == .own, !catalog.regions.words.contains(hit.key) else { return [] }
            sure = false
        default:
            return []
        }
        // 別名だけが手がかりで、画像の県とも合わないものは出さない
        if best == .other, conflicts { return [] }
        let single = chosen.count == 1 && rivals.count <= 1
        return chosen.map { Verdict(spot: $0.spot, isSure: sure && single, key: hit.key, text: hit.text) }
    }

    // MARK: - 読めた字の並び

    /// 1枚の字を、名前に使う字だけの1つの並びにしたもの（どこで切れていたかを覚えておく）
    struct Page {

        enum Gap: Int, Comparable, Sendable {
            case none, space, line, stop
            static func < (a: Gap, b: Gap) -> Bool { a.rawValue < b.rawValue }
        }

        /// 名前の前後の切れ方。`broken` は字の途中（「サンマロ」の中の「マロ」）、`joined` は漢字が続いている所
        enum Edge: Int, Comparable, Sendable {
            case broken, joined, clean
            static func < (a: Edge, b: Edge) -> Bool { a.rawValue < b.rawValue }
        }

        struct Cell: Sendable {
            /// 比べる形
            let key: Character
            /// 画像の字
            let shown: Character
            /// この字の前の切れ目
            let gap: Gap
            let line: Int
        }

        struct Hit: Sendable {
            let range: Range<Int>
            let key: String
            let text: String
            let edge: Edge
        }

        private(set) var characters: [Cell] = []
        /// 空白や記号で切れていない字のまとまり
        private(set) var runs: [Range<Int>] = []

        init(_ lines: [String]) {
            var gap = Gap.line
            for (number, line) in lines.enumerated() {
                gap = max(gap, .line)
                var run: [Character] = []
                func flush() {
                    defer { run = [] }
                    let keys = Array(PlaceNameFold.key(String(run)))
                    // 整えて字数が変わる字（まれな合字）のまとまりは、位置を合わせられないので読まない
                    guard !keys.isEmpty, keys.count == run.count else { return }
                    let start = characters.count
                    for (i, key) in keys.enumerated() {
                        characters.append(Cell(key: key, shown: run[i], gap: i == 0 ? gap : .none, line: number))
                    }
                    runs.append(start..<characters.count)
                    gap = .none
                }
                for c in Self.withoutListNumbers(line).precomposedStringWithCompatibilityMapping {
                    if PlaceNameFold.isNameCharacter(c) { run.append(c); continue }
                    if !run.isEmpty { flush() }
                    gap = max(gap, Self.stops.contains(c) ? .stop : .space)
                }
                if !run.isEmpty { flush() }
            }
        }

        /// 名前がまたがない区切り
        private static let stops: Set<Character> = ["、", "。", ",", "/", "|", "!", "?", ":", ";", "#", "@"]

        /// 「①白川郷」の丸の数字は空白に（整えると「1白川郷」になる）
        private static func withoutListNumbers(_ line: String) -> String {
            String(line.map { c in
                guard let value = c.unicodeScalars.first?.value else { return c }
                return (0x2460...0x24FF).contains(value) || (0x2776...0x2793).contains(value) ? " " : c
            })
        }

        func key(_ range: Range<Int>) -> String { String(characters[range].map(\.key)) }
        func text(_ range: Range<Int>) -> String { String(characters[range].map(\.shown)) }

        /// `lengths`（2字から）の長さの窓。行や区切りをまたぐ所は飛ばす
        func windows(_ lengths: ClosedRange<Int>) -> [Range<Int>] {
            characters.indices.flatMap { start -> [Range<Int>] in
                var out: [Range<Int>] = []
                for length in lengths where start + length <= characters.count {
                    if characters[start + length - 1].gap >= .line { break }
                    out.append(start..<(start + length))
                }
                return out
            }
        }

        /// 行をまたがずに `word` が出る所ぜんぶ
        func ranges(of word: String) -> [Range<Int>] {
            let length = word.count
            guard length > 1, let first = word.first else { return [] }
            return characters.indices.compactMap { start in
                guard characters[start].key == first, start + length <= characters.count else { return nil }
                let range = start..<(start + length)
                guard key(range) == word, !characters[range].dropFirst().contains(where: { $0.gap >= .line }) else { return nil }
                return range
            }
        }

        // MARK: 前後の切れ方

        func edge(_ range: Range<Int>, regions: ScreenshotPlaceCatalog.Regions) -> Edge {
            min(leading(range, regions: regions), trailing(range))
        }
        func startsCleanly(_ range: Range<Int>, regions: ScreenshotPlaceCatalog.Regions) -> Bool {
            leading(range, regions: regions) == .clean
        }
        func endsCleanly(_ range: Range<Int>) -> Bool { trailing(range) == .clean }

        private func leading(_ range: Range<Int>, regions: ScreenshotPlaceCatalog.Regions) -> Edge {
            let start = range.lowerBound
            guard start > 0, characters[start].gap == .none else { return .clean }
            let edge = Self.join(inside: characters[start].key, outside: characters[start - 1].key)
            guard edge == .joined else { return edge }
            // 「京都清水寺」のように、県や市の名前が続いているだけなら切れている
            let before = key(max(0, start - 8)..<start)
            return (2...8).contains { $0 <= before.count && regions.words.contains(String(before.suffix($0))) } ? .clean : .joined
        }

        private func trailing(_ range: Range<Int>) -> Edge {
            let end = range.upperBound
            guard end < characters.count, characters[end].gap == .none else { return .clean }
            let edge = Self.join(inside: characters[end - 1].key, outside: characters[end].key)
            guard edge == .joined else { return edge }
            let after = key(end..<min(characters.count, end + 3))
            return Self.followers.contains { after.hasPrefix($0) } ? .clean : .joined
        }

        /// 場所の名前のすぐ後に続く言葉（「清水寺周辺」「山口旅行」）
        private static let followers = ["周辺", "観光", "付近", "近く", "参道", "境内", "本堂", "紅葉", "絶景", "夜景", "散策", "旅行"]

        private static func join(inside: Character, outside: Character) -> Edge {
            let (a, b) = (PlaceNameFold.script(inside), PlaceNameFold.script(outside))
            guard a == b else { return .clean }
            switch a {
            case .katakana, .latin: return .broken
            case .kanji: return .joined
            case .hiragana, .other: return .clean
            }
        }

        // MARK: 名前に当てる

        /// 名前の表に当たる所。長い名前を先に取り、重なる短い名前は拾わない。出た順
        func hits(in catalog: ScreenshotPlaceCatalog) -> [Hit] {
            var all: [Hit] = []
            for start in characters.indices.dropLast() {
                for length in catalog.lengths[key(start..<(start + 2))] ?? [] where start + length <= characters.count {
                    let range = start..<(start + length)
                    let name = key(range)
                    guard catalog.owners[name] != nil else { continue }
                    let gaps = characters[range].dropFirst().map(\.gap)
                    let lineBreaks = gaps.filter { $0 == .line }.count
                    guard !gaps.contains(.stop), lineBreaks == 0 || (lineBreaks == 1 && length >= 4) else { continue }
                    let cut = edge(range, regions: catalog.regions)
                    guard cut != .broken, cut == .clean || PlaceNameFold.weight(name) > 3 else { continue }
                    all.append(Hit(range: range, key: name, text: text(range), edge: cut))
                }
            }
            var taken = Set<Int>()
            var kept: [Hit] = []
            for hit in all.sorted(by: { ($1.range.count, $0.range.lowerBound) < ($0.range.count, $1.range.lowerBound) })
            where taken.isDisjoint(with: hit.range) {
                taken.formUnion(hit.range)
                kept.append(hit)
            }
            return kept.sorted { $0.range.lowerBound < $1.range.lowerBound }
        }
    }
}

private extension Character {
    /// 「山口県」「京都市」の終わりの字
    var isRegionEnding: Bool { "都道府県市".contains(self) }
}

// MARK: - 選ぶ

extension ScreenshotPlaces {

    /// はじめから選んでおく場所。もう入っている所と決められない所は選ばず、`room` か所まで
    static func initialSelection(_ found: [Found], taken: Set<String>, room: Int) -> Set<String> {
        Set(found.filter { $0.isSure && !taken.contains($0.id) }.prefix(max(0, room)).map(\.id))
    }

    /// 旅行プランにする場所: 選んでいる所と、この画面で行きたい場所に入れた所。どちらも無ければ、もう入っている所
    static func tripPlaces(_ found: [Found], selected: Set<String>, added: Set<String>, taken: Set<String>) -> [OfficialSpot] {
        let chosen = found.filter { selected.contains($0.id) || added.contains($0.id) }
        return (chosen.isEmpty ? found.filter { taken.contains($0.id) } : chosen).map(\.spot)
    }
}

// MARK: - 言葉

enum ScreenshotPlacesText {
    static var title: String { L("スクショから見つける", "Find from screenshots") }
    static var entryNote: String { L("写っている名前から、観光スポットを探します", "Finds spots from the names in them") }
    static var pickShots: String { L("スクショを選ぶ", "Choose screenshots") }
    static var pickOthers: String { L("ほかの写真から選ぶ", "Choose other photos") }
    static var pasteText: String { L("文を貼り付ける", "Paste text") }
    static var onDevice: String {
        L("読むのは iPhone の中だけです。画像も字も、どこにも送りません。",
          "Everything is read on your iPhone. Images and text are never sent anywhere.")
    }

    /// 「3枚のうち1枚目を読んでいます」
    static func reading(current: Int, total: Int) -> String {
        total == 1 ? L("読んでいます", "Reading")
            : L("\(total)枚のうち\(current)枚目を読んでいます", "Reading \(current) of \(total)")
    }

    static var matching: String { L("観光スポットを探しています", "Looking for spots") }

    /// 「1枚は読めませんでした」。全部読めたら nil
    static func unreadable(_ n: Int) -> String? {
        n > 0 ? L("\(n)枚は読めませんでした", "Couldn't read \(Plural.count(n, "image"))") : nil
    }

    static func add(count: Int) -> String {
        count > 0 ? L("\(count)か所を行きたい場所に入れる", "Add \(Plural.count(count, "place")) to Want to go")
            : L("行きたい場所に入れる", "Add to Want to go")
    }
    static func addToTrip(count: Int) -> String {
        count > 0 ? L("\(count)か所を旅行プランに足す", "Add \(Plural.count(count, "place")) to the trip")
            : L("旅行プランに足す", "Add to the trip")
    }
    static var makeTrip: String { L("このまま旅行プランにする", "Make a trip plan from these") }
    static func added(count: Int) -> String {
        L("\(count)か所を行きたい場所に入れました", "Added \(Plural.count(count, "place")) to Want to go")
    }
    static func addedToTrip(count: Int) -> String {
        L("\(count)か所を旅行プランに足しました", "Added \(Plural.count(count, "place")) to the trip")
    }
    /// 送れなかった数。送れなかった所は選んだまま残っている
    static func failed(count: Int) -> String {
        L("\(count)か所は入れられませんでした。もう一度お試しください", "Couldn't add \(Plural.count(count, "place")). Please try again.")
    }
    static var alreadyWanted: String { L("入っています", "Added") }
    static var alreadyInTrip: String { L("選んであります", "Already picked") }

    /// 行の2行目: 県と、決められなかった理由か、当たった字
    static func note(for item: ScreenshotPlaces.Found) -> String? {
        if let matched = item.matched { return L("「\(matched)」の字から", "From \u{201C}\(matched)\u{201D}") }
        return item.isSure ? nil : L("同じ名前の別の所かもしれません", "Could be another place with this name")
    }
    static func area(of spot: OfficialSpot) -> String? {
        if spot.isAbroad { return spot.region?.country }
        return spot.region?.prefecture.map(PrefectureAreas.displayName)
    }

    static func emptyMessage(noText: Bool) -> String {
        noText ? L("字を読み取れませんでした。場所の名前がはっきり写っているものを選んでください。",
                   "No text could be read. Choose one that clearly shows the place name.")
            : L("写っている名前が、まだこのアプリに無い所かもしれません。場所の名前がはっきり写っているものを選んでください。",
                "The places shown may not be in the app yet. Choose one that clearly shows the place name.")
    }
}
