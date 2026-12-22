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

    let trip: LibraryTrip
    /// 出す用意ができるまで空
    private(set) var sections: [Section] = []
    private(set) var isReady = false
    /// 選んでいる写真（載せる写真）
    private(set) var selected: Set<String> = []
    /// はじめに選んだ枚数（「42枚から10枚を選びました」）。利用者が替えても動かさない
    private(set) var pickedCount = 0
    /// 上限を超えて足そうとした（次に押したら消す）
    private(set) var refused = false
    /// 利用者が触った
    private(set) var touched = false

    private var places: [TripAlbumDraft.Place]?
    private var reading: SimilarShots.Reading?
    private var readingSettled = false
    private var graceOver = false
    /// 利用者が上に置いた1枚と、外す前に選んでいた写真（束の id → 写真）。外して戻しても、選び直しにならない
    private var tops: [String: String] = [:]
    private var rested: [String: Set<String>] = [:]

    init(trip: LibraryTrip) {
        self.trip = trip
    }

    var hasStacks: Bool { sections.contains { $0.stacks.contains(where: \.isStack) } }

    // MARK: - そろうのを待つ

    mutating func placesArrived(_ places: [TripAlbumDraft.Place]) {
        guard self.places == nil else { return }
        self.places = places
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
        let preferred = Set((TodayDraft.isToday(trip) ? TodayDraft.preferred(of: trip) : trip.locatedShots).map(\.id))
        sections = (places ?? []).map { place in
            Section(place: place, stacks: SimilarShots.stacks(place.shotIds, reading: reading, preferred: preferred))
        }
        selected = Self.picks(trip, stacks: sections.flatMap(\.stacks))
        pickedCount = selected.count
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
        var picked = Set(frames({ tops.contains($0.id) }, limit: min(DevelopTrips.frameLimit, TripAlbumDraft.maxSelection)))
        if picked.count < TripBook.minPhotos {
            picked.formUnion(frames({ [picked] in !picked.contains($0.id) }, limit: TripBook.minPhotos - picked.count))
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
        let result = TripAlbumDraft.toggle(id, in: selected)
        selected = result.selected
        refused = result.refused
    }

    /// 束を載せる・外す。外したあとに戻すと、外す前と同じ写真を選ぶ
    mutating func toggle(_ stack: Stack) {
        touch()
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
        let others = selected.subtracting(stack.ids)
        guard others.count < TripAlbumDraft.maxSelection else {
            refused = true
            return false
        }
        selected = others.union([id])
        tops[stack.id] = id
        return true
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
