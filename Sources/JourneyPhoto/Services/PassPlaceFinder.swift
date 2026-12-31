import Foundation
import CoreLocation

/// 位置から「〇〇のあたり」を引く（すれちがいの粗い場所・2026-10-16）。
///
/// - **許可を新しく求めない。** 撮影地マップで「使用中のみ許可」をもらっているときだけ使う
/// - 背景では新しい位置を取りに行かない（「使用中のみ」では取れない）。**前面で取れた最後の位置が
///   `PassExchange.placeFreshness` より新しいときだけ**使い、古ければ場所なしで綴じる
/// - 持つのは市区町村の名前と 0.1 度に丸めた座標だけ（`PassStore.record`）
@MainActor
final class PassPlaceFinder: NSObject, CLLocationManagerDelegate, PassPlaceSource {

    static let shared = PassPlaceFinder()

    private lazy var manager: CLLocationManager = {
        let m = CLLocationManager()
        m.desiredAccuracy = kCLLocationAccuracyKilometer
        m.delegate = self
        return m
    }()

    var isAuthorized: Bool {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: return true
        default: return false
        }
    }

    /// 新しい位置（取れていなければ nil）
    func recentFix(now: Date = Date()) -> Photo.Coords? {
        guard isAuthorized, let location = manager.location,
              now.timeIntervalSince(location.timestamp) <= PassExchange.placeFreshness else { return nil }
        return Photo.Coords(lat: location.coordinate.latitude, lng: location.coordinate.longitude)
    }

    /// 前面に来たときに1回だけ取り直す（許可があるときだけ・尋ねない）
    func refresh() {
        guard isAuthorized else { return }
        manager.requestLocation()
    }

    /// 市区町村の名前。引けなければ nil。**Apple の地図へは約1km に丸めた座標だけを渡す**
    /// （`PassExchange.lookupCoords`・位置の利用目的の文と同じ約束）
    func placeName(for coords: Photo.Coords) async -> String? {
        let rounded = PassExchange.lookupCoords(coords)
        let location = CLLocation(latitude: rounded.lat, longitude: rounded.lng)
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        return PassExchange.placeName(locality: mark.locality, administrativeArea: mark.administrativeArea)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        let coords = Photo.Coords(lat: c.latitude, lng: c.longitude)
        Task { @MainActor in PassCoordinator.shared.noteFix(coords) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
