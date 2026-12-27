import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// コメントにいいね（2026-12-13・札 #895）。読み取りの形、押したときの動き、失敗したときの戻し。
@MainActor
final class CommentLikeTests: XCTestCase {

    private var session: URLSession!

    private func prepare() {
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
    }

    private func api(gates: PathGates = PathGates([:])) -> APIClient {
        APIClient(baseURL: URL(string: "https://api.example.test")!,
                  tokenProvider: StubTokenProvider(token: "t"), session: session,
                  beforeRequest: { request in await gates.wait(for: request) })
    }

    private func decode(_ json: String) throws -> PhotoComment {
        try JSONDecoder.api.decode(PhotoComment.self, from: Data(json.utf8))
    }

    // MARK: - 読み取り

    /// 古いサーバー（いいねの欄が無い）は 0 と false。新しいサーバーの値はそのまま
    func testDecodesLikesAndDefaultsForOldServer() throws {
        let old = try decode(#"{"id":"c1","uid":"u1","name":"a","text":"hi"}"#)
        XCTAssertEqual(old.likeCount, 0)
        XCTAssertFalse(old.likedByMe)
        XCTAssertFalse(old.likedByOwner)

        let new = try decode(#"{"id":"c1","uid":"u1","name":"a","text":"hi","likeCount":3,"likedByMe":true,"likedByOwner":true}"#)
        XCTAssertEqual(new.likeCount, 3)
        XCTAssertTrue(new.likedByMe)
        XCTAssertTrue(new.likedByOwner)
    }

    /// 壊れた値でコメントごと落とさない。負の数は 0 にする
    func testBrokenLikeFieldsDoNotDropTheComment() throws {
        let broken = try decode(#"{"id":"c1","uid":"u1","name":"a","text":"hi","likeCount":"x","likedByMe":"yes","likedByOwner":1}"#)
        XCTAssertEqual(broken.text, "hi")
        XCTAssertEqual(broken.likeCount, 0)
        XCTAssertFalse(broken.likedByMe)
        let negative = try decode(#"{"id":"c1","uid":"u1","name":"a","text":"hi","likeCount":-2}"#)
        XCTAssertEqual(negative.likeCount, 0)
    }

    // MARK: - 押したとき

    private func loadedModel(likeCount: Int = 2, likedByMe: Bool = false,
                             gates: PathGates = PathGates([:])) async throws -> PhotoDetailViewModel {
        let page = #"{"items":[{"id":"c1","uid":"u1","name":"a","text":"hi","likeCount":\#(likeCount),"likedByMe":\#(likedByMe)}],"count":1}"#
        // 道は「含む」で当てるので、いいねの口を先に置く
        StubProtocol.respond(path: "/user/comments/p1/c1/like", status: 200,
                             body: #"{"liked":\#(!likedByMe),"likeCount":\#(likeCount + (likedByMe ? -1 : 1))}"#)
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: page)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api(gates: gates)))
        model.setSignedIn(true)
        await model.reloadComments()
        XCTAssertEqual(model.comments.first?.likeCount, likeCount)
        return model
    }

    /// 押すと POST、数と印はサーバーの答えにそろう
    func testLikeSendsPostAndUsesTheAnswer() async throws {
        prepare()
        let model = try await loadedModel()
        let comment = try XCTUnwrap(model.comments.first)
        await model.toggleCommentLike(comment)
        XCTAssertTrue(StubProtocol.requests.contains("POST /user/comments/p1/c1/like"), "\(StubProtocol.requests)")
        XCTAssertEqual(model.comments.first?.likedByMe, true)
        XCTAssertEqual(model.comments.first?.likeCount, 3)
        XCTAssertTrue(model.likingCommentIds.isEmpty)
    }

    /// 🔴 **読み直しの途中で押したいいねは、押す前の答えで白に戻さない。** その次の読み直しはサーバーの値を採る
    func testLikeDuringReloadIsKept() async throws {
        prepare()
        // 1回目の読みは通し、2回目（読み直し）の返事を止めておく
        let gate = Gate(skip: 1)
        let model = try await loadedModel(gates: PathGates(["GET /user/comments/p1": gate]))
        let comment = try XCTUnwrap(model.comments.first)
        let reload = Task { await model.reloadComments() }
        await gate.untilWaiting(2)
        await model.toggleCommentLike(comment)
        XCTAssertEqual(model.comments.first?.likeCount, 3)
        await gate.open()
        await reload.value
        XCTAssertEqual(model.comments.first?.likedByMe, true, "押す前の答えでハートが白に戻った")
        XCTAssertEqual(model.comments.first?.likeCount, 3)

        // 押したあとに読み始めた分は、サーバーの値（ここでは外れている）を信じる
        await model.reloadComments()
        XCTAssertEqual(model.comments.first?.likedByMe, false, "古い手元の値をいつまでも重ねている")
        XCTAssertEqual(model.comments.first?.likeCount, 2)
    }

    /// 重ねるのは、読み始めより後に書いた分と、送っている最中の分だけ
    func testLikeMarksMergeOnlyWhatIsNewerThanTheRead() throws {
        let loaded = try ["a", "b", "c"].map { try decode("{\"id\":\"\($0)\",\"uid\":\"u\",\"name\":\"n\",\"text\":\"t\",\"likeCount\":5}") }
        let marks = ["a": CommentLikeMark(step: 3, liked: true, count: 6),
                     "b": CommentLikeMark(step: 1, liked: true, count: 6),
                     "c": CommentLikeMark(step: 1, liked: true, count: 6)]
        let merged = CommentLikeMark.merge(loaded, marks: marks, readFrom: 2, sending: ["c"])
        XCTAssertEqual(merged.map(\.likedByMe), [true, false, true])
        XCTAssertEqual(merged.map(\.likeCount), [6, 5, 6])
    }

    /// いいね済みを押すと DELETE で外す
    func testUnlikeSendsDelete() async throws {
        prepare()
        let model = try await loadedModel(likeCount: 3, likedByMe: true)
        let comment = try XCTUnwrap(model.comments.first)
        await model.toggleCommentLike(comment)
        XCTAssertTrue(StubProtocol.requests.contains("DELETE /user/comments/p1/c1/like"), "\(StubProtocol.requests)")
        XCTAssertEqual(model.comments.first?.likedByMe, false)
        XCTAssertEqual(model.comments.first?.likeCount, 2)
    }

    /// 失敗したら押す前に戻し、知らせを出す
    func testFailureRevertsAndShowsAnError() async throws {
        prepare()
        StubProtocol.respond(path: "/user/comments/p1/c1/like", status: 500, body: "{}")
        StubProtocol.respond(path: "/user/comments/p1", status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u1","name":"a","text":"hi","likeCount":2}],"count":1}"#)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        await model.reloadComments()
        let comment = try XCTUnwrap(model.comments.first)
        await model.toggleCommentLike(comment)
        XCTAssertEqual(model.comments.first?.likedByMe, false, "失敗したのに押したままにしている")
        XCTAssertEqual(model.comments.first?.likeCount, 2)
        XCTAssertNil(model.errorMessage, "写真の下の、離れた所に出している")
        XCTAssertNotNil(model.commentErrors["c1"], "押したコメントの下に出していない")

        // 読み直してコメントが無くなっていたら、知らせも残さない
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: #"{"items":[],"count":0}"#)
        await model.reloadComments()
        XCTAssertEqual(model.commentErrors, [:], "消えたコメントの知らせが残っている")
    }

    /// 隣の写真へ送ったら、前の写真のコメントの失敗を持ち越さない
    func testCommentErrorsDoNotFollowToTheNextPhoto() {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.commentErrors = ["c1": "x"]
        model.show(photoId: "p2", initialLikes: nil, liked: false)
        XCTAssertEqual(model.commentErrors, [:])
    }

    /// ログインしていなければ何も送らない
    func testSignedOutSendsNothing() async throws {
        prepare()
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u1","name":"a","text":"hi","likeCount":2}],"count":1}"#)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(false)
        await model.reloadComments()
        let comment = try XCTUnwrap(model.comments.first)
        let before = StubProtocol.requestCount
        await model.toggleCommentLike(comment)
        XCTAssertEqual(StubProtocol.requestCount, before)
        XCTAssertEqual(model.comments.first?.likeCount, 2)
    }
}
