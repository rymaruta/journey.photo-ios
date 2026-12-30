// MapKit の模型。
import Foundation
import SwiftUI
import UIKit
// `CLLocationCoordinate2D` は CoreLocation の型。本物も MapKit を読めば
// 透けて見えるので、同じ見え方にしておく
@_exported import CoreLocation

/// **地図の中身は `View` ではなく `MapContent`。** 本物と同じ形にしておく。
public protocol MapContent {}

public struct Map: View {
    public init<C: MapContent>(@MapContentBuilder content: () -> C) {}
    /// 見ている場所を持たせる版（初期表示を写真に合わせるのに使う）
    public init<C: MapContent>(position: Binding<MapCameraPosition>,
                               @MapContentBuilder content: () -> C) {}
    /// 操作部品（方位磁針など）を地図の外に置く版（iOS 17）
    public init<C: MapContent>(position: Binding<MapCameraPosition>, scope: Namespace.ID,
                               @MapContentBuilder content: () -> C) {}
    /// Apple の地点を押して選ぶ版（iOS 18・`MapSelection`）
    public init<V: Hashable, C: MapContent>(position: Binding<MapCameraPosition>,
                                            selection: Binding<MapSelection<V>?>,
                                            scope: Namespace.ID? = nil,
                                            @MapContentBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}

/// 地図の座標と画面の座標を行き来する（本物と同じ形・iOS 17）。`MapReader` の中で受け取る
public struct MapProxy {
    public func convert(_ coordinate: CLLocationCoordinate2D, to space: NamedCoordinateSpace) -> CGPoint? { nil }
    public func convert(_ point: CGPoint, from space: NamedCoordinateSpace) -> CLLocationCoordinate2D? { nil }
}

/// 中の地図の `MapProxy` を渡す（本物と同じ形・iOS 17）
public struct MapReader<Content: View>: View {
    public init(@ViewBuilder content: @escaping (MapProxy) -> Content) {}
    public var body: Never { fatalError("模型") }
}

/// 地図を見るカメラ（iOS 17）。長さは m、向きと傾きは度
public struct MapCamera {
    public var centerCoordinate: CLLocationCoordinate2D
    public var distance: Double
    public var heading: Double
    public var pitch: Double
    public init(centerCoordinate: CLLocationCoordinate2D, distance: Double, heading: Double = 0, pitch: Double = 0) {
        self.centerCoordinate = centerCoordinate
        self.distance = distance
        self.heading = heading
        self.pitch = pitch
    }
}

/// 地図の絵の種類（iOS 17）。`imagery`（空からの写真）と `standard`（ふつうの地図）
public struct MapStyle {
    public struct Elevation {
        public static let automatic = Elevation()
        public static let flat = Elevation()
        public static let realistic = Elevation()
    }
    public struct StandardEmphasis {
        public static let automatic = StandardEmphasis()
        public static let muted = StandardEmphasis()
    }
    public struct PointOfInterestCategories {
        public static let all = PointOfInterestCategories()
        public static let excludingAll = PointOfInterestCategories()
    }
    public static func standard(elevation: Elevation = .automatic, emphasis: StandardEmphasis = .automatic,
                                pointsOfInterest: PointOfInterestCategories = .all, showsTraffic: Bool = false) -> MapStyle { MapStyle() }
    public static func imagery(elevation: Elevation = .automatic) -> MapStyle { MapStyle() }
}

/// 地図がどこを見ているか。
public struct MapCameraPosition {
    public static let automatic = MapCameraPosition()
    public static func region(_ region: MKCoordinateRegion) -> MapCameraPosition { MapCameraPosition() }
    /// 平面の地図の範囲を見る（iOS 17）
    public static func rect(_ rect: MKMapRect) -> MapCameraPosition { MapCameraPosition() }
    /// 見る真ん中・長さ・向き・傾きを決めて見る（iOS 17）
    public static func camera(_ camera: MapCamera) -> MapCameraPosition { MapCameraPosition() }
    /// 自分の位置を追う（iOS 17）。`followsHeading` で向きにも合わせて地図を回す
    public static func userLocation(followsHeading: Bool = false,
                                    fallback: MapCameraPosition) -> MapCameraPosition {
        MapCameraPosition()
    }
    /// 本物は利用者が地図を動かすと false に戻る
    public var followsUserLocation: Bool { false }
    public var followsUserHeading: Bool { false }
    /// 利用者が指で動かした位置か（iOS 17）。こちらが入れた位置なら false
    public var positionedByUser: Bool { false }
    /// 自分の位置が取れないときに代わりに見る所
    public var fallbackPosition: MapCameraPosition? { nil }
}

/// `onMapCameraChange` が知らせる頻度。**動かし終わったとき**（`.onEnd`）だけを
/// 使う——動かすたびに絞ると「消えた」に見える
public enum MapCameraUpdateFrequency {
    case continuous, onEnd
}

/// カメラが動いたときに渡ってくるもの。本物は `camera` / `rect` も持つが、
/// 使う `region` だけを写している
public struct MapCameraUpdateContext {
    public let region: MKCoordinateRegion
}

/// 本物は MapKit が `View` に生やしている iOS 17 の口
extension View {
    public func onMapCameraChange(frequency: MapCameraUpdateFrequency = .onEnd,
                                  _ action: @escaping (MapCameraUpdateContext) -> Void)
        -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    public func mapStyle(_ style: MapStyle) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// カメラをキーフレームで動かす（iOS 17）。`trigger` が替わると始まり、指で動かすと外れる
    public func mapCameraKeyframeAnimator<T: Equatable, K: Keyframes>(
        trigger: T, @KeyframesBuilder<MapCamera> keyframes: @escaping (MapCamera) -> K
    ) -> ModifiedContent<Self, Mod.Lifecycle> where K.Root == MapCamera { ModifiedContent() }
}

public struct MKCoordinateSpan {
    public var latitudeDelta: Double
    public var longitudeDelta: Double
    public init(latitudeDelta: Double, longitudeDelta: Double) {
        self.latitudeDelta = latitudeDelta
        self.longitudeDelta = longitudeDelta
    }
}

public struct MKCoordinateRegion {
    public var center: CLLocationCoordinate2D
    public var span: MKCoordinateSpan
    public init(center: CLLocationCoordinate2D, span: MKCoordinateSpan) {
        self.center = center
        self.span = span
    }
}

/// 平面に広げた世界の地図の点・大きさ・範囲
public struct MKMapPoint {
    public var x: Double, y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}
public struct MKMapSize {
    public var width: Double, height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
    public static let world = MKMapSize(width: 268_435_456, height: 268_435_456)
}
public struct MKMapRect {
    public var origin: MKMapPoint, size: MKMapSize
    public init(origin: MKMapPoint, size: MKMapSize) { self.origin = origin; self.size = size }
}

@resultBuilder
public struct MapContentBuilder {
    public static func buildBlock() -> EmptyMapContent { EmptyMapContent() }
    public static func buildBlock<C: MapContent>(_ c: C) -> C { c }
    public static func buildIf<C: MapContent>(_ c: C?) -> C? { c }
    public static func buildOptional<C: MapContent>(_ c: C?) -> C? { c }
    public static func buildExpression<C: MapContent>(_ c: C) -> C { c }
    /// 2〜4つ並べる（本物は任意個）。自分の位置・写真のピン・撮影スポットのピン
    public static func buildBlock<C0: MapContent, C1: MapContent>(_ c0: C0, _ c1: C1) -> TupleMapContent { TupleMapContent() }
    public static func buildBlock<C0: MapContent, C1: MapContent, C2: MapContent>(_ c0: C0, _ c1: C1, _ c2: C2) -> TupleMapContent { TupleMapContent() }
    /// 4つ（写真のピンの束 `MapPinClusters` を足した）
    public static func buildBlock<C0: MapContent, C1: MapContent, C2: MapContent, C3: MapContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3) -> TupleMapContent { TupleMapContent() }
    /// 5つ（見頃の前線の印 `SeasonFrontMarker` を足した）
    public static func buildBlock<C0: MapContent, C1: MapContent, C2: MapContent, C3: MapContent, C4: MapContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4) -> TupleMapContent { TupleMapContent() }
}

