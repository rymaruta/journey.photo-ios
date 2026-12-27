import Foundation

/// 位置情報の無い写真の、撮影地の候補1つ（2026-12-26・owner「たまにどこで撮ったかわからなくなる」）。
struct PlaceCandidate: Identifiable, Equatable, Sendable {
    /// 何から見つけたか。並びの順（確かな方が先）
    enum Source: Int, Sendable {
        /// 写真に写った字（看板など）
        case text
        /// 同じ頃に撮った写真の位置
        case sameTime
        /// AI に写真を見せた答え（`PhotoPlaceAI`）
        case ai
    }

    /// 実在する場所だけ（観光スポットの索引か、Apple の地図の地点）。字だけの候補は作れない
    enum Place: Equatable, Sendable {
        case spot(OfficialSpot)
        case nearby(NearbyPlace)
    }

    var place: Place
    let source: Source

    var id: String {
        switch place {
        case .spot(let spot): return "spot:\(spot.spotId)"
        case .nearby(let place): return "nearby:\(place.id)"
        }
    }

    var name: String {
        switch place {
        case .spot(let spot): return spot.name
        case .nearby(let place): return place.name
        }
    }

    /// 県（日本の外は国）
    var area: String? {
        switch place {
        case .spot(let spot): return ScreenshotPlacesText.area(of: spot)
        case .nearby(let place): return place.area
        }
    }

    /// 選んだときに送る座標（どちらも約1kmに丸めた公開の値）
    var coords: Photo.Coords? {
        switch place {
        case .spot(let spot): return spot.coords
        case .nearby(let place): return place.coordsToSend
        }
    }
}

/// 候補を作る係の1つ。**順に試す列**にして渡す（同じ頃の写真 → 字）
struct PlaceCandidateStep {
    let source: PlaceCandidate.Source
    let find: @MainActor () async -> [PlaceCandidate]
}

/// 候補の並び、絞り方、出す条件（画面も通信も持たない）。
///
/// **違う候補を出すくらいなら出さない。** 1つも無ければ画面は今のまま。
enum PlaceCandidates {

    /// 横に並べる数
    static let limit = 8
    /// 写真の字から取る数。これより多くの場所が書いてあるのは、案内板や地図や本の写真
    static let textLimit = 3
    /// 写真の字の場所どうし、字の場所と同じ頃の写真の位置が、これより離れていたら信じない（km）
    static let agreeKm: Double = 30

    // MARK: 作る

    /// 係を順に試して、見つかった候補を1つの並びに
    @MainActor
    static func run(_ steps: [PlaceCandidateStep]) async -> [PlaceCandidate] {
        var found: [PlaceCandidate] = []
        for step in steps {
            if Task.isCancelled { return [] }
            found = merged(found, await step.find())
        }
        return found
    }

    /// 確かな方（字 → 同じ頃の写真 → AI）が先。同じ名前は1つ
    static func merged(_ a: [PlaceCandidate], _ b: [PlaceCandidate]) -> [PlaceCandidate] {
        let all = (a + b).enumerated()
            .sorted { ($0.element.source.rawValue, $0.offset) < ($1.element.source.rawValue, $1.offset) }
        var names = Set<String>()
        return Array(all.map(\.element).filter { names.insert(MapSearch.fold($0.name)).inserted }.prefix(limit))
    }

    /// 同じ頃に撮った写真の位置（`center`）の近くの場所。並びは今までのチップと同じ（`UploadPlaceStatus.chips`）
    static func sameTime(center: Photo.Coords, nearSpots: [OfficialSpot], nearby: [NearbyPlace]) -> [PlaceCandidate] {
        let close = nearSpots.first?.coords.map {
            TravelDistance.kilometers(from: center, to: $0) <= UploadPlaceStatus.closeSpotKm
        } ?? false
        let chips = UploadPlaceStatus.chips(nearSpots: nearSpots, nearby: nearby, recent: [], closeSpot: close, limit: limit)
        return chips.compactMap { chip in
            switch chip {
            case .spot(let spot): return PlaceCandidate(place: .spot(spot), source: .sameTime)
            case .nearby(let place): return PlaceCandidate(place: .nearby(place), source: .sameTime)
            case .recent: return nil
            }
        }
    }

