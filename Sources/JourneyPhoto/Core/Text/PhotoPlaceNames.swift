import Foundation

/// AI の答えた名前を、公開の観光スポットに突き合わせる表（2026-12-26）。**迷えば出さない。**
///
/// - 丸ごと同じ名前だけ（含む、似ている、地図にある、では出さない）。そろえ方はサーバーの測る道具（`photo-place-score.ts` の `norm`）と同じ。
///   台帳に無ければ、決まった書き方のゆれだけをそろえて見る（`loose`）
/// - 当たりが1件でも、AI の答えた国や地域と食い違えば落とす（「独立広場」ウクライナ → マレーシア、鎌倉の「長谷寺」→ 奈良）。
///   食い違いと言えるのは、同じ段（市どうし、州どうし、県どうし）で違う時だけ。段が違う、台帳に書いていない時は「分からない」
/// - 日本の名前で見つかれば英語名は見ない（「Jindaiji」は深大寺と甚大寺の2か所）。日本の所を英語名で当てるのは、地域まで合うときだけ
/// - 地域が分からないときは、食い違わない所が1件だけで、どこにでもある名前（`isCommon`）でないときだけ
/// - 1つに決まらなければ1つも出さない（同じ名前を2枚並べない）
struct PhotoPlaceNames: Sendable {

    let spots: [OfficialSpot]
    private let owners: [String: [Int]]
    /// 書き方のゆれをそろえた名前（`loose`）から
    private let looseOwners: [String: [Int]]
    private let regions: [Region]
    private let japan: JapanAreas
    /// 国ごとの、台帳にある地域の名前と、その段（日本の外）
    private let abroad: [String: [String: Set<AbroadAreas.Level>]]
    /// 国と県が同じ名前の国（シンガポール、マカオ、香港、バチカン市国）。国が合えば地域も合う
    private let cityStates: Set<String>

    /// 観光スポットの国と地域（比べる形）
    private struct Region: Sendable {
        let country: String
        /// 日本の外の、段ごとの地域の名前
        var abroad: [AbroadAreas.Level: Set<String>] = [:]
        /// 日本の県と市
        var japan = JapanAreas.Said()
    }

    private enum Fit {
        case agrees, unknown, conflicts
        /// 国が違う
        case abroad
    }

