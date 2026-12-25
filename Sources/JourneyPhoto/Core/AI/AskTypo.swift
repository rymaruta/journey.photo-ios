import Foundation

/// 「AI に聞く」の打ち間違いを直す（2026-12-24 判断。前は「兼六円」「鍾乳胴」が、どの所にも当たらず0件か、関係のない所になっていた）。
///
/// 質問の中の、**どの条件にもどの場所にも当たらなかった言葉だけ**を、台帳の名前、読み、地名、見たいものの言葉と比べる。
/// - 1つに決まるときだけ直す。2つ以上に割れたら直さない。近いものが無ければ、今までどおり
/// - 直したら、何で探したかを答えの頭に1行で出す（`Fix.headLine`）
/// - 守り（`AskGuard`）は、元の文と、直した文（`Fix.question`）の両方にかける（`AskEngine.answer`）
///
/// 近さの決まりは `WordTypo`。「探す」の「もしかして」も、同じ表と同じ決まりで引く（`SpotSuggest`）。
enum AskTypo {

    struct Fix: Equatable, Sendable {
        /// 直した質問の文
        let question: String
        /// 打った言葉と、探した言葉
        let words: [Word]
        struct Word: Equatable, Sendable {
            let typed: String, meant: String
            /// 書き方が違うだけの、正しい言葉（「関ヶ原」と「関ケ原」）
            var isSpelling = false
        }

        private static func quoted(_ words: [Word]) -> String {
            words.map { L("「\($0.meant)」", "\"\($0.meant)\"") }.joined(separator: L("", ", "))
        }

        /// AI に渡す材料の1文
        var about: String {
            words.map { w in
                w.isSpelling ? "質問の「\(w.typed)」は、観光スポットの情報では「\(w.meant)」と書く。" : "質問の「\(w.typed)」は「\(w.meant)」の打ち間違いとみた。"
            }.joined()
        }

        /// 答えの頭に出す1行。探してもいないのに「探しました」と言わない。AI を使えず、探してもいない回は、何も付けない
        /// - 観光スポットを探した回: 「「兼六園」で探しました」。直した言葉が、外してほしいと書かれた物だけなら「「水族館」を除いて探しました」
        /// - 探さずに、AI が文で答えた回（撮り方、設定、料金）: 「「兼六園」のこととして答えます」
        func headLine(for answer: AskAnswer, searched: Bool, conditions: AskConditions) -> String? {
            guard answer.engine != .refused, answer.state != .failed, searched || answer.usedAI else { return nil }
            let kept = Self.quoted(words.filter { !conditions.turnedDown($0.meant) })
            guard !kept.isEmpty else {
                let out = Self.quoted(words)
                return searched ? L("\(out)を除いて探しました", "Searched without \(out)") : nil
            }
            return searched ? L("\(kept)で探しました", "Searched for \(kept)") : L("\(kept)のこととして答えます", "Answering about \(kept)")
        }
    }

    /// 比べる相手の1つ。台帳に約3万あるので、控え（`Targets`）には字だけを持ち、近い物だけをこの形にする
    struct Target: Sendable {
        /// 質問に入れる字（索引を引く形）
        let key: String
        let form: WordTypo.Form
        /// 何と読むか（`AskSpotIndex.matches` と同じ順）
        let hit: AskSpotIndex.Hit
        /// この字を名前か読みに持つ所
        let rows: [Int]
        /// 台帳の綴り
        let shown: String
        /// よく知られた所か（短い名前は、よく知られた所だけを直す相手にする）
        let wellKnown: Bool
        let famous: Bool
        /// 別名ではなく、正式な名前か
        let official: Bool

        init(_ key: String, index: AskSpotIndex) {
            self.key = key
            form = .init(key)
            rows = index.names[key] ?? index.readings[key] ?? []
            shown = index.written[key] ?? key
            wellKnown = rows.contains(where: index.wellKnown.contains)
            famous = rows.contains(where: index.famous.contains)
            official = index.official.contains(key)
            hit = Self.hit(key, rows, index)
        }

