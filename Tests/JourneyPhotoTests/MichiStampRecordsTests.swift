import XCTest
@testable import JourneyPhoto

/// 道の駅スタンプの節目・記録・日ごとのまとまり・次に寄れる駅（2026-12-13）。台帳の形は変えず、今の記録から数える
final class MichiStampRecordsTests: XCTestCase {

    private static func station(_ id: String, _ prefecture: String, _ lat: Double, _ lng: Double, number: Int) -> MichiStation {
        MichiStation(id: id, prefecture: prefecture, name: "駅\(id)", place: "", coords: Photo.Coords(lat: lat, lng: lng),
                     since: "2000-04", approximate: false, number: number)
    }

    /// 山梨県 3駅・静岡県 2駅・北海道 1駅（全国で6駅）
    private static let stations = MichiStations(all: [
        station("Y1", "山梨県", 35.48, 138.79, number: 1),
        station("Y2", "山梨県", 35.47, 138.69, number: 2),
        station("Y3", "山梨県", 35.66, 138.57, number: 3),
        station("S1", "静岡県", 35.10, 138.86, number: 1),
        station("S2", "静岡県", 34.97, 138.38, number: 2),
        station("H1", "北海道", 43.25, 141.80, number: 1),
    ])

    private static let base = Date(timeIntervalSince1970: 1_790_000_000)

    private static func ledger(_ items: [(String, String?)]) -> MichiStampLedger {
        var ledger = MichiStampLedger()
        for (index, item) in items.enumerated() {
            ledger.press(MichiStampRecord(stationId: item.0, day: item.1, pressedAt: base.addingTimeInterval(Double(index) * 60)))
        }
        return ledger
    }

    private func milestone(_ items: [(String, String?)], pressing: [String]) -> MichiMilestone? {
        MichiMilestones.after(pressing: pressing, ledger: Self.ledger(items), stations: Self.stations)
    }

    // MARK: - 節目

    func testFirstStampIsFirst() {
        XCTAssertEqual(milestone([("Y1", "2026-11-03")], pressing: ["Y1"]), .first)
    }

    func testNewPrefectureCountsPrefectures() {
        XCTAssertEqual(milestone([("Y1", nil), ("S1", nil)], pressing: ["S1"]), .newPrefecture("静岡県", nth: 2))
    }

    func testSamePrefectureWithoutMarkIsNothing() {
        XCTAssertNil(milestone([("Y1", nil), ("Y2", nil)], pressing: ["Y2"]))
    }

    func testCompletingAPrefectureWinsOverNewPrefecture() {
        // 静岡県の2駅を一度に押した（はじめての県でもあるが、制覇を先に知らせる）
        XCTAssertEqual(milestone([("Y1", nil), ("S1", nil), ("S2", nil)], pressing: ["S1", "S2"]),
                       .completed(prefecture: "静岡県", total: 2))
    }

    func testCompletingAllJapanWinsOverEverything() {
        let all = Self.stations.all.map { ($0.id, Optional("2026-11-03")) }
        XCTAssertEqual(milestone(all, pressing: ["H1"]), .allJapan(total: 6))
    }

    func testAlreadyPressedStationsMakeNoMilestone() {
        // 押せなかった（もう押してあった）駅は数えない
        XCTAssertNil(MichiMilestones.after(pressing: [], ledger: Self.ledger([("Y1", nil)]), stations: Self.stations))
        XCTAssertNil(MichiMilestones.after(pressing: ["Q999"], ledger: Self.ledger([("Y1", nil)]), stations: Self.stations))
    }

    func testCountMarkCrossedInOnePress() {
        // 9駅 → 11駅（10 をまたいだ）。大きな表で確かめる
        let many = (1...12).map { Self.station("M\($0)", "長野県", 36.0, 138.0 + Double($0) * 0.01, number: $0) }
        let table = MichiStations(all: many + [Self.station("G1", "岐阜県", 35.5, 137.0, number: 1)])
        var ledger = MichiStampLedger()
        for (index, station) in many.prefix(11).enumerated() {
            ledger.press(MichiStampRecord(stationId: station.id, day: nil, pressedAt: Self.base.addingTimeInterval(Double(index))))
        }
        XCTAssertEqual(MichiMilestones.after(pressing: ["M10", "M11"], ledger: ledger, stations: table), .count(10))
        XCTAssertTrue(MichiMilestone.count(10).isBig)
        XCTAssertFalse(MichiMilestone.first.isBig)
    }

    func testIsCompleteNeedsStations() {
        let ledger = Self.ledger([("S1", nil), ("S2", nil)])
        XCTAssertTrue(MichiMilestones.isComplete("静岡県", ledger: ledger, stations: Self.stations))
        XCTAssertFalse(MichiMilestones.isComplete("山梨県", ledger: ledger, stations: Self.stations))
        // 駅の無い県は制覇にしない
        XCTAssertFalse(MichiMilestones.isComplete("沖縄県", ledger: ledger, stations: Self.stations))
        XCTAssertEqual(MichiMilestones.completedPrefectures(ledger: ledger, stations: Self.stations), ["静岡県"])
    }

