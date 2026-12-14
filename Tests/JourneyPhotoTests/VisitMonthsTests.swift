import XCTest
@testable import JourneyPhoto

/// いつ行くといいか（`VisitMonths`・写真の詳細の「次の旅へ」と旅行プランに入れるシート）
final class VisitMonthsTests: XCTestCase {

    /// 2026-12-14（月）
    private let today = (year: 2026, month: 12, day: 14)

    private func photo(_ id: String, date: String? = nil, exif: String? = nil) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "tags": [String]()]
        if let date { row["date"] = date }
        if let exif { row["exif"] = ["dateTimeOriginal": exif] }
        let data = try JSONSerialization.data(withJSONObject: row)
        return try JSONDecoder.api.decode(Photo.self, from: data)
    }

    private func summary(_ photos: [Photo]) -> VisitMonths.Summary? {
        VisitMonths.summary(of: photos, today: today)
    }

    // MARK: - 数える

    func testCountsByMonthFromDateOrExif() throws {
        let s = try XCTUnwrap(summary([
            try photo("a", date: "2025-08-03"),
            try photo("b", exif: "2024:08:10 05:12:00"),
            try photo("c", exif: "2023:08:15 05:40:00"),
            try photo("d", date: "2025-11-20"),
        ]))
        XCTAssertEqual(s.count(8), 3)
        XCTAssertEqual(s.count(11), 1)
        XCTAssertEqual(s.count(1), 0)
        XCTAssertEqual(s.total, 4)
        XCTAssertEqual(s.best, 8)
        XCTAssertEqual(s.ratio(8), 1)
        XCTAssertEqual(s.ratio(11), 1.0 / 3.0, accuracy: 0.0001)
    }

    /// 同じ写真は1回だけ。撮った日の分からない写真は数えない
    func testDedupesAndSkipsUndated() throws {
        let a = try photo("a", date: "2025-08-03")
        let s = try XCTUnwrap(summary([a, a, try photo("b", date: "2025-08-04"), try photo("c", date: "2025-09-01"),
                                       try photo("d")]))
        XCTAssertEqual(s.total, 3)
        XCTAssertEqual(s.count(8), 2)
    }

    /// 撮った日の分かる写真が3枚に届かなければ棒を出さない
    func testTooFewPhotosGiveNothing() throws {
        XCTAssertNil(summary([try photo("a", date: "2025-08-03"), try photo("b", date: "2025-08-04"), try photo("c")]))
        XCTAssertNil(summary([]))
    }

    /// いちばん多い月が並んだら、今月から数えて先に来る月
    func testBestTieGoesToTheSoonestMonth() throws {
        let photos = [
            try photo("a", date: "2025-03-01"), try photo("b", date: "2025-03-02"),
            try photo("c", date: "2025-12-01"), try photo("d", date: "2025-12-02"),
        ]
        XCTAssertEqual(VisitMonths.summary(of: photos, today: today)?.best, 12)
        XCTAssertEqual(VisitMonths.summary(of: photos, today: (2026, 1, 5))?.best, 3)
        XCTAssertEqual(VisitMonths.summary(of: photos, today: (2026, 4, 5))?.best, 12)
    }

    // MARK: - 時間帯

    func testHourFromExif() throws {
        XCTAssertEqual(VisitMonths.hour(of: try photo("a", exif: "2025:08:03 05:12:00")), 5)
        XCTAssertEqual(VisitMonths.hour(of: try photo("b", exif: "2025-08-03T17:40:00")), 17)
        XCTAssertNil(VisitMonths.hour(of: try photo("c", date: "2025-08-03")))
        XCTAssertNil(VisitMonths.hour(of: try photo("d", exif: "2025:08:03")))
        XCTAssertNil(VisitMonths.hour(of: try photo("e", exif: "2025:08:03 99:00:00")))
    }

    /// 時間帯は2枚以上で、ほかと並ばないときだけ言う
    func testPeakHourNeedsTwoAndAClearWinner() throws {
        let clear = try XCTUnwrap(summary([
            try photo("a", exif: "2025:08:03 05:12:00"), try photo("b", exif: "2024:08:10 05:40:00"),
            try photo("c", exif: "2023:08:15 17:00:00"),
        ]))
        XCTAssertEqual(clear.peakHour(8), 5)

        let one = try XCTUnwrap(summary([
            try photo("a", exif: "2025:08:03 05:12:00"), try photo("b", date: "2024-08-10"),
            try photo("c", date: "2023-08-15"),
        ]))
        XCTAssertNil(one.peakHour(8))

        let tie = try XCTUnwrap(summary([
            try photo("a", exif: "2025:08:03 05:12:00"), try photo("b", exif: "2024:08:10 05:40:00"),
            try photo("c", exif: "2023:08:15 17:00:00"), try photo("d", exif: "2023:08:16 17:10:00"),
        ]))
        XCTAssertNil(tie.peakHour(8))
    }

    func testHourLabels() {
        XCTAssertEqual(VisitMonths.hourLabel(2, ja: true), "夜中の2時台")
        XCTAssertEqual(VisitMonths.hourLabel(5, ja: true), "朝5時台")
        XCTAssertEqual(VisitMonths.hourLabel(11, ja: true), "午前11時台")
        XCTAssertEqual(VisitMonths.hourLabel(12, ja: true), "昼12時台")
        XCTAssertEqual(VisitMonths.hourLabel(14, ja: true), "午後2時台")
        XCTAssertEqual(VisitMonths.hourLabel(17, ja: true), "夕方5時台")
        XCTAssertEqual(VisitMonths.hourLabel(21, ja: true), "夜9時台")
        XCTAssertEqual(VisitMonths.hourLabel(0, ja: false), "around 12 a.m.")
        XCTAssertEqual(VisitMonths.hourLabel(17, ja: false), "around 5 p.m.")
    }

    // MARK: - 画面の言葉

    func testLines() throws {
        let s = try XCTUnwrap(summary([
            try photo("a", exif: "2025:08:03 05:12:00"), try photo("b", exif: "2024:08:10 05:40:00"),
            try photo("c", date: "2023-08-15"), try photo("d", date: "2025-11-20"),
        ]))
        XCTAssertEqual(VisitMonths.basis(s), L("みんなの写真 4枚から", "From 4 photos"))
        XCTAssertEqual(VisitMonths.line(s, month: 8),
                       L("8月 3枚。いちばん多い月です。朝5時台によく撮られています",
                         "August: 3 photos. The busiest month. Often taken around 5 a.m."))
        XCTAssertEqual(VisitMonths.line(s, month: 11), L("11月 1枚", "November: 1 photo"))
        XCTAssertEqual(VisitMonths.line(s, month: 2), L("2月の写真はまだありません", "No photos from February yet"))
        XCTAssertEqual(VisitMonths.spokenMonth(s, month: 8), L("8月 みんなの写真 3枚", "August: 3 photos"))
    }

    /// 画面の文に中黒を使わない
    func testNoMiddleDots() throws {
        let s = try XCTUnwrap(summary([
            try photo("a", exif: "2025:08:03 05:12:00"), try photo("b", exif: "2024:08:10 05:40:00"),
            try photo("c", date: "2023-08-15"),
        ]))
        let texts = [
            VisitMonths.basis(s), VisitMonths.line(s, month: 8), VisitMonths.newPlanNote(month: 8),
            VisitMonths.sheetLine(place: "白山", month: 8), VisitMonths.quietNote(best: 8),
            VisitMonths.createNotice(month: 8),
        ]
        for text in texts {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
        }
    }

    // MARK: - 旅行プランに入れる

    /// 出発日は、その月の土曜のうち明日以降で最初の日
    func testSuggestedStart() {
        // 8月はもう過ぎた → 次の年の8月の最初の土曜
        XCTAssertEqual(VisitMonths.suggestedStart(month: 8, today: today), "2027-08-07")
        // 今月で、土曜が残っている
        XCTAssertEqual(VisitMonths.suggestedStart(month: 12, today: today), "2026-12-19")
        // 今月で、土曜がもう残っていない → 次の年の同じ月
        XCTAssertEqual(VisitMonths.suggestedStart(month: 12, today: (2026, 12, 27)), "2027-12-04")
        // 今日が土曜なら、その次の土曜
        XCTAssertEqual(VisitMonths.suggestedStart(month: 12, today: (2026, 12, 5)), "2026-12-12")
        // 来年の1月
        XCTAssertEqual(VisitMonths.suggestedStart(month: 1, today: today), "2027-01-02")
    }

    func testQuietPlans() throws {
        let s = try XCTUnwrap(summary([
            try photo("a", date: "2025-08-03"), try photo("b", date: "2024-08-10"),
            try photo("c", date: "2023-08-15"), try photo("d", date: "2025-08-20"),
            try photo("e", date: "2025-09-01"), try photo("f", date: "2025-09-02"),
            try photo("g", date: "2025-02-02"),
        ]))
        let pick = VisitMonths.Pick(month: s.best, summary: s)
        XCTAssertFalse(VisitMonths.isQuiet(planStart: "2027-08-07", pick: pick))
        // 9月は8月のちょうど半分（外れていない）
        XCTAssertFalse(VisitMonths.isQuiet(planStart: "2027-09-04", pick: pick))
        XCTAssertTrue(VisitMonths.isQuiet(planStart: "2027-02-06", pick: pick))
        XCTAssertFalse(VisitMonths.isQuiet(planStart: nil, pick: pick))
    }

    // MARK: - 棒を押す

    func testMonthAtTap() {
        XCTAssertEqual(VisitMonthsCard.month(at: 0, width: 240), 1)
        XCTAssertEqual(VisitMonthsCard.month(at: 19, width: 240), 1)
        XCTAssertEqual(VisitMonthsCard.month(at: 20, width: 240), 2)
        XCTAssertEqual(VisitMonthsCard.month(at: 239, width: 240), 12)
        XCTAssertEqual(VisitMonthsCard.month(at: 400, width: 240), 12)
        XCTAssertEqual(VisitMonthsCard.month(at: -5, width: 240), 1)
        XCTAssertEqual(VisitMonthsCard.month(at: 10, width: 0), 1)
    }
}
