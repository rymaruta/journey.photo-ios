import Foundation

/// 「AI に聞く」の、答える前の**探す**（2026-12-22 作り直し）。
///
/// 前は、地名1つ、季節、時間帯、言葉1つで絞り、台帳の順に並べていた。1つでも合わなければ0件で、合い方の強さも
/// 場所のばらけも見なかった。今は条件を1つずつ別に見て点を付ける:
///
/// 1. **地名、近さ、前に出した所**で候補を決める（外さない。外すのは、続きの質問で引き継いだ地名だけ）
/// 2. 見たいもの（`AskTopic`）、季節、時間帯がいくつ合うかを数え、**いちばん多く合う組だけ**を残す。全部は合わないとき、
///    どれを外したかを `relaxed` に書く
/// 3. 組の中を、合い方の強さ、希望（子ども連れなど）、知られ具合で並べ、同じ県、市、種類が続かないように選ぶ
///
/// 通信もAIも使わない純粋な計算。詳細（案内の文）がまだ無い行は、種類と名前と、案内のある季節と時間帯だけで見る。
/// 文まで見たい行は `needs` が選び、呼び手が詳細を重ねてからもう一度 `rank` に渡す。
enum AskSearch {

    /// 「〜の近く」の広さ（km）。台帳の座標は約1kmに丸めてある
    static let aroundKm = 6.0
    static let wideAroundKm = 25.0
    /// 「海も温泉も」のように2つを求められたとき、まわりにあると言える近さ
    static let besideKm = 3.0

    /// 知られ具合がこれ以上なら、よく知られた所と数える（公開の行の上から約1/6）
    static let wellKnown = 6

    /// 全部に合う所がこれより少なければ、一部だけに合う所を足す
    static let fewest = 3

    struct Found: Equatable, Sendable {
        var picks: [AskLibrary.Pick] = []
        /// 合う所が無くて外した条件の名前
        var relaxed: [String] = []
        /// 合う所が無くて外した地名（続きの質問で引き継いだもの）
        var leftPlace: String?
        /// 全部に合う所が少なく、条件の一部だけに合う所も足したときの、その所（`spotId`）
        var partly: Set<String> = []
        /// 台帳に見つからなかった言葉
        var missing: [String] = []
        /// 条件の相手が、その所そのものではなくまわりにある（spotId → 「白良浜（約1km）」）
        var beside: [String: String] = [:]
    }

    // MARK: - 詳細が要る行

    /// 1問で読む詳細の区分（県、国）の上限。国内の全部は圧縮で約1MB（写真7枚ほど）。1度読めば端末の控えから出る
    static let maxShards = 47

    /// 案内の文まで読まないと決められない行（区分ごとに1行ずつ）。索引で足りるときも、上に来る所の文は読む（材料に使う）
    static func needs(_ spots: [OfficialSpot], _ c: AskConditions, here: Photo.Coords?) -> [OfficialSpot] {
        let pool = candidates(spots, c, here: here).map(\.spot)
        guard pool.contains(where: \.isIndexOnly) else { return [] }
        // 種類や名前では分からないもの（ひまわり、雲海、富士山が見える）は、候補の県を全部読む
        let textual = c.viewOf != nil || !c.keywords.isEmpty
            || c.subjects.contains { $0.categories.isEmpty && !$0.texts.isEmpty }
        var ordered = rank(spots, c, here: here).picks.map(\.spot)
        if textual || Set(pool.compactMap(\.shard)).count <= 8 {
            ordered += pool
        } else if c.subjects.count >= 2 {
            // 「海が見える展望台」: 展望台は種類で分かるが、海が見えるかは文を読まないと分からない
            ordered += pool.filter { s in c.subjects.contains { strength($0, s, texts: []) >= 0.5 } }
        }
        var seen = Set<String>()
        var out: [OfficialSpot] = []
        for s in ordered where s.isIndexOnly {
            guard let shard = s.shard, seen.insert(shard).inserted else { continue }
            out.append(s)
            if out.count >= maxShards { break }
        }
        return out
    }

    // MARK: - 候補（外さない条件）