        private static func hit(_ key: String, _ rows: [Int], _ index: AskSpotIndex) -> AskSpotIndex.Hit {
            let place = index.places[key]
            if let place { if case .cities = place.area {} else { return .place(place) } }
            if let topic = AskSpotIndex.topicsByWord[key]?.first { return .topic(topic) }
            if let place = place ?? index.kanaPlaces[key] { return .place(place) }
            if let topic = AskSpotIndex.kanaTopics[key] { return .topic(topic) }
            return .spots(rows)
        }

        /// 別名と正式な名前のように、同じ物を指しているか
        func isSame(_ other: Target) -> Bool {
            hit == other.hit || !Set(rows).isDisjoint(with: other.rows)
        }
    }

    /// 比べる相手の字の一覧と、直した結果の控え。索引1つに1つ。一覧は、初めて要るときに1回だけ作る。
    ///
    /// 2026-12-25 判断: 前は比べる形（字の配列4本）を全部の名前に持たせ、約42MB あった。いまは下見に使う字の番号だけを、1本の配列に詰める
    final class Targets: @unchecked Sendable {
        /// 字の数が同じ言葉の組
        struct Group {
            var keys: [String] = []
            /// 比べる字（`WordTypo.Form.code`）を、言葉の順に並べた物
            var codes: [UInt32] = []
        }
        private let lock = NSLock()
        private var made: [Int: Group]?
        private var fixes: [String: Fix?] = [:]

        func byLength(_ index: AskSpotIndex) -> [Int: Group] {
            lock.lock(); defer { lock.unlock() }
            if let made { return made }
            var out: [Int: Group] = [:]
            for key in AskTypo.keys(index) {
                let code = WordTypo.Form(key).code
                out[code.count, default: Group()].keys.append(key)
                out[code.count]?.codes += code
            }
            made = out
            return out
        }

        /// 続きの質問のたびに、前の質問を全部比べ直さない
        func fix(_ question: String, _ make: () -> Fix?) -> Fix? {
            lock.lock()
            if let hit = fixes[question] { lock.unlock(); return hit }
            lock.unlock()
            let out = make()
            lock.lock(); defer { lock.unlock() }
            if fixes.count >= 64 { fixes = [:] }
            fixes[question] = .some(out)
            return out
        }
    }

    /// 短い名前（寺や神社の4字まで）を直す相手にする、知られ具合の下の端。
    /// 「法泉寺」と「宝泉寺」のように、読みが同じで別の所が各地にあるので、名の通った所だけにする
    static let knownFame = 5
    static let famousFame = 7
    /// 1つの質問で直す言葉の上限
    static let maxFixes = 2

    /// 直せる言葉があれば、直した質問。無ければ nil
    static func fix(_ question: String, index: AskSpotIndex) -> Fix? {
        index.typoTargets.fix(question) { make(question, index: index) }
    }

