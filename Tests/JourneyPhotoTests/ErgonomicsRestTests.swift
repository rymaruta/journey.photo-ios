import XCTest
@testable import JourneyPhoto

/// 点検「人間工学アーティファクト」（2026-11-14）の直し（入力欄の見本の字・探すの押し直し以外）と、
/// 前回の点検（2026-11-13）の残りの直し。画面は Linux で描けないので、値と書いてあるもので固定する
/// （`SheetClosePlacementTests` と同じ作り）。どれも直しを戻すと落ちる
@MainActor
final class ErgonomicsRestTests: XCTestCase {

    // MARK: - 投稿の終わりの触覚

    /// 全部上がったら成功、送れなかった写真があれば失敗、やめた回・何も送っていない回は鳴らさない
    func testSubmitHapticFollowsTheOutcome() async {
        XCTAssertEqual(UploadViewModel.submitHaptic(posted: 3, failed: 0, cancelled: false), .success)
        XCTAssertEqual(UploadViewModel.submitHaptic(posted: 2, failed: 1, cancelled: false), .failure)
        XCTAssertEqual(UploadViewModel.submitHaptic(posted: 0, failed: 2, cancelled: false), .failure)
        XCTAssertNil(UploadViewModel.submitHaptic(posted: 1, failed: 1, cancelled: true))
        XCTAssertNil(UploadViewModel.submitHaptic(posted: 0, failed: 0, cancelled: false))
    }

    // MARK: - 探すの人の0件

    /// 人の0件は空の部品（印・明朝の見出し・説明・一手）。打つ前・探している最中・読めなかった・短すぎるは別の文
    func testPeopleNoHitUsesEmptyState() async throws {
        XCTAssertTrue(SearchView.showsPeopleNoHit(query: "ka", searching: false, failed: false, tooShort: false))
        XCTAssertFalse(SearchView.showsPeopleNoHit(query: "", searching: false, failed: false, tooShort: false))
        XCTAssertFalse(SearchView.showsPeopleNoHit(query: "ka", searching: true, failed: false, tooShort: false))
        XCTAssertFalse(SearchView.showsPeopleNoHit(query: "ka", searching: false, failed: true, tooShort: false))
        XCTAssertFalse(SearchView.showsPeopleNoHit(query: "k", searching: false, failed: false, tooShort: true))
    }
}
