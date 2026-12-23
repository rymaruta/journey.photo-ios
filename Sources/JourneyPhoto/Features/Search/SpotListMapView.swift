import SwiftUI
import MapKit

/// 観光スポットの一覧の「地図で見る」の先（2026-12-22・`SpotListMap`）。見ていた一覧の観光スポットだけをピンで並べる。
///
/// - 上の帯に「冬に楽しめる　石川県　3件」。戻ると一覧はそのまま
/// - ピンは地図のタブと同じ印（`SpotMapMarker`）。押すと下にその観光スポットの行（一覧と同じ `PlaceSpotRow` と
///   「行きたい」の旗）が出て、行を押すと頁へ。もう一度ピンを押すと閉じる
/// - 数が多い一覧は、寄せるほど細かく出す（`SpotListMap.shown`）
/// - 右下の現在地は押したときだけ取る。位置は保存も送信もしない
struct SpotListMapView: View {

    let list: SpotListMap
    /// 観光スポットの頁に渡す索引と写真（一覧と同じ）
    let source: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var location = CurrentLocation()
    @State private var camera: MapCameraPosition
    @State private var frame: MapFraming.Frame?
    /// いま置いているピンと、間引いて隠れている所（か、初めの枠から外した所）があるか
    @State private var shown: [TripMapLasso.Dot] = []
    @State private var hidesSome = false
    @State private var selected: String?
    /// 詳細を重ねた行（索引だけの行は写真を持たない）
    @State private var details: [String: OfficialSpot] = [:]

    init(list: SpotListMap, source: [OfficialSpot], photos: [Photo], photosKnown: Bool) {
        self.list = list
        self.source = source
        self.photos = photos
        self.photosKnown = photosKnown
        _frame = State(initialValue: list.frame)
        _camera = State(initialValue: list.frame.map(Self.position) ?? .automatic)
    }