    init(index: [OfficialSpot], aliases: [String: [String]], offices: [MunicipalOffices.Entry] = MunicipalOffices.bundled) {
        spots = index.filter { !$0.isDraft }
        japan = JapanAreas(offices: offices, spots: spots)
        var owners: [String: [Int]] = [:]
        var regions: [Region] = []
        for (i, spot) in spots.enumerated() {
            let bare = spot.name.replacingOccurrences(of: #"[（(].*?[）)]"#, with: "", options: .regularExpression)
            let names = [spot.name, bare, spot.nameEn ?? ""] + (aliases[spot.slug] ?? []) + (spot.aliases?.value ?? [])
            for key in Set(names.map(Self.key)) where !key.isEmpty { owners[key, default: []].append(i) }

            let country = spot.isAbroad ? Self.country(spot.region?.country ?? "") : Self.homeKey
            var region = Region(country: country)
            if spot.isAbroad {
                region.abroad = AbroadAreas.levels(prefecture: spot.region?.prefecture, city: spot.region?.city, country: country)
            } else {
                region.japan = japan.read((spot.region?.prefecture ?? "") + (spot.region?.city ?? ""))
            }
            regions.append(region)
        }
        self.owners = owners
        looseOwners = Dictionary(owners.map { (Self.loose($0.key), $0.value) }, uniquingKeysWith: { Array(Set($0 + $1)) })
        self.regions = AbroadAreas.filled(regions, keyPath: \.abroad) { $0.country }
        abroad = Dictionary(grouping: self.regions.filter { !$0.abroad.isEmpty }, by: \.country).mapValues { rows in
            var levels: [String: Set<AbroadAreas.Level>] = [:]
            for row in rows { for (level, names) in row.abroad { for name in names { levels[name, default: []].insert(level) } } }
            return levels
        }
        cityStates = Set(spots.filter(\.isAbroad).compactMap { spot in
            let country = Self.country(spot.region?.country ?? "")
            return Self.key(spot.region?.prefecture ?? "") == country ? country : nil
        })
    }

    // MARK: 突き合わせ

    /// 当たった観光スポット（AI の自信の順）
    func match(_ answers: [PhotoPlaceReply.Candidate]) -> [OfficialSpot] {
        var seen = Set<Int>()
        return Array(answers.compactMap(index(of:)).filter { seen.insert($0).inserted }.map { spots[$0] }.prefix(PlaceCandidates.limit))
    }

    /// 名前は同じだが、地域が食い違う、または1つに決まらなくて出さなかった所（AI の自信の順）。
    /// 🔴 **このままでは出さない。** 同じ日の写真が近くにあるときだけ候補にする（`PlaceCandidates.fromAI`）。
    /// 国が違う所と、どこにでもある名前で地域が食い違う所（鎌倉の「長谷寺」と奈良）は入れない
    func sameNames(_ answers: [PhotoPlaceReply.Candidate]) -> [OfficialSpot] {
        var seen = Set<Int>()
        let hits = answers.filter { index(of: $0) == nil }.flatMap { answer -> [Int] in
            let key = Self.key(answer.name), common = Self.isCommon(answer.name)
            let named = (owners[key] ?? []) + (looseOwners[Self.loose(key)] ?? [])
            return (named.isEmpty ? owners[Self.key(answer.nameEn)] ?? [] : named).filter { i in
                switch fit(i, answer) {
                case .agrees, .unknown: return true
                case .conflicts: return !common
                case .abroad: return false
                }
            }
        }
        return hits.filter { seen.insert($0).inserted }.map { spots[$0] }
    }

    private func index(of answer: PhotoPlaceReply.Candidate) -> Int? {
        let key = Self.key(answer.name)
        let byName = owners[key] ?? looseOwners[Self.loose(key)] ?? []
        if let hit = only(byName, answer, name: answer.name) { return hit }
        // 日本の名前で見つかって決まらなかった所は、全部が食い違うときだけ、書き方のゆれと英語名を見る
        guard byName.allSatisfy({ [.conflicts, .abroad].contains(fit($0, answer)) }) else { return nil }
        let varied = (looseOwners[Self.loose(key)] ?? []).filter { fit($0, answer) == .agrees }
        if !varied.isEmpty { return varied.count == 1 ? varied[0] : nil }
        let byEnglish = owners[Self.key(answer.nameEn)] ?? []
        let agreed = byEnglish.filter { fit($0, answer) == .agrees }
        if !agreed.isEmpty { return agreed.count == 1 ? agreed[0] : nil }
        // 日本の外の英語名は、つづりの違う別の所と重なりにくい。名前が台帳に無ければ、同じ名前と見る。
        // 国の無い答えでは見ない（「Córdoba」はスペインとアルゼンチン、「Trujillo」はスペインとペルー）
        guard byName.isEmpty, !Self.key(answer.country).isEmpty, byEnglish.allSatisfy({ regions[$0].country != Self.homeKey }) else { return nil }
        return only(byEnglish, answer, name: answer.nameEn)
    }

    private func only(_ hits: [Int], _ answer: PhotoPlaceReply.Candidate, name: String) -> Int? {
        let agreed = hits.filter { fit($0, answer) == .agrees }
        if !agreed.isEmpty { return agreed.count == 1 ? agreed[0] : nil }
        // その国に、同じ名前の所が1件だけのとき
        let there = hits.filter { fit($0, answer) != .abroad }
        return there.count == 1 && fit(there[0], answer) == .unknown && !Self.isCommon(name) ? there[0] : nil
    }

    /// AI の答えた国と地域に、観光スポットの場所が合うか
    private func fit(_ i: Int, _ answer: PhotoPlaceReply.Candidate) -> Fit {
        let region = regions[i]
        let area = Self.key(answer.area)
        // 国が空で、地域に国の名前だけを書いた答え（「シンガポール」）
        let written = Self.country(answer.country), named = Self.country(answer.area)
        let said = written.isEmpty && (named == Self.homeKey || abroad[named] != nil) ? named : written
        if !said.isEmpty {
            guard said == region.country || Self.writtenAsChina(said, area: area).contains(region.country) else { return .abroad }
        }
        let home = said.isEmpty || said == Self.homeKey ? japan.read(answer.area) : JapanAreas.Said()
        if region.country == Self.homeKey { return Self.fit(region.japan, home) }
        // 国が無く、地域が日本のどこか
        if said.isEmpty, !home.isEmpty { return .abroad }
        let answered = AbroadAreas.read(area, in: abroad[region.country] ?? [:])
        if answered.contains(where: { name, levels in levels.contains { region.abroad[$0]?.contains(name) == true } }) { return .agrees }
        // 読めた名前の、どの段でも、こちらの地域と違う
        let differs = answered.contains { _, levels in levels.allSatisfy { region.abroad[$0] != nil } }
        if differs { return .conflicts }
        return !said.isEmpty && cityStates.contains(region.country) ? .agrees : .unknown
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

    /// 書き方のゆれ（「白糸ノ滝」と「白糸の滝」、「ヴィクトリア」と「ビクトリア」、長音の有無）をそろえる。
    /// そのままの名前が台帳に無いか、全部が食い違うときだけ使う。`key` を通した名前に掛ける
    static func loose(_ key: String) -> String {
        var out = key
        for (a, b) in [("ヴァ", "バ"), ("ヴィ", "ビ"), ("ヴェ", "ベ"), ("ヴォ", "ボ"), ("ヴ", "ブ"), ("ー", ""), ("ヶ", "ケ"), ("ノ", "の")] {
            out = out.replacingOccurrences(of: a, with: b)
        }
        return out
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

    /// 香港、マカオ、台湾は、国に「中国」と答えることがある。`said` が「中国」のとき、地域の字にあるそれらの名前（どちらもそろえた形）
    static func writtenAsChina(_ said: String, area: String) -> [String] {
        said == "中国" ? ["香港", "マカオ", "台湾"].filter(area.contains) : []
    }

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
            // 「白糸の滝」は「白糸」
            if rest.last == "の" || rest.last == "ノ" { rest.removeLast() }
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

/// 日本の外の州、県、市の読み取り。台帳の地域の欄は、国によって州のことも県のこともある
enum AbroadAreas {

    /// 地域の段。違う段の名前は比べない（「セビリア県」と「アンダルシア州」は食い違いではない）
    enum Level: Hashable, Sendable {
        /// 州、地域圏、地方
        case state
        /// 県、省、道と、そこに並ぶ大きな市
        case province
        /// 語尾の無い地域（イングランド、首都圏）
        case plain
        case city
    }

    private static let states = ["自治州", "準州", "地域圏", "地方", "地域", "州"]
    private static let provinces = ["特別自治道", "特別自治市", "特別市", "広域市", "直轄市", "自治区", "県", "省", "市", "郡", "道", "府", "区"]
    private static let suffixes = (states.map { ($0, Level.state) } + provinces.map { ($0, .province) }).sorted { $0.0.count > $1.0.count }

    /// 台帳の1行の地域。国と同じ名前は地域に数えない
    static func levels(prefecture: String?, city: String?, country: String) -> [Level: Set<String>] {
        var found: [Level: Set<String>] = [:]
        for piece in pieces(prefecture) {
            let (name, level) = cut(PhotoPlaceNames.key(piece))
            if counts(name, in: country) { found[level ?? .plain, default: []].insert(name) }
        }
        for piece in pieces(city) {
            let name = cut(PhotoPlaceNames.key(piece)).name
            if counts(name, in: country) { found[.city, default: []].insert(name) }
            // 「シティ・オブ・ロンドン」は「ロンドン」とも読む
            let words = piece.components(separatedBy: CharacterSet(charactersIn: "・＝"))
            if words.count > 1, let last = words.last.map(PhotoPlaceNames.key), last.count >= 3, counts(last, in: country) {
                found[.city, default: []].insert(last)
            }
        }
        return found
    }

    private static func counts(_ name: String, in country: String) -> Bool {
        name.count >= 2 && name != country && name != cut(country).name
    }

    private static func pieces(_ name: String?) -> [String] {
        (name ?? "").replacingOccurrences(of: #"[（(].*?[）)]"#, with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: "/、,"))
    }

    /// 語尾を外した名前と、その語尾の段。外すと1字になる名前は外さない
    private static func cut(_ key: String) -> (name: String, level: Level?) {
        for (suffix, level) in suffixes where key.hasSuffix(suffix) && key.count - suffix.count >= 2 {
            return (String(key.dropLast(suffix.count)), level)
        }
        return (key, nil)
    }

    /// 書いていない段を、同じ国の同じ市（や県）の行から補う。行によって違う名前が書いてあれば補わない
    static func filled<Row>(_ rows: [Row], keyPath: WritableKeyPath<Row, [Level: Set<String>]>, country: (Row) -> String) -> [Row] {
        var known: [String: [Level: Set<Set<String>>]] = [:]
        func places(_ row: Row) -> [String] {
            [Level.city, .province].flatMap { level in (row[keyPath: keyPath][level] ?? []).map { "\(country(row))/\(level)/\($0)" } }
        }
        for row in rows {
            for place in places(row) { for (level, names) in row[keyPath: keyPath] { known[place, default: [:]][level, default: []].insert(names) } }
        }
        return rows.map { row in
            var next = row
            for place in places(row) {
                for (level, all) in known[place] ?? [:] where level != .city && all.count == 1 && next[keyPath: keyPath][level] == nil {
                    next[keyPath: keyPath][level] = all.first
                }
            }
            return next
        }
    }

    /// AI の答えた地域（そろえた形）に入っている、台帳の地域の名前と、読める段。長い名前の一部は読まない（「ニューヨーク」の「ヨーク」）
    static func read(_ area: String, in known: [String: Set<Level>]) -> [(name: String, levels: Set<Level>)] {
        let hits = known.keys.filter(area.contains)
        return hits.filter { name in !hits.contains { $0 != name && $0.contains(name) } }.map { name in
            // 「マラガ県」と書いてあれば、市の「マラガ」とは読まない
            let rest = area.range(of: name).map { area[$0.upperBound...] } ?? ""
            let written = suffixes.first { rest.hasPrefix($0.0) }?.0
            let all = known[name] ?? []
            guard let written, written != "市" else { return (name, all) }
            let level: Level = states.contains(written) ? .state : .province
            return (name, all.contains(level) ? [level] : all)
        }
    }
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
