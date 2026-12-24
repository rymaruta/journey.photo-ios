import Foundation

/// 「AI に聞く」の、ひらがなで打った地名と見たいもの（「ひろしまの しまに いきたい」）。
///
/// 台帳の地名には読みの欄が無いので、県、地方、よく知られた市と土地の読みをここに置く（台帳にその地名があるときだけ使う）。
/// 観光スポットの名前の読みは、台帳の `reading` から引く（`AskSpotIndex.readings`）。
///
/// ひらがなの語は切れ目が見えないので、**前と後ろの両方**が語の切れ目か助詞のときだけ当てる
/// （「すてきなしまい」の「しま」、「うみだした」の「うみ」、「みえる」の「みえ」、「いわてる」の「いわて」に当てない）
enum AskKana {

    /// 読み → 地名（`AskSpotIndex.places` の字）
    static let places: [String: String] = {
        var out: [String: String] = [:]
        func add(_ line: String, _ suffix: String? = nil) {
            for pair in line.split(whereSeparator: \.isWhitespace) {
                let p = pair.split(separator: "=").map(String.init)
                out[p[0]] = p[1]
                if let suffix { out[p[0] + suffix] = p[1] }
            }
        }
        add("ほっかいどう=北海道 とうきょう=東京 きょうと=京都 おおさか=大阪 きょうとふ=京都 おおさかふ=大阪")
        add("""
            あおもり=青森 いわて=岩手 みやぎ=宮城 あきた=秋田 やまがた=山形 ふくしま=福島 いばらき=茨城 とちぎ=栃木 ぐんま=群馬 さいたま=埼玉 ちば=千葉 かながわ=神奈川
            にいがた=新潟 とやま=富山 いしかわ=石川 ふくい=福井 やまなし=山梨 ながの=長野 ぎふ=岐阜 しずおか=静岡 あいち=愛知 みえ=三重 しが=滋賀 ひょうご=兵庫 なら=奈良 わかやま=和歌山
            とっとり=鳥取 しまね=島根 おかやま=岡山 ひろしま=広島 やまぐち=山口 とくしま=徳島 かがわ=香川 えひめ=愛媛 こうち=高知 ふくおか=福岡 さが=佐賀 ながさき=長崎
            くまもと=熊本 おおいた=大分 みやざき=宮崎 かごしま=鹿児島 おきなわ=沖縄
            """, "けん")
        add("""
            とうほく=東北 かんとう=関東 きたかんとう=北関東 こうしんえつ=甲信越 しんしゅう=信州 ほくりく=北陸 とうかい=東海 ちゅうぶ=中部 かんさい=関西 きんき=近畿 ちゅうごくちほう=中国地方
            さんいん=山陰 さんよう=山陽 しこく=四国 きゅうしゅう=九州 かいがい=海外 いず=伊豆 しょうなん=湘南 のと=能登 ぼうそう=房総 なんき=南紀
            """)
        add("""
            さっぽろ=札幌 はこだて=函館 おたる=小樽 あさひかわ=旭川 ふらの=富良野 びえい=美瑛 くしろ=釧路 あばしり=網走 とまこまい=苫小牧 もりおか=盛岡 ひらいずみ=平泉 せんだい=仙台 いしのまき=石巻
            ひろさき=弘前 はちのへ=八戸 とわだ=十和田 かくのだて=角館 おが=男鹿 つるおか=鶴岡 さかた=酒田 よねざわ=米沢 あいづわかまつ=会津若松 にほんまつ=二本松 にっこう=日光 うつのみや=宇都宮
            たかさき=高崎 まえばし=前橋 くさつ=草津 みと=水戸 つくば=つくば かわごえ=川越 ちちぶ=秩父 ちょうし=銚子 たてやま=館山 なりた=成田 よこはま=横浜 かまくら=鎌倉 はこね=箱根 よこすか=横須賀
            おだわら=小田原 ふじさわ=藤沢 はちおうじ=八王子 しぶや=渋谷 しんじゅく=新宿 さど=佐渡 ながおか=長岡 たかおか=高岡 かなざわ=金沢 わじま=輪島 ななお=七尾 かが=加賀 つるが=敦賀 おばま=小浜
            こうふ=甲府 ふじよしだ=富士吉田 かわぐちこ=富士河口湖 まつもと=松本 かるいざわ=軽井沢 すわ=諏訪 あづみの=安曇野 はくば=白馬 たかやま=高山 しらかわごう=白川 ぐじょう=郡上 げろ=下呂
            あたみ=熱海 ぬまづ=沼津 はままつ=浜松 しもだ=下田 なごや=名古屋 いぬやま=犬山 いせ=伊勢 しま=志摩 とば=鳥羽 くまの=熊野 おおつ=大津 ひこね=彦根 ながはま=長浜 おうみはちまん=近江八幡
            うじ=宇治 まいづる=舞鶴 みやづ=宮津 さかい=堺 こうべ=神戸 ひめじ=姫路 あわじ=淡路 とよおか=豊岡 たからづか=宝塚 よしの=吉野 あすか=明日香 しらはま=白浜 なち=那智勝浦 よなご=米子 くらよし=倉吉
            まつえ=松江 いずも=出雲 つわの=津和野 くらしき=倉敷 おのみち=尾道 くれ=呉 ふくやま=福山 はつかいち=廿日市 はぎ=萩 しものせき=下関 いわくに=岩国 ながと=長門 なると=鳴門 たかまつ=高松
            しょうどしま=小豆島 まつやま=松山 いまばり=今治 うわじま=宇和島 むろと=室戸 しまんと=四万十 きたきゅうしゅう=北九州 はかた=博多 だざいふ=太宰府 やながわ=柳川 いとしま=糸島 からつ=唐津
            いまり=伊万里 ありた=有田 させぼ=佐世保 ひらど=平戸 いき=壱岐 つしま=対馬 ごとう=五島 しまばら=島原 あそ=阿蘇 あまくさ=天草 べっぷ=別府 ゆふいん=由布 ひた=日田 たかちほ=高千穂
            にちなん=日南 きりしま=霧島 いぶすき=指宿 やくしま=屋久島 あまみ=奄美 なは=那覇 なご=名護 いしがき=石垣 みやこじま=宮古島 ぱり=パリ
            """)
        // ふつうの言葉と区別できない短い読みは使わない（「しま」は島、「いき」「くれ」「はぎ」「かが」「さど」…）
        for w in ["しま", "いき", "くれ", "はぎ", "かが", "おが", "すわ", "あそ", "ひた", "なち", "なご", "なは", "とば", "さかい", "しもだ", "ながと", "なると", "ちょうし", "いせ", "げろ", "うじ", "みと", "のと", "ごとう", "いまり", "ぱり"] { out[w] = nil }
        return out
    }()