    struct Candidate {
        let spot: OfficialSpot
        /// 県（海外は国）の中の、台帳の順。**よく知られた所から書いてある**ので、早いほど先に出す
        let position: Int
        var km: Double?
    }

    static func candidates(_ spots: [OfficialSpot], _ c: AskConditions, here: Photo.Coords?) -> [Candidate] {
        if let only = c.only {
            let byId = Dictionary(spots.enumerated().map { ($0.element.spotId, $0) }, uniquingKeysWith: { a, _ in a })
            return only.compactMap { byId[$0] }.map { row in
                // 「ここから近いのは？」は、前に出した所の中を近い順に
                let km = c.near ? here.flatMap { from in row.element.coords.map { TravelDistance.kilometers(from: from, to: $0) } } : nil
                return Candidate(spot: row.element, position: 0, km: km)
            }
        }
        let named = Set(c.spotIds)
        if c.named == .itself {
            return spots.enumerated().filter { named.contains($0.element.spotId) }.map { Candidate(spot: $0.element, position: $0.offset) }
        }
        let anchors = c.named == .around ? spots.filter { named.contains($0.spotId) }.compactMap(\.coords) : []
        let abroad = c.place.map { p in if case .domestic = p.area { return false } else { return true } } ?? false
        func pool(within limit: Double?) -> [Candidate] {
            var out: [Candidate] = []
            var seen: [String: Int] = [:]
            for s in spots {
                let area = s.region?.country ?? s.region?.prefecture ?? ""
                let i = seen[area, default: 0]
                seen[area] = i + 1
                // 名前の書かれた所そのもの（近くを聞かれた所、見える相手）は出さない
                if named.contains(s.spotId) || c.excluded.contains(s.spotId) { continue }
                // 「東京以外」「お寺以外」
                if c.notPlaces.contains(where: { $0.contains(s) }) || c.notTopics.contains(where: { isAbout($0, s) }) { continue }
                if let place = c.place { if !place.contains(s) { continue } } else if !abroad, s.isAbroad, anchors.isEmpty, !(c.near && here != nil) { continue }
                var km: Double?
                if !anchors.isEmpty {
                    guard let at = s.coords else { continue }
                    km = anchors.map { TravelDistance.kilometers(from: $0, to: at) }.min()
                } else if c.near, let here, let at = s.coords {
                    km = TravelDistance.kilometers(from: here, to: at)
                }
                if let limit { guard let km, km <= limit else { continue } }
                out.append(Candidate(spot: s, position: i, km: km))
            }
            return out
        }
        if !anchors.isEmpty {
            let close = pool(within: c.radiusKm ?? aroundKm)
            return close.count >= 3 || c.radiusKm != nil ? close : pool(within: wideAroundKm)
        }
        if c.near, here != nil { return pool(within: c.radiusKm ?? Double(AskLibrary.nearKm)) }
        return pool(within: nil)
    }

    // MARK: - 合い方

    /// 条件1つ（合う所だけを選ぶもの）
    private enum Need {
        case topic(AskTopic), either([AskTopic]), season(ShootingTime.Season), dayPart(ShootingTime.DayPart), view(String, key: String, strict: Bool), word(String, key: String)

        /// 外す順を決める重さ。見たいものを最後まで残し、時間帯と季節から外す
        var weight: Double {
            switch self {
            case .topic(let t): return t.kind == .setting ? 2.5 : 3
            case .either: return 3
            case .view: return 4
            case .word: return 1.5
            case .season: return 2
            case .dayPart: return 1.75
            }
        }

        var label: String {
            switch self {
            case .topic(let t): return t.label
            case .either(let ts): return ts.map(\.label).joined(separator: L("か", " or "))
            case .season(let s): return s.label
            case .dayPart(let d): return d.phrase
            case .view(let name, _, _): return L("\(name)が見えること", "a view of \(name)")
            case .word(let w, _): return w
            }
        }
    }

    /// 案内の文（概要、季節、時間帯）
    static func texts(_ s: OfficialSpot) -> [String] {
        [s.summary].compactMap { $0 } + s.seasons.map(\.text) + s.times.map(\.text)
    }

