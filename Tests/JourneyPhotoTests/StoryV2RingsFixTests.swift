import XCTest
@testable import JourneyPhoto

/// v2 の板（StoryRings・Main・StoryInsights・StoryReplies・HighlightPlayer）に合わせた直し（2026-10-16）。
///
/// 画面の部品は Linux では描けないので、**値は数で**見張る（2026-12-17 判断・札 #961: 部品の作りを元のファイルの文字で照らす試験は消した。見た目は UI テストと画面写真が見る）。番号は直しの一覧（18・19・23〜25・27〜29・36〜42）。
final class StoryV2RingsFixTests: XCTestCase {

    // MARK: - 19 隣の面を本物の閲覧画面と同じ形に

    func testReelFaceMatchesTheViewerFrame() throws {
        XCTAssertEqual(StoryViewerMetrics.photoRadius, JPRadius.xl)
        XCTAssertEqual(StoryViewerMetrics.footerHeight, 60)
    }

    // MARK: - 23・24 反応の画面の印と読み上げ

    func testInsightsRowMarksMatchTheViewer() throws {
        XCTAssertEqual(StoryInsightsView.replySymbol, "message")
        // 2026-11-30: 反応は送られた絵文字の名前で読む（何でも「いいねしました」にしない）
        XCTAssertEqual(StoryInsightsView.reactionLabel("❤️"), L("いいねのリアクション", "Like reaction"))
        XCTAssertEqual(StoryInsightsView.reactionLabel("😂"), L("笑ったのリアクション", "Haha reaction"))
        XCTAssertEqual(StoryInsightsView.repliedLabel, L("返信しました", "Replied"))
    }

    // MARK: - 27・28 返信の一覧のシート

    func testRepliesSheetStopsAtTheBoardTop() throws {
        XCTAssertEqual(StoryRepliesSheet.boardTop, 160)
        XCTAssertEqual(Double(StoryRepliesSheet.detentFraction), 1 - 160.0 / 844.0, accuracy: 0.0001)
    }

    // MARK: - 29・36 ハイライトの再生

    func testHighlightBarDoesNotFlashWhileLoading() throws {
        // 読み込み中・中身があるときは出さない。札（空・失敗・もう無い）のときだけ出す
        XCTAssertFalse(HighlightPlayerView.showsNavigationBar(itemCount: nil, failed: false, gone: false),
                       "読み込み中にバーと題が出て、中身が出た瞬間に消える")
        XCTAssertFalse(HighlightPlayerView.showsNavigationBar(itemCount: 3, failed: false, gone: false))
        XCTAssertFalse(HighlightPlayerView.showsNavigationBar(itemCount: 3, failed: true, gone: false),
                       "中身を出したまま読み直しに失敗した回にバーが重なる")
        XCTAssertTrue(HighlightPlayerView.showsNavigationBar(itemCount: 0, failed: false, gone: false))
        XCTAssertTrue(HighlightPlayerView.showsNavigationBar(itemCount: nil, failed: true, gone: false))
        XCTAssertTrue(HighlightPlayerView.showsNavigationBar(itemCount: nil, failed: false, gone: true))
    }

    /// 中身が空のハイライト（2026-11-30）: 見る人には「まだストーリーがありません」だけ（持ち主の事情を言わない）、
    /// 本人には札の中に「編集」。もう無い札の言葉は編集の画面と同じ
    func testEmptyHighlightNote() throws {
        let theirs = HighlightPlayerView.emptyNote(isMine: false)
        XCTAssertEqual(theirs.title, L("まだストーリーがありません", "No stories yet"))
        XCTAssertNil(theirs.actionTitle, "見る人に編集の一手を出した")
        XCTAssertFalse(theirs.message.contains(L("アーカイブ", "archive")), "見る人に持ち主のアーカイブの話をした")
        let mine = HighlightPlayerView.emptyNote(isMine: true)
        XCTAssertEqual(mine.title, theirs.title)
        XCTAssertEqual(mine.actionTitle, L("編集", "Edit"))
        XCTAssertEqual(HighlightPlayerView.goneMessage, L("削除されたか、見られなくなりました。", "It was deleted or is no longer available."))
    }

    // MARK: - 37 自分のハイライトの「…」

    func testOwnHighlightAlwaysHasTheTopMenu() {
        XCTAssertTrue(StoryPlayback.showsTopMenu(isMine: true, inHighlight: true))
        // 「…」を開けば止められる（音が無くても中身が空にならない）
        let items = StoryPlayback.menuItems(isMine: true, isVideo: false, hasCaption: true, hasOwner: true,
                                            inHighlight: true)
        XCTAssertEqual(items, [.pause, .hideCaption])
        // ハイライト以外の自分の投稿は足元の「…」と2つ並べない（今まで通り）
        XCTAssertFalse(StoryPlayback.showsTopMenu(isMine: true, inHighlight: false))
    }

    // MARK: - 38・42 自分の輪の「＋」

    /// 「＋」の見た目は 22 のまま、押せるのは輪と名前の全体（44pt 以上）
    func testOwnPlusTapTargetIsAtLeast44() throws {
        XCTAssertEqual(StoryRingMetrics.plusSize, 22)
        XCTAssertGreaterThanOrEqual(StoryRingMetrics.size, WebTheme.minTapTarget)
    }

    // MARK: - 39 輪の切れ目

    func testRingSegmentGapIsFourPointsWithButtCaps() throws {
        XCTAssertEqual(StoryRingMetrics.strokeCircumference, 2 * Double.pi * 31, accuracy: 0.0001)
        let segments = StoryPlayback.ringSegments(count: 3)
        let gapPoints = (segments[1].start - segments[0].end) * StoryRingMetrics.strokeCircumference
        XCTAssertEqual(gapPoints, Double(StoryRingMetrics.segmentGap), accuracy: 0.05, "板の切れ目は約 4pt")
    }

    // MARK: - 40 人の輪の読み上げ

    func testRingAccessibilityLabel() throws {
        XCTAssertEqual(StoriesRow.ringLabel(name: "haru_t", count: 3, unseen: true),
                       L("haru_t のストーリー3本（まだ見ていない）", "haru_t's story, 3 items (not seen yet)"))
        XCTAssertEqual(StoriesRow.ringLabel(name: "nagi", count: 1, unseen: false),
                       L("nagi のストーリー1本（見た）", "nagi's story, 1 item (seen)"))
    }

    // MARK: - 41 読み込み中は輪の列を出さない

    func testRingsHideWhileFirstLoading() throws {
        XCTAssertFalse(StoriesRow.showsRings(settled: false, hasRings: false, uploading: false),
                       "読み込み中に輪の列が出る")
        XCTAssertTrue(StoriesRow.showsRings(settled: false, hasRings: true, uploading: false),
                      "持っている輪を読み直しのたびに消す（ちらつく）")
        XCTAssertTrue(StoriesRow.showsRings(settled: false, hasRings: false, uploading: true))
        XCTAssertTrue(StoriesRow.showsRings(settled: true, hasRings: false, uploading: false))
    }
}
