import XCTest
@testable import JourneyPhoto

/// メッセージ（DM・第1段・札 #505・2026-11-10）の入口・通知・二重送信の鍵・文言の決まり。
///
/// 2026-12-17 判断（札 #816・#961）: 元のファイルの文字の並びを読んでいた試験を、判断を出した部品の値の試験に替えた。
/// 通知を押した行き先は `NotificationTap`、会話を開く・読み直す・断りの文を消す判断は `DMOpenRules`、
/// 送る1通の鍵は `DMThreadLog`。画面がそれを呼ぶ配線は、UI テスト（`ScreenshotTests` の受信箱「dm.new.open」・プロフィールの「profile.message」）が見る。
/// 試験は全部 `async`: 同期のままだと Linux の自動登録が `main actor-isolated` でコンパイルできない
@MainActor
final class DirectMessageWiringTests: XCTestCase {

    private static let me = "0b6f1c1e-1111-4aaa-8aaa-000000000009"
    private static let peer = "a1b2c3d4-0000-4000-8000-00000000000f"
    private static var conv: String { DMRules.conversationId(me, peer) }

    /// 入口: 見出しのベルの左に吹き出し（`bubble.left`・紙飛行機ではない・owner 指示）
    func testHeaderUsesTheBubbleAndTheBell() async {
        XCTAssertEqual(AppHeaderInbox.messagesSymbol, "bubble.left")
        XCTAssertEqual(AppHeaderInbox.bellSymbol, "bell")
        XCTAssertFalse(AppHeaderInbox.messagesSymbol.contains("paperplane"), "入口の絵が紙飛行機")
    }

    // MARK: - 通知を押した行き先

    /// `NOTIF_DM` を押したら、お知らせではなくその会話へ
    func testDMPushOpensTheConversation() async {
        XCTAssertEqual(NotificationTap.resolve(["type": "dm", "convId": Self.conv, "byId": Self.peer]),
                       .conversation(Self.conv))
        XCTAssertEqual(NotificationTap.resolve(["type": "storyreply", "convId": Self.conv]), .conversation(Self.conv))
    }

    /// 会話の知らせが先: 会話の中身を持った知らせは、同じ中身にお知らせの種類があってもお知らせへ行かない。
    /// 会話の id の形でなければ（パスに入れない値）お知らせに回る
    func testConversationComesBeforeTheActivityList() async {
        let both: [AnyHashable: Any] = ["type": "dm", "convId": Self.conv, "photoId": "p1", "byId": Self.peer]
        XCTAssertEqual(NotificationTap.resolve(both), .conversation(Self.conv))
        let unsafe: [AnyHashable: Any] = ["type": "dm", "convId": "../user/account"]
        XCTAssertEqual(NotificationTap.resolve(unsafe), .activity(AppNotification.fromPush(unsafe)), "パスに入れない会話 id を開く")
        XCTAssertEqual(NotificationTap.resolve(["type": "like", "photoId": "p1", "byId": Self.peer]),
                       .activity(AppNotification.fromPush(["type": "like", "photoId": "p1", "byId": Self.peer])))
        XCTAssertEqual(NotificationTap.resolve([:]), .activity(nil), "中身が無い知らせは一覧を開くだけ")
    }

    /// 端末の中で予約した知らせ（見頃・投稿の完了・すれちがいの束・サインインの方法）は、お知らせの出来事にしない
    func testLocalNotificationsHaveTheirOwnDestinations() async {
        XCTAssertEqual(NotificationTap.resolve(["kind": SeasonReminder.kind, SeasonReminder.slugsKey: ["kyoto-kiyomizu"]]),
                       .seasonReminder(.spot(slug: "kyoto-kiyomizu")))
        XCTAssertEqual(NotificationTap.resolve(["kind": SeasonReminder.kind]), .seasonReminder(.wishlist))
        XCTAssertEqual(NotificationTap.resolve(["kind": UploadDoneNotifier.kind, "count": 1]), .uploadDone(.posts))
        XCTAssertEqual(NotificationTap.resolve(["kind": UploadDoneNotifier.kind, "count": 3]), .uploadDone(.trips))
        XCTAssertEqual(NotificationTap.resolve(["kind": PassBundleNotifier.kind]), .passBundle)
        XCTAssertEqual(NotificationTap.resolve(["kind": StoryKeepReminder.kind]), .storyKeepReminder,
                       "ストーリーが消える前の知らせをお知らせ一覧へ送っている")
        XCTAssertEqual(NotificationTap.resolve(["type": NotificationRouter.signinMethodsPushType]), .signinMethods)
    }

