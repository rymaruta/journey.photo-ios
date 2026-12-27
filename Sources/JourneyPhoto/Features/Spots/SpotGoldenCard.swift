import SwiftUI

/// 観光スポットの頁の「撮影に向く時間帯」の札（案6・板 15g）。中身は `SpotShotHours`。
///
/// - 黒地の札の上なので、眉と夕焼けの時刻と山の時は真鍮。ほかの時刻は白の等幅数字
/// - 棒は時刻の分かる写真が10枚以上あるときだけ。山の2本だけ真鍮、ほかは白 28%
/// - 大きな文字の設定では、3つの時刻を縦に積む（横に並べると切れる）
/// - 光の時刻の節（日付を送れる詳しい表）はこの下にそのまま残す
/// - 2026-12-16（頁29 案1）: 帯を作れる日は、3つの時刻の代わりに **1日の光の帯**（`SpotDayBand`）を出す。
///   白い線が今、その上に「〜まで あと34分」。棒は帯と同じ目盛りにそろえる。帯を作れない日（白夜、極夜）は3つの時刻のまま
/// - 2026-12-19（頁40 案2）: 帯の下に「いま出ると 16:42 に着きます」（`SpotDayBandView` の `travelSeconds`）。
///   帯を作れない日は出さない（光との前後を言えないので）
struct SpotGoldenCard: View {
    let light: SpotShotHours.Light?
    let hours: SpotShotHours.Hours?
    /// 写真との結びの表を待つ間に見込んだ棒。**見せずに高さだけ取る**（届いてから棒が割り込んで下を押し下げない）
    var expectedHours: SpotShotHours.Hours? = nil
    /// その表を読めなかったか。棒の場所を空けたままにせず、理由を書く
    var hoursUnread = false
    var band: SpotDayBand? = nil
    /// 今いる場所からの車の所要時間（秒）。帯の下の「いま出ると…に着きます」に使う（頁40 案2・`SpotArrival`）
    var travelSeconds: Int? = nil
    /// 所要時間を聞いている最中（帯の下に行の骨組みを出す）
    var travelPending = false

    @Environment(\.dynamicTypeSize) private var typeSize

    /// 棒の高さ（板の 64pt）
    static let chartHeight: CGFloat = 64

    var body: some View {
        if light != nil || hours != nil || band != nil {
            VStack(alignment: .leading, spacing: 10) {
                Text(eyebrow: L("撮影に向く時間帯", "Best light"))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityAddTraits(.isHeader)
                if let band {
                    SpotDayBandView(band: band, travelSeconds: travelSeconds, arrivalPending: travelPending)
                } else if let light {
                    lightRow(light)
                }
                if let shown = hours ?? expectedHours {
                    hoursChart(band.map { shown.padded(firstHour: $0.axisStartHour, lastHour: $0.axisEndHour - 1) } ?? shown)
                        .opacity(hours == nil ? 0 : 1)
                        .accessibilityHidden(hours == nil)
                        .overlay { if hours == nil { hoursPlaceholder.viewTypeBoundary() } }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jpCardFace()
            .padding(.horizontal, JPSpace.m)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("spot.official.golden")
        }
    }

    /// 棒の場所: 待つ間は灰の骨組み、読めなかった回は1行（「もう一度」は下の写真の段にある）
    @ViewBuilder
    private var hoursPlaceholder: some View {
        if hoursUnread {
            Text(L("写真が多い時間を読み込めませんでした", "Couldn't load the busiest hours for photos"))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
        } else {
            RoundedRectangle(cornerRadius: JPRadius.s)
                .fill(WebTheme.surface4)
                .revealsLate()
                .accessibilityHidden(true)
        }
    }

    // MARK: - 今日の光

    @ViewBuilder
    private func lightRow(_ light: SpotShotHours.Light) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) { lightCells(light) }
        } else {
            HStack(alignment: .top, spacing: 8) { lightCells(light) }
        }
    }

    @ViewBuilder
    private func lightCells(_ light: SpotShotHours.Light) -> some View {
        lightCell(L("日の出", "Sunrise"), light.sunrise, glow: false)
        lightCell(L("夕焼け", "Sunset glow"), light.glow, glow: true)
        lightCell(L("日の入り", "Sunset"), light.sunset, glow: false)
    }

    private func lightCell(_ label: String, _ value: String, glow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
            Text(value)
                .font(JPFont.mono(17, medium: true, relativeTo: .body))
                .foregroundStyle(glow ? WebTheme.accent : WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 多く撮られた時間

    private func hoursChart(_ hours: SpotShotHours.Hours) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(hours.counts.enumerated()), id: \.offset) { index, count in
                    let peak = hours.peaks.contains(hours.firstHour + index)
                    UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2)
                        .fill(peak ? WebTheme.accent : Color.white.opacity(0.28))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(2, Self.chartHeight * SpotShotHours.barHeight(count, in: hours)))
                }
            }
            .frame(height: Self.chartHeight, alignment: .bottom)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            }
            .accessibilityHidden(true)
            HStack {
                ForEach(Array(SpotShotHours.axisLabels(hours).enumerated()), id: \.offset) { index, label in
                    if index > 0 { Spacer(minLength: 4) }
                    Text(label)
                }
            }
            .font(JPFont.mono(12, relativeTo: .caption))
            .foregroundStyle(WebTheme.text3)
            .accessibilityHidden(true)
            summary(hours)
                .padding(.top, 2)
                .accessibilityLabel(SpotShotHours.spoken(hours))
        }
    }

    /// 「多く撮られたのは 7時台 と 16時台（128枚から）」。山の時だけ真鍮の太字
    private func summary(_ hours: SpotShotHours.Hours) -> some View {
        var text = Text(L("多く撮られたのは ", "Most taken around "))
        for (index, hour) in hours.peaks.enumerated() {
            if index > 0 { text = text + Text(L(" と ", " and ")) }
            text = text + Text(SpotShotHours.hourLabel(hour)).bold().foregroundStyle(WebTheme.accent)
        }
        text = text + Text(L("（\(hours.total)枚から）", hours.total == 1 ? " (from 1 photo)" : " (from \(hours.total) photos)"))
            .font(JPFont.caption).foregroundStyle(WebTheme.text3)
        return text
            .font(JPFont.body)
            .foregroundStyle(WebTheme.foreground)
            .fixedSize(horizontal: false, vertical: true)
    }
}
