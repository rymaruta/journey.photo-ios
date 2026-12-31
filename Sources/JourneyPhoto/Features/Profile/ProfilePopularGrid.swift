import SwiftUI

/// 札「人気」の格子（`ProfilePopular`）。マイページと人のページで同じ部品。写真に数も印も重ねない
struct ProfilePopularGrid: View {

    let photos: [Photo]
    let isMine: Bool
    /// 押した写真の詳細（積むのは画面の側）
    @Binding var opened: PageBox<ZoomedPhotoPage>?

    var body: some View {
        LazyVGrid(columns: ProfileV2.gridItems, spacing: ProfileV2.gridSpacing) {
            ForEach(photos) { photo in
                PhotoZoomButton(photo: photo) { space in
                    // 大きく見るときの左右の送りも、この格子の順
                    ZoomedPhotoPage(photo: photo, fromPublicFeed: !isMine, context: photos, space: space)
                        .open(in: $opened)
                } label: {
                    PhotoFrame(photo: photo, aspect: ProfileV2.gridAspect, corner: 0)
                        .background(WebTheme.card)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PhotoSpoken.label(photo, showsAuthor: !isMine))
                .accessibilityIdentifier("profile.popular.photo")
            }
        }
        .photoZoomScope(photos)
    }
}
