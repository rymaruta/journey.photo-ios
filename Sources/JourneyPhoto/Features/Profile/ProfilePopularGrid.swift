import SwiftUI

/// 札「人気」の格子（`ProfilePopular`）。いちばんいいねの多い1枚だけ大きい。マイページと人のページで同じ部品。写真に数も印も重ねない
struct ProfilePopularGrid: View {

    let photos: [Photo]
    let isMine: Bool
    /// 押した写真の詳細（積むのは画面の側）
    @Binding var opened: PageBox<ZoomedPhotoPage>?

    var body: some View {
        PopularGridLayout {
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

/// 3列の格子で、1枚目だけ縦横2マス。どのマスも同じ縦横比（`ProfileV2.gridAspect`）
struct PopularGridLayout: Layout {

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { CGFloat($0) } ?? 0
        return CGSize(width: width, height: Self.frames(count: subviews.count, width: width).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, Self.frames(count: subviews.count, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    /// 並べる順のマス。大きい1枚の右に2枚を上下の端にそろえて置き、その下を3枚ずつ並べる
    nonisolated static func frames(count: Int, width: CGFloat) -> [CGRect] {
        let gap = ProfileV2.gridSpacing
        let cell = CGSize(width: max(0, (width - gap * 2) / 3), height: max(0, (width - gap * 2) / 3) / ProfileV2.gridAspect)
        let big = CGSize(width: cell.width * 2 + gap, height: (cell.width * 2 + gap) / ProfileV2.gridAspect)
        return (0..<count).map { index in
            switch index {
            case 0: return CGRect(origin: .zero, size: big)
            case 1: return CGRect(origin: CGPoint(x: big.width + gap, y: 0), size: cell)
            case 2: return CGRect(origin: CGPoint(x: big.width + gap, y: big.height - cell.height), size: cell)
            default:
                let (row, column) = ((index - 3) / 3, (index - 3) % 3)
                return CGRect(origin: CGPoint(x: CGFloat(column) * (cell.width + gap),
                                              y: big.height + gap + CGFloat(row) * (cell.height + gap)), size: cell)
            }
        }
    }
}
