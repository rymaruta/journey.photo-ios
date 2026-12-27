import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// お知らせの一覧は、写真の一覧と自分の写真を待たずに出す（1.6.29・2026-12-27）。
/// 写真が届く前に押した行は、届くのを待ってから開く。「消えた」と間違って言わない
@MainActor
final class NotificationsFirstTests: XCTestCase {

    private var session: URLSession!
    /// 止めた口が自分で開くまでの見張り（どの試験も必ず終わる）
    private var watchdogs: [Task<Void, Never>] = []

    private func gate() -> Gate {
        let gate = Gate()
        watchdogs.append(gate.opensByItself())
        return gate
    }

    override func setUp() async throws {
        try await super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: #"[{"id":"pub","src":"https://x/pub.jpg","userId":"me"}]"#)
        StubProtocol.respond(path: "/user/notifications", status: 200, body: Self.page)
        StubProtocol.respond(path: "/user/following", status: 200, body: #"{"following":[]}"#)
    }

    override func tearDown() async throws {
        watchdogs.forEach { $0.cancel() }
        watchdogs = []
        StubProtocol.reset()
        AppConfig.testOverrides = nil
        try await super.tearDown()
    }

    /// 自分の下書き、公開の写真、消えた写真へのいいね
    private static let page = """
    {"items":[{"type":"like","byId":"a","photoId":"draft","t":"2026-12-27T10:00:00.000Z"},
              {"type":"comment","byId":"a","photoId":"pub","t":"2026-12-27T09:00:00.000Z"},
              {"type":"like","byId":"a","photoId":"gone","t":"2026-12-27T08:00:00.000Z"}],"unread":0}
    """
    private static let mine = #"[{"id":"draft","src":"https://x/draft.jpg","userId":"me"},{"id":"pub","src":"https://x/pub.jpg","userId":"me"}]"#

    /// `mine`: 自分の写真の口、`feed`: 公開の一覧の口を、合図まで止める
    private func environment(mine: Gate? = nil, feed: Gate? = nil) -> AppEnvironment {
        let gates = PathGates(mine.map { ["/user/photos": $0] } ?? [:])
        return AppEnvironment(
            tokenProvider: StubTokenProvider(token: "t"),
            gallery: PublicGalleryService(url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                          session: session,
                                          snapshot: PhotoSnapshotStore(fileName: UUID().uuidString),
                                          beforeStaticRequest: { await feed?.wait() }),
            api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                           tokenProvider: StubTokenProvider(token: "t"), session: session, retryPause: { _ in },
                           beforeRequest: { await gates.wait(for: $0) }))
    }

    private func until(_ what: String, line: UInt = #line, _ done: () -> Bool) async {
        for _ in 0..<600 where !done() { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(done(), what, line: line)
    }

    private func row(_ id: String, in model: NotificationsViewModel) throws -> AppNotification {
        try XCTUnwrap(model.rows.first { $0.photoId == id }, "\(id) の行が無い")
    }

    /// 🔴 自分の写真と公開の一覧が返らなくても、お知らせは出る
    func testRowsAppearWhilePhotosAreStillLoading() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let mine = gate(), feed = gate()
        let env = environment(mine: mine, feed: feed)
        let model = NotificationsViewModel()
        let loading = Task { await model.load(environment: env, viewerId: "me") }
        await until("写真を待っていて、お知らせが出ない") { model.rows.count == 3 && !model.isLoading }
        // 写真が届く前: いいねの行は押せる（押したら待って開く）
        XCTAssertEqual(model.route(for: try row("draft", in: model)), .findPhoto(photoId: "draft", commentId: nil))
        XCTAssertEqual(model.route(for: try row("gone", in: model)), .findPhoto(photoId: "gone", commentId: nil))
        await mine.open()
        await feed.open()
        _ = await loading.value
        // 届いたら、写真へ直に。どちらにも無い写真も押せる（押すと「見られなくなった」と言う・2026-12-28）
        await until("写真が届かない") { model.feedState == .loaded && model.mineState == .loaded }
        guard case .photo(let draft, false)? = model.route(for: try row("draft", in: model)) else { return XCTFail("下書きを直に開けない") }
        XCTAssertEqual(draft.id, "draft")
        guard case .photo(_, true)? = model.route(for: try row("pub", in: model)) else { return XCTFail("公開の写真を直に開けない") }
        XCTAssertEqual(model.route(for: try row("gone", in: model)), .findPhoto(photoId: "gone", commentId: nil))
        let gone = await model.findPhoto("gone", commentId: nil, environment: env)
        XCTAssertEqual(gone, .gone)
    }

