import SwiftUI

/// 写真の詳細の下の段に並べる、写真の格子（4列・すき間 2・外の角 `JPRadius.field`）。
/// 「この近くで撮られた写真」と「〇〇さんの写真」（案1）で同じ形にする（2026-12-19 に近くの写真から切り出した）
struct DetailPhotoGrid: View {
    let photos: [Photo]
    /// 押して開いた詳細に渡す並び
    let context: [Photo]
    /// UI テストの目印
    let identifier: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PhotoDetailView.nearbyGap),
                                 count: PhotoDetailView.nearbyColumns),
                  spacing: PhotoDetailView.nearbyGap) {
            ForEach(photos) { item in
                NavigationLink {
                    PhotoDetailView(photo: item, context: context)
                } label: {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            // 縮めて展開した絵を控える部品（2026-12-13・近くの写真の格子）
                            DownsampledRemoteImage(url: item.gridImageURL, contentMode: .fill,
                                                   aspectRatio: item.aspectRatio.map { CGFloat($0) },
                                                   alignment: item.gridAlignment,
                                                   assumedRatioLimit: PhotoFrame.assumedRatioLimit,
                                                   appearAnimation: .easeOut(duration: 0.15))
                        }
                        .clipped()
                        .contentShape(Rectangle())
                        .accessibilityLabel(item.accessibilityText)
                }
                .buttonStyle(.plain)
                // UI テストの目印（積んだ次の詳細は広がらない・`testPhotoZoomReturnsToGridCell`）
                .accessibilityIdentifier(identifier)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.field))
    }
}

/// 「〇〇さんの写真」（2026-12-19 板「最高の案」の案1・40b）。作者の行のすぐ下に、同じ人のほかの写真を4枚。
///
/// 見出しの右の「すべて見る ›」はその人のページへ。フォローは真上の作者の行のボタン（新しいボタンは足さない）。
/// 見出しと格子の形は、同じ画面の「この近くで撮られた写真」とそろえる（板 40b も2つの節を同じ形で描いている）。
/// 中身は `AuthorMorePhotos.shelf`（読み込み済みの公開写真から拾う・通信しない）
struct AuthorMorePhotosSection: View {
    let ownerId: String
    /// 作者の行と同じ名前（`AuthorName.shown`）
    let name: String
    let shelf: AuthorMorePhotos.Shelf

    var body: some View {
        if !shelf.photos.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    Text(AuthorMorePhotos.heading(name: name))
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: JPSpace.xs)
                    NavigationLink {
                        UserProfileView(userId: ownerId)
                    } label: {
                        Text(L("すべて見る ›", "See all ›"))
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                            .frame(minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityLabel(L("\(name) さんの写真をすべて見る", "See all photos by \(name)"))
                    .accessibilityIdentifier("photo.authorMore.all")
                }
                DetailPhotoGrid(photos: shelf.photos, context: shelf.photos, identifier: "photo.authorMore")
                Text(AuthorMorePhotos.caption(shelf))
                    .font(JPFont.caption.monospacedDigit())
                    .foregroundStyle(WebTheme.text3)
            }
        }
    }
}
