import SwiftUI

/// 札を横に並べる（板 05c のタブ: `flex-grow: 1`）。**それぞれ中身の幅を取り、
/// 余りを均等に足す。**
///
/// 等分（`frame(maxWidth: .infinity)` を並べた HStack）にしない。等分だと
/// 「合わせて入るか」（`ViewThatFits` が見る理想の幅の和）と実際の幅が食い違い、
/// 合計は入るのに「行きたい場所」だけが 1/4 の枠に収まらずに切れた
struct TabRowLayout: Layout {
    /// 1つの札の幅の下限。短い名前の札（「色」など）を先にここまで広げ、残りをほかの札で分ける
    var minimum: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let ideal = sizes.reduce(0) { $0 + $1.width }
        let height = sizes.map(\.height).max() ?? 0
        return CGSize(width: proposal.width ?? ideal, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        var x = bounds.minX
        for (subview, width) in zip(subviews, Self.widths(ideals: ideals, available: bounds.width, minimum: minimum)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY),
                          proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }

    /// 各札の幅。下限までは先に取る。入るなら中身の幅＋余りの等分。入らなければ、下限に届いている札を
    /// 中身の幅の比で縮める（長い名前ほど広く残す。字は `minimumScaleFactor` で縮む）
    static func widths(ideals: [CGFloat], available: CGFloat, minimum: CGFloat = 0) -> [CGFloat] {
        guard !ideals.isEmpty else { return [] }
        // 全部を下限にしても入らない幅なら、下限は等分
        let floor = min(minimum, max(0, available) / CGFloat(ideals.count))
        let wanted = ideals.map { max($0, floor) }, total = wanted.reduce(0, +)
        if total <= available { return wanted.map { $0 + (available - total) / CGFloat(ideals.count) } }
        // 比で縮めると下限を割る札を下限に留め、残りの札で縮め直す（留める札は増えるだけなので必ず終わる）
        var held = Set<Int>()
        while true {
            let free = wanted.indices.filter { !held.contains($0) }
            let rest = available - floor * CGFloat(held.count), sum = free.reduce(0) { $0 + wanted[$1] }
            guard sum > 0 else { return wanted.map { _ in floor } }
            let short = free.filter { wanted[$0] * rest / sum < floor }
            if short.isEmpty { return wanted.indices.map { held.contains($0) ? floor : wanted[$0] * rest / sum } }
            held.formUnion(short)
        }
    }
}