    var body: some View {
        map
            .overlay(alignment: .top) {
                notes
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.xs)
            }
            .overlay(alignment: .bottomTrailing) {
                locateButton
                    .padding(.trailing, JPSpace.gutter)
                    // Apple の地図の「リーガル」と重ねない
                    .padding(.bottom, JPSpace.xl)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { card }
            .webScreen()
            .navigationTitle(list.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { heading } }
            .task(id: DrawKey(frame: frame, selected: selected)) { await redraw() }
            .task(id: SpotDetailNeeds.key(detailNeeds)) { await loadDetails() }
            .onChange(of: location.state) { _, state in
                guard case .located(let latitude, let longitude) = state else { return }
                camera = Self.position(MapFraming.Frame(latitude: latitude, longitude: longitude,
                                                        latitudeSpan: 0.1, longitudeSpan: 0.1))
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("placeList.mapScreen")
    }

    private var heading: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) { headingTexts }
            VStack(spacing: 1) { headingTexts }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("placeList.mapTitle")
    }

    @ViewBuilder
    private var headingTexts: some View {
        Text(list.title)
            .font(JPFont.bodyEmphasis)
            .foregroundStyle(WebTheme.foreground)
            .lineLimit(1)
        Text(list.detail)
            .font(JPFont.caption.monospacedDigit())
            .foregroundStyle(WebTheme.text2)
            .lineLimit(1)
    }

    // MARK: - 地図

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(shown) { dot in
                Annotation(dot.place.name, coordinate: Self.coordinate(dot.coords)) { pin(dot) }
            }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            frame = MapFraming.Frame(latitude: context.region.center.latitude,
                                     longitude: context.region.center.longitude,
                                     latitudeSpan: context.region.span.latitudeDelta,
                                     longitudeSpan: context.region.span.longitudeDelta)
        }
    }

    private func pin(_ dot: TripMapLasso.Dot) -> some View {
        let isOn = selected == dot.id
        let photo = spot(dot.id)?.photo
        return Button {
            selected = isOn ? nil : dot.id
        } label: {
            SpotMapMarker(photoURL: photo?.smallURL, fallbackURL: photo?.smallFallbackURL)
                .selected(isOn)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dot.place.name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(L("押すと下に観光スポットを出します", "Double-tap to show this spot below"))
        .accessibilityIdentifier("placeList.mapPin")
    }

    private struct DrawKey: Equatable {
        let frame: MapFraming.Frame?
        let selected: String?
    }

    /// 地図が止まるたびに、置くピンを選び直す（多い一覧で重くならないよう、主スレッドの外で）
    private func redraw() async {
        guard let frame else { return }
        let list = list, dots = list.dots, keep = Set([selected].compactMap { $0 })
        let next = await OffMain.run {
            let pins = SpotListMap.shown(dots, in: frame, keep: keep)
            return (pins: pins, hides: SpotListMap.hidesSome(dots, shown: pins, in: frame) || list.leavesOut(in: frame))
        }
        guard !Task.isCancelled else { return }
        if shown != next.pins { shown = next.pins }
        hidesSome = next.hides
    }

    private static func coordinate(_ coords: Photo.Coords) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng)
    }

    private static func position(_ frame: MapFraming.Frame) -> MapCameraPosition {
        .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: frame.latitude, longitude: frame.longitude),
            span: MKCoordinateSpan(latitudeDelta: frame.latitudeSpan, longitudeDelta: frame.longitudeSpan)))
    }

    // MARK: - 詳細（ピンと下の行の写真）

    private func spot(_ id: String) -> OfficialSpot? { details[id] ?? list.spots[id] }

    /// 詳細を読む所。置いているピンが多い間（全国を引いて見ているとき）は読まない——全部の区分を読みに行くことになる。
    /// 押した所はいつでも読む
    private var detailNeeds: [OfficialSpot] {
        let ids = shown.count <= SpotListMap.limit ? shown.map(\.id) : []
        let wanted = ids + [selected].compactMap { $0 }.filter { !ids.contains($0) }
        return SpotDetailNeeds.indexOnly(wanted.compactMap(spot))
    }

    private func loadDetails() async {
        let needs = detailNeeds
        guard !needs.isEmpty else { return }
        let merged = await environment.spots.withDetails(needs, for: needs)
        guard !Task.isCancelled else { return }
        for spot in merged where !spot.isIndexOnly {
            details[SavedSpotsTrip.itemKey(.spot(spotId: spot.spotId, note: nil))] = spot
        }
    }

    // MARK: - 地図の上と下

    @ViewBuilder
    private var notes: some View {
        if let note = CurrentLocation.note(state: location.state, requestedByUser: location.requestedByUser) {
            MapLocationBand(note: note) { location.locate() }
        } else if list.dots.isEmpty {
            JPStateBand(kind: .empty(symbol: "mappin"),
                        title: L("地図に置ける観光スポットがありません", "None of these spots can be placed on the map"), skin: .glass)
        } else if hidesSome {
            noteCapsule(L("地図を寄せると、ほかの観光スポットも出ます", "Zoom in to see more spots"))
        } else if list.unplaced > 0 {
            noteCapsule(L("\(list.unplaced)件は場所が分からず、地図に出ていません",
                          list.unplaced == 1 ? "1 spot has no map location" : "\(list.unplaced) spots have no map location"))
        }
    }

    private func noteCapsule(_ text: String) -> some View {
        Text(text)
            .font(JPFont.footnote)
            .foregroundStyle(WebTheme.foreground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .jpGlass(in: Capsule())
            .allowsHitTesting(false)
    }

    private var locateButton: some View {
        Button { location.locate() } label: {
            Image(systemName: "location")
                .font(.system(size: WebTheme.toolbarIconSize, weight: .regular))
                .foregroundStyle(WebTheme.foreground)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .jpGlass(in: Circle())
        .accessibilityLabel(L("現在地へ", "Go to my location"))
        .accessibilityIdentifier("placeList.mapLocate")
    }

    /// 押したピンの行。黒地の札なので、旗は一覧と同じ真鍮
    @ViewBuilder
    private var card: some View {
        if let selected, let spot = spot(selected) {
            NavigationLink {
                OfficialSpotView(spot: spot, spots: source, photos: photos, photosKnown: photosKnown)
            } label: {
                PlaceSpotRow(spot: spot, abroad: list.abroad)
                    .padding(.horizontal, JPSpace.gutter)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("placeList.mapCard")
            .spotWishFlag(spot, inset: JPSpace.gutter)
            .padding(.vertical, JPSpace.xxs)
            .background(WebTheme.background, ignoresSafeAreaEdges: .bottom)
        }
    }
}
