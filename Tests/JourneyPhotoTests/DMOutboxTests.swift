import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 会話の、送っている途中と送れなかった1通の箱（2026-12-21・`DMOutbox`）。会話から戻っても跡なく消えないこと
@MainActor
final class DMOutboxTests: XCTestCase {

    private let place = DMOutbox.Place.dm("a_b")

    private func sending(_ id: String, _ text: String = "やあ", attached: Bool = false) -> DMOutgoing {
        DMOutgoing(clientId: id, text: text, createdAt: Date(), phase: .sending, attached: attached)
    }

    private func message(_ id: String) -> DMMessage {
        DMMessage(id: id, from: "a", mine: true, text: "やあ", t: "2026-12-21T00:00:00.000Z")
    }

    /// 会話ごとに覚え、送れなかった1通は同じ鍵のまま戻る
    func testKeepsFailedMessagesPerConversationWithTheSameKey() {
        let box = DMOutbox()
        box.put(sending("k-1"), on: place)
        box.put(sending("k-2", "集合は9時"), on: .group("g1"))
        box.failed("k-1", on: place, reason: "圏外です")
        XCTAssertEqual(box.items(on: place).map(\.clientId), ["k-1"])
        XCTAssertEqual(box.items(on: place).first?.phase, .failed("圏外です"))
        XCTAssertEqual(box.items(on: .group("g1")).map(\.text), ["集合は9時"])
        XCTAssertEqual(box.items(on: .dm("g1")), [], "同じ id でも種類が違えば別の会話")
        // 送り直し: 同じ鍵の1通を2つにしない
        box.put(sending("k-1"), on: place)
        XCTAssertEqual(box.items(on: place).map(\.phase), [.sending])
    }

    /// 届いた・消した・読んだ会話に入っていた通は忘れる。無い通の失敗で生き返らない
    func testForgetsSettledMessages() {
        let box = DMOutbox()
        box.put(sending("k-1"), on: place)
        box.put(sending("k-2"), on: place)
        box.delivered("k-1", on: place, message: message("k-1"))
        XCTAssertEqual(box.items(on: place).map(\.clientId), ["k-2"])
        box.remove(["k-2"], on: place)
        box.failed("k-2", on: place, reason: "x")
        XCTAssertEqual(box.items(on: place), [], "読み直しで届いていた1通を、送れなかったとして戻した")
        box.put(sending("k-3"), on: place)
        box.removeAll(on: place)
        XCTAssertEqual(box.items(on: place), [])
    }

