import XCTest
@testable import JourneyPhoto

/// メッセージ（DM・第1段・札 #505・2026-11-10）の配線。画面は Linux で描けないので、**元のファイルを読んで**見張る
/// （`StoryV2RingsFixTests` と同じ作り）。入口・通知・二重送信の鍵・文言の決まり
/// 2026-11-10 判断: 試験は全部 `async`。同期のままだと Linux の自動登録が `main actor-isolated` で
/// コンパイルできない（PR #512 の単体テストの記録・bd5467af と同じ直し）
@MainActor
final class DirectMessageWiringTests: XCTestCase {

    /// `start` から `end` の手前まで
    private func slice(_ text: String, from start: String, to end: String,
                       file: StaticString = #filePath, line: UInt = #line) -> String {
        guard let s = text.range(of: start) else {
            XCTFail("「\(start)」が無い", file: file, line: line)
            return ""
        }
        guard let e = text.range(of: end, range: s.upperBound..<text.endIndex) else {
            XCTFail("「\(start)」の後に「\(end)」が無い", file: file, line: line)
            return ""
        }
        return String(text[s.lowerBound..<e.lowerBound])
    }

    private func index(of part: String, in text: String, file: StaticString = #filePath, line: UInt = #line) -> String.Index? {
        let found = text.range(of: part)?.lowerBound
        if found == nil { XCTFail("「\(part)」が無い", file: file, line: line) }
        return found
    }

