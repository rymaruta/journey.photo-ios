import Foundation

/// 探すの欄に**打っている途中の候補**（札 #797・2026-12-02・案A）。画面を持たない層（`SearchSuggestionsTests`）。
///
/// 段の並び（上から）: 県と季節の組み合わせ → 場所（都道府県、市町村）→ 観光スポット → 季節 → 人 → 写真とタグ。
/// 人と写真とタグは画面が足す（人はサーバーの検索の答え、写真とタグは打った字をそのまま送る行）。ここで決めるのは、
/// 索引（`OfficialSpot`）から作る段だけ。
///
/// 当て方（2026-12-02 判断・案の「詳しく」）:
/// - 字は全角半角・大小・片仮名と平仮名・空白の違いを見ない（`KanaRomaji.normalized`）
/// - 都道府県: 名前の頭・読みの頭・ローマ字の頭（「京都」は京都府に当たり、東京都には当たらない。「北海」「ほっか」「hokkaido」は北海道）
/// - 市町村: 名前の頭か、2字からは途中（郡は落とす）。**読みは今のデータに無いので漢字だけで当てる**
///   （`japan-municipal-offices.json` にも索引にも市町村の読みは無い・2026-12-02）
/// - 観光スポット: 名前の頭 → 読みの頭 → ローマ字の頭 → 名前の途中 → 読みの途中 → ローマ字の途中 の順。
///   同じ段の中は写真のある物が先、次に読みの順。当たった字は太字（`Marked`）。読みやローマ字で当たったときは、
///   2行目に読みかローマ字を出して、そこを太字にする
/// - 県と季節の組み合わせ: 空白で区切った2語が県と季節（春夏秋冬、桜、紅葉、雪景色）のとき（「京都 紅葉」）
enum SearchSuggestions {

    /// 太字にする所のある字（`range` は字（Character）の位置。nil なら太字なし）
    struct Marked: Equatable {
        let text: String
        var range: Range<Int>?

        static func plain(_ text: String) -> Marked { Marked(text: text, range: nil) }

        /// 太字の所（テスト・読み上げ用）
        var bold: String? {
            guard let range else { return nil }
            return String(Array(text)[range])
        }
    }

    /// どこで当たったか
    enum Match: Int, Comparable {
        case namePrefix = 0, readingPrefix, romajiPrefix, nameInside, readingInside, romajiInside

        static func < (a: Match, b: Match) -> Bool { a.rawValue < b.rawValue }
    }

    struct Place: Equatable, Identifiable {
        let prefecture: String
        /// 市町村（nil は県）
        let city: String?
        let count: Int
        let title: Marked
        /// 2行目（県は読みで当たったときの読み、市町村は県の名前）
        let sub: Marked?
        var id: String { prefecture + "|" + (city ?? "") }
    }

    struct SpotHit: Equatable, Identifiable {
        /// 詳細を重ねたら差し替える（写真を出す・`Result.withDetails`）
        var spot: OfficialSpot
        let match: Match
        let title: Marked
        /// 2行目（名前で当たったときは「県　市町村」、読みとローマ字で当たったときは読みかローマ字）
        let sub: Marked
        var id: String { spot.spotId }
    }

    struct Seasonal: Equatable, Identifiable {
        let filter: SpotListFilter
        let count: Int
        let title: Marked
        var id: String { filter.id }
    }

    struct Combo: Equatable {
        let prefecture: String
        let filter: SpotListFilter
        let count: Int
    }

    struct Result: Equatable {
        var combo: Combo?
        var places: [Place] = []
        /// 段に出す観光スポット（4つまで）
        var spots: [SpotHit] = []
        /// 当たった観光スポットの全部（「すべて見る」の先）
        var allSpots: [OfficialSpot] = []
        var seasons: [Seasonal] = []

        /// 段に出す観光スポットに、詳細を重ねた行を差し替える（写真を出す）。当たった順と太字はそのまま
        func withDetails(_ rows: [OfficialSpot]) -> Result {
            let byId = Dictionary(rows.filter { !$0.isIndexOnly }.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a })
            var next = self
            next.spots = spots.map { hit in
                var hit = hit
                if let row = byId[hit.spot.spotId] { hit.spot = row }
                return hit
            }
            return next
        }

