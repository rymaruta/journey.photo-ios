import SwiftUI

/// 行きたい場所を開いた先のページ（観光スポットか撮影地）。
/// 行きたい場所の地図（`SavedSpotsMapView`）と、マップの札のシート（`MapWishlistSheet`）で同じものを使う
struct SavedSpotDestination: View {
    /// 開いた行の写し。開いている間に「行きたい」を外しても、見ているページは閉じない
    let item: SavedSpotsMap.Item?
    let officialSpots: [OfficialSpot]
    let photos: [Photo]
    /// 写真の一覧が読めているか（`OfficialSpotView.photosKnown`）
    let photosKnown: Bool

    var body: some View {
        switch item?.target {
        case .place(let place):
            SpotDetailView(spot: place, photos: photos)
        case .official(let row):
            if let spot = row.spot {
                OfficialSpotView(spot: spot, spots: officialSpots, photos: photos, photosKnown: photosKnown)
            } else {
                EmptyState(icon: nil, message: L("この観光スポットは開けません", "This spot can't be opened"))
            }
        case nil:
            EmptyState(icon: nil, message: L("この撮影地は開けません", "This place can't be opened"))
        }
    }
}
