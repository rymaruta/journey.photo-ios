import Foundation

/// 質問から読んだ、探す条件（1つの質問か、続きの質問までを重ねたもの）
struct AskConditions: Equatable, Sendable {

    /// 名前の書かれた観光スポットの使い方
    enum Named: Equatable, Sendable {
        /// その所のこと（「兼六園の料金」「清水寺に行きたい」）
        case itself
        /// その所の近く（「兼六園の近くで」）
        case around
    }

    /// 地名。続きの質問で前の質問から引き継いだものは `placeInherited`
    var place: AskPlace?
    var placeInherited = false
    /// 前の質問で話していた1つの観光スポットから引き継いだ地名（「松江城」→「夜景は？」）。`place` は県（海外は国）。
    /// 市（海外は町）に合う所があれば、そちらに狭める（`AskSearch.settled`）
    var home: Home?
    struct Home: Equatable, Sendable {
        let ids: [String]
        let town: AskPlace?
    }
    var topics: [AskTopic] = []
    /// 「動物園や水族館」のように、どちらかでよい話題の組（`AskTopic.id`）
    var either: Set<String> = []
    /// はっきり書かれた季節と時間帯（「冬に」「夜に」「11月」）。「紅葉」のような言葉の季節は話題が持つ
    var season: ShootingTime.Season?
    var dayPart: ShootingTime.DayPart?
    var month: Int?
    var count: Int?
    /// 穴場や、あまり知られていない所を聞いている（よく知られた所を下げて選ぶ）
    var lesserKnown = false
    /// 穴場の希望を、前の質問から引き継いだ（画面の1行で伝える）
    var lesserKnownInherited = false
    /// 現在地の近く
    var near = false
    /// 名前の書かれた観光スポット
    var spotIds: [String] = []
    var named: Named?
    var spotName: String?
    /// 観光スポットの名前が1つだけ書かれ、その所のことを聞いている（「近くでは？」が指す所）
    var namesOne = false
    /// 地名だけの質問（「ハワイ島に行きたい」）の、その地名と同じ名前の観光スポット。海外だけ。1枚目に出す（`AskSearch.rank`）
    var sameName: String?
    /// 名前に入っている地名と見たいもの（「長崎の夜景」は稲佐山の別名）。続きの質問には、その所ではなくこちらを引き継ぐ
    var aliasPlace: AskPlace?
    var aliasTopics: [AskTopic] = []
    /// 近さの上限（km）。「もっと近い所」で縮める
    var radiusKm: Double?
    /// 見える物の名前（「富士山が見える」の富士山）
    var viewOf: String?
    /// 表に無い言葉（名前か案内の文に、字のままあるかを見る）
    var keywords: [String] = []
    var gaps: [AskGap] = []
    /// 「東京以外」「お寺以外」で外す地名と見たいもの（「兼六園以外」は `excluded`）
    var notPlaces: [AskPlace] = []
    var notTopics: [AskTopic] = []
    /// 断られた観光スポット（「函館山じゃなくて」）の、打った名前と番号（`excluded` にも入れる）
    var notNames: [String] = []
    var notSpots: Set<String> = []
    /// 前に出した所を外す（「ほかには？」）
    var excluded: Set<String> = []
    /// 前に出した所を外すと合わない所しか残らないなら、前に出した所から選び直す（札に無い所を断った回）
    var repeatsWhenLess = false
    /// 前に出した所の中だけ（「そこは」「2つ目は」）
    var only: [String]?
    /// 名前を書いて「どんなところ？」「どこ？」と聞かれたのに、条件が1つも読めなかった（`keywords` にその名前を入れる）
    var asksUnknownName = false
    /// 前に出した所の説明を求めている（「もっと詳しく教えて」）。材料に渡すが、札は出さない
    var explains = false
    /// 打ち間違いを直して読んだ（直した言葉。前の質問を直した分は入れない）
    var fix: AskTypo.Fix?

    var subjects: [AskTopic] { topics.filter { $0.kind != .wish } }
    var wishes: [AskTopic] { topics.filter { $0.kind == .wish } }

    /// 場所を選ぶ手がかりがあるか
    var finds: Bool {
        !topics.isEmpty || place != nil || season != nil || dayPart != nil || near || !spotIds.isEmpty || viewOf != nil
            || !notPlaces.isEmpty || !notTopics.isEmpty || !notNames.isEmpty || lesserKnown
    }

    // MARK: - 1つの質問を読む

    /// 「〜が見える」と読む言い方（名前のすぐ後ろ、読点までの中）。
    /// 2026-12-23 判断: 名前のすぐ後ろが「が」「を」のときと、「富士山の見える所」「富士山と桜が撮れる所」「富士山ビュー」だけ。
    /// 前は助詞を省いてよく、「清水寺で紅葉は見られる？」「兼六園の雪吊りはいつ見られる？」を、清水寺や兼六園が見える所と読んでいた
    /// 2026-12-23 判断: 「清水寺と金閣寺の紅葉が見られる時期は？」は、並べた2つの所の時期の質問。「と」の後ろが時期や「見られる？」で終われば、見える所と読まない
    static let viewPattern = "^(が|を)[^、。,？?]{0,8}(見え|見られ|望め|望む|眺め|撮れ|写る|写せ|バック|背景|一緒に)"
        + "|^の(よく|きれいに|綺麗に)?(見える|望める)"
        // 「兼六園と清水寺は紅葉が見られる？」は、どちらもその所のこと
        + "|^と((?!は|で|から)[^、。,？?]){0,8}(撮れ|撮る|写る|写せ|(見え|見られ)(?!る?(の(?!は?どこ)|時|とき|頃|ころ|期間|季節|か|でしょ|[?？]|$)|ます)|望め|望む)"
        + "|^(も|まで)(よく|きれいに|綺麗に)?(見え|望め|望む|見渡せ)"
        + "|^(見え|バック|背景|ビュー)"
    /// 後ろがこの字なら、所ではなく時の質問（「人が少ない時間は？」「穴場の時期」）。「日本庭園」「日帰り」「月見」「時計塔」は違う
    private static let timeWord = "(時(?!計|の鐘)|とき|頃|ころ|日(?!本|帰|の出|の入|光|向|没)|曜日|季節|月(?!見|の名|夜|明))"
    private static let famousWord = "(有名|メジャー|定番|王道|人気)"
    private static let famousPlace = famousWord + "(な|の)?(どころ|所|ところ|とこ|場所|(観光)?スポット|観光地|(観光)?名所)?"
    private static let crowdWord = "(人混み|人ごみ|人込み|混雑|行列)"
    /// 人の少なさの言い方（活用の前まで）。質問の終わりにも書く（「京都のお寺 人が少ない」）
    private static let fewPeople = "(知られて(い)?+な|(人|観光客)[がのはも](あまり|あんまり|そんなに|それほど|ほとんど|めったに)?(少な|いな|居な|来な|こな|多くな|集まらな|行かな|訪れな)"
        + "|混んで(い)?+な|混まな|混みにく|混雑(し(て(い)?+)?)な|観光地化(され|し)(て(い)?+)?な)"
    /// 穴場や、知られていない所を求める言い方。「人が少ない時間は？」「清水寺は空いてる？」は、所を探す言い方ではない
    static let lesserKnownPattern = "(穴場|知る人ぞ知る|知られざる|隠れ(?=スポット|名所)|(?<![にでがを])隠れた(?=[^、。?？]{0,10}(名所|スポット|場所|絶景))|マイナー(?!チェンジ|リーグ)|無名(?!の?(戦士|兵士|墓))"
        + "|(地元|現地)(の人|民)?(しか|だけが?)知(らない|って(い)?る|る)|ガイドブックに(は|も)?(載って(い)?ない|載らない|のって(い)?ない|出て(い)?ない))(?![のな]?\(timeWord)|以外|じゃな|ではな)"
        + "|\(famousPlace)(以外|[はを]?(避け(て|たい)|除いて|除く|外して))"
        + "|\(crowdWord)[をは]?(避け|さけ)(て|たい|られる|れる)(?![^。]*(何時|時間|時刻|時期|曜日|何月|いつ|コツ|方法))|\(crowdWord)[がはも]?(苦手|嫌い|きらい|いや|嫌)"
        + "|(\(famousPlace)(じゃ|では?)な(?!くても)|\(fewPeople)|(空|す)いて(い)?+(?=る))"
        + "(い|くて|め|る)?+(?!の?(\(timeWord)|の?は?いつ|の?か|です|かな|[?？]|$))"
    /// 質問の終わりに添えた言い方（「京都のお寺 人が少ない」）。「清水寺は人が少ない」は、その所のこと
    private static let lesserKnownEnd = "(?<!は)\(fewPeople)(い|め)(です)?[。!！\\s]*$"
    /// 「有名な所じゃなくてもいい」「有名な金閣寺以外」は、定番を求めていない
    private static let notFamous = famousWord + "[^、。?？]{0,10}(以外|じゃな|ではな|を避け|を除|を外)(?!いと)"

