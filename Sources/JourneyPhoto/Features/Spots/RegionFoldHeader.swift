import SwiftUI

/// 県・国の段の見出し（押すと閉じる・開く）。地図の「リスト」（`PhotoMapView.regionSection`）と
/// 観光スポットの一覧（`OfficialSpotIndexView`）が同じものを使う（2026-11-30・写しを作らない）。
///
/// 板 MapList の県の見出し: 明朝 20・高さ 56・件数は 13 の text-3・下向き／上向きの矢印・下に白 8% の線。
/// いまいる県は真鍮の字と真鍮 50% の縁の札（黒地の上なので真鍮）。
/// 読み上げは「県の名前、件数」と「開いている／閉じている」（板の `aria-expanded`）。矢印の向きだけで伝えない。
///
/// 2026-11-30 判断: 長い国名（「セントビンセント及びグレナディーン諸島」）と大きな文字では、名前を2行まで
/// （大きな文字の段では3行まで）折る。前は1行で切っていて、大きな文字では名前が「…」だけになった
struct RegionFoldHeader: View {
    let title: String
    /// 右の件数（`RegionList.countLabel`）
    let count: String
    let open: Bool
    /// 名前の右の札（「いまいる県」など）。無ければ nil
    var tag: String? = nil
    /// 読み上げの名前（無ければ「名前、件数」）
    var spokenTitle: String? = nil
    let identifier: String
    let toggle: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 見出しの字（板 MapList の明朝 20・空の状態の見出しと同じ段）・行の高さ（板 56）
    static let titleFont = JPFont.display(JPTypeScale.stateTitle, relativeTo: .title3)
    nonisolated static let height: CGFloat = 56

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: JPSpace.xs) {
                Text(title)
                    .font(Self.titleFont)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let tag {
                    Self.tagLabel(tag)
                }
                Spacer(minLength: JPSpace.xs)
                Text(count)
                    .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: open ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, JPSpace.xxs)
            .frame(minHeight: Self.height)
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenTitle ?? [title, tag, count].compactMap { $0 }.joined(separator: L("、", ", ")))
        .accessibilityValue(SpotIndexFolds.spokenState(open: open))
        .accessibilityAddTraits([.isButton, .isHeader])
        .accessibilityIdentifier(identifier)
    }

    /// 「いまいる県」の札（板 MapList: 11pt 600・字間 0.08em・真鍮の字と真鍮 50% の縁・角 10）。
    /// **黒地の上なので真鍮**（CLAUDE.md）。色だけでなく字で言う
    static func tagLabel(_ text: String) -> some View {
        Text(text)
            .font(JPFont.eyebrow)
            .tracking(JPTypeScale.eyebrow * 0.08)
            .foregroundStyle(WebTheme.accent)
            .padding(.horizontal, JPSpace.xs)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.s)
                .strokeBorder(WebTheme.accent.opacity(0.5), lineWidth: JPStroke.hairline))
            .lineLimit(1)
            .fixedSize()
    }
}
