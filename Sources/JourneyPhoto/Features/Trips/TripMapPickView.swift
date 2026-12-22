import MapKit
import SwiftUI
import UIKit

/// 行き先の段の3つ目のタブ「地図で囲む」（2026-12-22・決まりは `TripMapLasso`、状態は `TripMapPickModel`）。
///
/// 地図を行きたい所に合わせて「囲む」を押し、指で輪を描くと、中の観光スポットが選ばれて点が真鍮に変わる。
/// - 地図が動くのは「囲む」を切っている間だけ（囲む間は、描く層が指を全部受ける）
/// - 点を押すと外れ、押し直すと戻る。もう一度囲むと足される。「やり直す」でここで選んだ分が消える
/// - 指で描けないときや読み上げのときは「見えている範囲の観光スポットを選ぶ」
///
/// 押す回数（能登の8か所）: 今は行きたい場所に1つずつ入れてから選ぶので16回あまり → タブ、囲む、輪の3回
struct TripMapPickView: View {

    @ObservedObject var trip: TripCreateModel
    @ObservedObject var map: TripMapPickModel
    let index: [OfficialSpot]
    /// 索引を読み終えたか（読めずに終わったときも真）
    let loaded: Bool
    let retry: () -> Void

    @EnvironmentObject private var wishlist: WishlistStore

    var body: some View {
        if loaded && index.isEmpty {
            ErrorBanner(title: L("観光スポットの一覧を読み込めませんでした", "Couldn't load photo spots"),
                        message: Labels.Common.checkConnection, retry: retry)
                .padding(.horizontal, JPSpace.gutter)
                .frame(maxHeight: .infinity, alignment: .top)
        } else {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                TripPickMap(trip: trip, map: map, wished: wishlist.spotIds)
                    .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
                    .overlay { if !isReady { MapPinSkeleton() } }
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
                    .layoutPriority(-1)
                // 送れない画面（指で描くので）なので、一番大きな文字でも地図の高さが残るように上限を置く
                TripMapPickStatus(count: trip.count,
                                  guide: TripMapLasso.guideLine(hasPicked: map.canClear(trip: trip),
                                                                isDrawing: map.isDrawing, note: map.note),
                                  isReady: isReady)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                TripMapPickControls(trip: trip, map: map, wished: wishlist.spotIds)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .disabled(!isReady)
                    .opacity(isReady ? 1 : TripStyle.disabledOpacity)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.bottom, JPSpace.s)
            // 索引の全部をなめるので主スレッドの外で作る
            .task(id: index.count) {
                guard !index.isEmpty else { return }
                let rows = index
                let dots = await OffMain.run { TripMapLasso.dots(rows) }
                guard !Task.isCancelled else { return }
                map.setDots(dots)
            }
        }
    }

    private var isReady: Bool { !map.dots.isEmpty }
}

// MARK: - 地図

/// 観光スポットの点が載った地図と、囲む間だけ重ねる描く層
private struct TripPickMap: View {

    @ObservedObject var trip: TripCreateModel
    @ObservedObject var map: TripMapPickModel
    let wished: Set<String>

    @State private var camera: MapCameraPosition
    /// 描いている点（`TripMapLasso.thinned`）
    @State private var shown: [TripMapLasso.Dot] = []

    private static let space = "tripMapPick.canvas"

