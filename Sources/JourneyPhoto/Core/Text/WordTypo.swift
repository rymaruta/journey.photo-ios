import Foundation

/// 打ち間違いを比べる字の表と、比べ方（2026-12-24 判断）。「AI に聞く」（`AskTypo`）と「探す」の「もしかして」（`SpotSuggest`）が使う。
///
/// 漢字は1字違うだけで別の所の名前になる（円通寺と円教寺）。**直してよいのは、変換を間違えるときに入れ替わる字だけ**
/// （読みが同じ字、旧字と新字、形の似た字）で、読みの違う漢字は、1字違いでも別の言葉とみる。
enum WordTypo {

    /// 似ている強さ（小さいほど近い）
    enum Rank: Int, Comparable, Sendable {
        /// 書き方の違い（旧字と新字、長音、ヴとブ、小さい字）。中身は同じ言葉
        case spelling = 0
        /// 変換の間違い（読みが同じ漢字）と、濁点の付け忘れ
        case sound = 1
        /// 仮名の1字が抜けた、余った（片仮名は、小さい字が抜けたか、ラ行の別の字）
        case letter = 2
        static func < (a: Rank, b: Rank) -> Bool { a.rawValue < b.rawValue }
    }

    // MARK: - 字の表

    /// 読みが同じ漢字。観光スポットの名前、地名、種類の言葉によく出る字だけを置く（無い字は直さないだけで、害は無い）
    private static let sounds = """
        えん 園円縁苑宴塩遠延猿炎演煙|じ 寺時地字慈児治路次侍磁|しゃ 社者車舎斜写謝|しん 神新心真森信深進身親臣津|じん 神人陣仁尋甚|たい 大対体太泰帯退隊待台代|だい 大台第代題内|どう 洞堂動道銅導童胴同働|とう 塔搭東島灯燈藤桃唐等頭投当党陶棟登統答冬刀湯道
        じょう 城場常上条乗浄定静成情丈畳|かく 閣角郭各革格核確覚殻廓隔鶴客画|かん 館官観間感管関環甘寒缶漢函簡干勘巻完歓監|けん 軒間県剣見建賢兼健犬券研検憲件|げん 原源玄元現幻弦言限|いん 院員印陰因引隠|えい 永英栄影映営衛泳|あん 安庵案暗行
        きゅう 宮丘久旧休急球弓九究級|ぐう 宮偶遇隅|ごう 郷号合豪業剛強|こう 公光香高港広功興幸向行江紅甲孝口工黄好皇弘航鉱講康岡耕|こく 国谷石黒刻穀|きょう 橋峡京教鏡郷境経協共狭強響恐興|きょ 居巨虚拠|きん 金近錦琴禁筋均|ぎん 銀吟
        ざん 山残斬|さん 山三参産散算酸|さく 作桜柵策冊|ざき 崎咲埼|さき 崎咲先埼|さか 坂阪酒|し 詩市子四志士司氏資紙視私視師使止指|しち 七質|しょう 鍾鐘小松正勝昇照章昭笑焼賞商将招庄承尚清聖生声省称祥湘|しょ 書所処初諸署|しゅう 秋州集宗周修収習舟就終|じゅう 十重住充銃獣渋
        しゅ 首酒種朱守珠手取趣主|しゅく 宿祝縮|しゅん 春瞬俊旬|じゅ 樹寿授受従|じゅつ 術述|すい 水推吹翠垂粋酔遂|せい 清聖青西正静星晴声生成世勢誠政井製性精制|せき 石赤関積席跡夕|せつ 雪節説切設接|せん 仙千泉川船専線戦扇選浅先占洗染栓潜|ぜん 禅前善全然
        そう 草創総蔵早相荘層想宗曹僧窓送双倉|ぞう 蔵像象造増臓|ぞく 族俗属続賊|そん 村尊損孫存|てい 庭亭帝定邸貞停低堤提底程|てん 天展典点店転殿添|でん 殿田電伝|てつ 鉄哲徹|ち 地池知治値置千智血|ちゅう 中注柱忠駐虫宙昼|ちょう 町長鳥朝頂潮超張調丁兆|つう 通痛|と 都図登戸渡富土途
        ど 土度努|なん 南難軟男|に 仁二尼|にち 日|にゅう 入乳|ねん 年念|のう 能農脳納|は 波派覇葉羽|はく 博白伯泊迫拍箔|はち 八蜂鉢|ばん 番板盤晩播幡|はん 半帆藩板阪範反坂般|ひ 日碑飛妃秘氷火比|び 美備尾微|びゅう 謬|ひょう 氷評標表兵|びょう 廟病苗秒|ひん 浜品
        ふ 府富布風父婦夫不浮附付|ぶ 武部舞歩不|ふう 風封楓富|ふく 福服復腹幅|ぶん 文分聞|へい 平兵閉塀並|べん 弁辺便|ほう 法宝方豊鳳報峰放包訪|ぼう 坊望房防某棒忘亡|ほく 北|ほん 本|まん 万満幡|み 三見美身実|みょう 妙明名|む 夢無武|めい 明名命銘迷
        もん 門問紋文|や 夜野矢屋谷八|やく 薬役約|ゆう 遊友優勇夕幽有雄湧祐|よう 葉洋陽要用容様羊曜|らく 楽落洛絡|らん 蘭嵐乱覧|り 里理利離裏李|りつ 立律|りゅう 竜龍流留柳|りょう 陵涼良両領料寮量|りん 林輪臨隣倫|れい 霊礼冷例麗令|れき 歴暦|れん 蓮連恋練|ろ 路炉露|ろう 楼朗老廊浪|ろく 六鹿緑録|わ 和輪羽話
        い 井衣伊威偉居位医胃猪|いき 域息|いち 一市壱|いな 稲|う 宇雨鵜羽卯|うみ 海|うら 浦裏|え 江絵恵会柄|お 尾小緒雄|おう 王桜黄央応奥往鴨|おお 大多|おか 岡丘|おん 温音恩御|か 可加花香河火鹿賀歌家可架嘉華科夏下果化霞課|が 賀画我雅芽河峨|かい 海会貝回開階界解改快|がい 外街害|がく 岳学楽額|かみ 上神紙髪
        かわ 川河皮|がん 岩岸巌願眼|き 木城気喜紀岐希機記樹生姫貴基起騎季黄|ぎ 義技岐祇木|きた 北来|く 九久区宮|くま 熊|くら 倉蔵|くろ 黒|こ 湖古小子児庫虎胡戸呼|ご 五後御護碁|さ 佐沙左砂|さい 西斎祭妻細彩再最才菜際歳崎|さつ 札殺刷|さわ 沢澤|しげ 重茂|しば 芝柴|しま 島嶋縞|しも 下霜|しろ 城白代|す 須巣諏洲州
        すぎ 杉|すみ 住墨隅角|せ 瀬背世|そ 祖素|そら 空|た 田多|たか 高鷹|たき 滝瀧|たけ 竹武岳|たて 立館建|たに 谷|たま 玉多摩|だ 田多|つ 津|つき 月築|つる 鶴|と 戸|とり 鳥取酉|な 名奈那菜|なが 長永|なか 中仲|なみ 波並浪|にし 西|ぬま 沼|の 野乃|はか 墓|はし 橋端|ばし 橋|はま 浜濱|はな 花鼻華|はら 原腹|はる 春晴
        ひがし 東|ひめ 姫媛|ひろ 広弘|ふじ 藤富|ふね 船舟|ふる 古降|ほし 星|ま 真間馬摩|まき 牧巻槙|まち 町街待|まつ 松末|まる 丸円|みず 水瑞|みち 道路|みなと 港湊|みね 峰峯嶺|みや 宮|むら 村|もと 本元|もり 森守|やま 山|ゆ 湯油由|ゆき 雪行|よこ 横|よし 吉芳|あい 愛会相藍|あき 秋明|あさ 朝浅麻|あし 足芦|あと 跡後痕址|あま 天尼海雨
        ふん 墳噴憤粉|かき 垣柿|かげ 影陰|かど 門角|がた 型形潟方|かた 潟方形型|かべ 壁|くに 国邦|けい 景計渓系形敬慶恵|げき 劇激|ざ 座|さと 里郷|すな 砂|そう 奏|ちゃ 茶|つか 塚|つぼ 壷坪壺|てら 寺照|でら 寺|とこ 床|にわ 庭|はね 羽|はた 畑旗幡|ふくろ 袋|まど 窓|みつ 三満光|め 女目|ゆう 夕|ろう 浪|わん 湾碗|ろ 呂|うん 運雲|うつ 宇|ばく 瀑爆|ば 場馬羽
        かん 岩|こう 洪|ごく 極獄|こん 今根紺昆|さん 桟|しき 敷式識色|しつ 湿室|しょく 植食色職|じん 尋|すう 数|せん 線|だん 段団壇男|たん 炭丹短端探|だけ 岳竹|づか 塚|とく 徳特得|はい 廃拝|ひら 平|ぶ 部|ぼく 牧木北|みん 民|もく 木|よく 浴|りき 力|りょく 緑|わき 脇
        """

