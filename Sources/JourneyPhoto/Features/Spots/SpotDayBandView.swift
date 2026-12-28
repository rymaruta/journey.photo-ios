import SwiftUI

/// 「おすすめの時間」の札の **1日の光の帯**（頁29 案1・2026-12-16）。中身は `SpotDayBand`。
///
/// - 上に1行「夕方のゴールデンアワーまで あと34分」。帯の上の白い線が今。どちらも分ごとに描き直す（`TimelineView`）
/// - 帯の色: ゴールデンアワーは真鍮（黒地の札の上）、ブルーアワーは青、昼は白 16%、夜は白 5%
/// - 日の出と日の入りの時刻と、色の見本は、下の時刻の表（`SpotLightTimes`）にだけ出す（同じ時刻を2度出さない・2026-12-29）
/// - 帯は絵なので読み上げない。代わりに上の1行と、下の表を読む
/// - 2026-12-19（頁40 案2「着く頃の光」）: 車の所要時間（`travelSeconds`）が分かれば、帯の下に
///   「いま出ると 16:42 に着きます」と光との前後の一文（`SpotArrival`）、帯の上の着く時刻に真鍮の輪。
///   分ごとに「いま」から数え直す。出せない日（夜、着くのが明日、所要時間が無い）は何も足さない
struct SpotDayBandView: View {
    let band: SpotDayBand
    var travelSeconds: Int? = nil
    /// 所要時間を聞いている最中か（その間は行の骨組みを出し、届いてから下の中身が押し下がらないようにする）
    var arrivalPending = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 着く頃の行と輪が出たか（出るときの動き。視差効果を減らす設定では動かさない）
    @State private var arrivalShown = false

    /// 帯の高さ（板 29b の 30）
    static let bandHeight: CGFloat = 30
    /// 今の線が帯の上下にはみ出す長さ
    static let nowOverhang: CGFloat = 4
    /// ブルーアワーの青（帯の中だけの色。文字には使わない）
    static let blue = Color(red: 0.17, green: 0.27, blue: 0.47)
    /// 着く時刻の輪（板 40d の 12pt・真鍮 2pt の縁・黒の中）
    static let arrivalRing: CGFloat = 12

    var body: some View {
        TimelineView(.everyMinute) { context in
            let date = StoreDemo.lightNow(context.date)
            let now = band.minute(of: date)
            let arrival = SpotArrival.line(band: band, now: date, travelSeconds: travelSeconds)
            VStack(alignment: .leading, spacing: 8) {
                if let now, let status = band.status(at: now) {
                    Text(status)
                        .font(JPFont.body.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("spot.golden.status")
                }
                bar(now: now, arrival: arrival?.minute)
                    .accessibilityHidden(true)
                if let arrival {
                    arrivalRow(arrival)
                } else if arrivalPending, let now, let last = band.phases.last, now < last.end {
                    arrivalSkeleton
                }
            }
            // 所要時間が届いたら、輪と行をそっと出す（視差効果を減らす設定では動かさずに出す）
            .onChange(of: arrival != nil, initial: true) { _, shown in
                if reduceMotion { arrivalShown = shown } else {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { arrivalShown = shown }
                }
            }
        }
    }

    // MARK: - 帯

    private func color(_ kind: SpotDayBand.Kind) -> Color {
        switch kind {
        case .golden: return WebTheme.accent
        case .blue: return Self.blue
        case .day: return Color.white.opacity(0.16)
        case .night: return Color.white.opacity(0.05)
        }
    }

    private func bar(now: Int?, arrival: Int?) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .topLeading) {
                ForEach(Array(band.segments.enumerated()), id: \.offset) { _, segment in
                    Rectangle()
                        .fill(color(segment.kind))
                        .frame(width: max(0, width * (band.fraction(segment.end) - band.fraction(segment.start))),
                               height: Self.bandHeight)
                        .offset(x: width * band.fraction(segment.start))
                }
            }
            .frame(width: width, height: Self.bandHeight, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(alignment: .topLeading) {
                if let now, band.showsNow(now) {
                    Capsule()
                        .fill(Color.white)
                        .frame(width: 2, height: Self.bandHeight + Self.nowOverhang * 2)
                        .shadow(color: .black.opacity(0.6), radius: 1.5)
                        .offset(x: width * band.fraction(now) - 1, y: -Self.nowOverhang)
                }
            }
            .overlay(alignment: .topLeading) {
                // 着く時刻の輪（帯の中だけ）。今の線より上に重ねる
                if let arrival, band.showsNow(arrival) {
                    Circle()
                        .fill(Color.black)
                        .overlay(Circle().strokeBorder(WebTheme.accent, lineWidth: 2))
                        .frame(width: Self.arrivalRing, height: Self.arrivalRing)
                        .scaleEffect(arrivalShown ? 1 : 0.4)
                        .opacity(arrivalShown ? 1 : 0)
                        .offset(x: width * band.fraction(arrival) - Self.arrivalRing / 2,
                                y: (Self.bandHeight - Self.arrivalRing) / 2)
                }
            }
        }
        .frame(height: Self.bandHeight)
        .padding(.vertical, Self.nowOverhang)
    }

    // MARK: - 着く頃の光（頁40 案2）

    /// 帯の下の行: 車の印（真鍮）と「いま出ると 16:42 に着きます」、その下に光との前後の一文。上に細い線
    private func arrivalRow(_ arrival: SpotArrival.Line) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "car")
                .font(.system(size: 18))
                .foregroundStyle(WebTheme.accent)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                (Text(L("いま出ると ", "Leave now and arrive at "))
                    + Text(arrival.time).font(JPFont.number(15, weight: .semibold, relativeTo: .subheadline))
                    + Text(L(" に着きます", "")))
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.foreground)
                Text(arrival.detail)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.top, 10)
        .overlay(alignment: .top) {
            Rectangle().fill(WebTheme.hairline).frame(height: 1)
        }
        .opacity(arrivalShown ? 1 : 0)
        .offset(y: arrivalShown || reduceMotion ? 0 : 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(arrival.spoken)
        .accessibilityIdentifier("spot.golden.arrival")
    }

    /// 着く頃の行の骨組み（同じ字・同じ並びで高さを取り、字の代わりに灰の棒）
    private var arrivalSkeleton: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "car")
                .font(.system(size: 18))
                .foregroundStyle(WebTheme.text3)
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                skeletonLine(L("いま出ると 00:00 に着きます", "Leave now and arrive at 00:00"), font: JPFont.body)
                skeletonLine(L("日の入りの00分前。夕焼けの光に間に合います", "00 min before sunset. In time for the glow"),
                             font: JPFont.footnote)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 10)
        .overlay(alignment: .top) {
            Rectangle().fill(WebTheme.hairline).frame(height: 1)
        }
        .accessibilityHidden(true)
    }

    private func skeletonLine(_ text: String, font: Font) -> some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .foregroundStyle(Color.clear)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)))
    }
}
