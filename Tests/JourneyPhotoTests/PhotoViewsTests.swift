import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 写真を見た人の数（2027-01-01 owner 承認）。送る側（1人1回、本人は送らない）と、持ち主だけが見る数
@MainActor
final class PhotoViewsTests: XCTestCase {

    private var defaults: UserDefaults!

    override func setUp() async throws {
        StubProtocol.reset()
        StubProtocol.respond(status: 204, body: "")
        defaults = UserDefaults(suiteName: UUID().uuidString)
    }

    override func tearDown() async throws {
        StubProtocol.reset()
    }

    private func social() -> SocialService {
        SocialService(api: APIClient(baseURL: URL(string: "https://user-api.example.test")!,
                                     tokenProvider: StubTokenProvider(token: "ID-TOKEN"),
                                     session: StubProtocol.session()))
    }

    private func recorder(wait: @escaping @Sendable (TimeInterval) async throws -> Void = { _ in }) -> PhotoViewRecorder {
        PhotoViewRecorder(social: social(), sent: SentPhotoViews(defaults: defaults), wait: wait)
    }

    private func photo(_ id: String, owner: String = "owner") throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"\#(id)","src":"https://example.test/a.jpg","userId":"\#(owner)"}"#.utf8))
    }

    // MARK: - 送る

    /// 同じ写真は1回だけ。開き直しても、アプリを開き直しても送らない。隣の写真は別に送る
    func testSendsOncePerPhoto() async throws {
        let first = recorder()
        try await first.watch(photo("p1"), viewerId: "me")
        try await first.watch(photo("p1"), viewerId: "me")
        try await recorder().watch(photo("p1"), viewerId: "me")
        XCTAssertEqual(StubProtocol.requests, ["POST /user/photos/p1/view"])
        try await first.watch(photo("p2"), viewerId: "me")
        XCTAssertEqual(StubProtocol.requests, ["POST /user/photos/p1/view", "POST /user/photos/p2/view"])
        XCTAssertNotNil(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"))
    }

    /// 詳細と大きく見る画面が同じ写真を同時に見ていても1回
    func testSendsOnceFromTwoScreens() async throws {
        let recorder = recorder()
        let shown = try photo("p1")
        async let detail: Void = recorder.watch(shown, viewerId: "me")
        async let viewer: Void = recorder.watch(shown, viewerId: "me")
        _ = await (detail, viewer)
        XCTAssertEqual(StubProtocol.requestCount, 1)
    }

    /// ログインしていない人も、認証なしの口へ1回だけ送る。だれかを示す物は付けない。ログインした人とは別に覚える
    func testSendsOnceWithoutIdentityWhenSignedOut() async throws {
        try await recorder().watch(photo("p1"), viewerId: nil)
        XCTAssertNil(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"))
        try await recorder().watch(photo("p1"), viewerId: nil)
        XCTAssertEqual(StubProtocol.requests, ["POST /photos/p1/view"])
        try await recorder().watch(photo("p1"), viewerId: "me")
        XCTAssertEqual(StubProtocol.requests, ["POST /photos/p1/view", "POST /user/photos/p1/view"])
    }

    /// 本人と、圏外では送らない
    func testDoesNotSendForOwnerOrOffline() async throws {
        let recorder = recorder()
        try await recorder.watch(photo("p1", owner: "me"), viewerId: "me")
        recorder.isOffline = { true }
        try await recorder.watch(photo("p1"), viewerId: "me")
        XCTAssertEqual(StubProtocol.requestCount, 0)
        recorder.isOffline = { false }
        try await recorder.watch(photo("p1"), viewerId: "me")
        XCTAssertEqual(StubProtocol.requestCount, 1, "電波が戻ってから開いても送らない")
    }

    /// 1秒たつ前に離れたら送らない（待つ秒数も確かめる）
    func testDoesNotSendWhenLeftWithinASecond() async throws {
        XCTAssertEqual(PhotoViews.watchSeconds, 1)
        let started = expectation(description: "待ち始めた")
        let recorder = recorder(wait: { seconds in
            XCTAssertEqual(seconds, 1)
            started.fulfill()
            try await Task.sleep(nanoseconds: 60_000_000_000)
        })
        let shown = try photo("p1")
        let watching = Task { await recorder.watch(shown, viewerId: "me") }
        await fulfillment(of: [started], timeout: 5)
        watching.cancel()
        await watching.value
        XCTAssertEqual(StubProtocol.requestCount, 0)
    }

    /// 送れなかった回は覚えず、次に開いたときにまた送る
    func testRetriesOnNextOpenAfterFailure() async throws {
        let recorder = recorder()
        StubProtocol.respond(status: 404, body: "{}")
        try await recorder.watch(photo("p1"), viewerId: "me")
        StubProtocol.respond(status: 204, body: "")
        try await recorder.watch(photo("p1"), viewerId: "me")
        try await recorder.watch(photo("p1"), viewerId: "me")
        XCTAssertEqual(StubProtocol.requestCount, 2)
    }

    /// 人が替わったら混ざらない。前の人に戻っても送り直さない
    func testKeepsPeopleApart() async throws {
        let recorder = recorder()
        for viewer in ["a", "b", "a"] { try await recorder.watch(photo("p1"), viewerId: viewer) }
        XCTAssertEqual(StubProtocol.requestCount, 2)
    }

    /// 控えは新しい順に決まった数だけ
    func testSentListIsCapped() {
        let sent = SentPhotoViews(defaults: defaults)
        for n in 0...SentPhotoViews.limit { sent.mark("p\(n)", for: "me") }
        XCTAssertFalse(sent.contains("p0", for: "me"))
        XCTAssertTrue(sent.contains("p1", for: "me"))
        XCTAssertTrue(sent.contains("p\(SentPhotoViews.limit)", for: "me"))
    }

    // MARK: - 持ち主が見る数

    func testReadsCount() async {
        StubProtocol.respond(status: 200, body: #"{"count":128}"#)
        let count = await social().viewCount(photoId: "p1")
        XCTAssertEqual(count, 128)
        XCTAssertEqual(StubProtocol.requests, ["GET /user/photos/p1/views"])
    }

    /// 人の写真と、口の無いサーバー（404）では出さない。0 は数として読む
    func testNotFoundHasNoCountAndZeroIsACount() async {
        StubProtocol.respond(status: 404, body: #"{"error":"写真が見つかりません"}"#)
        let missing = await social().viewCount(photoId: "p1")
        XCTAssertNil(missing)
        StubProtocol.respond(status: 200, body: #"{"count":0}"#)
        let zero = await social().viewCount(photoId: "p1")
        XCTAssertEqual(zero, 0)
    }

    func testLabelInBothLanguages() {
        XCTAssertEqual(PhotoViews.label(128, language: "ja"), "128人が閲覧")
        XCTAssertEqual(PhotoViews.label(1, language: "ja"), "1人が閲覧")
        XCTAssertEqual(PhotoViews.label(128, language: "en"), "Seen by 128 people")
        XCTAssertEqual(PhotoViews.label(1, language: "en"), "Seen by 1 person")
    }

    // MARK: - 見本の通信

    /// 見本でも、数は持ち主だけに返る
    func testPreviewBackendAnswersOnlyTheOwner() async throws {
        let feed: @Sendable () async -> [[String: Any]] = { [["id": "mine", "userId": "me"], ["id": "theirs", "userId": "other"]] }
        func status(_ method: String, _ id: String, _ last: String) async -> PreviewBackend.Reply {
            await PreviewBackend.reply(method: method, route: ["user", "photos", id, last], body: nil, userId: "me",
                                       publicFeed: feed, publicLikes: { _ in nil })
        }
        let mine = await status("GET", "mine", "views")
        XCTAssertEqual(mine.status, 200)
        XCTAssertEqual(try JSONDecoder().decode([String: Int].self, from: mine.body), ["count": 128])
        let theirs = await status("GET", "theirs", "views")
        XCTAssertEqual(theirs.status, 404)
        let seen = await status("POST", "theirs", "view")
        XCTAssertEqual(seen.status, 204)
    }
}
