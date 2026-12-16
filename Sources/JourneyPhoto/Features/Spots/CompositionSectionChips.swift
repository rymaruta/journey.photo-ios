import SwiftUI

/// 構図の段へ飛ぶチップの1列（表示の切り替えではなく送るだけ。白 7% の地、白の字、当たりは 44pt）。
/// 構図のシート（撮る画面）と構図一覧で同じ形を使う（2026-12-16・頁29 案4 で一覧にも置いた）
struct CompositionSectionChips: View {
    let onSelect: (CompositionSection) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CompositionSection.allCases) { section in
                    Button { onSelect(section) } label: {
                        Text(section.chip)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.text)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 32)
                            .background(WebTheme.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                            // 見た目 32、当たり 44（板の決まり。下の高さのシートの中は 46・札 #768）
                            .webTappable(width: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L("この段まで送ります", "Scrolls to this group"))
                    .accessibilityIdentifier("composition.chip.\(section.id)")
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
