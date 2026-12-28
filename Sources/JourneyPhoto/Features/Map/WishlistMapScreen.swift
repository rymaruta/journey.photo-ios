import SwiftUI

/// メニューの「行きたい場所」から開く、行きたい場所の地図（板「journey.photo 最高の案」18g・2026-12-21）。
///
/// 中身はマップの札のシートの「地図で見る」と同じ画面（`SavedSpotsMapView`・ピンを選んで旅行プランを作る）。
/// メニューは地図の写真を持たないので、ここで観光スポットの索引と公開の写真を読んでから並べる（どちらもサービスが控えを持つ）。
/// 読んでいる間は骨組み。観光スポットを読めなければそう言い、「もう一度」を出す（札 #1108）。ブロック・通報した人の写真は先に落とす（マイページの行きたい場所と同じ順）
struct WishlistMapScreen: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore

    @State private var spotIndex = WishSpotIndex()
    /// 公開の写真（読み終えるまで nil。読めなければ空で `photosKnown` が false）
    @State private var photos: [Photo]?
    @State private var photosKnown = false
    /// 開いたとき（と戻ったとき）の行きたい場所の写し。積んだ先で外しても、見ている地図から消さない
    @State private var keys: Set<String> = []
    /// 読んだ回数（並べ直す合図）と、「もう一度」を押した回数
    @State private var round = 0
    @State private var attempt = 0
    @State private var isLoadingPhotos = false
    @State private var shown: Shown?

    /// 並べる行と、作ったときの読み具合
    struct Shown {
        let split: SavedSpotsMap.Split
        let phase: WishSpotIndex.Phase
        /// 作ったときに写真を読めていたか、行きたい場所がいくつあったか
        let photosKnown: Bool
        let keyCount: Int

        /// 一覧の様子（マイページの行きたい場所と同じ決まり）
        var state: ProfileSections.WishlistState {
            ProfileSections.wishlist(wantedCount: split.count, savedIdCount: keyCount, loaded: true,
                                     sourceFailed: !photosKnown, spots: phase)
        }
    }

    private struct BuildKey: Equatable {
        let round: Int
        let spotPhase: WishSpotIndex.Phase
        let spotCount: Int
    }

    var body: some View {
        content
            .viewTypeBoundary()
            .task(id: attempt) { await load() }
            .task(id: BuildKey(round: round, spotPhase: spotIndex.phase, spotCount: spotIndex.spots.count)) { await build() }
    }

    @ViewBuilder
    private var content: some View {
        if let shown, shown.state == .list || shown.state == .empty {
            SavedSpotsMapView(split: shown.split, officialSpots: spotIndex.spots, photos: photos ?? [], photosKnown: photosKnown,
                              spotBand: WishSpotIndexBand(phase: shown.phase, hasSpots: !spotIndex.spots.isEmpty) { attempt += 1 })
        } else {
            Group {
                if let shown, shown.state == .couldNotLoad {
                    WishPlacesError(phase: shown.phase, isLoadingPhotos: isLoadingPhotos) { attempt += 1 }
                } else {
                    JPLoadingState(kind: .rows)
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.l)
            .frame(maxHeight: .infinity, alignment: .top)
            .webScreen()
            .navigationTitle(L("行きたい場所", "Want to go"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// 索引と写真を並行に読む
    private func load() async {
        keys = wishlist.spotIds
        async let gallery: Void = loadPhotos()
        let service = environment.spots
        await WishSpotIndex.load(keys: keys, from: spotIndex,
                                 read: { try await service.readIndex(waitsForLatest: $0) },
                                 apply: { spotIndex.apply($0) })
        await gallery
    }

    private func loadPhotos() async {
        isLoadingPhotos = true
        defer { isLoadingPhotos = false }
        let fetched = try? await environment.gallery.fetchPhotos()
        guard !Task.isCancelled else { return }
        // 読み直しに失敗しても、出している写真は残す
        if fetched != nil || photos == nil { photos = hidden.snapshot.visible(fetched ?? []) }
        photosKnown = photosKnown || fetched != nil
        round += 1
    }

    /// 並べる行を作る（写真をなめるのでメインの外で）。写真と索引の両方の答えが出るまでは骨組み
    private func build() async {
        guard let photos else { return }
        let keys = keys, index = spotIndex, known = photosKnown
        let made = await OffMain.run {
            let listing = index.listing(keys: keys)
            return Shown(split: SavedSpotsMap.split(places: ProfileSections.wantedPlaces(keys: keys, pool: photos),
                                                    officialRows: listing.rows),
                         phase: listing.phase, photosKnown: known, keyCount: keys.count)
        }
        guard !Task.isCancelled, made.phase != .firstRead else { return }
        shown = made
    }
}
