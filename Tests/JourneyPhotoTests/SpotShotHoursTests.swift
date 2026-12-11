import XCTest
@testable import JourneyPhoto

/// 観光スポットの「撮影に向く時間帯」（案6・2026-12-11）
final class SpotShotHoursTests: XCTestCase {

    /// 時刻の分かる写真が10枚に満たなければ棒は出さない
    func testNeedsTenPhotos() {
        XCTAssertNil(SpotShotHours.hours(fromHours: Array(repeating: 7, count: 9)))
        XCTAssertNotNil(SpotShotHours.hours(fromHours: Array(repeating: 7, count: 10)))
    }

    /// 山は2つまで。2つ目は1つ目の半分以上で、隣り合わない時だけ
    func testPeaks() throws {
        let list = Array(repeating: 7, count: 10) + Array(repeating: 8, count: 9) + Array(repeating: 16, count: 6) + [12]
        let h = try XCTUnwrap(SpotShotHours.hours(fromHours: list))
        XCTAssertEqual(h.peaks, [7, 16])
        XCTAssertEqual(h.total, 26)
        let low = Array(repeating: 7, count: 10) + Array(repeating: 16, count: 4)
        XCTAssertEqual(SpotShotHours.hours(fromHours: low)?.peaks, [7])
    }

    /// 棒の幅は 5〜18時。外に撮影時刻があれば広げる
    func testRangeWidens() throws {
        let h = try XCTUnwrap(SpotShotHours.hours(fromHours: Array(repeating: 10, count: 10) + [20, 4]))
        XCTAssertEqual(h.firstHour, 4)
        XCTAssertEqual(h.lastHour, 20)
        XCTAssertEqual(h.counts.count, 17)
        XCTAssertEqual(SpotShotHours.barHeight(10, in: h), 1)
    }

    /// 京都の今日の光は、その土地の時計で日の出が日の入りより前
    func testLightInLocalClock() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-07T03:00:00Z"))
        let light = try XCTUnwrap(SpotShotHours.light(country: "日本", timeZone: nil, lat: 34.967, lng: 135.773, now: now))
        XCTAssertTrue(light.sunrise.hasPrefix("6:") || light.sunrise.hasPrefix("7:"), light.sunrise)
        XCTAssertTrue(light.sunset.hasPrefix("16:"), light.sunset)
        XCTAssertTrue(light.glow.hasSuffix("〜\(light.sunset)"))
        XCTAssertEqual(SpotShotHours.clockText("06:58"), "6:58")
        XCTAssertEqual(SpotShotHours.clockText("16:45"), "16:45")
    }

    /// 読み上げは棒の代わりに言葉で
    func testSpoken() throws {
        let h = try XCTUnwrap(SpotShotHours.hours(fromHours: Array(repeating: 7, count: 10) + Array(repeating: 16, count: 8)))
        XCTAssertEqual(SpotShotHours.spoken(h), L("多く撮られたのは7時台と16時台。18枚から", "Most photos were taken around 7:00s and 16:00s, from 18 photos"))
    }
}
