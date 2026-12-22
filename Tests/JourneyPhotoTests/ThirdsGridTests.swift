import XCTest
@testable import JourneyPhoto

/// 三分割の線（`ThirdsGrid`・2026-12-21）と、ストーリーを作る画面で出す条件（`StoryTextEditing.showsThirdsGrid`）。
/// owner「文字書くときとかなど写真にグリッドでたほうがいいね」
final class ThirdsGridTests: XCTestCase {

    // MARK: 線の位置

    /// 枠を縦横それぞれ三等分する4本。枠の端から端まで引く（枠の外へ出ない）
    func testSegmentsSplitTheFrameIntoThirds() {
        let rect = CGRect(x: 10, y: 20, width: 90, height: 60)
        let segments = ThirdsGrid.segments(in: rect)
        XCTAssertEqual(segments, [
            .init(from: CGPoint(x: 40, y: 20), to: CGPoint(x: 40, y: 80)),
            .init(from: CGPoint(x: 70, y: 20), to: CGPoint(x: 70, y: 80)),
            .init(from: CGPoint(x: 10, y: 40), to: CGPoint(x: 100, y: 40)),
            .init(from: CGPoint(x: 10, y: 60), to: CGPoint(x: 100, y: 60)),
        ])
    }

    /// 見た目は切り抜きの枠の前の線と同じ（白 60%・0.5pt）。ストーリーの画面も同じ部品を使う
    func testLooksLikeTheCropFrameLines() {
        XCTAssertEqual(ThirdsGridLines.opacity, 0.6)
        XCTAssertEqual(ThirdsGridLines.lineWidth, 0.5)
    }

    // MARK: ストーリーを作る画面で出す条件

    private func shows(overlay: Bool = false, spoiled: Bool = false, vote: Bool = false, voteSpoiled: Bool = false) -> Bool {
        StoryTextEditing.showsThirdsGrid(draggingOverlay: overlay, dragSpoiled: spoiled,
                                         draggingVote: vote, voteDragSpoiled: voteSpoiled)
    }

    /// 札・スタンプを指で動かしている間と、投票の札を動かしている間に出す（置き場所を決めるのは動かす時）
    func testStoryShowsGridWhileMovingASticker() {
        XCTAssertTrue(shows(overlay: true), "札を動かしている間に線が出ない")
        XCTAssertTrue(shows(vote: true), "投票の札を動かしている間に線が出ない")
    }

    /// 🔴 **何もしていない間は出さない。** 指を離したら消える（出たままにしない）。文字を打つ間もここ
    /// （打つ画面の幕の下でほとんど見えず、打つ文字は画面の真ん中に出るので目安にならない・2026-12-21 のレビュー）。
    /// 書き出しはデータから描き直すので線は入らない（見張りは `Tools/check-config.py`）
    func testStoryHidesGridAtRest() {
        XCTAssertFalse(shows())
    }

    /// 2本指が入って動かすのを打ち消した回は出さない（ゴミ箱・真ん中の線と同じ）。札と投票のどちらも
    func testStoryHidesGridWhenTheDragWasSpoiledByTwoFingers() {
        XCTAssertFalse(shows(overlay: true, spoiled: true))
        XCTAssertFalse(shows(vote: true, voteSpoiled: true))
    }
}
