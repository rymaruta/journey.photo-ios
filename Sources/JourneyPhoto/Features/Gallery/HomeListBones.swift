import SwiftUI

/// ホームの一覧を待つ間の骨組み。**読み終えたあとと同じ並び、同じ高さ**: ストーリーの列、上のカード、写真の段
/// （前は小さい正方形が6枚並び、読み終えると形が変わった・2026-12-28 の板 HomeLoading）。
/// 場所は初めから取り、灰は 0.3 秒たってから出す（`revealsLate`）
struct HomeListBones: View {

    /// ストーリーの列は、ログインしている人にだけ出る
    let showsStories: Bool

    /// 並べる枠の形（大きい横長1枚のあとに2枚。ホームのいちばん多い組み）
    static let photos = PhotoBones.photos([(3, 2), (3, 2), (3, 2), (3, 2)])

    var body: some View {
        VStack(spacing: GalleryView.feedSpacing) {
            if showsStories { rings.viewTypeBoundary() }
            topCard.viewTypeBoundary()
            VStack(spacing: JPSpace.xxs) {
                ForEach(EditorialLayout.homeRows(Self.photos)) { row in
                    PhotoRow(row: row, gap: JPSpace.xxs) { _ in
                        RoundedRectangle(cornerRadius: HomeMosaic.corner).fill(WebTheme.surface4)
                    }
                }
            }
            .padding(.horizontal, HomeMosaic.edge)
        }
        .padding(.top, JPSpace.xs)
        .revealsLate()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    /// 輪と名前（`StoriesRow` と同じ大きさと余白）
    private var rings: some View {
        HStack(alignment: .top, spacing: StoryRingMetrics.spacing) {
            ForEach(0..<5, id: \.self) { _ in
                VStack(spacing: StoryRingMetrics.nameSpacing) {
                    Circle().fill(WebTheme.surface4)
                        .frame(width: StoryRingMetrics.size, height: StoryRingMetrics.size)
                    JPTextBone(font: JPFont.caption, width: 44)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.leading, JPSpace.gutter)
        .padding(.top, 2)
        .padding(.bottom, JPSpace.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    /// 上のカード（写真の無いカードの形。眉、題、一行）
    private var topCard: some View {
        VStack(alignment: .leading, spacing: HomeTopCardView.lineSpacing) {
            JPTextBone(font: JPFont.eyebrow, width: 64)
            JPTextBone(font: JPFont.rowTitle, width: 170)
            JPTextBone(font: JPFont.caption, width: 200)
        }
        .padding(.horizontal, JPSpace.m)
        .frame(maxWidth: .infinity, minHeight: HomeTopCardView.cardHeight, alignment: .leading)
        .jpCardFace()
        .padding(.horizontal, JPSpace.gutter)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeListBones
        typealias D = ViewTypeDepth
        return [
            ("HomeListBones.body", V.Body.self),
            ("HomeListBones.rings", D.type { (v: V) in v.rings }),
            ("HomeListBones.topCard", D.type { (v: V) in v.topCard }),
        ]
    }
}

/// 骨組みに並べる、中身の無い写真（段の数と形を決めるだけ）
enum PhotoBones {
    static func photos(_ sizes: [(width: Int, height: Int)]) -> [Photo] {
        sizes.enumerated().compactMap { i, size in
            let json = "{\"id\":\"bone-\(i)\",\"src\":\"\",\"width\":\(size.width),\"height\":\(size.height)}"
            return try? JSONDecoder().decode(Photo.self, from: Data(json.utf8))
        }
    }
}
