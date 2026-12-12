import XCTest
@testable import JourneyPhoto

/// 旅行プランの「カレンダーに入れる」（案3・2026-12-13）
final class TripPlanCalendarTests: XCTestCase {
    private let days = [
        TripDay(items: [.spot(spotId: "kenrokuen", note: "朝いちばんに行く"), .location(slug: "higashi", note: nil)]),
        TripDay(items: []),
        TripDay(items: [.spot(spotId: "kanazawa-st", note: "  ")]),
    ]
    private func name(_ item: TripItem) -> String {
        switch item {
        case .spot(let id, _): return ["kenrokuen": "兼六園", "kanazawa-st": "金沢駅"][id] ?? id
        case .location(let slug, _): return slug == "higashi" ? "ひがし茶屋街" : slug
        }
    }

    func testOneEntryPerDatedDayWithStopsInOrder() {
        let entries = TripPlanCalendar.entries(title: "金沢の旅", days: days, start: "2026-12-24", end: "2026-12-26", name: name)
        XCTAssertEqual(entries.map(\.ymd), ["2026-12-24", "2026-12-25", "2026-12-26"])
        XCTAssertEqual(entries[0].title, "金沢の旅（1日目）")
        XCTAssertEqual(entries[0].notes, "1. 兼六園\n\u{3000}朝いちばんに行く\n2. ひがし茶屋街")
        XCTAssertEqual(entries[1].notes, "この日の行き先はまだありません")
        // 空白だけのひとことは添えない
        XCTAssertEqual(entries[2].notes, "1. 金沢駅")
    }

    func testNoDatesMeansNoEntries() {
        XCTAssertEqual(TripPlanCalendar.entries(title: "旅", days: days, start: nil, end: nil, name: name), [])
        // 帰着日より後の日は入れない
        let short = TripPlanCalendar.entries(title: "旅", days: days, start: "2026-12-24", end: "2026-12-25", name: name)
        XCTAssertEqual(short.map(\.ymd), ["2026-12-24", "2026-12-25"])
    }

    func testStateFollowsTheFingerprint() {
        let entries = TripPlanCalendar.entries(title: "旅", days: days, start: "2026-12-24", end: nil, name: name)
        XCTAssertEqual(TripPlanCalendar.state(stored: nil, entries: entries), .notAdded)
        let print = TripPlanCalendar.fingerprint(entries)
        XCTAssertEqual(print, TripPlanCalendar.fingerprint(entries), "同じ中身なら同じ指紋")
        XCTAssertEqual(TripPlanCalendar.state(stored: print, entries: entries), .added)
        var moved = days
        moved[0].items.swapAt(0, 1)
        let changed = TripPlanCalendar.entries(title: "旅", days: moved, start: "2026-12-24", end: nil, name: name)
        XCTAssertEqual(TripPlanCalendar.state(stored: print, entries: changed), .changed)
    }

    func testRememberIsPerPlanOnThisDevice() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "TripPlanCalendarTests"))
        defaults.removePersistentDomain(forName: "TripPlanCalendarTests")
        defer { defaults.removePersistentDomain(forName: "TripPlanCalendarTests") }
        let entries = TripPlanCalendar.entries(title: "旅", days: days, start: "2026-12-24", end: nil, name: name)
        TripPlanCalendar.remember(planId: "p1", entries: entries, defaults: defaults)
        XCTAssertEqual(TripPlanCalendar.state(stored: TripPlanCalendar.stored(planId: "p1", defaults: defaults), entries: entries), .added)
        XCTAssertNil(TripPlanCalendar.stored(planId: "p2", defaults: defaults))
    }

    func testLocalDayIsMidnightInTheZone() throws {
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let day = try XCTUnwrap(TripPlanCalendar.localDay("2026-12-24", zone: tokyo))
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tokyo
        let parts = c.dateComponents([.year, .month, .day, .hour], from: day)
        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour], [2026, 12, 24, 0])
        XCTAssertNil(TripPlanCalendar.localDay("2026-02-30", zone: tokyo))
    }

    func testWords() {
        XCTAssertEqual(TripPlanCalendar.buttonTitle(.notAdded), "カレンダーに入れる")
        XCTAssertEqual(TripPlanCalendar.buttonTitle(.added), "カレンダーに入っています")
        XCTAssertEqual(TripPlanCalendar.addedMessage(count: 3), "カレンダーに3日分を入れました")
        for text in [TripPlanCalendar.buttonTitle(.changed), TripPlanCalendar.addedDetail(.notAdded), TripPlanCalendar.addedDetail(.changed)] {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
        }
    }
}
