import XCTest
@testable import JourneyPhoto

/// 観光スポットの「撮影に向く時間帯」の1日の光の帯（頁29 案1・2026-12-16）
final class SpotDayBandTests: XCTestCase {

    private func kyoto() throws -> SpotDayBand {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-07T03:00:00Z"))
        return try XCTUnwrap(SpotDayBand.make(country: "日本", timeZone: nil, lat: 34.967, lng: 135.773, now: now))
    }

    /// 帯は 夜 → 青 → 金 → 昼 → 金 → 青 → 夜 の順で、すき間なく目盛りの端から端まで
    func testSegmentsCoverAxisInOrder() throws {
        let band = try kyoto()
        XCTAssertEqual(band.segments.map(\.kind), [.night, .blue, .golden, .day, .golden, .blue, .night])
        XCTAssertEqual(band.segments.first?.start, band.axisStart)
        XCTAssertEqual(band.segments.last?.end, band.axisEnd)
        for (a, b) in zip(band.segments, band.segments.dropFirst()) { XCTAssertEqual(a.end, b.start) }
        XCTAssertEqual(band.axisStartHour, 5)
        XCTAssertEqual(band.axisEndHour, 19)
        XCTAssertTrue(band.clock(band.sunrise).hasPrefix("6:") || band.clock(band.sunrise).hasPrefix("7:"))
        XCTAssertTrue(band.clock(band.sunset).hasPrefix("16:"))
        XCTAssertNotNil(band.tomorrowBlueStart)
    }

    /// 上の1行: 時間帯の中、次の時間帯まで、夕方のブルーアワーのあと
    func testStatus() throws {
        let band = try kyoto()
        let evening = band.phases[2]
        XCTAssertEqual(band.status(at: evening.start - 34), L("夕方のゴールデンアワーまで あと34分", "Evening golden hour in 34 min"))
        XCTAssertEqual(band.status(at: evening.start + 1),
                       L("いまは夕方のゴールデンアワー。\(band.clock(evening.end)) まで", "Evening golden hour now, until \(band.clock(evening.end))"))
        let wait = SpotDayBand.duration(evening.start - 12 * 60)
        XCTAssertEqual(band.status(at: 12 * 60), L("夕方のゴールデンアワーまで あと\(wait)", "Evening golden hour in \(wait)"))
        let late = band.phases[3].end + 10
        XCTAssertEqual(band.status(at: late), L("明日の朝のブルーアワーは \(band.tomorrowBlueStart!) から",
                                                "Tomorrow's blue hour starts at \(band.tomorrowBlueStart!)"))
        XCTAssertNil(band.status(at: 1440))
    }

    func testDuration() {
        XCTAssertEqual(SpotDayBand.duration(34), L("34分", "34 min"))
        XCTAssertEqual(SpotDayBand.duration(130), L("2時間10分", "2 h 10 min"))
        XCTAssertEqual(SpotDayBand.duration(180), L("3時間", "3 h"))
    }

    /// 今の線は帯の中だけ。位置は左端0、右端1
    func testNowPosition() throws {
        let band = try kyoto()
        XCTAssertEqual(band.fraction(band.axisStart), 0)
        XCTAssertEqual(band.fraction(band.axisEnd), 1)
        XCTAssertFalse(band.showsNow(3 * 60))
        XCTAssertTrue(band.showsNow(12 * 60))
        XCTAssertEqual(band.minute(of: band.dayStart.addingTimeInterval(15 * 3600 + 12 * 60)), 15 * 60 + 12)
    }

    /// 白夜の頃の北の果て（ブルーアワーの端が無い日）は帯を作らない（札は3つの時刻に戻る）
    func testNoBandWhenEdgesMissing() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-06-21T03:00:00Z"))
        XCTAssertNil(SpotDayBand.make(country: "ノルウェー", timeZone: "Europe/Oslo", lat: 78.22, lng: 15.65, now: now))
    }

    /// 夏の北海道は朝のブルーアワーが5時より前なので、目盛りを広げる。棒も同じ目盛りにそろえる
    func testAxisWidensAndHoursPad() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-06-21T03:00:00Z"))
        let band = try XCTUnwrap(SpotDayBand.make(country: "日本", timeZone: nil, lat: 43.06, lng: 141.35, now: now))
        XCTAssertLessThan(band.axisStartHour, 5)
        XCTAssertGreaterThan(band.axisEndHour, 19)
        let hours = try XCTUnwrap(SpotShotHours.hours(fromHours: Array(repeating: 10, count: 10)))
        let padded = hours.padded(firstHour: band.axisStartHour, lastHour: band.axisEndHour - 1)
        XCTAssertEqual(padded.firstHour, band.axisStartHour)
        XCTAssertEqual(padded.lastHour, band.axisEndHour - 1)
        XCTAssertEqual(padded.total, hours.total)
        XCTAssertEqual(padded.peaks, hours.peaks)
        XCTAssertEqual(padded.counts.reduce(0, +), 10)
    }
}
