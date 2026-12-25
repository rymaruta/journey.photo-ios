import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 自分の写真の「いいねしてくれた人」（2026-12-19 板「最高の案」の案5）。
/// サーバーは photo-gallery の `api-user/src/likers.ts`（`GET /user/photos/{id}/likers`）
@MainActor
final class PhotoLikersTests: XCTestCase {

    override func setUp() {
        super.setUp()
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func social() -> SocialService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return SocialService(api: APIClient(baseURL: URL(string: "https://user-api.example.test")!,
                                            tokenProvider: StubTokenProvider(token: "ID-TOKEN"),
                                            session: URLSession(configuration: config)))
    }

    /// 🔴 開けるのは自分の写真で、いいねが1つ以上あるときだけ（他人の写真の数は押せないまま）
    func testOpensOnlyOnOwnPhotoWithLikes() {
        XCTAssertTrue(PhotoLikers.opens(isMine: true, likes: 3))
        XCTAssertFalse(PhotoLikers.opens(isMine: false, likes: 3))
        XCTAssertFalse(PhotoLikers.opens(isMine: true, likes: 0))
        XCTAssertFalse(PhotoLikers.opens(isMine: true, likes: nil), "数の分からない間は開かない")
    }

    /// 退会した人・ブロックの関係の人・重複は出さない
    func testShownDropsDeletedHiddenAndDuplicates() {
        let users = [FollowUser(id: "a", name: "A", deleted: nil), FollowUser(id: "gone", name: nil, deleted: true),
                     FollowUser(id: "b", name: "B", deleted: nil), FollowUser(id: "a", name: "A", deleted: nil)]
        XCTAssertEqual(PhotoLikers.shown(users, hidden: ["b"]).map(\.id), ["a"])
    }

    /// 🔴 名前の出ない前のいいねは、数だけ言う（作らない・小さく見せない）
    func testEarlierLikesAreCountedNotNamed() {
        XCTAssertEqual(PhotoLikers.earlier(total: 128, listed: 5), 123)
        XCTAssertEqual(PhotoLikers.earlier(total: 2, listed: 3), 0)
        XCTAssertTrue(PhotoLikers.earlierLine(123).contains("123"))
        XCTAssertTrue(PhotoLikers.hasMore(loaded: 50, listed: 120))
        XCTAssertFalse(PhotoLikers.hasMore(loaded: 120, listed: 120))
    }

    /// 続きを読めなかったら「もう一度」を出す。続きが無ければ、前の失敗が残っていても何も出さない
    func testTailOffersRetryAfterAFailure() {
        XCTAssertEqual(PhotoLikers.tail(loaded: 50, listed: 120, error: nil), .more)
        XCTAssertEqual(PhotoLikers.tail(loaded: 50, listed: 120, error: "圏外です"), .failed("圏外です"))
        XCTAssertEqual(PhotoLikers.tail(loaded: 120, listed: 120, error: "圏外です"), PhotoLikers.Tail.none)
    }

    /// 口の道と、続きの `offset`。応答はフォロー一覧と同じ形（`listed` も読む）
    func testServiceReadsLikersPage() async throws {
        StubProtocol.respond(status: 200, body: #"{"users":[{"id":"u1","name":"はる","username":"haru"},{"id":"u2","deleted":true}],"total":40,"listed":2}"#)
        let first = try await social().photoLikers(photoId: "p1")
        XCTAssertEqual(first.users.map(\.id), ["u1", "u2"])
        XCTAssertEqual(first.total, 40)
        XCTAssertEqual(first.listed, 2)
        let request = try XCTUnwrap(StubProtocol.lastRequest)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/user/photos/p1/likers")
        XCTAssertNil(request.url?.query, "最初の頁に offset を付けている")
        XCTAssertNotNil(request.value(forHTTPHeaderField: "Authorization"), "持ち主だけの口に認証を付けていない")

        StubProtocol.respond(status: 200, body: #"{"users":[],"total":40,"listed":2}"#)
        _ = try await social().photoLikers(photoId: "p1", offset: 50)
        XCTAssertEqual(StubProtocol.lastRequest?.url?.query, "offset=50")
    }

    /// 他人の写真（サーバーは 404）は投げる（画面は失敗の帯と「もう一度」）
    func testServiceThrowsOnNotFound() async {
        StubProtocol.respond(status: 404, body: #"{"error":"写真が見つかりません"}"#)
        do {
            _ = try await social().photoLikers(photoId: "p1")
            XCTFail("404 を一覧として読んだ")
        } catch {}
    }
}
