import SwiftUI

/// 観光スポットの頁の「行く前に」（時間、料金、行き方、駐車場、撮影の決まり、見頃）。
///
/// 2026-12-24 判断: 行は**折りたたまない**。季節で変わる時間や休みの日が隠れると、行く人が間違える。
/// 左の名前と右の文の2列。文字を大きくしている人には、名前の下に文を置く
struct SpotVisitSection: View {
    let visit: SpotVisit

    @Environment(\.dynamicTypeSize) private var typeSize
    /// 左の名前の幅（「駐車場」が1行で入る幅。文字の大きさの設定に合わせて広がる）
    @ScaledMetric(relativeTo: .footnote) private var labelWidth: CGFloat = 48

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            SpotDetailParts.sectionHeader(SpotVisitText.title,
                                          eyebrow: SpotScreen.sectionEyebrow(.visit).text,
                                          spoken: SpotScreen.sectionEyebrow(.visit).spoken)
            JPCard {
                ForEach(visit.groups) { group in
                    if group.id != visit.groups.first?.id { JPCardDivider() }
                    row(group)
                }
            }
            .padding(.horizontal, JPSpace.m)
            VStack(alignment: .leading, spacing: 0) {
                if let note = SpotVisitText.checkedNote(visit) {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(visit.sources, id: \.url) { source in
                    sourceLink(source)
                }
            }
            .padding(.horizontal, JPSpace.m)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spot.official.visit")
    }

    private func row(_ group: SpotVisit.Group) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    label(group)
                    facts(group)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: JPSpace.s) {
                    label(group).frame(minWidth: labelWidth, alignment: .leading)
                    facts(group)
                }
            }
        }
        .padding(JPSpace.m)
        .accessibilityElement(children: .combine)
    }

    private func label(_ group: SpotVisit.Group) -> some View {
        Text(SpotVisitText.label(group.kind))
            .font(JPFont.footnote)
            .foregroundStyle(WebTheme.text2)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func facts(_ group: SpotVisit.Group) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            ForEach(Array(group.facts.enumerated()), id: \.offset) { _, fact in
                Text(fact.text)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 確かめた公式の頁。形は頁の「公式サイト」のリンクと同じ（真鍮、下線、外へ出る印、当たり 44）
    private func sourceLink(_ source: SpotVisit.Fact) -> some View {
        Link(destination: source.url) {
            HStack(spacing: 6) {
                Text(source.title)
                    .font(JPFont.bodyEmphasis)
                    .underline()
                    .multilineTextAlignment(.leading)
                Image(systemName: "arrow.up.right")
                    .font(.footnote)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: WebTheme.minTapTarget)
            .foregroundStyle(WebTheme.accent)
        }
    }
}
