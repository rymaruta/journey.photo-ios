import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// お知らせの「コメントに続けて返す」（2026-12-22）: 何を出すか（`CommentAnswers`）、順番（`CommentAnswerQueue`）、
/// 入口の読み込み（`CommentAnswersModel`）、送る流れ（`CommentAnswerSession`）
@MainActor
final class CommentAnswersTests: XCTestCase {

    private var session: URLSession!
    private var defaults: UserDefaults!
    /// 送る口は `UserDefaults.standard` にも覚えるので、試験ごとに別の人にする
    private var me = ""

    override func setUp() async throws {
        try await super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
        TypingDrafts.session.value = TypingDrafts()
        defaults = UserDefaults(suiteName: "CommentAnswersTests.\(UUID().uuidString)")
        me = "me-\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        SettledComments.removeData(for: me)
        StubProtocol.reset()
        TypingDrafts.session.value = TypingDrafts()
        try await super.tearDown()
    }

    // MARK: 道具

    private func social() -> SocialService {
        SocialService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                     tokenProvider: StubTokenProvider(token: "t"), session: session, retryPause: { _ in }))
    }

    private func photo(_ id: String, owner: String? = nil, published: Bool = true) throws -> Photo {
        let json: [String: Any] = ["id": id, "src": "https://x.test/\(id).jpg", "userId": owner ?? me, "published": published]
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func source(_ id: String, owner: String? = nil, published: Bool = true) throws -> CommentAnswers.Source {
        CommentAnswers.Source(photo: try photo(id, owner: owner, published: published), fromPublicFeed: true)
    }

    private func row(_ commentId: String?, photo: String = "p1", by: String = "a", type: String = "comment") throws -> AppNotification {
        var json: [String: Any] = ["type": type, "photoId": photo, "byId": by, "byName": by, "t": "2026-12-22T00:00:00Z"]
        if let commentId { json["commentId"] = commentId }
        return try JSONDecoder.api.decode(AppNotification.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func comment(_ id: String, uid: String = "a", text: String = "すてき", replyTo: String? = nil,
                         deleted: Bool? = nil) -> PhotoComment {
        PhotoComment(id: id, uid: uid, name: uid, text: text, t: nil, deleted: deleted,
                     replyTo: replyTo.map { .init(id: $0, uid: "x", name: "x", deleted: nil) })
    }

    private func item(_ id: String, uid: String = "a", photo: String = "p1") throws -> CommentAnswers.Item {
        CommentAnswers.Item(comment: comment(id, uid: uid), source: try source(photo))
    }

    /// コメントの一覧の答え
    private func page(_ comments: [PhotoComment]) throws -> String {
        let items = comments.map { c -> [String: Any] in
            var row: [String: Any] = ["id": c.id, "uid": c.uid, "name": c.name, "text": c.text]
            if let target = c.replyTo { row["replyTo"] = ["id": target.id, "uid": target.uid, "name": target.name] }
            return row
        }
        let data = try JSONSerialization.data(withJSONObject: ["items": items, "count": items.count])
        return String(decoding: data, as: UTF8.self)
    }

    private func posted(_ id: String, text: String, replyTo: String) -> String {
        #"{"comment":{"id":"\#(id)","uid":"\#(me)","name":"me","text":"\#(text)","replyTo":{"id":"\#(replyTo)","uid":"a","name":"a"}}}"#
    }

    private func count(_ prefix: String) -> Int { StubProtocol.requests.filter { $0.hasPrefix(prefix) }.count }

    // MARK: - 何を出すか

    func testCandidatesAreOnlyOpenCommentsOnMyPhotos() async throws {
        let sources = ["p1": try source("p1"), "p2": try source("p2"), "theirs": try source("theirs", owner: "z"),
                       "draft": try source("draft", published: false), "gone": try source("gone")]
        let rows = [try row("c1"), try row("c1"), try row("c2", photo: "p2", by: "b"),
                    try row(nil), try row("mine", by: me), try row("blocked", by: "bad"), try row("done"),
                    try row("c3", photo: "theirs"), try row("c4", photo: "draft"), try row("c5", photo: "gone"),
                    try row("c6", photo: "unknown"), try row("c7", type: "commentreply"), try row("c8", type: "like")]
        func ids(_ me: String?) -> [String] {
            CommentAnswers.candidates(rows: rows, me: me, blocked: ["bad"], gone: ["gone"], settled: ["done"],
                                      source: { sources[$0.photoId ?? ""] }).map(\.commentId)
        }
        XCTAssertEqual(ids(me), ["c1", "c2"], "新しい順のまま、返せるコメントだけを1つずつ")
        XCTAssertEqual(ids(nil), [], "ログインしていない")
    }

    func testEvaluateDropsAnsweredDeletedAndBlocked() async throws {
        let list = [comment("reply", uid: me, replyTo: "answered"), comment("answered"), comment("open"),
                    comment("blocked", uid: "bad"), comment("left", uid: "gone", deleted: true),
                    comment("toOthers", replyTo: "open"), comment("other", uid: "b", replyTo: "open")]
        let candidates = ["answered", "open", "blocked", "left", "toOthers", "deleted"].map { id in
            CommentAnswers.Candidate(commentId: id, source: try! source("p1"))
        }
        let result = CommentAnswers.evaluate(candidates, readings: ["p1": .comments(list)], me: me, blocked: ["bad"])
        XCTAssertEqual(result.items.map(\.id), ["open"], "ほかの人が返していても、自分がまだなら出す")
        XCTAssertEqual(Set(result.settled), ["answered", "toOthers"], "ブロックは覚えない（戻ることがある）")
        XCTAssertEqual(result.missing, ["left", "deleted"], "消されたコメントを覚えず、開くたびに読みに行く")
        XCTAssertEqual(CommentAnswers.evaluate(candidates, readings: ["p1": .comments(list, isWhole: false)], me: me,
                                               blocked: ["bad"]).missing, ["left"], "続きのある一覧で、消えたと決めた")
        XCTAssertTrue(result.isExact)
        // 見られなくなった写真は確かに 0 件、読めなかった写真は分からない
        let gone = CommentAnswers.evaluate(candidates, readings: ["p1": .gone], me: me, blocked: [])
        XCTAssertTrue(gone.items.isEmpty && gone.isExact)
        for readings in [["p1": CommentAnswers.Reading.failed], [:]] {
            XCTAssertFalse(CommentAnswers.evaluate(candidates, readings: readings, me: me, blocked: []).isExact)
        }
    }

    // MARK: - 順番

    func testQueueSkipsThePersonAndGoesBack() async throws {
        var queue = CommentAnswerQueue([try item("a1"), try item("b1", uid: "b"), try item("a2"), try item("c1", uid: "c")])
        XCTAssertEqual(queue.position, 1)
        XCTAssertFalse(queue.canUndoSkip)
        XCTAssertEqual(queue.skipCurrentPerson(), ["a1", "a2"], "同じ人がすぐ次に出てくる")
        XCTAssertEqual(queue.currentId, "b1")
        queue.answer("b1")
        XCTAssertEqual(queue.currentId, "c1", "飛ばした人のコメントに止まった")
        XCTAssertEqual(queue.position, 4)
        queue.answer("c1")
        XCTAssertNil(queue.current)
        XCTAssertNil(queue.position)
        XCTAssertEqual(queue.undoSkip(), ["a1", "a2"])
        XCTAssertEqual(queue.currentId, "a1")
        XCTAssertEqual(queue.pending.map(\.id), ["a1", "a2"])
        queue.answer("a1")
        XCTAssertEqual(queue.currentId, "a2")
        XCTAssertEqual(queue.undoSkip(), [], "戻る所が無いのに動いた")
        XCTAssertEqual(queue.currentId, "a2")
    }

    func testQueueRemovesCommentsThatAreGone() async throws {
        var queue = CommentAnswerQueue([try item("a1"), try item("b1", uid: "b"), try item("c1", uid: "c")])
        _ = queue.skipCurrentPerson()
        queue.remove(["a1", "b1"])
        XCTAssertEqual(queue.currentId, "c1")
        XCTAssertEqual(queue.position, 1)
        XCTAssertFalse(queue.canUndoSkip, "消えたコメントへ戻れる")
        queue.remove(["c1"])
        XCTAssertNil(queue.current)
    }

    // MARK: - 覚え

    func testSettledCommentsAreKeptPerPersonAndCapped() async {
        SettledComments.add(["c1", "c2"], for: "a", defaults: defaults)
        SettledComments.add(["c2", "c3"], for: "a", defaults: defaults)
        SettledComments.add(["x"], for: nil, defaults: defaults)
        XCTAssertEqual(SettledComments.ids(for: "a", defaults: defaults), ["c1", "c2", "c3"])
        XCTAssertEqual(SettledComments.ids(for: "b", defaults: defaults), [])
        SettledComments.remove(["c1"], for: "a", defaults: defaults)
        XCTAssertEqual(SettledComments.ids(for: "a", defaults: defaults), ["c2", "c3"])
        SettledComments.add((0..<SettledComments.limit).map { "n\($0)" }, for: "a", defaults: defaults)
        let kept = SettledComments.ids(for: "a", defaults: defaults)
        XCTAssertEqual(kept.count, SettledComments.limit)
        XCTAssertFalse(kept.contains("c3"), "古い印が残り続ける")
        AccountLocalData.remove(userId: "a", username: nil, defaults: defaults)
        XCTAssertEqual(SettledComments.ids(for: "a", defaults: defaults), [], "退会したのに残っている")
    }

    // MARK: - 入口

    private func refresh(_ model: CommentAnswersModel, _ rows: [AppNotification], now: Date = Date()) async throws {
        let sources = Dictionary(uniqueKeysWithValues: try Set(rows.compactMap(\.photoId)).map { ($0, try source($0)) })
        await model.refresh(rows: rows, me: me, blocked: [], gone: [], social: social(), now: now,
                            source: { sources[$0.photoId ?? ""] })
    }

    func testEntranceShowsTheCountOnlyWhenEverythingWasRead() async throws {
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: try page([comment("c1"), comment("c2", uid: "b")]))
        StubProtocol.respond(path: "/user/comments/p2", status: 404, body: #"{"error":"写真が見つかりません"}"#)
        let model = CommentAnswersModel(defaults: defaults)
        try await refresh(model, [try row("c1"), try row("c2", by: "b"), try row("c3", photo: "p2")])
        XCTAssertEqual(model.entrance, .ready(count: 2), "見られなくなった写真は数えない")

        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: try page([comment("c1"), comment("c2", uid: "b")]))
        StubProtocol.respond(path: "/user/comments/p3", status: 500, body: "{}")
        let partial = CommentAnswersModel(defaults: defaults)
        try await refresh(partial, [try row("c1"), try row("c2", by: "b"), try row("c4", photo: "p3")])
        XCTAssertEqual(partial.entrance, .ready(count: nil), "読めない写真があるのに件数を書いた")
    }

    func testEntranceStaysHiddenWithoutTwoOpenComments() async throws {
        let model = CommentAnswersModel(defaults: defaults)
        try await refresh(model, [try row("c1")])
        XCTAssertEqual(model.entrance, .hidden)
        XCTAssertEqual(StubProtocol.requestCount, 0, "1件しか無いのに読みに行った")

        // 1件は返してあった → 出さない。返したことを覚え、次は読みに行かない
        StubProtocol.respond(path: "/user/comments/p1", status: 200,
                             body: try page([comment("r", uid: me, replyTo: "c1"), comment("c2", uid: "b"), comment("c1")]))
        try await refresh(model, [try row("c1"), try row("c2", by: "b")])
        XCTAssertEqual(model.entrance, .hidden)
        XCTAssertEqual(SettledComments.ids(for: me, defaults: defaults), ["c1"])
        StubProtocol.clearRequests()
        try await refresh(CommentAnswersModel(defaults: defaults), [try row("c1"), try row("c2", by: "b")])
        XCTAssertEqual(StubProtocol.requestCount, 0)
    }

    func testEntranceReadsAtMostTenPhotosAndReusesThem() async throws {
        let numbers = Array(10..<22)
        for n in numbers {
            StubProtocol.respond(path: "/user/comments/p\(n)", status: 200, body: try page([comment("c\(n)")]))
        }
        let rows = try numbers.map { try row("c\($0)", photo: "p\($0)") }
        let model = CommentAnswersModel(defaults: defaults)
        let start = Date()
        try await refresh(model, rows, now: start)
        XCTAssertEqual(Set(StubProtocol.requests), Set((10..<20).map { "GET /user/comments/p\($0)" }), "新しい方から10枚だけ")
        XCTAssertEqual(StubProtocol.requestCount, CommentAnswers.maxPhotos)
        XCTAssertEqual(model.entrance, .ready(count: nil), "読んでいない写真があるのに件数を書いた")
        // すぐ戻ってきても読み直さない。時間がたてば読み直す
        try await refresh(model, rows, now: start.addingTimeInterval(30))
        XCTAssertEqual(StubProtocol.requestCount, CommentAnswers.maxPhotos)
        try await refresh(model, rows, now: start.addingTimeInterval(CommentAnswersModel.freshSeconds + 1))
        XCTAssertEqual(StubProtocol.requestCount, CommentAnswers.maxPhotos * 2)
    }

    /// 閉じたら残りで決め直す（返し終えたら行が消える）
    func testClosingUpdatesTheEntrance() async throws {
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: try page([comment("c1"), comment("c2", uid: "b")]))
        let model = CommentAnswersModel(defaults: defaults)
        try await refresh(model, [try row("c1"), try row("c2", by: "b")])
        model.open(social: social())
        let opened = try XCTUnwrap(model.session)
        XCTAssertEqual(opened.queue.items.map(\.id), ["c1", "c2"])
        opened.skip()
        model.session = nil
        XCTAssertTrue(opened.isClosed)
        XCTAssertEqual(model.entrance, .hidden)
        XCTAssertEqual(SettledComments.ids(for: me, defaults: defaults), ["c1"], "飛ばしたコメントを覚えていない")
    }

    // MARK: - 送る

    private func makeSession(_ items: [CommentAnswers.Item]) -> CommentAnswerSession {
        CommentAnswerSession(items: items, me: me, blocked: [], social: social(), defaults: defaults)
    }

    func testSendRepliesToTheCommentAndGoesNext() async throws {
        StubProtocol.respond(path: "/photos/p1/comments", status: 200, body: posted("r1", text: "16時半です", replyTo: "c1"))
        let flow = makeSession([try item("c1"), try item("c2", uid: "b")])
        // 空のままでは送らない
        let empty = await flow.send()
        XCTAssertNil(empty)
        XCTAssertEqual(StubProtocol.requestCount, 0)

        flow.composer?.draftComment = "16時半です"
        let failure = await flow.send()
        XCTAssertNil(failure)
        XCTAssertEqual(StubProtocol.requests, ["POST /photos/p1/comments"])
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(StubProtocol.lastBody)) as? [String: Any])
        XCTAssertEqual(body["replyTo"] as? String, "c1")
        XCTAssertEqual(body["text"] as? String, "16時半です")
        XCTAssertEqual(flow.queue.currentId, "c2")
        XCTAssertEqual(flow.sentCount, 1)
        XCTAssertEqual(flow.composer?.draftComment, "", "送った文が次の人の欄に残った")
        XCTAssertEqual(flow.composer?.replyingTo?.id, "c2")
        XCTAssertEqual(SettledComments.ids(for: me, defaults: defaults), ["c1"])
        XCTAssertTrue(SettledComments.ids(for: me).contains("c1"), "写真の画面から返した分も覚える口が動いていない")
    }

    func testFailedSendKeepsTheTextAndRetries() async throws {
        StubProtocol.respond(path: "/photos/p1/comments", status: 500, body: #"{"error":"x"}"#)
        let flow = makeSession([try item("c1")])
        flow.composer?.draftComment = "ありがとう"
        let failure = await flow.send()
        XCTAssertNotNil(failure)
        XCTAssertEqual(flow.queue.currentId, "c1", "送れていないのに次へ進んだ")
        XCTAssertEqual(flow.composer?.draftComment, "ありがとう", "書いた文を失った")
        XCTAssertNotNil(flow.composer?.commentPostError)
        XCTAssertEqual(SettledComments.ids(for: me, defaults: defaults), [])

        // もう一度: 届いていなかったことを確かめてから送る
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: try page([comment("c1")]))
        StubProtocol.respond(path: "/photos/p1/comments", status: 200, body: posted("r1", text: "ありがとう", replyTo: "c1"))
        let again = await flow.send()
        XCTAssertNil(again)
        XCTAssertEqual(count("POST"), 1)
        XCTAssertNil(flow.queue.current)
    }

    /// 写真の画面で返して戻ったら、読み直しの答えを待たずに外す（読めない回も、同じ人へもう一度返させない）
    func testReturningDropsAnsweredBeforeReading() async throws {
        let flow = makeSession([try item("c1"), try item("c2", uid: "b")])
        SettledComments.add(["c1"], for: me, defaults: defaults)
        StubProtocol.respond(status: 500, body: "{}")
        await flow.recheck()
        XCTAssertEqual(flow.queue.currentId, "c2")
    }

    /// 送り終えたコメントは、画面を閉じたあとでも入口へ知らせる
    func testAnsweredIsReported() async throws {
        StubProtocol.respond(path: "/photos/p1/comments", status: 200, body: posted("r1", text: "ありがとう", replyTo: "c1"))
        let flow = makeSession([try item("c1"), try item("c2", uid: "b")])
        var told: [String] = []
        flow.onAnswered = { told.append($0) }
        flow.isClosed = true
        flow.composer?.draftComment = "ありがとう"
        _ = await flow.send()
        XCTAssertEqual(told, ["c1"])
        XCTAssertFalse(flow.isAnswered, "次のコメントに、前の人へ返した印が残った")
    }

    /// 返事だけが届かなかった回: 返信はもう付いているので、同じ文を2件付けない
    func testRetryDoesNotPostTwiceWhenTheReplyAlreadyArrived() async throws {
        StubProtocol.respond(path: "/photos/p1/comments", status: 500, body: "{}")
        let flow = makeSession([try item("c1"), try item("c2", uid: "b")])
        flow.composer?.draftComment = "ありがとう"
        _ = await flow.send()
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200,
                             body: try page([comment("r1", uid: me, text: "ありがとう", replyTo: "c1"), comment("c1")]))
        let again = await flow.send()
        XCTAssertNil(again)
        XCTAssertEqual(count("POST"), 0, "同じ返信を2件付けた")
        XCTAssertEqual(flow.queue.currentId, "c2")
        XCTAssertEqual(flow.sentCount, 1)
        XCTAssertEqual(TypingDrafts.recalled(.commentReply(photoId: "p1", commentId: "c1")), "")
    }

    // MARK: - 書きかけ、飛ばす、写真の画面から戻る

    /// 同じ写真の2人へ: 前の人へ書きかけた文が次の人の欄に出ない。写真の画面の書きかけとも混ざらない
    func testDraftsAreKeptPerComment() async throws {
        TypingDrafts.remember("写真の画面で書きかけ", on: .comment("p1"))
        let flow = makeSession([try item("c1"), try item("c2", uid: "b")])
        XCTAssertEqual(flow.composer?.draftComment, "")
        flow.composer?.draftComment = "Aさんへ"
        flow.skip()
        XCTAssertEqual(flow.queue.currentId, "c2")
        XCTAssertEqual(flow.composer?.draftComment, "", "前の人への文が次の人の欄に出た")
        flow.undoSkip()
        XCTAssertEqual(flow.queue.currentId, "c1")
        XCTAssertEqual(flow.composer?.draftComment, "Aさんへ", "戻ったら書きかけが消えた")
        XCTAssertEqual(SettledComments.ids(for: me, defaults: defaults), [], "戻したのに飛ばしたまま")
        XCTAssertEqual(TypingDrafts.recalled(.comment("p1")), "写真の画面で書きかけ")
    }

    func testReturningFromThePhotoDropsWhatWasAnsweredOrDeleted() async throws {
        let flow = makeSession([try item("c1"), try item("c2", uid: "b"), try item("c3", uid: "c"),
                                try item("c4", uid: "d", photo: "p2")])
        // 読めなければそのまま
        StubProtocol.respond(status: 500, body: "{}")
        await flow.recheck()
        XCTAssertEqual(flow.queue.currentId, "c1")
        XCTAssertEqual(flow.queue.items.count, 4)
        // c1 は写真の画面で返した、c2 は消した
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200,
                             body: try page([comment("r", uid: me, replyTo: "c1"), comment("c3", uid: "c"), comment("c1")]))
        await flow.recheck()
        XCTAssertEqual(flow.queue.currentId, "c3")
        XCTAssertEqual(flow.queue.items.map(\.id), ["c1", "c3", "c4"])
        XCTAssertEqual(flow.composer?.replyingTo?.id, "c3")
        flow.drop(blocked: ["c"])
        XCTAssertEqual(flow.queue.currentId, "c4")
        XCTAssertEqual(flow.composer?.photoId, "p2")
    }

    // MARK: - 言葉と寸法

    func testWordingDoesNotPushOrInventNumbers() async {
        XCTAssertTrue(CommentAnswers.detail(count: 4).contains("4"))
        XCTAssertNil(CommentAnswers.detail(count: nil).rangeOfCharacter(from: .decimalDigits), "確かでない数を書いた")
        XCTAssertNotEqual(CommentAnswers.finished(sent: 0).title, CommentAnswers.finished(sent: 2).title)
    }

    /// キーボードが出て狭くなったら写真を縮め、コメントの文の場所を残す
    func testPhotoShrinksToKeepTheCommentVisible() async {
        XCTAssertEqual(CommentAnswers.photoHeight(available: 640, textReserve: 150), 250)
        XCTAssertEqual(CommentAnswers.photoHeight(available: 290, textReserve: 150), 140)
        XCTAssertEqual(CommentAnswers.photoHeight(available: 200, textReserve: 150), 96)
    }
}
