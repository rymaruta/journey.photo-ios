import Foundation

/// AI の答えた名前を、公開の観光スポットに突き合わせる表（2026-12-26）。**迷えば出さない。**
///
/// - 丸ごと同じ名前だけ（含む、似ている、地図にある、では出さない）。そろえ方はサーバーの測る道具（`photo-place-score.ts` の `norm`）と同じ
/// - 当たりが1件でも、AI の答えた国や地域と食い違えば落とす（「独立広場」ウクライナ → マレーシア、鎌倉の「長谷寺」→ 奈良）
/// - 日本の名前で見つかれば英語名は見ない（「Jindaiji」は深大寺と甚大寺の2か所）。英語名で当てるのは、地域まで合うときだけ
/// - 地域が書いていない、読めないときは、その名前の所が台帳に1件だけで、どこにでもある名前（`isCommon`）でないときだけ
/// - 1つに決まらなければ1つも出さない（同じ名前を2枚並べない）
struct PhotoPlaceNames: Sendable {

    let spots: [OfficialSpot]
    private let owners: [String: [Int]]
    private let regions: [Region]
    private let japan: JapanAreas
    /// 国ごとの、台帳にある地域の名前（日本の外）
    private let abroadStems: [String: Set<String>]

    /// 観光スポットの国と地域（比べる形）
    private struct Region: Sendable {
        let country: String
        /// 日本の外の州や市（語尾を外した形）
        var stems: Set<String> = []
        /// 日本の県と市
        var japan = JapanAreas.Said()
    }

    private enum Fit { case agrees, unknown, conflicts }

    init(index: [OfficialSpot], aliases: [String: [String]], offices: [MunicipalOffices.Entry] = MunicipalOffices.bundled) {
        spots = index.filter { !$0.isDraft }
        japan = JapanAreas(offices: offices, spots: spots)
        var owners: [String: [Int]] = [:]
        var stems: [String: Set<String>] = [:]
        var regions: [Region] = []
        for (i, spot) in spots.enumerated() {
            let bare = spot.name.replacingOccurrences(of: #"[（(].*?[）)]"#, with: "", options: .regularExpression)
            let names = [spot.name, bare, spot.nameEn ?? ""] + (aliases[spot.slug] ?? []) + (spot.aliases?.value ?? [])
            for key in Set(names.map(Self.key)) where !key.isEmpty { owners[key, default: []].append(i) }

            let country = spot.isAbroad ? Self.country(spot.region?.country ?? "") : Self.homeKey
            var region = Region(country: country)
            if spot.isAbroad {
                region.stems = Set([spot.region?.prefecture, spot.region?.city].compactMap { $0 }.flatMap(Self.stems))
                stems[country, default: []].formUnion(region.stems)
            } else {
                region.japan = japan.read((spot.region?.prefecture ?? "") + (spot.region?.city ?? ""))
            }
            regions.append(region)
        }
        self.owners = owners
        self.regions = regions
        abroadStems = stems
    }

    // MARK: 突き合わせ

    /// 当たった観光スポット（AI の自信の順）
    func match(_ answers: [PhotoPlaceReply.Candidate]) -> [OfficialSpot] {
        var seen = Set<Int>()
        return Array(answers.compactMap(index(of:)).filter { seen.insert($0).inserted }.map { spots[$0] }.prefix(PlaceCandidates.limit))
    }

    private func index(of answer: PhotoPlaceReply.Candidate) -> Int? {
        let byName = owners[Self.key(answer.name)] ?? []
        if let hit = only(byName, answer, name: answer.name) { return hit }
        // 日本の名前で見つかって決まらなかった所は、全部が食い違うときだけ英語名を見る
        guard byName.allSatisfy({ fit($0, answer) == .conflicts }) else { return nil }
        let agreed = (owners[Self.key(answer.nameEn)] ?? []).filter { fit($0, answer) == .agrees }
        return agreed.count == 1 ? agreed[0] : nil
    }

    private func only(_ hits: [Int], _ answer: PhotoPlaceReply.Candidate, name: String) -> Int? {
        let agreed = hits.filter { fit($0, answer) == .agrees }
        if !agreed.isEmpty { return agreed.count == 1 ? agreed[0] : nil }
        guard hits.count == 1, fit(hits[0], answer) == .unknown, !Self.isCommon(name) else { return nil }
        return hits[0]
    }

    /// AI の答えた国と地域に、観光スポットの場所が合うか
    private func fit(_ i: Int, _ answer: PhotoPlaceReply.Candidate) -> Fit {
        let region = regions[i]
        let area = Self.key(answer.area)
        let said = Self.country(answer.country)
        if !said.isEmpty {
            // 香港、マカオ、台湾は、国に「中国」と答えることがある
            let within = said == "中国" && ["香港", "マカオ", "台湾"].contains(region.country) && area.contains(region.country)
            guard said == region.country || within else { return .conflicts }
        }
        let home = said.isEmpty || said == Self.homeKey ? japan.read(answer.area) : JapanAreas.Said()
        if region.country == Self.homeKey { return Self.fit(region.japan, home) }
        // 国が無く、地域が日本のどこか
        if said.isEmpty, !home.isEmpty { return .conflicts }
        guard !area.isEmpty else { return .unknown }
        if region.stems.contains(where: area.contains) { return .agrees }
        // 同じ国の、ほかの地域の名前
        let others = abroadStems[region.country] ?? []
        return others.contains(where: area.contains) ? .conflicts : .unknown
    }

    private static func fit(_ spot: JapanAreas.Said, _ said: JapanAreas.Said) -> Fit {
        if said.isEmpty { return .unknown }
        if !said.cities.isEmpty, !spot.cities.isEmpty { return said.cities.isDisjoint(with: spot.cities) ? .conflicts : .agrees }
        let a = said.prefectures, b = spot.prefectures
        return a.isDisjoint(with: b) ? .conflicts : .agrees
    }

    // MARK: 名前のそろえ方

    /// 空白、記号、ラテン字の点を落とし、大小と全角半角をそろえる。日本語の濁点は残す（「カラス」と「ガラス」は別）
    static func key(_ name: String) -> String {
        let bare = String(String.UnicodeScalarView(
            name.decomposedStringWithCompatibilityMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }))
        return bare.precomposedStringWithCompatibilityMapping.lowercased()
            .filter { $0.unicodeScalars.contains { $0.properties.isAlphabetic || $0.properties.numericType == .decimal } }
    }

