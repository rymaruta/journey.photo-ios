import Foundation

/// 「AI に聞く」の地名。観光スポットの地域（国、県、市町村）で絞る
struct AskPlace: Equatable, Sendable {
    enum Area: Equatable, Sendable {
        /// 県（海外は州や県）の名前
        case prefectures(Set<String>)
        /// 「県|市町村」。県が書かれていない市町村名が2つの県にあれば、両方
        case cities(Set<String>)
        case countries(Set<String>)
        case abroad
        case domestic
        /// どれか（「東京と横浜」の、県と別の県の市）
        indirect case any([Area])
        /// その国の中だけ（「カナダのビクトリア」。同じ字の州がオーストラリアにある）
        indirect case within(Set<String>, Area)

        func contains(_ spot: OfficialSpot) -> Bool {
            let r = spot.region
            switch self {
            case .prefectures(let names): return names.contains(r?.prefecture ?? "")
            case .cities(let keys): return keys.contains(AskPlace.cityKey(r))
            case .countries(let names): return names.contains(r?.country ?? "")
            case .abroad: return spot.isAbroad
            case .domestic: return !spot.isAbroad
            case .any(let areas): return areas.contains { $0.contains(spot) }
            case .within(let names, let area): return names.contains(r?.country ?? "") && area.contains(spot)
            }
        }
    }
    /// 読み取りの札に出す字（台帳の綴り）
    let label: String
    let area: Area
    /// 市の欄は違うが、名前がこの都市の字で始まる所の「県|市」。この都市に合う所が無いときだけ見る（`AskAbroad`）
    var namesakes: Set<String> = []

    func contains(_ spot: OfficialSpot) -> Bool { area.contains(spot) }

    /// この地名が、もう1つの地名にすっかり入るか（「石川以外」は、前の「金沢」も外す）
    func isInside(_ other: AskPlace) -> Bool {
        if area == other.area { return true }
        switch (area, other.area) {
        case (.cities(let c), .prefectures(let p)): return c.allSatisfy { p.contains(Self.prefecture(ofKey: $0)) }
        case (.cities(let a), .cities(let b)): return a.isSubset(of: b)
        case (.prefectures(let a), .prefectures(let b)): return a.isSubset(of: b)
        default: return false
        }
    }

    /// 観光スポットのある市（海外は町）と、県（海外は国）。1つに決まらなければ nil。政令市は区ではなく市まで
    static func home(of spots: [OfficialSpot], in all: [OfficialSpot]) -> (town: AskPlace?, wide: AskPlace)? {
        guard let first = spots.first?.region, let country = first.country ?? (first.prefecture == nil ? nil : "日本") else { return nil }
        let abroad = spots[0].isAbroad
        guard let name = abroad ? country : first.prefecture, !name.isEmpty,
              spots.allSatisfy({ $0.isAbroad == abroad && (abroad ? $0.region?.country : $0.region?.prefecture) == name }) else { return nil }
        let wide = AskPlace(label: name, area: abroad ? .countries([name]) : .prefectures([name]))
        func town(_ s: OfficialSpot) -> String? {
            guard let c = s.region?.city, !c.isEmpty else { return nil }
            guard !abroad, c.hasSuffix("区"), let r = c.dropFirst().range(of: "市") else { return c }
            return String(c[..<r.upperBound])
        }
        guard let city = town(spots[0]), spots.allSatisfy({ town($0) == city }) else { return (nil, wide) }
        let keys = Set(all.filter { wide.contains($0) && town($0) == city }.map { cityKey($0.region) })
        return (AskPlace(label: city, area: abroad ? .within([name], .cities(keys)) : .cities(keys)), wide)
    }

    static func prefecture(ofKey key: String) -> String { String(key.split(separator: "|", omittingEmptySubsequences: false)[0]) }

    static func cityKey(_ r: OfficialSpot.Region?) -> String { "\(r?.prefecture ?? "")|\(r?.city ?? "")" }
}

/// 観光スポットの名前と地名を、質問の字から引く索引。**名前と地域だけ**（案内の文は入れない）なので、
/// 索引の行だけでも作れて、詳細を重ねても作り直さない。
///
/// 2026-12-22 判断: 前は「質問を助詞で切ったかけらが、名前か市の名前のどこかに入っていれば当たり」で、
/// 「パリ」が「スパリゾート」に、「富士山」が富士市に当たっていた。質問の字の並びを長い名前から順に引き、
/// 片仮名、漢字の語の途中では当てない
struct AskSpotIndex: Sendable {