    /// 文のどれかに、言葉のどれかがあるか。7,500件の案内の文をなめるので、字ではなくバイトの並びで探す
    static func mentions(_ texts: [String], _ words: [String]) -> Bool {
        !words.isEmpty && texts.contains { t in words.contains { has(t, $0) } }
    }

    private static func bare(_ text: String, without words: [String]) -> String {
        words.reduce(text) { has($0, $1) ? $0.replacingOccurrences(of: $1, with: "") : $0 }
    }

    static func has(_ text: String, _ word: String) -> Bool {
        let hit = text.utf8.withContiguousStorageIfAvailable { t in
            word.utf8.withContiguousStorageIfAvailable { w -> Bool in
                guard let tb = t.baseAddress, let wb = w.baseAddress, w.count <= t.count, !w.isEmpty else { return false }
                return memmem(tb, t.count, wb, w.count) != nil
            }
        }
        return (hit ?? nil) ?? text.contains(word)
    }

    /// 打った言葉を比べる形（全角と半角、大文字と小文字を分けない）
    static func typedKey(_ word: String) -> String { SearchSentence.fold(word).lowercased() }

    /// 台帳の字に、打った言葉（`typedKey`）があるか。英字は大文字と小文字を分けず、語の切れ目で当てる（「SL」を「Island」に当てない）
    static func hasTyped(_ text: String, _ key: String) -> Bool {
        func isWord(_ b: UInt8) -> Bool { (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b) }
        guard key.utf8.contains(where: isWord) else { return has(text, key) }
        let k = Array(key.utf8)
        func scan(_ t: [UInt8]) -> Bool {
            guard t.count >= k.count else { return false }
            return (0...(t.count - k.count)).contains { i in
                for j in k.indices {
                    let b = t[i + j]
                    if ((65...90).contains(b) ? b | 0x20 : b) != k[j] { return false }
                }
                if i > 0, isWord(k[0]), isWord(t[i - 1]) { return false }
                let end = i + k.count
                return !(end < t.count && isWord(k[k.count - 1]) && isWord(t[end]))
            }
        }
        let bytes = Array(text.utf8)
        if scan(bytes) { return true }
        // 全角の英字（「ＳＬ」）は畳んでから見る
        return bytes.contains(0xEF) && scan(Array(typedKey(text).utf8))
    }

    static func mentionsTyped(_ texts: [String], _ key: String) -> Bool { texts.contains { hasTyped($0, key) } }

    /// ほとりの所（`AskTopic.shores`）の合い方
    static let shoreStrength = 0.6

    /// 話題への合い方。1 = 種類か名前で決まる、0.8 = 案内の文に書いてある、0.7 = その時間帯の案内がある、
    /// 0.3 = 詳細がまだ無く、その季節か時間帯の案内があることだけ分かる、0 = 合わない
    static func strength(_ t: AskTopic, _ s: OfficialSpot, texts: [String]) -> Double {
        if t.never.contains(where: { has(s.name, $0) }) { return 0 }
        let blocked = t.notNames.contains { has(s.name, $0) }
        let nameHit = !blocked && t.names.contains { has(s.name, $0) }
        if let category = s.category, t.categories.contains(category) {
            if !t.narrowed.contains(category) { return 1 }
            if nameHit { return 1 }
        } else if nameHit, t.narrowed.isEmpty { return 0.95 }
        let timed = t.dayPart.map { d in s.timeKeys.contains { d.ledgerTimes.contains($0) } } ?? false
        if mentions(texts, t.texts), t.notTexts.isEmpty || mentions(texts.map { bare($0, without: t.notTexts) }, t.texts) { return timed || t.dayPart == nil ? 0.9 : 0.8 }
        if mentions(texts, t.shores) { return shoreStrength }
        if timed, ["sunrise", "sunset", "nightview"].contains(t.id) { return 0.7 }
        if t.id == "nightview", s.timeKeys.contains("dusk") { return 0.55 }
        // その季節、時間帯の案内があることだけ分かる（文にその言葉は無い）。ほかに合う所が無いときだけ残る
        return timed || t.season.map { s.hasSeason($0.rawValue) } ?? false ? 0.3 : 0
    }