    /// 旧字と新字、異体字。はじめの字にそろえる
    private static let variants = """
        園薗 円圓 国國 広廣 沢澤 竜龍 浜濱 島嶋嶌 滝瀧 桜櫻 宝寳寶 鉄鐵 浅淺 厳嚴 蔵藏 万萬 会會 駅驛 旧舊 静靜 縄繩 恵惠 寿壽 栄榮 斎齋 斉齊 辺邊邉 高髙 崎﨑嵜 真眞 図圖 学學 気氣 礼禮 仏佛 亀龜 鴎鷗 桧檜 篭籠
        曽曾 富冨 峰峯 岳嶽 館舘 県縣 芸藝 楽樂 観觀 関關 帯帶 対對 弁辨瓣辯 顕顯 鶏鷄 桟棧 渋澁 焼燒 条條 浄淨 続續 滞滯 体體 台臺 択擇 団團 昼晝 鋳鑄 庁廳 塩鹽 灯燈 読讀 弐貳 麦麥 蛮蠻 黒黑 払拂 並竝 翠翆 豊豐
        歩步 宮宫 黄黃 緑綠 歴歷 恋戀 炉爐 労勞 楼樓 湾灣 壷壺 祇祗 姫姬 熊熋 鯵鰺 遙遥 槙槇 桑桒 壱壹 双雙 聖聖 戸戶 戦戰 専專 窓窗 総總 粋粹 瀬瀨 巌巖 経經 渓溪 蛍螢 権權 県縣 茎莖 覚覺 岡岡 殻殼 巻卷 検檢 剣劍 険險
        """

