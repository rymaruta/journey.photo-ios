import SwiftUI

/// 旅のいまの札の「経路」と「着いた」の並び（2026-12-23 判断、札 #1055）。
///
/// 前は等幅で高さも違った。次に押す「着いた」を広くし（1 対 1.3）、高さをそろえる。
/// 座標の無い場所はボタンが1つだけなので、幅いっぱい。大きな文字では縦に積み、「着いた」を上に置く
/// （横のままだと字が切れる）
struct TripNowActionRow: Layout {
    var spacing: CGFloat
    var stacks: Bool

    /// 「経路」を 1 としたときの「着いた」の幅
    nonisolated static let mainShare: CGFloat = 1.3
    /// 板の高さ（2つとも）
    nonisolated static let height: CGFloat = JPHeight.primaryButton

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
            ?? ideal.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
        let frames = frames(width: width, subviews: subviews)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let widths = Self.widths(count: subviews.count, width: width, spacing: spacing, stacks: stacks)
        let heights = zip(subviews, widths).map { subview, width in
            subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        return Self.arrange(widths: widths, heights: heights, spacing: spacing, stacks: stacks)
    }

    /// 各ボタンの幅。最後のボタン（「着いた」）が広い
    nonisolated static func widths(count: Int, width: CGFloat, spacing: CGFloat, stacks: Bool) -> [CGFloat] {
        guard count > 1, !stacks else { return Array(repeating: width, count: count) }
        let room = max(0, width - spacing * CGFloat(count - 1))
        let unit = room / (CGFloat(count - 1) + mainShare)
        return (0..<count).map { $0 == count - 1 ? unit * mainShare : unit }
    }

    /// 置く枠。横なら高さをいちばん高いボタンにそろえる。縦なら「着いた」が上
    nonisolated static func arrange(widths: [CGFloat], heights: [CGFloat], spacing: CGFloat, stacks: Bool) -> [CGRect] {
        guard stacks else {
            let height = max(Self.height, heights.max() ?? 0)
            var x: CGFloat = 0
            return widths.map { width in
                defer { x += width + spacing }
                return CGRect(x: x, y: 0, width: width, height: height)
            }
        }
        var y: CGFloat = 0
        let placed: [CGRect] = zip(widths, heights).reversed().map { width, height in
            defer { y += height + spacing }
            return CGRect(x: 0, y: y, width: width, height: height)
        }
        return placed.reversed()
    }
}
