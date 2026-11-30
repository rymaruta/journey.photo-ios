import XCTest
@testable import JourneyPhoto

/// ストーリーを見る側の細かい直し（owner 2026-11-30「ストーリーなどの細かい機能ブラッシュアップして」）。
/// 決まりは画面を持たない型（`StoryPlayback`・`StoryQueue`・`StoryUploadCenter`）に置き、値と動きで確かめる
@MainActor
final class StoryViewPolishTests: XCTestCase {

    // MARK: - A1 打ちかけの返信を消さない

    /// 別の1本へ移っても書きかけを覚え、戻ったら同じ文を返す。空白だけは覚えない
    func testReplyDraftsRememberPerStory() {
        var drafts = StoryPlayback.ReplyDrafts()
        XCTAssertEqual(drafts.text(on: "a"), "")
        drafts.set("夕焼けの色がすごい", on: "a")
        drafts.set("行ってみたい", on: "b")
        XCTAssertEqual(drafts.text(on: "a"), "夕焼けの色がすごい")
        XCTAssertEqual(drafts.text(on: "b"), "行ってみたい")
        // 消した（空白だけにした）ら忘れる
        drafts.set("  \n", on: "a")
        XCTAssertEqual(drafts.text(on: "a"), "")
        XCTAssertEqual(drafts, {
            var only = StoryPlayback.ReplyDrafts()
            only.set("行ってみたい", on: "b")
            return only
        }(), "空白だけの書きかけを持ち続けている")
    }

    /// 書きかけで止めるのは「文字があり、打っていない・送っていない」間だけ
    func testDraftHoldsOnlyWhileTextIsLeftUnsent() {
        XCTAssertTrue(StoryPlayback.draftHolds(reply: "きれい", replyFocused: false, isSending: false))
        XCTAssertFalse(StoryPlayback.draftHolds(reply: "", replyFocused: false, isSending: false))
        XCTAssertFalse(StoryPlayback.draftHolds(reply: "   ", replyFocused: false, isSending: false))
        // 打っている間・送っている間は別の理由で止まっている（札は出さない）
        XCTAssertFalse(StoryPlayback.draftHolds(reply: "きれい", replyFocused: true, isSending: false))
        XCTAssertFalse(StoryPlayback.draftHolds(reply: "きれい", replyFocused: false, isSending: true))
    }

    /// 書きかけがある間は再生を止める（キーボードを閉じても進まない）
    func testDraftFreezesPlayback() {
        XCTAssertTrue(StoryPlayback.isFrozen(pressing: false, paused: false, menuOpen: false, sheetOpen: false,
                                             replyFocused: false, isSending: false, mediaReady: true,
                                             draftHeld: true))
        XCTAssertFalse(StoryPlayback.isFrozen(pressing: false, paused: false, menuOpen: false, sheetOpen: false,
                                              replyFocused: false, isSending: false, mediaReady: true,
                                              draftHeld: false))
    }

    /// 書きかけで止めている間は一時停止の札を出し、書きかけの話をする。見出しと足元は隠さない（返信欄に届く）
    func testDraftShowsThePausedPill() {
        let c = StoryPlayback.chrome(longHeld: false, paused: false, overlayOpen: false, draftHeld: true)
        XCTAssertTrue(c.showsPill)
        XCTAssertFalse(c.hidesChrome, "書きかけで止めた間に返信欄を隠している")
        XCTAssertEqual(c.note, .draft)
        XCTAssertTrue(StoryPlayback.pausedNote(c.note).contains("返信"), StoryPlayback.pausedNote(c.note))
        // 長押ししても「指を離すと続きから」とは言わない（離しても書きかけで止まったまま）
        XCTAssertEqual(StoryPlayback.chrome(longHeld: true, paused: false, overlayOpen: false, draftHeld: true).note,
                       .draft)
        // メニュー・削除の確認が開いている間は札を出さない（今までどおり）
        XCTAssertFalse(StoryPlayback.chrome(longHeld: false, paused: false, overlayOpen: true, draftHeld: true).showsPill)
    }

    // MARK: - A2 返信を送れなかった

    /// 欄の文を送った回は欄の今の文を送り直し、打ち直したら知らせを消す。一言の候補はその文を送り直す
    func testReplyFailureRetriesTheRightText() {
        let typed = StoryPlayback.ReplyFailure(storyId: "s", text: "夕焼け", fromDraft: true)
        XCTAssertEqual(typed.retryText(draft: "夕焼けの色がすごい"), "夕焼けの色がすごい")
        XCTAssertTrue(typed.clearsOnEdit)
        let quick = StoryPlayback.ReplyFailure(storyId: "s", text: "きれい", fromDraft: false)
        XCTAssertEqual(quick.retryText(draft: "書きかけ"), "きれい", "一言の候補の送り直しで書きかけを送った")
        XCTAssertFalse(quick.clearsOnEdit)
        XCTAssertEqual(StoryPlayback.replyFailedMessage, L("返信を送れませんでした", "Couldn't send your reply"))
        XCTAssertEqual(StoryPlayback.replyRetryTitle, L("もう一度送る", "Send again"))
    }

    // MARK: - A3 削除の確認・C2 項目の言葉

    func testDeleteMessageSaysRepliesStay() {
        XCTAssertEqual(StoryPlayback.deleteMessage,
                       L("見た人の記録が消えます。届いた返信はメッセージに残ります。元に戻せません。",
                         "Your viewer list is deleted. Replies you received stay in Messages. This can't be undone."))
    }