    /// 前面で届いた会話の知らせは、その会話を開いている間だけ帯を出さない
    func testBannerIsHiddenOnlyWhileTheConversationIsOpen() async {
        XCTAssertTrue(NotificationRouter.presentation(forDMWhileShowing: true).isEmpty)
        XCTAssertFalse(NotificationRouter.presentation(forDMWhileShowing: false).isEmpty)
    }

    // MARK: - 会話を開く

    /// 通知の会話は、今ログインしている人の会話だけ開く（受信箱が出ている回）
    func testPushConversationMustBelongToTheCurrentUser() async {
        let mine = DMRules.conversationId(Self.me, Self.peer)
        XCTAssertTrue(DMOpenRules.opensInInbox(conversationId: mine, currentUser: Self.me))
        XCTAssertFalse(DMOpenRules.opensInInbox(conversationId: DMRules.conversationId("someone", "else"), currentUser: Self.me),
                       "受信箱が出ている回に、前の人の会話を積む")
        XCTAssertFalse(DMOpenRules.opensInInbox(conversationId: mine, currentUser: nil), "ログアウト中に開く")
        XCTAssertFalse(GroupText.opens("someone_else", me: "me"))
        XCTAssertTrue(GroupText.opens(DMRules.conversationId("me", "you"), me: "me"))
    }

    /// 待ったあとに開くのは、押したときと同じ人がログインしていて、ほかの画面が閉じているときだけ
    func testOpensAfterWaitingOnlyForTheSameUserWithNothingOnTop() async {
        func opens(owner: String?, current: String?, otherScreen: Bool = false, id: String? = nil) -> Bool {
            DMOpenRules.opensAfterWaiting(conversationId: id ?? Self.conv, ownerWhenTapped: owner, currentUser: current,
                                          otherScreenShowing: otherScreen)
        }
        XCTAssertTrue(opens(owner: Self.me, current: Self.me))
        XCTAssertFalse(opens(owner: Self.me, current: Self.peer), "待っている間に人が替わっても開く")
        XCTAssertFalse(opens(owner: nil, current: nil), "ログインしていない人に開く")
        XCTAssertFalse(opens(owner: Self.me, current: nil))
        XCTAssertFalse(opens(owner: Self.me, current: Self.me, otherScreen: true), "ほかの画面が出ている間に重ねて出す")
        XCTAssertFalse(opens(owner: Self.me, current: Self.me, id: DMRules.conversationId("someone", "else")),
                       "待った後に、前の人の会話を開く")
    }

    /// 開けなかった回も黙らない: 遅くなったら吹き出しの案内、ログインが切れていたらその旨。前の人あてと、ずっと後は何も言わない
    func testAfterWaitingOpensHintsOrAsksToSignIn() async {
        func after(owner: String?, current: String?, waited: TimeInterval, id: String? = nil) -> DMOpenRules.AfterWaiting {
            DMOpenRules.afterWaiting(conversationId: id ?? Self.conv, ownerWhenTapped: owner, currentUser: current,
                                     waited: waited, openLimit: 5, hintLimit: 60)
        }
        XCTAssertEqual(after(owner: Self.me, current: Self.me, waited: 1), .open)
        XCTAssertEqual(after(owner: Self.me, current: Self.me, waited: 20), .hint, "遅れて閉じた回に何も言わない")
        XCTAssertEqual(after(owner: Self.me, current: Self.me, waited: 300), .nothing, "何分も後に知らせる")
        XCTAssertEqual(after(owner: nil, current: nil, waited: 1), .signIn, "ログインが切れているのに黙る")
        XCTAssertEqual(after(owner: nil, current: nil, waited: 300), .nothing)
        XCTAssertEqual(after(owner: nil, current: Self.me, waited: 1), .hint, "待っている間にログインした回は案内だけ")
        XCTAssertEqual(after(owner: Self.me, current: Self.peer, waited: 1), .nothing, "人が替わったのに案内する")
        XCTAssertEqual(after(owner: Self.me, current: Self.me, waited: 1, id: DMRules.conversationId("someone", "else")),
                       .nothing, "前の人あての会話を案内する")
    }

