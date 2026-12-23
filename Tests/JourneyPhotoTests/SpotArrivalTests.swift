import XCTest
@testable import JourneyPhoto

/// 観光スポットの頁の「着く頃の光」（頁40 案2・2026-12-19）。着く時刻と、日の出・日の入り・光の時間帯との前後
final class SpotArrivalTests: XCTestCase {

    /// 京都の冬の日（日の出 7時前、日の入り 16時台）
    private func kyoto() throws -> SpotDayBand {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-07T03:00:00Z"))
        return try XCTUnwrap(SpotDayBand.make(country: "日本", timeZone: nil, lat: 34.967, lng: 135.773, now: now))
    }

    /// その土地の今日の `minute` 分に着くように、`travel` 秒前に出た「いま」
    private func now(_ band: SpotDayBand, arriving minute: Int, travel: Int) -> Date {
        band.dayStart.addingTimeInterval(TimeInterval(minute * 60 - travel))
    }

    private func line(_ band: SpotDayBand, arriving minute: Int, travel: Int = 72 * 60) -> SpotArrival.Line? {
        SpotArrival.line(band: band, now: now(band, arriving: minute, travel: travel), travelSeconds: travel)
    }

    // MARK: - 夕方

    /// 板 40d の例: 日の入りの26分前に着く → 夕焼けの光に間に合う。着く時刻は帯と同じ書き方
    func testArriveBeforeSunsetInEveningGolden() throws {
        let band = try kyoto()
        let m = band.sunset - 26
        XCTAssertGreaterThanOrEqual(m, band.phases[2].start, "例の前提: 夕方のゴールデンアワーの中")
        let l = try XCTUnwrap(line(band, arriving: m))
        XCTAssertEqual(l.minute, m)
        XCTAssertEqual(l.time, band.clock(m))
        XCTAssertEqual(l.headline, L("いま出ると \(band.clock(m)) に着きます", "Leave now and arrive at \(band.clock(m))"))
        XCTAssertEqual(l.detail, L("日の入りの26分前。夕焼けの光に間に合います", "26 min before sunset. In time for the evening glow"))
    }

    /// 日の入りちょうどは「頃」。日の入りのあと、ゴールデンアワーの終わりまでは「終わりに間に合います」
    func testArriveAtAndAfterSunset() throws {
        let band = try kyoto()
        XCTAssertEqual(line(band, arriving: band.sunset)?.detail,
                       L("日の入りの頃。夕焼けの光に間に合います", "Around sunset. In time for the evening glow"))
        let after = band.sunset + 5
        XCTAssertLessThan(after, band.phases[2].end, "前提: 日の入りの5分後はまだゴールデンアワー")
        XCTAssertEqual(line(band, arriving: after)?.detail,
                       L("日の入りの5分後。夕焼けの光の終わりに間に合います", "5 min after sunset. In time for the end of the evening glow"))
    }

    /// 夕方のブルーアワーに着く
    func testArriveInEveningBlue() throws {
        let band = try kyoto()
        let m = band.phases[3].start + 1
        let d = SpotDayBand.duration(m - band.sunset)
        XCTAssertEqual(line(band, arriving: m)?.detail,
                       L("日の入りの\(d)後。ブルーアワーに間に合います", "\(d) after sunset. In time for the blue hour"))
    }

    /// 着くのが光の後（いまはまだ光がある）→ 間に合わないと言う
    func testArriveAfterTodaysLight() throws {
        let band = try kyoto()
        let m = band.phases[3].end + 30
        let d = SpotDayBand.duration(m - band.sunset)
        let l = try XCTUnwrap(line(band, arriving: m, travel: 3 * 3600))
        XCTAssertEqual(l.detail, L("日の入りの\(d)後。今日の光には間に合いません", "\(d) after sunset. Too late for today's light"))
    }

