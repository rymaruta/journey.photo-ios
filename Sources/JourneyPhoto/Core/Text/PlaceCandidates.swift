import Foundation

/// 位置情報の無い写真の、撮影地の候補1つ（2026-12-26・owner「たまにどこで撮ったかわからなくなる」）。
struct PlaceCandidate: Identifiable, Equatable, Sendable {
    /// 何から見つけたか。番号は下書きの控えに残るので変えない（`DraftPlaceStore.Place.source`）
    enum Source: Int, Sendable {
        /// 写真に写った字（看板など）
        case text
        /// 同じ頃に撮った写真の位置
        case sameTime
        /// AI に写真を見せた答え（`PhotoPlaceAI`）
        case ai
        /// その日に居た、ほかの所（`PhotoPlaceHints.dayPlaces`）。**見つかったとは数えない**（`PlaceCandidates.isUnanswered`）
        case sameDay
        /// 同じ場所で撮ったと、本人が選んだ写真の近く
        case chosen

        /// 並びの順（確かな方が先）
        var order: Int {
            switch self {
            case .chosen: return 0
            case .text: return 1
            case .sameTime: return 2
            case .sameDay: return 3
            case .ai: return 4
            }
        }
    }

    /// 実在する場所だけ（観光スポットの索引か、Apple の地図の地点）。字だけの候補は作れない
    enum Place: Equatable, Sendable {
        case spot(OfficialSpot)
        case nearby(NearbyPlace)

        /// 場所の位置（公開の値）
        var coords: Photo.Coords? {
            switch self {
            case .spot(let spot): return spot.coords
            case .nearby(let place): return place.coords
            }
        }
    }

    var place: Place
    let source: Source
    /// 札の絵にする、そこで撮った本人の写真（写真ライブラリの印。その日の所だけ）
    var photoId: String?
    /// 一緒に選んだ写真の位置だけから見つけたか
    var isTogether = false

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