    /// 入口: 見出しのベルの左に吹き出し（`bubble.left`・紙飛行機ではない・owner 指示）。点は受信箱の未読だけ
    func testHeaderHasMessagesLeftOfTheBell() async throws {
        let header = try AppSources.code("Sources/JourneyPhoto/Features/Common/AppHeader.swift")
        // 絵・読み上げ・行き先は `AppHeaderInbox` の1か所（2026-11-16）
        XCTAssertEqual(AppHeaderInbox.messagesSymbol, "bubble.left")
        XCTAssertEqual(AppHeaderInbox.bellSymbol, "bell")
        XCTAssertTrue(header.contains("Image(systemName: AppHeaderInbox.messagesSymbol)"))
        XCTAssertFalse(header.contains("paperplane"), "入口の絵が紙飛行機")
        XCTAssertTrue(header.contains("TabRouter.shared.openMessages()"))
        XCTAssertTrue(header.contains("AppHeaderInbox.openMessages()"))
        XCTAssertTrue(header.contains("if messagesUnread { headerDot }"))
        // 見出しの「探す」は 2026-11-12 に外した（下のタブと同じ所・案 第10章）。吹き出しが右の並びの先頭
        XCTAssertFalse(header.contains(#""header.search""#), "見出しの探すが戻った")
        let bubble = try XCTUnwrap(index(of: #""header.messages""#, in: header))
        let bell = try XCTUnwrap(index(of: "Image(systemName: AppHeaderInbox.bellSymbol)", in: header))
        XCTAssertLessThan(bubble, bell, "吹き出しがベルの左に無い")
        // 点は真鍮の共通の部品（黒地の上の合図）
        let dot = slice(header, from: "private var headerDot", to: "\n    }\n")
        XCTAssertTrue(dot.contains("BrassDot()"))
    }

    /// 点の数え方は受信箱の未読だけ（リクエスト・ブロックした相手は数えない）で、3つのタブに同じ値を配る
    func testRootWiresInboxAndPush() async throws {
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains("messages.hasUnread(hiding: hidden.blockedUserIds)"))
        // 2026-11-18 owner 判断でマイページの表紙の吹き出しを外した（ホーム・探す・マップの3つの見出し）
        XCTAssertEqual(root.components(separatedBy: "messagesUnread: messagesUnread").count - 1, 3, "タブごとに点の値が違う")
        XCTAssertTrue(root.contains(".onChange(of: tabRouter.messagesRequests)"))
        XCTAssertTrue(root.contains(".onChange(of: router.conversationRequests)"))
        XCTAssertTrue(root.contains("DMInboxView(openConversation: $messagesTarget)"))
        let take = slice(root, from: "private func takeConversationRequest()", to: "\n    }\n\n")
        XCTAssertTrue(take.contains("router.takePendingConversation()"))
        XCTAssertTrue(take.contains("ModalProbe.isPresenting()"), "ほかの画面が出ている間に重ねて出そうとしている")
        XCTAssertTrue(take.contains("auth.userId == owner"), "待っている間に人が替わっても開く")

        let app = try AppSources.code("Sources/JourneyPhoto/App/JourneyPhotoApp.swift")
        XCTAssertTrue(app.contains(".environmentObject(messages)"))
        let env = try AppSources.code("Sources/JourneyPhoto/App/AppEnvironment.swift")
        XCTAssertTrue(env.contains("self.dm = DMService(api: api)"))
    }

    /// `NOTIF_DM` を押したら、お知らせではなくその会話へ（お知らせの行き先より先に分ける）
    func testDMPushOpensTheConversation() async throws {
        let delegate = try AppSources.code("Sources/JourneyPhoto/App/AppDelegate.swift")
        let received = slice(delegate, from: "didReceive response: UNNotificationResponse", to: "\n    }\n}")
        if let dm = index(of: "NotificationRouter.dmConversationId(", in: received),
           let activity = index(of: "AppNotification.fromPush(", in: received) {
            XCTAssertLessThan(dm, activity)
        }
        XCTAssertTrue(received.contains("NotificationRouter.shared.openConversation(conversationId)"))
    }

    /// 送る1通は**1回だけ**鍵を作る。押し直しは同じ鍵で送る（二重に入らない）
    func testSendCreatesTheKeyOnceAndRetryReusesIt() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMConversationView.swift")
        let send = slice(view, from: "private func send() async {", to: "\n    }\n")
        XCTAssertEqual(send.components(separatedBy: "DMRules.newClientId()").count - 1, 1)
        // 2026-12-11（札 #875 の 2）: 写真の頁から持ってきた写真も、同じ控え（`log.begin(photo:)`）と同じ送り方（`deliver(photoId:)`）
        XCTAssertTrue(send.contains("log.begin(text: text, clientId: clientId, photo: photo)"))
        XCTAssertTrue(send.contains("deliver(text: text, clientId: clientId, photoId: photo?.id)"))
        let retry = slice(view, from: "private func retry(_ clientId: String) async {", to: "\n    }\n")
        XCTAssertFalse(retry.contains("newClientId"), "押し直しで新しい鍵を作っている（二重に入る）")
        // 2026-12-11（札 #875）: 写真の引用も同じ鍵・同じ写真で送り直す（`retryItem`）
        XCTAssertTrue(retry.contains("log.retryItem(clientId)"))
        XCTAssertTrue(retry.contains("deliver(text: item.text, clientId: clientId, photoId: item.photo?.id)"))
        let deliver = slice(view, from: "private func deliver(text: String, clientId: String, photoId: String? = nil, planShared: Bool = false) async {", to: "private func accept() async")
        XCTAssertTrue(deliver.contains("environment.dm.send(conversationId, text: text, clientId: clientId, photoId: photoId)"))
        // 送っている間は送信を押せない（同じ時に2通を走らせない）
        XCTAssertTrue(view.contains("!log.isSending"))
    }

    /// 送信の丸は送っている最中は押せない（`sendEnabled` を名指しで見る・押し直しの guard とは別・レビュー指摘2）
    func testSendButtonIsDisabledWhileSending() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMConversationView.swift")
        let enabled = slice(view, from: "private func sendEnabled(_ text: String) -> Bool {", to: "\n    }\n")
        // 2026-12-11（札 #875 の 2）: 判断は `DMSendRules.sendEnabled` に出し、値で見張る（`PhotoDetailOwnerAndCommentsTests`）
        XCTAssertTrue(enabled.contains("sending: log.isSending"), "送っている最中に送信を押せる（2通が同時に走る）")
        XCTAssertTrue(enabled.contains("offline: connectivity.isOffline"), "圏外で送信を押せる")
        XCTAssertFalse(DMSendRules.sendEnabled(canSend: true, offline: false, sending: true, draft: "a", hasPhoto: false))
        XCTAssertFalse(DMSendRules.sendEnabled(canSend: true, offline: true, sending: false, draft: "a", hasPhoto: false))
        // 送るの丸は共通の入力欄（`DMComposer`・2026-11-20 札 #582）
        XCTAssertTrue(view.contains("sendEnabled: sendEnabled"))
        XCTAssertTrue(try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMParts.swift").contains(".disabled(!sendEnabled)"))
    }

    /// 10秒の読み直しは前面にいる間だけ（`.task(id:)` が前面の出入りで止まり、`poll` も前面でなければ回さない）
    func testPollingStopsInBackground() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMConversationView.swift")
        XCTAssertTrue(view.contains(#".task(id: "\(conversationId)#\(scenePhase == .active)") { await poll() }"#),
                      "裏へ回っても読み直しが止まらない")
        let poll = slice(view, from: "private func poll() async {", to: "\n    }\n")
        XCTAssertTrue(poll.contains("guard scenePhase == .active else { return }"))
        XCTAssertTrue(poll.contains("try? await Task.sleep(for: DMRules.pollInterval)"))
        XCTAssertTrue(poll.contains("!connectivity.isOffline"))
    }

    /// アイコンの数字（レビュー指摘1）: 会話を読んだら通知センターの通知を消し、受信箱の控えが変わったら数字を合わせ、
    /// お知らせを読んでもメッセージの未読分は残す
    func testBadgeFollowsMessages() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMConversationView.swift")
        let read = slice(view, from: "private func markRead() async {", to: "\n    }\n")
        XCTAssertTrue(read.contains("await push.removeDelivered(conversationId: conversationId)"))
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains(".onChange(of: messages.inbox) { _, _ in syncBadgeWithMessages() }"))
        let sync = slice(root, from: "private func syncBadgeWithMessages() {", to: "\n    }\n")
        XCTAssertTrue(sync.contains("AppBadge.syncValue("))
        XCTAssertTrue(sync.contains("bellOwner: unreadOwner"), "お知らせの数を今の人で読めたかを見ていない")
        XCTAssertTrue(root.contains(".onChange(of: unread) { _, _ in syncBadgeWithMessages() }"),
                      "お知らせの未読が後から読めた回に数字を合わせ直さない")
        let bell = try AppSources.code("Sources/JourneyPhoto/Features/Notifications/NotificationsView.swift")
        XCTAssertFalse(bell.contains("push.clearBadge()"), "お知らせを読んだらメッセージの未読まで 0 にしている")
        XCTAssertEqual(bell.components(separatedBy: "push.clearBadge(keepingMessages: messagesUnread)").count - 1, 3)
        let delegate = try AppSources.code("Sources/JourneyPhoto/App/AppDelegate.swift")
        let present = slice(delegate, from: "willPresent notification: UNNotification", to: "\n    }\n")
        XCTAssertTrue(present.contains("NotificationRouter.presentation(forDMWhileShowing: showing)"))
        XCTAssertTrue(view.contains(".onChange(of: router.dmArrival)"))
        XCTAssertTrue(view.contains(".onAppear { router.conversationOpened(conversationId) }"))
    }

