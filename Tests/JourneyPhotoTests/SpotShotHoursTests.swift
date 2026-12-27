import XCTest
@testable import JourneyPhoto

/// 観光スポットの「おすすめの時間」の、写真が多く撮られた時間（案6・2026-12-11）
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

    /// 時の頭の0は付けない
    func testClockText() {
        XCTAssertEqual(SpotShotHours.clockText("06:58"), "6:58")
        XCTAssertEqual(SpotShotHours.clockText("16:45"), "16:45")
    }

    /// 読み上げは棒の代わりに言葉で
    func testSpoken() throws {
        let h = try XCTUnwrap(SpotShotHours.hours(fromHours: Array(repeating: 7, count: 10) + Array(repeating: 16, count: 8)))
        XCTAssertEqual(SpotShotHours.spoken(h), L("多く撮られたのは7時台と16時台。18枚から", "Most photos were taken around 7:00s and 16:00s, from 18 photos"))
    }
}