    /// 返信の「…」もストーリーの「…」と同じ言葉（「通報」「この人をブロック」にしない）
    func testMenuWordsMatchTheStoryMenu() {
        XCTAssertEqual(StoryPlayback.reportTitle, L("通報する", "Report"))
        XCTAssertEqual(StoryPlayback.blockTitle("mio.k"), L("mio.k をブロック", "Block mio.k"))
    }

    // MARK: - B 反応の画面

    func testInsightsWords() {
        XCTAssertEqual(StoryInsightsView.viewersTitle, L("見た人", "Viewers"))
        XCTAssertEqual(StoryInsightsView.reactionsTitle, L("リアクション", "Reactions"))
        XCTAssertEqual(StoryInsightsView.Scope.viewers.label, StoryInsightsView.viewersTitle)
        XCTAssertEqual(StoryInsightsView.Scope.reactions.label, StoryInsightsView.reactionsTitle)
    }

    /// ❤️ だけ真鍮のハート、ほかは送られた絵文字。読み上げも絵文字ごとに違う
    func testReactionMarkFollowsTheEmoji() {
        XCTAssertTrue(StoryInsightsView.showsHeart(for: "❤️"))
        for emoji in StoryService.reactions.dropFirst() {
            XCTAssertFalse(StoryInsightsView.showsHeart(for: emoji), emoji)
        }
        let labels = Set(StoryService.reactions.map(StoryInsightsView.reactionLabel))
        XCTAssertEqual(labels.count, StoryService.reactions.count, "違う反応を同じ言葉で読んでいる")
    }

    // MARK: - D1 送っている間に輪を押して「送信をやめる」

    private func job(_ n: UInt8) -> StoryUploadCenter.Job {
        StoryUploadCenter.Job(imageData: Data([n]), caption: "", location: "", coords: nil,
                              song: nil, durationSec: 5, archive: false)
    }

    /// いま送っている1本は通し、残りは上げ始めない。残りは持ったまま（送り直せる）
    func testCancelSendingFinishesTheCurrentOneAndKeepsTheRest() async {
        let center = StoryUploadCenter()
        var sent: [UInt8] = []
        var inFlight = false
        var release = false
        center.start([job(1), job(2), job(3)], ownerId: "me", currentUserId: { "me" },
                     send: { j, _ in
                         inFlight = true
                         while !release { await Task.yield() }
                         sent.append(j.imageData[0])
                     })
        for _ in 0..<200 where !inFlight { await Task.yield() }
        XCTAssertTrue(inFlight, "1本目の送信が始まらない")
        center.cancelSending()
        release = true
        for _ in 0..<200 { await Task.yield() }
        XCTAssertEqual(sent, [1], "やめたのに2本目以降を送った")
        guard case .failed(let message, let remaining) = center.phase else {
            return XCTFail("やめたのに止まっていない: \(center.phase)")
        }
        XCTAssertEqual(remaining, 2)
        XCTAssertEqual(message, StoryQueue.stoppedMessage(posted: 1, total: 3))
        XCTAssertEqual(center.finished, 0)
        // 送り直すと残りだけ出る（やめた印を持ち越さない）
        center.retry()
        for _ in 0..<400 { await Task.yield() }
        XCTAssertEqual(sent, [1, 2, 3])
        XCTAssertEqual(center.phase, .idle)
        XCTAssertEqual(center.finished, 1)
    }

    /// 最後の1本を送っている間にやめても、出し終えたらふつうに終わる（残りが無い）
    func testCancelOnTheLastOneJustFinishes() async {
        let center = StoryUploadCenter()
        var inFlight = false
        var release = false
        center.start([job(1)], ownerId: "me", currentUserId: { "me" },
                     send: { _, _ in
                         inFlight = true
                         while !release { await Task.yield() }
                     })
        for _ in 0..<200 where !inFlight { await Task.yield() }
        center.cancelSending()
        release = true
        for _ in 0..<200 { await Task.yield() }
        XCTAssertEqual(center.phase, .idle)
        XCTAssertEqual(center.finished, 1)
    }

    /// 送っていないときの「やめる」は何もしない（失敗した並びを動かさない）
    func testCancelWhileIdleDoesNothing() {
        let center = StoryUploadCenter()
        center.cancelSending()
        XCTAssertEqual(center.phase, .idle)
    }

    // MARK: - D2 送れなかったときの確かめ

    func testDiscardWordsSayWhatIsDeleted() {
        XCTAssertEqual(StoryQueue.discardTitle, L("送るのをやめる", "Stop sending"))
        XCTAssertEqual(StoryQueue.discardNote(remaining: 2),
                       L("送るのをやめると、送れていない2本は消えます",
                         "If you stop, the 2 unsent stories will be deleted"))
        XCTAssertEqual(StoryQueue.stoppedMessage(posted: 0, total: 2), L("送信をやめました", "Stopped sending"))
    }

    // MARK: - D3 一度も読めなかった回の「もう一度」

    func testRingRetryOnlyBeforeTheFirstLoad() {
        XCTAssertTrue(StoriesRow.offersRetry(settled: true, loaded: false, hasRings: false))
        // 読み込み中は出さない
        XCTAssertFalse(StoriesRow.offersRetry(settled: false, loaded: false, hasRings: false))
        // 一度でも読めたら、失敗しても前の輪を出し続ける
        XCTAssertFalse(StoriesRow.offersRetry(settled: true, loaded: true, hasRings: false))
        XCTAssertFalse(StoriesRow.offersRetry(settled: true, loaded: false, hasRings: true))
    }
}