    /// 形が似ていて、選び間違える字（読みは違う）
    private static let lookalikes = "末未 土士 己巳已 荻萩 網綱 塔搭 鍾鐘鐘 候侯 微徴 苔若 択沢 播幡 栗粟 柿柹 間問 輪倫 績積 壁璧 幣弊 坂阪 郷卿"

    private static let soundIds: [Character: [Int]] = {
        var ids: [String: Int] = [:]
        var out: [Character: [Int]] = [:]
        for group in sounds.split(whereSeparator: { $0 == "|" || $0 == "\n" }) {
            let parts = group.split(separator: " ")
            guard parts.count == 2 else { continue }
            let id = ids[String(parts[0])] ?? ids.count
            ids[String(parts[0])] = id
            for ch in parts[1] { out[canon(ch), default: []].append(id) }
        }
        return out
    }()

    private static let canonical: [Character: Character] = {
        var out: [Character: Character] = [:]
        for group in variants.split(whereSeparator: \.isWhitespace) {
            guard let head = group.first else { continue }
            for ch in group.dropFirst() where ch != head { out[ch] = head }
        }
        return out
    }()

    private static let looks: [Character: Set<Character>] = {
        var out: [Character: Set<Character>] = [:]
        for group in lookalikes.split(separator: " ") { for ch in group { out[ch, default: []].formUnion(group) } }
        return out
    }()

    /// 旧字と異体字をそろえる
    static func canon(_ c: Character) -> Character { canonical[c] ?? c }

    /// 変換や選ぶときに間違える漢字の組か（どちらも `canon` した字）
    static func confusable(_ a: Character, _ b: Character) -> Bool {
        if looks[a]?.contains(b) == true { return true }
        guard let x = soundIds[a], let y = soundIds[b] else { return false }
        return x.contains { y.contains($0) }
    }

    // MARK: - 比べる形

    /// 1つの言葉を、比べる形にしたもの
    struct Form: Hashable, Sendable {
        /// 書き方の違いをならした字（旧字を新字に、片仮名を平仮名に、長音と「ッ」と「・」を除く、小さい字を大きい字に）
        let light: [Character]
        /// さらに濁点と半濁点を外した字
        let plain: [Character]
        /// `plain` の字の番号（速い下見に使う・`mayBeClose`）
        let code: [UInt32]
        /// 小さい字も除いた字（「マチピチュ」と「マチュピチュ」）
        let bones: [Character]
        /// 仮名だけの言葉か
        let isKana: Bool
        let hasKatakana: Bool
        let hasHiragana: Bool
        /// 長音と「ッ」の数
        let marks: Int
        /// 小さい字（ャュョなど）の数
        let smalls: Int
        /// 長音の数
        let bars: Int

