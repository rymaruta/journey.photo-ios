import SwiftUI

/// 観光スポットの画面に渡す、索引と公開写真（呼ぶ画面の今の値）
struct SpotPageInput: Equatable {
    var spots: [OfficialSpot]
    var photos: [Photo]
    /// `photos` が公開写真の全部か（`SpotScreen.photosKnown`）
    var photosKnown: Bool

    /// 渡せる物が無い入口。開いた画面が自分で索引を読む
    static let none = SpotPageInput(spots: [], photos: [], photosKnown: false)
}

/// 観光スポットの一覧と頁から開く先（箱に入れて積む・`PageBox`）
enum SpotDestination: BoxedPage {
    /// 押した行の観光スポット
    case spot(SpotPageTarget)
    /// 「地図で見る」（押したときの一覧の写し）
    case map(SpotListMap)
    /// 県や国の一覧。`countsView` は県を開いた回数に数えるか（`PlaceSpotListView.countsView`）
    case list(SpotListKind, countsView: Bool = true)
    /// 47都道府県
    case prefectures
    /// 海外の国と地域
    case countries
    /// 全国の一覧
    case index

    func page(_ input: SpotPageInput) -> some View {
        switch self {
        case .spot(let target):
            SpotPage(spot: target.spot, spots: input.spots, photos: input.photos, photosKnown: input.photosKnown)
        case .map(let map):
            SpotListMapView(list: map, source: input.spots, photos: input.photos, photosKnown: input.photosKnown)
        case .list(let kind, let countsView):
            PlaceSpotListView(kind: kind, spots: input.spots, photos: input.photos, photosKnown: input.photosKnown,
                              countsView: countsView)
        case .prefectures:
            PrefectureGridView(spots: input.spots, photos: input.photos, photosKnown: input.photosKnown)
        case .countries:
            CountryGridView(spots: input.spots, photos: input.photos, photosKnown: input.photosKnown)
        case .index:
            OfficialSpotIndexView(spots: input.spots, photos: input.photos, photosKnown: input.photosKnown)
        }
    }
}
