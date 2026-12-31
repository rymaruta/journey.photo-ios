import XCTest
@testable import JourneyPhoto

/// 裏で上がり終えたときの知らせ（案4・板 P120Upload）
final class UploadDoneNotifierTests: XCTestCase {

    func testTitleFollowsBoard() {
        XCTAssertEqual(UploadDoneNotifier.title(place: "京都", count: 42), "京都の旅 42枚を載せました")
        XCTAssertEqual(UploadDoneNotifier.title(place: "", count: 3), "3枚を載せました")
        XCTAssertEqual(UploadDoneNotifier.title(place: "京都", count: 1), "京都の写真を載せました")
        XCTAssertEqual(UploadDoneNotifier.title(place: " ", count: 1), "写真を載せました")
    }

    func testMainPlaceIsMostCommon() {
        XCTAssertEqual(UploadDoneNotifier.mainPlace(["大阪", "京都", "京都", " ", ""]), "京都")
        XCTAssertEqual(UploadDoneNotifier.mainPlace(["大阪", "京都"]), "大阪")
        XCTAssertEqual(UploadDoneNotifier.mainPlace([]), "")
    }

    /// 途中で止まった知らせ（2026-12-21）。1枚も送れていないのに「0枚で」と言わない
    func testStoppedWording() {
        XCTAssertEqual(UploadDoneNotifier.stoppedTitle(done: 2, total: 5), "5枚のうち2枚で止まりました")
        XCTAssertEqual(UploadDoneNotifier.stoppedTitle(done: 0, total: 5), "投稿を送れませんでした")
        XCTAssertNil(UploadDoneNotifier.tab(["kind": UploadDoneNotifier.stoppedKind]), "止まったのにマイページを開く")
        XCTAssertNotEqual(UploadDoneNotifier.stoppedIdentifier, UploadDoneNotifier.identifier, "消すと「載せました」も消える")
        XCTAssertEqual(NotificationTap.resolve(["kind": UploadDoneNotifier.stoppedKind]), .uploadStopped)
        XCTAssertFalse(NotificationTap.countsAsActivity(kind: UploadDoneNotifier.stoppedKind))
    }

    /// 押した先: 2枚以上は旅の記録、1枚は投稿。ほかの知らせは拾わない
    func testTapOpensTripsOrPosts() {
        XCTAssertEqual(UploadDoneNotifier.tab(["kind": UploadDoneNotifier.kind, "count": 42]), .trips)
        XCTAssertEqual(UploadDoneNotifier.tab(["kind": UploadDoneNotifier.kind, "count": 1]), .posts)
        XCTAssertNil(UploadDoneNotifier.tab(["kind": "pass", "count": 3]))
        XCTAssertEqual(UploadDoneNotifier.body(count: 42), "押すと本棚が開きます")
    }

    /// 日常は何枚でも、本棚ではなく日常へ
    func testDailyOpensDaily() {
        XCTAssertEqual(UploadDoneNotifier.tab(["kind": UploadDoneNotifier.kind, "count": 3, "daily": true]), .daily)
        XCTAssertEqual(UploadDoneNotifier.tab(["kind": UploadDoneNotifier.kind, "count": 3, "daily": false]), .trips)
        XCTAssertEqual(UploadDoneNotifier.body(count: 3, daily: true), "押すとマイページが開きます")
    }
}
