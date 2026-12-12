import XCTest
@testable import JourneyPhoto

/// 細かい所の磨き（2026-12-12）で1つにそろえた言葉と、失敗の言い分けを見る
@MainActor
final class PolishWordingTests: XCTestCase {

    /// 題の無いプランは、どの画面でも同じ「無題のプラン」（前はホームの札だけ「旅行プラン」だった）
    func testEmptyTripTitleIsUntitledEverywhere() {
        XCTAssertEqual(TripPlan.displayTitle(""), "無題のプラン")
        XCTAssertEqual(TripPlan.displayTitle("  \n "), "無題のプラン", "空白だけの題も無題として出す")
        XCTAssertEqual(TripPlan.displayTitle(" 京都 "), "京都", "前後の空白は落とす")
        XCTAssertEqual(TripPlan(planId: "p1", title: "").displayTitle, "無題のプラン")
        XCTAssertEqual(HomePlanEntryText.existingTitle(plan: TripPlan(planId: "p1", title: ""), count: 1), "無題のプラン",
                       "ホームの札も同じ呼び名")
    }

    /// 写真を探す途中で読めなかったときは「開けません」と言い切らない
    func testPhotoOpenFailureIsNotNotFound() {
        XCTAssertEqual(DMPhotoOpen.Outcome.notFound.message, DMPhotoOpen.notFoundMessage)
        XCTAssertEqual(DMPhotoOpen.Outcome.failed.message, DMPhotoOpen.failedMessage)
        XCTAssertNotEqual(DMPhotoOpen.failedMessage, DMPhotoOpen.notFoundMessage)
    }

    /// 足あとが0人の文は、一覧と見る画面で同じ
    func testNoViewersWordingIsShared() {
        XCTAssertEqual(StoryInsightsView.noViewersYet, "まだ誰も見ていません")
    }
}
