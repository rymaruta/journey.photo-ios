import SwiftUI

/// 写真の段を1つ描く（`EditorialLayout.Row`）。高さをそろえ、幅は写真の形で分ける。
/// 大きさは段の幅と縦横比だけで決まる（中の絵を測らない）ので、読み込みの前後で動かない
struct PhotoRow<Content: View>: View {

    let row: EditorialLayout.Row
    let gap: CGFloat
    @ViewBuilder let content: (Photo) -> Content

    var body: some View {
        PhotoRowLayout(shape: row.shape, gap: gap) {
            // 相方が後から届いても、前からある写真は作り直さない（写真の id で見分ける）
            ForEach(row.photos) { content($0) }
        }
    }
}

/// `PhotoRow` の並べ方
struct PhotoRowLayout: Layout {

    let shape: EditorialLayout.Shape
    let gap: CGFloat

    /// 段の幅から、それぞれの写真の枠を出す
    nonisolated static func frames(shape: EditorialLayout.Shape, width: CGFloat, gap: CGFloat) -> [CGRect] {
        let height = CGFloat(shape.height(width: Double(width), gap: Double(gap)))
        var x: CGFloat = 0
        return shape.ratios.map { ratio in
            let frame = CGRect(x: x, y: 0, width: height * CGFloat(ratio), height: height)
            x += frame.width + gap
            return frame
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // 幅が決まっていない・無限の聞かれ方には 0 で答える（割り算の結果を広げない）
        guard let width = proposal.width.map({ CGFloat($0) }), width.isFinite, width > 0 else { return .zero }
        return CGSize(width: width, height: CGFloat(shape.height(width: Double(width), gap: Double(gap))))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, Self.frames(shape: shape, width: bounds.width, gap: gap)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY),
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

/// 小さめの写真の格子（マイページ、人のページ、保存、アルバム など）。**写真を切らずに高さをそろえ、並べた順に左から右へ**
/// （`EditorialLayout.evenRows`・2026-12-31 owner「縦長の写真は縦長で一覧に出す」）。画面に入る段だけを作り、
/// 段の計算は写真が変わったときだけ
struct PhotoEvenGrid<Lead: View, Cell: View>: View {

    let photos: [Photo]
    let gap: CGFloat
    let density: EditorialLayout.Density
    /// 先頭の札（下書き）の縦横比。nil なら置かない
    let leadAspect: CGFloat?
    let lead: () -> Lead
    /// 1枚ぶん。大きさは段が決める（`PhotoTile` を置く）。2つめは、1枚で幅いっぱいか
    let cell: (Photo, Bool) -> Cell

    init(photos: [Photo], gap: CGFloat = ProfileV2.gridSpacing, density: EditorialLayout.Density = .regular,
         leadAspect: CGFloat?, @ViewBuilder lead: @escaping () -> Lead, @ViewBuilder cell: @escaping (Photo, Bool) -> Cell) {
        self.photos = photos
        self.gap = gap
        self.density = density
        self.leadAspect = leadAspect
        self.lead = lead
        self.cell = cell
    }

    @State private var memo = DerivedMemo<Key, [EditorialLayout.EvenRow]>()

    struct Key: Equatable {
        let photos: [Photo]
        let leadAspect: CGFloat?
    }

    private var rows: [EditorialLayout.EvenRow] {
        memo.value(for: Key(photos: photos, leadAspect: leadAspect)) {
            EditorialLayout.evenRows(photos, lead: leadAspect.map { Double($0) }, density: density)
        }
    }

    var body: some View {
        LazyVStack(spacing: gap) {
            ForEach(rows) { row in
                PhotoRowLayout(shape: row.shape, gap: gap) {
                    if row.hasLead { lead().viewTypeBoundary() }
                    ForEach(row.photos) { cell($0, row.isLarge).viewTypeBoundary() }
                }
            }
        }
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        [("PhotoEvenGrid.body", Self.Body.self)]
    }
}

extension PhotoEvenGrid where Lead == EmptyView {
    init(photos: [Photo], gap: CGFloat = ProfileV2.gridSpacing, density: EditorialLayout.Density = .regular,
         @ViewBuilder cell: @escaping (Photo, Bool) -> Cell) {
        self.init(photos: photos, gap: gap, density: density, leadAspect: nil, lead: { EmptyView() }, cell: cell)
    }
}

/// 段の写真のすぐ下に、写真と同じ幅で一言を並べる（写真には重ねない）
struct PhotoCaptionLayout: Layout {

    let shape: EditorialLayout.Shape
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let width = proposal.width.map({ CGFloat($0) }), width.isFinite, width > 0 else { return .zero }
        let frames = PhotoRowLayout.frames(shape: shape, width: width, gap: gap)
        let heights = zip(subviews, frames).map { subview, frame in
            subview.sizeThatFits(ProposedViewSize(width: frame.width, height: nil)).height
        }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, PhotoRowLayout.frames(shape: shape, width: bounds.width, gap: gap)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY),
                          proposal: ProposedViewSize(width: frame.width, height: bounds.height))
        }
    }
}
