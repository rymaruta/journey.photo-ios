import SwiftUI

/// 観光スポットの頁の「行く前に」（時間、料金、行き方、駐車場、撮影の決まり、見頃）。
///
/// 2026-12-24 判断: 行は**折りたたまない**。季節で変わる時間や休みの日が隠れると、行く人が間違える。
/// 左の名前と右の文の2列。文字を大きくしている人には、名前の下に文を置く
struct SpotVisitSection: View {
    let visit: SpotVisit
    /// 日本の外の所か（ドローンの法律の注意が変わる）
    let isAbroad: Bool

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
            // 出典は頁の足元の1行と同じ形（12 の text-3・題は真鍮のリンク）。大きなリンクを並べると、本文より目立つ
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                if let note = SpotVisitText.checkedNote(visit) { Text(note) }
                Text(SpotVisitText.linkedSources(visit)).tint(WebTheme.accent)
            }
            .font(.caption)
            .foregroundStyle(WebTheme.text3)
            .fixedSize(horizontal: false, vertical: true)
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
            if group.kind == .photo, visit.mentionsDrone {
                Text(SpotVisitText.droneLaw(isAbroad: isAbroad))
                    .font(.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 本文が前に読み込んだものの時の1行（圏外・電波が弱い）。時間や料金は変わるので、本文の節のいちばん上で断る
struct SpotBodyPreviousNote: View {
    /// 新しい本文に替わったら字だけ消す（高さは残す）
    let shown: Bool

    var body: some View {
        Text(SpotBodyText.previousNote)
            .font(.caption)
            .foregroundStyle(WebTheme.text3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, JPSpace.m)
            .opacity(shown ? 1 : 0)
            .accessibilityHidden(!shown)
            .accessibilityIdentifier("spot.official.previousBody")
    }
}