    /// 表に無い言葉のうち、探す言葉ではないもの
    static let notKeywords: Set<String> = [
        "ひとり旅", "ふたり旅", "一緒", "両方", "以外", "今度", "週末", "来週", "今週", "明日", "今日", "明後日", "昨日", "来月", "今月", "今年", "来年", "施設",
        "何時", "何分", "何時間", "初心者", "一人", "一人旅", "二人", "女子旅", "友達", "友人", "夫婦", "両親", "半日", "一日", "午前", "午後", "雰囲気", "情報", "一覧", "候補",
        "連休", "夏休", "冬休", "春休", "休日", "平日", "写真スポット", "カメラ", "スマホ", "以内", "程度",
        "最高", "最近", "本当", "全部", "素敵", "可愛", "写真映", "旅先", "行先", "行き先",
        "パス", "距離", "範囲", "近場", "最寄", "観光名所", "エリア", "ところ", "コース", "ルート", "プラン", "見頃", "例年", "混", "名所", "スポット", "場合", "大丈夫", "可能",
    ]

    /// 地名（「|」の所）のほかには、行きたいことしか書いていない質問
    private static let placeOnlyPattern = "^\\s*(いつか|ぜひ|今度|来年|次は)?、?\\s*\\|\\s*((へ|に|にも|には|を)?\\s*(ぜひ|いつか|一度|1度)?(旅行|観光)?(に|へ|し)?(行きたい|いきたい|行ってみたい|いってみたい|行く|行こう|行きます|たい|してみたい|を見たい|見たい|見てみたい))?"
        + "(です|んです|んだ|けど|が|な|なあ|なぁ|よ|ね)*[。!！\\s]*$"

    /// 丸ごとその言葉のときだけ落とす（「日本三景」の「日本」は落とさない）
    static let wholeOnly: Set<String> = ["日本", "世界", "全国", "地元", "地域", "地方", "土地", "写真", "特別", "観光客", "ナシ", "ng"]

