import XCTest
@testable import JourneyPhoto

/// 撮影日の読み取り（画面の書式は `PhotoMetaLine.stamp`）。
final class TakenDayTests: XCTestCase {

    /// 🔴 **生の値を出さない。** 実機の絵に `2026-09-19T17:46:27` と
    /// 出ていた（run 51）。時刻まで入っている行が実在する
    func testTimestampIsNotShownRaw() {
        let label = PhotoMetaLine.stamp(date: "2026-09-19T17:46:27", exifDateTime: nil)
        XCTAssertNotNil(label)
        XCTAssertFalse(label?.contains("T") ?? true)
        XCTAssertFalse(label?.contains(":") ?? true)
    }

    func testPlainDay() {
        XCTAssertTrue(TakenDay.ymd("2024-05-12")! == (2024, 5, 12))
    }

    /// **読めない値は出さない**（生のまま出すくらいなら出さない）
    func testUnreadableValuesAreDropped() {
        XCTAssertNil(TakenDay.ymd(nil))
        XCTAssertNil(TakenDay.ymd(""))
        XCTAssertNil(TakenDay.ymd("きのう"))
        XCTAssertNil(TakenDay.ymd("2024/05/12"))
    }

    /// **月日の妥当さまで見る。** 「13月40日」と書かない
    func testImpossibleMonthOrDayIsDropped() {
        XCTAssertNil(TakenDay.ymd("2026-13-01"))
        XCTAssertNil(TakenDay.ymd("2026-01-40"))
        XCTAssertNil(TakenDay.ymd("2026-00-10"))
    }

    /// 写真が生まれる前の年は出さない（`1826` は最初の写真の年）
    func testYearsBeforePhotographyAreDropped() {
        XCTAssertNil(TakenDay.ymd("1500-01-01"))
        XCTAssertNotNil(TakenDay.ymd("1826-01-01"))
    }
}

/// 名前の出し方。
final class UnnamedUserTests: XCTestCase {

    /// 🔴 **利用者 ID を名前として出さない。** 実機の絵（run 51）に
    /// `d7e4da78` と人の名前の場所に出ていた
    func testProfileWithoutNamesDoesNotShowTheId() throws {
        let p = try JSONDecoder.api.decode(UserProfile.self, from: Data(
            #"{"userId":"d7e4da78-1111-2222-3333-444444444444"}"#.utf8))
        XCTAssertEqual(p.name, Labels.Common.unnamedUser)
        XCTAssertFalse(p.name.contains("d7e4da78"))
    }

    /// 名前があればそれを出す（ユーザー名でも代用する）
    func testNamesAreUsedWhenPresent() throws {
        let named = try JSONDecoder.api.decode(UserProfile.self, from: Data(
            #"{"userId":"u1","displayName":"ゆき"}"#.utf8))
        XCTAssertEqual(named.name, "ゆき")
        let handle = try JSONDecoder.api.decode(UserProfile.self, from: Data(
            #"{"userId":"u1","username":"yuki_travel"}"#.utf8))
        XCTAssertEqual(handle.name, "yuki_travel")
    }

    /// ストーリーの投稿者も同じ（同じ言葉に揃える）
    func testStoryAuthorDoesNotShowTheId() throws {
        let story = try JSONDecoder.api.decode(Story.self, from: Data(
            #"{"id":"s1","src":"/uploads/s1.jpg","userId":"d7e4da78-1111"}"#.utf8))
        XCTAssertEqual(story.authorName, Labels.Common.unnamedUser)
    }

    /// 「2026年9月19日」の書き方（旅行プランの日の見出し）。時刻は落とす・読めない値は nil
    func testLabelForTripPlanDays() {
        XCTAssertEqual(TakenDay.label("2024-05-12", locale: "ja"), "2024年5月12日")
        XCTAssertEqual(TakenDay.label("2024-05-12", locale: "en"), "May 12, 2024")
        XCTAssertEqual(TakenDay.label("2026-09-19T17:46:27", locale: "ja"), "2026年9月19日")
        XCTAssertNil(TakenDay.label("2026-13-01"))
    }

    /// 2026-11-30 判断: 日付の書き方はアプリで1つ。今年なら年を省く（「9月12日」）、ほかの年は付ける
    func testLabelOmitsTheCurrentYear() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let now = try XCTUnwrap(ServerDate.parse("2026-11-30T12:00:00Z"))
        XCTAssertEqual(TakenDay.label(year: 2026, month: 9, day: 12, now: now, calendar: utc, locale: "ja"), "9月12日")
        XCTAssertEqual(TakenDay.label(year: 2026, month: 9, day: 12, now: now, calendar: utc, locale: "en"), "September 12")
        XCTAssertEqual(TakenDay.label(year: 2025, month: 9, day: 12, now: now, calendar: utc, locale: "ja"), "2025年9月12日")
        XCTAssertEqual(TakenDay.label(year: 2025, month: 9, day: 12, now: now, calendar: utc, locale: "en"),
                       "September 12, 2025")
        let date = try XCTUnwrap(ServerDate.parse("2026-01-02T03:04:05.678Z"))
        XCTAssertEqual(TakenDay.label(date, now: now, calendar: utc, locale: "ja"), "1月2日")
    }

    /// 端末の暦が和暦や仏暦でも、年は西暦で書く（前は「7年12月20日」「2568年12月20日」と出ていた・2026-12-30）
    func testYearIsGregorianOnJapaneseAndBuddhistCalendars() throws {
        let now = try XCTUnwrap(ServerDate.parse("2026-01-10T12:00:00Z"))
        let old = try XCTUnwrap(ServerDate.parse("2025-12-20T12:00:00Z"))
        for id in [Calendar.Identifier.japanese, .buddhist] {
            var calendar = Calendar(identifier: id)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            XCTAssertEqual(TakenDay.label(old, now: now, calendar: calendar, locale: "ja"), "2025年12月20日", "\(id)")
            XCTAssertEqual(TakenDay.label(old, now: now, calendar: calendar, locale: "en"), "December 20, 2025", "\(id)")
            // 今年の写真には年を付けない
            XCTAssertEqual(TakenDay.label(year: 2026, month: 1, day: 3, now: now, calendar: calendar, locale: "ja"), "1月3日", "\(id)")
            XCTAssertEqual(RelativeTime.ago(old, now: now, calendar: calendar), TakenDay.label(old, now: now, calendar: calendar))
            XCTAssertEqual(DraftsText.saved(old, now: now, calendar: calendar), L("2025年12月20日", "Dec 20, 2025"), "\(id)")
        }
    }
}
