import SwiftUI

/// 札「人気」の格子（`ProfilePopular`）。いちばんいいねの多い1枚だけ大きい。マイページと人のページで同じ部品。写真に数も印も重ねない
struct ProfilePopularGrid: View {

    let photos: [Photo]
    let isMine: Bool
    /// 押した写真の詳細（積むのは画面の側）
    @Binding var opened: PageBox<ZoomedPhotoPage>?

    var body: some View {
        PopularGridLayout(ratios: photos.map { $0.aspectRatio ?? 1 }) {
            ForEach(photos) { photo in
                PhotoZoomButton(photo: photo) { space in
                    // 大きく見るときの左右の送りも、この格子の順
                    ZoomedPhotoPage(photo: photo, fromPublicFeed: !isMine, context: photos, space: space)
                        .open(in: $opened)
                } label: {
                    PhotoTile(photo: photo, style: .flush, large: Self.isLarge(photo, in: photos))
                        .background(WebTheme.card)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PhotoSpoken.label(photo, showsAuthor: !isMine))
                .accessibilityIdentifier("profile.popular.photo")
            }
        }
        .photoZoomScope(photos)
    }

    /// 大きい絵で読むか。1枚目と、段の幅いっぱい近くまで広がる横長（小さい絵では粗く見える）
    nonisolated static func isLarge(_ photo: Photo, in photos: [Photo]) -> Bool {
        photo.id == photos.first?.id || (photo.aspectRatio ?? 1) >= EditorialLayout.listTargetSum
    }
}

/// 1枚目を大きく置き、右に2枚を積む。その下は高さをそろえた段（`EditorialLayout.evenShapes`）。**どの写真も切らない**（2026-12-31）
struct PopularGridLayout: Layout {

    /// 並べる順の写真の縦横比。分からない写真は正方形
    let ratios: [Double]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { CGFloat($0) } ?? 0
        return CGSize(width: width, height: Self.frames(ratios: ratios, width: width).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, Self.frames(ratios: ratios, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    /// 並べる順のマス
    nonisolated static func frames(ratios: [Double], width: CGFloat) -> [CGRect] {
        guard let first = ratios.first, width.isFinite, width > 0 else { return ratios.map { _ in .zero } }
        let gap = ProfileV2.gridSpacing
        var frames = leadFrames(Array(ratios.prefix(3)), width: width) ?? PhotoRowLayout.frames(
            shape: .init(ratios: [first], aspect: max(first, EditorialLayout.listSoloMinAspect)), width: width, gap: gap)
        for shape in EditorialLayout.evenShapes(Array(ratios.dropFirst(frames.count)), .regular) {
            let y = (frames.map(\.maxY).max() ?? 0) + gap
            frames += PhotoRowLayout.frames(shape: shape, width: width, gap: gap).map { $0.offsetBy(dx: 0, dy: y) }
        }
        return frames
    }

    /// 大きい1枚と右の2枚。上下の端がそろう大きさは1通りに決まる。
    /// 1枚目がいちばん大きく見えない形や、右の2枚が押せないほど細い形なら nil（1枚目だけで1段にする）
    private nonisolated static func leadFrames(_ ratios: [Double], width: CGFloat) -> [CGRect]? {
        guard ratios.count == 3 else { return nil }
        let gap = ProfileV2.gridSpacing
        let (big, upper, lower) = (CGFloat(ratios[0]), CGFloat(ratios[1]), CGFloat(ratios[2]))
        let side = ((width - gap) / big - gap) / (1 / upper + 1 / lower + 1 / big)
        let lead = CGRect(x: 0, y: 0, width: width - gap - side, height: (width - gap - side) / big)
        let top = CGRect(x: lead.maxX + gap, y: 0, width: side, height: side / upper)
        let bottom = CGRect(x: top.minX, y: top.maxY + gap, width: side, height: side / lower)
        let rest = [top, bottom]
        guard rest.allSatisfy({ min($0.width, $0.height) >= WebTheme.minTapTarget
                                && lead.width * lead.height >= $0.width * $0.height * 1.2 }) else { return nil }
        return [lead] + rest
    }
}
