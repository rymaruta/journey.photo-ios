import SwiftUI

/// 行動の札（`SpotDetailParts.actionLabel`）の並び。観光スポットの頁と写真の詳細「次の旅へ」で同じもの。
///
/// **名前が切れずに入るなら1段に同じ幅で並べ、入らなければ縦に積む**（板 06「アクセシビリティの大きさでは
/// 横に並べた札、ボタンを縦に積む」）。入るかは、札それぞれの理想の幅（名前を1行に組んだ幅）のいちばん大きいものを、
/// 部品の縮める下限（`minimumScaleFactor`）まで縮めて、等分した札1つの幅に入るかで決める。
///
/// 2026-11-13 判断（確かめ役の指摘・Mac run 1213 の数）: 1段に固定した並びでは、「旅行プランに入れる」の要る幅が
/// 札1つの幅を超えた——390 の画面は1段上の文字（xLarge）で 130.3 × 0.923 = 120.3 > 114.0、440 の画面は 2段上（xxLarge）
/// で 147.3 × 0.923 = 136.0 > 130.7、アクセシビリティの大きさ（AXL）では両方の画面で 278.0 に対し 130.7。
/// `ViewThatFits` は理想の幅の**合計**で選ぶので、同じ幅に割る並びとは食い違う（`TabRowLayout` の注記と同じ件）。
/// ここでは等分した幅で決める
///
/// 2026-12-28: 幅の割合（`weights`）を渡すと、等分ではなくその割合で並べる（観光スポットの頁の「行きたい」と
/// 「旅行プランに入れる」、「経路」だけ広い札の行）。割合があるときは、札ごとに自分の幅に入るかを見る
struct ActionTilesLayout: Layout {

    var spacing: CGFloat = JPSpace.xs
    /// 名前を縮める下限。nil なら行動の札の値（`minScale`）。字を縮めない部品（線のボタン `jpOutlineButton`）は 1
    /// （2026-11-14・すれちがいの「ありがとう」の並びでも使う）
    var scale: CGFloat? = nil
    /// 札ごとの幅の割合。空、または数が札と合わないときは等分
    var weights: [CGFloat] = []

    private var rowScale: CGFloat { scale ?? Self.minScale }

    /// 縮める下限（`SpotDetailParts.actionLabel` の名前の `minimumScaleFactor` と同じ値）
    static var minScale: CGFloat { WebTheme.minimumScale(forTextSize: JPTypeScale.footnote) }

    /// 等分した札1つの幅
    nonisolated static func column(available: CGFloat, count: Int, spacing: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        return (available - spacing * CGFloat(count - 1)) / CGFloat(count)
    }

    /// 札それぞれの幅（すき間を引いた残りを割合で分ける）
    nonisolated static func columns(available: CGFloat, count: Int, spacing: CGFloat, weights: [CGFloat] = []) -> [CGFloat] {
        let even = column(available: available, count: count, spacing: spacing)
        let total = weights.reduce(0, +)
        guard weights.count == count, total > 0 else { return Array(repeating: even, count: count) }
        return weights.map { even * CGFloat(count) * $0 / total }
    }

    /// 1段に並べてよいか（どの名前も、下限まで縮めれば自分の幅に入る）。誤差の 0.5 は許す
    nonisolated static func fitsInOneRow(ideals: [CGFloat], available: CGFloat, spacing: CGFloat,
                                         minScale: CGFloat, weights: [CGFloat] = []) -> Bool {
        let columns = Self.columns(available: available, count: ideals.count, spacing: spacing, weights: weights)
        return zip(ideals, columns).allSatisfy { ideal, column in ideal * minScale <= column + 0.5 }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        let available = proposal.width ?? (ideals.reduce(0, +) + spacing * CGFloat(max(0, ideals.count - 1)))
        if Self.fitsInOneRow(ideals: ideals, available: available, spacing: spacing, minScale: rowScale, weights: weights) {
            let columns = Self.columns(available: available, count: subviews.count, spacing: spacing, weights: weights)
            let height = zip(subviews, columns).map { subview, column in
                subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
            }.max() ?? 0
            return CGSize(width: available, height: height)
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: available, height: nil)).height }
        return CGSize(width: available, height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        if Self.fitsInOneRow(ideals: ideals, available: bounds.width, spacing: spacing, minScale: rowScale, weights: weights) {
            let columns = Self.columns(available: bounds.width, count: subviews.count, spacing: spacing, weights: weights)
            var x = bounds.minX
            for (subview, column) in zip(subviews, columns) {
                subview.place(at: CGPoint(x: x, y: bounds.minY),
                              proposal: ProposedViewSize(width: column, height: bounds.height))
                x += column + spacing
            }
            return
        }
        var y = bounds.minY
        for subview in subviews {
            let height = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing
        }
    }
}