    /// 選んだときに撮影地の欄に入れる字
    var label: String {
        switch place {
        case .spot(let spot): return spot.name
        case .nearby(let place): return place.label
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

    /// 確かな方（字 → 同じ頃の写真 → その日の写真 → AI）が先。同じ名前は1つ
    static func merged(_ a: [PlaceCandidate], _ b: [PlaceCandidate]) -> [PlaceCandidate] {
        let all = (a + b).enumerated()
            .sorted { ($0.element.source.order, $0.offset) < ($1.element.source.order, $1.offset) }
        var names = Set<String>()
        return Array(all.map(\.element).filter { names.insert(MapSearch.fold($0.name)).inserted }.prefix(limit))
    }

    /// 同じ頃に撮った写真（`source` が `.chosen` なら、本人が選んだ写真）の位置（`center`）の近くの場所。
    /// 並びは今までのチップと同じ（`UploadPlaceStatus.chips`）
    static func sameTime(center: Photo.Coords, nearSpots: [OfficialSpot], nearby: [NearbyPlace],
                         isTogether: Bool = false, source: PlaceCandidate.Source = .sameTime) -> [PlaceCandidate] {
        let close = nearSpots.first?.coords.map {
            TravelDistance.kilometers(from: center, to: $0) <= UploadPlaceStatus.closeSpotKm
        } ?? false
        let chips = UploadPlaceStatus.chips(nearSpots: nearSpots, nearby: nearby, recent: [], closeSpot: close, limit: limit)
        return chips.compactMap { chip in
            switch chip {
            case .spot(let spot): return PlaceCandidate(place: .spot(spot), source: source, isTogether: isTogether)
            case .nearby(let place): return PlaceCandidate(place: .nearby(place), source: source, isTogether: isTogether)
            case .recent: return nil
            }
        }
    }

    /// その日に居た所の候補。**1か所に1つ**。すぐ近くの観光スポット（`spot`）、無ければ Apple の地図のいちばん近い地点。名前が無ければ出さない
    static func sameDay(_ day: PhotoPlaceHints.DayPlace, spot: OfficialSpot?, nearby: [NearbyPlace]) -> PlaceCandidate? {
        let place = spot.map(PlaceCandidate.Place.spot)
            ?? PhotoPlaceHints.rank(nearby, from: day.coords, exact: day.exact, limit: 1).first.map(PlaceCandidate.Place.nearby)
        return place.map { PlaceCandidate(place: $0, source: .sameDay, photoId: day.photoId, isTogether: day.isTogether) }
    }

    /// その日の所が並ぶとき、同じ頃の写真の近くの所はここまで（時計のずれた写真で、違う所ばかりが前に並ばないように）
    static let sameTimeLimit = 2

    /// その日の所を足す。ほかの所が無ければ、今の並びのまま
    static func adding(day: [PlaceCandidate], to found: [PlaceCandidate]) -> [PlaceCandidate] {
        let names = Set(found.map { MapSearch.fold($0.name) })
        guard day.contains(where: { !names.contains(MapSearch.fold($0.name)) }) else { return found }
        let cut = Set(found.filter { $0.source == .sameTime }.dropFirst(sameTimeLimit).map(\.id))
        return merged(found.filter { !cut.contains($0.id) }, day)
    }

    /// カメラの時計のずれが分かったあとの並び。直した時刻で引いたその日の所（`day`）を、ずれた時刻で見つけた所より前に置く。
    /// 時刻に関わらない札（写真の字）は先頭のまま。前の札は、入る分だけ後ろに残す
    static func leading(day: [PlaceCandidate], in shown: [PlaceCandidate]) -> [PlaceCandidate] {
        guard !day.isEmpty else { return shown }
        let isTimeless: (PlaceCandidate) -> Bool = { $0.source.order < PlaceCandidate.Source.sameTime.order }
        var names = Set<String>()
        return Array((shown.filter(isTimeless) + day + shown.filter { !isTimeless($0) })
            .filter { names.insert(MapSearch.fold($0.name)).inserted }.prefix(limit))
    }

    /// もう出ている札（`shown`）の後ろに、新しく見つけた分を足す。**出ている札は動かさない**（押そうとした札が入れ替わらない）
    static func adding(_ found: [PlaceCandidate], after shown: [PlaceCandidate]) -> [PlaceCandidate] {
        func same(_ a: PlaceCandidate, _ b: PlaceCandidate) -> Bool { MapSearch.fold(a.name) == MapSearch.fold(b.name) }
        // その日の所と思っていた札が、字や同じ頃の写真でも見つかったら、その場で確かな方に替える
        let kept = shown.map { old in old.source == .sameDay ? found.first { same($0, old) && $0.source != .sameDay } ?? old : old }
        return Array((kept + found.filter { new in !kept.contains { same($0, new) } }).prefix(limit))
    }

    /// まだ答えが無いか（1つも無い、または、その日の所しか無い）。AI に見せてよいか、許可が広がったら探し直すかは、これで決める
    static func isUnanswered(_ found: [PlaceCandidate]) -> Bool { found.allSatisfy { $0.source == .sameDay } }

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
        func canReach(_ spot: OfficialSpot) -> Bool {
            guard let takenAt, let coords = spot.coords else { return true }
            return !PhotoPlaceHints.isOutOfReach(coords, at: takenAt, seen: around)
        }
        func isNear(_ spot: OfficialSpot) -> Bool {
            guard let coords = spot.coords else { return false }
            return around.contains { TravelDistance.kilometers(from: coords, to: $0.coords) <= dayKm }
        }
        let spots = spots.filter(canReach), known = Set(spots.map(\.spotId))
        let close = sameNames.filter { canReach($0) && isNear($0) }
        // 別々の答えが同じ所を指すことがある（同じ札を2枚並べない）
        let added = close.count == 1 ? close.filter { !known.contains($0.spotId) } : []
        return (spots.filter(isNear) + added + spots.filter { !isNear($0) }).prefix(limit)
            .map { PlaceCandidate(place: .spot($0), source: .ai) }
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
        let words = query.split { $0.isWhitespace || "、,，/／・".contains($0) || "（）()".contains($0) }.map(String.init)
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
        /// 探したときに読めた写真の広さ（`LibraryAccess.breadth`）
        var libraryBreadth = 0

        /// その日の所の名前を、時間の中で全部は引けなかった。ほかは調べ終えているので `isComplete` は変えない
        var missedDay = false

        /// 下書きの控えに残す広さ。その日の所を引き切れず、答えも無い写真は -1（許可の無い 0 より狭い）にして、次に開いたときに探し直す
        var breadthToKeep: Int { missedDay && PlaceCandidates.isUnanswered(found) ? -1 : libraryBreadth }

        /// 端末の中では最後まで調べて、答えが無かった（AI に見せてよい）
        var isEmptyHanded: Bool { isComplete && PlaceCandidates.isUnanswered(found) }
    }

    /// AI に見せた結果
    enum AIAnswer: Equatable, Sendable {
        /// 答えが来た（空は、当たる観光スポットが無かった）
        case found([PlaceCandidate])
        /// 頼めなかった（圏外、休み、許していない、撮影地を打った）。「無かった」ではない
        case notAsked
    }

    // MARK: 1枚選ぶ

    /// 本人が選んだ1枚を読んだ結果
    enum ChosenRead: Equatable, Sendable {
        case photo(PhotoPlaceHints.ChosenPhoto)
        /// 位置情報が無い
        case noPosition
        /// 読めない（iCloud から落とせない、時間切れ）
        case unreadable
    }

    /// 1枚選んだあとの具合。札が出たら消える
    enum Choice: Equatable, Sendable {
        case reading
        case noPosition
        /// 位置はあるが、近くに名前の分かる場所が無い
        case noPlace
        /// 圏外などで読めない
        case unreadable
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

    /// 札が何から見つかったか（一言の言い方）
    enum Origin: Equatable {
        /// 写真の字、または、いくつかの手がかり
        case photo
        /// iPhone の写真の位置だけ
        case library
        /// 一緒に選んだ写真の位置だけ
        case together
        /// 本人が選んだ写真の位置だけ
        case chosen
        /// AI が推した候補だけ。当たりは半分に届かないので、言い切らない
        case ai

        init(_ candidates: [PlaceCandidate]) {
            func all(_ matches: (PlaceCandidate) -> Bool) -> Bool { !candidates.isEmpty && candidates.allSatisfy(matches) }
            if all({ $0.source == .ai }) { self = .ai } else if all({ $0.source == .chosen }) { self = .chosen } else if all(\.isTogether) { self = .together
            } else if all({ $0.source == .sameTime || $0.source == .sameDay }) { self = .library } else { self = .photo }
        }
    }

    static func found(query: String, fromDraft: Bool = false, from origin: Origin = .photo) -> String {
        guard query.isEmpty else { return L("「\(query)」に合う候補です", "Matches for \u{201C}\(query)\u{201D}") }
        if origin == .ai {
            return fromDraft
                ? L("もしかして、ここですか？下書きの間に AI が選びました", "Could it be here? Picked by AI while in your drafts")
                : L("もしかして、ここですか？AI が写真から選びました", "Could it be here? Picked by AI from your photo")
        }
        if fromDraft {
            return L("下書きの間に見つけた候補です。合えば押してください",
                     "Found while this was in your drafts. Tap one if it\u{2019}s right.")
        }
        switch origin {
        case .library:
            return L("iPhone の写真から見つけた候補です。合えば押してください", "Places found from your iPhone photos. Tap one if it\u{2019}s right.")
        case .together:
            return L("一緒に選んだ写真から見つけた候補です。合えば押してください",
                     "Places found from the photos you picked together. Tap one if it\u{2019}s right.")
        case .chosen:
            return L("選んだ写真の近くの場所です。合えば押してください", "Places near the photo you picked. Tap one if it\u{2019}s right.")
        case .photo, .ai:
            return L("写真から見つけた候補です。合えば押してください", "Places found from your photo. Tap one if it\u{2019}s right.")
        }
    }
    /// 1枚選んだあと、札が出なかったときの一言（読んでいる間は nil）
    static func note(_ choice: PlaceCandidates.Choice) -> String? {
        switch choice {
        case .reading: return nil
        case .noPosition:
            return L("選んだ写真に位置情報がありませんでした。別の写真を選んでください",
                     "The photo you picked has no location. Please pick another one.")
        case .noPlace:
            return L("近くの場所が見つかりませんでした。撮影地を入れてください", "We couldn\u{2019}t find a place nearby. Please add the place.")
        case .unreadable:
            return L("近くの場所を読み込めませんでした。電波の良い所で、もう一度選んでください",
                     "Couldn\u{2019}t load nearby places. Please pick again where the signal is better.")
        }
    }
    /// 欄の下のボタン。まだ許可を聞いていない人は、押すと iOS の確認が出る
    static func findButton(_ access: StoryCameraRules.LibraryAccess) -> String {
        access == .notDetermined ? L("iPhone の写真から探す", "Search my iPhone photos")
            : L("同じ場所で撮った写真を選ぶ", "Pick a photo taken at the same place")
    }
    /// 札の列の最後
    static var chooseCard: String { L("写真から選ぶ", "From a photo") }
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
