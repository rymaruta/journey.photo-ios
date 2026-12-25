import Foundation

/// 「AI に聞く」の打ち間違いを直す（2026-12-24 判断。前は「兼六円」「鍾乳胴」が、どの所にも当たらず0件か、関係のない所になっていた）。
///
/// 質問の中の、**どの条件にもどの場所にも当たらなかった言葉だけ**を直す。2026-12-25 判断: 直り先を次の3つに絞った。
/// 前は台帳の名前、別名、市や国、一般の言葉のどれにも直していて、3回の読み直しのたびに、正しい質問が別の所に替わる形が見つかった
///（「長崎のメガネ橋」が群馬の橋に、「二ノ丸が残る城」が広島城だけに、「サンマリノ」がアメリカの図書館に）。
/// 1. 見たいものの言葉（`topics` の表）
/// 2. 都道府県の名前
/// 3. 名の通った観光スポットの正式な名前（`AskSpotIndex.wellKnown`）。別名は「五重塔」「唐門」のような各地にある言葉が多いので使わない
///
/// どれも、次のときは直さない:
/// - 打ったままの言葉が、台帳の名前、別名、案内の文にある（`appears`）
/// - 質問に別の場所が書いてあって、直り先がその中に無い（「高岡の瑞竜寺」は岐阜の瑞龍寺ではない・`fits`）
/// - 平仮名と片仮名の違いだけ（「フジヤマ」）
/// - 2つ以上に割れる
///
/// 直したら、何で探したかを答えの頭に1行で出す（`Fix.headLine`）。守り（`AskGuard`）は、元の文と、直した文（`Fix.question`）の両方にかける
///（`AskEngine.answer`）。近さの決まりは `WordTypo`。「探す」の「もしかして」も、同じ表と同じ決まりで引く（`SpotSuggest`）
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
        func headLine(for answer: AskAnswer, searched: Bool, conditions: AskConditions, place: String? = nil) -> String? {
            guard answer.engine != .refused, answer.state != .failed, searched || answer.usedAI else { return nil }
            let area = place.map { [Word(typed: $0, meant: $0)] } ?? []
            let wanted = words.filter { !conditions.turnedDown($0.meant) }
            guard !wanted.isEmpty else {
                let out = Self.quoted(words)
                return !searched ? nil : area.isEmpty ? L("\(out)を除いて探しました", "Searched without \(out)")
                    : L("\(Self.quoted(area))で、\(out)を除いて探しました", "Searched \(Self.quoted(area)) without \(out)")
            }
            let kept = Self.quoted(area + wanted)
            return searched ? L("\(kept)で探しました", "Searched for \(kept)") : L("\(kept)のこととして答えます", "Answering about \(kept)")
        }
    }

    /// 直り先の1つ
    struct Target: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case topic(AskTopic), prefecture(AskPlace), spots([Int]) }
        /// 質問に入れる字（索引を引く形）
        let key: String
        /// 画面に出す字（台帳の綴り）
        let shown: String
        let kind: Kind

        init(_ key: String, _ kind: Kind, shown: String? = nil) {
            self.key = key
            self.shown = shown ?? key
            self.kind = kind
        }
    }

    /// 直り先の一覧と、直した結果の控え。索引1つに1つ。一覧は、初めて要るときに1回だけ作る
    final class Targets: @unchecked Sendable {
        /// 字の数が同じ言葉の組
        struct Group {
            var targets: [Target] = []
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
            // 決まった順に並べる（辞書の並びで、起動のたびに結果が変わらないように）
            for t in AskTypo.targets(index).sorted(by: { $0.key < $1.key }) {
                let code = WordTypo.Form(t.key).code
                out[code.count, default: Group()].targets.append(t)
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

    /// 直り先にする観光スポットの、知られ具合の下の端
    static let knownFame = 5
    /// とりわけ名の通った所
    static let famousFame = 7
    /// 1つの質問で直す言葉の上限
    static let maxFixes = 2

    /// 直せる言葉があれば、直した質問。無ければ nil
    static func fix(_ question: String, index: AskSpotIndex, spots: [OfficialSpot]) -> Fix? {
        index.typoTargets.fix(question) { make(question, index: index, spots: spots) }
    }

    private static func make(_ question: String, index: AskSpotIndex, spots: [OfficialSpot]) -> Fix? {
        guard !AskQuery.asksHowToUse(question) else { return nil }
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(SearchSentence.fold(trimmed).lowercased())
        var text = Array(trimmed)
        guard text.count == chars.count else { return nil }
        let matches = index.matches(in: chars)
        var known = matches.map(\.range)
        for w in AskGap.allCases.flatMap(\.words) { known += AskConditions.ranges(of: Array(w), in: chars) }
        var found: [(range: Range<Int>, target: Target, word: Fix.Word)] = []
        for range in windows(chars, known: known) where !found.contains(where: { $0.range.overlaps(range) }) {
            guard let (target, rank) = match(chars[range], index: index), fits(target, at: range, in: chars, matches: matches, known: known, index: index, spots: spots) else { continue }
            found.append((range, target, .init(typed: String(text[range]), meant: target.shown, isSpelling: rank == .spelling)))
        }
        // 同じ打ち間違いを何度書いても、1つと数える
        let words = SearchSentence.unique(found.sorted { $0.range.lowerBound < $1.range.lowerBound }.map(\.word)).prefix(maxFixes)
        guard !words.isEmpty else { return nil }
        for f in found.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) where words.contains(f.word) {
            text.replaceSubrange(f.range, with: Array(f.target.shown.filter { !$0.isWhitespace }))
        }
        return Fix(question: String(text), words: Array(words))
    }

    /// 比べる相手を先に作っておく（最初の質問を待たせない・`AskSpotIndexCache.warm`）
    static func prepare(_ index: AskSpotIndex) { _ = index.typoTargets.byLength(index) }

    /// 1つの言葉だけを打ったとき（「探す」の欄）の、直した相手
    static func target(of word: String, index: AskSpotIndex) -> Target? {
        let chars = Array(SearchSentence.fold(word).lowercased().filter { !$0.isWhitespace })
        guard !index.matches(in: chars).contains(where: { $0.range.count == chars.count }) else { return nil }
        return match(chars[...], index: index)?.target
    }

    /// 案内の文にも、打ったままの言葉が出てくるか。案内の文は質問を読んだ後に届くので、届いてから確かめる（`AskBrief.make`）
    static func appears(_ fix: Fix, in spots: [OfficialSpot]) -> Bool {
        let typed = fix.words.map(\.typed)
        return spots.contains { s in !s.isIndexOnly && AskSearch.mentions(AskSearch.texts(s), typed) }
    }

    // MARK: - どこを見るか

    /// 同じ県（海外は国）か、歩いて回れる近さか
    private static func isNear(_ a: OfficialSpot, _ b: OfficialSpot) -> Bool {
        if let x = a.region?.prefecture ?? a.region?.country, x == b.region?.prefecture ?? b.region?.country { return true }
        guard let p = a.coords, let q = b.coords else { return false }
        return TravelDistance.kilometers(from: p, to: q) <= AskSearch.wideAroundKm
    }

    /// 前後の言葉と合っているか
    private static func fits(_ target: Target, at range: Range<Int>, in chars: [Character], matches: [AskSpotIndex.Match], known: [Range<Int>],
                             index: AskSpotIndex, spots: [OfficialSpot]) -> Bool {
        let after = String(chars[range.upperBound...].prefix(3))
        switch target.kind {
        case .topic:
            // 「森美術舘」の「美術舘」や「無垢の博物舘」の「博物舘」のような、長い名前の終わりだけを直さない
            var fixed = chars
            fixed.replaceSubrange(range, with: Array(target.key))
            let whole = range.lowerBound == 0 || ![.kanji, .katakana, .latin].contains(Kind(chars[range.lowerBound - 1]))
            return whole && index.matches(in: fixed).contains { $0.range == range }
        case .prefecture:
            // 「福嶋と行く」「福嶋さん」は人の名前
            return after.range(of: "^(と(?!か)|さん|くん|ちゃん|君|氏|家|先生)", options: .regularExpression) == nil
        case .spots(let rows):
            // 質問に書いてある場所（県、市、国、地方、ほかの観光スポット）の中にあるか
            // 打った言葉の中の地名も見る（「高山時」の高山は岐阜で、高山寺は京都）
            for m in matches {
                switch m.hit {
                case .place(let place): if !rows.contains(where: { place.contains(spots[$0]) }) { return false }
                case .spots(let others): if !m.range.overlaps(range), !rows.contains(where: { r in others.contains { isNear(spots[r], spots[$0]) } }) { return false }
                case .topic, .other: continue
                }
            }
            // 「樽前山の〜」のように、読めなかった名前の中の所とは言い切れない
            if range.lowerBound >= 2, chars[range.lowerBound - 1] == "の" {
                let owner = range.lowerBound - 2
                if [.kanji, .katakana].contains(Kind(chars[owner])), !known.contains(where: { $0.contains(owner) }) { return false }
            }
            return true
        }
    }

    /// 言葉の切れ目で囲まれた、まだ読めていない字のある範囲。長いものから
    private static func windows(_ chars: [Character], known: [Range<Int>]) -> [Range<Int>] {
        var covered = [Bool](repeating: false, count: chars.count)
        for r in known { for i in r { covered[i] = true } }
        let ends = Set(known.map(\.upperBound)), kinds = chars.map(Kind.init)
        func canStart(_ i: Int) -> Bool {
            guard kinds[i] != .other, chars[i] != "\u{30FB}", chars[i] != "ー" else { return false }
            // 「のエッフェル搭」の「の」
            if kinds[i] == .hiragana, i + 1 < chars.count, kinds[i + 1] != .hiragana { return false }
            if i == 0 || ends.contains(i) { return true }
            return kinds[i] == .hiragana ? AskKana.starts(chars, i) : kinds[i - 1] != kinds[i]
        }
        /// 後ろが助詞か、文の切れ目か、「以外」「周辺」のときだけ。「名古屋行き」の送り仮名の前や、「ロマンティック街道」の途中では切らない
        func canEnd(_ end: Int) -> Bool {
            if chars[end - 1] == "\u{30FB}" || ("のにでとがはをもへ".contains(chars[end - 1]) && AskKana.ends(chars, at: end - 1)) { return false }
            if end == chars.count || kinds[end] == .other { return true }
            if kinds[end] == .hiragana { return AskKana.ends(chars, at: end) }
            return ["以外", "周辺", "付近", "近辺", "近く", "周り"].contains(String(chars[end...].prefix(2)))
        }
        var out: [Range<Int>] = []
        for start in chars.indices where canStart(start) {
            for end in (start + 1)...chars.count {
                if kinds[end - 1] == .other { break }
                let range = start..<end
                // 読めていない字が助詞だけ（「京都の紅葉」の「の」）なら、打ち間違いではない
                guard range.count >= 2, range.count <= 24, canEnd(end),
                      range.contains(where: { !covered[$0] && (kinds[$0] != .hiragana || kinds[start] == .hiragana) }) else { continue }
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

    /// 近い直り先。無いか、2つ以上に割れたら nil
    private static func match(_ word: ArraySlice<Character>, index: AskSpotIndex) -> (target: Target, rank: WordTypo.Rank)? {
        let typed = String(word), form = WordTypo.Form(typed), count = form.code.count
        guard count >= 2, let group = index.typoTargets.byLength(index)[count] else { return nil }
        var hits: [(target: Target, rank: WordTypo.Rank)] = []
        for i in group.targets.indices where WordTypo.mayBeClose(form.code, group.codes, at: i * count) {
            let t = group.targets[i], name = WordTypo.Form(t.key)
            if let rank = WordTypo.rank(form, name), allows(t, typed, form, name, rank) { hits.append((t, rank)) }
        }
        guard let best = hits.map(\.rank).min() else { return nil }
        hits.removeAll { $0.rank != best }
        // 「大安時」は大安の時のこと（大安寺ではない）
        if let name = hits.first?.target.key, name.hasSuffix("寺"), dayWords.contains(String(name.dropLast())) { return nil }
        guard hits.count == 1, !index.names.keys.contains(where: { $0.contains(typed) }) else { return nil }
        return hits[0]
    }

    /// 日や時の言葉。後ろに「寺」が付くと寺の名前にもなる（「大安時」「満月時」）
    private static let dayWords: Set<String> = [
        "大安", "友引", "先勝", "先負", "仏滅", "赤口", "吉日", "満月", "新月", "三日月", "日食", "月食", "日出", "日没", "日中", "朝日", "夕日", "早朝", "正午", "夜明", "黄昏", "満潮", "干潮",
        "開花", "満開", "落葉", "紅葉", "開山", "開門", "閉門", "晴天", "雨天", "荒天", "積雪", "休日", "祝日", "平日", "元旦", "正月", "立春", "春分", "夏至", "秋分", "冬至", "節分", "彼岸", "法要", "参拝", "参詣", "拝観",
    ]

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

    /// 直り先にする、見たいものの言葉。「大正堂」（店の名前）と大聖堂、「ロマンティック街道」とロマンチックのように、似た別の言葉のある物は入れない
    private static let topics = ["鍾乳洞", "美術館", "博物館", "水族館", "動物園", "植物園", "遊園地", "展望台", "日本庭園", "紫陽花", "彼岸花", "曼珠沙華", "世界遺産", "露天風呂", "雪景色"]

    /// 名前の終わりの、どこにでも付く言葉。その前が2字までなら、1字違いは別の所（「向島大橋」と「江島大橋」、「光徳院」と「高徳院」）
    private static let commonTails = ["神社", "大社", "神宮", "大橋", "資料館", "記念館", "美術館", "博物館", "公園", "庭園", "温泉", "高原", "海岸", "灯台", "渓谷", "教会", "宮殿", "天満宮", "八幡宮", "城跡",
                                      "寺", "院", "城", "山", "川", "駅", "港", "橋", "滝", "島", "湖", "池"].map(Array.init)

    /// 近くても直さない組
    private static func allows(_ t: Target, _ typed: String, _ a: WordTypo.Form, _ b: WordTypo.Form, _ rank: WordTypo.Rank) -> Bool {
        if WordTypo.differsOnlyInKana(typed, t.key) { return false }
        let count = b.light.count, last = count - 1
        // 仮名の名前は、長い物だけ（短いと、のばす音や濁点の違いで別の言葉になる）
        if b.isKana { return count >= (rank == .spelling && b.hasKatakana ? 5 : 6) }
        // 長音や中黒の有る無しは、短い名前だと別の言葉になる（「ドーム教会」とドム教会）
        if rank == .spelling { return count >= 5 || typed.count == t.key.count }
        guard count >= 3 else { return false }
        if a.light[last] != b.light[last] {
            // 「神者」は神社、「北海堂」は北海道だけ（「祇園者」は祇園社ではなく、「秋田犬」は秋田県ではない）
            let special = (b.light[last] == "社" && "者車".contains(a.light[last]) && "神大".contains(b.light[last - 1])) || (t.key == "北海道" && a.light[last] == "堂")
            if !special, lastSlips[b.light[last]]?.contains(a.light[last]) != true { return false }
        }
        guard case .spots = t.kind, a.light.dropLast() != b.light.dropLast() else { return true }
        // 名前の芯の字が違う。「高雄山」は高尾山ではない
        let tail = commonTails.first { a.light.suffix($0.count).elementsEqual($0) && b.light.suffix($0.count).elementsEqual($0) }
        return count > 3 && (tail.map { count - $0.count > 2 } ?? true)
    }

    /// 直り先の全部
    fileprivate static func targets(_ index: AskSpotIndex) -> [Target] {
        var out: [String: Target] = [:]
        for (key, rows) in index.wellKnown {
            out[key] = Target(key, .spots(rows), shown: index.written[key])
        }
        for p in RegionList.prefectures {
            for name in [p, TripAIDestination.prefectureShort(p)] {
                if let place = index.places[name] { out[name] = Target(name, .prefecture(place)) }
            }
        }
        for word in topics { if let t = AskSpotIndex.topicsByWord[word]?.first { out[word] = Target(word, .topic(t)) } }
        return Array(out.values)
    }
}
