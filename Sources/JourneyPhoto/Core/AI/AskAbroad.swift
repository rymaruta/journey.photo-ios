import Foundation

/// 「AI に聞く」の、海外の地名（都市、州、区）。
///
/// 2026-12-23 判断: 海外の行は、同じ都市でも地域の書き方が3通りある（県の欄が「ソウル特別市」、市の欄が「プラハ」、両方が「パリ」）。
/// 前は「ソウル」を地名と読めず、名前に「ソウル」の付く5か所を出していた。「プラハ」「バンコク」は、市の欄のある行だけだった。
/// ここで、都市を言う字（「ソウル」）から、その都市の行の全部を指す場所を作る
enum AskAbroad {

    /// 県の欄に都市が入るときの、名前の後ろ（「ソウル特別市」「釜山広域市」「台北市」「マニラ首都圏」）
    private static let cityTails = ["特別行政区", "特別市", "広域市", "直轄市", "首都圏", "市", "都"]
    /// 県や州の後ろ
    private static let areaTails = ["首都特別州", "特別自治道", "特別自治市", "首長国", "自治区", "自治州", "準州", "地方", "州", "県", "省", "区", "郡"]

    /// 後ろを外した名前（「ソウル特別市」→「ソウル」、「ハワイ州」→「ハワイ」）
    static func short(_ name: String) -> String {
        for tail in cityTails + areaTails where name.hasSuffix(tail) && name.count >= tail.count + 2 { return String(name.dropLast(tail.count)) }
        return name
    }

    /// 県の欄の字が都市そのものか（「ウィーン」「ソウル特別市」）
    private static func isCity(_ prefecture: String) -> Bool {
        cityTails.contains(where: prefecture.hasSuffix) || short(prefecture) == prefecture
    }

    private struct Seen {
        var cityKeys: Set<String> = []
        var cityNames: Set<String> = []
        var cityCount = 0
        /// 都市が県の欄に入っている行の「県|市」と、その県
        var metros: Set<String> = []
        /// 名前だけがその都市の字で始まる所の「県|市」
        var namesakes: Set<String> = []
        /// 県や州
        var provinces: Set<String> = []
        var provinceCount = 0
        var total: Int { cityCount + provinceCount }
    }

    /// 地名の字（`AskSpotIndex.key`）→ 場所
    static func places(_ spots: [OfficialSpot]) -> [String: AskPlace] {
        var rows: [String: (region: OfficialSpot.Region, count: Int, names: [String])] = [:]
        for s in spots where s.isAbroad {
            guard let r = s.region else { continue }
            let key = "\(r.country ?? "")|\(AskPlace.cityKey(r))"
            rows[key, default: (r, 0, [])].count += 1
            rows[key]?.names.append(s.name)
        }
        /// 字 → 国 → 行
        var seen: [String: [String: Seen]] = [:]
        for (region, count, _) in rows.values {
            let country = region.country ?? "", key = AskPlace.cityKey(region)
            // 市の欄と県の欄が同じ字（「パリ、パリ」）でも、1度だけ数える
            var counted = Set<String>()
            if let city = region.city, !city.isEmpty {
                for word in Set([city, short(city)].map(AskSpotIndex.key)) where allowed(word) && !isObscureWard(word, of: city) {
                    counted.insert(word)
                    seen[word, default: [:]][country, default: Seen()].cityKeys.insert(key)
                    seen[word]?[country]?.cityNames.insert(cityTails.contains(where: city.hasSuffix) ? short(city) : city)
                    seen[word]?[country]?.cityCount += count
                }
            }
            guard let prefecture = region.prefecture, !prefecture.isEmpty else { continue }
            for word in Set([prefecture, short(prefecture)].map(AskSpotIndex.key)) where allowed(word) {
                if isCity(prefecture) {
                    seen[word, default: [:]][country, default: Seen()].cityKeys.insert(key)
                    seen[word]?[country]?.metros.insert(prefecture)
                    seen[word]?[country]?.cityNames.insert(short(prefecture))
                    if !counted.contains(word) { seen[word]?[country]?.cityCount += count }
                } else {
                    seen[word, default: [:]][country, default: Seen()].provinces.insert(prefecture)
                    seen[word]?[country]?.provinceCount += count
                }
            }
        }

        // 市の欄が隣の市や郡でも、名前がその都市の字で始まる所（「チェンマイ動物園」「ソウル大公園」）。その都市に合う所が無いときだけ見る
        for (region, _, names) in rows.values {
            let country = region.country ?? ""
            for word in namedCity(names, among: seen, in: country) { seen[word]?[country]?.namesakes.insert(AskPlace.cityKey(region)) }
        }

        var out: [String: AskPlace] = [:]
        for (word, countries) in seen {
            // 同じ字の都市がいくつかの国にあれば、所のずっと多い国だけ（「バンクーバー」はカナダ）
            let most = countries.values.map(\.total).max() ?? 0
            var kept = countries.values.filter { $0.total * 3 >= most }
            // 州や地方だけが残り、同じ字の都市が別の国にあれば、その都市も（カナダのビクトリア、イギリスのカンタベリー）
            if kept.allSatisfy({ $0.cityCount == 0 }) { kept += countries.values.filter { $0.cityCount > 0 } }
            let all = kept.reduce(into: Seen()) { sum, s in
                sum.cityKeys.formUnion(s.cityKeys)
                sum.cityNames.formUnion(s.cityNames)
                sum.metros.formUnion(s.metros)
                sum.namesakes.formUnion(s.namesakes)
                sum.provinces.formUnion(s.provinces)
                sum.cityCount += s.cityCount
                sum.provinceCount += s.provinceCount
            }
            // 都市の所が少なく、同じ名前の県や島に多ければ、広い方（「クスコ」「済州」「セブ」）
            if !all.provinces.isEmpty, all.cityCount < 5, all.provinceCount > all.cityCount {
                // 同じ字の都市が、その州の外にもあれば両方（レオン県と、レオン市のレオン大聖堂）
                let areas = all.provinces.union(all.metros), outside = all.cityKeys.filter { !areas.contains(AskPlace.prefecture(ofKey: $0)) }
                guard outside.isEmpty else {
                    out[word] = AskPlace(label: all.cityNames.first { AskSpotIndex.key($0) == word } ?? word, area: .any([.prefectures(areas), .cities(outside)]))
                    continue
                }
                out[word] = AskPlace(label: all.provinces.count == 1 ? all.provinces.first!.replacingOccurrences(of: "特別自治道", with: "") : word, area: .prefectures(all.provinces.union(all.metros)))
            } else {
                out[word] = AskPlace(label: all.cityNames.count == 1 ? all.cityNames.first! : word, area: .cities(all.cityKeys), namesakes: all.namesakes.subtracting(all.cityKeys))
            }
        }
        for (word, place) in out {
            let other = otherSpelling(word)
            // 「ヴァレー」（スイスの州）は引くが、「バレー」は引かない
            if ordinary.contains(other) { continue }
            if out[other] == nil { out[other] = place }
        }
        for (words, name) in otherNames {
            guard let place = out[name] else { continue }
            for w in words { out[w] = place }
        }
        return out
    }