    /// 画面を離れたあとに片づいた通が、開き直した画面に届く（ほかの会話の分は届かない）
    func testReopenedScreenHearsWhatSettledLater() async {
        let box = DMOutbox()
        box.put(sending("k-1"), on: place)
        box.put(sending("k-2"), on: place)
        box.put(sending("k-9"), on: .dm("a_c"))
        // 開き直した画面
        let settlements = box.settlements(on: place)
        var log = DMThreadLog()
        log.adopt(box.items(on: place))
        XCTAssertTrue(log.isSending)
        // 前の画面から送った分が、あとで片づく
        box.delivered("k-9", on: .dm("a_c"), message: message("k-9"))
        box.delivered("k-1", on: place, message: message("k-1"))
        box.failed("k-2", on: place, reason: "圏外です")
        var iterator = settlements.makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first, DMOutbox.Settled(clientId: "k-1", outcome: .delivered(message("k-1"))))
        log.succeed("k-1", with: message("k-1"))
        let second = await iterator.next()
        XCTAssertEqual(second, DMOutbox.Settled(clientId: "k-2", outcome: .failed))
        log.adopt(box.items(on: place))
        XCTAssertEqual(log.messages.map(\.id), ["k-1"])
        XCTAssertEqual(log.outgoing.map(\.phase), [.failed("圏外です")])
        XCTAssertFalse(log.isSending, "片づいたのに次を送れない")
    }

    /// 会話を読んだら入っていた通（答えだけ落ちた）は、送れなかったとして並べない
    func testAdoptSkipsMessagesAlreadyDelivered() {
        var log = DMThreadLog(messages: [message("k-1")])
        var failed = sending("k-2")
        failed.phase = .failed("x")
        log.adopt([sending("k-1"), failed])
        XCTAssertEqual(log.outgoing.map(\.clientId), ["k-2"])
    }

    /// 会話を見ていない間に断られた1通は、訳を付けて残す。会話ごと見られないときは今までどおり
    func testRefusalWhileAwayStaysWithItsReason() {
        for refusal in [DMSendRules.Refusal.toField, .attached, .photoDraft, .retry] {
            XCTAssertEqual(DMSendRules.shown(refusal, isShowing: true), refusal)
            XCTAssertEqual(DMSendRules.shown(refusal, isShowing: false), .retry, "見ていない間に跡なく外している")
        }
        XCTAssertEqual(DMSendRules.shown(.unavailable, isShowing: false), .unavailable)
    }

    // MARK: - 読んでいる位置（2026-12-21）

    /// 離れて読んでいる間は動かさない。下の近くにいるときと、自分が送ったときだけ下へ送る
    func testFollowsTheBottomOnlyWhenNearOrSending() {
        XCTAssertTrue(DMBottomScroll.follows(isNear: true, sending: false))
        XCTAssertTrue(DMBottomScroll.follows(isNear: false, sending: true), "自分が送ったのに見えない")
        XCTAssertFalse(DMBottomScroll.follows(isNear: false, sending: false), "読んでいる途中で下へ飛ぶ")
    }

    /// 動かしたときだけ決め直す。届いた1通で伸びた・キーボードで縮んだだけでは、下にいた人を「離れた」にしない
    func testNearIsDecidedOnlyByMoving() {
        let follow = DMBottomFollow()
        XCTAssertTrue(follow.isNear, "開いた直後は下から")
        follow.moved(to: DMScrollPoint(top: 0, gap: 2000))
        XCTAssertTrue(follow.isNear, "下へ送る前の最初の値で「離れた」にした")
        follow.moved(to: DMScrollPoint(top: 2000, gap: 0))
        follow.moved(to: DMScrollPoint(top: 2000, gap: 300))
        XCTAssertTrue(follow.isNear, "中身が伸びただけで「離れた」にした")
        follow.moved(to: DMScrollPoint(top: 1500, gap: 800))
        XCTAssertFalse(follow.isNear)
        follow.moved(to: DMScrollPoint(top: 1500, gap: 500))
        XCTAssertFalse(follow.isNear)
        follow.moved(to: DMScrollPoint(top: 2250, gap: 50))
        XCTAssertTrue(follow.isNear, "下へ戻ったのに気づかない")
    }

    /// 通知から書いた返信が送れなかった: 会話に「もう一度送る」で残り、鍵は送ったときと同じ（答えだけ落ちていても二重に届かない）
    @MainActor
    func testUnsentNotificationReplyStaysWithTheSameKey() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let api = APIClient(baseURL: try XCTUnwrap(URL(string: "https://api.example.test")),
                            tokenProvider: StubTokenProvider(token: "t"), session: URLSession(configuration: config))
        let box = DMOutbox()
        StubProtocol.reset()
        StubProtocol.respond(status: 500, body: "{}")
        let sent = await NotificationActionPerformer.perform(.replyDM(conversationId: "a_b", text: "今から行く"),
                                                             api: api, outbox: box, currentUserId: { nil })
        XCTAssertFalse(sent)
        let left = try XCTUnwrap(box.items(on: place).first)
        XCTAssertEqual(left.text, "今から行く")
        guard case .failed = left.phase else { return XCTFail("送れなかったのに送っている途中のまま") }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(StubProtocol.lastBody)) as? [String: Any])
        XCTAssertEqual(body["id"] as? String, left.clientId, "鍵が替わると、送り直しで二重に届く")

        // ほかの知らせのボタンは、会話に何も残さない
        _ = await NotificationActionPerformer.perform(.followBack(userId: "u1"), api: api, outbox: box)
        XCTAssertEqual(box.items(on: place).count, 1)
    }

    /// 通知から返信できたら、同じ会話の知らせを消し、お知らせとメッセージの未読でアイコンの数字を置く（2026-12-25）。
    /// 片方でも読めなければ数字に触らない
    @MainActor
    func testNotificationReplySettlesTheBadge() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let api = APIClient(baseURL: try XCTUnwrap(URL(string: "https://api.example.test")),
                            tokenProvider: StubTokenProvider(token: "t"), session: URLSession(configuration: config),
                            retryPause: { _ in })
        defer { StubProtocol.reset() }
        let inbox = #"{"items":[{"id":"a_b","peerId":"b","name":"b","t":"2026-12-25T00:00:00.000Z","excerpt":"x","unread":0,"state":"inbox"},{"id":"a_c","peerId":"c","name":"c","t":"2026-12-25T00:00:00.000Z","excerpt":"x","unread":2,"state":"inbox"}],"unread":1,"requestCount":0}"#
        var cleared: [String] = []
        var badges: [Int] = []
        let reply = NotificationActions.Step.replyDM(conversationId: "a_b", text: "今から行く")

        StubProtocol.reset()
        StubProtocol.respond(path: "/dm", status: 200, body: inbox)
        StubProtocol.respond(path: "/user/notifications", status: 200, body: #"{"items":[],"unread":5,"unreadExcludingDm":3}"#)
        await NotificationActionPerformer.settleAfterReply(reply, api: api, clearDelivered: { cleared.append($0) },
                                                           placeBadge: { badges.append($0) })
        XCTAssertEqual(cleared, ["a_b"], "同じ会話の届いた知らせが残る")
        XCTAssertEqual(badges, [4], "お知らせの未読 3 とメッセージの未読の会話 1 になっていない")

        // お知らせが読めなかった回: 少ない数を置かない
        StubProtocol.reset()
        StubProtocol.respond(path: "/dm", status: 200, body: inbox)
        StubProtocol.respond(path: "/user/notifications", status: 500, body: "{}")
        await NotificationActionPerformer.settleAfterReply(reply, api: api, clearDelivered: { cleared.append($0) },
                                                           placeBadge: { badges.append($0) })
        XCTAssertEqual(badges, [4], "読めなかったのに数字を置いた")

        // ほかのボタンでは何もしない
        await NotificationActionPerformer.settleAfterReply(.followBack(userId: "u1"), api: api,
                                                           clearDelivered: { cleared.append($0) }, placeBadge: { badges.append($0) })
        XCTAssertEqual(cleared, ["a_b", "a_b"])
        XCTAssertEqual(badges, [4])
    }
}
