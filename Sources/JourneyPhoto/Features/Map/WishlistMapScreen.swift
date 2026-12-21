import SwiftUI

/// メニューの「行きたい場所」から開く、行きたい場所の地図（板「journey.photo 最高の案」18g・2026-12-21）。
///
/// 中身はマップの札のシートの「地図で見る」と同じ画面（`SavedSpotsMapView`・ピンを選んで旅行プランを作る）。
/// メニューは地図の写真を持たないので、ここで観光スポットの索引と公開の写真を読んでから並べる（どちらもサービスが控えを持つ）。
/// 読んでいる間は骨組み。ブロック・通報した人の写真は先に落とす（マイページの行きたい場所と同じ順）
struct WishlistMapScreen: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore

    @State private var loaded: Loaded?

    private struct Loaded {
        let split: SavedSpotsMap.Split
        let index: [OfficialSpot]
        let photos: [Photo]
        let photosKnown: Bool
    }

    var body: some View {
        Group {
            if let loaded {
                SavedSpotsMapView(split: loaded.split, officialSpots: loaded.index, photos: loaded.photos,
                                  photosKnown: loaded.photosKnown)
            } else {
                JPLoadingState(kind: .rows)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.l)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .webScreen()
                    .navigationTitle(L("行きたい場所", "Want to go"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task { await load() }
    }

    private func load() async {
        let index = (try? await environment.spots.fetchIndex()) ?? []
        let fetched = try? await environment.gallery.fetchPhotos()
        guard !Task.isCancelled else { return }
        let photos = hidden.snapshot.visible(fetched ?? [])
        let keys = wishlist.spotIds
        let split = await OffMain.run {
            SavedSpotsMap.split(places: ProfileSections.wantedPlaces(keys: keys, pool: photos),
                                officialRows: OfficialWishlist.rows(keys: keys, index: index))
        }
        guard !Task.isCancelled else { return }
        loaded = Loaded(split: split, index: index, photos: photos, photosKnown: fetched != nil)
    }
}
