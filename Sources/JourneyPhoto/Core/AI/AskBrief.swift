import Foundation

/// 1つの質問について、アプリが探して決めたこと。**AI に渡す材料も、画面の札も、ここから出す**
///（前は、AI に渡す行、札、読み取りの札が、同じ質問を別々に読み直していた）
struct AskBrief: Equatable, Sendable {

    /// 読んだ条件（続きの質問なら、前の質問から引き継いだ分も）
    var conditions = AskConditions()
    /// 観光スポットの札を出す質問か
    var wantsSpots = false
    /// 選んだ観光スポット
    var picks: [AskLibrary.Pick] = []
    /// 観光スポットごとに AI に渡す1行（台帳の案内の文から、質問に効く所だけ・`spotId` → 文）
    var notes: [String: String] = [:]
    /// 外した条件、見つからなかった言葉（`AskSearch.Found`）
    var relaxed: [String] = []
    var missing: [String] = []
    var leftPlace: String?
    var partly: Set<String> = []
    /// 現在地が分からず、近さで選べなかった
    var noLocation = false
    /// すべての条件に合う所は、前の回までに全部出した（「ほかにもある？」）。
    /// 2026-12-23 判断: 前は、いま出したばかりなのに「合う所はありませんでした」と言っていた
    var allShown = false

    /// 案内の文が時間内に届かなかった区分（県、国）
    var unread: Set<String> = []
    /// 読み切れなかったので、合う所が無いとは言えない回。`relaxed`、`missing` は空にし、確かめられなかった条件を `unchecked` に置く
    /// （2026-12-23 判断: 読み込みの途中や圏外で、「合う所はありませんでした」と事実でないことを言っていた）
    var incomplete = false
    var unchecked: [String] = []
    /// 条件の一部に合うことだけ分かり、案内の文が届いていないので、残りに合うか分からない所（`partly` には入れない）
    var unsettled: Set<String> = []
    /// 探した行に、知られ具合（`fame`）があったか
    var knowsFame = false
    /// 圏外で探した回（文の言い方だけに使う）
    var offline = false

    static let empty = AskBrief()

    /// 案内の文を待つ上限（秒）。過ぎたら届いた分だけで探す（読み込みは続き、次の質問に使う）
    static let detailSeconds = 4.0

    // MARK: - 探す

    /// 渡した行（1つ目）のうち、2つ目の行の詳細（案内の文）を重ねて返す。並びは変えない
    typealias Enrich = @Sendable ([OfficialSpot], [OfficialSpot]) async -> [OfficialSpot]

