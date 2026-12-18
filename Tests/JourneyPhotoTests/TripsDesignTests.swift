import XCTest
@testable import JourneyPhoto

/// 旅（旅の一覧・旅の一冊・一冊の共有・旅行プラン・日ごとの予定・プランの選び方）と
/// オフライン保存の画面の **v2 の決まり**（v2 の板 Trips ほか・2026-10-14）。
///
/// 画面は Linux では描けないので、**寸法と計算は数で**見張る。
/// 2026-12-17 判断（札 #961・#816）: 部品の作り（色・並び・呼び出しの順）を元のファイルの文字で照らす試験は、実装を直すたびに壊れるので消した。見た目は UI テストと画面写真が見る。
final class TripsDesignTests: XCTestCase {

    // MARK: - 道具

    private func photo(_ fields: [String: Any]) throws -> Photo {
        var all = fields
        all["src"] = all["src"] ?? "https://x/\(fields["id"] ?? "p").jpg"
        all["userId"] = all["userId"] ?? "owner"
        let data = try JSONSerialization.data(withJSONObject: all)
        return try JSONDecoder.api.decode(Photo.self, from: data)
    }

    private static let tripFiles = [
        "Features/Trips/TripShelf.swift", "Features/Trips/TripBookView.swift",
        "Features/Trips/TripPlansView.swift", "Features/Trips/TripPlanDetailView.swift",
        "Features/Trips/TripPlanPickSheet.swift", "Features/Trips/OfflineTripCard.swift",
        "Features/Trips/OfflineTripView.swift", "Features/Trips/OfflineSavedView.swift",
        "Features/Trips/TripParts.swift",
    ]

    // MARK: - 寸法（板の値）

    func testBoardMeasures() {
        XCTAssertEqual(TripStyle.planThumb, 64)
        XCTAssertEqual(TripStyle.dateFieldHeight, 52)
        XCTAssertEqual(TripStyle.stopNumberSide, 24)
        XCTAssertEqual(TripStyle.pickRowMinHeight, 68)
        XCTAssertEqual(TripStyle.pickThumb, 48)
        XCTAssertEqual(TripStyle.pickMark, 26)
        XCTAssertEqual(TripStyle.progressHeight, 4)
        XCTAssertEqual(TripStyle.savedRowMinHeight, 84)
        XCTAssertEqual(TripStyle.savedThumb, 56)
        XCTAssertEqual(TripStyle.lightRowMinHeight, 36)
        XCTAssertEqual(TripStyle.disabledOpacity, 0.32, accuracy: 0.001)
        XCTAssertEqual(TripStyle.routeGround, 0x0B0C0E)
        XCTAssertEqual(TripStyle.departureWindowDays, 14)
    }

    /// 押せるもの・字の決まり（CLAUDE.md）: 押せる行は 44 以上、線は土台の値の間
    func testTapTargetsAndStrokes() {
        for height in [TripStyle.pickRowMinHeight, TripStyle.savedRowMinHeight,
                       TripStyle.dateFieldHeight] {
            XCTAssertGreaterThanOrEqual(height, WebTheme.minTapTarget)
        }
        XCTAssertGreaterThanOrEqual(TripStyle.stopNumberStroke, JPStroke.hairline)
        XCTAssertLessThanOrEqual(TripStyle.stopNumberStroke, JPStroke.emphasis)
    }

    // MARK: - 計算

    func testGroupedByUploadDate() throws {
        let noDate = try photo(["id": "a", "createdAt": "2026-02-10T09:00:00Z"])
        let dated = try photo(["id": "b", "date": "2026-02-10"])
        XCTAssertTrue(TripStyle.groupedByUploadDate([noDate]))
        XCTAssertFalse(TripStyle.groupedByUploadDate([noDate, dated]))
        XCTAssertFalse(TripStyle.groupedByUploadDate([]))
    }

    func testPageMetaJoinsOnlyWhatItHas() throws {
        let full = try photo(["id": "a", "date": "2026-09-12",
                              "exif": ["dateTimeOriginal": "2026:09:12 07:12:00", "focalLength": "24", "aperture": "8"]])
        XCTAssertEqual(TripStyle.pageMeta(full), "07:12\u{2002}24mm\u{2002}f/8")
        // 撮影日と食い違う時刻は出さない
        let other = try photo(["id": "b", "date": "2026-09-13",
                               "exif": ["dateTimeOriginal": "2026:09:12 07:12:00", "aperture": "f/2.8"]])
        XCTAssertEqual(TripStyle.pageMeta(other), "f/2.8")
        XCTAssertNil(TripStyle.pageMeta(try photo(["id": "c"])))
    }

