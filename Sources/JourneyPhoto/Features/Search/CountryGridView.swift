import SwiftUI

/// 「海外の国と地域」の画面（2026-12-23 owner「海外の国と地域充実させたいね。国旗もつけたい」）。
/// 探すの「場所から探す」の「海外の国と地域から選ぶ」から開く（47都道府県の中には入れない・札 #1057）。
///
/// - 地域（`WorldRegions`）ごとに国の札（`CountryTile`・2列）。上のチップで地域へ跳ぶ（47都道府県と同じ `JumpList`）
/// - 札の写真は国の代表の観光スポット（`CountryCover`）。**見える所だけ**その国の詳細を読む（`CountryCoverHolder`）
/// - 押すとその国の一覧（`PlaceSpotListView` の `.country`）
///
/// 前は、国ごとにたたんだ長い一覧（全国の一覧と同じ画面の海外だけの版）だった
struct CountryGridView: View {

    let spots: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var index = SpotIndexHolder()
    @StateObject private var covers = CountryCoverHolder()
    /// 索引が替わったときだけ、主スレッドの外で作る。作る前は nil
    @State private var tally: CountryTally?

    /// 開いている国の一覧の箱（押した時だけ立つ・`PageBox`）
    @State private var opened: PageBox<SpotDestination>?

    private var source: [OfficialSpot] { index.spots ?? spots }
    /// 開く先へ渡す索引と写真（今の値）
    private var pageInput: SpotPageInput { SpotPageInput(spots: source, photos: photos, photosKnown: photosKnown) }

    var body: some View {
        let _ = PlaceListProbe.shared.hit(.countries)
        let _ = PerfChangeLog.note(Self.self)
        let areas = tally?.areas ?? []
        JumpList(items: areas.map { JumpItem(id: $0.id, title: $0.title) }, name: "countries",
                 spokenBar: L("地域へ移動", "Go to region"), fill: .brass) {
            header
            state
        } content: {
            ForEach(areas) { area in
                JumpSection(id: area.id) {
                    JumpSectionTitle(title: area.title, count: CountryText.count(area.count))
                    CountryTileGrid {
                        ForEach(area.rows) { row in
                            CountryTileLink(row: row, covers: covers) {
                                opened = .opening(.list(.country(row.country)), over: opened, with: pageInput)
                            }
                        }
                    }
                }
            }
            HStack {
                Spacer()
                PlaceCoverCreditsButton(credits: covers.credits(tally?.rows ?? []))
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.l)
        }
        .webScreen()
        .navigationTitle(L("海外の国と地域", "Countries and regions"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) }
        }
        // 行き先はここに1つだけ（札の並びは画面に出た分だけ作るので、その中には置かない）
        .boxedDestination(item: $opened, input: pageInput)
        .task { if spots.isEmpty { await index.load(environment: environment) } }
        .task(id: "\(index.generation)|\(spots.count)") {
            let rows = source
            guard !rows.isEmpty else { return }
            let next = await OffMain.run { CountryTally(rows) }
            guard !Task.isCancelled else { return }
            tally = next
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("海外の国と地域", "Countries and regions"))
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            // 数がまだ分からない間は数を出さない（0件と読めないように）
            if let tally, tally.total > 0 {
                Text(CountryText.summary(countries: tally.countryCount, spots: tally.total))
                    .font(JPFont.footnote.monospacedDigit())
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xxs)
        .padding(.bottom, JPSpace.xs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("countries.header")
    }

    /// 読めなかった・読み込み中・0件
    @ViewBuilder
    private var state: some View {
        if source.isEmpty && index.failed {
            ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection, isBusy: index.loading) {
                Task { await index.load(environment: environment, force: true) }
            }
            .padding(.top, JPSpace.s)
            .accessibilityIdentifier("countries.retry")
        } else if tally == nil {
            JPLoadingState(kind: .places)
        } else if tally?.areas.isEmpty == true {
            EmptyState(icon: "globe", title: L("まだ観光スポットがありません", "No spots yet"),
                       message: L("海外の観光スポットは順に増やしています。", "We're adding spots outside Japan over time."))
        }
    }
}