    /// 質問を読み、観光スポットを探して、材料を作る。**画面の流れの外で動く**（7,500件を画面の流れでなめない）
    nonisolated static func make(_ question: String, past: [AskConditions.Past] = [], narrowed: [String]? = nil,
                                 spots: [OfficialSpot], here: Photo.Coords?, fixes: AskConditions.Fixes = .all, enrich: @escaping Enrich) async -> AskBrief {
        let task = Task.detached(priority: .userInitiated) { () -> (AskBrief, [OfficialSpot], Bool) in
            var c = AskConditions.resolve(question, past: past, index: AskSpotIndexCache.index(for: spots), spots: spots, fixes: fixes)
            if narrowed != nil { c.excluded = [] }
            let start = Self.start(question, c)
            guard start.searches else { return (start, [], false) }
            return (start, AskSearch.needs(Self.rows(spots, narrowed), c, here: here), true)
        }
        let (first, needed, searches) = await task.value
        guard searches, !Task.isCancelled else { return first }
        // 案内の文がまだ無い行が要れば、そこだけ重ねる
        let full = needed.isEmpty ? spots : await enrich(spots, needed)
        // 打ったままの言葉が案内の文に出てくるなら、打ち間違いではない。直さずに読み直す
        if let fix = first.conditions.fix, await Task.detached(priority: .userInitiated, operation: { AskTypo.appears(fix, in: full) }).value {
            return await make(question, past: past, narrowed: narrowed, spots: spots, here: here, fixes: .past, enrich: enrich)
        }
        let begun = first
        let search = Task.detached(priority: .userInitiated) { [needed] in
            var start = begun
            start.unread = Self.unread(needed, before: spots, after: full)
            return start.filled(from: Self.rows(full, narrowed), here: here)
        }
        var found = await search.value
        // 前の質問の所の県には合う所が無く、ほかの地域から選ぶ回は、ほかの県の案内の文も読む
        if begun.conditions.home != nil, !found.incomplete, !found.allShown, found.leftPlace != nil || found.conditions.place == nil || found.picks.isEmpty {
            let left = found.leftPlace ?? found.conditions.place?.label
            let again = Task.detached(priority: .userInitiated) { () -> (AskBrief, [OfficialSpot]) in
                var open = begun
                open.conditions.place = nil
                open.conditions.placeInherited = false
                open.conditions.home = nil
                return (open, AskSearch.needs(Self.rows(full, narrowed), open.conditions, here: here))
            }
            let (open, more) = await again.value
            let wider = more.isEmpty ? full : await enrich(full, more)
            found = await Task.detached(priority: .userInitiated) {
                var start = open
                start.unread = Self.unread(more, before: spots, after: wider)
                return start.filled(from: Self.rows(wider, narrowed), here: here)
            }.value
            found.leftPlace = found.picks.isEmpty ? nil : left
        }
        // 直したせいで0件になるなら、直さずに探した答えのほうを出す（外す所を直した回は、0件が正しいことがある）
        if found.conditions.fix != nil, found.wantsSpots, found.picks.isEmpty, !found.incomplete, found.conditions.notSpots.isEmpty, found.conditions.notTopics.isEmpty {
            let plain = await make(question, past: past, narrowed: narrowed, spots: spots, here: here, fixes: .past, enrich: enrich)
            if !plain.picks.isEmpty { return plain }
        }
        // 前の質問を直したせいで0件のときも（「美述館」→「京都で」）。前の答えで全部出した回は、直した形のまま
        if fixes != .none, found.wantsSpots, found.picks.isEmpty, !found.incomplete, !found.allShown, !past.isEmpty,
           await Task.detached(priority: .userInitiated, operation: { () -> Bool in
               let index = AskSpotIndexCache.index(for: spots)
               return past.contains { AskTypo.fix($0.question, index: index, spots: spots) != nil }
           }).value {
            let plain = await make(question, past: past, narrowed: narrowed, spots: spots, here: here, fixes: .none, enrich: enrich)
            if !plain.picks.isEmpty { return plain }
        }
        return found
    }

    /// 頼んだ区分のうち、案内の文が1行も重ならなかったもの
    static func unread(_ needed: [OfficialSpot], before: [OfficialSpot], after: [OfficialSpot]) -> Set<String> {
        guard !needed.isEmpty else { return [] }
        let read = Set(after.filter { !$0.isIndexOnly }.map(\.spotId))
        return Set(needed.compactMap(\.shard)).subtracting(before.filter { read.contains($0.spotId) }.compactMap(\.shard))
    }

    /// 詳細を読まずに、手元の行だけで探す（AI を使わない言い替え、試験）
    static func now(_ question: String, past: [AskConditions.Past] = [], spots: [OfficialSpot], here: Photo.Coords?) -> AskBrief {
        let c = AskConditions.resolve(question, past: past, index: AskSpotIndexCache.index(for: spots), spots: spots)
        let start = Self.start(question, c)
        return start.searches ? start.filled(from: spots, here: here) : start
    }

    /// 読んだ条件と、札を出すか。使い方の質問は、見たいものの言葉（花、家族）が入っていても条件にしない（探さない、詳細も読まない）
    private static func start(_ question: String, _ c: AskConditions) -> AskBrief {
        let question = c.fix?.question ?? question
        guard !AskQuery.asksHowToUse(question) else { return .empty }
        var out = AskBrief(conditions: c, wantsSpots: wantsSpots(question, c))
        // 所を探さない質問（「清水寺」→「星の撮り方は？」）に、前の所の地名を付けない
        if !out.wantsSpots, c.home != nil {
            out.conditions.place = nil
            out.conditions.placeInherited = false
            out.conditions.home = nil
        }
        return out
    }

