import SwiftUI
import MapKit

/// 経路の画面の地図。現在地、行き先、道すじ（無ければ2点を結ぶ点線）の全体を枠に入れる（`SpotRouteFrame`）
struct SpotRouteMap: View {

    @ObservedObject var model: SpotRouteModel
    let canvas: SpotRouteFrame.Canvas

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var camera: MapCameraPosition = .automatic
    @State private var labelSize = CGSize(width: 90, height: 18)
    /// 道すじと点線（`body` のたびに作り直さない）
    @State private var drawn = Drawn()

    private struct Drawn {
        var road: [CLLocationCoordinate2D] = []
        var straight: [CLLocationCoordinate2D] = []
    }

    /// 枠と線を作り直す合図
    private struct Key: Equatable {
        let destination: Photo.Coords
        let origin: Photo.Coords?
        let mode: SpotRoute.Mode?
        let hasLine: Bool
        let showsStraight: Bool
        let canvas: SpotRouteFrame.Canvas
        let labelSize: CGSize
    }

    private var key: Key {
        Key(destination: model.destination, origin: model.origin, mode: model.selected, hasLine: model.line != nil,
            showsStraight: model.showsStraightLine, canvas: canvas, labelSize: labelSize)
    }

    var body: some View {
        Map(position: $camera) {
            if model.fixture == nil {
                // 許可があるときだけ MapKit が描く青い点（ここでは尋ねない）
                UserAnnotation()
            }
            if let origin = fixtureOrigin {
                Annotation("", coordinate: Self.coordinate(origin), anchor: .center) { here }
            }
            if !drawn.road.isEmpty {
                MapPolyline(coordinates: drawn.road)
                    .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: drawn.road)
                    .stroke(WebTheme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if !drawn.straight.isEmpty {
                MapPolyline(coordinates: drawn.straight, contourStyle: .geodesic)
                    .stroke(WebTheme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [1, 8]))
            }
            Annotation("", coordinate: Self.coordinate(model.destination), anchor: .center) { pin }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls {
            // 指で回したときの方位磁針は出さない（右上には何も置かない）
            MapCompass().mapControlVisibility(.hidden)
        }
        .onChange(of: key, initial: true) { old, new in
            draw()
            frame(animated: old.canvas == new.canvas && old.origin != nil)
        }
    }

    private var fixtureOrigin: Photo.Coords? { model.fixture == nil ? nil : model.origin }

    private func draw() {
        let road = model.line?.points ?? []
        drawn.road = road.map(Self.coordinate)
        drawn.straight = road.isEmpty ? straight.map(Self.coordinate) : []
    }

    /// 2点を結ぶ点線。ほかの手段の道すじがもう引けていれば、その始まりから引く（`origin` は km 級で、青い点とずれる）
    private var straight: [Photo.Coords] {
        guard model.showsStraightLine, let origin = model.origin else { return [] }
        let start = SpotRoute.modes.compactMap { model.results.lines[$0]?.points.first }.first ?? origin
        return SpotRouteFrame.straight(from: start, to: model.destination)
    }

    private func frame(animated: Bool) {
        var canvas = self.canvas
        canvas.labelWidth = labelSize.width
        canvas.labelHeight = labelSize.height
        let line = model.line?.points ?? straight
        guard let rect = SpotRouteFrame.rect(destination: model.destination, origin: line.first ?? model.origin, line: line,
                                             canvas: canvas) else { return }
        let world = MKMapSize.world
        let next = MapCameraPosition.rect(MKMapRect(
            origin: MKMapPoint(x: rect.x * world.width, y: rect.y * world.height),
            size: MKMapSize(width: rect.width * world.width, height: rect.height * world.height)))
        withAnimation(animated && !reduceMotion ? .easeInOut(duration: 0.35) : nil) { camera = next }
    }

    /// 行き先: 白い丸の中に黒、その上に名前
    private var pin: some View {
        Circle()
            .fill(Color.black)
            .frame(width: 9, height: 9)
            .frame(width: SpotRouteFrame.pinRadius * 2, height: SpotRouteFrame.pinRadius * 2)
            .background(Color.white, in: Circle())
            .overlay(alignment: .bottom) {
                Text(model.target.name)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .jpPhotoTextShadow()
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { labelSize = $0 }
                    .frame(width: 180)
                    .offset(y: -(SpotRouteFrame.pinRadius * 2 + SpotRouteFrame.labelGap))
            }
            // 地図は狭いので、名前の字はここまでで止める（下の文字は止めない）
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("行き先: \(model.target.name)", "Destination: \(model.target.name)"))
    }

    /// 見本の現在地の点（本物は `UserAnnotation`）
    private var here: some View {
        Circle()
            .fill(WebTheme.location)
            .frame(width: 16, height: 16)
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 3).frame(width: 22, height: 22))
            .accessibilityHidden(true)
    }

    private static func coordinate(_ c: Photo.Coords) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng)
    }
}
