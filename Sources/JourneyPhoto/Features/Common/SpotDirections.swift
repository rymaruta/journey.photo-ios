import Foundation
import MapKit

/// 観光スポットの行き先を探し直し、Apple のマップで開く（経路の画面・旅行プランの地図で共通）。
///
/// 🔴 **索引の座標は約1kmに丸めてある**ので、そのまま渡すと山や滝では入口と違う道に案内する。
/// 名前で探し直して、丸めた座標から `OfficialSpotIndex.directionsMatchKm` 以内でいちばん近い
/// 地点を使う。見つからない・`directionsTimeout` 秒で返らなければ、丸めた座標に名前を付けて渡す。
///
/// 2026-12-23: 観光スポットへの「経路」は、すぐ Apple のマップへ飛ばず、先に経路の画面（`SpotRouteView`）を開く
@MainActor
enum SpotDirections {

    /// 行き先の地点。探し直せれば Apple の地点、だめなら丸めた座標に名前を付けたもの
    static func item(name: String, coords: Photo.Coords) async -> MKMapItem {
        await match(name: name, coords: coords)?.item ?? rounded(name: name, coords: coords)
    }

    /// 名前で探し直せた地点だけ。見つからない・時間切れ・取り消された回は nil（「下見」`SpotLookView` は、丸めた座標かどうかで見せ方を変える）
    static func match(name: String, coords: Photo.Coords) async -> Found? {
        await AsyncTimeout.firstWithin(seconds: OfficialSpotIndex.directionsTimeout) {
            await search(name: name, coords: coords).map(Found.init)
        }
    }

    /// 起点と行き先を並べて探すとき（`async let`）の形。探した地点を包んで返す
    static func found(name: String, coords: Photo.Coords) async -> Found {
        Found(item: await item(name: name, coords: coords))
    }

    /// 探した地点を、探した仕事から受け取る側へ1回だけ渡す包み（2026-11-25 判断・Swift 6）。
    /// `MKMapItem` は Sendable と書かれていない。包む前に名前を付け終え、包んだ後は誰も書き換えず、
    /// 受け取った側だけが使う（並べて探す `async let` と時間切れの待ち `firstWithin` で、境目を1回越えるだけ）
    struct Found: @unchecked Sendable {
        let item: MKMapItem
    }

    /// 今いる場所からの経路を Apple のマップで開く（経路の画面の下のボタン・`SpotRouteModel`）。
    ///
    /// 🔴 **探している間（最大で数秒）に画面を離れたら開かない**（`stillWanted`）——離れたあとで
    /// Apple のマップが開くと、押していないものが開いたように見える（`TripDayMapView` と同じ理由）
    /// - `found`: もう探し直してある地点
    /// - `searches`: false なら探し直さず、すぐ開く（圏外。探しても見つからず、待つだけになる）
    /// - `mode`: 選んだ手段。nil なら Apple のマップに任せる
    static func openDirections(name: String, coords: Photo.Coords, found: Found? = nil, searches: Bool = true,
                               mode: TripTravel.Mode? = nil, stillWanted: () -> Bool) async {
        let target: MKMapItem
        if let found {
            target = found.item
        } else {
            target = searches ? await item(name: name, coords: coords) : rounded(name: name, coords: coords)
        }
        guard shouldOpen(cancelled: Task.isCancelled, stillWanted: stillWanted()) else { return }
        target.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: mode.map(TravelEstimator.launchMode) ?? MKLaunchOptionsDirectionsModeDefault
        ])
    }

    /// 車の所要時間を聞いて待つ上限（秒）。行き先を探し直す `directionsTimeout` を含む。過ぎたら出さない
    static let driveTimeout: Double = 8

    /// 聞いた所要時間の控え（アプリを開いている間だけ・`SpotArrival.DriveMemo`）
    private static var driveMemo = SpotArrival.DriveMemo()

    /// 今いる場所（km 級の座標）から観光スポットまでの**車の所要時間（秒）**（頁40 案2「着く頃の光」）。
    /// 行き先は「経路」と同じく名前で探し直した地点。返らない・断られた・`driveTimeout` 秒で返らない・
    /// 取り消された（頁を離れた）ときは nil（画面は行ごと出さない）。
    /// 同じスポット・ほぼ同じ所から10分以内に聞いた答えがあれば、聞き直さない
    static func driveSeconds(slug: String, name: String, coords: Photo.Coords, from origin: Photo.Coords) async -> Int? {
        guard SpotArrival.asksDrive(from: origin, to: coords) else { return nil }
        if let memo = driveMemo.value(slug: slug, origin: origin, now: Date()) { return memo }
        let seconds = await AsyncTimeout.firstWithin(seconds: driveTimeout) { () async -> Int? in
            // 見込みに要るのは座標だけ（行き先は「経路」と同じく名前で探し直した地点の座標）
            let target = await item(name: name, coords: coords).placemark.coordinate
            // 出発は約1kmに丸めて渡す（位置の説明文と `docs/APP_REVIEW.md` のとおり。控えの升目と同じ丸め）
            let source = CLLocationCoordinate2D(latitude: (origin.lat * 100).rounded() / 100,
                                                longitude: (origin.lng * 100).rounded() / 100)
            guard case .answer(.seconds(let s)) = await TravelEstimator.eta(from: source, to: target,
                                                                            mode: .automobile) else { return nil }
            return s
        }
        guard let seconds, !Task.isCancelled else { return nil }
        noteDrive(seconds, slug: slug, origin: origin)
        return seconds
    }

    /// 車の所要時間を控えに入れる。経路の画面で分かった時間も入れ、戻った頁の「車 1時間12分」を同じ数にする
    static func noteDrive(_ seconds: Int, slug: String, origin: Photo.Coords) {
        driveMemo.store(seconds, slug: slug, origin: origin, at: Date())
    }

    /// 探し終えたあとに Apple のマップを開いてよいか。**取り消された・画面を離れた回は開かない**
    /// （判断を値で試せるように切り出した・2026-10-11）
    nonisolated static func shouldOpen(cancelled: Bool, stillWanted: Bool) -> Bool {
        !cancelled && stillWanted
    }

    /// 丸めた座標に名前を付けた地点（探し直さない）
    static func rounded(name: String, coords: Photo.Coords) -> MKMapItem {
        let coordinate = CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng)
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }

    private static func search(name: String, coords: Photo.Coords) async -> MKMapItem? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng),
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return nil }
        let candidates = items.map {
            Photo.Coords(lat: $0.placemark.coordinate.latitude, lng: $0.placemark.coordinate.longitude)
        }
        return OfficialSpotIndex.directionsTargetIndex(of: candidates, near: coords).map { items[$0] }
    }
}
