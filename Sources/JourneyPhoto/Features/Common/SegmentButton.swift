import SwiftUI

/// つながったセグメント（板 Components の「表示の切替」）の1つぶん。`HStack(spacing: 2)` に並べ、外側に `segmentFrame()` を付ける
struct SegmentButton: View {
    let title: String
    let isOn: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(isOn ? JPFont.bodyEmphasis : JPFont.body)
                .foregroundStyle(isOn ? WebTheme.foreground : WebTheme.text2)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .background(isOn ? WebTheme.surface8 : Color.clear, in: RoundedRectangle(cornerRadius: JPRadius.s))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }
}

extension View {
    func segmentFrame() -> some View {
        padding(3)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: JPRadius.field))
    }
}