    // MARK: - 送る

    /// 送る1通の鍵は1回だけ作る。押し直しは同じ鍵・同じ写真で送り、二重に控えへ入れない
    func testRetryReusesTheKeyAndTheSameKeyIsNotBegunTwice() async {
        var log = DMThreadLog()
        let quote = DMPhotoQuote(id: "p1", state: "live", ownerId: Self.peer)
        XCTAssertTrue(log.begin(text: "こんにちは", clientId: "key-1", photo: quote))
        XCTAssertFalse(log.begin(text: "こんにちは", clientId: "key-1"), "同じ鍵で2通が控えに入る")
        XCTAssertTrue(log.isSending, "送っている最中は送信を押せない")
        XCTAssertNil(log.retryItem("key-1"), "送っている最中の1通を押し直せる")
        log.fail("key-1", reason: "圏外")
        XCTAssertFalse(log.isSending)
        let again = log.retryItem("key-1")
        XCTAssertEqual(again?.clientId, "key-1", "押し直しで新しい鍵になる")
        XCTAssertEqual(again?.photo?.id, "p1", "押し直しで写真が外れる")
        XCTAssertEqual(again?.text, "こんにちは")
        XCTAssertEqual(log.outgoing.count, 1)
        XCTAssertNil(log.retryItem("unknown"))
    }

    /// 送信の丸は送っている最中・圏外では押せない（写真の札があれば文が空でも押せる）
    func testSendButtonIsDisabledWhileSending() async {
        XCTAssertFalse(DMSendRules.sendEnabled(canSend: true, offline: false, sending: true, draft: "a", hasPhoto: false),
                       "送っている最中に送信を押せる（2通が同時に走る）")
        XCTAssertFalse(DMSendRules.sendEnabled(canSend: true, offline: true, sending: false, draft: "a", hasPhoto: false),
                       "圏外で送信を押せる")
        XCTAssertFalse(DMSendRules.sendEnabled(canSend: false, offline: false, sending: false, draft: "a", hasPhoto: false))
        XCTAssertFalse(DMSendRules.sendEnabled(canSend: true, offline: false, sending: false, draft: "  ", hasPhoto: false))
        XCTAssertTrue(DMSendRules.sendEnabled(canSend: true, offline: false, sending: false, draft: "", hasPhoto: true))
        XCTAssertTrue(DMSendRules.sendEnabled(canSend: true, offline: false, sending: false, draft: "a", hasPhoto: false))
    }

    /// 前面に戻った回は、間を置かずに1回読む（2026-12-28。通知から戻っても、届いた1通が10〜15秒出なかった）。
    /// はじめて開いた回は、読み込みと重ねて読まない
    func testReturningToAnOpenChatReadsAtOnce() async {
        let polling = ChatPolling()
        var log: [String] = []
        func run(foreground: Bool, reads: Int) async {
            let before = log.filter { $0 != "wait" }.count
            let task = Task { @MainActor in
                await polling.run(foreground: foreground, every: .seconds(10), pause: { _ in
                    log.append("wait")
                    await Task.yield()
                }, read: { returned in
                    log.append(returned ? "returned" : "read")
                    if log.filter({ $0 != "wait" }).count - before >= reads { withUnsafeCurrentTask { $0?.cancel() } }
                })
            }
            await task.value
        }
        await run(foreground: true, reads: 1)
        XCTAssertEqual(log, ["wait", "read"], "開いてすぐに、読み込みと重ねて読んでいる")
        await run(foreground: false, reads: 1)
        XCTAssertEqual(log, ["wait", "read"], "前面でないのに読んでいる")
        await run(foreground: true, reads: 2)
        XCTAssertEqual(log, ["wait", "read", "returned", "wait", "read"], "戻った回にすぐ読んでいない")
    }

