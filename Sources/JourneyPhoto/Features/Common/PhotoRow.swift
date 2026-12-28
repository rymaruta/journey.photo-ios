import SwiftUI

/// 写真の段を1つ描く（`EditorialLayout.Row`）。高さをそろえ、幅は写真の形で分ける。
/// 大きさは段の幅と縦横比だけで決まる（中の絵を測らない）ので、読み込みの前後で動かない
struct PhotoRow<Content: View>: View {

    let row: EditorialLayout.Row
    let gap: CGFloat
    @ViewBuilder let content: (Photo) -> Content

    var body: some View {
        PhotoRowLayout(row: row, gap: gap) {
            // 相方が後から届いても、前からある写真は作り直さない（写真の id で見分ける）
            ForEach(row.photos) { content($0) }
        }
    }
}

/// `PhotoRow` の並べ方
struct PhotoRowLayout: Layout {

    let row: EditorialLayout.Row
    let gap: CGFloat

    /// 段の幅から、それぞれの写真の枠を出す
    nonisolated static func frames(row: EditorialLayout.Row, width: CGFloat, gap: CGFloat) -> [CGRect] {
        let height = CGFloat(row.height(width: Double(width), gap: Double(gap)))
        var x: CGFloat = 0
        return row.ratios.map { ratio in
            let frame = CGRect(x: x, y: 0, width: height * CGFloat(ratio), height: height)
            x += frame.width + gap
            return frame
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // 幅が決まっていない・無限の聞かれ方には 0 で答える（割り算の結果を広げない）
        guard let width = proposal.width.map({ CGFloat($0) }), width.isFinite, width > 0 else { return .zero }
        return CGSize(width: width, height: CGFloat(row.height(width: Double(width), gap: Double(gap))))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, Self.frames(row: row, width: bounds.width, gap: gap)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY),
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}