    /// 通知の会話に今の人が入っていなければ開かない（レビュー指摘5）
    func testPushConversationMustBelongToTheCurrentUser() async throws {
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        let take = slice(root, from: "private func takeConversationRequest()", to: "\n    }\n\n")
        // 2026-11-20（札 #582）: グループの会話の知らせも開く。1対1は今までどおり今の人の会話だけ（`GroupText.opens`）
        XCTAssertTrue(take.contains("guard let me = auth.userId, GroupText.opens(id, me: me) else { return }"),
                      "受信箱が出ている回に、前の人の会話を積む")
        XCTAssertTrue(take.contains("GroupText.opens(id, me: owner)"), "待った後に、前の人の会話を開く")
        XCTAssertFalse(GroupText.opens("someone_else", me: "me"))
        XCTAssertTrue(GroupText.opens(DMRules.conversationId("me", "you"), me: "me"))
    }

    /// リクエストの札は画面に出た分だけ会話を読む（`LazyVStack`・最大50件を一度に読まない・レビュー指摘4）
    func testRequestFactsLoadLazily() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMRequestsView.swift")
        if let lazy = index(of: "LazyVStack(alignment: .leading, spacing: 0) {", in: view),
           let cards = index(of: "ForEach(requests) { request in", in: view),
           let facts = index(of: ".task(id: request.id) { await loadFacts(request) }", in: view) {
            XCTAssertLessThan(lazy, cards)
            XCTAssertLessThan(cards, facts)
        }
        XCTAssertFalse(view.contains("ScrollView {\n                VStack(alignment: .leading, spacing: 0) {"),
                       "札を全部いちどに作って、全部の会話を一度に読む")
    }

    /// 断られて欄に本文を戻したとき、戻した変化で断りの文を消さない（run 937: 送った 1・断られた 1・消えた 1）
    func testRestoredDraftKeepsTheRefusal() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMConversationView.swift")
        let change = slice(view, from: "private func edited(old: String, new: String) {", to: "private var composer: some View {")
        XCTAssertFalse(change.isEmpty, "欄の文が変わったときの始末が見つからない")
        if let skip = index(of: "if new == restoredDraft { return }", in: change),
           let clear = index(of: "fieldError = nil", in: change) {
            XCTAssertLessThan(skip, clear, "戻した本文で断りの文を消している")
        }
        let deliver = slice(view, from: "private func deliver(text: String, clientId: String, photoId: String? = nil, planShared: Bool = false) async {", to: "private func accept() async")
        if let mark = index(of: "restoredDraft = back", in: deliver), let set = index(of: "draft.text = back", in: deliver) {
            XCTAssertLessThan(mark, set, "戻す印を付ける前に欄へ戻している")
        }
    }

    /// 会話の状態（読み込み中・失敗・見られない・ブロック中・退会・圏外）がそろっている
    func testConversationStates() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMConversationView.swift") + (try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMBubble.swift"))
        for part in ["JPLoadingState(kind: .bubbles)", "会話を読み込めませんでした", "ブロック中です", "ブロックを解除",
                     "この会話は表示できません", "受信箱に戻る", "このユーザーは退会したため、メッセージを送れません。",
                     "圏外です。つながると送れます", "Labels.Common.sendAgain", "返信すると承認したことになり",
                     "DMText.requestNote(name: peerName, remaining: remaining)"] {
            XCTAssertTrue(view.contains(part), part)
        }
        let inbox = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMInboxView.swift")
        // 空の状態の一手は「新しいメッセージ」（2026-11-10 owner「普通にDMできる機能がいい」・ホームへ送らない）
        for part in ["JPLoadingState(kind: .people)", "まだメッセージはありません", "actionTitle: DMText.newMessageTitle",
                     "圏外です。つながると新しいメッセージが届きます", "ErrorBanner(", "if requestCount > 0"] {
            XCTAssertTrue(inbox.contains(part), part)
        }
        let requests = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMRequestsView.swift")
        // 2026-11-16（A8）: 承認の知らせは会話の画面が出す（`DMText.acceptedNotice`）。一覧は承認したら会話を積む
        XCTAssertTrue(view.contains("DMActionToast(text: DMText.acceptedNotice)"))
        for part in ["リクエストはありません", "route = Route(id: request.id, accepted: true)", "リクエストを削除しました",
                     "environment.dm.declineAll()", "environment.dm.accept(", "environment.dm.decline("] {
            XCTAssertTrue(requests.contains(part), part)
        }
    }

    /// ストーリーの返信欄（画面案 A〜E）
    func testStoryReplyField() async throws {
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryViewerView.swift")
        // 2026-11-30: 返信がどこに残るかは1つの言い方（`StoryPlayback.repliesStayInMessages`）。値で確かめる
        let stays = StoryPlayback.repliesStayInMessages
        XCTAssertTrue(stays.contains("メッセージに残ります"), stays)
        XCTAssertFalse(stays.contains("だけ届きます"), "返信はメッセージに残るのに「だけ届きます」のまま")
        XCTAssertFalse(stays.contains("一緒に消え"), "返信はメッセージに残るのに「消える」と言っている")
        // 自分のストーリーを消す確認も、返信は残ると言う（「返信も消えます」と言わない）
        XCTAssertTrue(StoryPlayback.deleteMessage.contains("メッセージに残ります"), StoryPlayback.deleteMessage)
        XCTAssertFalse(StoryPlayback.deleteMessage.contains("返信も消えます"))
        let send = slice(viewer, from: "private func sendReply(_ text: String, to story: Story, clearsDraft: Bool = false) async {",
                         to: "\n    }\n")
        if let gate = index(of: "gate.refusesURL(in: text)", in: send),
           let call = index(of: "environment.stories.reply(", in: send) {
            XCTAssertLessThan(gate, call, "URL を止める前に送っている")
        }
        XCTAssertTrue(send.contains("gate.limitReached"))
        // 「メッセージを見る」は応答の `dm` 欄で決める（写らなかった返信で会話へ誘わない・欄が無ければ2人から組む）
        XCTAssertTrue(send.contains("outcome.conversationToOpen(me: viewerId, owner: story.userId)"))
        XCTAssertTrue(viewer.contains("DMConversationView(conversationId: target.id)"))
        let replies = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryRepliesSheet.swift")
        XCTAssertTrue(replies.contains("DMConversationView(conversationId: conversationId)"))
        // 矢印は受信箱に在る会話だけ（写らなかった返信へ誘わない・2026-11-10）
        XCTAssertTrue(replies.contains("StoryReplyConversation.id(me: me, replier: uid, hasText: !item.body.isEmpty, inbox: messages.inbox)"))
        // ベルの未読は受信箱に入った返信を数えない（アイコンの数字と同じ数え方）
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains("environment.notifications.fetch().bellUnread"))
        let bell = try AppSources.code("Sources/JourneyPhoto/Features/Notifications/NotificationsView.swift")
        XCTAssertTrue(bell.contains("guard !row.isInMessages else { return false }"))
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

    /// 会話の「＋」（2026-12-11・札 #875）の門は、モデルの関数（`DMAttach.canSharePlan`・`DMAttach.canBegin`）だけを呼ぶ。
    /// 画面の配線を戻す（`planLock` を `canShare: true` に、`sendAttached(plan:)` の門を `peerId` に、`enabled` と
    /// `beginAttached` を圏外だけに）と落ちる
    func testAttachGatesAreWiredThroughTheModel() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMConversationView.swift")
        let canShare = slice(view, from: "private var canSharePlan: Bool {", to: "\n    }\n")
        XCTAssertTrue(canShare.contains("DMAttach.canSharePlan(incomingRequest: isIncomingRequest"), "共有の門がモデルを通っていない")
        let peer = slice(view, from: "private var tripSharePeer: TripSharePeer? {", to: "\n    }\n")
        XCTAssertTrue(peer.contains("guard canSharePlan, let peerId"), "今の入口とトレイで門が分かれている")
        XCTAssertTrue(view.contains("planLock: DMAttach.planShareLock(canShare: canSharePlan),"), "旅行プランの札が承認前でも押せる")
        let plan = slice(view, from: "private func sendAttached(plan: TripPlan) async {", to: "\n    }\n")
        XCTAssertTrue(plan.contains("guard canSharePlan, let peer = tripSharePeer else { return }"), "承認前のリクエストから共有できる")
        let canBegin = slice(view, from: "private var canBeginAttached: Bool {", to: "\n    }\n")
        XCTAssertTrue(canBegin.contains("DMAttach.canBegin(canAttach: canAttach, offline: connectivity.isOffline, sending: log.isSending)"),
                      "送っている最中でもトレイから送れる")
        XCTAssertTrue(view.contains("enabled: canBeginAttached,"), "トレイの押せる・押せないが門と分かれている")
        let begin = slice(view, from: "private func beginAttached(", to: "\n    }\n")
        XCTAssertTrue(begin.contains("guard canBeginAttached else { return nil }"), "送り始める処理が送っている最中を止めていない")
        // 返信して承認になったら、手元の会話も承認済みに（`accept()` と同じ）
        let deliver = slice(view, from: "private func deliver(text: String, clientId: String, photoId: String? = nil, planShared: Bool = false) async {",
                            to: "private func accept() async")
        XCTAssertTrue(deliver.contains("meta = meta?.acceptedLocally"), "返信で承認になっても旅行プランの札が止まったまま")
        // 動きを減らす設定では、最後の通までの送りも動かさない
        XCTAssertTrue(view.contains("withAnimation(DMAttachMotion.scrollAnimation(reduceMotion: reduceMotion))"))
    }
}