    /// 前に見ていた所があればそこから（タブを替えて戻ったとき）
    init(trip: TripCreateModel, map: TripMapPickModel, wished: Set<String>) {
        self.trip = trip
        self.map = map
        self.wished = wished
        _camera = State(initialValue: Self.position(map.frame ?? TripMapLasso.japan))
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $camera) {
                ForEach(shown) { dot in
                    let isOn = trip.isSelected(dot.id)
                    Annotation(dot.place.name, coordinate: Self.coordinate(dot.coords), anchor: .center) {
                        TripPickDot(name: dot.place.name, region: dot.place.regionLabel, isOn: isOn) {
                            toggle(dot)
                        }
                    }
                    // 名前は選んだ点だけ（重なる字は地図が隠す）
                    .annotationTitles(isOn ? .automatic : .hidden)
                }
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                map.frame = MapFraming.Frame(latitude: context.region.center.latitude,
                                             longitude: context.region.center.longitude,
                                             latitudeSpan: context.region.span.latitudeDelta,
                                             longitudeSpan: context.region.span.longitudeDelta)
            }
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .named(Self.space))
                    .onEnded { tapped(at: $0.location, proxy: proxy) }
            )
            .overlay {
                if map.isDrawing {
                    TripLassoLayer(space: Self.space) { finished($0, proxy: proxy) }
                        .id(map.round)
                }
            }
        }
        .coordinateSpace(.named(Self.space))
        .task(id: map.dots.isEmpty) { place() }
        .task(id: DrawKey(frame: map.frame, dots: map.dots.count, selected: trip.selected, wished: wished.count)) {
            await redraw()
        }
    }

    /// 描く点を選び直す合図
    private struct DrawKey: Equatable {
        let frame: MapFraming.Frame?
        let dots: Int
        let selected: [String]
        let wished: Int
    }

    private static func coordinate(_ coords: Photo.Coords) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng)
    }

    /// 点が読めたら、1度だけ初めの範囲に合わせる
    private func place() {
        guard !map.dots.isEmpty, !map.isPlaced else { return }
        map.isPlaced = true
        let frame = TripMapLasso.startFrame(map.dots, selected: Set(trip.selected), wished: wished)
        map.frame = frame
        camera = Self.position(frame)
    }

    private static func position(_ frame: MapFraming.Frame) -> MapCameraPosition {
        .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: frame.latitude, longitude: frame.longitude),
            span: MKCoordinateSpan(latitudeDelta: frame.latitudeSpan, longitudeDelta: frame.longitudeSpan)))
    }

    private func redraw() async {
        guard let frame = map.frame, !map.dots.isEmpty else { return }
        let dots = map.dots, keep = Set(trip.selected).union(map.removed), wishKeys = wished
        let next = await OffMain.run { TripMapLasso.thinned(dots, in: frame, keep: keep, wished: wishKeys) }
        guard !Task.isCancelled else { return }
        shown = next
    }

    // MARK: 指

    /// 描き終えた。ほとんど動いていなければ、点を押したのと同じ
    private func finished(_ stroke: [CGPoint], proxy: MapProxy) {
        switch TripMapLasso.kind(of: stroke) {
        case .tap:
            if let point = stroke.first { tapped(at: point, proxy: proxy) }
        case .tooSmall:
            map.tooSmall()
            speak()
        case .loop:
            let loop = stroke.compactMap { point in
                proxy.convert(point, from: .named(Self.space)).map { CGPoint(x: $0.longitude, y: $0.latitude) }
            }
            map.select(inside: loop, trip: trip, wished: wished)
            speak()
        }
    }

    private func tapped(at point: CGPoint, proxy: MapProxy) {
        let points = shown.map { proxy.convert(Self.coordinate($0.coords), to: .named(Self.space)) }
        guard let at = TripMapLasso.nearest(to: point, in: points) else { return }
        toggle(shown[at])
    }

    private func toggle(_ dot: TripMapLasso.Dot) {
        map.toggle(dot, trip: trip)
        speak()
    }

    private func speak() { TripMapPickSpeech.post(trip: trip, map: map) }
}

/// 観光スポットの点。選ぶ前は小さい灰、選ぶと真鍮（地図の上の印は真鍮・owner の好み）。
/// 押すのは地図の側で受ける（点が小さく込み合うので、一番近い点を選ぶ）。読み上げでは1つずつ押せる
private struct TripPickDot: View {
    let name: String
    let region: String?
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Circle()
            .fill(isOn ? WebTheme.accent : WebTheme.text3)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.7), lineWidth: isOn ? JPStroke.emphasis : JPStroke.hairline))
            .frame(width: isOn ? 18 : 11, height: isOn ? 18 : 11)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([name, region].compactMap { $0 }.joined(separator: L("、", ", ")))
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint(isOn ? L("押すと外します", "Tap to deselect") : L("押すと選びます", "Tap to select"))
            .accessibilityAction { toggle() }
    }
}

