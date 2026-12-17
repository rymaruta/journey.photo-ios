import XCTest
@testable import JourneyPhoto

/// v2 の板（デザインシステム v2・2026-10-14）の第6・7段——**投稿とストーリー**の見た目の決まり。
///
/// 画面の部品は Linux では描けないので、**値は数で**見張る。
/// 2026-12-17 判断（札 #961・#816）: 部品の作り（色・並び・呼び出しの順）を元のファイルの文字で照らす試験は、実装を直すたびに壊れるので消した。見た目は UI テストと画面写真が見る。
///
/// 守っている CLAUDE.md の owner の好み: 未見の輪は真鍮・ストーリーの反応のハートは真鍮・親しい友達の ★ は真鍮・
/// 「写真を追加」は真鍮・写真の上は白（灰は白の透過）・本文 12pt 以上・押せるもの 44pt・危険の色は `WebTheme.danger`。
final class StoryV2DesignTests: XCTestCase {

    // MARK: - ストーリーの輪（v2 StoryRings）

    /// 外径 64・線 2・黒いすき間 3・写真 54。見た輪は白 22%、輪と輪の間は 14
    func testRingMetrics() {
        XCTAssertEqual(StoryRingMetrics.size, 64)
        XCTAssertEqual(StoryRingMetrics.stroke, JPStroke.emphasis)
        XCTAssertEqual(StoryRingMetrics.gap, JPStroke.ringGap)
        XCTAssertEqual(StoryRingMetrics.photo, 54)
        XCTAssertEqual(StoryRingMetrics.seenOpacity, 0.22)
        XCTAssertEqual(StoryRingMetrics.spacing, 14)
        XCTAssertEqual(StoryRingMetrics.metalStartDegrees, 210)
    }

    // MARK: - 見る画面（v2 StoryViewer・Paused・Menu・Reply・Mine・DeleteConfirm）

    func testViewerMetrics() {
        XCTAssertEqual(StoryViewerMetrics.progressHeight, 2.5)
        XCTAssertEqual(StoryViewerMetrics.progressGap, 3)
        XCTAssertEqual(StoryViewerMetrics.progressTrack, 0.32)
        XCTAssertLessThan(StoryViewerMetrics.pausedTrack, StoryViewerMetrics.progressTrack, "止めた線が沈んでいない")
        XCTAssertLessThan(StoryViewerMetrics.pausedScale, 1)
        XCTAssertEqual(StoryViewerMetrics.menuDim, 0.5)
        XCTAssertEqual(StoryViewerMetrics.replyDim, 0.55)
        XCTAssertEqual(StoryViewerMetrics.deleteDim, 0.6)
        XCTAssertEqual(StoryViewerMetrics.menuRowHeight, 56)
        XCTAssertEqual(StoryViewerMetrics.confirmWidth, 290)
        XCTAssertEqual(StoryViewerMetrics.confirmButtonHeight, 50)
        // 押せるもの 44 以上
        for size in [StoryViewerMetrics.menuRowHeight, StoryViewerMetrics.confirmButtonHeight,
                     StoryViewerMetrics.replyFieldHeight, StoryViewerMetrics.sendSize, StoryViewerMetrics.ownCircle] {
            XCTAssertGreaterThanOrEqual(size, WebTheme.minTapTarget)
        }
        XCTAssertGreaterThanOrEqual(StoryViewerMetrics.ownCountSize, Double(WebTheme.minBodyText))
    }

    func testCountBadgeCap() {
        XCTAssertEqual(CountBadge.text(count: 120, maximum: 99), "99+")
        XCTAssertEqual(CountBadge.text(count: 99, maximum: 99), "99")
        XCTAssertEqual(CountBadge.text(count: 3, maximum: nil), "3")
        XCTAssertEqual(CountBadge.text(count: 120, maximum: nil), "120", "上限なしの呼び出し（地図のピン）が変わった")
    }

    // MARK: - 反応の画面（v2 StoryInsights）

    func testInsightsTabsAndCounts() throws {
        XCTAssertEqual(StoryInsightsView.rowHeight, 60)
        XCTAssertGreaterThanOrEqual(StoryInsightsView.rowHeight, WebTheme.minTapTarget)
    }

    // MARK: - 投稿の入口（2026-11-18 案 B1。前の v2 PostSheet の選ぶシートは owner の採用でやめた）

    /// 下の「投稿」はすぐ写真の一覧。見出しの行・下の切り替えは案 B1 の模型の寸法。前の道しるべ（40 系）は引き継ぐ
    @MainActor
    func testCreateFlowHeaderAndSwitcher() async throws {
        // 2026-12-04 判断（owner「ユーザが触りやすいようにボタン大きくしてもいい」）: 220×48 から広げた。チップも見た目 44
        XCTAssertEqual(CreateFlowRules.capsuleWidth, 260)
        XCTAssertEqual(CreateFlowRules.capsuleHeight, 56)
        XCTAssertGreaterThanOrEqual(CreateFlowRules.capsuleHeight - 2 * CreateFlowRules.capsuleInset, WebTheme.minTapTarget, "選ぶ側の札が 44 より小さい")
        XCTAssertGreaterThanOrEqual(CreateFlowRules.chipHeight, WebTheme.minTapTarget, "入口のチップが 44 より小さい")
        XCTAssertEqual(CreateFlowRules.segmentIdentifier(.post), "post.choice.photo")
        XCTAssertEqual(CreateFlowRules.segmentIdentifier(.story), "post.choice.story")
    }

    // MARK: - 曲を選ぶ（v2 SongPicker）

    func testSongPickerRow() throws {
        XCTAssertEqual(SongPickerView.rowHeight, 68)
        XCTAssertEqual(SongPickerView.artworkSize, 48)
        XCTAssertGreaterThanOrEqual(SongPickerView.artworkSize, WebTheme.minTapTarget, "試し聴きの口が 44 より小さい")
    }

    // MARK: - 投稿の画面（v2 Upload）

    func testUploadStrip() throws {
        XCTAssertEqual(UploadStripLayout.thumbWidth, 84)
        XCTAssertEqual(UploadStripLayout.thumbHeight, 104)
        XCTAssertEqual(UploadStripLayout.spacing, 8)
        XCTAssertGreaterThanOrEqual(UploadStripLayout.numberSize, 22)
    }

    // MARK: - 構図を重ねて撮る（v2 ComposeGuide）

    func testComposeGuideControls() throws {
        XCTAssertEqual(ComposeGuideView.shutterSize, 76)
        XCTAssertGreaterThanOrEqual(ComposeGuideView.segmentInner + 6, WebTheme.minTapTarget)
    }

    // MARK: - ストーリーを作る（v2 StoryComposer・StoryComposerText）

    /// 🔴 ひとことは作る画面と見る画面で同じ 30（v1 は 32 と 30 でずれていた）
    func testComposerCaptionMatchesViewer() throws {
        XCTAssertEqual(StoryComposerView.captionSize, 30)
        XCTAssertEqual(StoryViewerMetrics.captionSize, StoryComposerView.captionSize)
    }

    func testTextTypingSwatches() throws {
        XCTAssertEqual(StoryTextTypingView.swatchSize, 30)
        XCTAssertEqual(StoryTextTypingView.chipHeight, 32)
    }

    // MARK: - 共通

    /// 一段浮かせた面（#1A1A1C）は1つの値（画面ごとに書かない）
    func testRaisedTileIsShared() throws {
        XCTAssertEqual(RaisedTile.hex, 0x1A1A1C)
    }
}
