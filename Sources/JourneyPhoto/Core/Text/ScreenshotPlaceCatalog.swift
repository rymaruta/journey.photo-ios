import Foundation

/// 画像の字と観光スポットの名前を比べるための、字の整え方と字の種類（「スクショから見つける」・2026-12-22）
enum PlaceNameFold {

    /// 名前に使う字（ほかの字は、名前の中の飾りか、名前の切れ目）
    static func isNameCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber }

    /// 比べるための形。全角半角と大小をそろえ、市区町村の表と同じ「ヶ」「ケ」（`MunicipalOffices.normalized`）に、
    /// 看板や投稿の字でよく揺れる旧字と「ノ」を足す。
    /// **カタカナはひらがなにしない**（索引の検索の `OfficialSpotIndex.spotName` はそろえる）。言葉の切れ目を、
    /// かなとカナの変わり目で見ている（`script`。「フランスのサンマロ」の「の」と「サ」の間）
    static func key(_ raw: String?) -> String {
        let folded = (raw ?? "").precomposedStringWithCompatibilityMapping.lowercased()
        return String(MunicipalOffices.normalized(folded).compactMap { c in
            isNameCharacter(c) ? (variants[c] ?? c) : nil
        })
    }

    private static let variants: [Character: Character] = [
        "髙": "高", "﨑": "崎", "嵜": "崎", "瀧": "滝", "龍": "竜", "嶽": "岳", "澤": "沢", "國": "国", "濱": "浜",
        "邊": "辺", "廣": "広", "嚴": "厳", "櫻": "桜", "圓": "円", "寶": "宝", "靈": "霊", "藏": "蔵", "灣": "湾",
        "嶋": "島", "冨": "富", "ノ": "の",
    ]

    enum Script { case hiragana, katakana, kanji, latin, other }

    static func script(_ c: Character) -> Script {
        guard let scalar = c.unicodeScalars.first else { return .other }
        if DMTripPlaces.isHiragana(scalar) { return .hiragana }
        if DMTripPlaces.isKana(scalar) { return .katakana }
        switch scalar.value {
        case 0x3005, 0x3006, 0x3400...0x9FFF: return .kanji
        case ..<0x3000: return .latin
        default: return .other
        }
    }

    /// 名前の決め手の強さ（漢字の字数にそろえた目安）。かなだけ、ローマ字だけの名前は、同じ字数でも別の言葉に当たりやすい
    static func weight(_ key: String) -> Int {
        let scripts = key.map(script)
        if scripts.allSatisfy({ $0 == .latin }) {
            switch key.count {
            case 10...: return 5
            case 8...9: return 4
            case 6...7: return 3
            default: return 1
            }
        }
        return scripts.contains(.kanji) ? key.count : key.count - 1
    }
}

/// 画像の字から観光スポットを見つけるための名前の表。索引と別名から1回だけ作る（全件をなめるので、画面の処理の外で）
struct ScreenshotPlaceCatalog: Sendable {

    /// 名前の当たり方（上ほど確か）
    enum Tier: Int, Comparable, Sendable {
        /// 観光スポットの名前そのもの
        case own
        /// 名前の一部で、その所を指すと言えるもの（「鹿苑寺（金閣寺）」の「金閣寺」、「鎌倉 長谷寺」の「長谷寺」）と英語の名前
        case near
        /// 別名（まわりの所や広い所の名前も入っている）
        case other
        /// 神社と神宮の取り違え（「明治神社」）
        case variant

        static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
    }

    struct Owner: Equatable, Sendable {
        /// `spots` の中の位置
        let spot: Int
        let tier: Tier
    }

    private(set) var spots: [OfficialSpot] = []
    /// 観光スポットの県（日本の外は国）。`spots` と同じ並び
    private(set) var areas: [String?] = []
    private(set) var owners: [String: [Owner]] = [:]
    /// 名前の頭の2字 → その2字で始まる名前の長さ（長い順）
    private(set) var lengths: [String: [Int]] = [:]
    let regions: Regions

    /// 1つの名前の候補をこれより多くの所が持つなら、決めようがないので出さない
    static let maxOwners = 3

