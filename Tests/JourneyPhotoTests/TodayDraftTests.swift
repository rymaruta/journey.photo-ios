import XCTest
@testable import JourneyPhoto

/// 今日撮った写真の札（`TodayDraft`・2026-12-21・板 41b）
final class TodayDraftTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tokyo
        return c
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// 端末の写真は新しい順。21日（今日）に家の近くで4枚（1枚は位置なし）、20日に2枚
    private var shots: [LibraryShot] {
        [
            LibraryShot(id: "t4", date: date(21, 18), lat: 35.3197, lng: 139.5466),
            LibraryShot(id: "t3", date: date(21, 15), lat: nil, lng: nil),
            LibraryShot(id: "t2", date: date(21, 10), lat: 35.3255, lng: 139.5515),
            LibraryShot(id: "t1", date: date(21, 9), lat: 35.3256, lng: 139.5516),
            LibraryShot(id: "y2", date: date(20, 22), lat: 35.68, lng: 139.76),
            LibraryShot(id: "y1", date: date(20, 8), lat: 35.68, lng: 139.76),
        ]
    }

    func testCollectsOnlyTodaysShotsInTimeOrder() throws {
        let trip = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], now: date(21, 20), timeZone: tokyo))
        XCTAssertEqual(trip.id, "today:2026-12-21")
        XCTAssertTrue(TodayDraft.isToday(trip))
        XCTAssertEqual(trip.shots.map(\.id), ["t1", "t2", "t3", "t4"])
        XCTAssertEqual(trip.days.map(\.key), ["2026-12-21"])
        XCTAssertEqual(trip.postedCount, 0)
    }

    /// 位置の付いた写真があれば、それだけを初めから選ぶ（保存した画像やもらった写真を、選んだ形で公開へ送らない・2026-12-22）
    func testSavedImagesAreShownButNotPicked() throws {
        let mixed = [LibraryShot(id: "cam1", date: date(21, 9), lat: 35.3, lng: 139.5),
                     LibraryShot(id: "saved", date: date(21, 10), lat: nil, lng: nil),
                     LibraryShot(id: "cam2", date: date(21, 11), lat: 35.3, lng: 139.5)]
        let trip = try XCTUnwrap(TodayDraft.trip(shots: mixed, posted: [], now: date(21, 20), timeZone: tokyo))
        XCTAssertEqual(trip.shots.map(\.id), ["cam1", "saved", "cam2"], "並べるのは全部")
        XCTAssertEqual(DevelopTrips.frames(of: trip), ["cam1", "cam2"])
        XCTAssertEqual(TripAlbumDraft.initialSelection(trip), ["cam1", "cam2"])
    }

    /// 位置の付いた写真が1枚も無い日（カメラの位置情報がオフの人）は、全部から選ぶ
    func testFramesUseEveryShotWhenNoneHasLocation() throws {
        let shots = self.shots.map { LibraryShot(id: $0.id, date: $0.date, lat: nil, lng: nil) }
        let trip = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], now: date(21, 20), timeZone: tokyo))
        XCTAssertEqual(DevelopTrips.frames(of: trip), ["t1", "t2", "t3", "t4"])
        XCTAssertEqual(TripAlbumDraft.initialSelection(trip), ["t1", "t2", "t3", "t4"])
    }

    /// 多ければ1日の中で均等に間引き、上限の枚数にそろえる
    func testFramesThinOutEvenlyToTheLimit() throws {
        let many = (0..<25).map { LibraryShot(id: "m\($0)", date: date(21, 8, $0 * 2), lat: nil, lng: nil) }
        let trip = try XCTUnwrap(TodayDraft.trip(shots: many, posted: [], now: date(21, 20), timeZone: tokyo))
        let frames = DevelopTrips.frames(of: trip)
        XCTAssertEqual(frames.count, DevelopTrips.frameLimit)
        XCTAssertEqual(Set(frames).count, frames.count, "同じ写真を2度選ばない")
        XCTAssertEqual(frames.first, "m1")
        XCTAssertEqual(frames.last, "m23")
    }

    /// 載せた写真は撮影日時（壁時計）で外し、数だけ残す。合わない投稿があっても札は消さない
    func testDropsPostedShotsByWallStamp() throws {
        let posted = [
            LibraryTrips.PostedShot(key: "2026-12-21", coords: nil, stamp: "2026-12-21T10:00:01"),
            LibraryTrips.PostedShot(key: "2026-12-21", coords: nil, stamp: "2026-12-21T12:34:56"),
            LibraryTrips.PostedShot(key: "2026-12-21", coords: nil, stamp: nil),
            LibraryTrips.PostedShot(key: "2026-12-20", coords: nil, stamp: "2026-12-21T09:00:00"),
        ]
        let trip = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: posted, now: date(21, 20), timeZone: tokyo))
        XCTAssertEqual(trip.shots.map(\.id), ["t1", "t3", "t4"])
        XCTAssertEqual(trip.postedCount, 1)
    }

    func testNoCardBelowTwoShots() {
        let one = [LibraryShot(id: "t1", date: date(21, 9), lat: nil, lng: nil)]
        XCTAssertNil(TodayDraft.trip(shots: one, posted: [], now: date(21, 20), timeZone: tokyo))
        XCTAssertNil(TodayDraft.trip(shots: shots, posted: [], now: date(22, 8), timeZone: tokyo),
                     "次の日の朝には、前の日の写真を今日の札に出さない")
        let posted = [LibraryTrips.PostedShot(key: "2026-12-21", coords: nil, stamp: "2026-12-21T09:00:00"),
                      LibraryTrips.PostedShot(key: "2026-12-21", coords: nil, stamp: "2026-12-21T10:00:00"),
                      LibraryTrips.PostedShot(key: "2026-12-21", coords: nil, stamp: "2026-12-21T15:00:00")]
        XCTAssertNil(TodayDraft.trip(shots: shots, posted: posted, now: date(21, 20), timeZone: tokyo),
                     "載せ終えて1枚しか残らなければ出さない")
    }

    func testWordsSayTodayNotTrip() throws {
        let trip = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], now: date(21, 20), timeZone: tokyo))
        XCTAssertEqual(DeviceTrips.tripTitle(of: trip, name: nil), "今日の写真")
        XCTAssertEqual(DeviceTrips.tripTitle(of: trip, name: "長谷寺"), "長谷寺の写真")
        XCTAssertEqual(TripAlbumDraft.summary(trip, places: []), "今日　4枚")
        XCTAssertEqual(TripAlbumDraft.reviewSubtitle(trip), "今日、場所ごと")
        for text in [TodayDraft.eyebrow, TodayDraft.closeLabel, TodayDraft.closeHint] {
            XCTAssertFalse(text.contains("・") || text.contains("旅"), text)
        }
    }

    func testPlaceNameIsTheSpotWithMostShots() {
        let places = [
            TripAlbumDraft.Place(slug: "hase", name: "長谷寺", shotIds: ["a"]),
            TripAlbumDraft.Place(slug: "meigetsu", name: "明月院", shotIds: ["b", "c"]),
            TripAlbumDraft.Place(slug: nil, name: "そのほかの写真", shotIds: ["d", "e", "f"]),
        ]
        XCTAssertEqual(TodayDraft.placeName(places), "明月院")
        XCTAssertNil(TodayDraft.placeName([TripAlbumDraft.Place(slug: nil, name: "そのほかの写真", shotIds: ["d"])]))
    }
}