    private static func make(_ question: String, index: AskSpotIndex) -> Fix? {
        guard !AskQuery.asksHowToUse(question) else { return nil }
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        var chars = Array(SearchSentence.fold(trimmed).lowercased())
        let typedChars = Array(trimmed)
        let typed = typedChars.count == chars.count ? typedChars : chars
        let known = knownRanges(in: chars, index: index)
        var found: [(range: Range<Int>, target: Target, word: Fix.Word)] = []
        var blocked = [Bool](repeating: false, count: chars.count)
        for range in windows(chars, known: known) where !blocked[range].contains(true) {
            // 同じ打ち間違いを何度書いても、1つと数える
            if found.count > 0, !found.contains(where: { $0.word.typed == String(typed[range]) }),
               SearchSentence.unique(found.map(\.word)).count >= maxFixes { continue }
            switch match(chars[range], index: index) {
            case .none: continue
            case .split: for i in range { blocked[i] = true }
            case .one(let target, let rank):
                // 「マツモト電器」「ホテルトウキョウ」は、片仮名で書いた別の名前
                let joined = [range.lowerBound - 1, range.upperBound].contains { i in
                    chars.indices.contains(i) && [.kanji, .katakana].contains(Kind(chars[i]))
                }
                if joined, target.form.isKana, target.form.hasHiragana, chars[range].contains(where: { Kind($0) == .katakana }) { continue }
                // 直した文から、直した言葉がそのとおりに読めるものだけ
                guard reads(target, at: range, in: chars, index: index) else { continue }
                for i in range { blocked[i] = true }
                found.append((range, target, .init(typed: String(typed[range]), meant: target.shown, isSpelling: rank == .spelling)))
            }
        }
        guard !found.isEmpty else { return nil }
        found.sort { $0.range.lowerBound < $1.range.lowerBound }
        var text = typed
        for f in found.reversed() {
            chars.replaceSubrange(f.range, with: Array(f.target.key))
            // 名前の出し方に使うので、台帳の綴りで入れる（空白を除いて同じ字のとき）
            let shown = f.target.shown.filter { !$0.isWhitespace }
            text.replaceSubrange(f.range, with: Array(AskSpotIndex.key(shown) == f.target.key ? shown : f.target.key))
        }
        return Fix(question: String(text), words: SearchSentence.unique(found.map(\.word)))
    }

    private static func reads(_ target: Target, at range: Range<Int>, in chars: [Character], index: AskSpotIndex) -> Bool {
        var fixed = chars
        fixed.replaceSubrange(range, with: Array(target.key))
        let end = range.lowerBound + target.key.count
        return index.matches(in: fixed).contains { $0.range.lowerBound <= range.lowerBound && $0.range.upperBound >= end }
    }

    /// 比べる相手を先に作っておく（最初の質問を待たせない・`AskSpotIndexCache.warm`）
    static func prepare(_ index: AskSpotIndex) { _ = index.typoTargets.byLength(index) }

    /// 1つの言葉だけを打ったとき（「探す」の欄）の、直した相手
    static func target(of word: String, index: AskSpotIndex) -> Target? {
        let chars = Array(SearchSentence.fold(word).lowercased().filter { !$0.isWhitespace })
        guard chars.count >= 2, !index.matches(in: chars).contains(where: { $0.range.count == chars.count }) else { return nil }
        if case .one(let target, _) = match(chars[...], index: index) { return target }
        return nil
    }

    // MARK: - どこを見るか

    /// もう読めている字（地名、名前、見たいもの、情報に無いことの言葉）の範囲
    private static func knownRanges(in chars: [Character], index: AskSpotIndex) -> [Range<Int>] {
        let text = String(chars)
        var out = index.matches(in: chars).map(\.range)
        for w in AskGap.allCases.flatMap(\.words) where text.contains(w) { out += AskConditions.ranges(of: Array(w), in: chars) }
        return out
    }

