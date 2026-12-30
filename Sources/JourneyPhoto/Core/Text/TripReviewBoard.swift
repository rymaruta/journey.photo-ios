import Foundation

/// 旅の下書きの見直しの画面の中身（どの写真を並べ、どれを選んでいるか・2026-12-22）。画面の外の純粋な値で、
/// 単体テストはここを確かめる。
///
/// **選びを目の前で跳ねさせない**のがここの役目:
/// - 場所の並びと、似た写真の読み取り（`SimilarShots.Reading`）がそろうまでは出さない。ただし `graceEnded`（短い間）を
///   過ぎたら、読み取りを待たずに今までの選びで出す
/// - 後から読み取りが届いたら、**利用者がまだ触っていないときに1度だけ**替える
/// - 触ったあと（押した・束を開いた・下へ送った）は、何が届いても替えない
struct TripReviewBoard: Equatable {

    typealias Stack = SimilarShots.Stack

    struct Section: Identifiable, Equatable {
        let place: TripAlbumDraft.Place
        let stacks: [Stack]
        var id: String { place.id }
    }

    /// 場所の分からない写真の組（`TripAlbumDraft.lostGroups`）。答えるまでは撮影地を付けない
    struct Lost: Identifiable, Equatable {
        let guess: UploadSpotTarget?
        let stacks: [Stack]
        var id: String { "lost:" + (guess?.spotId ?? "unknown") }
    }

    let trip: LibraryTrip
    /// 出す用意ができるまで空
    private(set) var sections: [Section] = []
    /// 位置の無い写真（`sections` には入れない）
    private(set) var lost: [Lost] = []
    /// 本人が答えた、場所の分からない写真の場所（組の id → 場所）
    private(set) var answers: [String: TripShotPlace] = [:]
    /// 写真の縦横比（切らずに並べる・読めなかった写真は無い）
    private(set) var ratios: [String: Double] = [:]
    private(set) var isReady = false
    /// 選んでいる写真（載せる写真）
    private(set) var selected: Set<String> = []
    /// はじめに選んだ枚数（「42枚から10枚を選びました」）。利用者が替えても動かさない
    private(set) var pickedCount = 0
    /// 上限を超えて足そうとした（次に押したら消す）
    private(set) var refused = false
    /// 利用者が触った
    private(set) var touched = false
    /// 利用者が写真を選び直した回数（画面は、これで前の一言を下ろす）。読めなかった写真を外した回（`drop`）は数えない
    /// ——選びの変化で下ろすと、「N枚は読み込めなかったので外しました」が出た直後に消えた
    private(set) var picks = 0

    private var places: [TripAlbumDraft.Place]?
    private var lostGroups: [TripAlbumDraft.LostGroup] = []
    private var reading: SimilarShots.Reading?
    private var readingSettled = false
    private var graceOver = false
    /// 利用者が上に置いた1枚と、外す前に選んでいた写真（束の id → 写真）。外して戻しても、選び直しにならない
    private var tops: [String: String] = [:]
    private var rested: [String: Set<String>] = [:]

    init(trip: LibraryTrip) {
        self.trip = trip
    }

    /// 並んでいる束の全部（場所ごと、場所の分からない写真の順）
    var stacks: [Stack] { sections.flatMap(\.stacks) + lost.flatMap(\.stacks) }
    var hasStacks: Bool { stacks.contains(where: \.isStack) }

    // MARK: - そろうのを待つ

    /// 場所の並びと、位置の無い写真の組（どちらも画面の処理の外で作って渡す・数千枚になる）
    mutating func placesArrived(_ places: [TripAlbumDraft.Place], lost: [TripAlbumDraft.LostGroup], ratios: [String: Double] = [:]) {
        guard self.places == nil else { return }
        self.places = places
        lostGroups = lost
        self.ratios = ratios
        showIfPossible()
    }

    /// 読み取りを待つ短い間が過ぎた
    mutating func graceEnded() {
        graceOver = true
        showIfPossible()
    }

    /// 似た写真の読み取りが済んだ（nil は読めなかった・間に合わなかった）。
    /// `canRearrange` が偽なら、もう出している並びは替えない（VoiceOver で読んでいる所が動かないように）
    mutating func readingArrived(_ reading: SimilarShots.Reading?, canRearrange: Bool = true) {
        guard !readingSettled else { return }
        readingSettled = true
        guard isReady else {
            self.reading = reading
            showIfPossible()
            return
        }
        guard canRearrange, !touched, let reading, !reading.groups.isEmpty else { return }
        self.reading = reading
        layOut()
    }