    init(index: [OfficialSpot], aliases: [String: [String]],
         offices: [MunicipalOffices.Entry] = MunicipalOffices.bundled) {
        spots = index.filter { !$0.isDraft }
        areas = spots.map { $0.isAbroad ? $0.region?.country : $0.region?.prefecture }
        regions = Regions(spots: spots, offices: offices)
        for (i, spot) in spots.enumerated() {
            for (key, tier) in Self.names(of: spot, aliases: aliases[spot.slug] ?? [], regions: regions) {
                var list = owners[key] ?? []
                if let at = list.firstIndex(where: { $0.spot == i }) {
                    if tier < list[at].tier { list[at] = Owner(spot: i, tier: tier) }
                } else {
                    list.append(Owner(spot: i, tier: tier))
                }
                owners[key] = list
            }
        }
        var table: [String: Set<Int>] = [:]
        for key in owners.keys { table[String(key.prefix(2)), default: []].insert(key.count) }
        lengths = table.mapValues { $0.sorted(by: >) }
    }

    /// 1件の観光スポットを指す名前と、その確かさ
    private static func names(of spot: OfficialSpot, aliases: [String], regions: Regions) -> [(key: String, tier: Tier)] {
        var out: [(key: String, tier: Tier)] = []
        let full = PlaceNameFold.key(spot.name)
        let parts = spot.name.precomposedStringWithCompatibilityMapping
            .split(whereSeparator: { $0 == "(" || $0 == ")" }).map(String.init)
        let head = parts.first ?? spot.name
        let headKey = PlaceNameFold.key(head)
        let insides = parts.dropFirst().map { PlaceNameFold.key($0) }
        // 「富士山（秋田県）」のように、かっこで場所を断っている短い名前は、ほかにも同じ名前の所がある
        let shared = insides.contains { regions.isRegion($0) } && PlaceNameFold.weight(headKey) <= 4
        out.append((full, .own))
        out.append((headKey, shared ? .other : .own))
        for inside in insides where inside.count >= 3 && PlaceWords.looksLikePlace(inside) {
            out.append((inside, PlaceWords.isWide(inside) ? .other : .near))
        }
        let words = head.split(whereSeparator: \.isWhitespace).map { PlaceNameFold.key(String($0)) }
        if words.count > 1, let first = words.first, let last = words.last {
            if last.count >= 3, PlaceWords.looksLikePlace(last), !PlaceWords.generic.contains(last) { out.append((last, .near)) }
            if PlaceWords.looksLikePlace(first) { out += alias(first, full: full, regions: regions) }
        }
        for raw in aliases { out += alias(PlaceNameFold.key(raw), full: full, regions: regions) }
        if headKey.hasSuffix("大社"), headKey.count >= 6 { out.append((String(headKey.dropLast(2)), .near)) }
        let english = (spot.nameEn ?? "").precomposedStringWithCompatibilityMapping
            .split(whereSeparator: { $0 == "(" || $0 == "," }).first.map(String.init)
        let englishKey = PlaceNameFold.key(english)
        if englishKey.count >= 6 { out.append((englishKey, .near)) }
        for (ending, others) in [("神社", ["神宮", "大社"]), ("神宮", ["神社"]), ("大社", ["神社"])] where headKey.hasSuffix(ending) {
            for other in others { out.append((String(headKey.dropLast(2)) + other, .variant)) }
        }
        return out.filter { $0.key.count >= 2 }
    }

    /// 別名。名前の頭と同じ（「天橋立 傘松公園」の「天橋立」）なら、その所を指すと見る。
    /// 場所の名前らしくない別名（「日本の滝百選」「山焼き」）と、町の名前だけの別名は使わない
    private static func alias(_ key: String, full: String, regions: Regions) -> [(key: String, tier: Tier)] {
        guard key.count >= 3, !regions.words.contains(key), !PlaceWords.generic.contains(key) else { return [] }
        if full.hasPrefix(key) { return [(key, PlaceWords.isWide(key) ? .other : .near)] }
        return PlaceWords.looksLikePlace(key) ? [(key, .other)] : []
    }

    // MARK: - 県と市の名前

    /// 県、市町村、国の名前（同じ画像にあれば、どの所かを決める手がかりになる）
    struct Regions: Sendable {
        /// 県の名前（整えた形）。`short` は「都」「府」「県」を落とした形
        let prefectures: [(name: String, full: String, short: String)]
        /// 1つの県にしか無い市町村 → 県（「長門市」）
        private(set) var cities: [String: String] = [:]
        /// 同じく「市」「町」「村」を落とした形（「長門」。町と村は3字以上）
        private(set) var shortCities: [String: String] = [:]
        let countries: [(name: String, key: String)]
        /// 県と市町村の名前ぜんぶ（場所の名前として拾わない・名前の切れ目を見る）
        private(set) var words: Set<String> = []