    static func parse(_ raw: String, index: AskSpotIndex, spots: [OfficialSpot]) -> AskConditions {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var folded = SearchSentence.fold(trimmed).lowercased()
        var chars = Array(folded)
        // 札と文に出す言葉は、打った字のまま（「USJの近く」を「usjの近く」にしない）
        let typedChars = Array(trimmed)
        func typed(_ range: Range<Int>) -> String { String((typedChars.count == chars.count ? typedChars : chars)[range]) }
        func typed(_ word: String) -> String { ranges(of: Array(word), in: chars).first.map { typed($0) } ?? word }
        var c = AskConditions()
        var rest = chars
        func use(_ range: Range<Int>) { for i in range { rest[i] = " " } }

        // 「雨が降っていても」「雨が降りそうな日に」は、雨の日の話題（言い方が多いので、字の並びの表ではなく型で当てる）。
        // 使った字は空けておき、天気の予報の質問とも、時間帯とも読まない
        if let indoor = AskTopic.settings.first(where: { $0.id == "indoor" }) {
            var at = folded.startIndex
            while let r = folded.range(of: AskTopic.rainPattern, options: .regularExpression, range: at..<folded.endIndex) {
                if !c.topics.contains(indoor) { c.topics.append(indoor) }
                let start = folded.distance(from: folded.startIndex, to: r.lowerBound)
                use(start..<(start + folded.distance(from: r.lowerBound, to: r.upperBound)))
                at = r.upperBound
            }
            if !c.topics.isEmpty {
                chars = rest
                folded = String(rest)
            }
        }

        /// 地名と、すぐ前の地名に「と」「や」などで並べてあるか
        var places: [(place: AskPlace, listed: Bool)] = []
        var placeEnd: Int?
        var placeAbroad = false
        var notRows: [Int] = []
        var named: [(rows: [Int], range: Range<Int>)] = []
        var last: (topic: AskTopic, end: Int)?
        var subjectEnd = 0
        var at = folded.startIndex
        while let r = folded.range(of: Self.lesserKnownPattern, options: .regularExpression, range: at..<folded.endIndex) {
            c.lesserKnown = true
            let start = folded.distance(from: folded.startIndex, to: r.lowerBound)
            use(start..<(start + folded.distance(from: r.lowerBound, to: r.upperBound)))
            at = r.upperBound
        }
        /// 台帳に無い地名など（「池袋」）。中の字を季節や話題に読まず、探す言葉にする
        var others: [String] = []
        let matches = index.matches(in: chars)
        var except = exceptions(matches, chars)
        // 「有名なお寺以外」は、お寺の中の、有名ではない所
        for (i, m) in matches.enumerated() where except.contains(i) {
            guard case .topic(let t) = m.hit, t.kind == .subject, String(chars[m.range.upperBound...]).hasPrefix("以外"),
                  Self.matches(String(chars[..<m.range.lowerBound]), "\(Self.famousWord)[なの]お?$") else { continue }
            except.remove(i)
            c.lesserKnown = true
            use(m.range.upperBound..<(m.range.upperBound + 2))
        }
        /// 「函館の夜景」のように地名で始まる別名。台帳の名前がそのままその字の所は、その所の名前
        func alias(_ rows: [Int], _ range: Range<Int>) -> (place: AskPlace, topics: [AskTopic])? {
            let word = AskSpotIndex.key(String(chars[range]))
            return rows.contains { AskSpotIndex.key(spots[$0].name) == word } ? nil : index.placeInName(Array(chars[range]))
        }
        for (i, m) in matches.enumerated() {
            use(m.range)
            if except.contains(i) {
                switch m.hit {
                case .place(let p): c.notPlaces.append(p)
                case .topic(let t): if !c.notTopics.contains(t) { c.notTopics.append(t) }
                case .spots(let rows):
                    notRows += rows
                    c.notNames.append(typed(m.range))
                    // 「長崎の夜景以外でおすすめは？」は、長崎のほかの所
                    if String(chars[m.range.upperBound...]).hasPrefix("以外"), let a = alias(rows, m.range) { places.append((a.place, false)) }
                case .other: break
                }
                continue
            }
            if case .topic(let t) = m.hit, t.kind == .subject {
                if let last, last.end <= m.range.lowerBound, ["や", "か", "または", "とか"].contains(String(chars[last.end..<m.range.lowerBound])) {
                    c.either.formUnion([last.topic.id, t.id])
                }
                last = (t, m.range.upperBound)
                subjectEnd = m.range.upperBound
            }
            switch m.hit {
            case .place(let p):
                // 「東京 ソウル 夜景」のように、日本と海外なら、空白で並べただけでも両方
                let abroad = index.abroad.contains(String(chars[m.range]))
                let listed = placeEnd.map { end in
                    let between = String(chars[end..<m.range.lowerBound])
                    return between.range(of: "^(と|や|、|,|，|か|とか|または|それと|&|＆)+$", options: .regularExpression) != nil
                        || (abroad != placeAbroad && !between.isEmpty && between.allSatisfy(\.isWhitespace))
                } ?? false
                placeAbroad = abroad
                places.append((p, listed))
                placeEnd = m.range.upperBound
            case .topic(let t): if !c.topics.contains(t) { c.topics.append(t) }
            case .spots(let rows):
                named.append((rows, m.range))
            case .other:
                let word = String(chars[m.range])
                if word != "梅雨" { others.append(word) }
            }
        }
        // 「有名じゃない所」「有名な所以外」の「有名」を、定番の希望と読まない
        if c.lesserKnown || Self.matches(folded, Self.notFamous) { c.topics.removeAll { $0.id == "famous" } }
        // 「古い町並み」「城下町」に、新しい街を出さない
        if Self.matches(folded, "古い|古き|昔|レトロ|宿場町|城下町") {
            for i in c.topics.indices where c.topics[i].id == "town" { c.topics[i].never = AskTopic.modernTowns }
        }
        // 「お寺じゃなくて別のお寺」は、お寺を探している。「京都は去年行ったけど、京都の別の寺」も京都
        c.notTopics.removeAll { c.topics.contains($0) }
        c.notPlaces.removeAll { p in places.contains { $0.place == p } }
        c.place = combined(places)
        // 「関西は行ったけど京都がいい」の京都は、外した中にある
        if let place = c.place { c.notPlaces.removeAll { place.isInside($0) } }
        if c.place == nil, folded.contains("日本以外") { c.place = AskPlace(label: L("海外", "abroad"), area: .abroad) }
        if c.place == nil, let t = c.topics.first(where: { !$0.countries.isEmpty }) {
            c.place = AskPlace(label: L("海外", "abroad"), area: .countries(t.countries))
        }
        // 「雨が降っても楽しめる所」は雨の日の話題で、天気の予報の質問ではない
        let dry = c.topics.filter { $0.id == "indoor" }.flatMap(\.words).sorted { $0.count > $1.count }
            .reduce(folded) { $0.replacingOccurrences(of: $1, with: " ") }
        let nameEnds = Set(named.map(\.range.upperBound))
        // 「徒歩で行ける美術館」は近さの話で、行き方の質問ではない
        let inPlace = !places.isEmpty
        let phrases = AskQuery.nearPhrases(in: chars, after: nameEnds, inPlace: inPlace)
        var still = chars
        for p in phrases { for i in p.range { still[i] = " " } }
        let unmoved = String(still)
        // 「サクッとした天ぷら」「さくっとしてる」は、歯ざわりのこと
        // 「サクッと教えて」「サクッと3つ挙げて」は、短く答えてほしいだけ。間に動きや物があれば（「サクッと行ける所を教えて」）、かかる時間のこと
        let brief = "(サク|さく)(ッ|っ)と(?=[、\\s]?([0-9一二三四五]+(つ|個|か所|選)?)?(だけ)?(教え|おしえ|説明|知り|しりた|まとめ|挙げ|あげて|紹介|答え|見せ|出して))"
        for r in Self.found(brief, in: folded) { use(r) }
        let quick = folded.replacingOccurrences(of: "(サク|さく)(ッ|っ)とし|" + brief, with: " ", options: .regularExpression)
        c.gaps = AskGap.allCases.filter { g in
            let text = g == .weather ? dry : g == .access ? unmoved : g == .duration ? quick : folded
            return g.words.contains { text.contains($0) }
        }
        for g in c.gaps { for w in g.words { for r in ranges(of: Array(w), in: chars) { use(r) } } }
        // 地名や探す言葉に使った字は見ない（「ひまわり」の「まわり」を「周り」と読まない）
        let nearHit = !AskQuery.nearRanges(in: rest, after: nameEnds, sentence: folded, inPlace: inPlace).isEmpty
        for r in AskQuery.nearRanges(in: chars, after: nameEnds, sentence: folded, inPlace: inPlace) { use(r) }
        // 「清水寺は歩いて行ける？」も、行き方の質問
        if !nearHit, !c.gaps.contains(.access), folded.range(of: AskQuery.walkAccessPattern, options: .regularExpression) != nil { c.gaps.append(.access) }
        // 「夜じゃなくて朝の海」「冬以外で」の夜と冬は、断られた時
        for r in Self.turnedDownTimes(folded) { use(r) }

        // 残りの字から、季節、時間帯、月、数、表に無い言葉を読む（今の言葉の表のまま）
        let reading = SearchSentence.readByTable(String(rest))
        c.season = reading.season
        c.dayPart = reading.dayPart
        c.month = reading.month
        // 「梅雨の時期におすすめ」は6月ごろの話（「梅雨でも」は雨の日の話題で先に読む）
        if c.month == nil, c.season == nil, folded.contains("梅雨"), !c.topics.contains(where: { $0.id == "indoor" }) {
            c.month = 6
            c.season = .summer
        }
        c.count = reading.count.map { min(max($0, 1), AskLibrary.maxSpots) }
        var words = ([reading.text].compactMap { $0 } + reading.unused).compactMap(AskLibrary.keywordWord)
            .compactMap(bareKeyword)
        words = others.filter { w in !c.gaps.contains { $0.words.contains(w) } && w != "海外" } + words
        // 「スカイツリー以外」「スカイツリーじゃなくて」。名前の一部で引けたら、その所を外す
        words.removeAll { w in
            guard let at = ranges(of: Array(w), in: chars).first(where: { turnsDown(String(chars[$0.upperBound...])) }) else { return false }
            let rows = index.partial(w)
            if !rows.isEmpty, rows.count <= 12 {
                notRows += rows
                c.notNames.append(typed(at))
            }
            return true
        }
        c.notSpots = Set(notRows.map { spots[$0].spotId })
        c.excluded = c.notSpots
        if named.count == 1, let a = alias(named[0].rows, named[0].range) {
            if Set(named[0].rows).isSubset(of: notRows) {
                // 「函館の夜景、函館山は混むから違う所」は、函館のほかの夜景
                named = []
                c.place = c.place ?? a.place
                c.topics += a.topics.filter { !c.topics.contains($0) }
            } else {
                c.aliasPlace = a.place
                c.aliasTopics = a.topics
            }
        }

        // 表にも名前にも無い言葉は、名前の一部として引いてみる（「スカイツリー」）
        if named.isEmpty {
            for w in words {
                let rows = index.partial(w)
                guard !rows.isEmpty, rows.count <= 12, let at = ranges(of: Array(w), in: chars).first else { continue }
                named = [(rows, at)]
                words.removeAll { $0 == w }
                break
            }
        }
        // 観光スポットの名前に無いもの（富士山など）が見える所
        for w in words where c.viewOf == nil && named.isEmpty {
            guard let at = ranges(of: Array(w), in: chars).first,
                  String(chars[at.upperBound...]).range(of: viewPattern, options: .regularExpression) != nil else { continue }
            c.viewOf = typed(w)
            words.removeAll { $0 == w }
        }
        c.keywords = words.map { typed($0) }
        // 「しらびそ高原ってどんなところ？」の高原は、名前の一部。台帳に無ければ、ほかの高原を並べない
        // 「しらぬま高原はどこ？」も。「大きい滝はどこ？」「秘境温泉はどこ？」は探している（「どこ」のときは、前がひらがなだけの名前に限る）
        if named.isEmpty, places.isEmpty, !nearHit, c.topics.count == 1, c.gaps.isEmpty,
           let name = askedName(folded), !name.contains("の"), let tail = c.topics[0].words.first(where: { name.hasSuffix($0) }),
           name.count >= tail.count + 2, let before = name.dropLast(tail.count).last, !"いなるた ".contains(before),
           folded.range(of: "どんな|どういう", options: .regularExpression) != nil
            || name.dropLast(tail.count).unicodeScalars.allSatisfy({ SearchSentence.isHiragana($0) || $0 == "ー" }) {
            c.topics = []
            c.season = nil
            c.dayPart = nil
            c.keywords = [typed(name)]
        }
        if named.isEmpty, !c.finds, !nearHit, c.gaps.isEmpty, c.month == nil, c.count == nil, let name = askedName(folded) {
            // 読めない名前（「とうじんぽうってどんなところ？」）を黙って捨てると、関係のない所が並ぶ。探す言葉にして、無ければ「無い」と言う
            c.asksUnknownName = c.keywords.isEmpty || c.keywords == [typed(name)]
            // 「ロンドン・アイはどこ？」は、2つの言葉ではなく1つの名前
            if name.contains("\u{30FB}"), c.keywords.joined() == typed(name).replacingOccurrences(of: "\u{30FB}", with: "") {
                c.asksUnknownName = true
                c.keywords = [typed(name)]
            }
            if c.keywords.isEmpty { c.keywords = [typed(name)] }
        }

        if let first = named.first {
            // 同じ名前の所が何か所もあるとき、地名が書いてあればその中
            func chosen(_ rows: [Int]) -> [String] {
                let all = rows.map { spots[$0] }
                let inPlace = c.place.map { p in all.filter(p.contains) } ?? all
                return (inPlace.isEmpty ? all : inPlace).map(\.spotId)
            }
            let seen = named.first { String(chars[$0.range.upperBound...]).range(of: viewPattern, options: .regularExpression) != nil }
            if let seen, !nearHit {
                c.viewOf = typed(seen.range)
                c.spotIds = chosen(seen.rows)
            } else {
                // 「金閣寺と銀閣寺の近く」は両方から
                c.spotIds = SearchSentence.unique(named.flatMap { chosen($0.rows) })
                c.spotName = typed(first.range)
                let end = named[named.count - 1].range.upperBound
                c.named = nearHit || areaUse(String(chars[end...]), subjectFollows: subjectEnd > end) ? .around : .itself
            }
        } else {
            c.near = nearHit
        }
        c.namesOne = named.count == 1 && c.named == .itself
        // 2026-12-25 判断: 「イースター島に行きたい」に、島そのものの札が無かった（同じ字の地名として読むため）。
        // 「メンフィスのおすすめの所は？」のように、その土地の所を探す質問には足さない
        if matches.count == 1, case .place = matches[0].hit, index.abroad.contains(String(chars[matches[0].range])), let place = c.place {
            let word = String(chars[matches[0].range]), around = String(chars[..<matches[0].range.lowerBound]) + "|" + String(chars[matches[0].range.upperBound...])
            if Self.matches(around, Self.placeOnlyPattern) {
                let rows = (index.names[AskSpotIndex.key(word)] ?? []).filter { spots[$0].isAbroad && AskSpotIndex.key(spots[$0].name) == AskSpotIndex.key(word) }
                // 同じ名前が何か所もあれば、その土地の中の所、名の通った所の順
                c.sameName = rows.max { a, b in
                    (place.contains(spots[a]) ? 1 : 0, spots[a].fame?.value ?? 0, -a) < (place.contains(spots[b]) ? 1 : 0, spots[b].fame?.value ?? 0, -b)
                }.map { spots[$0].spotId }
            }
        }
        // 名前の書かれた所のこと（「人が少ない早朝に清水寺に行きたい」）は、ほかの所を選ばない。次の質問にも引き継がない
        c.lesserKnown = c.named != .itself && (c.lesserKnown || Self.matches(folded, Self.lesserKnownEnd))
        // 歩いて行ける所は、近さをせまく取る
        if phrases.contains(where: \.walks), c.near || c.named == .around { c.radiusKm = AskSearch.besideKm }
        return c
    }