    /// 10秒の読み直しは前面にいる間だけ。読み込み済みで圏外でないときだけ読む
    func testPollingStopsInBackgroundAndOffline() async {
        XCTAssertEqual(DMRules.pollInterval, .seconds(10), "10秒より短くしない")
        XCTAssertNotEqual(DMOpenRules.pollTaskKey(conversationId: "c", foreground: true),
                          DMOpenRules.pollTaskKey(conversationId: "c", foreground: false), "裏へ回っても読み直しが止まらない")
        XCTAssertNotEqual(DMOpenRules.pollTaskKey(conversationId: "c", foreground: true),
                          DMOpenRules.pollTaskKey(conversationId: "d", foreground: true))
        XCTAssertTrue(DMOpenRules.refreshesNow(loaded: true, offline: false))
        XCTAssertFalse(DMOpenRules.refreshesNow(loaded: true, offline: true))
        XCTAssertFalse(DMOpenRules.refreshesNow(loaded: false, offline: false))
    }

    /// 断られて欄に本文を戻したとき、戻した変化で断りの文を消さない（run 937: 送った 1・断られた 1・消えた 1）
    func testRestoredDraftKeepsTheRefusal() async {
        let restored = DMOpenRules.fieldEdit(old: "", new: "戻した本文", restoredDraft: "戻した本文", hasRefusal: true)
        XCTAssertEqual(restored, .init(keepsRestoredMark: true, clearsRefusal: false), "戻した本文で断りの文を消している")
        let typed = DMOpenRules.fieldEdit(old: "戻した本文", new: "戻した本文を直した", restoredDraft: "戻した本文", hasRefusal: true)
        XCTAssertEqual(typed, .init(keepsRestoredMark: false, clearsRefusal: true), "打ち直したのに断りの文が残る")
        let emptied = DMOpenRules.fieldEdit(old: "あ", new: "", restoredDraft: nil, hasRefusal: true)
        XCTAssertFalse(emptied.clearsRefusal, "欄を空にしただけで断りの文を消す")
        let none = DMOpenRules.fieldEdit(old: "あ", new: "あい", restoredDraft: nil, hasRefusal: false)
        XCTAssertEqual(none, .init(keepsRestoredMark: false, clearsRefusal: false))
    }

    // MARK: - ストーリーの返信

    /// 返信がどこに残るかは1つの言い方（`StoryPlayback.repliesStayInMessages`）
    func testStoryReplyWording() async {
        let stays = StoryPlayback.repliesStayInMessages
        XCTAssertTrue(stays.contains("メッセージに残ります"), stays)
        XCTAssertFalse(stays.contains("だけ届きます"), "返信はメッセージに残るのに「だけ届きます」のまま")
        XCTAssertFalse(stays.contains("一緒に消え"), "返信はメッセージに残るのに「消える」と言っている")
        XCTAssertTrue(StoryPlayback.deleteMessage.contains("メッセージに残ります"), StoryPlayback.deleteMessage)
        XCTAssertFalse(StoryPlayback.deleteMessage.contains("返信も消えます"))
    }

    /// 文言の決まり: 画面の字は日英（`L`）・「捨てる」「撮りどき」を出さない・本文は 12pt 以上
    func testWording() async throws {
        for file in ["Features/Messages/DMInboxView.swift", "Features/Messages/DMRequestsView.swift",
                     "Features/Messages/DMConversationView.swift", "Features/Messages/DMParts.swift",
                     "Core/Text/DirectMessages.swift"] {
            let text = try AppSources.code("Sources/JourneyPhoto/" + file)
            XCTAssertFalse(text.contains("捨て"), file)
            XCTAssertFalse(text.contains("撮りどき"), file)
            // 日本語の字を `L(` を通さずに `Text("…")` へ直に置かない
            let direct = text.range(of: #"Text\("[^"]*[ぁ-んァ-ン一-龥]"#, options: .regularExpression)
            XCTAssertNil(direct, "\(file): 英語の画面に日本語が出る")
            for size in [8, 9, 10, 11] {
                XCTAssertFalse(text.contains(".system(size: \(size))"), "\(file): \(size)pt の字")
            }
        }
    }
}
