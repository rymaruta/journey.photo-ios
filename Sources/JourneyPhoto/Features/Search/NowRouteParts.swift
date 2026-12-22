import SwiftUI

/// 近くの観光スポットの一覧の頭の行「いまから回る」。圏外では押せず、わけを同じ高さで出す
/// （保存と「旅のいま」に電波が要る。行を消すと一覧が上下に飛ぶ）
struct NowRouteEntryRow: View {
    let here: Photo.Coords
    let spots: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool

    @EnvironmentObject private var connectivity: Connectivity
    /// 今日の日の入り（分）。日の入りのあとは2行目の言葉を替える
    @State private var sunset: Int?
    @State private var minute = 0

    var body: some View {
        NavigationLink {
            NowRouteView(here: here, spots: spots, photos: photos, photosKnown: photosKnown)
        } label: {
            face
        }
        .buttonStyle(.plain)
        .disabled(connectivity.isOffline)
        .padding(.horizontal, JPSpace.gutter)
        .padding(.vertical, JPSpace.s)
        .onAppear {
            let input = NowRoute.input(here: here, at: Date(), zone: .current, wished: [])
            sunset = input.light?.sunset
            minute = input.now
        }
        .accessibilityIdentifier("placeList.now")
    }

    private var face: some View {
        HStack(spacing: JPSpace.s) {
            Image(systemName: "arrow.triangle.turn.up.right.diamond")
                .font(.system(size: 20))
                .foregroundStyle(WebTheme.text)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(NowRoute.entryTitle)
                    .font(JPFont.headline)
                    .foregroundStyle(WebTheme.text)
                Text(connectivity.isOffline ? NowRoute.entryOffline : NowRoute.entryLine(now: minute, sunset: sunset))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, JPSpace.s)
        .frame(minHeight: PlaceSpotRow.rowHeight)
        .background(WebTheme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: JPRadius.l))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l).strokeBorder(WebTheme.accent, lineWidth: JPStroke.hairline))
        .opacity(connectivity.isOffline ? 0.6 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 番号と線でつないだ場所の並び
struct NowRouteTimeline: View {
    let rows: [NowRoute.Row]
    /// 写真を重ねた観光スポット（`spotId` ごと）
    let detailed: [String: OfficialSpot]
    let spots: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool
    let onSwap: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                if let move = row.move { NowRouteMoveRow(text: move) }
                HStack(spacing: JPSpace.xxs) {
                    // 押すと観光スポットの頁（開いている時間を確かめる公式サイトは、そこから開ける）
                    NavigationLink {
                        OfficialSpotView(spot: shown(row), spots: spots, photos: photos, photosKnown: photosKnown)
                    } label: {
                        NowRouteStopRow(row: row, spot: shown(row))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nowRoute.stop")
                    swapButton(row)
                }
            }
        }
    }

    private func shown(_ row: NowRoute.Row) -> OfficialSpot { detailed[row.spot.spotId] ?? row.spot }

    private func swapButton(_ row: NowRoute.Row) -> some View {
        Button { onSwap(row.index) } label: {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 17))
                .foregroundStyle(WebTheme.text2)
                .webTappable()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NowRoute.swapLabel(row.spot.name))
        .accessibilityIdentifier("nowRoute.swap")
    }
}

/// 場所の行（番号、写真 64、名前、着く時刻）
private struct NowRouteStopRow: View {
    let row: NowRoute.Row
    let spot: OfficialSpot
    @Environment(\.dynamicTypeSize) private var typeSize

    static let numberSize: CGFloat = 24
    private static let photoSize: CGFloat = 64

    var body: some View {
        HStack(spacing: JPSpace.s) {
            Text("\(row.index + 1)")
                .font(JPFont.number(13, weight: .bold, relativeTo: .footnote))
                .foregroundStyle(WebTheme.accentText)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: Self.numberSize, height: Self.numberSize)
                .background(WebTheme.accent, in: Circle())
            photo
            VStack(alignment: .leading, spacing: 2) {
                Text(row.spot.name)
                    .font(JPFont.headline)
                    .foregroundStyle(WebTheme.text)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                arrive
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 76)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NowRoute.spoken(row))
    }

    /// 着く時刻と「夕日のころ」。移動の見込みで書き換わっても行の高さを変えないよう1行に収める。
    /// アクセシビリティの大きさでは切れるので、縦に並べて折り返す
    @ViewBuilder
    private var arrive: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) { arriveTexts }
                .fixedSize(horizontal: false, vertical: true)
        } else {
            HStack(spacing: JPSpace.xs) { arriveTexts }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private var arriveTexts: some View {
        Group {
            Text(NowRoute.arriveLine(row.arrive))
            if let note = row.note { Text(note) }
        }
        .font(JPFont.footnote.monospacedDigit())
        .foregroundStyle(WebTheme.accent)
    }

    private var photo: some View {
        Group {
            if let image = spot.photo {
                SpotThumbImage(image: image)
            } else {
                Image(systemName: "camera")
                    .font(.system(size: 20))
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .frame(width: Self.photoSize, height: Self.photoSize)
        .background(WebTheme.surface3)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
    }
}

/// 場所と場所の間（線と「歩いて約18分」）
private struct NowRouteMoveRow: View {
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Text(text)
            .font(JPFont.caption.monospacedDigit())
            .foregroundStyle(WebTheme.text3)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.6)
            .padding(.leading, NowRouteStopRow.numberSize + JPSpace.s)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            // 線は番号の丸の真下を通す
            .background(alignment: .leading) {
                Rectangle()
                    .fill(WebTheme.accent)
                    .frame(width: 2)
                    .frame(width: NowRouteStopRow.numberSize)
                    .accessibilityHidden(true)
            }
    }
}