        /// 索引から作る段が1つも無い（画面は人の段も見て「合う物が無い」を決める）
        var isEmpty: Bool { combo == nil && places.isEmpty && spots.isEmpty && seasons.isEmpty }
    }

    /// 段に出す観光スポットの数（残りは「すべて見る」）
    static let spotLimit = 4
    /// 段に出す県と市町村の数
    static let prefectureLimit = 3
    static let cityLimit = 3

    /// 当てる材料。**索引が替わったときだけ**、主スレッドの外で作る（3,000件を超える行の字をそろえる・`SearchView`）
    final class Index: @unchecked Sendable {
        struct Row {
            let spot: OfficialSpot
            let name: String
            let reading: String
            let romaji: String
            let prefecture: String?
            let city: String?
        }

        struct City {
            let prefecture: String
            let city: String
            let key: String
            let count: Int
        }

        let rows: [Row]
        let cities: [City]
        let prefectureCounts: [String: Int]

        init(spots: [OfficialSpot]) {
            rows = spots.filter { !$0.isDraft }.map { spot in
                let reading = KanaRomaji.normalized(spot.reading ?? "")
                return Row(spot: spot, name: KanaRomaji.normalized(spot.name), reading: reading,
                           romaji: KanaRomaji.fold(KanaRomaji.romaji(reading)),
                           prefecture: spot.region?.prefecture,
                           city: spot.region?.city.map(SpotListRules.cityName).flatMap { $0.isEmpty ? nil : $0 })
            }
            var counts: [String: Int] = [:]
            var byCity: [String: (String, String, Int)] = [:]
            for row in rows {
                guard let p = row.prefecture, RegionList.prefectures.contains(p) else { continue }
                counts[p, default: 0] += 1
                if let c = row.city {
                    let k = p + "|" + c
                    byCity[k] = (p, c, (byCity[k]?.2 ?? 0) + 1)
                }
            }
            prefectureCounts = counts
            cities = byCity.values.map { City(prefecture: $0.0, city: $0.1, key: KanaRomaji.normalized($0.1), count: $0.2) }
                .sorted { $0.count != $1.count ? $0.count > $1.count : $0.city < $1.city }
        }

        /// 絞り込みに当たる観光スポットの数（県を渡せばその県だけ）
        func count(_ filter: SpotListFilter, prefecture: String? = nil) -> Int {
            rows.reduce(0) { n, row in
                (prefecture == nil || row.prefecture == prefecture) && filter.matches(row.spot) ? n + 1 : n
            }
        }
    }

    // MARK: - 作る

    static func build(_ query: String, index: Index, month: Int) -> Result {
        let tokens = query.split(whereSeparator: { $0.isWhitespace }).map { KanaRomaji.normalized(String($0)) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return Result() }
        var result = Result()
        if tokens.count >= 2 {
            result.combo = combo(tokens, index: index)
            // 県を語に含む2語は、組み合わせ（とその県）だけを出す。観光スポットの名前の途中に当てない
            if let p = tokens.lazy.compactMap(exactPrefecture).first {
                result.places = [place(p, count: index.prefectureCounts[p] ?? 0, title: .plain(p), sub: nil)]
                return result
            }
        }
        let needle = tokens.joined()
        let roman = KanaRomaji.isRomaji(query)
        if tokens.count == 1 {
            result.places = prefectures(needle, roman: roman, index: index)
                + (roman ? [] : cities(needle, index: index))
            result.seasons = seasons(needle, index: index, month: month)
        }
        let hits = spots(needle, roman: roman, index: index)
        result.allSpots = hits.map(\.spot)
        result.spots = Array(hits.prefix(spotLimit))
        return result
    }

    // MARK: - 県と季節

    /// 語がちょうど県の名前か（「京都」「京都府」「きょうと」「kyoto」）
    static func exactPrefecture(_ token: String) -> String? {
        for (i, name) in RegionList.prefectures.enumerated() {
            let reading = PrefectureAreas.readings[i]
            if token == KanaRomaji.normalized(name) || token == KanaRomaji.normalized(PrefectureAreas.shortName(name))
                || token == reading || token == PrefectureAreas.shortReading(reading) {
                return name
            }
            // ローマ字は**全部が合うときだけ**（「kyoto」「kyotofu」）。頭の数字だけで県と決めない
            // （2026-12-02 確かめ役の指摘: 「toky」で東京都、「hokk」で北海道と決めて、組み合わせの段を出していた）
            if KanaRomaji.isRomaji(token) {
                let folded = KanaRomaji.fold(token)
                if folded == KanaRomaji.fold(KanaRomaji.romaji(reading))
                    || folded == KanaRomaji.fold(KanaRomaji.romaji(PrefectureAreas.shortReading(reading))) {
                    return name
                }
            }
        }
        return nil
    }

    /// 語がちょうど季節か見どころか（「秋」「あき」「紅葉」「もみじ」「雪」）
    static func exactFilter(_ token: String) -> SpotListFilter? {
        for season in ShootingTime.Season.allCases
        where token == KanaRomaji.normalized(season.label) || token == seasonReadings[season] {
            return .season(season)
        }
        for sight in SpotSight.allCases where sight.words.map(KanaRomaji.normalized).contains(token) {
            return .sight(sight)
        }
        return nil
    }

    static let seasonReadings: [ShootingTime.Season: String] = [.spring: "はる", .summer: "なつ", .autumn: "あき", .winter: "ふゆ"]

    private static func combo(_ tokens: [String], index: Index) -> Combo? {
        guard let p = tokens.lazy.compactMap(exactPrefecture).first,
              let typed = tokens.lazy.compactMap(exactFilter).first else { return nil }
        let filter = usable(typed, index: index)
        return Combo(prefecture: p, filter: filter, count: index.count(filter, prefecture: p))
    }

    /// 見どころの印が索引にまだ無い間は、見どころをその季節に替える（「京都 紅葉」→ 京都の「秋に楽しめる」）。
    /// 0件の見どころの一覧へ連れて行かない
    static func usable(_ filter: SpotListFilter, index: Index) -> SpotListFilter {
        if case .sight(let sight) = filter, index.count(filter) == 0 { return .season(sight.season) }
        return filter
    }

    // MARK: - 場所

    private static func place(_ p: String, count: Int, title: Marked, sub: Marked?) -> Place {
        Place(prefecture: p, city: nil, count: count, title: title, sub: sub)
    }

    private static func prefectures(_ needle: String, roman: Bool, index: Index) -> [Place] {
        var out: [Place] = []
        for (i, name) in RegionList.prefectures.enumerated() where out.count < prefectureLimit {
            let shown = PrefectureAreas.displayName(name)
            let count = index.prefectureCounts[name] ?? 0
            if KanaRomaji.normalized(name).hasPrefix(needle) {
                out.append(place(name, count: count, title: mark(shown, needle), sub: nil))
            } else if PrefectureAreas.readings[i].hasPrefix(needle) {
                out.append(place(name, count: count, title: .plain(shown), sub: mark(PrefectureAreas.readings[i], needle)))
            } else if roman, KanaRomaji.fold(KanaRomaji.romaji(PrefectureAreas.readings[i])).hasPrefix(KanaRomaji.fold(needle)) {
                out.append(place(name, count: count, title: .plain(shown),
                                 sub: markRomaji(PrefectureAreas.readings[i], needle)))
            }
        }
        return out
    }

    private static func cities(_ needle: String, index: Index) -> [Place] {
        index.cities
            .filter { $0.key.hasPrefix(needle) || (needle.count >= 2 && $0.key.contains(needle)) }
            .prefix(cityLimit)
            .map { Place(prefecture: $0.prefecture, city: $0.city, count: $0.count, title: mark($0.city, needle),
                         sub: .plain(PrefectureAreas.displayName($0.prefecture))) }
    }

    private static func seasons(_ needle: String, index: Index, month: Int) -> [Seasonal] {
        SpotListFilter.order(month: month).compactMap { filter -> Seasonal? in
            let words: [String]
            switch filter {
            case .season(let s): words = [s.label, seasonReadings[s] ?? ""]
            case .sight(let s): words = s.words
            }
            guard words.map(KanaRomaji.normalized).contains(where: { !$0.isEmpty && $0.hasPrefix(needle) }) else { return nil }
            let target = usable(filter, index: index)
            let count = index.count(target)
            guard count > 0 else { return nil }
            // 見どころを季節に替えたときは、打った字に当たる所が無いので太字なし
            let title = target == filter ? mark(filter.tileTitle, needle) : .plain(target.tileTitle)
            return Seasonal(filter: target, count: count, title: title)
        }
        .reduce(into: [Seasonal]()) { out, row in if !out.contains(where: { $0.filter == row.filter }) { out.append(row) } }
    }

    // MARK: - 観光スポット

    private static func spots(_ needle: String, roman: Bool, index: Index) -> [SpotHit] {
        let folded = KanaRomaji.fold(needle)
        var found: [(Index.Row, Match)] = []
        for (i, row) in index.rows.enumerated() {
            // 次の字を打って取り消された（`OffMain.run`）。前の字の分を最後まで作らない
            if i % 256 == 0, Task.isCancelled { return [] }
            let match: Match?
            if row.name.hasPrefix(needle) { match = .namePrefix }
            else if !row.reading.isEmpty, row.reading.hasPrefix(needle) { match = .readingPrefix }
            else if roman, folded.count >= 3, row.romaji.hasPrefix(folded) { match = .romajiPrefix }
            else if row.name.contains(needle) { match = .nameInside }
            else if needle.count >= 2, row.reading.contains(needle) { match = .readingInside }
            else if roman, folded.count >= 4, row.romaji.contains(folded) { match = .romajiInside }
            else { match = nil }
            if let match { found.append((row, match)) }
        }
        return found
            .sorted { a, b in
                if a.1 != b.1 { return a.1 < b.1 }
                let (pa, pb) = (a.0.spot.hasPhoto, b.0.spot.hasPhoto)
                if pa != pb { return pa }
                let ka = a.0.spot.reading ?? a.0.spot.name, kb = b.0.spot.reading ?? b.0.spot.name
                let order = ka.compare(kb, locale: SpotListRules.japanese)
                return order != .orderedSame ? order == .orderedAscending : a.0.spot.spotId < b.0.spot.spotId
            }
            .map { row, match in
                let spot = row.spot
                switch match {
                case .namePrefix, .nameInside:
                    return SpotHit(spot: spot, match: match, title: mark(spot.name, needle), sub: .plain(placeLine(spot)))
                case .readingPrefix, .readingInside:
                    return SpotHit(spot: spot, match: match, title: .plain(spot.name),
                                   sub: mark((spot.reading ?? "").filter { !$0.isWhitespace }, needle))
                case .romajiPrefix, .romajiInside:
                    return SpotHit(spot: spot, match: match, title: .plain(spot.name),
                                   sub: markRomaji(spot.reading ?? "", needle))
                }
            }
    }

    /// 「北海道　小樽市」（県と市町村・郡は落とす）
    static func placeLine(_ spot: OfficialSpot) -> String {
        let p = spot.region?.prefecture.map(PrefectureAreas.displayName) ?? spot.region?.country ?? ""
        let c = spot.region?.city.map(SpotListRules.cityName) ?? ""
        return [p, c].filter { !$0.isEmpty }.joined(separator: "\u{3000}")
    }

    // MARK: - 太字

    /// `text` の中で `needle`（そろえた字）に当たる所。字をそろえても1字が1字のままの所だけを数える
    static func mark(_ text: String, _ needle: String) -> Marked {
        let chars = Array(text)
        var flat: [Character] = []
        var origin: [Int] = []
        for (i, c) in chars.enumerated() {
            for n in KanaRomaji.normalized(String(c)) {
                flat.append(n)
                origin.append(i)
            }
        }
        let target = Array(needle)
        guard !target.isEmpty, target.count <= flat.count else { return .plain(text) }
        for start in 0...(flat.count - target.count) where Array(flat[start..<start + target.count]) == target {
            return Marked(text: text, range: origin[start]..<(origin[start + target.count - 1] + 1))
        }
        return .plain(text)
    }

    /// 読みのローマ字（空白なし）で、打ったローマ字に当たる所を太字に。長い音の違いで当たらなければ太字なし
    static func markRomaji(_ reading: String, _ needle: String) -> Marked {
        let roman = KanaRomaji.romaji(reading)
        let q = needle.lowercased().filter { !$0.isWhitespace }
        guard let r = roman.range(of: q) else { return .plain(roman) }
        let start = roman.distance(from: roman.startIndex, to: r.lowerBound)
        return Marked(text: roman, range: start..<(start + q.count))
    }
}
