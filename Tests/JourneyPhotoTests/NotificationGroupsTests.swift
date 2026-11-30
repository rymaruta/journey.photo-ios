import XCTest
@testable import JourneyPhoto

final class NotificationGroupsTests: XCTestCase {

    private func row(_ t: String?) throws -> AppNotification {
        let time = t.map { "\"t\":\"\($0)\"," } ?? ""
        return try JSONDecoder.api.decode(AppNotification.self, from: Data(
            "{\(time)\"kind\":\"like\",\"byId\":\"u1\",\"photoId\":\"p1\"}".utf8))
    }

    private var now: Date {
        NotificationGroups.parse("2026-09-21T12:00:00.000Z")!
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func testReadsBothISOShapes() {
        XCTAssertNotNil(NotificationGroups.parse("2026-09-21T12:00:00.000Z"))
        XCTAssertNotNil(NotificationGroups.parse("2026-09-21T12:00:00Z"))
        XCTAssertNil(NotificationGroups.parse("きのう"))
    }

    func testBuckets() throws {
        XCTAssertEqual(NotificationGroups.bucket(of: try row("2026-09-21T09:00:00.000Z"),
                                                 now: now, calendar: calendar), .today)
        XCTAssertEqual(NotificationGroups.bucket(of: try row("2026-09-20T23:00:00.000Z"),
                                                 now: now, calendar: calendar), .yesterday)
        XCTAssertEqual(NotificationGroups.bucket(of: try row("2026-09-17T10:00:00.000Z"),
                                                 now: now, calendar: calendar), .thisWeek)
        XCTAssertEqual(NotificationGroups.bucket(of: try row("2026-08-01T10:00:00.000Z"),
                                                 now: now, calendar: calendar), .earlier)
    }

    /// 🔴 **見出しと行の「N日前」が食い違わない。** 経過時間で数えていたので、7暦日前の
    /// 朝より後に届いたお知らせが「今週」の下に「7日前」で出ていた
    func testThisWeekAgreesWithTheDaysAgoLabel() throws {
        let monday = NotificationGroups.parse("2026-09-28T08:00:00.000Z")!
        let t = "2026-09-21T09:00:00.000Z"   // 6日23時間前・暦では7日前
        XCTAssertEqual(NotificationText.ago(t, now: monday, calendar: calendar), L("9月21日", "September 21"))   // 7日前からは日付（2026-11-30）
        XCTAssertEqual(NotificationGroups.bucket(of: try row(t), now: monday, calendar: calendar), .earlier)
        // 端末の時計より少し先（日をまたいだ）は「今日」
        XCTAssertEqual(NotificationGroups.bucket(of: try row("2026-09-29T00:01:00.000Z"),
                                                 now: NotificationGroups.parse("2026-09-28T23:59:00.000Z")!,
                                                 calendar: calendar), .today)
        // 6暦日前は今週
        XCTAssertEqual(NotificationGroups.bucket(of: try row("2026-09-22T01:00:00.000Z"),
                                                 now: monday, calendar: calendar), .thisWeek)
    }

    /// **`now` から数えているか。** システムの時計を見ていると、
    /// このテストは書いた日だけ通って翌日に落ちる（実際に落ちた）
    func testCountsFromTheGivenNowNotTheSystemClock() throws {
        // システムの時計では遠い過去。`now` から見れば「今日」
        let past = NotificationGroups.parse("2001-01-02T09:00:00.000Z")!
        XCTAssertEqual(NotificationGroups.bucket(of: try row("2001-01-02T01:00:00.000Z"),
                                                 now: past, calendar: calendar), .today)
        XCTAssertEqual(NotificationGroups.bucket(of: try row("2001-01-01T23:00:00.000Z"),
                                                 now: past, calendar: calendar), .yesterday)
    }

    /// 時刻の読めないお知らせは**捨てない**。「今日」にも置かない
    func testUnknownTimeGoesToEarlier() throws {
        XCTAssertEqual(NotificationGroups.bucket(of: try row(nil), now: now, calendar: calendar), .earlier)
        XCTAssertEqual(NotificationGroups.bucket(of: try row("壊れた値"), now: now, calendar: calendar), .earlier)
    }

    func testEmptyBucketsAreNotShown() throws {
        let groups = NotificationGroups.grouped([try row("2026-09-21T09:00:00.000Z")],
                                                now: now, calendar: calendar)
        XCTAssertEqual(groups.map(\.bucket), [.today])
    }

    func testOrderWithinAGroupIsKept() throws {
        let rows = [
            try row("2026-09-21T09:00:00.000Z"),
            try row("2026-09-21T11:00:00.000Z"),
        ]
        let groups = NotificationGroups.grouped(rows, now: now, calendar: calendar)
        // サーバーが返した順のまま（並べ替えない）
        XCTAssertEqual(groups.first?.rows.map(\.id), rows.map(\.id))
    }

    func testGroupsComeInTimeOrder() throws {
        let rows = [
            try row("2026-08-01T10:00:00.000Z"),
            try row("2026-09-21T09:00:00.000Z"),
            try row("2026-09-20T09:00:00.000Z"),
        ]
        XCTAssertEqual(NotificationGroups.grouped(rows, now: now, calendar: calendar).map(\.bucket),
                       [.today, .yesterday, .earlier])
    }
}