    /// 名前 → 行の番号
    let names: [String: [Int]]
    /// 空白で区切った名前（「京都 島原」）を、空白ごと打った字 → 行の番号。`names` は空白を除いた字で引くので、空白ごと打つと外れる。
    /// `names` に足さず分けておく（足すと「Eiffel Tower」に別の所が混ざる）
    let spaced: [String: [Int]]
    /// 地名 → 場所
    let places: [String: AskPlace]
    /// 名前の読み（ひらがな）→ 行の番号
    let readings: [String: [Int]]
    /// 地名の読み（ひらがな）→ 場所
    let kanaPlaces: [String: AskPlace]
    /// 海外の地名の字（`AskAbroad.allows` を通す）
    let abroad: Set<String>
    let longest: Int
    /// 名前 → 台帳の綴り（引く字と違うものだけ。「eiffeltower」→「Eiffel Tower」）
    let written: [String: String]
    /// 名の通った所（`AskTypo.knownFame`）の、正式な名前を引く字 → 行の番号。空白とかっこで区切られた名前（「東大寺（奈良公園）」）は、その1つずつも
    let wellKnown: [String: [Int]]
    /// 打ち間違いを比べる相手（`AskTypo`。初めて要るときに作る）
    let typoTargets = AskTypo.Targets()