    /// 言葉の切れ目で囲まれた、まだ読めていない字のある範囲。長いものから
    private static func windows(_ chars: [Character], known: [Range<Int>]) -> [Range<Int>] {
        var covered = [Bool](repeating: false, count: chars.count)
        for r in known { for i in r { covered[i] = true } }
        let starts = Set(known.map(\.lowerBound)), ends = Set(known.map(\.upperBound))
        let kinds = chars.map(Kind.init)
        func canStart(_ i: Int) -> Bool {
            guard kinds[i] != .other, chars[i] != "\u{30FB}", chars[i] != "ー" else { return false }
            // 「はスウェーデン」の「は」、「のライトアップ」の「の」
            if kinds[i] == .hiragana, chars[i] != "お", i + 1 < chars.count, kinds[i + 1] != .hiragana { return false }
            if i == 0 || ends.contains(i) { return true }
            if kinds[i] == .hiragana { return AskKana.starts(chars, i) }
            return kinds[i - 1] != kinds[i]
        }
        func canEnd(_ end: Int) -> Bool {
            if chars[end - 1] == "\u{30FB}" { return false }
            if String(chars[end...].prefix(3)).range(of: styleTails, options: .regularExpression) != nil { return false }
            // 「けんろくえに」の「に」、「バンコックのお寺」の「のお」まで入れない
            if chars[end - 1] == "お" || ("のにでとがはをもへ".contains(chars[end - 1]) && AskKana.ends(chars, at: end - 1)) { return false }
            if end == chars.count || starts.contains(end) { return true }
            // 「兼六円以外で」「兼六円周辺の」
            if kinds[end - 1] == .kanji, ["以外", "周辺", "付近", "近辺", "近く", "周り"].contains(String(chars[end...].prefix(2))) { return true }
            // 「名古屋行き」「高千穂訪れる」「天空の白い」の送り仮名の前で切らない。後ろが平仮名なら、助詞のときだけ
            if kinds[end] == .hiragana { return AskKana.ends(chars, at: end) }
            if kinds[end - 1] == .hiragana { return true }
            return kinds[end] != kinds[end - 1]
        }
        var out: [Range<Int>] = []
        for start in chars.indices where canStart(start) {
            for end in (start + 1)...chars.count {
                if kinds[end - 1] == .other { break }
                let range = start..<end
                guard range.count >= 2, range.count <= 24, canEnd(end), covered[range].contains(false) else { continue }
                // 読めていない字が助詞だけ（「京都の紅葉」の「の」）なら、打ち間違いではない
                guard range.contains(where: { !covered[$0] && (kinds[$0] != .hiragana || kinds[start] == .hiragana) }) else { continue }
                // 2字の地名は、語が切れているときだけ（「五条大橋」の「五条」）
                if range.count == 2, (start > 0 && kinds[start - 1] == .kanji) || (end < chars.count && kinds[end] == .kanji) { continue }
                if AskConditions.notKeywords.contains(String(chars[range])) { continue }
                out.append(range)
            }
        }
        return out.sorted { ($1.count, $0.lowerBound) < ($0.count, $1.lowerBound) }
    }

    private enum Kind: Equatable {
        case kanji, katakana, hiragana, latin, other
        init(_ c: Character) {
            guard let s = c.unicodeScalars.first else { self = .other; return }
            if WordTypo.isKanji(c) { self = .kanji }
            // 「天橋立ヶ」の「ヶ」は漢字の並びの中の字。中黒は片仮名の名前の中の字
            else if SearchSentence.isKatakana(s) { self = "ヶヵ".contains(c) ? .kanji : .katakana }
            else if SearchSentence.isHiragana(s) { self = .hiragana }
            else if s.isASCII, c.isLetter || c.isNumber { self = .latin }
            else { self = .other }
        }
    }

    // MARK: - 比べる

    private enum Match { case none, one(Target, WordTypo.Rank), split }

    private static func match(_ word: ArraySlice<Character>, index: AskSpotIndex) -> Match {
        let form = WordTypo.Form(String(word))
        let count = form.code.count
        guard count >= 2 else { return .none }
        let groups = index.typoTargets.byLength(index)
        var hits: [(target: Target, rank: WordTypo.Rank)] = []
        for length in (count - 1)...(count + 1) {
            guard length > 0, let group = groups[length] else { continue }
            for i in group.keys.indices where WordTypo.mayBeClose(form.code, group.codes, at: i * length, count: length) {
                let t = Target(group.keys[i], index: index)
                if let rank = WordTypo.rank(form, t.form), allows(t, form, rank) { hits.append((t, rank)) }
            }
        }
        guard let best = hits.map(\.rank).min() else { return .none }
        // 台帳の名前の頭か終わりにそのままある言葉は、正しい言葉（「万福寺庭園」の万福寺を、萬福寺に替えない）
        let typed = String(word)
        if word.count >= 3, index.names.keys.contains(where: { $0.hasPrefix(typed) || $0.hasSuffix(typed) }) { return .none }
        // 台帳の並びや辞書の並びで結果が変わらないよう、決まった順に並べる: 打った字に近い、正式な名前、名の通った所、字の順
        var ordered: [(target: Target, order: [Int])] = []
        for (t, rank) in hits where rank == best {
            ordered.append((t, [distance(word, t.key), t.official ? 0 : 1, t.famous ? 0 : t.wellKnown ? 1 : 2]))
        }
        ordered.sort { a, b in a.order == b.order ? a.target.key < b.target.key : a.order.lexicographicallyPrecedes(b.order) }
        let near = ordered.map(\.target)
        // 同じ物を指す言葉をつないでいって、1組にまとまるか（正式な名前と別名、別名と地名）
        var group = [near[0]], rest = Array(near.dropFirst())
        while let i = rest.firstIndex(where: { t in group.contains { $0.isSame(t) } }) { group.append(rest.remove(at: i)) }
        return rest.isEmpty ? .one(near[0], best) : .split
    }