public struct TupleMapContent: MapContent {}

/// 自分の位置の青い点（iOS 17）。**権限があるときだけ描かれ、自分では
/// 権限を尋ねない**（本物と同じ）
public struct UserAnnotation: MapContent {
    public init() {}
}

public struct EmptyMapContent: MapContent {
    public init() {}
}
extension Optional: MapContent where Wrapped: MapContent {}

/// `ForEach` は地図の中でも使える。**中身を `MapContent` として組む口**が
/// 要る（本物にも `@MapContentBuilder` を取る初期化子がある）。
extension ForEach: MapContent {
    public init<D: RandomAccessCollection, C: MapContent>(
        _ data: D, @MapContentBuilder content: @escaping (D.Element) -> C
    ) where D.Element: Identifiable {
        self.init(data) { _ in EmptyView() }
    }
}

public struct Annotation: MapContent {
    public init<C: View>(_ title: String, coordinate: CLLocationCoordinate2D,
                         anchor: UnitPoint = .bottom,
                         @ViewBuilder content: () -> C) {}
}

/// 地図の上の線（iOS 17）
public struct MapPolyline: MapContent {
    public enum ContourStyle { case straight, geodesic }
    public init(coordinates: [CLLocationCoordinate2D], contourStyle: ContourStyle = .straight) {}
}