    private static let homeKey = "日本"

    /// 国の言い方のゆれを、台帳の書き方に
    private static let countries: [String: String] = [
        "日本国": "日本", "アメリカ合衆国": "アメリカ", "米国": "アメリカ", "英国": "イギリス", "イングランド": "イギリス",
        "スコットランド": "イギリス", "ウェールズ": "イギリス", "北アイルランド": "イギリス", "大韓民国": "韓国", "中華人民共和国": "中国",
        "中華民国": "台湾", "グルジア": "ジョージア", "チェコ共和国": "チェコ", "南アフリカ共和国": "南アフリカ", "バチカン": "バチカン市国",
        "uae": "アラブ首長国連邦", "トルコ共和国": "トルコ", "テュルキエ": "トルコ", "オランダ王国": "オランダ", "ベトナム社会主義共和国": "ベトナム",
    ]
    static func country(_ name: String) -> String {
        let key = key(name)
        return key.isEmpty ? "" : Self.key(countries[key] ?? key)
    }

    /// 日本の外の州や市の、比べる形（かっこ書きと語尾を外す）。1字の名前は当てにしない
    private static func stems(_ name: String) -> [String] {
        name.replacingOccurrences(of: #"[（(].*?[）)]"#, with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: "/、,")).map { piece in
                let full = key(piece)
                guard let suffix = suffixes.first(where: { full.hasSuffix($0) && full.count - $0.count >= 2 }) else { return full }
                return String(full.dropLast(suffix.count))
            }.filter { $0.count >= 2 }
    }
    private static let suffixes = ["特別市", "広域市", "自治州", "特別自治道", "準州", "地方", "地域", "州", "県", "省", "市", "区", "郡", "道", "府"]

    // MARK: どこにでもある名前

    /// 種類の言葉を外すと、ほとんど残らない名前（独立広場、中央市場、清水寺、St. Nicholas Cathedral）。ほかの町にも同じ名前がある
    static func isCommon(_ name: String) -> Bool {
        let words = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if let first = words.first, words.allSatisfy({ $0.allSatisfy(\.isASCII) }) {
            return ["st", "saint", "san", "santa", "santo", "holy", "our"].contains(first) || words.allSatisfy(commonWords.contains)
        }
        var rest = key(name)
        if ["聖", "サン", "サンタ", "セント"].contains(where: rest.hasPrefix) { return true }
        var cut = false
        while let kind = kinds.first(where: rest.hasSuffix) {
            rest = String(rest.dropLast(kind.count))
            cut = true
        }
        return rest.isEmpty || (cut && rest.count <= 2) || commonHeads.contains(rest)
    }