    /// 「〜以外」で外す所か。種類と名前だけで見る（夜の案内があるだけの五稜郭を「夜景以外」で外さない）。
    /// 種類で決まらないもの（夜景、朝日、紅葉）は、名前か概要にその言葉がある所
    static func isAbout(_ t: AskTopic, _ s: OfficialSpot) -> Bool {
        if !t.categories.isEmpty {
            var plain = t
            plain.season = nil
            plain.dayPart = nil
            return strength(plain, s, texts: []) >= 0.5
        }
        if t.notNames.contains(where: { has(s.name, $0) }) { return false }
        return mentions([s.name] + [s.summary].compactMap { $0 }, t.names + t.texts)
    }

    private static func strength(_ need: Need, _ s: OfficialSpot, texts: [String], target: [Photo.Coords]) -> Double {
        switch need {
        case .topic(let t): return strength(t, s, texts: texts)
        case .either(let ts): return ts.map { strength($0, s, texts: texts) }.max() ?? 0
        case .season(let season): return s.hasSeason(season.rawValue) ? 1 : 0
        case .dayPart(let d): return s.timeKeys.contains { d.ledgerTimes.contains($0) } ? 1 : 0
        case .view(_, let name, let strict):
            guard mentionsTyped(texts, name) else { return 0 }
            // 見えると書かれた所がほかにあれば、名前が出てくるだけの所（「富士山に似た山」）は数えない
            guard isSeen(name, in: texts) else { return strict ? 0.2 : 0.8 }
            guard !target.isEmpty, let at = s.coords else { return 1 }
            return target.contains { TravelDistance.kilometers(from: $0, to: at) <= 130 } ? 1 : 0
        case .word(_, let w):
            if hasTyped(s.name, w) || mentionsTyped(s.aliases?.value ?? [], w) || s.category == w { return 1 }
            return mentionsTyped(texts, w) ? 0.8 : 0
        }
    }

    /// 名前（`typedKey`）と、見える、望むという言葉が同じ文にあるか
    static func isSeen(_ name: String, in texts: [String]) -> Bool {
        texts.contains { t in
            hasTyped(t, name) && AskBrief.sentences(t).contains { hasTyped($0, name) && mentions([$0], ["見え", "見られ", "見る", "眺め", "眺望", "望む", "望め", "望み", "一望", "背景", "越し", "写", "撮", "映", "入れ"]) }
        }
    }

    /// その季節に行けないと案内にある所
    static func closed(_ s: OfficialSpot, in season: ShootingTime.Season) -> Bool {
        s.seasons.contains { g in
            g.season == season.rawValue
                && ["閉鎖", "休業", "通行止", "休園", "休館", "閉山", "閉園"].contains { g.text.contains($0) }
        }
    }

    /// 並びの点のうち、合い方のほかの分: 知られ具合（索引の `fame`）、写真、案内、台帳の順。
    /// 2026-12-23 判断: 前は案内の数だけで厚さを見て、案内の無いルーヴル美術館が「パリの美術館」に出なかった。
    /// 知られ具合を足し、案内の数は、その季節か時間帯を聞かれたときだけ数える（全部の台帳で80問を流して決めた）。
    /// `fits` = いちばんよく合う所の1つ。**知られ具合で、よく合う所を追い越させない**
    private static func richness(_ s: OfficialSpot, _ c: AskConditions, texts: [String], position: Int, fits: Bool = true) -> Double {
        var v = s.hasPhoto ? 0.5 : 0
        let bySeason = c.season != nil || c.subjects.contains { $0.season != nil }
        let byTime = c.dayPart != nil || c.subjects.contains { $0.dayPart != nil }
        if bySeason { v += 0.12 * Double(min(s.seasonKeys.count, 4)) }
        if byTime { v += 0.12 * Double(min(s.timeKeys.count, 4)) }
        if c.lesserKnown {
            // 台帳の順もよく知られた順。道頓堀やあべのハルカスは `fame` が低いか無いので、順の早い所も知られた所と見込む。
            // `fame` の無い所は、知られていないとは言い切れないので中ほどに置く。別名、国宝、100選も、名の通った所ほど付くので数えない
            let early = 3 + Double(wellKnown - 3) * (1 - Double(position) / 40)
            return v - 0.6 * max(0, max(Double(s.fame?.value ?? 4), early) - 3)
        }
        if !(s.aliases?.value ?? []).isEmpty { v += 0.2 }
        if mentions(texts, ["国宝", "世界遺産", "特別名勝", "日本三", "100選", "百選", "観光名所", "代表する"]) { v += 0.5 }
        let known = s.fame?.value ?? 0
        // 「静かな所」では、よく知られた所を上げも下げもしない
        if fits, !c.wishes.contains(where: { $0.id == "calm" }) {
            // 桜や夜景の名所は、名前の知られた順とは違う（城や湖が、花見山や奥入瀬渓流を追い越していた）
            let weight = bySeason || byTime ? 0.3 : c.wishes.contains { $0.id == "famous" } ? 0.9 : 0.6
            v += weight * Double(known)
        }
        return v + 2.5 / (1 + Double(position) / 8)
    }

