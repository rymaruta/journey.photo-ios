import XCTest
@testable import JourneyPhoto

/// 行きたい場所を現在地から近い順に並べる（`SavedSpotsNearest`・2026-12-26）
final class SavedSpotsNearestTests: XCTestCase {

    private let kyotoStation = Photo.Coords(lat: 34.99, lng: 135.76)

    private func place(_ slug: String, _ lat: Double?, _ lng: Double?) -> DerivedSpot.Place {
        let coords: Photo.Coords? = lat.flatMap { lat in lng.map { Photo.Coords(lat: lat, lng: $0) } }
        return DerivedSpot.Place(label: slug, slug: slug, photos: [], broader: [], categories: [], coords: coords)
    }

    private func split(_ places: [DerivedSpot.Place]) -> SavedSpotsMap.Split {
        SavedSpotsMap.split(places: places, officialRows: [])
    }

    private var mixed: SavedSpotsMap.Split {
        split([place("goryokaku", 41.80, 140.76), place("nowhere-b", nil, nil), place("kenrokuen", 36.56, 136.66),
               place("fushimi", 34.97, 135.77), place("nowhere-a", nil, nil)])
    }

    /// 近い所が先、座標の無い所は後ろに今までの順で。距離は座標のある所にだけ付く
    func testNearestFirstThenUnplacedInOriginalOrder() {
        let rows = SavedSpotsNearest.rows(mixed, from: kyotoStation)
        XCTAssertEqual(rows.items.map(\.key), ["fushimi", "kenrokuen", "goryokaku", "nowhere-b", "nowhere-a"])
        XCTAssertTrue(rows.isNearestFirst)
        XCTAssertEqual(rows.items.map(rows.distance), ["約2.4km", "約193km", "約873km", nil, nil])
    }

    /// 位置の無い回と、壊れた位置は、今までの順のまま。距離も「近い順」も言わない
    func testWithoutLocationKeepsOrder() {
        for here in [nil, Photo.Coords(lat: .nan, lng: 135), Photo.Coords(lat: 95, lng: 135)] {
            let rows = SavedSpotsNearest.rows(mixed, from: here)
            XCTAssertEqual(rows.items.map(\.key), ["goryokaku", "kenrokuen", "fushimi", "nowhere-b", "nowhere-a"])
            XCTAssertFalse(rows.isNearestFirst)
            XCTAssertTrue(rows.km.isEmpty)
        }
    }

    /// 同じ距離なら今までの順（開くたびに入れ替わらない）
    func testTiesKeepOrder() {
        let same = (0..<40).map { place("p\($0)", 35.0, 135.5) }
        XCTAssertEqual(SavedSpotsNearest.rows(split(same), from: kyotoStation).items.map(\.key), same.map(\.slug))
    }

    /// 0件と1件。1件には距離は付くが「近い順」とは言わない
    func testNoneAndOne() {
        XCTAssertTrue(SavedSpotsNearest.rows(split([]), from: kyotoStation).items.isEmpty)
        let one = SavedSpotsNearest.rows(split([place("fushimi", 34.97, 135.77)]), from: kyotoStation)
        XCTAssertEqual(one.items.map(one.distance), ["約2.4km"])
        XCTAssertFalse(one.isNearestFirst)
    }

    /// 行きたい場所の地図の札は、一覧の行と同じ距離を言う。位置か座標が無ければ言わない
    func testCardDistanceMatchesRow() throws {
        let rows = SavedSpotsNearest.rows(mixed, from: kyotoStation)
        for item in rows.items {
            XCTAssertEqual(SavedSpotsNearest.distance(to: item, from: kyotoStation), rows.distance(of: item))
            XCTAssertNil(SavedSpotsNearest.distance(to: item, from: nil))
        }
        let near = SavedSpotsMap.item(place("here", 34.99, 135.76))
        XCTAssertEqual(SavedSpotsNearest.distance(to: near, from: kyotoStation), "1km以内")
    }

    /// 10分を過ぎた位置は「現在地」と言わない（朝に開いたまま別の町へ行った回）
    func testOldLocationIsNotHere() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(SavedSpotsNearest.isFresh(takenAt: now, now: now))
        XCTAssertTrue(SavedSpotsNearest.isFresh(takenAt: now.addingTimeInterval(-599), now: now))
        XCTAssertFalse(SavedSpotsNearest.isFresh(takenAt: now.addingTimeInterval(-600), now: now))
        XCTAssertFalse(SavedSpotsNearest.isFresh(takenAt: now.addingTimeInterval(60), now: now))
        XCTAssertFalse(SavedSpotsNearest.isFresh(takenAt: nil, now: now))
        typealias N = SavedSpotsNearest
        let old = now.addingTimeInterval(-3600)
        XCTAssertEqual(N.here(kyotoStation, takenAt: now, finding: true, now: now), .known(kyotoStation))
        XCTAssertEqual(N.here(kyotoStation, takenAt: old, finding: true, now: now), .finding)
        XCTAssertEqual(N.here(kyotoStation, takenAt: old, finding: false, now: now), .unknown)
        XCTAssertEqual(N.here(nil, takenAt: nil, finding: false, now: now), .unknown)
    }

    /// 開いた直後に位置を取っている最中なら少しだけ待つ。間に合わなければ位置なしで進み、分からない回は待たない
    @MainActor
    func testOriginIsSettledOnce() async {
        var reads = 0
        let late = await SavedSpotsNearest.settle(tries: 5, pause: 1000) {
            reads += 1
            return reads < 3 ? .finding : .known(self.kyotoStation)
        }
        XCTAssertEqual(late, kyotoStation)
        XCTAssertEqual(reads, 3)

        reads = 0
        let never = await SavedSpotsNearest.settle(tries: 5, pause: 1000) { reads += 1; return .finding }
        XCTAssertNil(never)
        XCTAssertEqual(reads, 6)

        reads = 0
        let unknown = await SavedSpotsNearest.settle(tries: 5, pause: 1000) { reads += 1; return .unknown }
        XCTAssertNil(unknown)
        XCTAssertEqual(reads, 1, "位置を許していない人を待たせている")
    }
}