    /// 読み → 見たいもの（`AskTopic.id`）
    static let topics: [String: String] = {
        let table: [(String, [String])] = [
            ("sea", ["うみ", "うみべ", "うみぞい", "かいがん", "すなはま"]), ("waterfall", ["たき"]), ("lake", ["みずうみ"]), ("mountain", ["やま", "やまのぼり", "とざん"]),
            ("river", ["かわ", "けいこく"]), ("island", ["しま", "りとう"]), ("highland", ["こうげん"]), ("wetland", ["しつげん"]), ("forest", ["もり"]),
            ("cave", ["しょうにゅうどう", "どうくつ"]), ("onsen", ["おんせん"]), ("terrace", ["たなだ"]), ("garden", ["ていえん", "にほんていえん"]), ("park", ["こうえん"]),
            ("flowerfield", ["はなばたけ", "おはなばたけ"]), ("temple", ["おてら", "てら"]), ("shrine", ["じんじゃ"]), ("castle", ["おしろ"]), ("town", ["まちなみ", "ふるいまちなみ"]),
            ("artmuseum", ["びじゅつかん"]), ("museum", ["はくぶつかん"]), ("aquarium", ["すいぞくかん"]), ("zoo", ["どうぶつえん"]), ("botanical", ["しょくぶつえん"]),
            ("amusement", ["ゆうえんち"]), ("viewpoint", ["てんぼうだい"]), ("suspension", ["つりばし"]), ("lighthouse", ["とうだい"]), ("harbor", ["みなと"]), ("ruins", ["いせき"]),
            ("festival", ["おまつり", "まつり"]), ("heritage", ["せかいいさん"]), ("sakura", ["おはなみ"]), ("plum", ["うめ"]), ("fireworks", ["はなび"]), ("koyo", ["こうよう"]),
            ("snow", ["ゆき", "ゆきげしき"]), ("flower", ["おはな", "はな"]), ("sunrise", ["ひので", "あさひ"]), ("sunset", ["ゆうひ", "ゆうやけ"]), ("nightview", ["やけい"]),
            ("stars", ["ほしぞら", "ほし"]), ("seaofclouds", ["うんかい"]), ("scenic", ["ぜっけい", "けしき"]), ("calm", ["しずか", "しずかな"]), ("cool", ["すずしい"]), ("indoor", ["あめのひ"]),
        ]
        return Dictionary(uniqueKeysWithValues: table.flatMap { id, words in words.map { ($0, id) } })
    }()

    /// 台帳の読みと違う、よく使う読み → 観光スポットの名前（出雲大社の台帳の読みは「いずもおおやしろ」）
    static let otherReadings: [String: String] = ["いずもたいしゃ": "出雲大社"]