    /// 写真の字から。**観光スポットの名前に確かに当たったものだけ**（人の名前、表札、店の名前は、名前の表に無いので出ない）。
    /// - 「角島大橋 5km」のような、よそを指す道しるべの行は読まない
    /// - 確かに同じ頃の写真の位置（`anchor`・`PhotoPlaceHints.Center.isSure`）があれば、離れた場所は出さない（ポスターや土産の字）
    /// - 無ければ、書いてある場所が3つまでで、互いに近いときだけ（案内板や旅の本の写真では、どこか決められない）
    static func fromText(_ lines: [ImageTextLine], in catalog: ScreenshotPlaceCatalog, anchor: Photo.Coords?) -> [PlaceCandidate] {
        let distances = lines.filter { isDistance($0.texts.first ?? "") }
        let readable = lines.filter { line in !distances.contains { isSameRow(line, $0) } }
        let spots = ScreenshotPlaces.find(pages: [readable], in: catalog).found
            .filter(\.isSure).map(\.spot).filter { $0.coords != nil }
        let trusted: [OfficialSpot]
        if let anchor {
            trusted = spots.filter { near($0.coords, anchor) }
        } else {
            let together = spots.allSatisfy { a in spots.allSatisfy { near(a.coords, $0.coords) } }
            trusted = spots.count <= textLimit && together ? spots : []
        }
        return trusted.prefix(textLimit).map { PlaceCandidate(place: .spot($0), source: .text) }
    }

    /// 写真の字の場所と、同じ頃の写真の位置（`center`）が離れていたら、位置の方の候補を下げる。
    /// 確かな位置と合わない字は `fromText` がもう落としているので、ここに残る食い違いは位置の方が当てにならない
    static func agreeing(_ found: [PlaceCandidate], center: Photo.Coords?) -> [PlaceCandidate] {
        let texts = found.filter { $0.source == .text }
        guard !texts.isEmpty, !texts.contains(where: { near($0.coords, center) }) else { return found }
        return found.filter { $0.source != .sameTime }
    }

    /// 同じ日の写真の位置（`PhotoPlaceHints.whereabouts`）から、これより近ければ「その日に行ける所」と見る（km）
    static let dayKm: Double = 50

    /// AI の答えを、同じ日の写真の位置（`around`）で並べ直す。**遠いだけでは消さない。**
    /// 朝は東京、夜は福岡の日、時計のずれ、人からもらった写真では、遠い方が正しい
    /// - 消すのは、撮った時刻が確かで（`takenAt`）、前後90分の写真からその時間では行けない所だけ（`PhotoPlaceHints.isOutOfReach`）
    /// - 近い所を先に。近い所どうし、遠い所どうしは、AI の自信の順のまま
    /// - `sameNames`（名前は同じで、地域が食い違う、決まらない所）は、行けない所を除いて、近くに1つだけのときに足す
    static func fromAI(_ spots: [OfficialSpot], sameNames: [OfficialSpot], around: [PhotoPlaceHints.Sighting],
                       takenAt: Date? = nil) -> [PlaceCandidate] {
        func canReach(_ spot: OfficialSpot) -> Bool { Self.canReach(spot, around: around, takenAt: takenAt) }
        func isNear(_ spot: OfficialSpot) -> Bool { Self.isNear(spot, around: around) }
        let spots = spots.filter(canReach), known = Set(spots.map(\.spotId))
        let close = sameNames.filter { canReach($0) && isNear($0) }
        // 別々の答えが同じ所を指すことがある（同じ札を2枚並べない）
        let added = close.count == 1 ? close.filter { !known.contains($0.spotId) } : []
        return (spots.filter(isNear) + added + spots.filter { !isNear($0) }).prefix(limit)
            .map { PlaceCandidate(place: .spot($0), source: .ai) }
    }

    /// 同じ日の写真の近くか
    private static func isNear(_ spot: OfficialSpot, around: [PhotoPlaceHints.Sighting]) -> Bool {
        guard let coords = spot.coords else { return false }
        return around.contains { TravelDistance.kilometers(from: coords, to: $0.coords) <= dayKm }
    }