    private struct Scored {
        let c: Candidate
        var level = 0.0
        var met: [Bool] = []
        var score = 0.0
        var beside: String?
    }

    /// 前の質問の所から引き継いだ地名を、市か県に決める。市に、その所のほかに合う所があれば市。
    /// 表に無い言葉（台帳に無い地名のことがある・「清水寺」→「池袋の夜景は？」）が県のどこにも無ければ、引き継がない
    static func settled(_ c: AskConditions, in spots: [OfficialSpot], here: Photo.Coords?) -> AskConditions {
        guard let home = c.home, c.only == nil, c.named == nil else { return c }
        var out = c
        let words = c.keywords.map { Need.word($0, key: typedKey($0)) }
        let wide = candidates(spots, c, here: here).map(\.spot)
        if !words.isEmpty, !wide.contains(where: { s in words.contains { strength($0, s, texts: texts(s), target: []) > 0 } }) {
            out.place = nil
            out.placeInherited = false
            out.home = nil
            return out
        }
        guard let town = home.town else { return c }
        let either = c.subjects.filter { c.either.contains($0.id) }
        var needs = c.subjects.filter { !c.either.contains($0.id) }.map(Need.topic) + words
        if !either.isEmpty { needs.append(.either(either)) }
        if let s = c.season { needs.append(.season(s)) }
        if let d = c.dayPart { needs.append(.dayPart(d)) }
        let fits = wide.contains { s in
            guard town.contains(s), !home.ids.contains(s.spotId) else { return false }
            let body = texts(s)
            return needs.allSatisfy { strength($0, s, texts: body, target: []) >= 0.5 }
        }
        if fits { out.place = town }
        return out
    }

    /// 条件に合う所を選ぶ
    static func rank(_ spots: [OfficialSpot], _ c: AskConditions, here: Photo.Coords?) -> Found {
        var found = ranked(spots, c, here: here)
        // 地名だけの質問は、同じ名前の観光スポットを1枚目に
        if let id = c.sameName, c.only == nil, !c.excluded.contains(id), let spot = spots.first(where: { $0.spotId == id }) {
            found.picks.removeAll { $0.spot.spotId == id }
            found.picks = Array(([.init(spot: spot, distanceKm: nil)] + found.picks).prefix(limit(c)))
        }
        return found
    }

