import SwiftUI

/// 写真の詳細の「次の旅へ」の段の「いつ行くといいか」（2026-12-14・板 頁23 案1 写真から旅へ）。
///
/// 観光スポットに結ばれたみんなの写真を、撮った月ごとに12本の棒で見せる（`VisitMonths`）。
/// はじめはいちばん多い月を選んでおき、棒の並びのどこを押してもその月に替わる。下の1行で、選んだ月の枚数と、
/// よく撮られている時間帯を言う。
///
/// 見た目（板 P23PhotoToTrip）: 地は札の黒（surface）、縁は髪の毛の線、角 16。棒は幅 18・角 4・高さは最大 52。
/// 選んだ月は真鍮、多い月（いちばん多い月の半分以上）は真鍮 45%、ほかは白 22%。黒い地の上なので真鍮を使える。
///
/// **押せる所は棒の並び全体（高さ 76・幅いっぱい）。** 1本ずつの棒は幅 28 ほどで 44pt に届かないので、
/// 並び全体を1つの押せる面にして、押した位置の月を選ぶ。読み上げでは1つの調整できる部品にし、上下のスワイプで月を替える
struct VisitMonthsCard: View {

    let summary: VisitMonths.Summary
    @Binding var month: Int

    private static let chartHeight: CGFloat = 76
    private static let barMaxHeight: CGFloat = 52
    private static let barMinHeight: CGFloat = 4
    private static let barWidth: CGFloat = 18

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            // 大きな文字で1行に入らなければ、添え書き（みんなの写真 86枚から）を見出しの下に回す（数の所で切らない）
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                    title
                    Spacer(minLength: JPSpace.xs)
                    basis
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                    basis
                }
            }
            chart
            Text(VisitMonths.line(summary, month: month))
                .font(JPFont.footnote.monospacedDigit())
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("photo.trip.months.line")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.l, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: JPRadius.l, style: .continuous)
                .strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("photo.trip.months")
    }

    private var title: some View {
        Text(L("いつ行くといいか", "When to go"))
            .font(JPFont.bodyEmphasis)
            .foregroundStyle(WebTheme.foreground)
            .accessibilityAddTraits(.isHeader)
    }

    private var basis: some View {
        Text(VisitMonths.basis(summary))
            .font(JPFont.caption.monospacedDigit())
            .foregroundStyle(WebTheme.text3)
            .lineLimit(1)
    }

    private var chart: some View {
        GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(1...12, id: \.self) { m in
                    bar(m)
                }
            }
            .frame(width: proxy.size.width, height: Self.chartHeight, alignment: .bottom)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                pick(VisitMonthsCard.month(at: location.x, width: proxy.size.width))
            }
        }
        .frame(height: Self.chartHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("月ごとの写真の数", "Photos by month"))
        .accessibilityValue(VisitMonths.spokenMonth(summary, month: month))
        .accessibilityHint(L("上下にスワイプして月を替えます", "Swipe up or down to change the month."))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: pick(month == 12 ? 1 : month + 1)
            case .decrement: pick(month == 1 ? 12 : month - 1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("photo.trip.months.chart")
        .sensoryFeedback(.selection, trigger: month)
    }

    private func bar(_ m: Int) -> some View {
        let selected = m == month
        let ratio = summary.ratio(m)
        let height = max(Self.barMinHeight, (Self.barMaxHeight * ratio).rounded())
        return VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(selected ? WebTheme.accent
                      : (ratio >= 0.5 ? WebTheme.accent.opacity(0.45) : Color.white.opacity(0.22)))
                .frame(width: Self.barWidth, height: height)
            Text("\(m)")
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(selected ? WebTheme.foreground : WebTheme.text3)
                .lineLimit(1)
                // 12本が幅を分け合うので、字は大きくしすぎない（月の数字だけ・読み上げは上の値で言う）
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.2), value: selected)
    }

    private func pick(_ m: Int) {
        guard m != month else { return }
        month = m
    }

    /// 押した位置（横）の月（1〜12）。並びの外は端の月
    nonisolated static func month(at x: CGFloat, width: CGFloat) -> Int {
        guard width > 0 else { return 1 }
        let i = Int((x / width * 12).rounded(.down))
        return max(1, min(12, i + 1))
    }
}
