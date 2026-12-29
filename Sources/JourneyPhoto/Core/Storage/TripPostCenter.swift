import Foundation
import Combine
import SwiftUI

/// 旅の投稿の「そのあと」（2026-12-28）。見直しの画面で「N枚を投稿」を押したら、**上げ終わりを待たずに**旅の一冊の画面を開き、
/// 上げている間は端末の写真で出しておく。上がり終えたら、同じ画面が本物の一冊（`TripBookView`）に替わる。
/// 画面を閉じていた人には、知らせ「投稿しました　見る」から一冊を開く。
///
/// 送るのは今までどおり `PostUploadCenter`（ここは送らない）。一冊は、上がった写真と、前に同じ束で載せた自分の写真から作る
@MainActor
final class TripPostCenter: ObservableObject {

    static let shared = TripPostCenter()

    /// できた一冊
    struct Finished: Equatable {
        let book: TripBook.Trip
        /// 新しい県に色がついたら1行
        let arrival: NewPrefecture?
    }

    /// 編集した写真の、編集後の絵（投稿の画面の帯に出ていた小さい絵をそのまま使う・新しく描かない）
    struct EditedShot {
        /// まだ描き終えていなければ nil（編集前の絵は出さない）
        var image: Image?
        var ratio: Double?

        static func ratio(of size: CGSize) -> Double? {
            size.width > 0 && size.height > 0 ? Double(size.width / size.height) : nil
        }
    }

    /// 開いている投稿（`TripPostedPresenter` が画面いっぱいに出す）
    @Published var presented: TripPostPlan? {
        didSet { dropEdited() }
    }
    /// 送っている間の一冊に、端末の原本の代わりに出す絵（投稿の印 → 端末の写真の id → 絵）。編集した写真の分だけ
    @Published private(set) var edited: [UUID: [String: EditedShot]] = [:]
    /// 送り終えた投稿の一冊（投稿の印 → 一冊）。一冊にならなかった投稿は入らない
    @Published private(set) var finished: [UUID: Finished] = [:]
    /// 送り終えた投稿（一冊にならなかったものも）
    @Published private(set) var done: Set<UUID> = []

    /// 見直しの画面が閉じきったら開く投稿
    private var waiting: TripPostPlan?
    /// 送り終えるまでに上がった写真（投稿の印 → 写真・`add`）
    private var posted: [UUID: [Photo]] = [:]
    /// ほかの画面が出ている間に押された「見る」の回数。`TripPostedPresenter` が、出ている画面を閉じてから開く
    @Published private(set) var openRequests = 0
    private var requested: TripPostPlan?
    /// 持っている投稿の持ち主
    private var owner: String?

    /// 自分の写真を読む口と、観光スポットの索引を読む口（アプリが起動のときに渡す）
    var readMine: @Sendable () async -> [Photo]? = { nil }
    var readSpots: @Sendable () async -> [OfficialSpot]? = { nil }
    /// 本人が行った県マップで押した県
    var markedPrefectures: (String?) -> Set<String> = { Set(VisitedPrefectureStore().load(for: $0).visits.keys) }
    var names = TripBookNames()
    /// 自分の写真と索引を待つ上限（秒）。知らせと一冊を長く待たせない
    static let waitSeconds: Double = 4

    init() {}

    /// 送り始めた（`PostUploadCenter.start`）。名前を先に覚える（上がった写真がマイページに並んだ瞬間から、付けた名前で出す）
    ///
    /// `edited`: 編集した写真の、編集後の絵（`UploadViewModel.editedTripShots`）
    func started(_ plan: TripPostPlan, ownerId: String?, edited shots: [String: EditedShot] = [:]) {
        userChanged(to: ownerId)
        owner = ownerId
        edited[plan.id] = shots.isEmpty ? nil : shots
        if !TodayDraft.isToday(plan.trip) {
            names.set(plan.name, groupId: plan.groupId, for: ownerId)
            names.keepWord(plan.word, groupId: plan.groupId, for: ownerId)
        }
        if plan.opensBook { waiting = plan }
    }

    /// 送り始めたときに描き終えていなかった、編集後の絵が届いた。もう放した投稿には入れない
    func editedArrived(_ shots: [String: EditedShot], for plan: TripPostPlan) {
        guard var kept = edited[plan.id] else { return }
        for (id, shot) in shots where shot.image != nil { kept[id] = shot }
        edited[plan.id] = kept
    }

    /// 投稿の画面で直すために引き取られた（次に送るときに、また渡される）
    func takenForEditing(_ plan: TripPostPlan) {
        if edited[plan.id] != nil { edited[plan.id] = nil }
    }

