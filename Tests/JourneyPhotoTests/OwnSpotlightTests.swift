import XCTest
@testable import JourneyPhoto

/// 端末の検索に載せる物と、Siri の場所の言葉（案8・板 P120Spotlight）
final class OwnSpotlightTests: XCTestCase {

    private func photo(_ id: String, owner: String, published: Bool = true, date: String = "2026-11-03",
                       place: String = "伏見稲荷大社") throws -> Photo {
        let json = #"{"id":"\#(id)","src":"https://x/\#(id).jpg","userId":"\#(owner)","published":\#(published),"date":"\#(date)","location":"\#(place)"}"#
        return try JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
    }

    /// 読み終えて0枚なら消す（最後の1枚を消した人）。まだ読めていない0枚では触らない
    func testEmptyAfterLoadingClearsTheIndex() {
        XCTAssertEqual(OwnSpotlightSync.step(photoCount: 0, loaded: true, signedIn: true), .clear)
        XCTAssertEqual(OwnSpotlightSync.step(photoCount: 0, loaded: false, signedIn: true), .wait)
        XCTAssertEqual(OwnSpotlightSync.step(photoCount: 3, loaded: true, signedIn: true), .replace)
        XCTAssertEqual(OwnSpotlightSync.step(photoCount: 0, loaded: true, signedIn: false), .wait)
        XCTAssertNotEqual(OwnSpotlightSync.key(photos: [], loaded: false, ownerId: "me"),
                          OwnSpotlightSync.key(photos: [], loaded: true, ownerId: "me"), "読み終えても見直さない")
    }

    /// 🔴 ほかの人の写真は載せない（「他人の写真は、その人のもの」）
    func testOnlyOwnPublishedPhotosAreIndexed() throws {
        let photos = [try photo("a", owner: "me"), try photo("b", owner: "someone"),
                      try photo("c", owner: "me", published: false)]
        let ids = OwnSpotlight.entries(photos: photos, trips: [], ownerId: "me").map(\.id)
        XCTAssertEqual(ids, ["photo:a"])
    }

    /// 旅は、中の写真が全部自分の公開の写真のときだけ
    func testTripsWithOthersPhotosAreSkipped() throws {
        let mine = [try photo("a", owner: "me", date: "2026-11-03"), try photo("b", owner: "me", date: "2026-11-04")]
        let trips = TripBook.shelfTrips(from: mine)
        XCTAssertFalse(trips.isEmpty)
        let entries = OwnSpotlight.entries(photos: mine, trips: trips, ownerId: "me")
        XCTAssertEqual(entries.filter { $0.id.hasPrefix(OwnSpotlight.tripPrefix) }.count, trips.count)
        XCTAssertTrue(entries.first?.title.contains("伏見稲荷大社") == true)

        let others = OwnSpotlight.entries(photos: [mine[0]], trips: trips, ownerId: "me")
        XCTAssertTrue(others.allSatisfy { !$0.id.hasPrefix(OwnSpotlight.tripPrefix) })
    }

    /// ログインしていない（持ち主が分からない）なら何も載せない
    func testNothingWithoutOwner() throws {
        XCTAssertTrue(OwnSpotlight.entries(photos: [try photo("a", owner: "me")], trips: [], ownerId: "").isEmpty)
    }

    func testRoutes() {
        XCTAssertEqual(OwnSpotlight.route(forIdentifier: "trip:abc"), .trips)
        XCTAssertEqual(OwnSpotlight.route(forIdentifier: "photo:abc"), .posts)
        XCTAssertNil(OwnSpotlight.route(forIdentifier: "photo:"))
        XCTAssertNil(OwnSpotlight.route(forIdentifier: "https://example.com"))
    }

    func testPhotoEntryReadsPlaceAndDay() throws {
        let entry = OwnSpotlight.photoEntry(try photo("a", owner: "me", date: "2025-11-03"))
        XCTAssertEqual(entry.detail, "伏見稲荷大社、2025年11月3日")
        XCTAssertTrue(entry.keywords.contains("伏見稲荷大社"))
    }

    /// Siri の言葉の終わりを落とす
    func testShortcutPlaceQuery() {
        XCTAssertEqual(ShortcutPlace.query("京都の写真を見せて"), "京都")
        XCTAssertEqual(ShortcutPlace.query(" 伏見稲荷大社 "), "伏見稲荷大社")
        XCTAssertNil(ShortcutPlace.query("の写真"))
        XCTAssertNil(ShortcutPlace.query("  "))
    }
}