    /// 「〇〇ってどんなところ？」「〇〇はどこ？」の〇〇。「おすすめの所はどこ？」「ここはどこ？」のように、名前ではないものは nil
    static func askedName(_ question: String) -> String? {
        // 「一人旅はどんな所がいい？」は、おすすめを聞いている
        let ask = "(って|とは|というのは|は)[、\\s]*((どんな|どういう)(?!\\s?(所|ところ|とこ|場所|スポット|の)?(が|に(?!あ)|へ|で(?!す|しょ)))|どこ(ですか|でしょうか|なの|だっけ|に(あ|在)[^、。]{0,6})?[?？。\\s]*$|(何|なに)(ですか)?[?？]*$)"
        guard let r = question.range(of: ask, options: .regularExpression) else { return nil }
        let name = String(question[..<r.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " 、。「」"))
        let plain = "おすすめ|オススメ|人気|有名|きれい|綺麗|いい|良い|よい|所|ところ|とこ|場所|スポット|名所|見どころ|みどころ|観光|今日|明日|週末|きょう|あした|しゅうまつ|こんど|今度|次|つぎ"
            + "|ここ|そこ|それ|これ|あれ|どれ|この|その|あの|わたし|私|みんな|ほか|他|一番|いちばん|駐車|トイレ|入口|出口|駅|店|宿|いま|最|さいきん|[のなたるいでを]$"
        // 町の設備は、観光スポットの名前ではない（名前の付いた「しらぬまキャンプ場」は名前）
        let facility = "^(お|近くの)?(バス停|バス乗り場|乗り場|のりば|コンビニ|手洗い?|化粧室|喫煙所|ロッカー|コインロッカー|キャンプ場|モーニング|ランチ|カフェ|レストラン|食堂|売店|スーパー|薬局|病院|交番|銀行|郵便局|atm|ガソリンスタンド|タクシー|レンタカー"
            + "|レンタサイクル|案内所|受付|窓口|切符|チケット|改札|自販機|自動販売機|充電|更衣室|授乳室|ベンチ|休憩所|避難所|集合場所)$"
        guard (3...20).contains(name.count), name.range(of: plain + "|" + facility, options: .regularExpression) == nil,
              // 「一人旅」「女子旅」「初心者」のような、探す言葉から落としている言葉
              bareKeyword(name) != nil else { return nil }
        return name
    }

    /// 名前や地名のすぐ後ろが、それを外す言い方か（「〜以外」「〜じゃなくて」「〜を除いて」「〜はもう行った」）。
    /// 「〜だけじゃなくて」は断っていない（すぐ後ろが「だけ」なので当たらない）。「京都ではなくなった？」「京都じゃない？」も違う
    /// `what`: 地名と見たいものは、広い（「京都は去年行ったけど、また行きたい」「紅葉はもう見たけど、まだ見られる所は？」）。行ったことだけでは外さず、
    /// 「別の所」か、代わりの地名や見たいもの（`replaced`）が続くときだけ外す
    static func turnsDown(_ after: String, _ what: TurnedDown = .name, replaced: Bool = false) -> Bool {
        func hit(_ pattern: String) -> Bool { after.range(of: "^[\\s、]*(\(pattern))", options: .regularExpression) != nil }
        func has(_ pattern: String) -> Bool { after.range(of: pattern, options: .regularExpression) != nil }
        if hit("以外|いがい") { return true }
        // 「海のぞい」（海沿い）は「を」が無い。「外したくない」「避けられない」は断っていない
        // 「京都は混むから避けた方がいい時期は？」「避けるなら何月？」は、時期の質問
        let when = "(時期|時間|曜日|季節|何月|何時|何曜|いつ|日は|月は)"
        let ask = "((た|る)(方|ほう|べき)|(た|る|たい|るのは|るなら)[^、。]{0,6}\(when))"
        let out = "(除い|除き|除く|抜い|避け(?!ら|\(ask))|(外し|はずし)(て|た(?!く|方|ほう|い?[^、。]{0,6}\(when))))"
        if hit("を?\(out)|を(のぞい|のぞき|さけ(?!ら))|(は|の)?(抜き|ぬき)(で(?!も)|の|に|が|なら)|と(は|も)?(別|違う|ちがう)(?!の?[?？])") { return true }
        // 「鳥取のナシが食べたい」「ナシ狩り」は梨
        let none = "(なし|無し|ナシ)"
        if hit("は?\(none)(で(?!も|きな)|の(?!花|実|木|園|畑)|に(?!も)|なら|が(いい|良い|よい))|(は、?\(none)|ナシ)(だ|です|ね|[。、!！\\s]|$)") { return true }
        // 「山登りはしんどいからナシで」「京都は遠いからパス」。「京都は寒いからやめた方がいい？」は断っていない
        if hit("(は|が|も|って)、?[^。、?？]{1,14}(から|ので|んで|し)、?(今回は|今日は|今は|もう)?(\(none)(?!く|と|げ)|パス(?!で(回|行|入|乗))|ng|却下|遠慮|やめ(て|と|た)(?!方|ほう)|\(out)|抜き|ぬき)") { return true }
        if what == .topic, hit("(は|が)、?(苦手|にがて)(な(ので|んで)|だから|ですから|だし|。|、|$)") { return true }
        if hit("(では|じゃ)なく(?!て?も|な[っるりれ])|じゃなし(に|で)") { return true }
        // 「沖縄じゃないみたいな海」は、比べているだけ
        if hit("(では|じゃ)ない(?!の?(です|でしょ|だろ|だっ)?(か|よ|ね|けど|が)?([?？。、]|$)|か|ん|と(?!こ)|って|けど|なら|です|よ|みたい)") { return true }
        // 「パスで回れる」「パス使える？」は乗り放題のパス。「嫌いじゃない」「いやでも」は断っていない
        let stop = "(?=[。、\\s]|$)"
        if hit("は、?(もう)?(いいから|いいので|いいや|パス(して|する|した|だ|です|で?\(stop))|嫌い?(だ|な(?!く)|です|で?\(stop))|いや(だ|な(?!く)|で\(stop))|やめ(て|と|た)|\(out))|は、?もういい(です|かな)?\(stop)") { return true }
        // 近くの別の所なら、その所の近くを探している（その所そのものは、近くの一覧に出ない）
        if what == .name, !replaced, has("近く|ちかく|近所|周辺|付近|周り") { return false }
        // また行きたい、別の季節に、の話なら、その所のこと
        if has("また(?!は)|もう(一度|1度|いちど|一回|1回)|再訪|再び|ふたたび|今年は|今度は|来年|まだ|(別|違う|ちがう|他|ほか)の?(季節|時期|時間|角度|見方|楽しみ|日(?!本))|どっち|どちら|比べ") { return false }
        // もう行った、飽きた、混んでいる。「もう行ったほうがいい？」「行ったあとに寄れる所」「もう行ったことある？」は断っていない
        let been = "(行った|いった|行きました|行ってきた|行ってきました|行って(い)?る|見た|みた|見ました|見て(い)?る)"
        let tired = "(飽き(た|て(い)?る|ました)|混んで(い)?(る|て)|混む|遠い)"
        let since = "(こと(が|は|も)?(ある|あります|あった))?(んです|のです|んだ|のだ|です|の)?(から|ので|んで|けど|けれど|けれども|し|が(?=[、\\s])|。|、)"
        let reason = "((は|には|へは|も|に|へ)、?[^、。?？]{0,10}|(もう)?)(\(been)|\(tired))\(since)"
        let place = "(所|ところ|とこ|場所|スポット|名所|県|地方|地域|街|町|国|エリア|もの|に(は|も|どこ)|の?(が|は)?([。?？\\s]|$))"
        if hit(reason) {
            if replaced { return true }
            let other = "(別|べつ|ほか|他|違う|ちがう)の?"
            // 「ほかの所より静かなお寺は？」は、比べているだけ
            let compared = "(?!(所|ところ|とこ|場所|スポット|名所|県|地方|地域|街|町|国|エリア)(より|と比べ|に比べ|と違))"
            if what != .name, has("\(other)\(compared)\(place)") { return true }
            if what == .name, has("\(other)|以外|次(は|に|に行くなら|行くなら)?、?(どこ|の?\(place))") { return true }
        }
        let already = "(もう|すでに|前に|以前|この前|この間|何度も|何度か|何回も|何回か|去年|昨日|先月|先週|一度)"
        let done = "(?=の?(から|ので|んで(?!す)|し(?!て)|よ)|[。、\\s]|$)"
        // 「桜はもう見たから次は藤」の桜は済んだ。地名（「京都はもう行ったから」）は、京都の話の続きのこともある
        if what == .topic { return hit("(は|も)?、?\(already)、?\(been)の?(から|ので)") }
        guard what == .name else { return false }
        return hit("(は|には|へは|も|に)?、?(\(already)、?)+\(been)(こと(が|は|も)?(ある|あります|あった))?\(done)")
            || hit("(は|には|へは|も|に)?\(been)こと(が|は|も)?(ある|あります|あった)\(done)")
    }