/// 国の札の写真。**見えた札の分だけ**、代表の観光スポットの詳細（写真の出どころ）を読む
@MainActor
final class CountryCoverHolder: ObservableObject {
    @Published private(set) var images: [String: SpotImage] = [:]
    /// 写真が取れなかった代表（圏外など）。札は国旗だけにする。また見えたら取り直す
    @Published private(set) var missing: Set<String> = []

    func load(_ spot: OfficialSpot?, from service: OfficialSpotService) async {
        guard let spot, images[spot.spotId] == nil else { return }
        var photo = spot.photo
        if photo == nil { photo = await service.withDetails([spot], for: [spot]).first?.photo }
        guard !Task.isCancelled else { return }
        if let photo {
            images[spot.spotId] = photo
            missing.remove(spot.spotId)
        } else {
            missing.insert(spot.spotId)
        }
    }

    /// 出している写真の出典（並んでいる順）
    func credits(_ rows: [CountryTally.Row]) -> [PhotoCredit] {
        rows.compactMap(\.cover).compactMap { spot in images[spot.spotId].map { PhotoCredit(spot: spot, image: $0) } }
    }
}

/// 押すとその国の一覧を開く札
struct CountryTileLink: View {
    let row: CountryTally.Row
    @ObservedObject var covers: CountryCoverHolder
    let open: () -> Void

    @EnvironmentObject private var environment: AppEnvironment

    private var art: CountryTile.Art {
        guard let cover = row.cover else { return .flag }
        if let image = covers.images[cover.spotId] { return .photo(image) }
        return covers.missing.contains(cover.spotId) ? .flag : .loading
    }

    var body: some View {
        Button(action: open) {
            CountryTile(row: row, art: art)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("countries.tile.\(row.country)")
        .task(id: row.cover?.spotId) { await covers.load(row.cover, from: environment.spots) }
    }
}

/// 国の札: 写真（角 14）の下に、国旗、国の名前、数。**写真の上には何も置かない**（2026-12-23 owner の絵）
struct CountryTile: View {

    enum Art: Equatable {
        case photo(SpotImage)
        /// 写真の出どころを読んでいる間（地だけ。国旗から写真へ替わって見えないように）
        case loading
        /// 写真の無い国・取れなかったとき（地の真ん中に国旗）
        case flag
    }

    let row: CountryTally.Row
    let art: Art

    /// 写真の縦横の比（絵の 173×118）
    nonisolated static let aspect: CGFloat = 173.0 / 118.0

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Color.clear
                .aspectRatio(Self.aspect, contentMode: .fit)
                .overlay {
                    switch art {
                    case .photo(let image):
                        SpotThumbImage(image: image)
                    case .loading:
                        WebTheme.surface3
                    case .flag:
                        ZStack {
                            WebTheme.surface3
                            CountryFlagImage(country: row.country, width: 72)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                .overlay {
                    RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline)
                }
            HStack(spacing: JPSpace.xs) {
                CountryFlagImage(country: row.country, width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.country)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(CountryText.count(row.count))
                        .font(JPFont.caption.monospacedDigit())
                        .foregroundStyle(WebTheme.text3)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CountryText.spoken(row))
        .accessibilityAddTraits(.isButton)
    }
}

/// 国の札を2列に並べる（いちばん大きい文字の組では1列にして、国の名前を切らない）
struct CountryTileGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    nonisolated static func columns(for size: DynamicTypeSize) -> Int { size.isAccessibilitySize ? 1 : 2 }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: JPSpace.s, alignment: .top),
                                 count: Self.columns(for: typeSize)),
                  alignment: .leading, spacing: JPSpace.l) {
            content()
        }
        .padding(.horizontal, JPSpace.gutter)
    }
}

/// 国旗（4:3・角を少し丸める・黒地で見えるように細い縁）。飾りなので読み上げない。表に無い国は地球の印
struct CountryFlagImage: View {
    let country: String
    let width: CGFloat

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: width / 9) }

    var body: some View {
        Group {
            if let asset = CountryTable.flagAsset(country) {
                Image(asset).resizable()
            } else {
                Image(systemName: "globe")
                    .font(.system(size: width / 2))
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .frame(width: width, height: width * 3 / 4)
        .background(WebTheme.surface4)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.2), lineWidth: JPStroke.hairline) }
        .accessibilityHidden(true)
    }
}
