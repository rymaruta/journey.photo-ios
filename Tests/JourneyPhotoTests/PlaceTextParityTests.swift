import XCTest
@testable import JourneyPhoto

/// 撮影地の読み方が **Web と同じ答え**か（2026-12-30）。答えの表 `Tests/Fixtures/place-text.json` は Web の決まりそのもので
/// 作ったもの（`Tools/gen-place-text-fixture.ts`）。Web の決まりを直したら、作り直してから Swift を直す
final class PlaceTextParityTests: XCTestCase {

    private struct Table: Decodable {
        struct Case: Decodable {
            let location: String
            let country: String?
            let spot: String?
            /// この撮影地の写真が載るページ、同じ場所とみなす撮影地（`cases` の番号）
            let pages: [Int]
            let same: [Int]
            let broader: [String]
        }
        struct Geocode: Decodable {
            /// Nominatim の住所（前のサーバーは、これをそのまま `label` で返した）
            let rows: [String]
            let results: [DiscoveryService.Place]
        }
        let cases: [Case]
        let geocode: [Geocode]
    }

    private func table() throws -> Table {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/place-text.json")
        return try JSONDecoder().decode(Table.self, from: Data(contentsOf: url))
    }

    func testPagesAndCountriesMatchWeb() throws {
        let cases = try table().cases
        XCTAssertGreaterThan(cases.count, 60)
        func names(_ hits: [Int]) -> [String] { hits.map { cases[$0].location } }
        let all = cases.indices
        for c in cases {
            XCTAssertEqual(names(all.filter { LocationMatch.photoIsIn(c.location, cases[$0].location) }), names(c.pages), "載るページ: \(c.location)")
            XCTAssertEqual(names(all.filter { LocationMatch.same(c.location, cases[$0].location) }), names(c.same), "同じ場所: \(c.location)")
            XCTAssertEqual(VisitedCountries.country(in: c.location), c.country, "国: \(c.location)")
        }
    }

    func testBroaderPlacesMatchWeb() throws {
        let cases = try table().cases
        let photos = try cases.enumerated().map { i, c in
            try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: ["id": "p\(i)", "src": "/x.jpg", "location": c.location]))
        }
        for c in cases where !c.location.isEmpty {
            XCTAssertEqual(Set(DerivedSpot.broader(of: c.location, in: photos)), Set(c.broader), c.location)
        }
    }

    func testSpotLinksMatchWeb() throws {
        let matcher = SpotMatcher(index: SpotMatchIndex(rows: [("porto", "ポルト"), ("toledo", "トレド")].map {
            .init(id: $0.0, name: $0.1, key: $0.1, aliases: [], coords: nil, prefecture: nil)
        }))
        let cases = try table().cases
        XCTAssertEqual(cases.filter { $0.spot != nil }.count, 3)
        for c in cases { XCTAssertEqual(matcher.match(location: c.location, texts: [], coords: nil), c.spot, c.location) }
    }

    /// 選んだときに保存する字は、サーバーの `label`。前のサーバーの長い住所からも同じ字を作る
    /// （同じ市の同じ名前を分ける区と町名だけは、今のサーバーにしか無い）
    func testSavedTextMatchesServer() throws {
        for answer in try table().geocode {
            for (row, place) in zip(answer.rows, answer.results) {
                let new = PlaceChoice(place: place)
                XCTAssertEqual([new.label, new.name, new.region], [place.label, place.name, place.region])
                XCTAssertEqual(LocationMatch.regionLine(new.area), place.region, "どこの、を読めない: \(place.label)")
                let short = PlaceChoice(place: .init(label: row, name: nil, region: nil, lat: place.lat, lng: place.lng))
                XCTAssertEqual(short.name, place.name)
                if Set(answer.results.map(\.name)).count > 1 {
                    XCTAssertEqual([short.label, short.region], [place.label, place.region])
                } else {
                    XCTAssertTrue(LocationMatch.photoIsIn(place.label, short.label), "\(place.label) が \(short.label) に載らない")
                }
            }
        }
    }
}
