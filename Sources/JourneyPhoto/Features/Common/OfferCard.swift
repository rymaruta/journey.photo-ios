import SwiftUI

/// 端末が用意した提案の札の面と ×（ホームの旅の下書き、帰ってきた旅行プラン、グループに持ち寄る写真、ハイライトの提案）。
/// 黒い地に、真鍮 35% の縁（板 15d）
extension View {
    func offerCard() -> some View {
        self
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.l))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.l)
                .strokeBorder(WebTheme.accent.opacity(0.35), lineWidth: 1))
    }
}

/// 札の右上の ×。当たりは 44pt のまま、見た目の余白は札の余白にそろえる
struct OfferCloseButton: View {
    let label: String
    var hint: String = ""
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text3)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -12)
        .padding(.trailing, -12)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityIdentifier(identifier)
    }
}
