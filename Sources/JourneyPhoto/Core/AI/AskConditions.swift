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
    var topics: [AskTopic] = []
    /// 「動物園や水族館」のように、どちらかでよい話題の組（`AskTopic.id`）
    var either: Set<String> = []
    /// はっきり書かれた季節と時間帯（「冬に」「夜に」「11月」）。「紅葉」のような言葉の季節は話題が持つ
    var season: ShootingTime.Season?
    var dayPart: ShootingTime.DayPart?
    var month: Int?
    var count: Int?
    /// 現在地の近く
    var near = false
    /// 名前の書かれた観光スポット
    var spotIds: [String] = []
    var named: Named?
    var spotName: String?
    /// 近さの上限（km）。「もっと近い所」で縮める
    var radiusKm: Double?
    /// 見える物の名前（「富士山が見える」の富士山）
    var viewOf: String?
    /// 表に無い言葉（名前か案内の文に、字のままあるかを見る）
    var keywords: [String] = []
    var gaps: [AskGap] = []
    /// 前に出した所を外す（「ほかには？」）
    var excluded: Set<String> = []
    /// 前に出した所の中だけ（「そこは」「2つ目は」）
    var only: [String]?

    var subjects: [AskTopic] { topics.filter { $0.kind != .wish } }
    var wishes: [AskTopic] { topics.filter { $0.kind == .wish } }

    /// 場所を選ぶ手がかりがあるか
    var finds: Bool {
        !topics.isEmpty || place != nil || season != nil || dayPart != nil || near || !spotIds.isEmpty || viewOf != nil
    }

    // MARK: - 1つの質問を読む

    static let nearWords = ["近く", "近所", "この辺", "このへん", "周り", "まわり", "周辺", "近辺", "そば", "付近"]
    /// 「〜が見える」と読む言い方（名前のすぐ後ろ、読点までの中）
    static let viewPattern = "^(が|を|の|と)?[^、。,？?]{0,8}(見え|見られ|望め|望む|眺め|撮れ|写る|写せ|バック|背景|ビュー|一緒に)"
    /// 表に無い言葉のうち、探す言葉ではないもの
    static let notKeywords: Set<String> = [
        "一緒", "両方", "以外", "今度", "週末", "来週", "今週", "明日", "今日", "明後日", "昨日", "来月", "今月", "今年", "来年", "施設",
        "初心者", "一人", "一人旅", "二人", "女子旅", "友達", "友人", "夫婦", "両親", "半日", "一日", "午前", "午後", "雰囲気", "情報", "一覧", "候補",
        "連休", "夏休", "冬休", "春休", "休日", "平日", "写真スポット", "カメラ", "スマホ", "以内", "程度",
        "最高", "最近", "本当", "全部", "素敵", "可愛", "写真映", "旅先", "行先", "行き先",
        "観光名所", "エリア", "ところ", "コース", "ルート", "プラン", "見頃", "例年", "混", "名所", "スポット", "場合", "大丈夫", "可能",
    ]

    /// 丸ごとその言葉のときだけ落とす（「日本三景」の「日本」は落とさない）
    static let wholeOnly: Set<String> = ["日本", "世界", "全国", "地元", "地域", "地方", "土地", "写真", "特別", "観光客"]

    static func parse(_ raw: String, index: AskSpotIndex, spots: [OfficialSpot]) -> AskConditions {
        let folded = SearchSentence.fold(raw.trimmingCharacters(in: .whitespacesAndNewlines)).lowercased()
        let chars = Array(folded)
        var c = AskConditions()
        var rest = chars
        func use(_ range: Range<Int>) { for i in range { rest[i] = " " } }

        var places: [AskPlace] = []
        var named: [(rows: [Int], range: Range<Int>)] = []
        var last: (topic: AskTopic, end: Int)?
        for m in index.matches(in: chars) {
            use(m.range)
            if case .topic(let t) = m.hit, t.kind == .subject {
                if let last, last.end <= m.range.lowerBound, ["や", "か", "または", "とか"].contains(String(chars[last.end..<m.range.lowerBound])) {
                    c.either.formUnion([last.topic.id, t.id])
                }
                last = (t, m.range.upperBound)
            }
            switch m.hit {
            case .place(let p): places.append(p)
            case .topic(let t): if !c.topics.contains(t) { c.topics.append(t) }
            case .spots(let rows):
                named.append((rows, m.range))
            }
        }
        c.place = combined(places)
        if c.place == nil, let t = c.topics.first(where: { !$0.countries.isEmpty }) {
            c.place = AskPlace(label: L("海外", "abroad"), area: .countries(t.countries))
        }
        c.gaps = AskGap.allCases.filter { g in g.words.contains { folded.contains($0) } }
        for g in c.gaps { for w in g.words { for r in ranges(of: Array(w), in: chars) { use(r) } } }
        // 地名や探す言葉に使った字は見ない（「ひまわり」の「まわり」を「周り」と読まない）
        let nearHit = nearWords.contains { !ranges(of: Array($0), in: rest).isEmpty } || folded.contains("near me") || folded.contains("nearby")
        for w in nearWords { for r in ranges(of: Array(w), in: chars) { use(r) } }

        // 残りの字から、季節、時間帯、月、数、表に無い言葉を読む（今の言葉の表のまま）
        let reading = SearchSentence.readByTable(String(rest))
        c.season = reading.season
        c.dayPart = reading.dayPart
        c.month = reading.month
        c.count = reading.count.map { min(max($0, 1), AskLibrary.maxSpots) }
        var words = ([reading.text].compactMap { $0 } + reading.unused).compactMap(AskLibrary.keywordWord)
            .compactMap(bareKeyword)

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
            c.viewOf = w
            words.removeAll { $0 == w }
        }
        c.keywords = words

        if let first = named.first {
            // 同じ名前の所が何か所もあるとき、地名が書いてあればその中
            func chosen(_ rows: [Int]) -> [String] {
                let all = rows.map { spots[$0] }
                let inPlace = c.place.map { p in all.filter(p.contains) } ?? all
                return (inPlace.isEmpty ? all : inPlace).map(\.spotId)
            }
            let seen = named.first { String(chars[$0.range.upperBound...]).range(of: viewPattern, options: .regularExpression) != nil }
            if let seen, !nearHit {
                c.viewOf = String(chars[seen.range])
                c.spotIds = chosen(seen.rows)
            } else {
                // 「金閣寺と銀閣寺の近く」は両方から
                c.spotIds = SearchSentence.unique(named.flatMap { chosen($0.rows) })
                c.spotName = String(chars[first.range])
                c.named = nearHit || areaUse(String(chars[named[named.count - 1].range.upperBound...])) ? .around : .itself
            }
        } else {
            c.near = nearHit
        }
        return c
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

    /// 「嵐山でおすすめの所」のように、観光スポットの名前を場所として使っているか
    static func areaUse(_ after: String) -> Bool {
        after.range(of: "^(エリア|あたり|の?辺り|界隈)|^(で|に|の).{0,12}(おすすめ|オススメ|スポット|観光|所|場所|寄れる)", options: .regularExpression) != nil
    }

    static func ranges(of word: [Character], in chars: [Character]) -> [Range<Int>] {
        guard !word.isEmpty, chars.count >= word.count else { return [] }
        return (0...(chars.count - word.count)).compactMap { i in
            chars[i] == word[0] && Array(chars[i..<(i + word.count)]) == word ? i..<(i + word.count) : nil
        }
    }

    /// 2つ以上の地名。「岐阜の高山」は岐阜県の高山市、「京都と奈良」は両方
    static func combined(_ places: [AskPlace]) -> AskPlace? {
        guard var out = places.first else { return nil }
        for p in places.dropFirst() where p != out {
            switch (out.area, p.area) {
            case (.prefectures(let a), .cities(let b)), (.cities(let b), .prefectures(let a)):
                let inside = b.filter { a.contains(String($0.split(separator: "|", omittingEmptySubsequences: false)[0])) }
                if !inside.isEmpty {
                    let label = { if case .cities = p.area { return p.label } else { return out.label } }()
                    out = AskPlace(label: label, area: .cities(inside))
                }
            case (.prefectures(let a), .prefectures(let b)):
                let common = a.intersection(b)
                out = common.isEmpty ? AskPlace(label: out.label + "、" + p.label, area: .prefectures(a.union(b)))
                    : AskPlace(label: a.count <= b.count ? out.label : p.label, area: .prefectures(common))
            case (.cities(let a), .cities(let b)):
                out = AskPlace(label: out.label + "、" + p.label, area: .cities(a.union(b)))
            case (.countries(let a), .countries(let b)):
                out = AskPlace(label: out.label + "、" + p.label, area: .countries(a.union(b)))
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
    static let referWords = ["そこ", "それ", "その所", "その場所", "そちら", "ここは", "ここの"]

    /// 会話の頭から順に重ねる。続きと読めない質問は、そこから新しい条件にする
    static func resolve(_ question: String, past: [Past], index: AskSpotIndex, spots: [OfficialSpot]) -> AskConditions {
        var state: AskConditions?
        var shown: [String] = []
        for p in past.suffix(4) {
            state = parse(p.question, index: index, spots: spots).following(state, question: p.question, shown: shown)
            if !p.spotIds.isEmpty { shown = p.spotIds }
        }
        return parse(question, index: index, spots: spots).following(state, question: question, shown: shown)
    }

    /// 前の条件に重ねる。「子ども連れなら？」は条件を足し、「大阪なら？」は地名を替え、「ほかには？」は前に出した所を外す
    func following(_ before: AskConditions?, question: String, shown: [String]) -> AskConditions {
        guard let before else { return self }
        let q = SearchSentence.fold(question).lowercased()
        let more = Self.moreWords.contains { q.contains($0) }
        let closer = q.contains("もっと近") || q.contains("より近") || q.contains("いちばん近") || q.contains("一番近")
        if let pointed = Self.pointed(q, shown: shown), named == nil, viewOf == nil {
            var next = self
            next.only = pointed
            return next
        }
        // 「そこの近くの温泉は？」は、前に出した所の近く
        if near, named == nil, !shown.isEmpty, Self.referWords.contains(where: q.contains) {
            var next = self
            next.near = false
            next.named = .around
            next.spotIds = shown
            next.spotName = L("前に出した所", "the earlier spots")
            return next
        }
        // 名前の書かれた質問、地名と見たいものの両方がある質問は、それだけで足りる
        let complete = named != nil || viewOf != nil || (place != nil && !subjects.isEmpty)
        guard more || closer || (!complete && finds && q.count <= 24) else { return self }
        if complete && !closer { return more ? excluding(before, shown) : self }

        var next = self
        if next.place == nil {
            next.place = before.place
            // 前の地名は、この質問で新しく見たいものを言われたときだけ、合う所が無ければ外せる
            next.placeInherited = before.place != nil && !subjects.isEmpty
        }
        if next.subjects.isEmpty {
            next.topics = before.subjects + next.topics
            next.either = before.either
        }
        next.topics += before.wishes.filter { !next.topics.contains($0) }
        if next.season == nil, next.month == nil { next.season = before.season; next.month = before.month }
        if next.dayPart == nil { next.dayPart = before.dayPart }
        if next.keywords.isEmpty { next.keywords = before.keywords }
        // 地名を替えた質問（「北海道では？」）は、前の「〜の近く」を持ち越さない
        if place == nil {
            next.named = before.named == .around ? .around : nil
            if next.named != nil || before.viewOf != nil {
                next.spotIds = before.spotIds
                next.spotName = before.spotName
            }
            next.viewOf = before.viewOf
            next.near = next.near && next.named == nil || before.near
            next.radiusKm = before.radiusKm
        } else {
            next.viewOf = before.viewOf
            if before.viewOf != nil { next.spotIds = before.spotIds }
        }
        if closer {
            next.radiusKm = (before.radiusKm ?? (before.named == .around ? AskSearch.aroundKm : Double(AskLibrary.nearKm))) / 2
            if next.named != .around { next.near = true }
        } else if more {
            next = next.excluding(before, shown)
        }
        return next
    }

    private func excluding(_ before: AskConditions, _ shown: [String]) -> AskConditions {
        var next = self
        next.excluded = before.excluded.union(shown)
        return next
    }

    /// 「そこ」「2つ目」が指す、前に出した所。指していなければ nil
    static func pointed(_ q: String, shown: [String]) -> [String]? {
        guard !shown.isEmpty else { return nil }
        let order = ["最初の", "1つ目", "一つ目", "1番目", "2つ目", "二つ目", "2番目", "3つ目", "三つ目", "3番目", "4つ目", "四つ目", "4番目", "5つ目", "五つ目", "5番目"]
        let position = [0, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4]
        for (w, i) in zip(order, position) where q.contains(w) && i < shown.count { return [shown[i]] }
        if q.contains("最後の"), let last = shown.last { return [last] }
        // 「それ以外」「そこの近く」は、その所のことではない
        guard !moreWords.contains(where: q.contains), !nearWords.contains(where: q.contains) else { return nil }
        return referWords.contains(where: q.contains) ? shown : nil
    }
}