    /// 型に当たった字の範囲
    private static func found(_ pattern: String, in text: String) -> [Range<Int>] {
        var out: [Range<Int>] = [], at = text.startIndex
        while at < text.endIndex, let r = text.range(of: pattern, options: .regularExpression, range: at..<text.endIndex), !r.isEmpty {
            let start = text.distance(from: text.startIndex, to: r.lowerBound)
            out.append(start..<(start + text.distance(from: r.lowerBound, to: r.upperBound)))
            at = r.upperBound
        }
        return out
    }

    /// 外してほしいと書かれた言葉か（「水俗館じゃなくて動物園」の水族館）
    func turnedDown(_ word: String) -> Bool {
        let key = AskSpotIndex.key(word)
        return notNames.contains { AskSpotIndex.key($0) == key } || notTopics.contains { t in t.words.contains { AskSpotIndex.key($0) == key } }
            || notPlaces.contains { p in AskSpotIndex.key(p.label) == key || AskSpotIndex.key(p.label).hasPrefix(key) }
    }

    /// 断られた言葉の種類（`turnsDown`）
    enum TurnedDown { case name, place, topic }

    /// 「夜じゃなくて朝の海」の「夜」。季節と時間帯の、すぐ後ろが断る言い方の字
    static func turnedDownTimes(_ text: String) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var at = text.startIndex
        let times = "(早朝|朝|昼間|昼|夕方|夜中|夜|春|夏|秋|冬)(?=以外|(では|じゃ)(なく(?!て?も|な)|ない(?!か|と(?!こ)|の?[?？]|$)))"
        while at < text.endIndex, let r = text.range(of: times, options: .regularExpression, range: at..<text.endIndex) {
            let start = text.distance(from: text.startIndex, to: r.lowerBound)
            out.append(start..<(start + text.distance(from: r.lowerBound, to: r.upperBound)))
            at = r.upperBound
        }
        return out
    }

    /// 見たいものに続く動きの字（「山登り」「滝めぐり」）を落とした、その後ろ
    private static func withoutVerb(_ after: String) -> String {
        guard let r = after.range(of: "^(登り|のぼり|めぐり|巡り|歩き|あるき|見物|見学|鑑賞|狩り|遊び|とか(?!ら)|系)+", options: .regularExpression) else { return after }
        return String(after[r.upperBound...])
    }

    /// 外す地名、見たいもの、所の名前の番号（`turnsDown`）。「東京と神奈川以外」は両方
    static func exceptions(_ matches: [AskSpotIndex.Match], _ chars: [Character]) -> Set<Int> {
        func sameKind(_ a: AskSpotIndex.Hit, _ b: AskSpotIndex.Hit) -> Bool {
            switch (a, b) {
            case (.place, .place), (.topic, .topic), (.spots, .spots): return true
            default: return false
            }
        }
        var out: Set<Int> = []
        /// 「以外」で終わる列（「神社、お寺、美術館以外」）の言葉
        var chained: Set<Int> = []
        let ends = "^(以外|いがい|抜き|ぬき|を(除|のぞ))"
        for i in matches.indices.reversed() {
            let end = matches[i].range.upperBound
            var after = String(chars[end...])
            // 「滝めぐり以外」「寺巡りはしんどいからナシで」は、滝と寺を断っている
            if case .topic = matches[i].hit { after = withoutVerb(after) }
            // 向き不向きの希望（「有名じゃない所」）は、「以外」と書かれたときだけ外す
            let isWish = { if case .topic(let t) = matches[i].hit { return t.kind != .subject }; return false }()
            let what: TurnedDown = { if case .spots = matches[i].hit { return .name }; if case .place = matches[i].hit { return .place }; return .topic }()
            // 「清水寺は行ったから金閣寺がいい」「京都は行ったから奈良」「東尋坊に行ったから次は金沢」は、代わりを言っている
            let replaced = matches.indices.contains { k in
                guard k > i, !out.contains(k), matches[k].hit != matches[i].hit else { return false }
                if sameKind(matches[k].hit, matches[i].hit) { return true }
                if what == .name, case .place = matches[k].hit { return !AskQuery.mentionsNear(after) }
                return false
            }
            if isWish ? after.hasPrefix("以外") : turnsDown(after, what, replaced: replaced) {
                // 「清水寺の紅葉じゃなくて別の紅葉」で断ったのは、清水寺
                if case .topic = matches[i].hit, !after.hasPrefix("以外"), i > 0, case .spots = matches[i - 1].hit,
                   String(chars[matches[i - 1].range.upperBound..<matches[i].range.lowerBound]) == "の",
                   after.range(of: "別|ほか|他|違う", options: .regularExpression) != nil {
                    out.insert(i - 1)
                } else {
                    out.insert(i)
                    if after.range(of: ends, options: .regularExpression) != nil { chained.insert(i) }
                }
                continue
            }
            // 「函館の夜景、函館山は混むから」の2つは同じ所。並べて断ってはいない
            if i + 1 < matches.count, case .spots(let a) = matches[i].hit, case .spots(let b) = matches[i + 1].hit, !Set(a).isDisjoint(with: b) { continue }
            // 「お寺、神社、公園以外」「桜、紅葉以外」は、並べた全部。「長野の紅葉、山登り以外で」のように、地名に続く種類で決まらない物は、見たいもの
            if i + 1 < matches.count, case .topic(let a) = matches[i].hit, case .topic(let b) = matches[i + 1].hit, String(chars[end..<max(end, matches[i + 1].range.lowerBound)]).hasSuffix("、") {
                let wanted = { () -> Bool in
                    guard a.categories.isEmpty || b.categories.isEmpty else { return false }
                    // 「桜の名所、公園以外で」の桜の名所も
                    if String(chars[matches[i].range]).hasSuffix("名所") { return true }
                    guard i > 0, case .place = matches[i - 1].hit else { return false }
                    return String(chars[matches[i - 1].range.upperBound..<matches[i].range.lowerBound]).range(of: "^[のでに\\s]+$", options: .regularExpression) != nil
                }()
                if wanted || !chained.contains(i + 1) { continue }
            }
            guard out.contains(i + 1), sameKind(matches[i].hit, matches[i + 1].hit), end <= matches[i + 1].range.lowerBound,
                  ["と", "や", "、", "か", "とか", "も", "も、"].contains(String(chars[end..<matches[i + 1].range.lowerBound])) else { continue }
            out.insert(i)
            if chained.contains(i + 1) { chained.insert(i) }
        }
        return out
    }

    /// 言い回しの字を落とした残り。2字に満たなければ探す言葉ではない（「両方楽しめる」の「両方楽」）
    static func bareKeyword(_ raw: String) -> String? {
        var w = raw
        if notKeywords.contains(w) || wholeOnly.contains(w) { return nil }
        for filler in notKeywords.union(SearchSentence.fillerWords).filter({ $0.count >= 2 }).sorted(by: { ($1.count, $0) < ($0.count, $1) }) {
            w = w.replacingOccurrences(of: filler, with: "")
        }
        while let last = w.last, SearchSentence.fillerWords.contains(String(last)) || "人方中内外感入出来着乗持何" .contains(last) { w = String(w.dropLast()) }
        return w.count >= 2 ? w : nil
    }

    /// 「嵐山でおすすめの所」のように、観光スポットの名前を場所として使っているか（その所の近くの、別の所を求めている）。
    /// 2026-12-23 判断: 「兼六園の見所は？」「東京タワーの場所はどこ？」「清水寺に観光に行きたい」「伏見稲荷大社の所要時間は？」は、その所のこと。
    /// 「所」は `AskQuery.placeCharacter` と同じに当てる（「所要」「案内所」「住所」に当てない）
    /// `subjectFollows`: 名前の後ろに見たいものが書かれている（「清水寺に近い温泉は？」）
    static func areaUse(_ after: String, subjectFollows: Bool = false) -> Bool {
        func hit(_ pattern: String) -> Bool { after.range(of: pattern, options: .regularExpression) != nil }
        if hit("^(エリア|の?あたり|の?辺り|の?界隈)") { return true }
        // 「おすすめの時間」「おすすめの季節」は、その所の回り方
        let wanted = "((おすすめ|オススメ)(?!の?(時間|時期|時刻|季節|月|見方|回り方|撮り方|構図|理由|コース|ルート))|スポット|\(AskQuery.placeCharacter)|場所(?!は?どこ)|寄れる)"
        // 「兼六園は金沢駅から近い？」「兼六園に近い駐車場は？」は、その所のこと。別の所か見たいものを求めているときだけ近く。
        // 「兼六園に近い見どころは？」は近くの別の所なので、下の「見どころ」より先に見る
        if hit("^(に|から)(一番|いちばん)?近い") {
            return subjectFollows || hit("^(に|から)(一番|いちばん)?近い[^。？?]{0,12}(見どころ|みどころ|見処|\(wanted))")
        }
        // 「兼六園の紅葉の見所は？」「兼六園でおすすめの見どころは？」「兼六園のトイレの場所は？」
        if hit("見所|見どころ|みどころ|見処|^の?(見ごろ|見頃|場所(は|を|って|が|[?？]|$)|所在地)") { return false }
        if hit("^の(?!おすすめ|オススメ|人気|有名|きれい|綺麗|素敵|静か|一番|いちばん|ほか|他)[^、。？?]{1,8}の場所(は|を|って|が|[?？]|$)") { return false }
        return hit("^(で|の)[^。？?]{0,12}\(wanted)") || hit("^で[^。？?]{0,6}観光(?!案内)")
            || hit("^(に行った|に行く|を見た)(後|あと|帰り|ついで|前)[^。？?]{0,12}\(wanted)")
    }

    static func ranges(of word: [Character], in chars: [Character]) -> [Range<Int>] {
        guard !word.isEmpty, chars.count >= word.count else { return [] }
        return (0...(chars.count - word.count)).compactMap { i in
            chars[i] == word[0] && Array(chars[i..<(i + word.count)]) == word ? i..<(i + word.count) : nil
        }
    }

    /// 2つ以上の地名。「岐阜の高山」は岐阜県の高山市、「京都と奈良」「東京と横浜」は両方。
    /// 県と、その県に無い市は、並べて書いたときだけ両方（`listed`）。「京都の祇園白川」「京都で日光が差し込む竹林」は京都だけ
    static func combined(_ places: [(place: AskPlace, listed: Bool)]) -> AskPlace? {
        guard var out = places.first?.place else { return nil }
        for (p, listed) in places.dropFirst() where p != out {
            let both = out.label + "、" + p.label
            switch (out.area, p.area) {
            // 「カナダのビクトリア」。同じ字の州や都市がいくつかの国にあれば、書かれた国の中だけ
            case (.countries(let names), .any) where !listed:
                out = AskPlace(label: p.label, area: .within(names, p.area))
            case (.any(let list), _):
                if listed, !list.contains(p.area) { out = AskPlace(label: both, area: .any(list + [p.area])) }
            case (.prefectures(let a), .cities(let b)), (.cities(let b), .prefectures(let a)):
                let inside = b.filter { a.contains(AskPlace.prefecture(ofKey: $0)) }
                if !inside.isEmpty {
                    let label = { if case .cities = p.area { return p.label } else { return out.label } }()
                    out = AskPlace(label: label, area: .cities(inside))
                } else if listed {
                    out = AskPlace(label: both, area: .any([out.area, p.area]))
                }
            case (.prefectures(let a), .prefectures(let b)):
                let common = a.intersection(b)
                out = common.isEmpty ? AskPlace(label: both, area: .prefectures(a.union(b)))
                    : AskPlace(label: a.count <= b.count ? out.label : p.label, area: .prefectures(common))
            // 「パリのパリ1区」「香港の中西区」のように、片方がもう片方に入っていれば狭い方
            case (.cities(let a), .cities(let b)) where a.isSubset(of: b) || b.isSubset(of: a):
                if b.count < a.count { out = p }
            case (.cities(let a), .cities(let b)):
                out = AskPlace(label: both, area: .cities(a.union(b)))
            case (.countries(let a), .countries(let b)):
                out = AskPlace(label: both, area: .countries(a.union(b)))
            // 「フランスのパリ」は狭い方
            case (.countries, .cities), (.countries, .prefectures), (.abroad, _), (.domestic, _): out = p
            default: break
            }
        }
        return out
    }

    // MARK: - 続きの質問

    /// 前の質問と答え（同じ会話の、今日のもの）
    struct Past: Equatable, Sendable {
        let question: String
        let spotIds: [String]
    }

    static let moreWords = ["ほか", "他に", "他の", "他は", "別の", "もっと", "以外", "違う所", "違うところ", "さらに"]
    /// 前の答えの説明を求める言い方。別の所を求めていない（「もっと教えて」は別の所）
    static let detailPattern = "((もっと|さらに|もう少し|もうちょっと)(、|,)?)?(詳しく|くわしく|詳細[をに]?(?=教|知))|(もっと|さらに|もう少し)(よく)?知りたい"
    /// 前に出した所を指す言葉。「それなら」「それで」「それより」「そこそこ」はつなぎの言葉で、指していない
    static let referPattern = "(?<!そこ)そこ(?!そこ)|それ(?!なら|で|じゃ|より|と|から|ぞれ|に加え)|その所|その場所|そちら|ここは|ここの"
    /// 「その近く」「そこの周辺」
    static let pointedNearPattern = "(その(所|場所)?|そこ|そちら|それら?)の?((近|ちか)く|近所|近辺|付近|周辺|周り|まわり|そば|辺|へん|あたり)"
        // 「そこから歩いて行ける所は？」。「そこから歩いて行ける？」は、その所のこと
        + "|(その(所|場所)|そこ|そちら)から(((歩いて|徒歩で|歩きで|すぐ)\\s*(行け|いけ)る|徒歩圏の?)(?!の?か?な?[?？。\\s]*$|の?か)|(一番|いちばん)?近い(所|ところ|場所|スポット|\\p{Han}))"

    /// 近くだけを聞く短い質問（「近くでは？」「近くに何かある？」「周りは？」）。「近くの観光スポットは？」「近くの温泉は？」は、現在地の近く
    static let bareNearPattern = "^(じゃあ|じゃ|では|それで|あと|ちなみに)?[、\\s]*((近|ちか)く|近所|近辺|周辺|周り|まわり|付近|あたり|辺り|この辺り?|このへん)(\\s|に|で|は|なら|だと|も|って)*"
        + "((ほか|他)に?は?)?\\s*(何か|なにか|何が|なにが|何|なに|どこか|いい(所|ところ)|(見る|みる|行く|いく|寄れる|見られる|おすすめの)(所|ところ|とこ|場所)|おすすめ)?(\\s|が|は|も)*(ある|あります|ない|どう|どこ)?(です)?(か|の|かな)?[?？。\\s]*$"

    /// 前に話した所の土地から離れる言い方（「全国で」「ほかの県で」）。「海外で」は地名として読む。「日本庭園」「世界遺産」は違う
    static let elsewherePattern = "全国|日本(?=中|一|全|各|で|の)|世界(?!遺産)|各地|県外|市外|他県|他府県|どこでも"
        + "|(ほか|他|別|違う|ちがう|隣|となり|よそ|近隣)の?(都道府県|県|都市|市|町|街|村|地域|地方|土地|国|エリア)"

    private static func matches(_ q: String, _ pattern: String) -> Bool { q.range(of: pattern, options: .regularExpression) != nil }

    /// 別の所を求めているか（「ほかには？」「もっと教えて」）
    static func asksForOthers(_ q: String) -> Bool {
        let rest = q.replacingOccurrences(of: detailPattern, with: "", options: .regularExpression)
        return moreWords.contains { rest.contains($0) }
    }

    /// 「近くでは？」「近くなら？」のように、短くて前の質問の続きの形か
    private static func isShortSwap(_ q: String) -> Bool {
        q.count <= 12 && !AskQuery.mentionsSpot(q) && matches(q, "(では|なら|だと)(どう|どこ)?(ですか|でしょうか)?[?？。\\s]*$")
    }

    /// 打ち間違いを直す質問。`past` は前の質問だけ
    enum Fixes: Sendable { case all, past, none }

    /// 会話の頭から順に重ねる。続きと読めない質問は、そこから新しい条件にする。
    /// 2026-12-23 判断: 前は直前の4問だけを重ね、「駐車場はある？」のような条件の無い質問でも条件を空に置き換えていたので、
    /// そのあとの「ほかには？」が地名も見たいものも無い質問になっていた
    static func resolve(_ question: String, past: [Past], index: AskSpotIndex, spots: [OfficialSpot], fixes: Fixes = .all) -> AskConditions {
        // 打ち間違いは、読む前に直す。続きの質問でも、前の質問を直した形で読む（「兼六円」→「近くでは？」）
        let past = fixes == .none ? past : past.map { p in AskTypo.fix(p.question, index: index, spots: spots).map { Past(question: $0.question, spotIds: p.spotIds) } ?? p }
        let fix = fixes == .all ? AskTypo.fix(question, index: index, spots: spots) : nil
        let question = fix?.question ?? question
        var state: AskConditions?
        var talk = Talk()
        for p in past {
            let own = parse(p.question, index: index, spots: spots)
            let read = own.following(state, question: p.question, talk: talk, spots: spots)
            if state == nil || read.replaces(p.question, namesPlace: own.place != nil || own.aliasPlace != nil) {
                state = read.carried
                talk.seen = []
            }
            talk.add(p, read)
        }
        var out = parse(question, index: index, spots: spots).following(state, question: question, talk: talk, spots: spots)
        out.fix = fix
        return out
    }

    /// この質問の条件を、次の質問に引き継ぐか。「もっと詳しく教えて」、使い方、前に出した所のこと（「そこは無料？」）、
    /// 観光スポットを探していない質問（「駐車場はある？」「清水寺の料金は？」）を挟んでも、前の地名と見たいものを忘れない。
    /// 地名の書かれた質問（「明日の大阪は晴れる？」）は、次から大阪の話
    private func replaces(_ question: String, namesPlace: Bool) -> Bool {
        guard only == nil, !explains, !asksUnknownName, !AskQuery.asksHowToUse(question) else { return false }
        // 名前の書かれた所のこと（「清水寺で紅葉は見られる？」）は、言い回しに関わらず前の条件のまま
        if named == .itself { return namesPlace && (aliasPlace != nil || AskBrief.wantsSpots(question, self)) }
        return AskBrief.wantsSpots(question, self) || namesPlace
    }

    /// 続きの質問に引き継ぐ形。「長崎の夜景どこがいい？」（稲佐山の別名）のあとは、長崎の夜景の話
    private var carried: AskConditions {
        guard let aliasPlace, named == .itself else { return self }
        var next = self
        next.place = place ?? aliasPlace
        next.topics += aliasTopics.filter { !topics.contains($0) }
        next.named = nil
        next.namesOne = false
        next.spotIds = []
        next.spotName = nil
        next.aliasPlace = nil
        next.aliasTopics = []
        return next
    }

    /// 「やっぱり夜じゃなくて昼間」なら、前の夜景と夜は引き継がない
    private func withoutTimes(turnedDownIn q: String) -> AskConditions {
        let chars = Array(q)
        let down = Self.turnedDownTimes(q).compactMap { SearchSentence.readByTable(String(chars[$0])).dayPart }
        guard !down.isEmpty else { return self }
        var next = self
        next.topics.removeAll { t in t.dayPart.map(down.contains) ?? false }
        if let part = dayPart, down.contains(part) { next.dayPart = nil }
        return next
    }

    /// 会話に出てきた所
    struct Talk: Equatable, Sendable {
        /// 最後に札で出した所（「2つ目」）
        var shown: [String] = []
        /// いまの条件で探し始めてから札で出した所の全部（「ほかには？」で外す）。「2つ目の駐車場は？」を挟んでも、最初の札を忘れない
        var seen: [String] = []
        /// 最後に話した所（「そこは」）。「兼六園の歴史は？」のように、札を出さずに答えた所も
        var about: [String] = []
        /// 直前の答えの所（「もっと詳しく教えて」）。直前が使い方や文だけの答えなら空
        var last: [String] = []
        /// いまの話が、名前の書かれた1つの所のことなら、その所と名前と見たいもの（「近くでは？」が指す）
        var one: One?

        struct One: Equatable, Sendable {
            let ids: [String], name: String?, topics: [AskTopic]
        }

        mutating func add(_ p: Past, _ read: AskConditions) {
            let howTo = AskQuery.asksHowToUse(p.question)
            if read.namesOne, !howTo {
                one = One(ids: p.spotIds.first.map { [$0] } ?? read.spotIds, name: read.spotName,
                          topics: read.subjects.filter { $0.id != "history" })
            } else if read.asksUnknownName || (read.named == .around && read.spotIds == one?.ids) {
                // 見つからない名前の質問と、「近くでは？」のあとも、その所の話のまま
            } else if howTo || read.only.map({ $0 != one?.ids }) ?? (read.finds || AskBrief.wantsSpots(p.question, read)) {
                // 条件で探した回と、別の話のあとは指さない。「駐車場はある？」を挟んでも、その所の話のまま
                one = nil
            }
            if !p.spotIds.isEmpty {
                shown = p.spotIds
                seen += p.spotIds
                last = p.spotIds
            } else if howTo {
                last = []
            } else {
                last = read.only ?? (read.named == .itself ? read.spotIds : [])
            }
            if !last.isEmpty { about = last }
        }
    }

    /// 前の条件に重ねる。「子ども連れなら？」は条件を足し、「大阪なら？」は地名を替え、「ほかには？」は前に出した所を外す
    func following(_ last: AskConditions?, question: String, talk: Talk, spots: [OfficialSpot]) -> AskConditions {
        guard let last, !AskQuery.asksHowToUse(question) else { return self }
        let q = SearchSentence.fold(question).lowercased()
        let before = last.withoutTimes(turnedDownIn: q)
        // 「京都以外では？」の「以外」は、前と違う所ではなく、京都でない所
        let hasNot = !notPlaces.isEmpty || !notTopics.isEmpty || !notNames.isEmpty
        // 「京都のお寺」→「金閣寺以外で」で、金閣寺が直前の札に無ければ、別の所を求めている（前と同じ札を出し直さない）
        let unseen = !notNames.isEmpty && notSpots.isDisjoint(with: talk.shown)
        // 「鎌倉のお寺」→「サクッと行ける所は？」は、鎌倉のお寺のほかの所
        let quick = gaps.contains(.duration) && !finds
        let more = unseen || quick || Self.asksForOthers(hasNot ? q.replacingOccurrences(of: "以外", with: "") : q)
        // 「函館山はもう行ったから別のところ」で、函館山が直前の札にあれば、外すのは断った所だけ
        let repeats = hasNot && !unseen && !Self.asksForOthers(q.replacingOccurrences(of: "以外|(別|他)の|ほかの?|違う(所|ところ)", with: "", options: .regularExpression))
        let shown = repeats ? [] : talk.seen
        let closer = q.contains("もっと近") || q.contains("より近") || (near && (q.contains("いちばん近") || q.contains("一番近")))
        if let pointed = Self.pointed(q, talk), named == nil, viewOf == nil, !movesOn(q) {
            var next = self
            next.near = false
            next.radiusKm = nil
            next.only = pointed
            next.explains = Self.matches(q, Self.detailPattern)
            return next
        }
        // 「もっと詳しく教えて」は、直前の答えの所の説明。別の所を出さない。直前が使い方や文だけの答えなら、AI が前のやりとりから答える
        if !more, !talk.last.isEmpty, !finds, Self.matches(q, Self.detailPattern) {
            var next = self
            next.only = talk.last
            next.explains = true
            return next
        }
        // 「歩いて行ける？」「徒歩で何分？」だけなら、いま話している所への行き方
        if !finds, !talk.about.isEmpty, AskQuery.asksOnlyWalk(q) {
            var next = self
            next.only = talk.about
            return next
        }
        // 「ここから近い？」「家から近いのはどれ？」だけなら、いま話している所のこと（近い順に）
        if !talk.about.isEmpty, AskQuery.asksOnlyNear(q) {
            var next = self
            next.only = talk.about
            next.near = true
            return next
        }
        // 「そこの近くの温泉は？」「その近くは？」は、前に出した所の近く
        if named == nil, !talk.about.isEmpty, Self.matches(q, Self.pointedNearPattern) || (near && Self.matches(q, Self.referPattern)) {
            var next = self
            next.near = false
            next.named = .around
            next.spotIds = talk.about
            next.spotName = L("前に出した所", "the earlier spots")
            if Self.matches(q, "歩いて|徒歩|歩きで") { next.radiusKm = AskSearch.besideKm }
            return next
        }
        // 「角島大橋の見どころ教えて」→「近くでは？」は、角島大橋の近く
        if named == nil, viewOf == nil, place == nil, topics.isEmpty, keywords.isEmpty, let one = talk.one, Self.matches(q, Self.bareNearPattern) {
            var next = self
            next.near = false
            next.named = .around
            next.spotIds = one.ids
            next.spotName = one.name
            next.topics = one.topics
            return next
        }
        // 「近くの観光スポットは？」は新しい質問。前の地名と見たいものを引き継がない（2026-12-23 判断: 答えの下に毎回出す札なのに、
        // 京都の紅葉のあとに押すと「京都府で紅葉」を現在地の近くで探し、たいてい0件だった）。
        // 前も「近く」の「近くでほかには？」と、短い「近くでは？」だけは続き
        let continues = (more || closer) && (before.near || before.named == .around)
        if near, named == nil, !continues {
            guard Self.isShortSwap(q) || closer else { return more ? excluding(before, shown, repeating: unseen) : self }
            var next = keepingTurnedDown(before)
            if next.subjects.isEmpty {
                next.topics = before.subjects + next.topics
                next.either = before.either
            }
            next.keepWishes(before, q, own: self)
            if next.season == nil, next.month == nil { next.season = before.season; next.month = before.month }
            if next.dayPart == nil { next.dayPart = before.dayPart }
            if next.keywords.isEmpty { next.keywords = before.keywords }
            // 「富士山が見える所は？」→「近くなら？」の、見える相手
            next.viewOf = before.viewOf
            if before.viewOf != nil { next.spotIds = before.spotIds }
            return next
        }
        // 名前の書かれた質問、地名と見たいものの両方がある質問は、それだけで足りる
        let complete = named != nil || viewOf != nil || ((place != nil || !notPlaces.isEmpty) && !subjects.isEmpty)
        // 「松江城」→「夜景は？」→「全国では？」
        let leaves = before.home != nil && place == nil && Self.matches(q, Self.elsewherePattern)
        guard more || closer || (!complete && (finds || leaves) && q.count <= 24) else { return self }
        if complete && !closer { return more ? excluding(before, shown, repeating: unseen) : self }

        var next = keepingTurnedDown(before)
        if next.place == nil {
            if let old = before.place, !notPlaces.contains(where: { old.isInside($0) }) { next.place = old }
            next.home = next.place == nil ? nil : before.home
            // 「松江城」→「夜景は？」は松江の夜景。書いてある地名の中の所（「京都の紅葉」→「清水寺の料金は？」→「夜景は？」）は、その地名のまま
            if !more, !closer, notPlaces.isEmpty, before.named != .around, before.viewOf == nil, !before.near, let one = talk.one,
               !Self.matches(q, Self.elsewherePattern) {
                let ids = Set(one.ids), rows = spots.filter { ids.contains($0.spotId) }
                if !rows.contains(where: { next.place?.contains($0) == true }), let home = AskPlace.home(of: rows, in: spots) {
                    next.place = home.wide
                    next.home = Home(ids: one.ids, town: home.town)
                }
            } else if leaves {
                // 「松江城」→「夜景は？」→「ほかの県では？」
                next.place = nil
                next.home = nil
            }
            next.notPlaces += before.notPlaces.filter { !next.notPlaces.contains($0) }
            // 前の地名は、この質問で新しく見たいものを言われたときだけ、合う所が無ければ外せる。書かれていない、前の所の地名はいつでも
            next.placeInherited = next.place != nil && (!subjects.isEmpty || next.home != nil)
        }
        if next.subjects.isEmpty {
            next.topics = before.subjects.filter { !notTopics.contains($0) } + next.topics
            next.either = before.either
        }
        next.keepWishes(before, q, own: self)
        if next.season == nil, next.month == nil { next.season = before.season; next.month = before.month }
        if next.dayPart == nil { next.dayPart = before.dayPart }
        if next.keywords.isEmpty { next.keywords = before.keywords }
        next.notTopics += before.notTopics.filter { !next.notTopics.contains($0) && !next.topics.contains($0) }
        // 地名を替えた質問（「北海道では？」）は、前の「〜の近く」を持ち越さない
        if place == nil {
            next.named = before.named == .around ? .around : nil
            if next.named != nil || before.viewOf != nil {
                next.spotIds = before.spotIds
                next.spotName = before.spotName
            }
            next.viewOf = before.viewOf
            next.near = next.near && next.named == nil || before.near
            next.radiusKm = radiusKm ?? before.radiusKm
        } else {
            next.viewOf = before.viewOf
            if before.viewOf != nil { next.spotIds = before.spotIds }
        }
        if closer {
            next.radiusKm = (before.radiusKm ?? (before.named == .around ? AskSearch.aroundKm : Double(AskLibrary.nearKm))) / 2
            if next.named != .around { next.near = true }
        } else if more {
            next = next.excluding(before, shown, repeating: unseen)
        }
        return next
    }

    /// 前の希望を引き継ぐ。「穴場は？」と「有名な所は？」は、後に聞いた方だけ。
    /// 「大阪の観光スポットは？」のように地名を書いて所を探す質問は、穴場の話の続きと読まない（「大阪は？」「大阪なら？」は続き）
    private mutating func keepWishes(_ before: AskConditions, _ q: String, own: AskConditions) {
        let wantsFamous = topics.contains { $0.id == "famous" }
        topics += before.wishes.filter { !topics.contains($0) && !(lesserKnown && $0.id == "famous") }
        guard !lesserKnown, before.lesserKnown, !wantsFamous else { return }
        let asksAnew = own.place != nil && !Self.asksForOthers(q) && (AskQuery.mentionsSpot(q) || Self.matches(q, "おすすめ|オススメ"))
        lesserKnown = !asksAnew
        lesserKnownInherited = lesserKnown && (own.place != nil || !own.subjects.isEmpty)
    }

    /// 前に断られた所（「函館山はもう行った」）を、続きの質問でも外したままにする
    private func keepingTurnedDown(_ before: AskConditions) -> AskConditions {
        var next = self
        next.notSpots.formUnion(before.notSpots.subtracting(spotIds))
        next.notNames = SearchSentence.unique(notNames + (spotIds.isEmpty ? before.notNames : []))
        next.excluded.formUnion(next.notSpots)
        return next
    }

    private func excluding(_ before: AskConditions, _ shown: [String], repeating: Bool) -> AskConditions {
        var next = self
        next.repeatsWhenLess = repeating
        next.excluded.formUnion(before.excluded.union(shown))
        return next
    }

    /// 前に出した所を断って、新しい地名か見たいものを言っている（「そこじゃなくて大阪は？」「そこはもう行ったから大阪の温泉を教えて」）。
    /// 地名があるだけでは、前に出した所の話のまま（「そこは大阪から近い？」「そこ、紅葉は見られる？」）
    private func movesOn(_ q: String) -> Bool {
        guard place != nil || !subjects.isEmpty else { return false }
        let spotWord = "(スポット|場所|名所|\(AskQuery.placeCharacter)|おすすめ|オススメ)"
        // 「そこより大阪の夜景がきれいな所がいい」は、大阪で別の所を探している。
        // 「そこの◯◯を教えて」「そこは京都で有名な所？」「そこは大阪の夜景も見える？」は、前に出した所のこと
        if place != nil, !Self.matches(q, "(\(Self.referPattern))の(?!あと|後|次)"),
           !Self.matches(q, "(\(Self.referPattern))(は|って|も)(?!、?(やめ|もう|いい|いや|別|違))[^。]*[?？]\\s*$"),
           Self.matches(q, spotWord) || (!subjects.isEmpty && Self.matches(q, "教えて|見たい|撮りたい|行きたい|探し|がいい")) { return true }
        if Self.matches(q, "(\(Self.referPattern))((じゃ|では)な|は?、?(もう|いいから|いやだから))") { return true }
        return place != nil && Self.matches(q, "(\(Self.referPattern))[^。？?]{0,8}(けど|けれど)")
    }

    /// 「そこ」「2つ目」が指す、前に出した所。指していなければ nil
    static func pointed(_ q: String, _ talk: Talk) -> [String]? {
        let shown = talk.shown
        guard !talk.about.isEmpty else { return nil }
        let order = ["最初の", "1つ目", "一つ目", "1番目", "2つ目", "二つ目", "2番目", "3つ目", "三つ目", "3番目", "4つ目", "四つ目", "4番目", "5つ目", "五つ目", "5番目"]
        let position = [0, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4]
        for (w, i) in zip(order, position) where q.contains(w) && i < shown.count { return [shown[i]] }
        if q.contains("最後の"), let last = shown.last { return [last] }
        // 「それ以外」「そこの近く」は、その所のことではない
        guard !asksForOthers(q), !AskQuery.mentionsNear(q), !matches(q, pointedNearPattern) else { return nil }
        return matches(q, referPattern) ? talk.about : nil
    }
}
