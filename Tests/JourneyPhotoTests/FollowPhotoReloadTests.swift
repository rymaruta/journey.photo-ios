import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 人の頁でフォローした・外したら、その人の「フォロワーのみ」の写真がその場で入れ替わる（2026-12-21）
@MainActor
final class FollowPhotoReloadTests: XCTestCase {

    @MainActor
    private final class Feed {
        var following = false
        var calls = 0
    }

    private var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }

    override func setUp() async throws {
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
    }

    override func tearDown() async throws { StubProtocol.reset() }

    private func environment(_ feed: Feed) async throws -> AppEnvironment {
        let hidden = try JSONDecoder.api.decode([Photo].self, from: Data("""
        [{"id":"r","src":"https://x/r.jpg","createdAt":"2026-02-02T00:00:00Z","userId":"u1","audience":"followers"}]
        """.utf8))
        let stubbed = session
        let gallery = PublicGalleryService(url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                           session: stubbed,
                                           snapshot: PhotoSnapshotStore(fileName: UUID().uuidString))
        await gallery.setRestrictedLoader { @MainActor in
            feed.calls += 1
            return feed.following ? hidden : []
        }
        return AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: gallery,
                              api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                             tokenProvider: StubTokenProvider(token: "t"), session: stubbed))
    }

    private func routes(following: Bool) {
        StubProtocol.reset()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"followers":3,"following":\#(following)}"#)
        StubProtocol.respond(path: "/user/following", status: 200, body: following ? #"{"userIds":["u1"]}"# : #"{"userIds":[]}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: """
        [{"id":"pub","src":"https://x/p.jpg","createdAt":"2026-01-02T00:00:00Z","userId":"u1"}]
        """)
    }

    func testFollowingShowsAndUnfollowingHidesTheRestrictedPhotos() async throws {
        let feed = Feed()
        let env = try await environment(feed)
        let model = UserProfileViewModel()
        routes(following: false)
        await model.load(userId: "u1", environment: env, viewerId: "me")
        XCTAssertEqual(model.photos.map(\.id), ["pub"])

        // フォローが変わっていない回は読み直さない
        let before = feed.calls
        await model.reloadPhotosIfFollowChanged(userId: "u1", environment: env)
        XCTAssertEqual(feed.calls, before)

        feed.following = true
        routes(following: true)
        await model.toggleFollow(userId: "u1", environment: env, follow: true)
        XCTAssertTrue(model.isFollowing)
        XCTAssertEqual(model.photos.map(\.id), ["pub"], "読み終えるまでは今の格子のまま")
        await model.reloadPhotosIfFollowChanged(userId: "u1", environment: env)
        XCTAssertEqual(Set(model.photos.map(\.id)), ["pub", "r"], "フォローしたのに「フォロワーのみ」の写真が出ない")

        feed.following = false
        routes(following: false)
        await model.toggleFollow(userId: "u1", environment: env, follow: false)
        await model.reloadPhotosIfFollowChanged(userId: "u1", environment: env)
        XCTAssertEqual(model.photos.map(\.id), ["pub"], "フォローを外したのに「フォロワーのみ」の写真が残る")
    }

    /// 人のページのほかの所でフォローした・外したときも、次に開く人のページに「フォロワーのみ」の写真がすぐ出る・消える
    /// （2026-12-28。お知らせの「フォローバック」などは、フォローする前の控えを最大60秒使い回していた）
    func testFollowingFromAnywhereRefreshesTheRestrictedPhotos() async throws {
        let feed = Feed()
        let env = try await environment(feed)
        routes(following: false)
        let before = try await env.gallery.fetchPhotos()
        XCTAssertEqual(before.map(\.id), ["pub"])

        feed.following = true
        routes(following: true)
        await NotificationsViewModel().followBack("u1", environment: env)
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: "me")
        XCTAssertEqual(Set(model.photos.map(\.id)), ["pub", "r"], "フォローバックした直後の頁に「フォロワーのみ」の写真が出ない")

        feed.following = false
        routes(following: false)
        _ = try await env.social.unfollow(userId: "u1")
        let after = try await env.gallery.fetchPhotos()
        XCTAssertEqual(after.map(\.id), ["pub"], "外したのに「フォロワーのみ」の写真が残る")
    }

    /// 変わる前に読み始めた答えを、控えに書かせない（次に読む画面が取り直す）
    func testAnswerStartedBeforeTheChangeIsNotCached() async throws {
        let feed = Feed()
        let env = try await environment(feed)
        routes(following: false)
        let gate = Gate(holds: 1)
        let gallery = env.gallery
        await gallery.setRestrictedLoader { @MainActor in
            feed.calls += 1
            if feed.calls == 1 { await gate.wait() }
            return []
        }
        let reading = Task { try await gallery.fetchPhotos() }
        await gate.untilWaiting()
        await gallery.expireRestricted()
        await gate.open()
        _ = try await reading.value
        _ = try await gallery.fetchPhotos()
        XCTAssertEqual(feed.calls, 2, "変わる前の答えを新しい控えとして使っている")
    }
}