    init(_ spots: [OfficialSpot]) {
        var names: [String: [Int]] = [:]
        var written: [String: String] = [:]
        var prefectures: [String: Set<String>] = [:]
        var countries: [String: Set<String>] = [:]
        /// 地名の字 → (県|市町村, 市か)
        var cities: [String: [(key: String, isCity: Bool)]] = [:]
        var cityNames: [String: String] = [:]
        var seenCity = Set<String>()
        /// 名前の一部だけの字（「軽井沢 雲場池」の「軽井沢」）
        var partial = Set<String>()
        func add(_ raw: String, _ i: Int) {
            let k = Self.key(raw)
            guard k.count >= 2 else { return }
            if names[k]?.contains(i) != true { names[k, default: []].append(i) }
            if k != raw, written[k] == nil { written[k] = raw }
        }
        for (i, s) in spots.enumerated() {
            for name in [s.name] + (s.aliases?.value ?? []) + [s.nameEn].compactMap({ $0 }) {
                add(name, i)
                partial.remove(Self.key(name))
                // 「金沢駅 鼓門ともてなしドーム」は「金沢駅」、「東大寺（奈良公園）」は「東大寺」と「奈良公園」でも引ける
                // 「富士山（秋田県）」のように地名で区別した名前は、かっこの外だけでは引かない（よく知られた別の所のことが多い）
                guard name.contains(where: { " 　（(".contains($0) }) else { continue }
                if name.range(of: "[（(][^（()）]*[県府都市町村][)）]", options: .regularExpression) != nil { continue }
                for part in name.components(separatedBy: CharacterSet(charactersIn: " 　（）()")) where part.count >= 3 && part != name {
                    if part.unicodeScalars.allSatisfy(\.isASCII) { continue }
                    if names[Self.key(part)] == nil { partial.insert(Self.key(part)) }
                    add(part, i)
                }
            }
            guard let r = s.region else { continue }
            if let c = r.country, !c.isEmpty, c != "日本" { countries[Self.key(c), default: []].insert(c) }
            if s.isAbroad { continue }
            if let p = r.prefecture, !p.isEmpty {
                prefectures[Self.key(p), default: []].insert(p)
                let short = TripAIDestination.prefectureShort(p)
                if short.count >= 2 { prefectures[Self.key(short), default: []].insert(p) }
            }
            if let c = r.city, !c.isEmpty, seenCity.insert(AskPlace.cityKey(r)).inserted {
                let full = AskPlace.cityKey(r)
                for k in TripAIDestination.cityKeys(c) where k.count >= 2 {
                    // 市の名前まで書かないと、ふつうの言葉と区別できない短い名前
                    if Self.ordinaryWords.contains(k) { continue }
                    if k.count < 4, k.unicodeScalars.allSatisfy(SearchSentence.isHiragana), k == c.dropLast() , k.count < 3 || k == "みどり" { continue }
                    cities[Self.key(k), default: []].append((full, c.contains("市") || c.hasSuffix("区")))
                }
                cityNames[full] = c
            }
        }

        var places: [String: AskPlace] = [:]
        for (k, rows) in cities {
            // 「高山」は岐阜県高山市と群馬県高山村。市があれば市だけ
            let strong = rows.contains { $0.isCity } ? rows.filter(\.isCity) : rows
            let keys = Set(strong.map(\.key))
            let labels = Set(keys.compactMap { cityNames[$0] })
            places[k] = AskPlace(label: labels.count == 1 ? labels.first! : k, area: .cities(keys))
        }
        // 市の名前より広く使われる土地の名前（「伊豆」は伊豆市だけではない）
        for (word, prefecture, towns) in Self.lands {
            let keys = cityNames.filter { key, name in key.hasPrefix(prefecture + "|") && towns.contains { name.contains($0) } }.map(\.key)
            if !keys.isEmpty { places[word] = AskPlace(label: word, area: .cities(Set(keys))) }
        }
        for (k, v) in prefectures {
            // 同じ字の市があっても、県を先に（「京都」「大阪」「広島」）
            places[k] = AskPlace(label: v.count == 1 ? v.first! : k, area: .prefectures(v))
        }
        // 海外の都市と州。日本に同じ字の地名（松山、松江）があれば、そちら
        var abroad = Set(countries.keys).union(["海外", "外国"])
        for (k, v) in AskAbroad.places(spots) where places[k] == nil {
            places[k] = v
            abroad.insert(k)
        }
        for (k, v) in countries { places[k] = AskPlace(label: v.first ?? k, area: .countries(v)) }
        for (words, label, names) in Self.regions {
            for w in words { places[w] = AskPlace(label: label, area: .prefectures(Set(names))) }
        }
        for (word, country) in Self.countryNames where countries[country] != nil {
            places[word] = AskPlace(label: country, area: .countries([country]))
            abroad.insert(word)
        }
        for w in ["海外", "外国", "国外"] { places[w] = AskPlace(label: "海外", area: .abroad) }
        for w in ["国内", "日本国内"] { places[w] = AskPlace(label: "国内", area: .domestic) }
        for k in names.keys where places[k] != nil {
            // 「軽井沢 雲場池」の「軽井沢」は地名。「嵐山」は、埼玉の嵐山町より観光スポットの名前として書かれることの方が多い
            let isTown = cities[k].map { rows in !rows.contains { $0.isCity } } ?? false
            if !partial.contains(k), isTown, !Self.lands.contains(where: { $0.word == k }) { places[k] = nil } else if partial.contains(k) { names[k] = nil }
        }
        let kanaPlaces = AskKana.places.compactMapValues { places[$0] }
        let readings = Self.readings(of: spots, names: names)
        self.names = names
        let spaced = Dictionary(grouping: spots.indices.filter { spots[$0].name.contains(where: \.isWhitespace) }) { SearchSentence.fold(spots[$0].name).lowercased() }
        self.spaced = spaced
        self.places = places
        self.kanaPlaces = kanaPlaces
        self.readings = readings
        self.abroad = abroad
        self.written = written
        var wellKnown: [String: [Int]] = [:]
        for (i, s) in spots.enumerated() where (s.fame?.value ?? 0) >= AskTypo.knownFame {
            for part in Set([s.name] + s.name.components(separatedBy: CharacterSet(charactersIn: " 　（）()"))) {
                let k = Self.key(part)
                if k.count >= 3, names[k]?.contains(i) == true { wellKnown[k, default: []].append(i) }
            }
            // 平仮名で打った名前（「きよみずてら」）は、とりわけ名の通った所だけ（「だいせいどう」は大青島ではない）
            if (s.fame?.value ?? 0) >= AskTypo.famousFame, let reading = s.reading.map(Self.key), readings[reading]?.contains(i) == true { wellKnown[reading, default: []].append(i) }
        }
        self.wellKnown = wellKnown
        // いちばん長い名前は51字（ニュージーランドの丘）
        longest = min(max(names.keys.map(\.count).max() ?? 0, spaced.keys.map(\.count).max() ?? 0, 8), 64)
    }

