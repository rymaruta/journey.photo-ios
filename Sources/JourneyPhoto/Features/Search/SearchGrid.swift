import SwiftUI

/// 検索結果の格子（提案の絵・2026-09-21）。
///
/// 2026-12-28 owner「写真の良さが文字で隠れてる」: 題、撮影地、いいねの数を重ねるのをやめ、写真だけを見せる。
/// どれも写真の詳細で読める（読み上げは今までどおり `PhotoSpoken`）
struct SearchGrid: View {

    let photos: [Photo]

    /// 札の角（縮んで戻るときも同じ角）
    private static let corner: CGFloat = 14

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(photos) { photo in
                PhotoZoomLink(photo: photo, corner: Self.corner) {
                    PhotoDetailView(photo: photo, context: photos)
                } label: {
                    tile(photo)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        // 押した札から写真の詳細が広がる（`PhotoZoom`）
        .photoZoomScope(photos)
    }

    private func tile(_ photo: Photo) -> some View {
        Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                // 縮めて展開した絵を控える部品（2026-12-13）。格子の外へ出て戻るたびに展開し直さない
                DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                       aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                       alignment: photo.gridAlignment,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit,
                                       appearAnimation: .easeOut(duration: 0.15))
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.corner))
            .contentShape(RoundedRectangle(cornerRadius: Self.corner))
            .accessibilityLabel(PhotoSpoken.label(photo))
    }
}