    /// 名前が全部その都市の字で始まる都市（「ソウル大公園」のソウル）。`seen` にある字だけ
    private static func namedCity(_ names: [String], among seen: [String: [String: Seen]], in country: String) -> [String] {
        guard let first = names.first.map({ Array(AskSpotIndex.key($0)) }) else { return [] }
        return (2..<max(2, min(first.count, 12))).compactMap { length in
            // 片仮名の語の途中では切らない
            if let end = first[length - 1].unicodeScalars.first, let next = first[length].unicodeScalars.first, SearchSentence.isKatakana(end), SearchSentence.isKatakana(next), first[length] != "\u{30FB}" { return nil }
            let typed = String(first[..<length])
            let words = [typed, typed.replacingOccurrences(of: "チェン", with: "チエン")]
            guard let word = words.first(where: { seen[$0]?[country]?.cityKeys.isEmpty == false }) else { return nil }
            return names.allSatisfy({ n in words.contains { AskSpotIndex.key(n).hasPrefix($0) } }) ? word : nil
        }
    }

    /// 「ヴェ」と「ベ」、「チエンマイ」と「チェンマイ」
    static func otherSpelling(_ word: String) -> String {
        [("ヴァ", "バ"), ("ヴィ", "ビ"), ("ヴェ", "ベ"), ("ヴォ", "ボ"), ("ヴ", "ブ"), ("チエン", "チェン")].reduce(word) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// 台帳と違う、よく使う言い方
    private static let otherNames: [(words: [String], name: String)] = [
        (["ベネチア", "ベニス", "ヴェニス"], "ヴェネツィア"), (["マドリッド"], "マドリード"), (["ミュンヒェン"], "ミュンヘン"), (["チェンライ"], "チエンラーイ"),
        (["ロサンジェルス"], "ロサンゼルス"), (["ラスヴェガス"], "ラスベガス"), (["ニューヨークシティ"], "ニューヨーク"), (["ワシントン", "ワシントンdc"], "ワシントンd.c."),
        (["エジンバラ"], "エディンバラ"), (["ザルツブルグ"], "ザルツブルク"), (["ハンブルグ"], "ハンブルク"), (["ブルージュ"], "ブルッヘ"), (["セビージャ"], "セビリア"),
        (["ジュネーブ", "ジュネーヴ"], "ジュネーヴ"), (["イスタンブル"], "イスタンブール"), (["サイゴン"], "ホーチミン"),
        (["プサン"], "釜山"), (["インチョン"], "仁川"), (["キョンジュ"], "慶州"), (["チェジュ", "チェジュ島", "済州島"], "済州"),
        (["ペキン"], "北京"), (["シャンハイ"], "上海"), (["タイペイ"], "台北"), (["バリ島"], "バリ"), (["セブ島"], "セブ"), (["プーケット島"], "プーケット"),
        (["チベット"], "チベット自治区"), (["新疆", "ウイグル"], "新疆ウイグル自治区"),
    ]

    // MARK: - ふつうの言葉と、日本の地名

    /// 地名として引いてよい字か。方角と番号だけの区（「北区」「3区」）と、ふつうの言葉か日本の地名として書かれることの方が多い字は使わない
    private static func allowed(_ word: String) -> Bool {
        word.count >= 2 && !ordinary.contains(word) && !AskTopic.notTopicWords.contains(word)
            && word.range(of: "^([東西南北中]|北西|北東|南西|南東|北中|中央|首都|[0-9]+)(部|区|圏|地域)?(州|地方|高地)?$", options: .regularExpression) == nil
    }

    /// 区や町の名前から「区」を外した漢字の字は、よく知られた所だけ（「淡水」「北投」）。「新興」「万里」「長城」「大同」は、ふつうの言葉か日本の地名
    private static func isObscureWard(_ word: String, of city: String) -> Bool {
        guard let last = city.last, "区郷鎮郡".contains(last), word != AskSpotIndex.key(city) else { return false }
        return word.unicodeScalars.allSatisfy(SearchSentence.isKanji) && !knownWards.contains(word)
    }

    private static let knownWards: Set<String> = ["淡水", "北投", "士林", "瑞芳", "平渓", "左営", "旗津", "東大門", "鍾路", "鐘路", "海雲台", "西貢", "油尖旺",
                                                  "江南", "万華", "信義", "九龍城", "荃湾", "大埔", "麻浦", "烏来"]

    private static let ordinary: Set<String> = [
        // 食べ物、道具、言い方
        "イカ", "サバ", "ウバ", "コカ", "コーク", "ボル", "バール", "ゴール", "ガール", "メイン", "ノート", "ノール", "ロット", "ロム", "モン", "マク", "バイ", "アン", "レー", "リール", "カラク",
        "コシ", "ホーラ", "ルスト", "ソコロ", "ツーク", "ヴァン", "バン", "コング", "ダービー", "ベーカー", "モービル", "サミ", "ムフ", "バム", "パロ", "マラ", "エッセ", "ミッテ", "ラストン",
        // 後ろの「省」「郡」「州」「地方」まで書けば当たる
        "ミリ", "モノ", "ロリ", "ボー", "バレー", "エディ", "シャーロット",
        "観音区", "離島区", "江西", "河南", "山東", "山西", "易県", "代県", "天水", "江門", "梁山", "東陽",
        // 日本にもある区
        "清水区", "城東区", "城北区", "緑区", "中央区", "大和区",
    ]

    /// 海外の地名を、その土地のことと読んでよいか。`isPlace`: ほかの字が地名か（「パリ・ロンドン」）
    /// `isCountry`: 国の名前（「韓国料理のお店」は、今までどおり韓国の話）
    static func allows(_ chars: [Character], _ range: Range<Int>, isCountry: Bool = false, isPlace: (String) -> Bool) -> Bool {
        let word = String(chars[range]), after = String(chars[range.upperBound...])
        func follows(_ pattern: String) -> Bool { after.range(of: "^(\(pattern))", options: .regularExpression) != nil }
        // 「パリみたいな町並み」「スイスのような景色」は、そこに似た所
        if follows("みたい[なに]|のよう[なに]|っぽ[いく]|風(の|な|に)|気分") { return false }
        // 「四川料理のお店」「広東麺」は、食べる話
        if !isCountry, follows("料理|ラーメン|麺|鍋|火鍋") { return false }
        // 「ロンドン・アイ」は1つの名前。「パリ・ロンドン・ローマ」は並べた地名
        let dot: Character = "\u{30FB}"
        func isKatakana(_ c: Character) -> Bool { c != dot && c.unicodeScalars.allSatisfy(SearchSentence.isKatakana) }
        if range.upperBound < chars.count, chars[range.upperBound] == dot {
            let next = String(chars[(range.upperBound + 1)...].prefix(while: isKatakana))
            if !next.isEmpty, !isPlace(next) { return false }
        }
        if range.lowerBound > 0, chars[range.lowerBound - 1] == dot {
            let last = String(chars[..<(range.lowerBound - 1)].reversed().prefix(while: isKatakana).reversed())
            if !last.isEmpty, !isPlace(last) { return false }
        }
        switch word {
        case "順天": return !follows("堂")
        case "ローマ": return !follows("字|数字|風呂")
        case "淡水": return !follows("魚|湖|生|真珠|の?(魚|生き物|水族館)")
        // 使い捨てのカイロ
        case "カイロ": return !follows("(を|は|って|も|とか)?(持|貼|使|買|いる|いり|要|必要|あった|温|あり)") && String(chars[..<range.lowerBound]).range(of: "(使い捨て|貼る|携帯)$", options: .regularExpression) == nil
        // 構図のパース
        case "パース": return !follows("(が|を|の)?(効|き[いか]|つけ|付|狂|歪|強|取)")
        default: return true
        }
    }
}