    /// 昼に着く → 夕焼けの光が何時からかを添える
    func testArriveMidday() throws {
        let band = try kyoto()
        let m = 12 * 60
        let d = SpotDayBand.duration(band.sunset - m)
        let from = band.clock(band.phases[2].start)
        XCTAssertEqual(line(band, arriving: m)?.detail,
                       L("日の入りの\(d)前。夕焼けの光は \(from) から", "\(d) before sunset. The evening glow starts at \(from)"))
    }

    // MARK: - 朝

    /// 朝のブルーアワーより前に着く（日の出前）
    func testArriveBeforeMorningBlue() throws {
        let band = try kyoto()
        let m = band.phases[0].start - 40
        let d = SpotDayBand.duration(band.sunrise - m)
        XCTAssertEqual(line(band, arriving: m, travel: 30 * 60)?.detail,
                       L("日の出の\(d)前。朝のブルーアワーから撮れます", "\(d) before sunrise. You can shoot from the morning blue hour"))
    }

    /// 朝のブルーアワーの中に着く
    func testArriveInMorningBlue() throws {
        let band = try kyoto()
        let m = band.phases[0].start + 2
        let d = SpotDayBand.duration(band.sunrise - m)
        XCTAssertEqual(line(band, arriving: m, travel: 30 * 60)?.detail,
                       L("日の出の\(d)前。朝のブルーアワーに間に合います", "\(d) before sunrise. In time for the morning blue hour"))
    }

    /// 朝のゴールデンアワーの中: 日の出の前・頃・後
    func testArriveInMorningGolden() throws {
        let band = try kyoto()
        let golden = band.phases[1]
        XCTAssertLessThan(golden.start, band.sunrise)
        let before = golden.start + 1
        XCTAssertEqual(line(band, arriving: before, travel: 20 * 60)?.detail,
                       L("日の出の\(SpotDayBand.duration(band.sunrise - before))前。朝焼けの光に間に合います",
                         "\(SpotDayBand.duration(band.sunrise - before)) before sunrise. In time for the morning glow"))
        XCTAssertEqual(line(band, arriving: band.sunrise, travel: 20 * 60)?.detail,
                       L("日の出の頃。朝焼けの光に間に合います", "Around sunrise. In time for the morning glow"))
        let after = golden.end - 1
        XCTAssertEqual(line(band, arriving: after, travel: 20 * 60)?.detail,
                       L("日の出の\(SpotDayBand.duration(after - band.sunrise))後。朝焼けの光に間に合います",
                         "\(SpotDayBand.duration(after - band.sunrise)) after sunrise. In time for the morning glow"))
        // ゴールデンアワーが終わった直後からは、日の入りから数える
        XCTAssertTrue(line(band, arriving: golden.end, travel: 20 * 60)?.detail.contains(L("日の入りの", "before sunset")) == true)
    }

    // MARK: - 出さないとき

    /// 所要時間が無い・0秒は出さない
    func testNoLineWithoutTravel() throws {
        let band = try kyoto()
        let at = band.dayStart.addingTimeInterval(12 * 3600)
        XCTAssertNil(SpotArrival.line(band: band, now: at, travelSeconds: nil))
        XCTAssertNil(SpotArrival.line(band: band, now: at, travelSeconds: 0))
    }

    /// 夜（今日の光がもう終わった）は出さない。光の終わりの1分前なら出す
    func testNoLineAtNight() throws {
        let band = try kyoto()
        let end = band.phases[3].end
        XCTAssertNil(SpotArrival.line(band: band, now: band.dayStart.addingTimeInterval(TimeInterval(end * 60)), travelSeconds: 600))
        XCTAssertNil(SpotArrival.line(band: band, now: band.dayStart.addingTimeInterval(TimeInterval(22 * 3600)), travelSeconds: 600))
        XCTAssertNotNil(SpotArrival.line(band: band, now: band.dayStart.addingTimeInterval(TimeInterval((end - 1) * 60)), travelSeconds: 600))
    }

