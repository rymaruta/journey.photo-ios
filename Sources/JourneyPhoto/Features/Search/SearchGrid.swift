import SwiftUI

/// 検索結果の格子（提案の絵・2026-09-21）。
///
/// 1枚ごとに**題・撮影地・いいねの数**を重ねる。一覧（ホーム）と違って、
/// ここは「探している人」が見る場所なので、**手がかりを多く**出す。
struct SearchGrid: View {

    let photos: [Photo]

    /// サーバーが答えたいいねの数。**詳細で押して戻ったぶんを出す**
    @EnvironmentObject private var likeCounts: LikeCountStore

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
            .overlay(alignment: .bottomLeading) { caption(photo) }
            .clipShape(RoundedRectangle(cornerRadius: Self.corner))
            .contentShape(RoundedRectangle(cornerRadius: Self.corner))
            .accessibilityLabel(PhotoSpoken.label(photo))
    }

    @ViewBuilder
    private func caption(_ photo: Photo) -> some View {
        let title = photo.displayTitle
        let place = LocationMatch.display(photo.location)
        let likes = LiveLikes.base(for: photo, stored: likeCounts.entry(for: photo.id)) ?? 0
        // **何も無い写真に帯を出さない**（空の黒帯は写真を欠けさせる）
        if !title.isEmpty || !place.isEmpty || likes > 0 {
            VStack(alignment: .leading, spacing: 3) {
                if !title.isEmpty {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                }
                HStack(spacing: 4) {
                    if !place.isEmpty {
                        Image(systemName: "mappin.circle.fill")
                            .font(.caption2)
                        Text(place)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    // **0 のときは出さない。** 「まだ誰も押していない」は
                    // 探している人に要らない情報で、写真の邪魔になる
                    if likes > 0 {
                        Image(systemName: "heart")
                            .font(.caption2)
                        Text("\(likes)")
                            .font(JPFont.mono(12))
                    }
                }
                .foregroundStyle(Color.white.opacity(0.85))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.75)],
                               startPoint: .top, endPoint: .bottom)
            )
        }
    }
}