        init(_ word: some StringProtocol) {
            hasKatakana = word.unicodeScalars.contains { SearchSentence.isKatakana($0) && $0 != "ヶ" && $0 != "ヵ" && $0 != "\u{30FB}" }
            var light: [Character] = []
            var bones: [Character] = []
            var yaAt = Set<Int>()
            for ch in SearchFold.kana(String(word)) {
                let next = WordTypo.canon(ch)
                switch next {
                case "ー", "っ", "\u{30FB}", "=", "-", "'", "’", ".", " ", "\u{3000}": continue
                case "ゔ": light.append("ぶ"); bones.append("ぶ"); continue
                default: break
                }
                // 「シャトル」はシアトルではない。平仮名は、小さい字を大きく打つことがある（「たいしや」）
                if next == "ゃ", hasKatakana { yaAt.insert(light.count) }
                guard let small = WordTypo.small[next] else { light.append(next); bones.append(next); continue }
                // 「ヴァ」「ヴィ」は「バ」「ビ」、「ファ」「ティ」は「ハ」「チ」
                if let last = light.last, let row = WordTypo.joined[String([last, next])] { light[light.count - 1] = row } else { light.append(small) }
            }
            var longO = false
            for i in light.indices.dropFirst() {
                // 「イタリヤ」と「イタリア」、「とおだいじ」と「とうだいじ」
                if light[i] == "や", !yaAt.contains(i), WordTypo.iRow.contains(light[i - 1]) { light[i] = "あ" }
                // 「ほううんじ」の2つ目の「う」は、のばす音ではない
                longO = light[i] == "う" && !longO && WordTypo.oRow.contains(light[i - 1])
                if longO { light[i] = "お" }
                if light[i] == "ぢ" { light[i] = "じ" }
                if light[i] == "づ" { light[i] = "ず" }
            }
            self.light = light
            plain = light.map { WordTypo.voiceless[$0] ?? $0 }
            code = plain.map { $0.unicodeScalars.first?.value ?? 0 }
            self.bones = bones
            isKana = light.allSatisfy(WordTypo.isKana)
            smalls = word.reduce(0) { $0 + ("ぁぃぅぇぉゃゅょァィゥェォャュョ".contains($1) ? 1 : 0) }
            bars = word.reduce(0) { $0 + ($1 == "ー" ? 1 : 0) }
            hasHiragana = word.contains(where: WordTypo.isKana)
            marks = word.reduce(0) { $0 + ("ーッっ".contains($1) ? 1 : 0) }
        }
    }

    private static let small: [Character: Character] = ["ぁ": "あ", "ぃ": "い", "ぅ": "う", "ぇ": "え", "ぉ": "お", "ゃ": "や", "ゅ": "ゆ", "ょ": "よ", "ゎ": "わ"]
    private static let joined: [String: Character] = ["ぶぁ": "ば", "ぶぃ": "び", "ぶぇ": "べ", "ぶぉ": "ぼ", "てぃ": "ち", "でぃ": "じ", "ふぁ": "は", "ふぃ": "ひ", "ふぇ": "へ", "ふぉ": "ほ"]
    private static let iRow: Set<Character> = Set("いきしちにひみりぎじぢびぴ")
    private static let oRow: Set<Character> = Set("おこそとのほもよろごぞどぼぽ")
    private static let voiceless: [Character: Character] = Dictionary(uniqueKeysWithValues:
        zip("がぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽ", "かきくけこさしすせそたちつてとはひふへほはひふへほ"))

    static func isKana(_ c: Character) -> Bool { c.unicodeScalars.first.map(SearchSentence.isHiragana) ?? false }
    static func isKanji(_ c: Character) -> Bool { c == "々" || c.unicodeScalars.first.map(SearchSentence.isKanji) ?? false }

    /// 近いかもしれないか。台帳の約3万の言葉のほとんどを、`rank` で字を比べる前に落とす（落としたものは `rank` でも必ず nil）
    /// `codes` の `start` から `count` 字が、台帳の言葉（`Form.code`）
    static func mayBeClose(_ typed: [UInt32], _ codes: [UInt32], at start: Int, count: Int) -> Bool {
        if typed.count == count {
            var off = 0
            for i in 0..<count where typed[i] != codes[start + i] {
                off += 1
                if off > 2 { return false }
            }
            return true
        }
        // 1字の抜けや余り: 頭からと終わりから、続けて同じ字を数える。頭の字は同じ
        let short = min(typed.count, count)
        guard typed[0] == codes[start] else { return false }
        var head = 0, tail = 0
        while head < short, typed[head] == codes[start + head] { head += 1 }
        while tail < short, typed[typed.count - 1 - tail] == codes[start + count - 1 - tail] { tail += 1 }
        return head + tail >= short
    }

