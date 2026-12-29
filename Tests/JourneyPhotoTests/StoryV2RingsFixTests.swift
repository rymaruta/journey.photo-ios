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
        let items = StoryPlayback.menuItems(isMine: true, hasCaption: true, hasOwner: true,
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

    // MARK: - 41 読み込み中の列の形（2026-12-29）

    /// 前回だれかいた人は灰色の丸（自分の輪も）、いなかった人は低い行のまま。読み終えたら中身どおり
    func testLeadShapeWhileLoading() throws {
        func lead(_ settled: Bool, _ loaded: Bool, _ has: Bool, had: Bool) -> StoriesRow.Lead {
            StoriesRow.lead(settled: settled, loaded: loaded, hasRings: has, hadRings: { had })
        }
        XCTAssertEqual(lead(false, false, false, had: true), .placeholders, "読み終える前に、自分の輪が押せる形で出る")
        XCTAssertEqual(lead(false, false, false, had: false), .emptyRow, "だれもいなかった人の列が高くなる")
        XCTAssertEqual(lead(true, true, false, had: true), .emptyRow)
        XCTAssertEqual(lead(true, false, false, had: false), .mine, "読めなかった回は自分の輪と「もう一度」")
        XCTAssertEqual(lead(false, false, true, had: false), .mine, "持っている輪を隠す")
        XCTAssertEqual(StoriesRow.placeholderCount, 5)
    }

    /// ホームの骨組みの列は、読み込み中の `StoriesRow` と同じ形。ログインを確かめている間は、この端末で最後に読めた列から決める。
    /// 覚えは人ごとに1回だけ読む（描いている途中で形を変えない）
    @MainActor
    func testHomeBonesUseTheSameLead() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "story-guess-\(UUID().uuidString)"))
        let memory = StoryRowMemory(defaults: defaults)
        XCTAssertEqual(StoryRowGuess(memory: memory).lead(userId: nil), .emptyRow, "だれも読んでいない端末で高い列を取った")
        memory.remember(true, for: "a")
        let guess = StoryRowGuess(memory: memory)
        XCTAssertEqual(guess.lead(userId: nil), .placeholders, "ログインを確かめている間に低い行を出した")
        XCTAssertEqual(guess.lead(userId: "a"), .placeholders)
        XCTAssertEqual(guess.lead(userId: "b"), .emptyRow, "だれもいなかった人の列が高い")
        memory.remember(false, for: "a")
        XCTAssertEqual(guess.lead(userId: "a"), .placeholders, "骨組みの途中で高さが変わる")
        XCTAssertEqual(StoryRowGuess(memory: memory).lead(userId: nil), .emptyRow)
        memory.remember(true, for: "a")
        memory.removeData(for: "a")
        XCTAssertFalse(memory.lastHadRings, "退会した人の覚えが残る")
    }

    /// 覚えは人ごと。無ければ「いない」
    func testRowMemoryIsPerPerson() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "story-row-\(UUID().uuidString)"))
        let memory = StoryRowMemory(defaults: defaults)
        XCTAssertFalse(memory.hadRings(for: "a"))
        memory.remember(true, for: "a")
        XCTAssertTrue(memory.hadRings(for: "a"))
        XCTAssertFalse(memory.hadRings(for: "b"))
        XCTAssertFalse(memory.hadRings(for: nil))
        memory.remember(false, for: "a")
        XCTAssertFalse(memory.hadRings(for: "a"))
        memory.remember(true, for: "a")
        memory.removeData(for: "a")
        XCTAssertFalse(memory.hadRings(for: "a"))
    }
}