    private mutating func showIfPossible() {
        guard !isReady, places != nil, readingSettled || graceOver else { return }
        layOut()
        isReady = true
    }

    private mutating func layOut() {
        let preferred = Set(DevelopTrips.preferred(of: trip).map(\.id))
        func stacks(_ ids: [String]) -> [Stack] { SimilarShots.stacks(ids, reading: reading, preferred: preferred) }
        let places = places ?? []
        let unplaced = Set(lostGroups.flatMap(\.shotIds))
        sections = places.compactMap { place in
            let ids = place.shotIds.filter { !unplaced.contains($0) }
            guard !ids.isEmpty else { return nil }
            let kept = TripAlbumDraft.Place(slug: place.slug, name: place.name, shotIds: ids, spot: place.spot)
            return Section(place: kept, stacks: stacks(ids))
        }
        lost = lostGroups.map { Lost(guess: $0.guess, stacks: stacks($0.shotIds)) }
        selected = Self.picks(trip, stacks: self.stacks)
        pickedCount = selected.count
    }

    /// ホームの札に並べる写真（日時順）。見直しの画面を開いたときの選びと同じになるよう、同じ値を通す
    static func firstPicks(_ trip: LibraryTrip, spots: [OfficialSpot], reading: SimilarShots.Reading?) -> [String] {
        var board = TripReviewBoard(trip: trip)
        let places = TripAlbumDraft.places(trip, spots: spots)
        board.placesArrived(places, lost: TripAlbumDraft.lostGroups(trip, places: places))
        board.readingArrived(reading)
        return TripAlbumDraft.uploadOrder(trip, selected: board.selected)
    }

    /// はじめに選んでおく写真。**束から1枚ずつ**を、今までの均等の決まり（`DevelopTrips.frames`）にかける。
    /// 束が上限より多ければ、その決まりが日ごとにばらけるように間引く。
    /// 1枚しか残らないとき（ぜんぶが1つの束）だけ、残りの写真から同じ決まりで足し、一冊になる枚数（2枚）にそろえる
    static func picks(_ trip: LibraryTrip, stacks: [Stack]) -> Set<String> {
        guard stacks.contains(where: \.isStack) else { return TripAlbumDraft.initialSelection(trip) }
        func frames(_ keep: (LibraryShot) -> Bool, limit: Int) -> [String] {
            let part = LibraryTrips.keeping(trip, shots: trip.shots.filter(keep), postedCount: trip.postedCount)
            return DevelopTrips.frames(of: part, limit: limit)
        }
        let tops = Set(stacks.map(\.best))
        // 選んでよい写真は、束の上の1枚だけで決め直さない（束にして枚数が減っても、家の近くの写真へ広げない）
        let preferred = Set(DevelopTrips.preferred(of: trip).map(\.id))
        var picked = Set(frames({ tops.contains($0.id) && preferred.contains($0.id) },
                                limit: min(DevelopTrips.frameLimit, TripAlbumDraft.maxSelection)))
        for pool in [preferred, Set(trip.shots.map(\.id))] where picked.count < TripBook.minPhotos {
            picked.formUnion(frames({ [picked] in pool.contains($0.id) && !picked.contains($0.id) }, limit: TripBook.minPhotos - picked.count))
        }
        return picked
    }

    // MARK: - 触る

    /// 触った（押した・束を開いた・下へ送った）。ここから先は並びも選びも、こちらからは替えない
    /// 前に出した「上限です」の一言も下ろす
    mutating func touch() {
        touched = true
        refused = false
    }

    /// 写真1枚を載せる・外す
    mutating func toggle(_ id: String) {
        touch()
        picks += 1
        let result = TripAlbumDraft.toggle(id, in: selected)
        selected = result.selected
        refused = result.refused
    }

    /// 束を載せる・外す。外したあとに戻すと、外す前と同じ写真を選ぶ
    mutating func toggle(_ stack: Stack) {
        touch()
        picks += 1
        let on = selected.intersection(stack.ids)
        guard on.isEmpty else {
            tops[stack.id] = top(of: stack)
            rested[stack.id] = on
            selected.subtract(on)
            return
        }
        let before: [Set<String>] = [rested[stack.id] ?? [], [top(of: stack)]]
        for back in before where !back.isEmpty {
            guard selected.count + back.count <= TripAlbumDraft.maxSelection else { continue }
            selected.formUnion(back)
            return
        }
        refused = true
    }