    func testMilestoneTextsAreNotEmpty() {
        let all: [MichiMilestone] = [.allJapan(total: 1234), .completed(prefecture: "山梨県", total: 21), .count(50),
                                     .newPrefecture("静岡県", nth: 2), .first]
        for item in all { XCTAssertFalse(item.text.isEmpty) }
        XCTAssertTrue(MichiMilestone.allJapan(total: 1234).text.contains("1,234"))
    }

    // MARK: - 記録

    func testStats() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 13)))
        let ledger = Self.ledger([
            ("Y1", "2025-08-10"),
            ("Y2", "2026-11-03"), ("Y3", "2026-11-03T10:00:00"), ("S1", "2026-11-03"),
            ("S2", "2026-12-01"),
            ("H1", "2026-13-40"), // 読めない日付（記録の年は押した時刻から）
        ])
        let stats = MichiStampStats.make(ledger: ledger, stations: Self.stations, now: now, calendar: calendar)
        XCTAssertEqual(stats.bestDay, MichiStampStats.Day(day: "2026-11-03", count: 3))
        XCTAssertEqual(stats.firstDay, "2025-08-10")
        // 山梨県 3/3（制覇）が、静岡県 2/2 より多い
        XCTAssertEqual(stats.topPrefecture, MichiStampStats.Prefecture(name: "山梨県", have: 3, total: 3))
        // 山梨県、静岡県、北海道（1駅）の3県とも全部押している
        XCTAssertEqual(stats.completed, 3)
        let pressedYear = calendar.component(.year, from: Self.base)
        XCTAssertEqual(stats.thisYear, 4 + (pressedYear == 2026 ? 1 : 0))
    }

    func testStatsWithoutBusyDay() {
        let stats = MichiStampStats.make(ledger: Self.ledger([("Y1", "2026-11-03"), ("S1", "2026-11-04")]),
                                         stations: Self.stations, now: Self.base)
        XCTAssertNil(stats.bestDay, "1日1駅なら「いちばん多く回った日」は出さない")
        // 同じ数なら埋まり具合の高い県（静岡県 1/2 が 山梨県 1/3 より上）
        XCTAssertEqual(stats.topPrefecture?.name, "静岡県")
    }

    func testEmptyStats() {
        let stats = MichiStampStats.make(ledger: MichiStampLedger(), stations: Self.stations, now: Self.base)
        XCTAssertEqual(stats, MichiStampStats(thisYear: 0, bestDay: nil, topPrefecture: nil, firstDay: nil, completed: 0))
    }

    // MARK: - 日ごと

    func testDayGroupsNewestFirstAndUnknownLast() {
        let groups = MichiDayGroup.make(Self.ledger([
            ("Y1", "2026-11-03"), ("H1", nil), ("Y2", "2026-12-01"), ("Y3", "2026-11-03"),
        ]).records)
        XCTAssertEqual(groups.map(\.day), ["2026-12-01", "2026-11-03", nil])
        // 同じ日の中は新しく押した順
        XCTAssertEqual(groups[1].stationIds, ["Y3", "Y1"])
    }

    // MARK: - 次に寄れる駅

    func testNearestSkipsPressedAndFar() {
        let ledger = Self.ledger([("Y1", nil)])
        let near = MichiNearby.nearest(from: Photo.Coords(lat: 35.48, lng: 138.79), ledger: ledger, stations: Self.stations)
        XCTAssertEqual(near.map(\.station.id), ["Y2", "Y3", "S1"])
        XCTAssertFalse(near.contains { $0.station.id == "H1" }, "遠すぎる駅は出さない")
        XCTAssertEqual(near.map(\.km), near.map(\.km).sorted())
    }

    func testLastStationIsTheNewestPress() {
        let ledger = Self.ledger([("Y1", nil), ("S2", nil), ("Q999", nil)])
        XCTAssertEqual(MichiNearby.lastStation(ledger: ledger, stations: Self.stations)?.id, "S2")
        XCTAssertNil(MichiNearby.lastStation(ledger: MichiStampLedger(), stations: Self.stations))
    }

    func testDistanceText() {
        XCTAssertEqual(MichiNearby.distanceText(0.04), "100 m")
        XCTAssertEqual(MichiNearby.distanceText(0.84), "800 m")
        XCTAssertEqual(MichiNearby.distanceText(3.24), "3.2 km")
        XCTAssertEqual(MichiNearby.distanceText(47.6), "48 km")
    }

    // MARK: - 駅の札の文

    func testSinceText() {
        XCTAssertNotNil(MichiStampText.since("2015-04"))
        XCTAssertNil(MichiStampText.since(nil))
        XCTAssertNil(MichiStampText.since("2015"))
    }
}