    private static func ranked(_ spots: [OfficialSpot], _ c: AskConditions, here: Photo.Coords?) -> Found {
        var found = Found()
        var pool = candidates(spots, c, here: here)
        var c = c
        for i in c.topics.indices where !c.topics[i].shores.isEmpty {
            // 湖が足りていれば、ほとりの所を混ぜない
            if pool.filter({ strength(c.topics[i], $0.spot, texts: []) >= 0.5 }).count >= fewest { c.topics[i].shores = [] }
        }
        // 「チェンマイの動物園」のチェンマイ動物園は、市の欄が隣の郡。都市の中に見たいものが無ければ、名前にその都市のある所も見る
        if c.named == nil, c.only == nil, let place = c.place, !place.namesakes.isEmpty, !c.subjects.isEmpty,
           !pool.contains(where: { cand in c.subjects.contains { strength($0, cand.spot, texts: texts(cand.spot)) >= 0.5 } }) {
            var wide = c
            wide.place = AskPlace(label: place.label, area: .any([place.area, .cities(place.namesakes)]))
            pool = candidates(spots, wide, here: here)
            // ソウル大公園の種類は公園で、動物園があることは文に書いてある
            for i in c.topics.indices where c.topics[i].kind == .subject { c.topics[i].texts += c.topics[i].words.filter { $0.count >= 3 } }
        }
        let direct = c.only != nil || c.named == .itself
        let either = c.subjects.filter { c.either.contains($0.id) }
        var needs: [Need] = c.subjects.filter { !c.either.contains($0.id) }.map(Need.topic)
        if !either.isEmpty { needs.append(.either(either)) }
        if let name = c.viewOf {
            let key = typedKey(name)
            let strict = !c.spotIds.isEmpty || pool.contains { isSeen(key, in: texts($0.spot)) }
            // どこにも書かれていない物は、条件にせず「見つからない」と伝える
            if strict || pool.contains(where: { mentionsTyped(texts($0.spot), key) }) { needs.append(.view(name, key: key, strict: strict)) } else { found.missing.append(name) }
        }
        if let s = c.season { needs.append(.season(s)) }
        if let d = c.dayPart { needs.append(.dayPart(d)) }

        if direct {
            // 名前の書かれた所、前に出した所: 条件で落とさない。同じ名前が何か所もあれば、案内の厚い所を先に
            var sorted = pool
            if c.only == nil {
                let ranked = pool.map { row -> (row: Candidate, score: Double) in
                    // 読みで聞かれたときは、読みがそのまま同じで、地名で区別していない名前（「播州 清水寺」より「清水寺」）
                    let read = row.spot.reading == c.spotName && !row.spot.name.contains { " 　（(".contains($0) }
                    let same = row.spot.name == c.spotName || read ? 10.0 : 0
                    return (row, same + richness(row.spot, c, texts: texts(row.spot), position: row.position))
                }
                sorted = ranked.sorted { $0.score > $1.score }.map(\.row)
            }
            if c.only != nil, c.near, here != nil { sorted = pool.enumerated().sorted { ($0.element.km ?? .infinity, $0.offset) < ($1.element.km ?? .infinity, $1.offset) }.map(\.element) }
            found.picks = sorted.prefix(limit(c)).map { .init(spot: $0.spot, distanceKm: $0.km) }
            return found
        }

        let viewed = c.viewOf == nil ? [] : Set(c.spotIds)
        let target: [Photo.Coords] = viewed.isEmpty ? [] : spots.filter { viewed.contains($0.spotId) }.compactMap(\.coords)
        // 表に無い言葉は、台帳のどこかにあるときだけ条件にする。無ければ「見つからない」と伝える
        for w in c.keywords {
            let need = Need.word(w, key: typedKey(w))
            let hit = pool.contains { strength(need, $0.spot, texts: texts($0.spot), target: []) > 0 }
            if hit { needs.append(need) } else { found.missing.append(w) }
        }
        if needs.isEmpty, !found.missing.isEmpty, c.wishes.isEmpty, c.place == nil, !c.near, c.named == nil { return found }

        // 続きの質問で引き継いだ地名は、見たいものがそこに1つも無ければ外す
        if c.placeInherited, let place = c.place, !c.subjects.isEmpty,
           !pool.contains(where: { cand in c.subjects.contains { strength($0, cand.spot, texts: texts(cand.spot)) >= 0.5 } }) {
            var open = c
            open.place = nil
            let wider = candidates(spots, open, here: here)
            if wider.contains(where: { cand in c.subjects.contains { strength($0, cand.spot, texts: texts(cand.spot)) >= 0.5 } }) {
                pool = wider
                c.place = nil
                found.leftPlace = place.label
            }
        }

        // 海、湖、温泉のように土地に広がるものは、まわりにあれば合うと数える（2つ以上を求められたときだけ）
        let spread = c.subjects.count + (c.viewOf == nil ? 0 : 1) >= 2 ? c.subjects.filter(\.spreads) : []
        let around: [String: [(OfficialSpot, Photo.Coords)]] = Dictionary(uniqueKeysWithValues: spread.map { t in
            (t.id, spots.compactMap { s in
                guard let category = s.category, t.categories.contains(category), let at = s.coords else { return nil }
                return (s, at)
            })
        })

        var scored: [Scored] = pool.map { cand in
            var row = Scored(c: cand)
            let body = texts(cand.spot)
            for need in needs {
                let v = strength(need, cand.spot, texts: body, target: target)
                row.met.append(v >= 0.5)
                row.level += need.weight * (v >= 0.5 ? 1 : v)
                row.score += need.weight * v
                // 湖そのものを、ほとりの所より先に
                if case .topic(let t) = need, !t.shores.isEmpty, v == shoreStrength { row.score -= 4 }
            }
            for wish in c.wishes where wish.id != "famous" {
                row.score += 2 * strength(wish, cand.spot, texts: body)
            }
            if let month = c.month, AskLibrary.mentions(cand.spot, month: month, season: c.season) { row.score += 2 }
            let season = c.season ?? c.subjects.compactMap(\.season).first
            if let season, closed(cand.spot, in: season) { row.score -= 3 }
            return row
        }
        if !around.isEmpty {
            for i in scored.indices where scored[i].met.contains(true) {
                guard let at = scored[i].c.spot.coords else { continue }
                for (j, need) in needs.enumerated() where !scored[i].met[j] {
                    guard case .topic(let t) = need, let others = around[t.id] else { continue }
                    let near = others.compactMap { o -> (String, Double)? in
                        guard abs(o.1.lat - at.lat) < 0.05, abs(o.1.lng - at.lng) < 0.06, o.0.spotId != scored[i].c.spot.spotId else { return nil }
                        let km = TravelDistance.kilometers(from: at, to: o.1)
                        return km <= besideKm ? (o.0.name, km) : nil
                    }.min { $0.1 < $1.1 }
                    guard let near else { continue }
                    scored[i].met[j] = true
                    scored[i].level += need.weight * 0.9
                    scored[i].score += need.weight * 0.6
                    scored[i].beside = L("近くに\(near.0)（約\(max(1, Int(near.1.rounded())))km）", "near \(near.0)")
                }
            }
        }

        // 全部に合う所が無いときは、合う所の少ない条件を大事にする（「紫陽花と神社」なら、どこにでもある神社より紫陽花）
        if needs.count >= 2, !scored.contains(where: { !$0.met.contains(false) }) {
            let counts = needs.indices.map { j in scored.filter { $0.met[j] }.count }
            let most = Double(max(counts.max() ?? 0, 1))
            for i in scored.indices {
                for j in needs.indices where scored[i].met[j] { scored[i].level += 0.6 * (1 - Double(counts[j]) / most) }
            }
        }
        let best = scored.map(\.level).max() ?? 0
        let floor = best >= 1 ? best - 0.35 : best * 0.9
        // 案内の厚さと知られ具合は、合い方の点を付け終えてから足す
        let top = scored.filter { $0.level >= floor }.map(\.score).max() ?? 0
        for i in scored.indices {
            let r = scored[i]
            scored[i].score += richness(r.c.spot, c, texts: texts(r.c.spot), position: r.c.position, fits: r.score >= top - 0.2)
        }
        // いちばん多く合う組だけ
        if !needs.isEmpty {
            guard best > 0 else {
                if c.named == .around, c.radiusKm == nil {
                    // すぐ近くに無ければ、少し広げて探し直す
                    var wide = c
                    wide.radiusKm = wideAroundKm
                    return rank(spots, wide, here: here)
                }
                found.relaxed = needs.map(\.label)
                found.picks = []
                return found
            }
            let all = scored
            scored = scored.filter { $0.level >= floor }
            // 全部に合う所が1つか2つしか無ければ、見たいものには合う所を足して3つにする（どれが一部だけかは伝える）
            if needs.count >= 2, scored.count < Self.fewest, limit(c) >= Self.fewest, scored.contains(where: { !$0.met.contains(false) }) {
                let full = Set(scored.map(\.c.spot.spotId))
                let more = all.filter { r in !full.contains(r.c.spot.spotId) && zip(needs, r.met).contains { $0.1 && $0.0.weight >= 3 } }
                    .sorted { ($0.level, $0.score) > ($1.level, $1.score) }.prefix(Self.fewest - scored.count)
                found.partly = Set(more.map(\.c.spot.spotId))
                for var r in more {
                    r.score = -10 + r.score / 100
                    scored.append(r)
                }
            }
            if let top = scored.first(where: { $0.level == best }) {
                found.relaxed += zip(needs, top.met).filter { !$0.1 }.map(\.0.label)
            }
        }

        // 希望のどれにも合わない所は、合う所が3つ以上あるなら出さない
        let wishes = c.wishes.filter { $0.id != "famous" && $0.id != "scenic" }
        if !wishes.isEmpty, needs.isEmpty {
            let fit = scored.filter { row in
                let body = texts(row.c.spot)
                return wishes.contains { strength($0, row.c.spot, texts: body) >= 0.5 }
            }
            if fit.count >= 3 { scored = fit }
        }

        let ordered: [Scored]
        if (c.near && here != nil) || c.named == .around {
            // 近さで聞かれたら近い順（希望があれば、合う所を先に。穴場なら、よく知られた所を後に）
            ordered = Array(scored.sorted { ($0.c.km ?? .infinity) - wishBonus($0) < ($1.c.km ?? .infinity) - wishBonus($1) }.prefix(limit(c)))
            func wishBonus(_ r: Scored) -> Double {
                let hidden = c.lesserKnown && (r.c.spot.fame?.value ?? 0) >= wellKnown ? -3.0 : 0
                return hidden + (wishes.isEmpty ? 0 : wishes.reduce(0) { $0 + strength($1, r.c.spot, texts: texts(r.c.spot)) } * 3)
            }
        } else {
            // 海外の1つの都市の中では、市の欄の書き方（「パリ」「3区」、書いていない）の違いで順を変えない
            let oneCity = { if case .cities = c.place?.area { return pool.first?.spot.isAbroad ?? false }; return false }()
            ordered = spreadOut(scored, limit: limit(c), byPrefecture: isWide(c), byCity: !oneCity, bySubject: c.subjects.isEmpty)
        }
        let usesKm = (c.near && here != nil) || c.named == .around
        found.picks = ordered.map { .init(spot: $0.c.spot, distanceKm: usesKm ? $0.c.km : nil) }
        for row in ordered { if let b = row.beside { found.beside[row.c.spot.spotId] = b } }
        return found
    }