    /// 撮った時刻が確かな写真で、前後90分の写真からその時間で行ける所か
    private static func canReach(_ spot: OfficialSpot, around: [PhotoPlaceHints.Sighting], takenAt: Date?) -> Bool {
        guard let takenAt, let coords = spot.coords else { return true }
        return !PhotoPlaceHints.isOutOfReach(coords, at: takenAt, seen: around)
    }

    /// AI の札（`fromAI`）を、代表写真と見比べた結果で確かめ、似た所を足す（決まりは `PlaceMatchRules`）。
    /// - 行けない所は、見比べる相手にも入れない（そこが1位になると、正しい札まで落とす）
    /// - 同じ日の写真の近くの札は、点が低くても落とさない
    static func refined(_ cards: [PlaceCandidate], with comparison: PlaceComparison, around: [PhotoPlaceHints.Sighting],
                        takenAt: Date? = nil) -> [PlaceCandidate] {
        let known = Dictionary(cards.compactMap { card -> (String, PlaceCandidate)? in
            if case .spot(let spot) = card.place { return (spot.spotId, card) } else { return nil }
        }, uniquingKeysWith: { first, _ in first })
        let spots = cards.compactMap { card -> OfficialSpot? in if case .spot(let spot) = card.place { return spot } else { return nil } }
        let near = Set(spots.filter { isNear($0, around: around) }.map(\.spotId))
        let points = comparison.points.filter { point in
            comparison.spots[point.id].map { canReach($0, around: around, takenAt: takenAt) } ?? false
        }
        return PlaceMatchRules.cards(spots.map(\.spotId), answered: comparison.answered, trusted: near, points: points).compactMap { id in
            known[id] ?? comparison.spots[id].map { PlaceCandidate(place: .spot($0), source: .ai) }
        }
    }

    static func near(_ a: Photo.Coords?, _ b: Photo.Coords?) -> Bool {
        guard let a, let b else { return false }
        return TravelDistance.kilometers(from: a, to: b) <= agreeKm
    }

