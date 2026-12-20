import XCTest
@testable import JourneyPhoto

/// 構図を重ねて撮るカメラの「光の残り時間」の札（頁40 案3・2026-12-19）
final class ComposeLightTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    /// 京都の冬の日の光の時刻
    private func kyoto() throws -> SunTimes {
        try XCTUnwrap(SunTimes.compute("2026-12-07", lat: 34.967, lng: 135.773))
    }

    private func clock(_ date: Date?) -> String {
        SpotShotHours.clockText(SunTimes.clock(date, in: tokyo) ?? "")
    }

    // MARK: - 夕方

    /// 板 40e の形: 夕方のいい光の最中。残りは帯の終わりまで、棒は経った割合、縁が光る。
    /// 下の一文は日の入りとブルーアワーの終わり
    func testDuringEveningGolden() throws {
        let t = try kyoto()
        let start = try XCTUnwrap(t.eveningGolden.start), end = try XCTUnwrap(t.eveningGolden.end)
        let sunset = try XCTUnwrap(t.sunset)
        let now = sunset.addingTimeInterval(-2 * 60)
        XCTAssertTrue(start < now && now < end)
        let badge = try XCTUnwrap(ComposeLight.badge(t, now: now, in: tokyo))
        let left = Int((end.timeIntervalSince(now) / 60).rounded(.up))
        XCTAssertEqual(badge.title, L("夕方のいい光", "Evening golden light"))
        XCTAssertEqual(badge.remaining, L("あと\(left)分", "\(left) min left"))
        XCTAssertTrue(badge.glowing)
        let progress = try XCTUnwrap(badge.progress)
        XCTAssertEqual(progress, now.timeIntervalSince(start) / end.timeIntervalSince(start), accuracy: 0.0001)
        XCTAssertEqual(badge.note, L("このあと \(clock(sunset)) に日の入り、\(clock(t.eveningBlue.end)) までブルーアワー",
                                     "Next: sunset at \(clock(sunset)), blue hour until \(clock(t.eveningBlue.end))"))
        XCTAssertEqual(badge.spoken, L("夕方のいい光 あと\(left)分。\(badge.note!)", "Evening golden light, \(left) min left. \(badge.note!)"))
    }

    /// 日の入りのあとも、いい光の終わりまでは最中。一文はブルーアワーの終わりだけ
    func testEveningGoldenAfterSunset() throws {
        let t = try kyoto()
        let now = try XCTUnwrap(t.sunset).addingTimeInterval(3 * 60)
        let badge = try XCTUnwrap(ComposeLight.badge(t, now: now, in: tokyo))
        XCTAssertTrue(badge.glowing)
        XCTAssertEqual(badge.note, L("このあと \(clock(t.eveningBlue.end)) までブルーアワー",
                                     "Next: blue hour until \(clock(t.eveningBlue.end))"))
    }

    /// いい光の前（60分以内）:「夕方のいい光まで あと N分」。棒は出さず、縁も光らない
    func testBeforeEveningGolden() throws {
        let t = try kyoto()
        let start = try XCTUnwrap(t.eveningGolden.start)
        let badge = try XCTUnwrap(ComposeLight.badge(t, now: start.addingTimeInterval(-25 * 60), in: tokyo))
        XCTAssertEqual(badge.title, L("夕方のいい光まで", "Evening golden light in"))
        XCTAssertEqual(badge.remaining, L("あと25分", "25 min left"))
        XCTAssertNil(badge.progress)
        XCTAssertFalse(badge.glowing)
        XCTAssertEqual(badge.note, L("このあと \(clock(t.sunset)) に日の入り、\(clock(t.eveningBlue.end)) までブルーアワー",
                                     "Next: sunset at \(clock(t.sunset)), blue hour until \(clock(t.eveningBlue.end))"))
    }

    /// 夕方のブルーアワーの最中: 縁は光らない。一文で同じことを繰り返さない（日の入りはもう過ぎた）
    func testDuringEveningBlue() throws {
        let t = try kyoto()
        let start = try XCTUnwrap(t.eveningBlue.start), end = try XCTUnwrap(t.eveningBlue.end)
        let now = start.addingTimeInterval(60)
        let badge = try XCTUnwrap(ComposeLight.badge(t, now: now, in: tokyo))
        let left = Int((end.timeIntervalSince(now) / 60).rounded(.up))
        XCTAssertEqual(badge.title, L("ブルーアワー", "Blue hour"))
        XCTAssertEqual(badge.remaining, L("あと\(left)分", "\(left) min left"))
        XCTAssertFalse(badge.glowing)
        XCTAssertNotNil(badge.progress)
        XCTAssertNil(badge.note)
    }

    /// 光が終わったあと（夜）と、昼（次のいい光まで60分より先）は出さない
    func testNothingAtNightOrMidday() throws {
        let t = try kyoto()
        XCTAssertNil(ComposeLight.badge(t, now: try XCTUnwrap(t.eveningBlue.end).addingTimeInterval(60), in: tokyo))
        XCTAssertNil(ComposeLight.badge(t, now: try XCTUnwrap(t.eveningBlue.end), in: tokyo), "終わりちょうどは終わった後")
        XCTAssertNil(ComposeLight.badge(t, now: try XCTUnwrap(t.eveningGolden.start).addingTimeInterval(-61 * 60), in: tokyo))
        XCTAssertNotNil(ComposeLight.badge(t, now: try XCTUnwrap(t.eveningGolden.start).addingTimeInterval(-60 * 60), in: tokyo))
    }

    // MARK: - 朝

    /// 朝のブルーアワーの前: 次は朝のブルーアワー。一文はいい光の始まりと日の出
    func testBeforeMorningBlue() throws {
        let t = try kyoto()
        let now = try XCTUnwrap(t.morningBlue.start).addingTimeInterval(-10 * 60)
        let badge = try XCTUnwrap(ComposeLight.badge(t, now: now, in: tokyo))
        XCTAssertEqual(badge.title, L("朝のブルーアワーまで", "Morning blue hour in"))
        XCTAssertEqual(badge.remaining, L("あと10分", "10 min left"))
        XCTAssertEqual(badge.note, L("このあと \(clock(t.morningGolden.start)) から朝のいい光、\(clock(t.sunrise)) に日の出",
                                     "Next: morning golden light from \(clock(t.morningGolden.start)), sunrise at \(clock(t.sunrise))"))
    }

    /// 朝のいい光の最中（日の出の前と後）
    func testDuringMorningGolden() throws {
        let t = try kyoto()
        let rise = try XCTUnwrap(t.sunrise)
        let before = try XCTUnwrap(ComposeLight.badge(t, now: rise.addingTimeInterval(-60), in: tokyo))
        XCTAssertEqual(before.title, L("朝のいい光", "Morning golden light"))
        XCTAssertTrue(before.glowing)
        XCTAssertEqual(before.note, L("このあと \(clock(rise)) に日の出", "Next: sunrise at \(clock(rise))"))
        let after = try XCTUnwrap(ComposeLight.badge(t, now: rise.addingTimeInterval(60), in: tokyo))
        XCTAssertTrue(after.glowing)
        XCTAssertNil(after.note)
    }

    // MARK: - 端と、出さない日

    /// 残りは分へ切り上げ（「あと0分」を言わない）。1時間を越えれば時間で
    func testRemainingRoundsUp() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(ComposeLight.remaining(from: now, to: now.addingTimeInterval(5)), L("あと1分", "1 min left"))
        XCTAssertEqual(ComposeLight.remaining(from: now, to: now.addingTimeInterval(17 * 60 + 1)), L("あと18分", "18 min left"))
        XCTAssertEqual(ComposeLight.remaining(from: now, to: now.addingTimeInterval(65 * 60)), L("あと1時間5分", "1 h 5 min left"))
    }

    /// 白夜（時間帯の端が無い日）は、その日の光の札を出さない
    func testMidnightSunHasNoBadge() throws {
        let oslo = try XCTUnwrap(TimeZone(identifier: "Europe/Oslo"))
        let place = ComposeLight.Place(lat: 78.22, lng: 15.65, timeZone: oslo)
        let noon = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-06-21T10:00:00Z"))
        for hour in 0..<24 {
            XCTAssertNil(ComposeLight.badge(at: place, now: noon.addingTimeInterval(Double(hour - 12) * 3600)), "\(hour)時")
        }
    }

    /// 極夜で一日中ブルーアワーの端が欠ける日も、作り話の時刻を出さない（端が欠けた帯は数えない）
    func testPolarNightSkipsBrokenSpans() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let times = SunTimes(sunrise: nil, sunset: nil,
                             morningBlue: .init(start: now.addingTimeInterval(-600), end: nil),
                             morningGolden: .init(start: nil, end: nil),
                             eveningGolden: .init(start: nil, end: nil),
                             eveningBlue: .init(start: nil, end: now.addingTimeInterval(600)))
        XCTAssertNil(ComposeLight.badge(times, now: now, in: tokyo))
    }

    /// 場所: 時刻帯が決まらない国、読めない座標は出さない。台帳の時刻帯が国より先
    func testPlace() {
        XCTAssertNil(ComposeLight.place(lat: 40.7, lng: -74.0, timeZone: nil, country: "アメリカ"))
        XCTAssertEqual(ComposeLight.place(lat: 40.7, lng: -74.0, timeZone: "America/New_York", country: "アメリカ")?.timeZone.identifier,
                       "America/New_York")
        XCTAssertEqual(ComposeLight.place(lat: 35.0, lng: 135.7, timeZone: nil, country: nil)?.timeZone.identifier, "Asia/Tokyo")
        XCTAssertNil(ComposeLight.place(lat: .nan, lng: 135.7, timeZone: nil, country: "日本"))
    }
}
