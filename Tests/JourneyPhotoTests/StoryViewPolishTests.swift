import XCTest
@testable import JourneyPhoto

/// ストーリーを見る側の細かい直し（owner 2026-11-30「ストーリーなどの細かい機能ブラッシュアップして」）。
/// 決まりは画面を持たない型（`StoryPlayback`・`StoryQueue`・`StoryUploadCenter`）に置き、値と動きで確かめる
@MainActor
final class StoryViewPolishTests: XCTestCase {

    // MARK: - A1 打ちかけの返信を消さない

    /// 別の1本へ移っても書きかけを覚え、戻ったら同じ文を返す。空白だけは覚えない
    func testReplyDraftsRememberPerStory() {
        var drafts = TypingDrafts()
        XCTAssertEqual(drafts.text(on: .story("a")), "")
        drafts.set("夕焼けの色がすごい", on: .story("a"))
        drafts.set("行ってみたい", on: .story("b"))
        XCTAssertEqual(drafts.text(on: .story("a")), "夕焼けの色がすごい")
        XCTAssertEqual(drafts.text(on: .story("b")), "行ってみたい")
        // 消した（空白だけにした）ら忘れる
        drafts.set("  \n", on: .story("a"))
        XCTAssertEqual(drafts.text(on: .story("a")), "")
        XCTAssertEqual(drafts, {
            var only = TypingDrafts()
            only.set("行ってみたい", on: .story("b"))
            return only
        }(), "空白だけの書きかけを持ち続けている")
    }