extension MapContent {
    public func stroke<S: ShapeStyle>(_ content: S, style: StrokeStyle) -> TupleMapContent { TupleMapContent() }
}

/// 印の下に描く題の字を出すか（iOS 17・本物は `MapContent` に生えている）
extension MapContent {
    public func annotationTitles(_ visibility: VisibilityShim) -> TupleMapContent { TupleMapContent() }
}

// MARK: - 地図の操作部品（iOS 17）

/// 方位磁針。`scope` を渡すと地図の外（`mapScope` を付けた範囲）に置ける
public struct MapCompass: View {
    public init(scope: Namespace.ID? = nil) {}
    public var body: Never { fatalError("模型") }
}

extension View {
    /// 地図の既定の操作部品を差し替える
    public func mapControls<C: View>(@ViewBuilder _ content: () -> C) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func mapControlVisibility(_ visibility: VisibilityShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// この範囲の中なら、地図の外に置いた操作部品が地図とつながる
    public func mapScope(_ scope: Namespace.ID) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
}

// MARK: - 地点（iOS 18）

/// Apple の地図が描く地点（POI・地名・山や川）
public struct MapFeature: Hashable {
    public enum FeatureKind { case pointOfInterest, territory, physicalFeature }
    public var coordinate: CLLocationCoordinate2D
    public var title: String?
    public var kind: FeatureKind
    private let token = UUID()
    public static func == (a: MapFeature, b: MapFeature) -> Bool { a.token == b.token }
    public func hash(into h: inout Hasher) { h.combine(token) }
}

/// 地図で選ばれたもの。自分で tag した値か、Apple の地点のどちらか
public struct MapSelection<Value: Hashable>: Hashable {
    public var value: Value?
    public var feature: MapFeature?
}

/// 地点（本物は `CLPlacemark` の子）。`title` は1行の住所
open class MKPlacemark: NSObject {
    // 本物は `CLPlacemark` から受け継ぐ
    public var administrativeArea: String?
    public var locality: String?
    public var thoroughfare: String?
    public var country: String?
    public var isoCountryCode: String?
    public let coordinate: CLLocationCoordinate2D
    public var title: String? { nil }
    /// 地点の範囲（本物は親の `CLPlacemark` の口）
    public var region: CLRegion? { nil }
    public init(coordinate: CLLocationCoordinate2D) { self.coordinate = coordinate }
}

open class MKMapItem: NSObject {
    public var name: String?
    public var phoneNumber: String?
    public var url: URL?
    public let placemark: MKPlacemark
    /// その土地の時間帯（本物は iOS 9〜）
    public var timeZone: TimeZone?
    /// 地点の種類（本物は iOS 13〜）。種類の無い地点は nil
    public var pointOfInterestCategory: MKPointOfInterestCategory?
    public override init() { placemark = MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0)) }
    /// 座標から起こす（経路を Apple の地図に頼むとき）
    public init(placemark: MKPlacemark) { self.placemark = placemark }
    @discardableResult
    open func openInMaps(launchOptions: [String: Any]? = nil) -> Bool { true }
    /// 今いる場所（経路の起点に使う・本物と同じ）
    open class func forCurrentLocation() -> MKMapItem { MKMapItem() }
    /// 複数の地点を渡して開く（2つなら1つ目から2つ目への経路・本物と同じ）
    @discardableResult
    open class func openMaps(with mapItems: [MKMapItem], launchOptions: [String: Any]? = nil) -> Bool { true }
}

public let MKLaunchOptionsDirectionsModeKey = "MKLaunchOptionsDirectionsMode"
public let MKLaunchOptionsDirectionsModeDefault = "MKLaunchOptionsDirectionsModeDefault"
public let MKLaunchOptionsDirectionsModeDriving = "MKLaunchOptionsDirectionsModeDriving"
public let MKLaunchOptionsDirectionsModeWalking = "MKLaunchOptionsDirectionsModeWalking"
public let MKLaunchOptionsDirectionsModeTransit = "MKLaunchOptionsDirectionsModeTransit"