    /// 名前の読み。「函館山 山頂展望台」（はこだてやま さんちょう…）は、名前と読みの区切りの数が同じなら「はこだてやま」でも引ける
    private static func readings(of spots: [OfficialSpot], names: [String: [Int]]) -> [String: [Int]] {
        var out: [String: [Int]] = [:]
        func add(_ raw: String, _ i: Int) {
            let k = key(raw)
            guard k.count >= 3, k.unicodeScalars.allSatisfy({ SearchSentence.isHiragana($0) || $0 == "ー" }), names[k] == nil,
                  out[k]?.contains(i) != true else { return }
            out[k, default: []].append(i)
        }
        let marks = CharacterSet(charactersIn: " 　（）()")
        for (i, s) in spots.enumerated() {
            guard let reading = s.reading else { continue }
            add(reading, i)
            let read = reading.components(separatedBy: marks).filter { !$0.isEmpty }
            let written = s.name.components(separatedBy: marks).filter { !$0.isEmpty }
            // 「厳島神社 大鳥居（宮島）」（いつくしまじんじゃ おおとりい）のように数が違うときは、頭の名前だけ
            if read.count >= 2, read.count != written.count, read[0].count >= 5, let first = written.first, names[key(first)]?.contains(i) == true { add(read[0], i) }
            guard read.count >= 2, read.count == written.count else { continue }
            for (part, kana) in zip(written, read) where kana.count >= 4 {
                // 「角館 武家屋敷通り」の「角館」は地名。名前の一部だけでも引ける字だけにする
                if names[key(part)]?.contains(i) == true { add(kana, i) }
            }
        }
        for (kana, name) in AskKana.otherReadings where out[kana] == nil { out[kana] = names[key(name)] }
        return out
    }

    /// 引くときの字（空白を除いて畳み、小文字に）
    static func key(_ raw: String) -> String {
        SearchSentence.fold(raw).lowercased().filter { !$0.isWhitespace }
    }

    /// 地名より、ふつうの言葉として書かれることの方が多い字（市や町まで書けば当たる）
    static let ordinaryWords: Set<String> = ["朝日", "日出", "高原", "湧水", "清水", "双葉", "日向", "あま", "いの", "むつ", "みどり", "中央", "平和", "大和"]

    /// 地方の名前
    static let regions: [(words: [String], label: String, prefectures: [String])] = [
        (["東北", "東北地方", "みちのく"], "東北", ["青森県", "岩手県", "宮城県", "秋田県", "山形県", "福島県"]),
        (["関東", "関東地方", "首都圏"], "関東", ["茨城県", "栃木県", "群馬県", "埼玉県", "千葉県", "東京都", "神奈川県"]),
        (["北関東"], "北関東", ["茨城県", "栃木県", "群馬県"]),
        (["甲信越"], "甲信越", ["山梨県", "長野県", "新潟県"]),
        (["信州"], "長野県", ["長野県"]),
        (["北陸", "北陸地方"], "北陸", ["富山県", "石川県", "福井県"]),
        (["東海", "東海地方"], "東海", ["岐阜県", "静岡県", "愛知県", "三重県"]),
        (["中部", "中部地方"], "中部", ["新潟県", "富山県", "石川県", "福井県", "山梨県", "長野県", "岐阜県", "静岡県", "愛知県"]),
        (["関西", "関西地方", "近畿", "近畿地方"], "関西", ["滋賀県", "京都府", "大阪府", "兵庫県", "奈良県", "和歌山県"]),
        (["中国地方"], "中国地方", ["鳥取県", "島根県", "岡山県", "広島県", "山口県"]),
        (["山陰", "山陰地方"], "山陰", ["鳥取県", "島根県"]),
        (["山陽", "山陽地方"], "山陽", ["岡山県", "広島県", "山口県"]),
        (["四国", "四国地方"], "四国", ["徳島県", "香川県", "愛媛県", "高知県"]),
        (["九州", "九州地方"], "九州", ["福岡県", "佐賀県", "長崎県", "熊本県", "大分県", "宮崎県", "鹿児島県"]),
    ]

    /// いくつもの市町村にまたがる土地の名前
    static let lands: [(word: String, prefecture: String, towns: [String])] = [
        ("伊豆", "静岡県", ["伊豆", "下田", "河津", "松崎", "熱海", "伊東"]),
        ("湘南", "神奈川県", ["藤沢", "鎌倉", "茅ヶ崎", "平塚", "逗子", "葉山", "大磯", "二宮"]),
        ("能登", "石川県", ["能登", "輪島", "珠洲", "七尾", "穴水", "志賀", "羽咋"]),
        ("房総", "千葉県", ["館山", "房総", "鴨川", "勝浦", "いすみ", "鋸南", "富津", "御宿"]),
        ("南紀", "和歌山県", ["白浜", "串本", "那智勝浦", "太地", "新宮", "すさみ", "田辺"]),
    ]

