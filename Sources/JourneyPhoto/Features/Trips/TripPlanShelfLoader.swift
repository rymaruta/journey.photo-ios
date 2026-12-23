import SwiftUI

/// マイページの棚に、これからの旅行プランを**あとから**渡す（2026-12-23・`TripPlanShelf`）。
///
/// - 棚（`content`）はすぐ出す。旅行プランは控え（`TripPlanMemory`）にあればすぐ、無ければ読めてから白い本を足す
/// - 場所の名前と県を引き終えてから出す（題のまま出して、あとで県名に替えない）
/// - 圏外と、読めなかったときは、控えか、端末に保存した旅（電波なしで使う旅）の分だけ
/// - **マイページの自分の棚だけで使う。** 人のページの棚（`ProfileTripsScreen`）は通さない
struct TripPlanShelfLoader<Content: View>: View {

    /// 自分の写真（旅の途中の背の写真）
    let photos: [Photo]
    @ViewBuilder let content: (TripPlanShelf.Shown) -> Content

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var offline: OfflineTripStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var hidden: ModerationStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var memory = TripPlanMemory.shared
    @ObservedObject private var changes = TripPlanChanges.shared
    /// 消した（元に戻すを待っている）プランは棚にも出さない
    @ObservedObject private var removal = TripPlanRemovalQueue.shared
    /// 端末の暦の今日。日をまたいだら帯を替える
    @State private var today = TripPlanText.ymd(pickedIn: .current, Date())
    /// 一覧を読み終えたか（失敗も含む）
    @State private var settled = false

    /// 読み直すきっかけ
    struct ReadKey: Equatable {
        let userId: String?
        let revision: Int
        let isOffline: Bool
    }

    /// 白い本を作り直すきっかけ
    struct MakeKey: Equatable {
        let userId: String?
        let plans: [TripPlan]?
        /// 端末に保存した旅（一覧が読めないときだけ使う。読めていれば空）
        let saved: [OfflineTripManifest]
        let removed: Set<String>
        let photos: [Photo]
        let today: String
        let isOffline: Bool
    }

    private var makeKey: MakeKey {
        MakeKey(userId: auth.userId, plans: memory.plans, saved: memory.plans == nil && settled ? offline.saved : [],
                removed: removal.removedIds, photos: photos, today: today, isOffline: connectivity.isOffline)
    }

    var body: some View {
        content(memory.shown)
            .task(id: ReadKey(userId: auth.userId, revision: changes.revision, isOffline: connectivity.isOffline)) { await read() }
            .task(id: makeKey) { await make(makeKey) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshDay() }
            }
    }

    private func refreshDay() {
        let now = TripPlanText.ymd(pickedIn: .current, Date())
        if now != today { today = now }
    }

    /// 一覧を読む。控えが新しければ読まない（ほかの画面で書き換えたときは必ず読む）
    private func read() async {
        refreshDay()
        memory.use(auth.userId)
        guard auth.userId != nil else { return }
        if !connectivity.isOffline, !memory.isFresh(revision: changes.revision) {
            let ticket = memory.ticket(revision: changes.revision)
            let list = try? await environment.trips.list()
            if let list { memory.adopt(list, ticket: ticket) }
            guard !Task.isCancelled else { return }
        }
        settled = true
    }

    private func make(_ key: MakeKey) async {
        guard key.userId != nil else { return }
        guard let drafts = await drafts(key) else { return }
        let photos = key.photos, today = key.today
        let plans = await OffMain.run { TripPlanShelf.plans(drafts, photos: photos, today: today) }
        guard !Task.isCancelled else { return }
        let next = TripPlanShelf.Shown(plans: plans, isKnown: key.plans != nil)
        guard next != memory.shown else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { memory.shown = next }
    }

    /// 名前と県を引いたプラン。まだ何も読めていなければ nil（今の棚のまま）
    private func drafts(_ key: MakeKey) async -> [TripPlanShelf.Draft]? {
        guard let all = key.plans else {
            guard settled else { return nil }
            return key.saved.filter { !key.removed.contains($0.planId) }.map(TripPlanShelf.draft)
        }
        let shown = all.filter {
            TripPlanShelf.isMine($0, userId: key.userId) && !key.removed.contains($0.planId)
                && TripPlanShelf.band(start: $0.startDate, end: $0.endDate, today: key.today) != nil
        }
        guard !shown.isEmpty else { return [] }
        let items = shown.flatMap { $0.days.flatMap(\.items) }
        var index: [OfficialSpot] = []
        var feed: [Photo] = []
        // 観光スポットの名前と県は台帳の索引、撮影地の名前は公開の写真から（日程の画面と同じ・どちらもサービスが控えを持つ）
        if items.contains(where: { if case .spot = $0 { return true } else { return false } }) {
            index = (try? await environment.spots.fetchIndex()) ?? []
        }
        if items.contains(where: { if case .location = $0 { return true } else { return false } }) {
            feed = (try? await environment.gallery.fetchPhotos()) ?? []
        }
        guard !Task.isCancelled else { return nil }
        let rows = index, photos = feed, snapshot = hidden.snapshot
        return await OffMain.run {
            let lookup = TripPlanText.SpotLookup(rows)
            let places = photos.isEmpty ? [] : DerivedSpot.allMergedBySlug(in: snapshot.visible(photos))
            return shown.map { TripPlanShelf.draft($0, lookup: lookup, places: places, resolver: TripBookshelf.spineResolver) }
        }
    }
}