/// 囲む間だけ地図に重ねる層。**指を全部受けるので、下の地図は動かない。**
/// 指の跡はこの層だけが持つ（1点ごとに地図を描き直さない）。描き終えた輪は、次に描き始めるまで残す
private struct TripLassoLayer: View {
    let space: String
    let finish: ([CGPoint]) -> Void

    @State private var stroke: [CGPoint] = []
    /// いまの指が触れた位置。離したら nil。電話などで途中で切れた（離した知らせが来ない）ときも、次の指は位置が違うので描き直しになる
    @State private var origin: CGPoint?

    var body: some View {
        ZStack {
            Color.black.opacity(0.12)
            if TripMapLasso.kind(of: stroke) != .tap {
                line.fill(WebTheme.accent.opacity(0.14))
                line.stroke(WebTheme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                .onChanged { value in
                    if origin != value.startLocation {
                        origin = value.startLocation
                        stroke = [value.startLocation]
                    }
                    if TripMapLasso.extends(stroke, with: value.location) { stroke.append(value.location) }
                }
                .onEnded { _ in
                    origin = nil
                    finish(stroke)
                }
        )
        // 読み上げでは描けないので、下の「見えている範囲の観光スポットを選ぶ」と点の1つずつを使う
        .accessibilityHidden(true)
    }

    /// 指の跡。描き終えたら閉じる
    private var line: Path {
        Path { path in
            guard let first = stroke.first else { return }
            path.move(to: first)
            for point in stroke.dropFirst() { path.addLine(to: point) }
            if origin == nil { path.closeSubpath() }
        }
    }
}

// MARK: - 地図の下

/// 「8か所、2日でちょうどよさそう」と、次にすることか知らせの1行
private struct TripMapPickStatus: View {
    let count: Int
    let guide: String
    let isReady: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if isReady {
                // 選ぶ前も同じ高さを取る（選んだ瞬間に地図が縮まない）
                Text(count > 0 ? TripMapLasso.countLine(count) : L("まだ選んでいません", "Nothing picked yet"))
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(count > 0 ? WebTheme.foreground : WebTheme.text2)
                Text(guide)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
            } else {
                Text(TripMapLasso.loadingLine)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text2)
                Text(verbatim: " ")
                    .font(JPFont.footnote)
                    .accessibilityHidden(true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tripCreate.map.status")
    }
}

private struct TripMapPickControls: View {
    @ObservedObject var trip: TripCreateModel
    @ObservedObject var map: TripMapPickModel
    let wished: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: JPSpace.xs) { buttons }
                VStack(spacing: JPSpace.xs) { buttons }
            }
            Button {
                map.selectVisible(trip: trip, wished: wished)
                TripMapPickSpeech.post(trip: trip, map: map)
            } label: {
                Text(TripMapLasso.visibleTitle)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tripCreate.map.visible")
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button { map.isDrawing.toggle() } label: {
            Label(map.isDrawing ? TripMapLasso.moveTitle : TripMapLasso.drawTitle,
                  systemImage: map.isDrawing ? "hand.draw" : "lasso")
                .jpOutlineButton(.regular, fullWidth: true)
        }
        .buttonStyle(.plain)
        .accessibilityHint(map.isDrawing ? L("地図を動かせるようにします", "Lets you move the map")
                                         : L("指で輪を描いて選べるようにします", "Lets you circle spots with your finger"))
        .accessibilityIdentifier("tripCreate.map.draw")
        Button { map.clear(trip: trip) } label: {
            Text(TripMapLasso.clearTitle)
                .jpOutlineButton(.regular, fullWidth: true)
        }
        .buttonStyle(.plain)
        .disabled(!map.canClear(trip: trip))
        .opacity(map.canClear(trip: trip) ? 1 : TripStyle.disabledOpacity)
        .accessibilityIdentifier("tripCreate.map.clear")
    }
}

/// 選んだ結果を読み上げる（焦点は動かさない）
@MainActor
private enum TripMapPickSpeech {
    static func post(trip: TripCreateModel, map: TripMapPickModel) {
        let count = trip.count > 0 ? TripMapLasso.countLine(trip.count) : nil
        let text = [map.note?.text, count].compactMap { $0 }.joined(separator: L("。", ". "))
        guard !text.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }
}
