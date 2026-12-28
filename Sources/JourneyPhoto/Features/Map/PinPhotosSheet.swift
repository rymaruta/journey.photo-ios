import SwiftUI

/// 地図の写真のピンと、季節の前線の1か所から開く写真の一覧。
/// 2026-12-27 判断（札 #1099）: 系統の List（灰の区切り、44 の小さな写真と題）をやめ、「近くの写真」と同じ黒い地、
/// 見出しの行にそろえた。
/// 2026-12-28: 3列の正方形をやめ、ほかの一覧と同じ組み（写真を切らずに大きく・`PhotoGrid`）に。枚数は見出しの右
struct PinPhotosSheet: View {
    let pin: MapPin

    /// 見出し（場所の名前。撮影地の文字列を持たないピンは、仮の語を場所の名前として出さない）
    nonisolated static func title(_ pin: MapPin) -> String {
        pin.hasPlaceName ? LocationMatch.display(pin.title) : L("場所の名前なし", "No place name")
    }

    var body: some View {
        NavigationStack {
            visiblePhotos
        }
        .sheetToasts(tabMoves: false)
    }

    /// シートの中の詳細でブロックして戻ったら、ここでも落とす（`VisiblePhotos`）
    var visiblePhotos: VisiblePhotos<some View> {
        VisiblePhotos(photos: pin.photos) { photos in
            ScrollView {
                if photos.isEmpty {
                    EmptyState(title: LikedPhotos.nothingShownMessage,
                               message: L("写真は、削除されたか、見られなくなっています。",
                                          "The photos were removed or are no longer available."))
                } else {
                    PhotoGrid(photos: photos) { photo in
                        PhotoDetailView(photo: photo, context: photos)
                    }
                    .padding(.top, JPSpace.xxs)
                    .padding(.bottom, JPSpace.xl)
                }
            }
            .webScreen()
            .jpSheetHeader(Self.title(pin), closeIdentifier: "map.pinPhotos.close") {
                if !photos.isEmpty {
                    Text(L("写真\(photos.count)枚", PhotoMapViewModel.photoCountLabel(photos.count)))
                        .font(JPFont.meta)
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }
}
