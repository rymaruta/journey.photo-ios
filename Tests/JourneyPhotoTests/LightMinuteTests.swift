import XCTest
@testable import JourneyPhoto

/// 光の時刻は、見出しと行で同じ分になる（1.6.30・2026-12-28）。見出しは四捨五入、行は切り捨てで1分ずれていた
final class LightMinuteTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func at(_ iso: String) throws -> Date { try XCTUnwrap(ISO8601DateFormatter().date(from: iso)) }

    func testHeadingAndRowAgreeAroundHalfAMinute() throws {
        for (iso, want) in [("2026-12-25T16:32:29+09:00", "16:32"), ("2026-12-25T16:32:30+09:00", "16:33")] {
            let set = try at(iso)
            let heading = try XCTUnwrap(SunTimes.clock(set, in: tokyo))
            XCTAssertEqual(heading, want)
            let sun = TripDraft.Sun(sunrise: nil, sunset: heading, sunriseDate: nil, sunsetDate: set, goldenStart: set, zone: tokyo)
            let light = try XCTUnwrap(TripTimes.light(sun))
            XCTAssertEqual(light.sunset.map(TripTimes.clock), want, "日の入りの行が見出しとずれた")
            XCTAssertEqual(light.goldenStart.map(TripTimes.clock), want, "斜光の行が見出しとずれた")
        }
        // 今の時刻は切り捨てのまま
        XCTAssertEqual(TripTimes.minuteOfDay(try at("2026-12-25T16:32:59+09:00"), zone: tokyo), 16 * 60 + 32)
    }

    /// 四捨五入で日付をまたいでも、その日の初め（0:00）にしない
    func testRoundingPastMidnightStaysAtTheEndOfTheDay() throws {
        XCTAssertEqual(TripTimes.lightMinute(try at("2026-06-21T23:59:40+09:00"), zone: tokyo), 24 * 60)
        XCTAssertEqual(TripTimes.lightMinute(try at("2026-06-21T00:00:10+09:00"), zone: tokyo), 0)
        XCTAssertNil(TripTimes.lightMinute(nil, zone: tokyo))
    }

    /// 「今から回る道」と「旅のいま」も、1年のどの日でも見出しと同じ分
    func testRouteAndTripNowAgreeWithTheHeading() throws {
        let here = Photo.Coords(lat: 36.56, lng: 136.66)
        let start = try at("2026-01-01T12:00:00+09:00")
        for day in stride(from: 0, to: 365, by: 5) {
            let noon = start.addingTimeInterval(Double(day) * 86_400)
            let input = NowRoute.input(here: here, at: noon, zone: tokyo, wished: [])
            let sun = try XCTUnwrap(SunTimes.compute(input.today, lat: here.lat, lng: here.lng))
            func minute(_ date: Date?) throws -> Int {
                let parts = try XCTUnwrap(SunTimes.clock(date, in: tokyo)).split(separator: ":").compactMap { Int($0) }
                return try XCTUnwrap(parts.first) * 60 + XCTUnwrap(parts.last)
            }
            XCTAssertEqual(input.sunrise, try minute(sun.sunrise), input.today)
            XCTAssertEqual(input.light?.sunset, try minute(sun.sunset), input.today)
            XCTAssertEqual(input.light?.goldenStart, try minute(sun.eveningGolden.start), input.today)
            let line = TripNow.lightLine(ymd: input.today, coords: here, now: noon, zone: tokyo)
            XCTAssertEqual(line, TripNow.lightLine(now: 12 * 60, sunset: try minute(sun.sunset)), input.today)
            XCTAssertNotNil(line)
        }
        XCTAssertNil(TripNow.lightLine(ymd: "2026-01-02", coords: here, now: start, zone: tokyo), "今日でない日に言った")
    }
}
