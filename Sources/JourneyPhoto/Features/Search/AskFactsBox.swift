import SwiftUI

/// 答えのもと。答えの文の下に、時期と光の数字を、出どころと一緒に出す（`AskFacts`）。
///
/// - 出どころは**いつも出す**（押さないと分からない形にすると、見ない人には根拠が伝わらない）
/// - 札に出ていない所の数字なら、眉ラベルの右に所の名前を出す
struct AskFactsBox: View {
    let sheet: AskFactSheet
    /// 所の名前を出すか（答えの札がこの所だけなら要らない）
    let showsName: Bool

    /// 印（SF Symbols）。時期は葉、光は日
    nonisolated static func symbol(_ kind: AskFact.Kind) -> String {
        switch kind {
        case .season, .seasonGuide: return "leaf"
        case .light: return "sun.max"
        }
    }

    /// 出どころの1行（「出典: みんなの写真 30枚から」）
    nonisolated static func sourceLine(_ fact: AskFact) -> String {
        L("出典: \(fact.source)", "Source: \(fact.source)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                Text(eyebrow: AskText.factsTitle)
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if showsName {
                    Text(sheet.spotName)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 2)
            ForEach(Array(sheet.rows.enumerated()), id: \.offset) { index, fact in
                row(fact)
                if index < sheet.rows.count - 1 {
                    Rectangle()
                        .fill(WebTheme.hairline)
                        .frame(height: JPStroke.hairline)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jpCardFace()
        .accessibilityIdentifier("search.ask.facts")
    }

    private func row(_ fact: AskFact) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: Self.symbol(fact.kind))
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(WebTheme.accent)
                .frame(width: 18, height: 18)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(fact.label)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                Text(fact.text)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.sourceLine(fact))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 52, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
