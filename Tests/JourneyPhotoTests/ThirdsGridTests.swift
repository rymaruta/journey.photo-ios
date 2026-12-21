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

    /// 文字を打っている間と、札を指で動かしている間だけ出す
    func testStoryShowsGridWhileTypingOrMovingASticker() {
        XCTAssertTrue(StoryTextEditing.showsThirdsGrid(typing: true, draggingOverlay: false, dragSpoiled: false),
                      "文字を打っている間に線が出ない")
        XCTAssertTrue(StoryTextEditing.showsThirdsGrid(typing: false, draggingOverlay: true, dragSpoiled: false),
                      "札を動かしている間に線が出ない")
    }

    /// 🔴 **何もしていない間は出さない。** 打ち終えた・指を離したら消える（出たままにしない）。
    /// 書き出しはデータから描き直すので線は入らない（見張りは `Tools/check-config.py`）
    func testStoryHidesGridAtRest() {
        XCTAssertFalse(StoryTextEditing.showsThirdsGrid(typing: false, draggingOverlay: false, dragSpoiled: false))
    }

    /// 2本指が入って動かすのを打ち消した回は出さない（ゴミ箱・真ん中の線と同じ）。打っている間は出したまま
    func testStoryHidesGridWhenTheDragWasSpoiledByTwoFingers() {
        XCTAssertFalse(StoryTextEditing.showsThirdsGrid(typing: false, draggingOverlay: true, dragSpoiled: true))
        XCTAssertTrue(StoryTextEditing.showsThirdsGrid(typing: true, draggingOverlay: true, dragSpoiled: true))
    }
}