    private static func isHiragana(_ c: Character) -> Bool { c.unicodeScalars.first.map(SearchSentence.isHiragana) ?? false }
    private static func isKanji(_ c: Character) -> Bool { c == "々" || c.unicodeScalars.first.map(SearchSentence.isKanji) ?? false }
    private static func hit(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    /// すぐ後ろで語が切れているか（文の終わり、ひらがなでない字、助詞、「見たい」「行きたい」）
    static func ends(_ chars: [Character], at end: Int) -> Bool {
        guard end < chars.count, isHiragana(chars[end]) else { return true }
        return hit(String(chars[end...].prefix(8)),
                   "^(の|で|に(?!く)|へ|は(?!だ)|が(?!ら)|を|も(?!り|と|の|う(?!み))|と(?!く)|から|まで|なら|だと|じゃ|より|とか|いがい|ちかく|あたり|めぐり"
                       + "|って(?!い|た|る|お|く|し|な|も|き)|か(な?([^ぁ-ん]|$)|うみ|やま|かわ|しま|たき)|や(うみ|やま|かわ|しま|たき|もり|おんせん|おてら|おしろ|じんじゃ|[^ぁ-ん]|$)"
                       + "|み(たい(?!な)|に|れる|える|られ)|いきた)")
    }

    /// 文の頭か、空白か、句読点のすぐ後ろか
    static func isHead(_ chars: [Character], _ start: Int) -> Bool {
        guard start > 0 else { return true }
        let c = chars[start - 1]
        return !(isHiragana(c) || isKanji(c) || c.isLetter || c == "ー")
    }

    /// 語の頭か（文の頭、助詞の後ろ、「きれいな」「たのしい」「見える」の後ろ）
    private static func starts(_ chars: [Character], _ start: Int) -> Bool {
        if isHead(chars, start) { return true }
        // 助詞の前には何か書いてある（「はやま」の「は」は助詞ではない）
        if "のにでとがはをもへや".contains(chars[start - 1]) { return start >= 2 && !isHead(chars, start - 1) }
        return hit(String(chars[..<start].suffix(6)),
                   "((きれい|すてき|ゆうめい|おおき|ちいさ|いろん|いろいろ|すき|こん|そん|どん|[一-龠か])な|(し|た|き|か|ろ|い|な|さ|す|[一-龠])い|[えれいあけめせ]る)$")
    }

    /// 地名の読みを当ててよいか
    static func allowsPlace(_ chars: [Character], _ range: Range<Int>) -> Bool {
        let word = String(chars[range]), after = String(chars[range.upperBound...].prefix(4))
        // 「なごやかな町並み」。「かな」が問いかけなら、そこで文が切れる
        guard ends(chars, at: range.upperBound), !hit(after, "^かな[^\\s?？。、]") else { return false }
        switch word {
        // 「いずもたいしゃ」「いずもそば」。後ろの「も」は助詞より出雲
        case "いず": return !after.hasPrefix("も") && starts(chars, range.lowerBound)
        // 宮崎駿の名前
        case "みやざき": return !after.hasPrefix("はやお")
        case "みえ", "なら", "しが", "さが":
            // 「見え」「京都なら」「少しが」「高さが」。頭にあり、場所として使う助詞が続くときだけ
            guard isHead(chars, range.lowerBound) else { return false }
            return hit(after, "^(の(?!で|に)|で(?!は)|に|へ|は|から|と|や)") || (range.lowerBound == 0 && hit(after, "^\\s"))
        case "あきた", "いわて", "おおいた":
            // 「もう飽きたから」「人が多いた…」
            return isHead(chars, range.lowerBound) && !hit(after, "^(から|ので|のに|し|も)")
        default:
            return range.count >= 4 || starts(chars, range.lowerBound)
        }
    }

    /// 見たいものの読みを当ててよいか
    static func allowsTopic(_ chars: [Character], _ range: Range<Int>) -> Bool {
        guard starts(chars, range.lowerBound), ends(chars, at: range.upperBound) else { return false }
        let word = String(chars[range]), after = String(chars[range.upperBound...].prefix(4))
        let before = range.lowerBound > 0 ? chars[range.lowerBound - 1] : " "
        switch word {
        // 「仕舞って」「今年まで」「はなしまで」
        // 「うみがめ」
        case "うみ": return !after.hasPrefix("がめ")
        // 「ほしがき」「ほしがる」「ほしのや」「ほしのりぞーと」
        case "ほし": return !hit(after, "^(が(き(?!れ)|り|る)|のや(?!ま)|のりぞ)")
        // 「ゆきと行く京都」は人の名前
        case "ゆき": return !hit(after, "^と\\s?(行|い[くきっ])")
        case "しま": return !after.hasPrefix("って") && !(after.hasPrefix("で") && "とはもがにで".contains(before))
        // 「大和（やまと）」
        case "やま": return !hit(after, "^と([なのたしじこは]|$)|^でら")
        // 「ここには何がある」「ではなので」
        case "はな": return !"にでとも".contains(before)
        default: return true
        }
    }

    /// 観光スポットの名前の読みを当ててよいか。3字の読みは、その所のことを聞く形だけ（「とうじ」は東寺より当時や冬至）
    static func allowsReading(_ chars: [Character], _ range: Range<Int>) -> Bool {
        if range.count <= 3 {
            guard isHead(chars, range.lowerBound) else { return false }
            return hit(String(chars[range.upperBound...].prefix(8)),
                       "^(って(どんな|どこ|何|なに)|は\\s?(どこ|どんな)|(に|へ)\\s?(行きた|いきた|行く|いく)|の\\s?(見どころ|みどころ|見所|近く|ちかく))")
        }
        let before = range.lowerBound > 0 ? chars[range.lowerBound - 1] : " "
        return (starts(chars, range.lowerBound) || !isHiragana(before)) && ends(chars, at: range.upperBound)
    }
}
