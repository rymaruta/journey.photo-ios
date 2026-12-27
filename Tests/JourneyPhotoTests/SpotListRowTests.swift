import XCTest
@testable import JourneyPhoto

/// 観光スポットの長い一覧の行と、押した所の印（`SpotPageTarget`）
final class SpotListRowTests: XCTestCase {

    private func spot(_ slug: String, lat: Double, lng: Double) throws -> OfficialSpot {
        let json = "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"published\","
            + "\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}}"
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    /// **長い一覧の行は、観光スポットの頁を持たない**（2026-12-27、県の一覧から頁を開いた直後に主スレッドが数分返らなかった）。
    /// 頁は、押した所を1つだけ持つ `navigationDestination(item:)` から `SpotPage` で開く
    func testLongListsDoNotBuildSpotPagesPerRow() throws {
        for path in ["Search/PlaceSpotListView", "Spots/OfficialSpotIndexView", "Map/MapListSheet", "Search/SearchView+Results"] {
            let code = try AppSources.code("Sources/JourneyPhoto/Features/\(path).swift")
            XCTAssertFalse(code.contains("OfficialSpotView("), "\(path): 行が頁を抱えている")
            // 探すの行き先は `SearchView` の `destination` が1つ持つ
            guard !path.hasPrefix("Search/SearchView") else { continue }
            XCTAssertEqual(code.components(separatedBy: ".navigationDestination(item: $opened)").count - 1, 1, path)
            XCTAssertFalse(code.contains("SpotPage(spot: row.spot"), "\(path): 行の中で頁を作っている")
        }
    }

    /// 開いた印は、同じ所なら中身（重ねた詳細など）が違っても同じ。違う所なら別
    func testSpotPageTargetIsTheSpotId() throws {
        let a = SpotPageTarget(spot: try spot("takaya", lat: 34.14, lng: 133.68))
        let again = SpotPageTarget(spot: try spot("takaya", lat: 34.15, lng: 133.68))
        XCTAssertEqual(a, again)
        XCTAssertEqual(Set([a, again]).count, 1)
        XCTAssertNotEqual(a, SpotPageTarget(spot: try spot("kotohira", lat: 34.18, lng: 133.81)))
    }
}