    static func limit(_ c: AskConditions) -> Int { min(max(c.count ?? AskLibrary.maxSpots, 1), AskLibrary.maxSpots) }

    /// 県をまたいで探しているか
    private static func isWide(_ c: AskConditions) -> Bool {
        guard let place = c.place else { return true }
        switch place.area {
        case .prefectures(let p): return p.count > 1
        case .cities: return false
        case .countries, .abroad, .domestic, .any, .within: return true
        }
    }

    /// 点の高い順に1つずつ選び、同じ県、市、種類、すぐ隣の所が続くと点を下げる
    private static func spreadOut(_ rows: [Scored], limit: Int, byPrefecture: Bool, byCity: Bool, bySubject: Bool) -> [Scored] {
        // 上から見れば足りる（7,500件を何度もなめない）
        var left = Array(rows.sorted { ($0.score, $1.c.position) > ($1.score, $0.c.position) }.prefix(300))
        var out: [Scored] = []
        while out.count < limit, !left.isEmpty {
            var best = 0, bestScore = -Double.infinity
            for (i, r) in left.enumerated() {
                var v = r.score
                for o in out {
                    let a = r.c.spot, b = o.c.spot
                    if byPrefecture, a.region?.prefecture == b.region?.prefecture, a.region?.country == b.region?.country { v -= 1.2 }
                    if byCity, a.region?.city != nil, a.region?.city == b.region?.city { v -= 0.35 }
                    if bySubject, a.category == b.category { v -= 0.5 }
                    if let x = a.coords, let y = b.coords, abs(x.lat - y.lat) < 0.011, abs(x.lng - y.lng) < 0.011,
                       a.name.prefix(3) == b.name.prefix(3) { v -= 2 }
                }
                if v > bestScore { bestScore = v; best = i }
            }
            out.append(left.remove(at: best))
        }
        return out
    }
}