    /// 送り終えた投稿の絵を放す。一冊にならず、まだその画面が出ている間だけ持つ（編集前の絵に戻さない）
    private func dropEdited() {
        let gone = edited.keys.filter { done.contains($0) && (finished[$0] != nil || presented?.id != $0) }
        for id in gone { edited[id] = nil }
    }

    /// ほかの画面が出ていないか（試験は差し替える）
    var isFree: () -> Bool = { !ModalProbe.isPresenting() }

    /// 見直しの画面（か投稿の画面）が閉じきった。送り始めた旅があれば、その一冊を開く。
    /// ほかの画面が残っていれば（メニューのシートの中の旅行プランから来た）重ねて出せないので開かない。終わったら知らせが出る
    func openWaiting() {
        guard let plan = waiting else { return }
        waiting = nil
        if isFree() {
            presented = plan
            return
        }
        // 閉じた直後は、まだ閉じきっていないと答えることがある。少しだけ待って確かめ直す
        Task { @MainActor [weak self] in
            for _ in 0..<5 {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self, self.owner != nil, self.presented == nil else { return }
                if self.isFree() {
                    self.presented = plan
                    return
                }
            }
        }
    }

    /// 1回の送信で上がった写真を貯める（一部だけ上がった回も）。「もう一度」のたびに係の控えは空から始まるので、
    /// 最後の回の分だけで一冊を作ると、先に上がった写真が欠け、新しい県の1行も出なかった（2026-12-29）
    func add(_ photos: [Photo], to plan: TripPostPlan) {
        let had = Set((posted[plan.id] ?? []).map(\.id))
        posted[plan.id, default: []] += photos.filter { !had.contains($0.id) }
    }

    /// 上がり終えた。`add` で貯めた写真から一冊を作り、開いている画面があれば差し替える。
    /// - Returns: 一冊ができたか（できていれば、知らせに「見る」を付ける）
    func finish(_ plan: TripPostPlan, ownerId: String?) async -> Bool {
        let saved = posted.removeValue(forKey: plan.id) ?? []
        async let mineRead = AsyncTimeout.firstWithin(seconds: Self.waitSeconds) { [readMine] in await readMine() }
        async let spotsRead = AsyncTimeout.firstWithin(seconds: Self.waitSeconds) { [readSpots] in await readSpots() }
        let (mine, spots) = await (mineRead, spotsRead)
        let marked = markedPrefectures(ownerId)
        let labels = names.labels(for: ownerId)
        let groupId = plan.groupId
        let made = await OffMain.run { () -> Finished? in
            let ids = Set(saved.map(\.id))
            let together = (saved + (mine ?? []).filter { !ids.contains($0.id) }).filter { $0.groupId == groupId }
            guard let book = TripBook.groupTrips(from: together, labels: { _ in labels }).first else { return nil }
            // 自分の写真か観光スポットの索引が読めなかった回は、県のことを言わない（索引が無いと、観光スポットや位置から県を
            // 引けず、もう色のついている県を新しいと言ったり、実際より少ない数を出したりする）
            guard let mine, let spots else { return Finished(book: book, arrival: nil) }
            return Finished(book: book, arrival: NewPrefecture.make(posted: saved, mine: mine, marked: marked,
                                                                    resolver: PrefectureResolver(spots: spots)))
        }
        if let made { finished[plan.id] = made }
        done.insert(plan.id)
        dropEdited()
        return made != nil
    }

    /// この投稿の画面が出ているか（出ていれば知らせは要らない・画面が一冊に替わる）
    func isShowing(_ plan: TripPostPlan) -> Bool { presented?.id == plan.id }

    /// 知らせの「見る」。メニューやお知らせのシートが出ていれば、それを閉じてから開く（一冊はその下の画面が出すので、
    /// そのまま入れると、押しても何も起きず、シートを閉じたあとに突然開いた）
    func open(_ plan: TripPostPlan) {
        guard !isFree() else {
            presented = plan
            return
        }
        requested = plan
        openRequests += 1
    }

    /// 開くのを待っている一冊を受け取る
    func takeRequested() -> TripPostPlan? {
        defer { requested = nil }
        return requested
    }

    /// 人が替わった（ログアウトを含む）: 前の人の一冊は閉じる
    func userChanged(to userId: String?) {
        guard owner != userId else { return }
        owner = nil
        presented = nil
        waiting = nil
        requested = nil
        posted = [:]
        edited = [:]
        finished = [:]
        done = []
    }
}