    /// 前に出した札の中から選ぶ質問は、その行だけにする（並びは札の順）
    private static func rows(_ spots: [OfficialSpot], _ narrowed: [String]?) -> [OfficialSpot] {
        guard let narrowed else { return spots }
        let byId = Dictionary(spots.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a })
        return narrowed.compactMap { byId[$0] }
    }

    func filled(from rows: [OfficialSpot], here: Photo.Coords?) -> AskBrief {
        var out = self
        // 種類、季節、時間帯は索引の行だけで分かる。案内の文を見る条件のときだけ、届かなかった区分が結果に効く
        let unsure = !unread.isEmpty && conditions.readsGuides
        var c = conditions
        // 引き継いだ地名の中を読み切れていない間は、「合う所が無い」として地名を外さない（ほかの県が届かないだけなら、今までどおり外す）
        if unsure, let place = c.place, rows.contains(where: { $0.shard.map(unread.contains) == true && place.contains($0) }) {
            c.placeInherited = false
        }
        c = AskSearch.settled(c, in: rows, here: here)
        out.conditions.place = c.place
        out.conditions.home = c.home
        var found = AskSearch.rank(rows, c, here: here)
        if unsure, found.picks.isEmpty || !found.relaxed.isEmpty || !found.missing.isEmpty || !found.partly.isEmpty {
            out.incomplete = true
            out.unchecked = found.relaxed + found.missing
            found.relaxed = []
            found.missing = []
            // 案内の文を読めた所は、一部だけに合うと分かっている
            out.unsettled = Set(rows.filter { found.partly.contains($0.spotId) && $0.isIndexOnly }.map(\.spotId))
            found.partly.subtract(out.unsettled)
        }
        let shown = conditions.excluded.subtracting(conditions.notSpots)
        if !out.incomplete, !shown.isEmpty, found.picks.isEmpty || !found.relaxed.isEmpty || !found.missing.isEmpty || found.leftPlace != nil {
            var whole = c
            whole.excluded = conditions.notSpots
            let all = AskSearch.rank(rows, whole, here: here)
            let gone = !Set(found.missing).isSubset(of: all.missing)
            if !all.picks.isEmpty, all.relaxed.isEmpty, all.leftPlace == nil, found.picks.isEmpty || !found.relaxed.isEmpty || gone || found.leftPlace != nil {
                out.allShown = true
                // その言葉の所を出し切ったあとに、その言葉と関係のない所や、ほかの地域の所を足さない
                if found.picks.isEmpty || gone || found.leftPlace != nil { found = .init() }
            } else if conditions.repeatsWhenLess, !all.picks.isEmpty, !Set(found.relaxed).isSubset(of: all.relaxed) {
                // 「鎌倉の海」→「江の島は何回も行ってるから別のとこ」で、海がもう残っていないとき、大仏を足さない
                found = all
            }
        }
        out.relaxed = found.relaxed
        out.missing = found.missing
        out.leftPlace = found.leftPlace
        out.partly = found.partly
        out.noLocation = conditions.near && here == nil
        out.knowsFame = rows.contains { $0.fame != nil }
        let limit = found.picks.count == 1 ? 200 : found.picks.count <= 3 ? 100 : Self.noteLimit
        for p in found.picks {
            var note = Self.note(for: p.spot, conditions, limit: limit)
            if let beside = found.beside[p.spot.spotId] { note = note.isEmpty ? beside : beside + "。" + note }
            // 先に断る所に当たる文を持つ所は、AI に渡す行からも札からも外す（2026-12-01 の決まりのまま）
            guard AskLibrary.passesGuard([p.spot.name, note]) else { continue }
            out.picks.append(p)
            if !note.isEmpty { out.notes[p.spot.spotId] = note }
        }
        return out
    }

    /// 観光スポットを頭から `count` か所までにする（材料も画面の数も、残した所だけで作る）
    func limited(to count: Int) -> AskBrief {
        guard picks.count > count else { return self }
        var out = self
        out.picks = Array(picks.prefix(count))
        let kept = Set(out.picks.map(\.spot.spotId))
        out.partly.formIntersection(kept)
        out.unsettled.formIntersection(kept)
        out.notes = notes.filter { kept.contains($0.key) }
        return out
    }

    /// 探すか。札を出さない質問でも、名前の書かれた所のこと（「兼六園の料金は？」）と、
    /// 前に出した所の説明（「もっと詳しく教えて」）なら、その所の行を材料に渡す
    var searches: Bool { wantsSpots || conditions.named == .itself || conditions.explains }

    /// 「もっと詳しく教えて」に、AI を使わずに出す文（前に出した所の名前と、台帳の概要の1文目）。文が無ければ nil
    var explanation: String? {
        guard conditions.explains else { return nil }
        let lines = picks.compactMap { p in p.spot.summary.map { "\(p.spot.name): " + Self.sentences($0)[0] } }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// 観光スポットを探す質問か。使い方、撮り方の相談、天気や食事だけの質問には札を出さない
    static func wantsSpots(_ question: String, _ c: AskConditions) -> Bool {
        let reading = SearchSentence.readByTable(question)
        let intent = AskQuery.intent(question, reading: reading)
        let text = SearchSentence.fold(question).lowercased()
        if AskQuery.asksHowToUse(question) || c.explains { return false }
        // 名指しの所が見つからないことを言う（札は0枚）
        if c.asksUnknownName { return true }
        // 「歩いて行ける？」だけの質問は、所を探していない
        if c.only == nil, !c.finds, AskQuery.asksOnlyWalk(text) { return false }
        if c.only != nil { return true }
        // 「おすすめのカメラは？」は、所を探していない
        if !AskQuery.mentionsSpot(text), !c.finds, ["カメラ", "レンズ", "三脚", "スマホ", "土産", "みやげ", "アプリ"].contains(where: { text.contains($0) }) { return false }
        let advice = AskQuery.adviceWords.contains { text.contains($0) }
        let placeWord = AskQuery.mentionsSpot(text)
        if advice, !placeWord { return false }
        if c.gaps.contains(.weather), !placeWord { return false }
        if intent.plan { return true }
        // 食事の店と宿は台帳に無い。観光スポットも聞かれていなければ、札を出さない
        if c.gaps.contains(where: { [.food, .stay].contains($0) }), !placeWord, c.subjects.isEmpty, c.named == nil { return false }
        if intent.howTo, !c.finds { return false }
        if intent.spots { return true }
        // 名前の書かれた所の由来や住所を聞く質問は、すすめる札を出さない（答えの材料には渡す・`searches`）
        if c.named == .itself { return ["行きたい", "いきたい", "見たい", "撮りたい", "行くなら", "見え", "見られ", "望め", "撮れ"].contains { text.contains($0) } }
        // 「函館山ではなくて別のとこがいい」。「清水寺はもう行った」だけなら、別の所を求めていない
        if !c.notNames.isEmpty, AskConditions.asksForOthers(text) { return true }
        // 「雨の日の過ごし方は？」のように、場所の手がかりが天気だけの質問も
        if c.place == nil, c.notTopics.isEmpty, c.notPlaces.isEmpty, c.season == nil, c.dayPart == nil, !c.near, c.named == nil, c.viewOf == nil, !c.lesserKnown, !text.contains("どこ"), c.topics.allSatisfy({ $0.kind == .setting }) { return false }
        return c.finds
    }

    // MARK: - AI に渡す文

    /// 8か所のときの1か所の文の長さ（字）。前の作り（概要を120字、200字）より短く、質問に効く所だけを選ぶ
    static let noteLimit = 40

    /// 案内の文から、質問に効く1文を選ぶ。**台帳の字のまま**（言い換えない）。長ければ切って「…」
    static func note(for s: OfficialSpot, _ c: AskConditions, limit: Int) -> String {
        let season = c.season ?? c.subjects.compactMap(\.season).first
        let part = c.dayPart ?? c.subjects.compactMap(\.dayPart).first
        let words = c.topics.flatMap(\.texts)
        let typed = (c.keywords + [c.viewOf].compactMap { $0 }).map(AskSearch.typedKey)
        var best: (text: String, score: Double)?
        func add(_ text: String, _ base: Double) {
            for (i, sentence) in sentences(text).enumerated() {
                let hits = words.reduce(0.0) { $0 + (sentence.contains($1) ? 1 : 0) }
                    + typed.reduce(0.0) { $0 + (AskSearch.hasTyped(sentence, $1) ? 1 : 0) }
                let score = base + min(hits, 3) * 2 - Double(i) * 0.1
                if score > (best?.score ?? -1) { best = (sentence, score) }
            }
        }
        if let summary = s.summary { add(summary, 1) }
        for g in s.seasons {
            if let season { if g.season == season.rawValue { add(g.text, 2) } } else { add(g.text, 0.2) }
        }
        for t in s.times {
            if let part { if part.ledgerTimes.contains(t.time) { add(t.text, 1.8) } } else { add(t.text, 0.1) }
        }
        // 1か所か2か所なら概要も添える。季節を聞かれたときは、ほかの季節の話が混じるので添えない
        if limit >= 100, season == nil, let summary = s.summary, let best, !summary.contains(best.text) {
            return clip(best.text + sentences(summary)[0], limit)
        }
        if limit >= 200, season == nil, let summary = s.summary { return clip(summary, limit) }
        return best.map { clip($0.text, limit) } ?? ""
    }

    static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "。" { out.append(current); current = "" }
        }
        if !current.isEmpty { out.append(current) }
        return out.isEmpty ? [text] : out
    }

    static func clip(_ text: String, _ limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit - 1)) + "…" : text
    }

    /// 季節の並びを渡すか。1か所のことを聞かれたときと、季節を聞かれたのに案内の文が無い行だけ
    /// （選んだ所はどれもその季節に合うので、文のある行に並びまで足すと字の量だけ増える）
    func tellsSeasons(_ s: OfficialSpot) -> Bool { picks.count == 1 || (notes[s.spotId] == nil && season != nil) }
    /// 時間帯の並びを渡すか（季節と同じ）
    func tellsTimes(_ s: OfficialSpot) -> Bool {
        picks.count == 1 || (notes[s.spotId] == nil && (conditions.dayPart != nil || conditions.topics.contains { $0.dayPart != nil }))
    }

    /// 観光スポットの行のほかに、AI に渡すこと: 合わなかった条件、見立て、情報に無いこと。無ければ nil。
    /// 資料（データ）として渡すので、頼みではなく事実の文で書く。**分からないことは、分からないと書いて渡す**（AI に作らせない）
    /// 打ち間違いを直した回は、そのことを最後に足す
    var about: String? {
        let lines = [resultNote, conditions.fix?.about].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined()
    }

    /// `about` のうち、探した結果から言えること
    var resultNote: String? {
        var lines: [String] = []
        if wantsSpots, incomplete {
            let names = unchecked.isEmpty ? "合う所がほかにあるか" : "\(unchecked.joined(separator: "、"))に合うか"
            lines.append("案内の文をまだ読み込めていない所があり、\(names)は確かめられていない。少し待ってからもう一度聞くと、読み込めた分も入る。")
        }
        if wantsSpots, !relaxed.isEmpty {
            let names = relaxed.joined(separator: "、")
            // 近くを探した回は、近くに無いだけ
            let near = conditions.near && !noLocation ? "現在地から約\(Int(conditions.radiusKm ?? Double(AskLibrary.nearKm)))kmの中に、" : ""
            lines.append(allShown ? "すべての条件に合う所は、前の答えで全部出した。ここからは\(names)を外して選んだ。"
                : picks.isEmpty ? "\(near)\(names)に合う所は、観光スポットの情報に無い。" : "すべての条件に合う所は観光スポットの情報に無く、\(names)を外して選んだ。")
        }
        if wantsSpots, allShown, picks.isEmpty { lines.append("条件に合う所は、前の答えで全部出した。ほかには無い。") }
        if !partly.isEmpty {
            let names = picks.filter { partly.contains($0.spot.spotId) }.map(\.spot.name)
            lines.append("\(names.joined(separator: "、"))は、条件の一部だけに合う。")
        }
        if !unsettled.isEmpty {
            let names = picks.filter { unsettled.contains($0.spot.spotId) }.map(\.spot.name)
            lines.append("\(names.joined(separator: "、"))は、すべての条件に合うかは確かめられていない。")
        }
        if let leftPlace { lines.append("\(leftPlace)には合う所が無く、ほかの地域から選んだ。") }
        if wantsSpots, !missing.isEmpty {
            lines.append("「\(missing.joined(separator: "」「"))」は、観光スポットの情報に出てこない。")
        }
        let guessed = conditions.topics.filter { $0.kind == .setting || ["kids", "date"].contains($0.id) }.map(\.label)
        if wantsSpots, !picks.isEmpty, !guessed.isEmpty {
            lines.append("\(guessed.joined(separator: "、"))に向くかは、種類からの見立てで、確かめた情報ではない。")
        }
        if wantsSpots, !picks.isEmpty, conditions.lesserKnown { lines.append(lesserKnownLine + "人が少ないかは確かめていない。") }
        if noLocation { lines.append("利用者の現在地は分からない。近さは比べていない。") }
        let gaps = conditions.gaps.filter { $0 != .weather }
        let official = gaps.filter { ![.crowd, .food, .stay].contains($0) }
        if !official.isEmpty {
            lines.append("\(official.map(\.label).joined(separator: "、"))は、このアプリに公式の情報が無く分からない。公式サイトで確かめられる。")
        }
        let others = gaps.filter { [.crowd, .food, .stay].contains($0) }
        if !others.isEmpty { lines.append("\(others.map(\.label).joined(separator: "、"))は、このアプリの情報に無く分からない。") }
        if conditions.gaps.contains(.weather) { lines.append("天気の予報は、この答えでは分からない。天気予報で確かめられる。") }
        return lines.isEmpty ? nil : lines.joined()
    }

    /// 選んだ所のうち、よく知られた所
    private var wellKnownPicks: [AskLibrary.Pick] { picks.filter { ($0.spot.fame?.value ?? 0) >= AskSearch.wellKnown } }

    /// 穴場を聞かれた回に、選んだ所について言えること。古い索引には知られ具合が無く、有名な所しか合わない質問もある（「国宝の穴場の城」）
    private var lesserKnownLine: String {
        let known = wellKnownPicks
        if !knowsFame { return "選んだ所がどれくらい知られているかは分からない。" }
        if known.isEmpty { return "選んだ所に、よく知られた所は入っていない。" }
        if known.count == picks.count { return "あまり知られていない所は見つからず、選んだのはどれもよく知られた所。" }
        return "\(known.map(\.spot.name).joined(separator: "、"))は、よく知られた所。"
    }

    /// 答えの頭の1行。打ち間違いを直した言葉と、前の質問の所から引き継いだ地名（「「松江市」で探しました」）
    func headLine(for answer: AskAnswer) -> String? {
        let place = wantsSpots && conditions.home != nil && leftPlace == nil ? conditions.place?.label : nil
        if let fix = conditions.fix { return fix.headLine(for: answer, searched: wantsSpots, conditions: conditions, place: place) }
        guard let place, answer.engine != .refused, answer.state != .failed else { return nil }
        return L("「\(place)」で探しました", "Searched for \"\(place)\"")
    }

    /// 画面の1行（AI が書き落としても、分からないことと外した条件は必ず見える）。無ければ nil
    var userNote: String? {
        var lines: [String] = []
        if wantsSpots, incomplete { lines.append(incompleteLine) }
        if wantsSpots, !picks.isEmpty, !relaxed.isEmpty {
            let names = relaxed.joined(separator: "、")
            lines.append(allShown ? L("すべてに合う所はもう全部出したので、\(names)を外して選びました", "You've seen every full match, so we left out \(names).")
                : L("すべてに合う所は無かったので、\(names)を外して選びました", "Nothing matched everything, so we left out \(names)."))
        }
        if wantsSpots, allShown, picks.isEmpty { lines.append(allShownLine) }
        if let leftPlace {
            lines.append(L("\(leftPlace)には合う所が無かったので、ほかの地域から選びました", "Nothing matched in \(leftPlace), so these are elsewhere."))
        }
        if wantsSpots, !unsettled.isEmpty {
            let sure = picks.count - partly.count - unsettled.count
            lines.append(L("すべてに合うと分かっている所は\(sure)か所です", "\(sure) are known to match everything."))
        } else if wantsSpots, !partly.isEmpty {
            lines.append(L("すべてに合う所は\(picks.count - partly.count)か所で、残りは一部だけ合う所です", "\(picks.count - partly.count) match everything; the rest match partly."))
        }
        if wantsSpots, !picks.isEmpty, conditions.lesserKnownInherited, knowsFame, wellKnownPicks.count < picks.count {
            lines.append(L("あまり知られていない所を先に選びました", "Lesser-known spots come first."))
        }
        let gaps = conditions.gaps
        let names = gaps.map(\.label).joined(separator: L("、", ", "))
        if !gaps.isEmpty, conditions.named == .itself || conditions.only != nil || (gaps.contains(.weather) && !wantsSpots) {
            lines.append(L("\(names)はアプリの情報に無いので、公式の情報で確かめてください", "\(names): not in the app. Please check official sources."))
        } else if !gaps.isEmpty, wantsSpots {
            lines.append(L("\(names)は観光スポットの情報に無いので、選ぶのに使っていません", "Our spot info doesn't cover \(names), so it wasn't used."))
        }
        return lines.isEmpty ? nil : lines.joined(separator: L("。", " "))
    }

    /// 前の回までに全部出したときの1行（「岐阜県の町並みは、これで全部です」）
    var allShownLine: String {
        let c = conditions, names = c.words
        var head: String
        if let place = c.place {
            head = L("\(place.label)の", " in \(place.label)")
        } else if !c.notPlaces.isEmpty {
            head = L("\(c.notPlaces.map(\.label).joined(separator: "と"))以外の", " outside \(c.notPlaces.map(\.label).joined(separator: ", "))")
        } else if c.named == .around, let name = c.spotName {
            head = L("\(name)の近くの", " near \(name)")
        } else {
            head = c.near ? L("近くの", " nearby") : ""
        }
        // 断られた所（「函館山じゃなくて」）は出していない
        if !c.notNames.isEmpty { head = L("\(c.notNames.joined(separator: "、"))のほかの\(head)", "\(head) besides \(c.notNames.joined(separator: ", "))") }
        if names.isEmpty { return L("\(head)観光スポットは、これで全部です", "That's every spot we have\(head).") }
        if names.count == 1, let topic = c.subjects.first { return L("\(head)\(topic.label)は、これで全部です", "That's all the \(topic.label) we have\(head).") }
        let list = names.joined(separator: L("、", ", "))
        let within = head.hasSuffix("の") ? String(head.dropLast()) + "で" : head
        return L("\(within)\(list)に合う所は、これで全部です", "That's every match for \(list)\(head).")
    }

    var incompleteLine: String { offline ? AskText.unreadOfflineLine : AskText.stillLoadingLine }

    /// 読み取りの札に出す言葉（地名と近さは呼び手が先に出す）
    var chipLabels: [String] {
        var out: [String] = (conditions.notPlaces.map(\.label) + conditions.notTopics.map(\.label) + conditions.notNames).map { L("\($0)以外", "Not \($0)") }
        // 「紅葉」の質問も秋の札を出す（札の案内の文は、この札の季節で選ぶ・`AskLibrary.season(fromChips:)`）
        if let s = season { out.append(s.label) }
        if let d = conditions.dayPart { out.append(d.phrase) }
        if let v = conditions.viewOf { out.append(L("\(v)が見える", "View of \(v)")) }
        out += conditions.topics.map(\.label)
        out += conditions.keywords.filter { !missing.contains($0) }
        return out.filter { !relaxed.contains($0) }
    }

    /// 見出しと答えの季節。はっきり書かれた季節か、見たいもの（桜、紅葉）の季節
    var season: ShootingTime.Season? { conditions.season ?? conditions.subjects.compactMap(\.season).first }

    /// 見出しに使う季節と時間帯（書かれていて、外していないもの。確かめられなかったものも入れない）
    var filter: ShootingTime.Filter {
        let left = relaxed + unchecked
        return .init(season: conditions.season.flatMap { left.contains($0.label) ? nil : $0 },
                     dayPart: conditions.dayPart.flatMap { left.contains($0.phrase) ? nil : $0 })
    }

    /// みんなの写真を足すときに当てる言葉
    var photoWord: String? {
        conditions.keywords.first ?? conditions.subjects.first?.label ?? conditions.place?.label
    }

    /// 0件のときの1行（「香川県で雪景色に合う所はありませんでした。」）
    var emptyReason: String {
        let c = conditions
        if incomplete { return incompleteLine + L("。", "") }
        if allShown { return allShownLine + L("。", "") }
        if picks.isEmpty, relaxed.isEmpty, let word = missing.first {
            return L("観光スポットの情報に「\(word)」とある所はありません。", "No spots in our spot info mention \(word).")
        }
        let place = c.place.map { L("\($0.label)で", "in \($0.label) ") } ?? c.exceptPhrase ?? (c.near ? L("近くで", "nearby ") : "")
        let names = relaxed.isEmpty ? c.words : relaxed
        let cond = names.isEmpty ? L("合う", "matching ") : L("\(names.joined(separator: "、"))に合う", "for \(names.joined(separator: ", ")) ")
        return L("\(place)\(cond)所はありませんでした。", "No spots \(place)\(cond)were found.")
    }

    /// 現在地が要る質問か。「兼六園の近く」のように、名前の書かれた所の近くなら要らない（許可を聞かない）。
    /// 2026-12-23 判断: 前の質問から重ねたあとの条件で決める。前は質問の字で先に切り、「近くで夕日」→「ほかには？」で現在地を取らず、
    /// 全国から選んで「現在地が分からない」と出していた。字だけで見るのは、索引がまだ無いときだけ
    nonisolated static func needsLocation(_ question: String, past: [AskConditions.Past]) async -> Bool {
        guard !AskQuery.asksHowToUse(question) else { return false }
        let written = AskQuery.mentionsNear(SearchSentence.fold(question).lowercased())
        guard let (index, spots) = AskSpotIndexCache.current else { return written }
        return await Task.detached(priority: .userInitiated) {
            let c = AskConditions.resolve(question, past: past, index: index, spots: spots)
            // 引き継いだだけの「近く」は、観光スポットを探す回だけ
            return c.near && (written || wantsSpots(c.fix?.question ?? question, c))
        }.value
    }
}