    /// 国の別の言い方
    static let countryNames: [(String, String)] = [
        ("米国", "アメリカ"), ("英国", "イギリス"), ("台灣", "台湾"), ("トルコ共和国", "トルコ"), ("バチカン", "バチカン市国"),
    ]

    // MARK: - 質問の中の名前

    enum Hit: Equatable, Sendable {
        case place(AskPlace)
        case spots([Int])
        case topic(AskTopic)
        /// 話題ではない言葉（`AskTopic.notTopicWords`）。中の1字を話題に当てないために取る
        case other
    }

    struct Match: Equatable, Sendable {
        let range: Range<Int>
        let hit: Hit
    }

    /// 質問の字の並びから、地名、観光スポットの名前、探す言葉を**長いものから**取り出す（重なる所は使わない）。
    /// 同じ長さなら 国と県 → 探す言葉 → 市町村 → 観光スポット → 話題ではない言葉の順
    func matches(in chars: [Character]) -> [Match] {
        var found: [(match: Match, rank: Int)] = []
        for start in chars.indices where !chars[start].isWhitespace {
            let limit = min(longest, chars.count - start)
            guard limit >= 1 else { continue }
            for length in 1...limit {
                let range = start..<(start + length)
                let word = String(chars[range])
                if let topics = Self.topicsByWord[word] {
                    if Self.startsWord(chars, range) {
                        for t in topics { found.append((Match(range: range, hit: .topic(t)), 1)) }
                    }
                }
                if let hit = kanaHit(word, chars, range) { found.append(hit) }
                if AskTopic.notTopicWords.contains(word), start == 0 || Self.script(chars[start - 1]) != .kanji { found.append((Match(range: range, hit: .other), 4)) }
                guard length >= 2, Self.isWhole(chars, range) else { continue }
                if let place = places[word] {
                    var rank = 0
                    var partOfName = false
                    if case .cities = place.area {
                        rank = 2
                        // 「富士山」の「富士」、「松島湾」の「松島」は、市や町のことではない
                        // 「ロンドン橋」「ロンドン塔」は、ロンドンの橋と塔
                        partOfName = !abroad.contains(word) && range.upperBound < chars.count && "山川湖湾岳峠岬滝橋池沼塔".contains(chars[range.upperBound])
                        // 「浜松町」の「浜松」も（「松島町」のように、その名前の町があるときと、「高山町並み」「高山町歩き」は別）
                            || isOtherTown(chars, range, place)
                    }
                    if !partOfName, abroad.contains(word) { partOfName = !AskAbroad.allows(chars, range, isCountry: { if case .countries = place.area { return true }; return false }()) { places[Self.key($0)] != nil } }
                    if !partOfName, Self.startsWord(chars, range) { found.append((Match(range: range, hit: .place(place)), rank)) }
                }
                if let rows = names[word] ?? spaced[word], Self.nameAllowed(chars, range) {
                    found.append((Match(range: range, hit: .spots(rows)), 3))
                }
            }
        }
        found.sort { ($1.match.range.count, $0.rank, $0.match.range.lowerBound) < ($0.match.range.count, $1.rank, $1.match.range.lowerBound) }
        var used = [Bool](repeating: false, count: chars.count)
        var out: [Match] = []
        var takenBy: [Range<Int>: Int] = [:]
        for f in found {
            // 同じ言葉が2つの話題に当たる（「雪見」）ときは両方取る
            if takenBy[f.match.range] == f.rank, case .topic = f.match.hit { out.append(f.match); continue }
            guard !used[f.match.range].contains(true) else { continue }
            for i in f.match.range { used[i] = true }
            takenBy[f.match.range] = f.rank
            out.append(f.match)
        }
        return out.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// ひらがなの地名、見たいもの、名前の読み（`AskKana`）
    private func kanaHit(_ word: String, _ chars: [Character], _ range: Range<Int>) -> (match: Match, rank: Int)? {
        guard range.count >= 2, Self.script(chars[range.lowerBound]) == .hiragana else { return nil }
        if let place = kanaPlaces[word], AskKana.allowsPlace(chars, range) { return (Match(range: range, hit: .place(place)), 0) }
        if let topic = Self.kanaTopics[word], AskKana.allowsTopic(chars, range) { return (Match(range: range, hit: .topic(topic)), 1) }
        if let rows = readings[word], AskKana.allowsReading(chars, range) { return (Match(range: range, hit: .spots(rows)), 3) }
        return nil
    }

    static let kanaTopics: [String: AskTopic] = {
        let byId = Dictionary(uniqueKeysWithValues: AskTopic.all.map { ($0.id, $0) })
        return AskKana.topics.compactMapValues { byId[$0] }
    }()

    /// 市の名前のすぐ後ろに「町」が続き、台帳にその町が無いか（「浜松町」）
    private func isOtherTown(_ chars: [Character], _ range: Range<Int>, _ place: AskPlace) -> Bool {
        let rest = String(chars[range.upperBound...].prefix(2))
        guard rest.hasPrefix("町"), !["町並", "町歩", "町家", "町屋", "町中"].contains(rest), case .cities(let keys) = place.area else { return false }
        let word = String(chars[range]) + "町"
        return !keys.contains { $0.hasSuffix(word) }
    }

    static let topicsByWord: [String: [AskTopic]] = {
        var out: [String: [AskTopic]] = [:]
        for t in AskTopic.all { for w in t.words { out[key(w), default: []].append(t) } }
        return out
    }()

    private enum Script { case katakana, latin, kanji, hiragana, other }
    private static func script(_ c: Character) -> Script {
        guard let s = c.unicodeScalars.first else { return .other }
        if SearchSentence.isKatakana(s) && c != "\u{30FB}" { return .katakana }
        if s.isASCII && (c.isLetter || c.isNumber) { return .latin }
        if SearchSentence.isKanji(s) || c == "々" { return .kanji }
        return SearchSentence.isHiragana(s) ? .hiragana : .other
    }

    /// 片仮名と英字の語は、前後に同じ字の種類が続かないこと（「スパリゾート」の中の「パリ」に当てない）
    static func isWhole(_ chars: [Character], _ range: Range<Int>) -> Bool {
        let first = script(chars[range.lowerBound]), last = script(chars[range.upperBound - 1])
        if range.lowerBound > 0, [.katakana, .latin].contains(first), script(chars[range.lowerBound - 1]) == first { return false }
        if range.upperBound < chars.count, [.katakana, .latin].contains(last), script(chars[range.upperBound]) == last { return false }
        return true
    }

    /// 漢字で始まる地名と探す言葉は、漢字の語の途中から始まらないこと（「茨城」の「城」、「登山道」の「山道」）。
    /// ただし、前が別の言葉で終わっている形（「京都紅葉」）は、2字以上なら認める
    static func startsWord(_ chars: [Character], _ range: Range<Int>) -> Bool {
        guard range.lowerBound > 0 else { return true }
        // 「梅雨の時期」を「雨の時」と読まない（「梅雨でも」は、その形で表にある）
        if chars[range.lowerBound] == "雨", chars[range.lowerBound - 1] == "梅" { return false }
        // 「今夜市内で」「深夜市街地の」の夜市は、夜と市
        if String(chars[range]) == "夜市" {
            if "今深昨毎".contains(chars[range.lowerBound - 1]) { return false }
            if range.upperBound < chars.count, "内民長".contains(chars[range.upperBound]) { return false }
        }
        let first = script(chars[range.lowerBound]), before = script(chars[range.lowerBound - 1])
        if first == .katakana { return before != .katakana }
        if first == .hiragana { return range.count >= 3 || before != .hiragana }
        guard first == .kanji, before == .kanji else { return true }
        return range.count >= 2
    }

    /// 短い名前は前後が切れているときだけ（2字の漢字、3字までのひらがな）
    static func nameAllowed(_ chars: [Character], _ range: Range<Int>) -> Bool {
        let before = range.lowerBound > 0 ? script(chars[range.lowerBound - 1]) : .other
        let after = range.upperBound < chars.count ? script(chars[range.upperBound]) : .other
        let own = Set(chars[range].map(script))
        if own == [.hiragana] { return range.count >= 4 && before != .hiragana }
        // 「あいうえお山」の「お山」（悠久山の別名）に当てない
        if range.count <= 3, before == .hiragana, script(chars[range.lowerBound]) == .hiragana, !"のにでとがはをもへ".contains(chars[range.lowerBound - 1]) { return false }
        if range.count == 2 { return !(before == .kanji || after == .kanji) }
        return true
    }

    /// 「長崎の夜景」「函館の夜景」（稲佐山、函館山の別名）のように、地名と「の」で始まる名前の、地名と見たいもの
    func placeInName(_ name: [Character]) -> (place: AskPlace, topics: [AskTopic])? {
        guard let no = name.firstIndex(of: "の"), no >= 2, no + 1 < name.count, let place = places[String(name[..<no])] else { return nil }
        return (place, Self.topicsByWord[String(name[(no + 1)...])] ?? [])
    }

    /// 名前の一部で引く（「スカイツリー」→ 東京スカイツリー）。語の切れ目で当たるものだけ
    func partial(_ raw: String) -> [Int] {
        let w = Array(Self.key(raw))
        // 地名と読まなかった海外の地名（「スイスみたいな景色」）で、名前に「スイス」の付く所を引かない
        guard w.count >= 3, !abroad.contains(String(w)) else { return [] }
        var out = Set<Int>()
        for (name, rows) in names where name.count > w.count {
            let n = Array(name)
            for start in 0...(n.count - w.count) where n[start] == w[0] && Array(n[start..<(start + w.count)]) == w {
                let range = start..<(start + w.count)
                let atEdge = start == 0 || range.upperBound == n.count
                if atEdge, Self.isWhole(n, range) { out.formUnion(rows) }
            }
        }
        return out.sorted()
    }
}

/// 索引の控え。同じ台帳なら作り直さない（1問ごとに 7,500件の名前をなめない）
enum AskSpotIndexCache {
    private final class Box: @unchecked Sendable {
        let lock = NSCondition()
        var key: Int?
        /// いま作っている途中の索引
        var making: Set<Int> = []
        var index: AskSpotIndex?
        var spots: [OfficialSpot] = []
    }
    private static let box = Box()
    /// 索引を作った回数（試験用。`box.lock` の中で数える）
    nonisolated(unsafe) private(set) static var builds = 0

