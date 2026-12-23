import Foundation

/// UI テストで経路の画面を撮るための見本（Debug のときだけ・2026-12-23）。`-JPSpotRouteFixture car`。
///
/// 地図の係への問い合わせも、位置の許可の窓も通らずに、決まった時間と道すじで画面を描く。
/// アプリの代わりに観光スポットの地図の画面が開き、「経路」から実際の入口で経路の画面へ進む（`RootView`）。
/// 「Apple のマップで案内を始める」は押しても外へ出ない。
///
/// 🔴 **Release では必ず nil**（`current` は `#if DEBUG` の外では nil）
enum SpotRouteFixture {

    static let key = "JPSpotRouteFixture"

    enum Kind: String {
        case car, transit, nolocation, offline
    }

    static var current: Kind? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: key).flatMap(Kind.init(rawValue:))
        #else
        return nil
        #endif
    }

    /// 画面に渡す中身
    struct Sample {
        let place: SpotRoute.Place
        let offline: Bool
        let results: SpotRoute.Results
        let picked: SpotRoute.Mode?
        let now: Date
    }

    /// 開く観光スポット
    static var spot: OfficialSpot? {
        let json = """
        {"spotId":"route-fixture","slug":"route-fixture","name":"高ボッチ高原","region":{"prefecture":"長野県","city":"塩尻市"},
         "coords":{"lat":36.13,"lng":138.04},"stage":"published","timeZone":"Asia/Tokyo"}
        """
        return try? JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    static let origin = Photo.Coords(lat: 35.86, lng: 137.75)

    /// 車で日の入りの45分前に着く時刻（日の入りは今日の計算値から取る。年が変わっても同じ絵になる）
    static func sample(_ kind: Kind, target: SpotRoute.Target, today: Date = Date()) -> Sample {
        let car = 72 * 60
        var now = today
        if let band = SpotDayBand.make(country: target.country, timeZone: target.timeZone,
                                       lat: target.coords.lat, lng: target.coords.lng, now: today) {
            now = band.dayStart.addingTimeInterval(TimeInterval((band.sunset - 45) * 60 - car))
        }
        var results = SpotRoute.Results()
        if kind == .car || kind == .transit {
            results.answers = [.automobile: .seconds(car), .transit: .seconds(125 * 60), .walking: .seconds(11 * 3600)]
            results.lines = [.automobile: .init(points: road(to: target.coords), meters: 58_200)]
            results.askedLines = [.automobile, .walking]
        }
        return Sample(place: kind == .nolocation ? .notAsked : .at(origin), offline: kind == .offline, results: results,
                      picked: kind == .transit ? .transit : nil, now: now)
    }

    /// 曲がった道のような線
    private static func road(to end: Photo.Coords) -> [Photo.Coords] {
        (0...60).map { i in
            let t = Double(i) / 60
            let bend = sin(t * .pi * 3) * 0.04 * (1 - t) + sin(t * .pi) * 0.05
            return Photo.Coords(lat: origin.lat + (end.lat - origin.lat) * t + bend,
                                lng: origin.lng + (end.lng - origin.lng) * t - bend * 0.6)
        }
    }
}