    /// 打った言葉が、この名前の打ち間違いと言える近さか。言えなければ nil。
    ///
    /// 2026-12-25 判断: 仮名は1字違うだけで別の言葉になる（アイルランドとアイスランド、バイキングとハイキング）。
    /// 台帳の文と、国語の辞書の言葉を約1万5千語流し、別の言葉まで直した形を1つずつ外して決めた
    static func rank(_ typed: Form, _ name: Form) -> Rank? {
        let a = typed.light, b = name.light
        if a == b {
            // 「しゃくなげ」と「シャクナゲ」。片仮名の名前を平仮名で打ったときは、長い言葉だけ（「本土といえる島」と「イエル島」）
            if typed.hasHiragana, !name.hasHiragana { return name.isKana && b.count >= 5 ? .spelling : nil }
            // 「ジンジャー」と「じんじゃ」
            if name.isKana, name.hasHiragana, typed.hasKatakana, typed.marks != name.marks { return nil }
            return b.count >= 4 || !name.isKana ? .spelling : nil
        }
        if a.count == b.count {
            var swapped = 0, voiced = 0, rows = 0, kept = 0
            for i in a.indices {
                if a[i] == b[i] {
                    if !isKana(b[i]) || (name.hasKatakana && !typed.hasHiragana) { kept += 1 }
                } else if isKanji(a[i]), isKanji(b[i]) {
                    guard confusable(a[i], b[i]) else { return nil }
                    swapped += 1
                } else if typed.plain[i] == name.plain[i] { voiced += 1 } else if "らりるれろ".contains(a[i]), "らりるれろ".contains(b[i]) { rows += 1 } else { return nil }
            }
            if rows > 0 {
                // 「バルセルナ」と「バルセロナ」（片仮名の、ラ行の1字だけ）
                return rows == 1 && swapped + voiced == 0 && typed.hasKatakana && !typed.hasHiragana && name.isKana && name.hasKatakana && b.count >= 5 && a[0] == b[0]
                    && a.last == b.last && typed.marks == name.marks ? .letter : nil
            }
            // 片仮名の濁点は、頭の字のほかの1つだけ（「バイキング」はハイキングではなく、「カールズバッド」と「カールスバート」は別の所）
            // 4字は、「ッ」か長音まで同じときだけ（「ビックベン」はビッグ・ベン、「マナヅル」はマナスルではない）
            if swapped == 0 {
                guard b.count >= 4, typed.hasKatakana == name.hasKatakana, typed.hasHiragana == name.hasHiragana else { return nil }
                if !typed.hasKatakana { return .sound }
                return voiced == 1 && a[0] == b[0] && typed.marks == name.marks && (b.count >= 5 || name.marks > 0) ? .sound : nil
            }
            // 漢字の入れ替えは、5字以上の名前で2つまで。残りの字で同じ名前と分かること（「幻の桜」と「幻の柵」は別の物）
            return voiced == 0 && kept >= 2 && swapped <= (b.count >= 5 ? 2 : 1) ? .sound : nil
        }
        // 「けんろくえ」と「けんろくえん」（平仮名で打った、6字からの読みの、抜けた1字か余った1字）
        guard typed.isKana, name.isKana, !typed.hasKatakana, !name.hasKatakana, b.count >= 6, abs(a.count - b.count) == 1 else {
            // 「マチピチュ」と「マチュピチュ」（小さい字が抜けた片仮名）
            return typed.hasKatakana && name.hasKatakana && b.count >= 6 && typed.bones == name.bones ? .letter : nil
        }
        let (long, short) = a.count > b.count ? (a, b) : (b, a)
        // 抜けやすい字だけ（「しょうこう」は焼香で、しょうこうじではない）
        guard let at = long.indices.first(where: { $0 >= short.count || long[$0] != short[$0] }), at > 0, "んいうお".contains(long[at]),
              // 途中の字は、長い読みだけ（「式場」と「しきんじょう」）
              at == long.count - 1 || b.count >= 8,
              long[(at + 1)...].elementsEqual(short[at...]) else { return nil }
        return .letter
    }
}
