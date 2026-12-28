import SwiftUI

/// 観光スポットの頁の「おすすめの時間」の札。**光のことは頁の中でこの1つだけ**（2026-12-29）。
/// 前は「撮影に向く時間帯」の札と、紹介文や写真のあとの「おすすめの時間」の節に分かれ、同じ日の出と日の入りを2度出していた。
///
/// 上から:
/// - 今日の**光の帯**（`SpotDayBandView`・頁29 案1）と「〜まで あと34分」「いま出ると 16:42 に着きます」（頁40 案2）。
///   開いてすぐ見えるよう、いちばん上に置く。帯を作れない日（白夜、極夜の前後）は出さない
/// - **日付を送れる朝と夕の時刻**（`SpotLightTimes`）。旅行プランの日程から開いたときは旅の日で始まる（帯は今日のまま）
/// - 写真が多く撮られた時間の棒（`SpotShotHours`）。時刻の分かる写真が10枚以上あるときだけ。山の2本だけ真鍮、
///   ほかは白 28%。帯のある日は帯と同じ目盛り。遅れて届く物なので最後に置き、上を動かさない
struct SpotGoldenCard: View {
    /// 座標のある場所。無ければ時刻を出さない（棒だけ）
    let place: SpotLight.Place?
    var planDay: SpotLight.PlanDay? = nil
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

    /// 自分で送った日（今日から何日ずらしたか・その土地の暦）。送る前は nil
    @State private var pickedOffset: Int? = nil

    /// 棒の高さ（板の 64pt）
    static let chartHeight: CGFloat = 64

    /// 見ている日。送る前は、旅行プランの日程から開いたならその旅の日、それ以外は今日
    private var offset: Int {
        pickedOffset ?? SpotLight.startOffset(for: planDay, country: place?.country, timeZone: place?.timeZone,
                                              now: StoreDemo.lightNow(Date()))
    }

    var body: some View {
        let offset = self.offset
        let sheet = place.flatMap { SpotLight.sheet($0, offset: offset, now: StoreDemo.lightNow(Date())) }
        if sheet != nil || hours != nil {
            VStack(alignment: .leading, spacing: 10) {
                Text(eyebrow: L("おすすめの時間", "Best light"))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityAddTraits(.isHeader)
                if let sheet {
                    if let band {
                        SpotDayBandView(band: band, travelSeconds: travelSeconds, arrivalPending: travelPending)
                        JPCardDivider()
                    }
                    SpotLightTimes(sheet: sheet, offset: offset, planDay: planDay, pickedOffset: $pickedOffset)
                }
                if let shown = hours ?? expectedHours {
                    if sheet != nil { JPCardDivider() }
                    hoursChart(band.map { shown.padded(firstHour: $0.axisStartHour, lastHour: $0.axisEndHour - 1) } ?? shown)
                        .opacity(hours == nil ? 0 : 1)
                        .accessibilityHidden(hours == nil)
                        .overlay { if hours == nil { hoursPlaceholder.viewTypeBoundary() } }
                        .viewTypeBoundary()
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

extension SpotGoldenCard {
    /// `ScreenTypeStackTests` が深さを測る部品（`OfficialSpotView.typeSegments` に並べる）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = SpotGoldenCard
        typealias D = ViewTypeDepth
        return [
            ("SpotGoldenCard.body", V.Body.self),
            ("SpotGoldenCard.hoursPlaceholder", D.type { (v: V) in v.hoursPlaceholder }),
            ("SpotGoldenCard.hoursChart", D.type { (v: V, h: SpotShotHours.Hours) in v.hoursChart(h) }),
            ("SpotDayBandView.body", SpotDayBandView.Body.self),
        ]
    }
}