    /// 着くのが明日になるなら出さない。今が帯の日の外でも出さない
    func testNoLineWhenArrivingTomorrowOrOutsideDay() throws {
        let band = try kyoto()
        let afternoon = band.dayStart.addingTimeInterval(15 * 3600)
        XCTAssertNil(SpotArrival.line(band: band, now: afternoon, travelSeconds: 10 * 3600))
        XCTAssertNil(SpotArrival.line(band: band, now: band.dayStart.addingTimeInterval(-60), travelSeconds: 600))
        XCTAssertNil(SpotArrival.line(band: band, now: band.dayStart.addingTimeInterval(86_400 + 600), travelSeconds: 600))
    }

    /// 着く時刻は分へ四捨五入（29秒は切り捨て、30秒は繰り上げ）
    func testArrivalRoundsToMinute() throws {
        let band = try kyoto()
        let base = band.dayStart.addingTimeInterval(TimeInterval(12 * 3600))
        XCTAssertEqual(SpotArrival.line(band: band, now: base, travelSeconds: 600 + 29)?.minute, 12 * 60 + 10)
        XCTAssertEqual(SpotArrival.line(band: band, now: base, travelSeconds: 600 + 30)?.minute, 12 * 60 + 11)
    }

    // MARK: - 「経路」の下の字

    func testDriveText() {
        XCTAssertEqual(SpotArrival.driveText(72 * 60), L("車 1時間12分", "Drive 1 h 12 min"))
        XCTAssertEqual(SpotArrival.driveText(25 * 60 + 40), L("車 26分", "Drive 26 min"))
        XCTAssertEqual(SpotArrival.driveText(20), L("車 1分", "Drive 1 min"))
        XCTAssertEqual(SpotArrival.driveSpoken(2 * 3600), L("車で2時間", "2 h by car"))
        XCTAssertNil(SpotArrival.driveText(nil))
        XCTAssertNil(SpotArrival.driveText(0))
        XCTAssertNil(SpotArrival.driveSpoken(nil))
    }

    /// 遠すぎる所（国をまたぐなど）は Apple の地図に聞かない
    func testAsksDriveOnlyWhenNear() {
        let tokyo = Photo.Coords(lat: 35.68, lng: 139.77)
        XCTAssertTrue(SpotArrival.asksDrive(from: tokyo, to: Photo.Coords(lat: 35.01, lng: 135.77)))
        XCTAssertFalse(SpotArrival.asksDrive(from: tokyo, to: Photo.Coords(lat: 48.86, lng: 2.35)))
    }

    // MARK: - 控え

    /// 同じスポット・同じ升目から10分以内は使い回す。升目やスポットが違えば聞き直す。10分を過ぎたら捨てる
    func testDriveMemo() {
        var memo = SpotArrival.DriveMemo()
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let here = Photo.Coords(lat: 35.681, lng: 139.767)
        memo.store(4320, slug: "a", origin: here, at: t0)
        XCTAssertEqual(memo.value(slug: "a", origin: Photo.Coords(lat: 35.683, lng: 139.768), now: t0.addingTimeInterval(60)), 4320)
        XCTAssertNil(memo.value(slug: "b", origin: here, now: t0.addingTimeInterval(60)))
        XCTAssertNil(memo.value(slug: "a", origin: Photo.Coords(lat: 35.75, lng: 139.767), now: t0.addingTimeInterval(60)))
        XCTAssertNil(memo.value(slug: "a", origin: here, now: t0.addingTimeInterval(SpotArrival.DriveMemo.lifetime)))
        XCTAssertNil(memo.value(slug: "a", origin: here, now: t0.addingTimeInterval(-1)))
        // 後から足した答えは、初めに聞いた時刻のまま（10分が延びない）
        memo.store(4000, slug: "a", origin: here, at: t0)
        XCTAssertEqual(memo.entry(slug: "a", origin: here, now: t0.addingTimeInterval(599))?.at, t0)
        XCTAssertNil(memo.value(slug: "a", origin: here, now: t0.addingTimeInterval(601)))
    }
}