    /// 「この写真にする」。束からはこの1枚だけを選び、上に置く。上限で足せなければ何も変えず false
    @discardableResult
    mutating func choose(_ id: String, in stack: Stack) -> Bool {
        touch()
        picks += 1
        let others = selected.subtracting(stack.ids)
        guard others.count < TripAlbumDraft.maxSelection else {
            refused = true
            return false
        }
        selected = others.union([id])
        tops[stack.id] = id
        return true
    }

    /// 場所の分からない写真の場所を答える（「ここにする」「ほかの場所」）。nil なら答えを外す
    mutating func answer(_ place: TripShotPlace?, for group: Lost) {
        touch()
        answers[group.id] = place
    }

    /// 読めなかった写真を外す（残りの写真はそのまま投稿できる）
    mutating func drop(_ ids: Set<String>) {
        touch()
        selected.subtract(ids)
    }

    // MARK: - 投稿に渡す

    /// 載せる写真の撮影地。**束の観光スポットをそのまま渡す**（地名を引き直さない）。
    ///
    /// - 束の場所は写真の位置から出したものなので、「地図に位置を載せる」がオフ（`attachesLocation` が偽）の人には付けない
    /// - 場所の分からない写真には、本人が答えた場所だけ。「たぶん」のままの写真には付けない
    func places(attachesLocation: Bool) -> [String: TripShotPlace] {
        var found: [String: TripShotPlace] = [:]
        if attachesLocation {
            for section in sections {
                guard let spot = section.place.spot else { continue }
                for id in section.place.shotIds where selected.contains(id) { found[id] = TripShotPlace(spot) }
            }
        }
        for group in lost {
            guard let place = answers[group.id] else { continue }
            for id in group.stacks.flatMap(\.ids) where selected.contains(id) { found[id] = place }
        }
        return found
    }

    /// 載せる写真のうち、撮った位置を付けずに送るもの: 家の近くで撮った写真（2026-12-29）。
    /// 観光スポットに当たった写真には、その名前と観光スポットの位置だけが付く（家から歩ける観光スポットの束に、自宅の位置を入れない）
    var withoutLocation: Set<String> { selected.intersection(trip.nearHomeIds) }

    /// 載せる写真のうち、家の近くなので撮影地が付かないものがある（下の帯で断る）
    var hidesTowns: Bool { !unnamed.isDisjoint(with: trip.nearHomeIds) }

    /// 載せる写真のうち、撮った町の名前が付くもの（下の帯で断る）
    var namesTowns: Bool { !unnamed.subtracting(trip.nearHomeIds).isEmpty }

    /// 載せる写真のうち、位置はあって観光スポットに当たらないもの
    private var unnamed: Set<String> {
        Set(sections.filter { $0.place.spot == nil }.flatMap(\.place.shotIds)).intersection(selected)
    }

    /// 載せる写真のうち、場所の束から撮影地を付けるもの（オフの人への一言を出すか）
    var picksNamedPlaces: Bool {
        sections.contains { $0.place.spot != nil && $0.stacks.flatMap(\.ids).contains(where: selected.contains) }
    }

    /// 選ぶだけの見直し（グループの「選んで足す」）の下の一言。家の近くで撮った写真に撮影地が付かないことは、ここでしか言えない
    func pickNote(attachesLocation: Bool) -> String {
        if !refused, attachesLocation, hidesTowns { return TripAlbumDraft.nearHomeNote }
        return TripAlbumDraft.footer(selected: selected.count, refused: refused, hasStacks: hasStacks)
    }

    // MARK: - 見る

    /// 束の上に見せる1枚。選んでいる写真を先に出す（上に見えている写真と、載る写真が食い違わない）
    func top(of stack: Stack) -> String {
        let usual = tops[stack.id] ?? stack.best
        if selected.contains(usual) { return usual }
        return stack.ids.first(where: selected.contains) ?? usual
    }

    /// 束から選んでいる枚数
    func count(in stack: Stack) -> Int {
        stack.ids.filter(selected.contains).count
    }
}
