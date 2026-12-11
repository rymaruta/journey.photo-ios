import XCTest
@testable import JourneyPhoto

/// 旅の下書き（案3・`TripAlbumDraft`）
final class TripAlbumDraftTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func date(_ day: Int, _ hour: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    /// 伏見稲荷の近くで3枚、清水寺の近くで2枚、どこにも当たらない1枚
    private func trip() -> LibraryTrip {
        let shots = [
            LibraryShot(id: "a1", date: date(6, 9), lat: 34.9671, lng: 135.7727),
            LibraryShot(id: "a2", date: date(6, 10), lat: 34.9675, lng: 135.7730),
            LibraryShot(id: "b1", date: date(7, 9), lat: 34.9949, lng: 135.7850),
            LibraryShot(id: "x1", date: date(7, 12), lat: 35.0500, lng: 135.7000),
            LibraryShot(id: "a3", date: date(8, 9), lat: 34.9668, lng: 135.7725),
            LibraryShot(id: "b2", date: date(8, 15), lat: 34.9950, lng: 135.7851),
        ]
        let days = LibraryTrip.Day(key: "2026-12-06", number: 1, month: 12, day: 6, shots: shots, center: nil)
        return LibraryTrip(id: "a1", shots: shots, start: shots[0].date, end: shots[5].date, days: [days],
                           center: nil, timeZone: tokyo)
    }

    private func spots() throws -> [OfficialSpot] {
        [
            try AskSamples.spot("fushimi", name: "伏見稲荷大社", prefecture: "京都府", city: "京都市", lat: 34.9671, lng: 135.7727),
            try AskSamples.spot("kiyomizu", name: "清水寺", prefecture: "京都府", city: "京都市", lat: 34.9949, lng: 135.7850),
            try AskSamples.spot("far", name: "遠い所", prefecture: "京都府", city: "京都市", lat: 35.3000, lng: 135.9000),
        ]
    }

    func testGroupsShotsByNearestSpotAndPutsOthersLast() throws {
        let places = TripAlbumDraft.places(trip(), spots: try spots())
        XCTAssertEqual(places.map(\.id), ["fushimi", "kiyomizu", "other"])
        XCTAssertEqual(places[0].shotIds, ["a1", "a2", "a3"])
        XCTAssertEqual(places[1].shotIds, ["b1", "b2"])
        XCTAssertEqual(places[2].shotIds, ["x1"])
        XCTAssertFalse(places[2].isNamed)
    }

    func testSummaryAndChips() throws {
        let t = trip()
        let places = TripAlbumDraft.places(t, spots: try spots())
        XCTAssertEqual(TripAlbumDraft.dateRange(t), L("12月6日〜8日", "Dec 6 to 8"))
        XCTAssertEqual(TripAlbumDraft.summary(t, places: places), L("12月6日〜8日　6枚　2か所", "Dec 6 to 8, 6 photos, 2 places"))
        XCTAssertEqual(TripAlbumDraft.chips(places), ["伏見稲荷大社 3", "清水寺 2"])
        XCTAssertEqual(TripAlbumDraft.chips(places, limit: 1), ["伏見稲荷大社 3", L("ほか1か所", "1 more place")])
        // 観光スポットが読めていなければ「か所」は言わない
        XCTAssertEqual(TripAlbumDraft.summary(t, places: TripAlbumDraft.places(t, spots: [])),
                       L("12月6日〜8日　6枚", "Dec 6 to 8, 6 photos"))
    }

    func testToggleRespectsUploadLimit() {
        let full = Set((0..<TripAlbumDraft.maxSelection).map { "p\($0)" })
        let refused = TripAlbumDraft.toggle("new", in: full)
        XCTAssertTrue(refused.refused)
        XCTAssertEqual(refused.selected, full)
        let removed = TripAlbumDraft.toggle("p0", in: full)
        XCTAssertFalse(removed.refused)
        XCTAssertFalse(removed.selected.contains("p0"))
        XCTAssertEqual(TripAlbumDraft.toggle("new", in: removed.selected).selected.count, TripAlbumDraft.maxSelection)
    }

    func testUploadOrderFollowsTrip() {
        XCTAssertEqual(TripAlbumDraft.uploadOrder(trip(), selected: ["b2", "a1", "x1"]), ["a1", "x1", "b2"])
    }

    func testLaterHidesForThreeDaysThenSecondLaterCloses() {
        let defaults = UserDefaults(suiteName: "TripAlbumDraftTests")!
        defaults.removePersistentDomain(forName: "TripAlbumDraftTests")
        defer { defaults.removePersistentDomain(forName: "TripAlbumDraftTests") }
        let store = DevelopProgressStore(defaults: defaults)
        let now = date(9, 9)
        store.later("a1", for: "u1", now: now)
        XCTAssertEqual(store.hidden(for: "u1", now: now.addingTimeInterval(2 * 86_400)), ["a1"])
        XCTAssertTrue(store.hidden(for: "u1", now: now.addingTimeInterval(3 * 86_400 + 1)).isEmpty, "3日たったらもう一度出す")
        store.later("a1", for: "u1", now: now.addingTimeInterval(3 * 86_400 + 60))
        XCTAssertEqual(store.hidden(for: "u1", now: now.addingTimeInterval(30 * 86_400)), ["a1"], "2回目の「あとで」はもう出さない")
    }

    func testOldProgressWithoutLaterStillDecodes() throws {
        let old = #"{"decisions":{},"closed":false,"updatedAt":0}"#
        let decoded = try JSONDecoder().decode(DevelopProgress.self, from: Data(old.utf8))
        XCTAssertNil(decoded.laterAt)
    }
}
