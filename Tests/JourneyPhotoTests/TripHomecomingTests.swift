import XCTest
@testable import JourneyPhoto

/// 旅から帰った旅行プランの「おかえりなさい」の札（`TripHomecoming`・最高の案「新しい案」1・2026-12-21）
final class TripHomecomingTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func photo(_ id: String, spotId: String, date: String) throws -> Photo {
        let obj: [String: Any] = ["id": id, "src": "https://example.com/\(id).jpg", "spotId": spotId, "date": date]
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: obj))
    }

    private func at(_ day: Int, _ hour: Int) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tokyo
        return c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private let a = TripItem.spot(spotId: "sp_a", note: nil)
    private let b = TripItem.spot(spotId: "sp_b", note: nil)
    private let c = TripItem.spot(spotId: "sp_c", note: nil)
    private let place = TripItem.location(slug: "x", note: nil)

    /// 写真の無い観光スポットを日程の順に。撮影地だけの場所、これからの日、日付の無い日は数えない
    func testMissingSpotsInOrder() throws {
        let mine = [try photo("p1", spotId: "sp_a", date: "2026-12-12")]
        let days: [(date: String?, items: [TripItem])] = [
            ("2026-12-12", [a, b, place]),
            ("2026-12-13", [c]),
            ("2026-12-25", [TripItem.spot(spotId: "sp_future", note: nil)]),
            (nil, [TripItem.spot(spotId: "sp_nodate", note: nil)]),
        ]
        let missing = TripHomecoming.missingSpots(days: days, today: "2026-12-21", mine: mine)
        XCTAssertEqual(missing, [b, c])
    }

    /// 同じ観光スポットを2日入れていて、どちらかの日に撮っていれば数えない。2回は数えない
    func testSameSpotOnTwoDaysCountsOnce() throws {
        let mine = [try photo("p1", spotId: "sp_a", date: "2026-12-13")]
        let days: [(date: String?, items: [TripItem])] = [("2026-12-12", [a, b]), ("2026-12-13", [a, b])]
        XCTAssertEqual(TripHomecoming.missingSpots(days: days, today: "2026-12-21", mine: mine), [b])
    }

    /// 札は帰着済みのプランだけ（旅の途中、今日が帰着の日のうちは出さない）
    func testCardOnlyAfterTheTrip() {
        XCTAssertTrue(TripHomecoming.showsCard(end: "2026-12-14", today: "2026-12-21", missing: 2))
        XCTAssertFalse(TripHomecoming.showsCard(end: "2026-12-21", today: "2026-12-21", missing: 2))
        XCTAssertFalse(TripHomecoming.showsCard(end: "2026-12-14", today: "2026-12-21", missing: 0))
        XCTAssertFalse(TripHomecoming.showsCard(end: nil, today: "2026-12-21", missing: 2))
    }

    /// 旅の日の端末の写真だけを、日時順に一冊にする。載せた写真は撮影日時で外す
    func testTripCollectsShotsOfTheTripDays() throws {
        let shots = [
            LibraryShot(id: "before", date: at(11, 20), lat: 30.3, lng: 130.5),
            LibraryShot(id: "d1b", date: at(12, 15), lat: 30.36, lng: 130.58),
            LibraryShot(id: "d1a", date: at(12, 9), lat: 30.36, lng: 130.58),
            LibraryShot(id: "d3", date: at(14, 23), lat: 30.3, lng: 130.6),
            LibraryShot(id: "after", date: at(15, 8), lat: 35.68, lng: 139.76),
        ]
        let trip = try XCTUnwrap(TripHomecoming.trip(planId: "p1", start: "2026-12-12", end: "2026-12-14",
                                                     shots: shots, posted: [], timeZone: tokyo))
        XCTAssertEqual(trip.id, "plan:p1")
        XCTAssertTrue(TripHomecoming.isPlan(trip))
        XCTAssertFalse(TodayDraft.isToday(trip))
        XCTAssertEqual(trip.shots.map(\.id), ["d1a", "d1b", "d3"])

        let posted = [LibraryTrips.PostedShot(key: "2026-12-12", coords: nil, stamp: "2026-12-12T09:00:00")]
        let kept = try XCTUnwrap(TripHomecoming.trip(planId: "p1", start: "2026-12-12", end: "2026-12-14",
                                                     shots: shots, posted: posted, timeZone: tokyo))
        XCTAssertEqual(kept.shots.map(\.id), ["d1b", "d3"])
        XCTAssertEqual(kept.postedCount, 1)
    }

    /// グループに足して送っている写真、下書きに置いた写真は、札の枚数にも見直しにも入れない。残りが足りなければ一冊を作らない（2026-12-30）
    func testPhotosBeingPostedAreLeftOut() throws {
        let shots = (0..<4).map { LibraryShot(id: "k\($0)", date: at(12, 9 + $0), lat: 30.36, lng: 130.58) }
        func trip(loose: Set<String>) -> LibraryTrip? {
            TripHomecoming.trip(planId: "p1", start: "2026-12-12", end: "2026-12-14", shots: shots, posted: [], loose: loose, timeZone: tokyo)
        }
        let left = try XCTUnwrap(trip(loose: ["k0", "k2"]))
        XCTAssertEqual(left.shots.map(\.id), ["k1", "k3"], "送っている写真を、もう一度差し出した")
        XCTAssertEqual(left.postedCount, 0, "まだ上がっていない写真を、載せた枚数に数えた")
        XCTAssertNil(trip(loose: ["k0", "k1", "k2"]))
    }

    /// 旅の日の写真が少ない、日付が無ければ一冊を作らない（札は1か所目の投稿の画面へ）
    func testNoTripWhenTooFewOrNoDates() {
        let one = [LibraryShot(id: "x", date: at(12, 9), lat: nil, lng: nil)]
        XCTAssertNil(TripHomecoming.trip(planId: "p", start: "2026-12-12", end: "2026-12-14", shots: one, posted: [],
                                         timeZone: tokyo))
        XCTAssertNil(TripHomecoming.trip(planId: "p", start: nil, end: nil, shots: one + one, posted: [],
                                         timeZone: tokyo))
    }

    /// 札の字。中黒で区切らない
    func testTexts() {
        XCTAssertEqual(TripHomecoming.line(missing: 3), L("写真をまだ載せていない場所が 3か所あります",
                                                          "3 places on this trip have no photo yet"))
        XCTAssertEqual(TripHomecoming.button(hasLibrary: false, first: "千尋の滝"),
                       L("「千尋の滝」の写真を載せる", "Post a photo of 千尋の滝"))
        for text in [TripHomecoming.libraryLine(count: 24), TripHomecoming.button(hasLibrary: true, first: nil)] {
            XCTAssertFalse(text.contains("・"))
        }
    }
}
