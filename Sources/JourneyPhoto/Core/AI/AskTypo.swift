import Foundation

/// 「AI に聞く」の打ち間違いを直す（2026-12-24 判断。前は「兼六円」「鍾乳胴」が、どの所にも当たらず0件か、関係のない所になっていた）。
///
/// 質問の中の、**どの条件にもどの場所にも当たらなかった言葉だけ**を、台帳の名前、読み、地名、見たいものの言葉と比べる。
/// - 1つに決まるときだけ直す。2つ以上に割れたら直さない。近いものが無ければ、今までどおり
/// - 直したら、何で探したかを答えの頭に1行で出す（`line`）
/// - 守り（`AskGuard`）は、元の文と、直した文（`Fix.question`）の両方にかける（`AskEngine.answer`）
///
/// 近さの決まりは `WordTypo`。「探す」の「もしかして」も、同じ表と同じ決まりで引く（`SpotSuggest`）。
enum AskTypo {

    struct Fix: Equatable, Sendable {
        /// 直した質問の文
        let question: String
        /// 打った言葉と、探した言葉
        let words: [Word]
        struct Word: Equatable, Sendable { let typed: String, meant: String }
        /// 「兼六園」（いくつかあれば「兼六園」「紅葉」）
        var meant: String { words.map { L("「\($0.meant)」", "\"\($0.meant)\"") }.joined(separator: L("", ", ")) }
        /// 答えの頭の1行（観光スポットを探した回）
        var line: String { L("\(meant)で探しました", "Searched for \(meant)") }
        /// 観光スポットを探さずに、AI が文で答えた回（撮り方、設定、料金）の1行
        var readLine: String { L("\(meant)のこととして答えます", "Answering about \(meant)") }
        /// AI に渡す材料の1文
        var about: String { words.map { "質問の「\($0.typed)」は「\($0.meant)」の打ち間違いとみた。" }.joined() }

        /// 答えの頭に出す1行。探してもいないのに「探しました」と言わない。AI を使えず、探してもいない回は、何も付けない
        func headLine(for answer: AskAnswer, searched: Bool) -> String? {
            guard answer.engine != .refused, answer.state != .failed else { return nil }
            return searched ? line : answer.usedAI ? readLine : nil
        }
    }

    /// 比べる相手の1つ
    struct Target: Sendable {
        /// 質問に入れる字（索引を引く形）
        let key: String
        /// 画面に出す字（台帳の綴り）
        let shown: String
        let form: WordTypo.Form
        let hit: AskSpotIndex.Hit
        /// よく知られた所か（短い名前は、よく知られた所だけを直す相手にする）
        let wellKnown: Bool
        let famous: Bool

        func isSame(_ other: Target) -> Bool {
            // 同じ字なら、地名、見たいもの、名前のどれと読むかは索引が決める（`AskSpotIndex.matches`）
            if key == other.key { return true }
            switch (hit, other.hit) {
            // 別名と正式な名前。同じ所を指していれば1つと数える
            case (.spots(let a), .spots(let b)): return !Set(a).isDisjoint(with: b)
            default: return hit == other.hit
            }
        }
    }

    /// 比べる相手の一覧。字の数ごとに分けてある。索引1つに1回だけ、初めて要るときに作る
    final class Targets: @unchecked Sendable {
        private let lock = NSLock()
        private var made: [Int: [Target]]?
        func byLength(_ make: () -> [Target]) -> [Int: [Target]] {
            lock.lock(); defer { lock.unlock() }
            if let made { return made }
            let out = Dictionary(grouping: make(), by: \.form.light.count)
            made = out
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
        guard !AskQuery.asksHowToUse(question) else { return nil }
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        var chars = Array(SearchSentence.fold(trimmed).lowercased())
        let typedChars = Array(trimmed)
        let typed = typedChars.count == chars.count ? typedChars : chars
        let known = knownRanges(in: chars, index: index)
        var found: [(range: Range<Int>, target: Target)] = []
        var blocked = [Bool](repeating: false, count: chars.count)
        for range in windows(chars, known: known) where !blocked[range].contains(true) {
            switch match(chars[range], index: index) {
            case .none: continue
            case .split: for i in range { blocked[i] = true }
            case .one(let target):
                // 「マツモト電器」「ホテルトウキョウ」は、片仮名で書いた別の名前
                let joined = [range.lowerBound - 1, range.upperBound].contains { i in
                    chars.indices.contains(i) && [.kanji, .katakana].contains(Kind(chars[i]))
                }
                if joined, target.form.isKana, target.form.hasHiragana, chars[range].contains(where: { Kind($0) == .katakana }) { continue }
                // 直した文から、直した言葉がそのとおりに読めるものだけ
                guard reads(target, at: range, in: chars, index: index) else { continue }
                for i in range { blocked[i] = true }
                found.append((range, target))
            }
            if found.count >= maxFixes { break }
        }
        guard !found.isEmpty else { return nil }
        found.sort { $0.range.lowerBound < $1.range.lowerBound }
        let words = found.map { Fix.Word(typed: String(typed[$0.range]), meant: $0.target.shown) }
        var text = typed
        for f in found.reversed() {
            chars.replaceSubrange(f.range, with: Array(f.target.key))
            // 名前の出し方に使うので、台帳の綴りで入れる（空白を除いて同じ字のとき）
            let shown = f.target.shown.filter { !$0.isWhitespace }
            text.replaceSubrange(f.range, with: Array(AskSpotIndex.key(shown) == f.target.key ? shown : f.target.key))
        }
        return Fix(question: String(text), words: words)
    }