/// 移動の手段（本物は `OptionSet`・`UInt`）
public struct MKDirectionsTransportType: OptionSet {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let automobile = MKDirectionsTransportType(rawValue: 1 << 0)
    public static let walking = MKDirectionsTransportType(rawValue: 1 << 1)
    public static let transit = MKDirectionsTransportType(rawValue: 1 << 2)
    public static let any = MKDirectionsTransportType(rawValue: 0x0FFF_FFFF)
}

/// 経路・所要時間の見込みを Apple に聞く（旅行プランの移動の見込み・2026-11-10 札 #521）
open class MKDirections: NSObject {
    open class Request: NSObject {
        open var source: MKMapItem?
        open var destination: MKMapItem?
        open var transportType: MKDirectionsTransportType = .any
        public override init() {}
    }
    open class ETAResponse: NSObject {
        open var expectedTravelTime: TimeInterval { 0 }
        open var expectedDepartureDate: Date { Date() }
        open var expectedArrivalDate: Date { Date() }
        open var distance: Double { 0 }
        open var transportType: MKDirectionsTransportType { .automobile }
    }
    open class Response: NSObject {
        open var routes: [MKRoute] { [] }
    }
    public init(request: Request) {}
    open func calculate() async throws -> Response { Response() }
    open func calculateETA() async throws -> ETAResponse { ETAResponse() }
    open func cancel() {}
}

/// 1つの道すじ
open class MKRoute: NSObject {
    open var polyline: MKPolyline { MKPolyline() }
    /// m
    open var distance: CLLocationDistance { 0 }
    open var expectedTravelTime: TimeInterval { 0 }
}

open class MKPolyline: NSObject {
    open var pointCount: Int { 0 }
    open func getCoordinates(_ coords: UnsafeMutablePointer<CLLocationCoordinate2D>, range: NSRange) {}
}

public let MKErrorDomain = "MKErrorDomain"

/// 地図の失敗（本物は `MKError.Code`）
public struct MKError: Error {
    public enum Code: UInt {
        case unknown = 1, serverFailure, loadingThrottled, placemarkNotFound, directionsNotFound, decodingFailed
    }
    public let code: Code
    public init(_ code: Code) { self.code = code }
    public static let loadingThrottled = Code.loadingThrottled
    public static let directionsNotFound = Code.directionsNotFound
    public static let placemarkNotFound = Code.placemarkNotFound
}

/// 地点から `MKMapItem`（名前・住所・Apple の詳細カード用）を引く（iOS 18）
/// 模型ではメインアクタに置く（Mac の run 1822 で、画面から `mapItem` を待っても警告が出なかった形に合わせる・2026-11-25）
@MainActor
public final class MKMapItemRequest {
    public init(feature: MapFeature) {}
    public var mapItem: MKMapItem { get async throws { MKMapItem() } }
}

/// 名前で地点を探す（地図の地点情報が引けなかったときの拾い直し）
public final class MKLocalSearch {
    public final class Request {
        public var naturalLanguageQuery: String?
        /// 探す種類（本物は iOS 13〜）。住所・町を拾わず施設だけにするとき `.pointOfInterest`
        public var resultTypes: ResultType = [.address, .pointOfInterest]
        public var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                                               span: MKCoordinateSpan(latitudeDelta: 0, longitudeDelta: 0))
        public init() {}
    }
    public struct ResultType: OptionSet {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let address = ResultType(rawValue: 1 << 0)
        public static let pointOfInterest = ResultType(rawValue: 1 << 1)
    }
    public final class Response {
        public var mapItems: [MKMapItem] = []
    }
    public init(request: Request) {}
    /// 近くの地点を探す（本物は iOS 14〜）
    public init(request: MKLocalPointsOfInterestRequest) {}
    public func start() async throws -> Response { Response() }
}