        init(spots: [OfficialSpot], offices: [MunicipalOffices.Entry]) {
            prefectures = RegionList.prefectures.map {
                ($0, PlaceNameFold.key($0), PlaceNameFold.key(PrefectureAreas.shortName($0)))
            }
            countries = Set(spots.filter(\.isAbroad).compactMap { $0.region?.country }).sorted()
                .map { ($0, PlaceNameFold.key($0)) }
            var full: [String: Set<String>] = [:]
            for spot in spots where !spot.isAbroad {
                if let prefecture = spot.region?.prefecture, let city = Self.municipality(spot.region?.city) {
                    full[city, default: []].insert(prefecture)
                }
            }
            for entry in offices {
                if let city = Self.municipality(entry.name) { full[city, default: []].insert(entry.prefecture) }
            }
            var short: [String: Set<String>] = [:]
            for (city, places) in full where city.count >= (city.hasSuffix("市") ? 3 : 4) {
                short[String(city.dropLast()), default: []].formUnion(places)
            }
            cities = full.compactMapValues { $0.count == 1 ? $0.first : nil }
            shortCities = short.compactMapValues { $0.count == 1 ? $0.first : nil }
            words = Set(full.keys).union(short.keys)
                .union(prefectures.map { $0.full }).union(prefectures.map { $0.short })
        }

        /// 「木曽郡大桑村」→「大桑村」、「名古屋市中区」→「名古屋市」。市町村で終わらなければ nil
        static func municipality(_ raw: String?) -> String? {
            let key = PlaceNameFold.key(raw)
            guard key.count >= 2, let last = key.last else { return nil }
            switch last {
            case "市":
                return key
            case "町", "村":
                guard let gun = key.dropFirst().firstIndex(of: "郡") else { return key }
                let rest = String(key[key.index(after: gun)...])
                return rest.count >= 2 ? rest : key
            case "区":
                guard let city = key.lastIndex(of: "市"), city > key.startIndex else { return nil }
                return String(key[...city])
            default:
                return nil
            }
        }

        /// 県や市町村の名前か、その字で終わるか（「秋田県」「尾道」）
        func isRegion(_ key: String) -> Bool {
            words.contains(key) || (key.count >= 3 && key.last.map { "都道府県市町村".contains($0) } == true)
        }
    }
}

/// 場所の名前らしさを見る言葉
enum PlaceWords {

    private static let endings = [
        "寺", "院", "神社", "神宮", "大社", "天満宮", "八幡宮", "城", "城跡", "城址", "公園", "橋", "滝", "湖", "池", "沼",
        "山", "岳", "峠", "岬", "海岸", "浜", "ビーチ", "島", "渓谷", "峡", "洞", "洞窟", "温泉", "庭園", "園", "館", "美術館",
        "博物館", "水族館", "灯台", "塔", "タワー", "駅", "棚田", "高原", "湿原", "町並み", "町並", "坂", "横丁", "市場",
        "宮殿", "教会", "大聖堂", "遺跡", "古墳", "展望台", "ダム", "郷",
    ]
    /// 中にいくつも見どころがある広い所の言葉（別名に付いていても、その1か所だとは言えない）
    private static let wide = ["公園", "島", "山", "温泉", "湖", "高原", "峡", "渓谷", "半島"]
    /// 場所の種類だけの言葉
    static let generic: Set<String> = [
        "美術館", "博物館", "水族館", "動物園", "植物園", "遊園地", "駐車場", "展望台", "観光協会", "世界遺産", "五重塔",
        "鍾乳洞", "郵便局", "図書館", "商店街", "大聖堂", "旧市街", "国立公園", "天守閣", "展望公園", "日本庭園",
    ]
    private static let shops = ["カフェ", "珈琲", "コーヒー", "喫茶", "食堂", "茶屋", "ベーカリー", "レストラン", "ホテル", "旅館"]
    /// 文や見出しの言葉（場所の名前ではない）
    private static let sentence = [
        "おすすめ", "絶景", "まとめ", "ランキング", "選", "巡り", "行きたい", "スポット", "保存", "です", "ます", "した", "ない",
        "って", "から", "まで", "ください", "時間",
    ]

    static func looksLikePlace(_ key: String) -> Bool {
        endings.contains { key.count > $0.count && key.hasSuffix($0) }
    }

    static func isWide(_ key: String) -> Bool { wide.contains { key.hasSuffix($0) } }

    /// 「見つからなかった字」に出してよいか（場所か店の名前らしい、短い字だけ）
    static func isWorthShowing(_ key: String) -> Bool {
        guard (3...16).contains(key.count), !generic.contains(key), !sentence.contains(where: { key.contains($0) }) else { return false }
        return looksLikePlace(key) || shops.contains { key.count >= $0.count + 2 && key.contains($0) }
    }
}