    private static func reads(_ target: Target, at range: Range<Int>, in chars: [Character], index: AskSpotIndex) -> Bool {
        var fixed = chars
        fixed.replaceSubrange(range, with: Array(target.key))
        let end = range.lowerBound + target.key.count
        return index.matches(in: fixed).contains { $0.range.lowerBound <= range.lowerBound && $0.range.upperBound >= end }
    }

    /// 比べる相手を先に作っておく（最初の質問を待たせない・`AskSpotIndexCache.warm`）
    static func prepare(_ index: AskSpotIndex) { _ = index.typoTargets.byLength { all(index) } }

    /// 1つの言葉だけを打ったとき（「探す」の欄）の、直した相手
    static func target(of word: String, index: AskSpotIndex) -> Target? {
        let chars = Array(SearchSentence.fold(word).lowercased().filter { !$0.isWhitespace })
        guard chars.count >= 2, !index.matches(in: chars).contains(where: { $0.range.count == chars.count }) else { return nil }
        if case .one(let target) = match(chars[...], index: index) { return target }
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

    private enum Match { case none, one(Target), split }

    private static func match(_ word: ArraySlice<Character>, index: AskSpotIndex) -> Match {
        let form = WordTypo.Form(String(word))
        guard form.light.count >= 2 else { return .none }
        let targets = index.typoTargets.byLength { all(index) }
        var best: WordTypo.Rank?
        var hits: [Target] = []
        for length in (form.light.count - 1)...(form.light.count + 1) {
            for t in targets[length] ?? [] {
                guard WordTypo.mayBeClose(form, t.form), let rank = WordTypo.rank(form, t.form), best.map({ rank <= $0 }) ?? true, allows(t, form, rank) else { continue }
                if best.map({ rank < $0 }) ?? true { hits = [] }
                best = rank
                hits.append(t)
            }
        }
        guard let first = hits.first else { return .none }
        guard hits.allSatisfy({ $0.isSame(first) }) else { return .split }
        return .one(first)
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
            // 台帳に「大聖堂」のような、種類の言葉そのままの名前や別名がある
            if AskSpotIndex.topicsByWord[t.key] != nil { return fixableTopics.contains(t.key) }
            // 「高雄山」は高尾山ではなく、「高島城」は広島城ではない
            let tail = commonTails.first { typed.light.suffix($0.count).elementsEqual($0) && t.form.light.suffix($0.count).elementsEqual($0) }
            if let tail, count - tail.count <= 2 { return false }
            // 3字の名前は、とりわけ名の通った所だけ
            return count > 5 || (count > 3 ? t.wellKnown : t.famous)
        }
    }

    /// 比べる相手: 観光スポットの名前と読み、地名とその読み、見たいものの言葉
    private static func all(_ index: AskSpotIndex) -> [Target] {
        var out: [Target] = []
        func add(_ key: String, _ shown: String, _ hit: AskSpotIndex.Hit, rows: [Int] = []) {
            guard key.count >= 2 else { return }
            out.append(Target(key: key, shown: shown, form: .init(key), hit: hit,
                              wellKnown: rows.contains(where: index.wellKnown.contains), famous: rows.contains(where: index.famous.contains)))
        }
        for (key, rows) in index.names { add(key, index.written[key] ?? key, .spots(rows), rows: rows) }
        for (key, rows) in index.readings { add(key, key, .spots(rows), rows: rows) }
        for (key, place) in index.places { add(key, key, .place(place)) }
        for (key, place) in index.kanaPlaces { add(key, key, .place(place)) }
        for (key, topics) in AskSpotIndex.topicsByWord { if let t = topics.first { add(key, key, .topic(t)) } }
        for (key, topic) in AskSpotIndex.kanaTopics { add(key, key, .topic(topic)) }
        return out
    }
}