    /// 長い言葉が先（「八幡神社」の「神社」より「八幡」まで落とす）
    private static let kinds = ["広場", "中央市場", "市場", "マーケット", "旧市街", "大聖堂", "聖堂", "教会", "修道院", "寺院", "寺", "院", "稲荷神社",
                                "八幡神社", "八幡宮", "天満宮", "神社", "神宮", "大社", "宮", "モスク", "自然公園", "森林公園", "公園", "パーク", "庭園",
                                "植物園", "動物園", "水族館", "宮殿", "城跡", "城址", "城", "橋", "ブリッジ", "塔", "タワー", "門", "博物館", "美術館",
                                "図書館", "劇場", "市庁舎", "庁舎", "記念館", "記念碑", "時計塔", "灯台", "展望台", "墓地", "遺跡", "港", "ビーチ",
                                "海岸", "海水浴場", "湖", "池", "滝", "山", "岳", "島", "岬", "浜", "川", "駅", "温泉", "通り", "街道", "町", "村",
                                "センター", "スクエア", "タウン"].sorted { $0.count > $1.count }
    private static let commonHeads: Set<String> = ["中央", "独立", "自由", "共和国", "革命", "勝利", "国立", "市立", "王立", "国民", "歴史", "民族",
                                                   "国立歴史", "セントラル", "チャイナ", "チャイナタウン", "中華街", "オールド", "旧", "新", "大", "グランド"]
    private static let commonWords: Set<String> = [
        "the", "of", "and", "a", "central", "market", "old", "new", "town", "city", "hall", "square", "independence", "liberty", "freedom",
        "republic", "revolution", "victory", "cathedral", "church", "temple", "shrine", "mosque", "great", "grand", "national", "museum",
        "history", "art", "gallery", "park", "garden", "gardens", "botanical", "zoo", "bridge", "tower", "castle", "palace", "royal", "gate",
        "chinatown", "main", "street", "station", "port", "harbor", "harbour", "beach", "lake", "island", "hill", "mountain", "clock",
        "lighthouse", "people", "s", "memorial", "monument", "library", "opera", "house", "theatre", "theater", "fort", "wall", "walls",
    ]
}

/// 日本の県と市区町村の読み取り（「神奈川県 鎌倉市」「調布」「京都市左京区」「木曽郡大桑村」）
struct JapanAreas: Sendable {

    struct Said: Sendable {
        var prefectures: Set<String> = []
        /// 「県/市」。政令市の区は市まで
        var cities: Set<String> = []
        var isEmpty: Bool { prefectures.isEmpty }
    }

    /// 市区町村の名前 → その名前の市区町村のある県
    private var full: [String: Set<String>] = [:]
    private var longest = 0
    private static let separators = CharacterSet(charactersIn: " 　、,・/()")

    init(offices: [MunicipalOffices.Entry], spots: [OfficialSpot]) {
        for office in offices { add(office.name, in: office.prefecture) }
        // 台帳にあって表に無い市
        for spot in spots where !spot.isAbroad {
            guard let prefecture = spot.region?.prefecture, RegionList.prefectures.contains(prefecture), let city = spot.region?.city else { continue }
            for name in city.components(separatedBy: Self.separators) { add(name, in: prefecture) }
        }
    }

    private mutating func add(_ raw: String, in prefecture: String) {
        var name = MunicipalOffices.normalized(raw)
        if full[name] == nil, let county = name.firstIndex(of: "郡"), county != name.startIndex,
           name.last == "町" || name.last == "村" { name = String(name[name.index(after: county)...]) }
        // 政令市の区は、市まで
        if name.last == "区", let city = name.firstIndex(of: "市") { name = String(name[...city]) }
        guard name.count >= 2, let tail = name.last, "市区町村".contains(tail) else { return }
        full[name, default: []].insert(prefecture)
        longest = max(longest, name.count)
    }

    func read(_ area: String) -> Said {
        var said = Said()
        var found: [(name: String, prefectures: Set<String>)] = []
        for piece in area.precomposedStringWithCompatibilityMapping.components(separatedBy: Self.separators) {
            var rest = MunicipalOffices.normalized(piece)
            if let prefecture = RegionList.prefectures.first(where: { rest.hasPrefix($0) }) {
                said.prefectures.insert(prefecture)
                rest = String(rest.dropFirst(prefecture.count))
            } else if let prefecture = RegionList.prefectures.first(where: { $0 != "北海道" && String($0.dropLast()) == rest }) {
                said.prefectures.insert(prefecture)
                rest = ""
            }
            guard !rest.isEmpty else { continue }
            if let city = city(at: rest) ?? rest.firstIndex(of: "郡").flatMap({ city(at: String(rest[rest.index(after: $0)...])) }) {
                found.append((city, full[city] ?? []))
            } else if rest.count >= 2 {
                // 語尾の無い名前（「調布」）。市、区、町、村のどれでもよい
                for name in "市区町村".map({ rest + String($0) }) { if let all = full[name] { found.append((name, all)) } }
            }
        }
        for (name, all) in found {
            let inside = said.prefectures.isEmpty ? all : all.intersection(said.prefectures)
            said.cities.formUnion(inside.map { "\($0)/\(name)" })
        }
        if said.prefectures.isEmpty { said.prefectures = Set(said.cities.compactMap { $0.split(separator: "/").first.map(String.init) }) }
        return said
    }

    /// 頭にある市区町村（いちばん長い名前）
    private func city(at text: String) -> String? {
        for length in stride(from: min(longest, text.count), through: 2, by: -1) {
            let head = String(text.prefix(length))
            if full[head] != nil { return head }
        }
        return nil
    }
}