    /// 公開の一覧だけが遅い間、公開の写真を「公開でない」として開かない（写真の頁から共有の口が消える）
    func testPublicPhotoWaitsForTheFeed() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let feed = gate()
        let env = environment(feed: feed)
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        await until("自分の写真が届かない") { model.mineState == .loaded }
        XCTAssertEqual(model.route(for: try row("pub", in: model)), .findPhoto(photoId: "pub", commentId: nil))
        let finding = Task { await model.findPhoto("pub", commentId: nil, environment: env) }
        await until("読んでいる印が出ない") { model.findingPhotoId == "pub" }
        await feed.open()
        guard case .found(.photo(_, true))? = await finding.value else { return XCTFail("公開の写真として開いていない") }
    }

    /// 🔴 写真が届く前に自分の下書きの行を押しても「消えた」と言わない。届いたら開く。
    /// 待っている間に行き先が写真に変わっても、押した行の印は残る（もう一度押して2回積まない）
    func testTappingADraftBeforeItArrivesWaits() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let mine = gate()
        let env = environment(mine: mine)
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        let finding = Task { await model.findPhoto("draft", commentId: nil, environment: env) }
        await until("読んでいる印が出ない") { model.findingPhotoId == "draft" }
        let held = try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"draft","src":"https://x/draft.jpg"}"#.utf8))
        XCTAssertTrue(model.isFinding(.photo(held, fromPublicFeed: false)), "行き先が写真に変わると印が消える")
        await mine.open()
        guard case .found(.photo(let photo, false))? = await finding.value else { return XCTFail("届いた下書きを開いていない") }
        XCTAssertEqual(photo.id, "draft")
        XCTAssertNil(model.findingPhotoId)
    }

    /// 🔴 自分の写真を読めなかった回は「消えた」ではなく「読めなかった」。もう一度押すと読み直して開く
    func testUnreadableOwnPhotosAreNotCalledGone() async throws {
        StubProtocol.respond(path: "/user/photos", status: 500, body: #"{"error":"x"}"#)
        let env = environment()
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        await until("読めなかったことにならない") { model.mineState == .failed }
        XCTAssertEqual(model.route(for: try row("draft", in: model)), .findPhoto(photoId: "draft", commentId: nil),
                       "読めなかっただけの行が押せない")
        let failed = await model.findPhoto("draft", commentId: nil, environment: env)
        XCTAssertEqual(failed, .failed, "読めなかっただけの写真を「削除された」と言っている")

        StubProtocol.reset()
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        guard case .found? = await model.findPhoto("draft", commentId: nil, environment: env) else { return XCTFail("もう一度で開かない") }
        // 両方を読めて、どちらにも無いときだけ「消えた」
        let gone = await model.findPhoto("gone", commentId: nil, environment: env)
        XCTAssertEqual(gone, .gone)
    }

    /// 読み直しに失敗しても、前に読めた写真は開ける
    func testFailedReloadKeepsThePhotosAtHand() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let env = environment()
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        await until("写真が届かない") { model.feedState == .loaded && model.mineState == .loaded }
        StubProtocol.reset()
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        _ = await model.load(environment: env, viewerId: "me", refreshing: true)
        await until("読めなかったことにならない") { model.mineState == .failed }
        guard case .photo? = model.route(for: try row("draft", in: model)) else { return XCTFail("前に読めた写真が開けない") }
    }

    /// 🔴 人が替わったら、前の人の写真を入れない。待っていた引き当ても捨てる（知らせも出さない）
    func testAnswersForThePreviousPersonAreDropped() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let mine = gate()
        let env = environment(mine: mine)
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        let like = try row("draft", in: model)
        let finding = Task { await model.findPhoto("draft", commentId: nil, environment: env) }
        await until("読んでいる印が出ない") { model.findingPhotoId == "draft" }
        model.forget()
        XCTAssertNil(model.findingPhotoId)
        let dropped = await finding.value
        XCTAssertNil(dropped, "前の人の写真の答えを返した")
        await mine.open()
        await until("自分の写真の口を叩いていない") { StubProtocol.requests.contains("GET /user/photos") }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(model.route(for: like), .findPhoto(photoId: "draft", commentId: nil), "前の人の写真が残っている")
        XCTAssertEqual(model.mineState, .idle)
    }

    /// 🔴 画面を離れた（やめた）だけでも、遅れて届いた写真を開かない
    func testCancelledFindingReturnsNothing() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let mine = gate()
        let env = environment(mine: mine)
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        let finding = Task { await model.findPhoto("draft", commentId: nil, environment: env) }
        await until("読んでいる印が出ない") { model.findingPhotoId == "draft" }
        model.cancelFinding()
        // 写真の口がまだ返らなくても、すぐ終わる
        var ended = false
        let ending = Task { let late = await finding.value; ended = true; return late }
        await until("離れたあとも待ち続ける") { ended }
        await mine.open()
        let late = await ending.value
        XCTAssertNil(late, "離れたあとに写真を開いた")
    }

    /// 🔴 別の行き先を開いた・画面を離れたら、遅れて引き当てた写真を積まない。次の引き当ては始められる
    func testLeavingDropsTheLateAnswer() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let mine = gate()
        let env = environment(mine: mine)
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        let first = Task { await model.findPhoto("draft", commentId: nil, environment: env) }
        await until("読んでいる印が出ない") { model.findingPhotoId == "draft" }
        model.cancelFinding()
        XCTAssertNil(model.findingPhotoId)
        let second = Task { await model.findPhoto("gone", commentId: nil, environment: env) }
        await until("やめたあとに次を始められない") { model.findingPhotoId == "gone" }
        await mine.open()
        let late = await first.value
        XCTAssertNil(late, "やめた引き当ての答えを返した")
        let answer = await second.value
        XCTAssertEqual(answer, .gone)
        XCTAssertNil(model.findingPhotoId)
    }

    /// 🔴 写真を待っている間に別の行（プッシュ通知も同じ道）を押したら、新しい方へ替える。先に押した写真は開かない
    func testTappingAnotherRowSwitchesToIt() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let mine = gate(), feed = gate()
        let env = environment(mine: mine, feed: feed)
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        let first = Task { await model.findPhoto("draft", commentId: nil, environment: env) }
        await until("読んでいる印が出ない") { model.findingPhotoId == "draft" }
        let second = Task { await model.findPhoto("pub", commentId: nil, environment: env) }
        await until("あとから押した方へ替わらない") { model.findingPhotoId == "pub" }
        // 同じ写真の二度押しは受けない（引き当て中の方は続ける）
        let again = await model.findPhoto("pub", commentId: nil, environment: env)
        XCTAssertNil(again)
        await feed.open()
        await mine.open()
        let old = await first.value
        XCTAssertNil(old, "先に押した写真が開く")
        guard case .found(.photo(let photo, true))? = await second.value else { return XCTFail("あとから押した写真が開かない") }
        XCTAssertEqual(photo.id, "pub")
    }

    /// 🔴 お知らせが先、写真が後に届いても「コメントに続けて返す」の入口が出る
    func testCommentAnswersEntranceAppearsAfterPhotosArrive() async throws {
        StubProtocol.reset()
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        StubProtocol.respond(path: "/user/following", status: 200, body: #"{"following":[]}"#)
        StubProtocol.respond(path: "/user/notifications", status: 200, body: """
        {"items":[{"type":"comment","byId":"a","photoId":"draft","commentId":"c1","t":"2026-12-27T10:00:00.000Z"},
                  {"type":"comment","byId":"b","photoId":"draft","commentId":"c2","t":"2026-12-27T09:00:00.000Z"}],"unread":0}
        """)
        StubProtocol.respond(path: "/user/comments/draft", status: 200, body: """
        {"items":[{"id":"c1","uid":"a","name":"A","text":"すてき","t":"2026-12-27T10:00:00.000Z"},
                     {"id":"c2","uid":"b","name":"B","text":"どこですか","t":"2026-12-27T09:00:00.000Z"}],"count":2}
        """)
        let suite = "NotificationsFirstTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let mine = gate()
        let env = environment(mine: mine)
        let model = NotificationsViewModel(), answers = CommentAnswersModel(defaults: defaults)
        func trigger() -> CommentAnswersTrigger { CommentAnswersTrigger(model, me: "me", blocked: [], gone: []) }
        func refresh() async {
            await answers.refresh(rows: model.rows, me: "me", blocked: [], gone: [], social: env.social,
                                  source: { model.commentSource($0) })
        }
        _ = await model.load(environment: env, viewerId: "me")
        await until("公開の一覧が届かない") { model.feedState == .loaded }
        let before = trigger()
        await refresh()
        XCTAssertEqual(answers.entrance, .hidden, "前提: 写真が届く前は、どの写真のコメントか分からない")
        await mine.open()
        await until("自分の写真が届かない") { model.mineState == .loaded }
        // 画面は、きっかけが変わった時だけ決め直す
        XCTAssertNotEqual(trigger(), before, "写真が届いても入口を決め直さない")
        if trigger() != before { await refresh() }
        XCTAssertEqual(answers.entrance, .ready(count: 2))
    }

    /// 🔴 プッシュ通知の読み込み中に人が行を押したら、あとから通知の行き先を開かない。
    /// 人の替わりや画面を離れただけ（引き当てをやめただけ）では、通知の行き先を捨てない
    func testARowTappedDuringAPushLoadWins() async {
        let model = NotificationsViewModel()
        let push = model.beginPush(hasTarget: true)
        model.cancelFinding()
        XCTAssertTrue(model.isLatest(push), "何も開いていないのに、押した通知を捨てた")
        model.noteOpened()   // 人が行を押した
        XCTAssertFalse(model.isLatest(push), "あとから押した行を、通知の行き先で置き換える")
        XCTAssertTrue(model.isLatest(model.beginPush(hasTarget: true)), "次に押した通知が開かない")
    }

    /// 🔴 行の写真を待つ間にプッシュ通知を押したら、読んでいる間に見つかっても先の行は開かない。
    /// 同じ写真の別のコメントの通知でも、通知の方を引き当てられる。行き先の無い読み込みでは行の引き当てを続ける
    func testAPushStopsTheRowWaitingForItsPhoto() async throws {
        StubProtocol.respond(path: "/user/photos", status: 200, body: Self.mine)
        let mine = gate()
        let env = environment(mine: mine)
        let model = NotificationsViewModel()
        _ = await model.load(environment: env, viewerId: "me")
        let row = Task { await model.findPhoto("draft", commentId: nil, environment: env) }
        await until("読んでいる印が出ない") { model.findingPhotoId == "draft" }
        _ = model.beginPush(hasTarget: false)
        XCTAssertEqual(model.findingPhotoId, "draft", "行き先の無い読み込みで、押した行をやめた")
        _ = model.beginPush(hasTarget: true)
        let push = Task { await model.findPhoto("draft", commentId: "c2", environment: env) }
        await until("通知の写真を引き当てない") { model.findingPhotoId == "draft" }
        await mine.open()
        let first = await row.value
        XCTAssertNil(first, "先に押した行の写真が開く")
        guard case .found(.comment(_, false, "c2"))? = await push.value else { return XCTFail("押した通知のコメントが開かない") }
    }
}