    /// 打った字と違う字の数（抜けた字と余った字も数える）
    private static func distance(_ a: ArraySlice<Character>, _ b: String) -> Int {
        let b = Array(b)
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var last = row[0]
            row[0] = i + 1
            for j in b.indices {
                let next = min(row[j + 1] + 1, row[j] + 1, last + (x == b[j] ? 0 : 1))
                last = row[j + 1]
                row[j + 1] = next
            }
        }
        return row[b.count]
    }

    /// 名前の終わりの1字の、よくある変換の間違い（正しい字 → 打つ字）。
    ///
    /// 2026-12-25 判断: 終わりの字は、読みが同じでも別の言葉のことが多い（「観覧者」と観覧車、「一ノ蔵」は酒の名前、「名古屋行き」と名古屋港）。
    /// ここに挙げた、その字で終わる言葉がほかに無いか珍しい組だけを直す。
    /// 「美術感」は美術館に直さない: 「清潔感」「季節感」と同じ言い方で、「美術感のある街」と打つ人がいる。
    /// 直さなくても「美術感は見つからない」と伝わるが、直すと頼んでいない美術館が並ぶ
    private static let lastSlips: [Character: Set<Character>] = [
        "寺": ["時", "次"], "城": ["場"], "園": ["円", "縁", "宴"], "院": ["員", "因"], "塔": ["搭"], "洞": ["胴"], "郭": ["角", "格"], "閣": ["角"],
        "館": ["官"], "丘": ["久"], "墳": ["憤", "噴"], "沢": ["択"], "台": ["第"], "花": ["化"], "立": ["建"], "堂": ["同", "導"], "峡": ["狭"], "宮": ["偶"], "湖": ["胡"],
    ]

    /// 途中の字の変換の間違いを直す、見たいものの言葉。「大正堂」（店の名前）と大聖堂のように、似た別の言葉のある物は入れない
    private static let fixableTopics: Set<String> = [
        "鍾乳洞", "美術館", "博物館", "水族館", "動物園", "植物園", "遊園地", "展望台", "日本庭園", "紫陽花", "彼岸花", "曼珠沙華", "世界遺産", "露天風呂", "雪景色",
    ]

    /// 言葉のすぐ後ろがこれなら、所の名前ではない（「ヴィクトリア様式」「ヴィクトリア朝」「京都風」）
    private static let styleTails = "^(様式|朝(?!日|市|焼|食)|風(?!景)|時代|式|調|派|流|建築|料理|人(?![がの気])|語|系|産)"

    /// 名前の終わりの、どこにでも付く言葉。その前が2字までなら、1字違いは別の所（「向島大橋」と「江島大橋」）
    private static let commonTails = ["神社", "大社", "神宮", "大橋", "資料館", "記念館", "美術館", "博物館", "水族館", "動物園", "植物園", "公園", "庭園", "温泉", "高原", "海岸", "灯台", "展望台",
                                      "渓谷", "教会", "宮殿", "天満宮", "八幡宮", "城跡", "城", "山", "川", "駅", "港", "橋", "滝", "島", "湖", "池"].map(Array.init)

    /// 近くても直さない組。短い言葉は、別の言葉や別の所のことがある
    private static func allows(_ t: Target, _ typed: WordTypo.Form, _ rank: WordTypo.Rank) -> Bool {
        let count = t.form.light.count
        if rank == .spelling {
            guard count >= 3 || (count == 2 && !t.form.isKana) else { return false }
            if t.form.isKana {
                // 「イチヨウ」とイチョウ
                if count < 5, typed.smalls != t.form.smalls { return false }
                // 「一葉（いちよう）」といちょう、「逢坂（おうさか）」とおおさか
                // 「北山（ほくさん）」とほっくさん
                if !typed.hasKatakana, !t.form.hasKatakana, count < 5 || typed.marks != t.form.marks { return false }
                // 平仮名で打った片仮名の名前は、長いものと国と見たいものだけ（「じょうへん」とジョウフェン）
                if typed.hasHiragana, !t.form.hasHiragana, count < 6 {
                    switch t.hit {
                    case .topic: return true
                    case .place(let place): if case .countries = place.area { return true }; return false
                    case .spots, .other: return false
                    }
                }
            }
            // 長音だけの違いは、長い名前か名の通った所だけ（「キャンディー」はスリランカのキャンディではない）
            guard t.form.isKana, typed.bars != t.form.bars, count < 6 else { return true }
            switch t.hit {
            case .spots: return t.wellKnown
            case .place(let place): if case .countries = place.area { return true }; return false
            case .topic, .other: return true
            }
        }
        guard count >= 3 else { return false }
        if t.form.isKana {
            // 仮名の言葉は、濁点1つで別の言葉になる（「だいせいどう」と大青島、「しんじゅう」と信州、バイキングとハイキング）
            // 平仮名は、名の通った所の長い読みだけ（「式場」と「しきんじょう」、「転炭」と「てんだん」）
            if !typed.hasKatakana { return count >= 6 && (rank == .letter ? t.wellKnown : t.famous) }
            if case .spots = t.hit, t.famous { return true }
            if case .topic = t.hit { return false }
            // 小さい字が抜けた片仮名（「マチピチュ」）は、名の通った所だけ
            return count >= 5 && typed.light.count == count
        }
        let last = count - 1
        let lastSlip = typed.light[last] != t.form.light[last]
        let isPrefecture = { if case .place(let place) = t.hit, case .prefectures = place.area { return true }; return false }()
        // 「神者」「大者」は神社と大社だけ（「祇園者」は祇園社ではない）
        let shrine = lastSlip && t.form.light[last] == "社" && "者車".contains(typed.light[last]) && "神大".contains(t.form.light[last - 1])
        if lastSlip, !shrine, lastSlips[t.form.light[last]]?.contains(typed.light[last]) != true, !(isPrefecture && typed.light[last] == "堂") { return false }
        // 終わりの字だけの違いなら、そこは名前の芯ではない
        if typed.light.dropLast() == t.form.light.dropLast() { return true }
        switch t.hit {
        case .topic: return fixableTopics.contains(t.key)
        case .other: return false
        // 市や町は、読みの同じ別の町が各地にある。都道府県は47しか無く、似た字の別の県も無い
        case .place: return isPrefecture
        case .spots:
            // 「高雄山」は高尾山ではなく、「高島城」は広島城ではない
            let tail = commonTails.first { typed.light.suffix($0.count).elementsEqual($0) && t.form.light.suffix($0.count).elementsEqual($0) }
            if let tail, count - tail.count <= 2 { return false }
            // 3字の名前の芯は替えない（「光徳院」は高徳院ではなく、「宝隆寺」は法隆寺ではない。どれも本当にある寺）
            return count > 5 || (count > 3 && t.wellKnown)
        }
    }

    /// 比べる相手の言葉: 観光スポットの名前と読み、地名とその読み、見たいものの言葉
    fileprivate static func keys(_ index: AskSpotIndex) -> [String] {
        var out = Set(index.names.keys)
        out.formUnion(index.readings.keys)
        out.formUnion(index.places.keys)
        out.formUnion(index.kanaPlaces.keys)
        out.formUnion(AskSpotIndex.topicsByWord.keys)
        out.formUnion(AskSpotIndex.kanaTopics.keys)
        return out.filter { $0.count >= 2 }
    }
}
