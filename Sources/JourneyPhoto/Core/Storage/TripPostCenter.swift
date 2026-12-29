import Foundation
import Combine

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

    /// 開いている投稿（`TripPostedPresenter` が画面いっぱいに出す）
    @Published var presented: TripPostPlan?
    /// 送り終えた投稿の一冊（投稿の印 → 一冊）。一冊にならなかった投稿は入らない
    @Published private(set) var finished: [UUID: Finished] = [:]
    /// 送り終えた投稿（一冊にならなかったものも）
    @Published private(set) var done: Set<UUID> = []

    /// 見直しの画面が閉じきったら開く投稿
    private var waiting: TripPostPlan?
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
    func started(_ plan: TripPostPlan, ownerId: String?) {
        userChanged(to: ownerId)
        owner = ownerId
        if !TodayDraft.isToday(plan.trip) { names.set(plan.name, groupId: plan.groupId, for: ownerId) }
        if plan.opensBook { waiting = plan }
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

    /// 上がり終えた。一冊を作り、開いている画面があれば差し替える。
    /// - Returns: 一冊ができたか（できていれば、知らせに「見る」を付ける）
    func finish(_ plan: TripPostPlan, saved: [Photo], ownerId: String?) async -> Bool {
        async let mineRead = AsyncTimeout.firstWithin(seconds: Self.waitSeconds) { [readMine] in await readMine() }
        async let spotsRead = AsyncTimeout.firstWithin(seconds: Self.waitSeconds) { [readSpots] in await readSpots() }
        let (mine, spots) = await (mineRead, spotsRead)
        let marked = markedPrefectures(ownerId)
        let names = names.all(for: ownerId)
        let groupId = plan.groupId
        let made = await OffMain.run { () -> Finished? in
            let ids = Set(saved.map(\.id))
            let together = (saved + (mine ?? []).filter { !ids.contains($0.id) }).filter { $0.groupId == groupId }
            guard let book = TripBook.groupTrips(from: together, names: { _ in names }).first else { return nil }
            // 自分の写真が読めなかった回は、県の数を言わない（実際より少ない数を出さない）
            let arrival = mine.flatMap { mine in
                NewPrefecture.make(posted: saved, mine: mine, marked: marked, resolver: PrefectureResolver(spots: spots ?? []))
            }
            return Finished(book: book, arrival: arrival)
        }
        if let made { finished[plan.id] = made }
        done.insert(plan.id)
        return made != nil
    }

    /// この投稿の画面が出ているか（出ていれば知らせは要らない・画面が一冊に替わる）
    func isShowing(_ plan: TripPostPlan) -> Bool { presented?.id == plan.id }

    /// 知らせの「見る」
    func open(_ plan: TripPostPlan) { presented = plan }

    /// 人が替わった（ログアウトを含む）: 前の人の一冊は閉じる
    func userChanged(to userId: String?) {
        guard owner != userId else { return }
        owner = nil
        presented = nil
        waiting = nil
        finished = [:]
        done = []
    }
}