extension AskConditions {
    /// 条件の名前（季節、時間帯、見える相手、見たいもの、表に無い言葉）
    var words: [String] {
        [season?.label, dayPart?.phrase, viewOf.map { L("\($0)が見える", "view of \($0)") }].compactMap { $0 } + topics.map(\.label) + keywords
    }

    /// 案内の文まで見ないと、合うか決められない条件があるか（ひまわり、富士山が見える、表に無い言葉）
    var readsGuides: Bool { viewOf != nil || !keywords.isEmpty || subjects.contains { !$0.texts.isEmpty } }

    /// 「東京都、神奈川県以外で」
    var exceptPhrase: String? {
        guard !notPlaces.isEmpty else { return nil }
        let names = notPlaces.map(\.label)
        return L("\(names.joined(separator: "と"))以外で", "outside \(names.joined(separator: ", ")) ")
    }

    /// 0件のときの言い替え: 条件を1つ外した文（「香川県で冬に向く所」「沖縄県のおすすめの所」）。外せる物が無ければ nil。
    /// 現在地の近くと地名の両方があれば、近さから外す（「近くで京都府で」と並べない）
    var relaxedPhrase: String? {
        var next = self
        if next.near, next.place != nil || !next.notPlaces.isEmpty { next.near = false }
        else if !next.keywords.isEmpty { next.keywords = [] }
        else if next.dayPart != nil { next.dayPart = nil }
        else if next.topics.count > 1 || (!next.topics.isEmpty && (season != nil || place != nil || near || !notPlaces.isEmpty || !notTopics.isEmpty || !notNames.isEmpty)) { next.topics.removeLast() }
        else if next.near { next.near = false }
        else if next.season != nil, next.place != nil { next.season = nil }
        else { return nil }
        var head = next.place.map { L("\($0.label)で", "in \($0.label) ") } ?? next.exceptPhrase ?? (next.near ? L("近くで", "nearby ") : "")
        // 「東京のお寺以外で棚田」の言い替えで、外してほしいと言ったお寺を戻さない。断られた観光スポットも同じ（押した文は、前の質問を引き継がずに読む）
        let left = (next.place == nil ? [] : next.notPlaces.map(\.label)) + next.notTopics.map(\.label) + next.notNames
        if !left.isEmpty { head += L("\(left.map { $0 + "以外" }.joined(separator: "、"))の", "except \(left.joined(separator: ", ")) ") }
        let cond = next.words.isEmpty ? "" : next.words.joined(separator: L("、", ", ")) + L("に向く", " ")
        guard !cond.isEmpty else {
            if !left.isEmpty { return L("\(head)おすすめの所", "Recommended places \(head)".trimmingCharacters(in: .whitespaces)) }
            if let place = next.place { return L("\(place.label)のおすすめの所", "Recommended places in \(place.label)") }
            if next.near { return L("近くのおすすめの所", "Recommended places nearby") }
            return next.exceptPhrase.map { L("\($0)おすすめの所", "Recommended places \($0)".trimmingCharacters(in: .whitespaces)) } ?? L("おすすめの観光スポット", "Recommended spots")
        }
        return L("\(head)\(cond)所", "Places \(head)\(cond)".trimmingCharacters(in: .whitespaces))
    }
}