    private func story(_ id: String, expiresAt: String? = "2099-01-01T00:00:00.000Z") throws -> Story {
        let expiry = expiresAt.map { ",\"expiresAt\":\"\($0)\"" } ?? ""
        return try JSONDecoder.api.decode(Story.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"userId\":\"u2\"\(expiry)}".utf8))
    }

    /// 並びを閉じてまた開くと、書きかけが欄に戻る（閲覧画面は開くたびに作り直される・2026-11-30 確かめ役の指摘）。
    /// 送ったら（空で覚え直したら）戻らない
    func testReplyDraftSurvivesClosingAndClearsAfterSending() throws {
        let store = Locked(TypingDrafts())
        let s = try story("s1")
        let other = try story("s2")
        // 1回目に開いた閲覧画面で打つ（欄の onChange が覚える）
        StoryPlayback.ReplyDrafts.remember("夕焼けの色がすごい", on: s, in: store)
        // 閉じて、また開く（新しい閲覧画面は store から欄を作る）
        XCTAssertEqual(StoryViewerView.openingReply(stories: [s, other], start: 0, from: store), "夕焼けの色がすごい",
                       "並びを閉じてまた開いたら書きかけが消えた")
        XCTAssertEqual(StoryViewerView.openingReply(stories: [s, other], start: 1, from: store), "")
        XCTAssertEqual(StoryViewerView.openingReply(stories: [], start: 0, from: store), "")
        // 送った（`sendReply` が空で覚え直す）
        StoryPlayback.ReplyDrafts.remember("", on: s, in: store)
        XCTAssertEqual(StoryViewerView.openingReply(stories: [s], start: 0, from: store), "", "送った返信が欄に戻った")
        XCTAssertEqual(store.value, TypingDrafts())
    }

    /// 期限が過ぎたストーリーの書きかけは返さず、次に覚えるときに捨てる。期限の読めない1本は期限で消さない
    func testReplyDraftForgetsExpiredStories() throws {
        let store = Locked(TypingDrafts())
        let now = Date(timeIntervalSince1970: 1_799_996_400)   // 2027-01-15T07:00:00Z
        let soon = try story("soon", expiresAt: "2027-01-15T08:00:00.000Z")   // now の1時間あと
        let unknown = try story("unknown", expiresAt: nil)
        StoryPlayback.ReplyDrafts.remember("また行きたい", on: soon, in: store, now: now)
        StoryPlayback.ReplyDrafts.remember("どこですか", on: unknown, in: store, now: now)
        XCTAssertEqual(StoryPlayback.ReplyDrafts.recalled(on: soon, from: store, now: now), "また行きたい")
        let later = now.addingTimeInterval(86_400 * 30)
        XCTAssertEqual(StoryPlayback.ReplyDrafts.recalled(on: soon, from: store, now: later), "",
                       "期限が過ぎたストーリーの書きかけを戻した")
        // 次に覚えるとき、過ぎた分は捨てる（覚え続けない）
        StoryPlayback.ReplyDrafts.remember("", on: unknown, in: store, now: later)
        XCTAssertEqual(store.value, TypingDrafts(), "期限の過ぎた書きかけを持ち続けている")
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
        XCTAssertEqual(StoryPlayback.pausedNote(c.note),
                       L("返信が書きかけです。送るか消すと続きます",
                         "Reply not sent. Send or clear it to continue."))
        XCTAssertFalse(StoryPlayback.pausedNote(c.note).contains("—"))
        XCTAssertFalse(StoryPlayback.pausedNote(c.note).contains("・"))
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
        XCTAssertEqual(Labels.Common.sendAgain, L("もう一度送る", "Send again"))
    }

    /// 送り直しても通らない断りは訳を出す。通信の失敗や混雑は「もう一度送る」（nil）（2026-12-30）
    func testReplyRefusalSaysWhyInsteadOfRetry() {
        func text(_ status: Int, _ message: String) -> String? {
            StoryPlayback.replyRefusalText(for: APIError.server(status: status, message: message))
        }
        let limit = "このストーリーへの返信は10件までです"
        XCTAssertEqual(text(429, limit), APIError.server(status: 429, message: limit).errorDescription)
        let closed = "この投稿は返信を受け付けていません"
        XCTAssertEqual(text(403, closed), APIError.server(status: 403, message: closed).errorDescription)
        XCTAssertEqual(text(404, "ストーリーが見つかりません"),
                       L("このストーリーはもう見られません", "This story is no longer available"))
        for (status, message) in [(429, ""), (404, ""), (409, "混み合っています"), (500, "送信に失敗しました")] {
            XCTAssertNil(text(status, message), "\(status) で送り直せない")
        }
        XCTAssertNil(StoryPlayback.replyRefusalText(for: APIError.unreachable))
    }

    /// 🔴 送っている間に続きを打ったら、送れても文とキーボードを残す（続きごと消えていた）。一言の候補は書きかけを消さない
    func testSentReplyKeepsWhatWasTypedMeanwhile() throws {
        let same = StoryPlayback.ReplySent(typed: "きれい ", sent: "きれい", fromDraft: true)
        XCTAssertTrue(same.clearsField)
        XCTAssertTrue(same.closesKeyboard)
        let more = StoryPlayback.ReplySent(typed: "きれい。どこですか", sent: "きれい", fromDraft: true)
        XCTAssertFalse(more.clearsField, "送っている間に打った続きを消した")
        XCTAssertFalse(more.closesKeyboard, "打っている途中でキーボードを下ろした")
        let quick = StoryPlayback.ReplySent(typed: "書きかけ", sent: "きれい", fromDraft: false)
        XCTAssertFalse(quick.clearsField)
        XCTAssertTrue(quick.closesKeyboard)

        // 覚えも同じ: 送った文なら忘れ、続きなら残す
        let store = Locked(TypingDrafts())
        let s = try story("s1")
        StoryPlayback.ReplyDrafts.remember("きれい。どこですか", on: s, in: store)
        StoryPlayback.ReplyDrafts.sent("きれい", on: s, in: store)
        XCTAssertEqual(StoryPlayback.ReplyDrafts.recalled(on: s, from: store), "きれい。どこですか")
        StoryPlayback.ReplyDrafts.sent("きれい。どこですか", on: s, in: store)
        XCTAssertEqual(StoryPlayback.ReplyDrafts.recalled(on: s, from: store), "")
    }

    // MARK: - 「写真を見る」「写真にしました」（2026-12-25）

    /// 🔴 開く写真を探している間は止める（次の1本へ進み、押したのに何も開かなかった）
    func testFindingAPhotoFreezesPlayback() {
        XCTAssertTrue(StoryPlayback.isFrozen(pressing: false, paused: false, menuOpen: false, sheetOpen: false,
                                             replyFocused: false, isSending: false, mediaReady: true,
                                             findingPhoto: true))
    }

    /// 二度押しで2回探さない。探し終えたら結果に関わらず印を下ろし、別の1本へ移った・ほかの画面が出た回は開かない
    func testPhotoOpeningAlwaysEnds() {
        var opening = StoryPlayback.PhotoOpening()
        XCTAssertFalse(opening.isFinding)
        XCTAssertTrue(opening.begin(on: "s1"))
        XCTAssertFalse(opening.begin(on: "s1"), "二度押しで2回探した")
        XCTAssertTrue(opening.isFinding)
        XCTAssertTrue(opening.isFinding(on: "s1"))
        XCTAssertFalse(opening.isFinding(on: "s2"), "次へ進んだ先の1本まで止まる")
        XCTAssertFalse(opening.isFinding(on: nil))
        XCTAssertTrue(opening.finish(on: "s1", otherScreenOpen: false))
        XCTAssertFalse(opening.isFinding, "探し終えてもストーリーが止まったまま")

        XCTAssertTrue(opening.begin(on: "s1"))
        XCTAssertFalse(opening.finish(on: "s2", otherScreenOpen: false), "別の1本の上に写真を開いた")
        XCTAssertFalse(opening.isFinding)
        XCTAssertTrue(opening.begin(on: "s1"))
        XCTAssertFalse(opening.finish(on: "s1", otherScreenOpen: true))
        XCTAssertFalse(opening.isFinding)
    }

    /// 会話・写真・作者のページの中でその人をブロックしたら、閉じたとき閲覧画面を離れる
    func testLeavesAfterBlockingInsideASheet() {
        XCTAssertTrue(StoryPlayback.leavesAfterSheet(ownerId: "u2", blocked: ["u2"]))
        XCTAssertFalse(StoryPlayback.leavesAfterSheet(ownerId: "u2", blocked: ["u3"]))
        XCTAssertFalse(StoryPlayback.leavesAfterSheet(ownerId: nil, blocked: ["u3"]))
    }

    // MARK: - A3 削除の確認・C2 項目の言葉

    func testDeleteMessageSaysRepliesStay() {
        XCTAssertEqual(StoryPlayback.deleteMessage,
                       L("見た人とリアクションの記録が消えます。文字の返信はメッセージに残ります。元に戻せません。",
                         "Your viewers and reactions will be deleted. Text replies stay in Messages. This can't be undone."))
    }

    /// 返信の「…」もストーリーの「…」と同じ言葉（「通報」「この人をブロック」にしない）
    func testMenuWordsMatchTheStoryMenu() {
        XCTAssertEqual(StoryPlayback.reportTitle, L("通報する", "Report"))
        XCTAssertEqual(StoryPlayback.blockTitle("mio.k"), L("mio.k をブロック", "Block mio.k"))
    }

    /// 名前が無い人・退会した人は「この人をブロック」（「ユーザー をブロック」「退会したユーザー をブロック」にしない）
    func testBlockTitleWithoutAName() throws {
        let person = L("この人をブロック", "Block this person")
        XCTAssertEqual(StoryPlayback.blockTitle(nil), person)
        XCTAssertEqual(StoryPlayback.blockTitle("  "), person)
        // ストーリーの「…」は名前の欄そのもの（`authorName` の「ユーザー」を使わない）
        let unnamed = try JSONDecoder.api.decode(Story.self, from: Data(#"{"id":"s","src":"/u/s.jpg","userId":"u2"}"#.utf8))
        XCTAssertEqual(StoryPlayback.blockTitle(unnamed.displayName), person)
        // 返信の一覧: 退会した人・名前の無い人
        func reply(_ json: String) throws -> StoryReply { try JSONDecoder.api.decode(StoryReply.self, from: Data(json.utf8)) }
        XCTAssertEqual(StoryPlayback.blockTitle(try reply(#"{"uid":"u3","name":"Mio","text":"x","deleted":true}"#).blockName), person)
        XCTAssertEqual(StoryPlayback.blockTitle(try reply(#"{"uid":"u3","text":"x"}"#).blockName), person)
        XCTAssertEqual(StoryPlayback.blockTitle(try reply(#"{"uid":"u3","name":"Mio","text":"x"}"#).blockName),
                       L("Mio をブロック", "Block Mio"))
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
        StoryUploadCenter.Job(audience: .followers, imageData: Data([n]), caption: "", location: "", coords: nil,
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
        XCTAssertEqual(StoryQueue.discardTitle, L("送れていない分を削除", "Delete unsent"))
        // 残りを残す「送信をやめる」とは別の言葉（押すと何が起きるかで見分ける）
        XCTAssertNotEqual(StoryQueue.discardTitle, StoryQueue.stopSendingTitle)
        XCTAssertEqual(StoryQueue.stopSendingTitle, L("送信をやめる", "Stop sending"))
        XCTAssertEqual(StoryQueue.discardNote(remaining: 2),
                       L("削除すると、送れていない2本は消えます", "Deleting removes the 2 unsent stories"))
        XCTAssertEqual(StoryQueue.discardNote(remaining: 1),
                       L("削除すると、送れていない1本は消えます", "Deleting removes the 1 unsent story"))
        // 数え方はストーリーの「本」にそろえる（「枚」と混ぜない）
        XCTAssertEqual(StoryQueue.partialFailure(posted: 2, total: 5, reason: "x"),
                       L("2本は送れましたが、残り3本は送れませんでした（x）", "Posted 2, but 3 failed (x)"))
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
