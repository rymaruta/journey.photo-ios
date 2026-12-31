import Foundation
import MapKit

/// 写真の近くの場所を Apple の地図（MapKit）から引く（撮影地の候補・`PhotoPlaceHints`・2026-12-14）。
///
/// - **渡すのは約1kmに丸めた位置だけ**（`PhotoPlaceHints.requestCenter`）。近い順に並べ直すのは呼び手が端末の中で行う
/// - **当サイトのサーバーを通らない**（費用は増えない）。引けなかった・圏外のときは nil（候補が出ないだけ）
/// - 撮影地にならない種類（ATM、駐車場、病院、コンビニなど）は頼む時点で外す
@MainActor
enum NearbyPlaceFinder {

    /// 頼む時点で外す種類。撮影地として選ぶことがほぼ無く、近くに多いので候補を押し出す
    static let excluded: [MKPointOfInterestCategory] = [
        .atm, .bank, .carRental, .evCharger, .fireStation, .fitnessCenter, .gasStation, .hospital,
        .laundry, .parking, .pharmacy, .police, .postOffice, .restroom, .school, .store,
    ]

    /// 名所に数える種類（iOS 17 からある分）
    private static let sights: Set<MKPointOfInterestCategory> = [
        .amusementPark, .aquarium, .beach, .campground, .marina, .museum, .nationalPark, .park,
        .stadium, .theater, .zoo, .library, .university,
    ]
    /// 食べる所
    private static let foods: Set<MKPointOfInterestCategory> = [
        .bakery, .brewery, .cafe, .foodMarket, .nightlife, .restaurant, .winery,
    ]

    /// 近くの地点（並べ直す前）。**引けなかった回は nil、近くに何も無い回は空**（引けなかった回を「無かった」と覚えない）
    static func places(around center: Photo.Coords) async -> [NearbyPlace]? {
        let rounded = PhotoPlaceHints.requestCenter(center)
        let request = MKLocalPointsOfInterestRequest(
            center: CLLocationCoordinate2D(latitude: rounded.lat, longitude: rounded.lng),
            radius: PhotoPlaceHints.requestRadiusMeters
        )
        request.pointOfInterestFilter = MKPointOfInterestFilter(excluding: excluded)
        let response: MKLocalSearch.Response
        do {
            response = try await MKLocalSearch(request: request).start()
        } catch {
            return (error as? MKError)?.code == .placemarkNotFound ? [] : nil
        }
        return response.mapItems.compactMap { item in
            guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
            let coordinate = item.placemark.coordinate
            return NearbyPlace(name: name, coords: Photo.Coords(lat: coordinate.latitude, lng: coordinate.longitude),
                               kind: kind(of: item.pointOfInterestCategory), city: item.placemark.locality,
                               area: item.placemark.isoCountryCode == "JP" ? item.placemark.administrativeArea
                                   : item.placemark.country)
        }
    }

    /// 名前で探す（撮影地の欄・2026-12-30）。**渡すのは打った字と、約1kmに丸めた写真の位置だけ。**
    /// 店や施設も町も出す。番地は出さない。引けなかった回は nil、何も無い回は空
    static func search(_ query: String, near: Photo.Coords?) async -> [PlaceChoice]? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.pointOfInterest, .address]
        if let near {
            let center = PhotoPlaceHints.requestCenter(near)
            request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: center.lat, longitude: center.lng),
                                                span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5))
        }
        do {
            return try await MKLocalSearch(request: request).start().mapItems.compactMap(choice)
        } catch {
            return (error as? MKError)?.code == .placemarkNotFound ? [] : nil
        }
    }

    private static func choice(_ item: MKMapItem) -> PlaceChoice? {
        let mark = item.placemark
        guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, !name.contains("〒") else { return nil }
        // 種類が無く、名前が通りや番地そのものの答えは住所
        if item.pointOfInterestCategory == nil, let street = mark.thoroughfare, name.contains(street) || street.contains(name) { return nil }
        let wide = mark.isoCountryCode == "JP" ? mark.administrativeArea : mark.country
        return PlaceChoice(apple: name, area: [mark.locality, wide],
                           coords: Photo.Coords(lat: mark.coordinate.latitude, lng: mark.coordinate.longitude))
    }

    /// 種類。**種類の無い地点は名所に数える**（寺や神社は種類が付かないことがある）
    static func kind(of category: MKPointOfInterestCategory?) -> NearbyPlace.Kind {
        guard let category else { return .sight }
        if sights.contains(category) || isNewSight(category) { return .sight }
        if foods.contains(category) { return .food }
        if #available(iOS 18.0, *), category == .distillery { return .food }
        return .other
    }

    /// iOS 18 で増えた名所の種類（城、名所、記念碑、温泉など）
    private static func isNewSight(_ category: MKPointOfInterestCategory) -> Bool {
        guard #available(iOS 18.0, *) else { return false }
        let newer: Set<MKPointOfInterestCategory> = [
            .castle, .fortress, .landmark, .nationalMonument, .planetarium, .fairground, .musicVenue, .spa,
        ]
        return newer.contains(category)
    }
}