/// 地点の種類（本物は iOS 13〜。iOS 18 で増えた種類も並べる）
public struct MKPointOfInterestCategory: Hashable, RawRepresentable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let airport = Self(rawValue: "airport")
    public static let amusementPark = Self(rawValue: "amusementPark")
    public static let aquarium = Self(rawValue: "aquarium")
    public static let atm = Self(rawValue: "atm")
    public static let bakery = Self(rawValue: "bakery")
    public static let bank = Self(rawValue: "bank")
    public static let beach = Self(rawValue: "beach")
    public static let brewery = Self(rawValue: "brewery")
    public static let cafe = Self(rawValue: "cafe")
    public static let campground = Self(rawValue: "campground")
    public static let carRental = Self(rawValue: "carRental")
    public static let evCharger = Self(rawValue: "evCharger")
    public static let fireStation = Self(rawValue: "fireStation")
    public static let fitnessCenter = Self(rawValue: "fitnessCenter")
    public static let foodMarket = Self(rawValue: "foodMarket")
    public static let gasStation = Self(rawValue: "gasStation")
    public static let hospital = Self(rawValue: "hospital")
    public static let hotel = Self(rawValue: "hotel")
    public static let laundry = Self(rawValue: "laundry")
    public static let library = Self(rawValue: "library")
    public static let marina = Self(rawValue: "marina")
    public static let movieTheater = Self(rawValue: "movieTheater")
    public static let museum = Self(rawValue: "museum")
    public static let nationalPark = Self(rawValue: "nationalPark")
    public static let nightlife = Self(rawValue: "nightlife")
    public static let park = Self(rawValue: "park")
    public static let parking = Self(rawValue: "parking")
    public static let pharmacy = Self(rawValue: "pharmacy")
    public static let police = Self(rawValue: "police")
    public static let postOffice = Self(rawValue: "postOffice")
    public static let publicTransport = Self(rawValue: "publicTransport")
    public static let restaurant = Self(rawValue: "restaurant")
    public static let restroom = Self(rawValue: "restroom")
    public static let school = Self(rawValue: "school")
    public static let stadium = Self(rawValue: "stadium")
    public static let store = Self(rawValue: "store")
    public static let theater = Self(rawValue: "theater")
    public static let university = Self(rawValue: "university")
    public static let winery = Self(rawValue: "winery")
    public static let zoo = Self(rawValue: "zoo")
    // iOS 18〜
    public static let castle = Self(rawValue: "castle")
    public static let distillery = Self(rawValue: "distillery")
    public static let fairground = Self(rawValue: "fairground")
    public static let fortress = Self(rawValue: "fortress")
    public static let landmark = Self(rawValue: "landmark")
    public static let musicVenue = Self(rawValue: "musicVenue")
    public static let nationalMonument = Self(rawValue: "nationalMonument")
    public static let planetarium = Self(rawValue: "planetarium")
    public static let spa = Self(rawValue: "spa")
}

/// 地点の種類で絞る（本物は iOS 13〜）
public final class MKPointOfInterestFilter {
    public init(including categories: [MKPointOfInterestCategory]) {}
    public init(excluding categories: [MKPointOfInterestCategory]) {}
    public static let includingAll = MKPointOfInterestFilter(excluding: [])
}

/// ある点の周りの地点を探す（本物は iOS 14〜）
public final class MKLocalPointsOfInterestRequest {
    public let coordinate: CLLocationCoordinate2D
    public let radius: CLLocationDistance
    public var pointOfInterestFilter: MKPointOfInterestFilter?
    public init(center coordinate: CLLocationCoordinate2D, radius: CLLocationDistance) {
        self.coordinate = coordinate
        self.radius = radius
    }
}

extension View {
    /// 押せる地点を絞る（iOS 18）
    public func mapFeatureSelectionDisabled(_ isDisabled: @escaping (MapFeature) -> Bool) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    /// Apple の詳細カード（iOS 18）。`item` が nil で閉じる
    public func mapItemDetailSheet(item: Binding<MKMapItem?>, displaysMap: Bool = true) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
}

// MARK: - 地上の写真（Look Around・「下見」・2026-12-22）

/// 地上から見た1か所の景色（本物は iOS 16〜）
open class MKLookAroundScene: NSObject {}

/// その座標に地上の写真があるかを Apple に聞く（本物は iOS 16〜）。無ければ nil
open class MKLookAroundSceneRequest: NSObject {
    public init(coordinate: CLLocationCoordinate2D) {}
    public var scene: MKLookAroundScene? { get async throws { nil } }
    open func cancel() {}
}

/// 地上の写真を見せる部品（iOS 17）
public struct LookAroundPreview: View {
    public init(initialScene: MKLookAroundScene?) {}
    public var body: Never { fatalError("模型") }
}

// MARK: - 地図の画像（電波なしで使える旅・2026-10-09）

/// 地図を1枚の画像に撮る。本物は UIKit の `UIImage`・`UITraitCollection` を使う
public final class MKMapSnapshotter {
    public final class Options {
        public init() {}
        public var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                                               span: MKCoordinateSpan(latitudeDelta: 1, longitudeDelta: 1))
        public var size = CGSize(width: 0, height: 0)
        public var traitCollection = UITraitCollection()
    }
    public final class Snapshot {
        public var image: UIImage { UIImage() }
        public func point(for coordinate: CLLocationCoordinate2D) -> CGPoint { .zero }
    }
    public init(options: Options) {}
    public func start() async throws -> Snapshot { Snapshot() }
    public func cancel() {}
}