    /// 「5km」「12 キロ」と距離の書いてある行
    static func isDistance(_ line: String) -> Bool {
        line.precomposedStringWithCompatibilityMapping.lowercased()
            .range(of: #"\d\s*(km|キロ)"#, options: .regularExpression) != nil
    }

    /// 同じ行か（距離の数字だけが別の行に読めることがある）
    private static func isSameRow(_ a: ImageTextLine, _ b: ImageTextLine) -> Bool {
        a == b || (a.box != .zero && b.box != .zero && abs(a.box.midY - b.box.midY) < max(a.box.height, b.box.height))
    }

    // MARK: 絞る

    /// 打った字に合う候補だけ。空なら全部。区切って打った字（「沖縄 橋」）は、全部に合うもの
    static func filter(_ candidates: [PlaceCandidate], query: String) -> [PlaceCandidate] {
        let words = query.split { $0.isWhitespace || "、,，/／・".contains($0) }.map(String.init)
        return candidates.filter { candidate in words.allSatisfy { matches(candidate, $0) } }
    }

    private static func matches(_ candidate: PlaceCandidate, _ word: String) -> Bool {
        let needle = MapSearch.fold(word)
        guard !needle.isEmpty else { return true }
        var words: [String?] = [candidate.name, candidate.area]
        if case .spot(let spot) = candidate.place {
            words += [spot.reading, spot.nameEn, spot.region?.prefecture, spot.region?.city, spot.region?.country]
            if OfficialSpotIndex.aliasMatches(spot.aliases?.value, needle: needle) { return true }
        }
        if words.contains(where: { $0.map { MapSearch.fold($0).contains(needle) } ?? false }) { return true }
        return startsArea(of: candidate, kana: word)
    }

    /// 変換の途中（「おき」→「おきなわ」→「沖縄」）で候補が出たり消えたりしないよう、県の名前は読みの頭でも当てる
    private static func startsArea(of candidate: PlaceCandidate, kana word: String) -> Bool {
        let romaji = KanaRomaji.fold(KanaRomaji.romaji(word))
        guard !romaji.isEmpty, case .spot(let spot) = candidate.place, let prefecture = spot.region?.prefecture,
              let english = PrefectureAreas.englishName(of: prefecture) else { return false }
        return KanaRomaji.fold(english).hasPrefix(romaji)
    }

    /// 探し終えた結果
    struct Outcome: Equatable, Sendable {
        var found: [PlaceCandidate]
        /// 最後まで調べられたか（圏外や時間切れで、一覧、近くの場所、字のどれかを読めなかった回は false。あとで探し直す）
        var isComplete = true
        /// AI にも見せて答えが来たか（前に来た答えを使った回も）
        var askedAI = false
        /// AI の答えた国と地域（見せていない、答えが空だった回は nil）
        var answer: PhotoPlaceAnswer?

        /// 端末の中では最後まで調べて、1つも無かった（AI に見せてよい）
        var isEmptyHanded: Bool { isComplete && found.isEmpty }
    }

    /// AI に見せた結果
    enum AIAnswer: Equatable, Sendable {
        /// 答えが来た（空は、当たる観光スポットが無かった）
        case found([PlaceCandidate], answer: PhotoPlaceAnswer? = nil)
        /// 頼めなかった（圏外、休み、許していない、撮影地を打った）。「無かった」ではない
        case notAsked
    }

    // MARK: 欄の下に出す物

    /// 写真ごとの、探し具合
    enum Search: Equatable {
        case searching
        case done([PlaceCandidate])
    }

    /// 撮影地の欄の下
    enum Area: Equatable {
        /// 今の画面のまま（探していない、候補が無い、打った字に合う候補が無い）
        case plain
        case searching
        /// `query` は打った字（空なら全部）
        case cards([PlaceCandidate], query: String)
        /// 候補から入れたまま
        case picked

        var isCards: Bool {
            if case .cards = self { return true }
            return false
        }

        /// 札の高さを使っているか
        var isTall: Bool {
            switch self {
            case .searching, .cards: return true
            case .plain, .picked: return false
            }
        }
    }

    /// - Parameters:
    ///   - picked: 候補から入れた名前
    ///   - attaches: 「地図に位置を載せる」。オフなら探さず、見つけた分も出さない
    static func area(_ search: Search?, location: String, picked: String?, attaches: Bool) -> Area {
        let typed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty, typed == picked { return .picked }
        guard attaches, let search else { return .plain }
        switch search {
        case .searching:
            return .searching
        case .done(let all):
            let shown = filter(all, query: typed)
            return shown.isEmpty ? .plain : .cards(shown, query: typed)
        }
    }
}

/// 候補の画面の言葉
enum PlaceCandidateText {
    static var searching: String { L("写真から撮影地を探しています", "Looking for the place in your photo") }
    /// - Parameter byAI: AI が推した候補。当たりは半分に届かないので、言い切らない
    static func found(query: String, fromDraft: Bool = false, byAI: Bool = false) -> String {
        if byAI, query.isEmpty {
            return fromDraft
                ? L("もしかして、ここですか？下書きの間に AI が選びました", "Could it be here? Picked by AI while in your drafts")
                : L("もしかして、ここですか？AI が写真から選びました", "Could it be here? Picked by AI from your photo")
        }
        if fromDraft, query.isEmpty {
            return L("下書きの間に見つけた候補です。合えば押してください",
                     "Found while this was in your drafts. Tap one if it\u{2019}s right.")
        }
        return query.isEmpty ? L("写真から見つけた候補です。合えば押してください", "Places found from your photo. Tap one if it\u{2019}s right.")
            : L("「\(query)」に合う候補です", "Matches for \u{201C}\(query)\u{201D}")
    }
    static var picked: String { L("候補から入れました", "Added from the suggestions") }
    /// 札に出す名前。英語の画面では台帳の英語名（無ければ日本語の名前）
    static func cardName(_ candidate: PlaceCandidate) -> String {
        guard case .spot(let spot) = candidate.place, let english = spot.nameEn, !english.isEmpty else { return candidate.name }
        return L(candidate.name, english)
    }
    static func cardLabel(_ candidate: PlaceCandidate) -> String {
        let name = cardName(candidate)
        guard let area = candidate.area else { return L("\(name) を撮影地に入れる", "Use \(name) as the place") }
        return L("\(name)、\(area) を撮影地に入れる", "Use \(name), \(area) as the place")
    }
}
