import SwiftUI

/// 場所の行の2行目: 「約2.4km  日の入り 16:51」。距離は白、続きは呼ぶ側の色。距離が分からなければ続きだけ。
/// 距離は切らない（続きが長ければ続きを切る）。大きな文字と `stacks` の回は、距離を1行目、続きを2行目に積む
struct SpotDistanceLine<Detail: View>: View {
    let distance: String?
    /// 続きが長くて途中で切れる回（旅行プランの名前など）に true
    var stacks = false
    @ViewBuilder let detail: () -> Detail

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let distance {
            if stacks || typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    label(distance)
                    detail()
                }
            } else {
                HStack(spacing: JPSpace.xs) {
                    label(distance).layoutPriority(1)
                    detail()
                }
            }
        } else {
            detail()
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .monospacedDigit()
            .foregroundStyle(WebTheme.text)
            .lineLimit(1)
    }
}