    /// 最後に作った索引と、その台帳（まだ作っていなければ nil）
    static var current: (AskSpotIndex, [OfficialSpot])? {
        box.lock.lock(); defer { box.lock.unlock() }
        return box.index.map { ($0, box.spots) }
    }

    /// 控えを捨てる（試験用）
    static func reset() {
        box.lock.lock(); defer { box.lock.unlock() }
        box.key = nil
        box.index = nil
        box.spots = []
    }

    /// 画面を開いたときに先に作っておく（最初の質問を待たせない）
    /// 質問の側は、作っている途中の索引を待つ。待つ側より低い優先度で作ると、混んだ端末で最初の答えが遅れるので、同じ優先度で作る
    static func warm(_ spots: [OfficialSpot]) {
        Task.detached(priority: .userInitiated) { AskTypo.prepare(index(for: spots.filter { !$0.isDraft })) }
    }

    static func index(for spots: [OfficialSpot]) -> AskSpotIndex {
        index(for: spots, isCancelled: { false }) ?? AskSpotIndex(spots)
    }

    /// 同じ台帳の索引を、ほかの流れがもう作っていれば、作り直さずに待って分け合う（2026-12-25 判断。
    /// 「探す」で続けて打つと、1回 0.6 秒かかる索引を同時に何本も作っていた）。待つ間に取り消されたら nil
    static func index(for spots: [OfficialSpot], isCancelled: () -> Bool) -> AskSpotIndex? {
        // 台帳が届く前の空の一覧で、作ってある索引を捨てない
        if spots.isEmpty { return AskSpotIndex([]) }
        // 行の並びと名前が同じなら同じ索引（詳細を重ねても変わらない）
        var hasher = Hasher()
        for s in spots {
            hasher.combine(s.spotId)
            hasher.combine(s.name)
        }
        let key = hasher.finalize()
        box.lock.lock()
        while true {
            if box.key == key, let hit = box.index { box.lock.unlock(); return hit }
            if isCancelled() { box.lock.unlock(); return nil }
            guard box.making.contains(key) else { break }
            // 取り消しに気づけるよう、短く区切って待つ
            _ = box.lock.wait(until: Date().addingTimeInterval(0.05))
        }
        box.making.insert(key)
        box.lock.unlock()
        let made = AskSpotIndex(spots)
        box.lock.lock()
        defer {
            box.making.remove(key)
            box.lock.broadcast()
            box.lock.unlock()
        }
        builds += 1
        box.key = key
        box.index = made
        box.spots = spots
        return made
    }
}