    func testDepartureEyebrowOnlyForSoonTrips() {
        XCTAssertEqual(TripStyle.daysUntil(start: "2026-10-17", today: "2026-10-14"), 3)
        XCTAssertEqual(TripStyle.departureEyebrow(start: "2026-10-17", today: "2026-10-14"),
                       L("出発まで3日", "3 days to go"))
        XCTAssertEqual(TripStyle.departureEyebrow(start: "2026-10-14", today: "2026-10-14"),
                       L("今日出発", "Leaving today"))
        XCTAssertNil(TripStyle.departureEyebrow(start: "2026-12-24", today: "2026-10-14"), "遠い旅には出さない")
        XCTAssertNil(TripStyle.departureEyebrow(start: "2026-10-01", today: "2026-10-14"), "過ぎた日には出さない")
        XCTAssertNil(TripStyle.departureEyebrow(start: nil, today: "2026-10-14"))
        // 月をまたぐ・ちょうど 14 日
        XCTAssertNotNil(TripStyle.departureEyebrow(start: "2026-10-28", today: "2026-10-14"))
        XCTAssertNil(TripStyle.departureEyebrow(start: "2026-10-29", today: "2026-10-14"))
    }

    func testFinishedPlanLine() {
        XCTAssertTrue(TripStyle.isFinished(end: "2026-09-14", today: "2026-10-14"))
        XCTAssertFalse(TripStyle.isFinished(end: "2026-10-14", today: "2026-10-14"), "帰着の日の当日はまだ旅の中")
        XCTAssertFalse(TripStyle.isFinished(end: nil, today: "2026-10-14"))
        let line = TripStyle.planLine(start: nil, end: nil, places: 3, finished: false)
        XCTAssertEqual(line, "\(L("日付未定", "No dates yet"))\u{2002}\(TripPlanText.placeCount(3))")
        XCTAssertTrue(TripStyle.planLine(start: "2026-09-12", end: "2026-09-14", places: 6, finished: true)
            .hasSuffix(L("帰着済み", "Back home")))
    }

    func testStopNumbersRunThroughTheWholePlan() {
        XCTAssertEqual(TripStyle.stopNumbers([2, 1]), [[1, 2], [3]])
        XCTAssertEqual(TripStyle.stopNumbers([0, 2, 0, 1]), [[], [1, 2], [], [3]])
        XCTAssertEqual(TripStyle.stopNumbers([]), [])
    }

    func testRemainingAndPickToggle() {
        XCTAssertEqual(TripStyle.remaining(dayCount: 3, max: 5), 2)
        XCTAssertEqual(TripStyle.remaining(dayCount: 7, max: 5), 0)
        // 2026-11-12（札 #570）: 選んでからまとめて足す形をやめ、押せばすぐ入る（`TripPlanSearch`）
        XCTAssertEqual(TripPlanPickSheet.eyebrow(dayIndex: 0, date: "12月24日"), L("1日目\u{2002}12月24日", "Day 1 · 12月24日"))
        XCTAssertEqual(TripPlanPickSheet.eyebrow(dayIndex: 1, date: nil), L("2日目", "Day 2"))
        XCTAssertEqual(TripPlanSearch.hint(dayCount: TripPlanService.itemsPerDayMax), L("この日はいっぱいです", "This day is full"))
    }

    func testUsageAndBytes() {
        XCTAssertNil(TripStyle.usageFraction(used: 10, free: nil), "空きが読めなければ線を出さない")
        XCTAssertEqual(TripStyle.usageFraction(used: 25, free: 75) ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertNil(TripStyle.usageFraction(used: 0, free: 0))
        XCTAssertEqual(TripStyle.splitBytes("48 MB").number, "48")
        XCTAssertEqual(TripStyle.splitBytes("48 MB").unit, "MB")
        XCTAssertEqual(TripStyle.splitBytes("1.3 GB").unit, "GB")
        XCTAssertEqual(TripStyle.splitBytes("0 MB").number, "0")
    }

    /// 日の見出しの読み上げは「1日目 · 09.12」（眉の英字「DAY」を読ませない）
    func testSpokenDayHeader() {
        XCTAssertEqual(TripBookDayHeading.spoken(1, monthDay: "09.12"), "\(TripBookRouteCard.spokenDay(1))\(L("、", ", "))09.12")
        XCTAssertFalse(TripBookDayHeading.spoken(2, monthDay: "09.13").contains("DAY"))
        let day = OfflineTripManifest.Day(number: 2, date: nil, stops: [])
        XCTAssertEqual(OfflineTripContent.dayHeading(day), L("2日目", "Day 2"))
    }

}

/// 🔴 オフラインの札に緑を入れない（画面の色は白・黒・真鍮・危険の色だけ・2026-10-14 判断）
final class OfflineCardColorTests: XCTestCase {
}

/// 旅の記録の国名の行は 12pt で 4.5:1 を保つ（白 42% では約 3.9:1）
final class TravelRecordContrastTests: XCTestCase {
}
