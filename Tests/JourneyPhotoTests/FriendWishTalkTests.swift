import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 「話す」のシートの文と鍵（1.6.30・2026-12-28）。閉じて開き直した形は、同じ置き場から新しく作った中身で試す
@MainActor
final class FriendWishTalkTests: XCTestCase {

    private var session: URLSession!
    private let me = "0a1b2c3d-0000-4000-8000-000000000001"
    private let peer = "0a1b2c3d-0000-4000-8000-000000000002"

    private func prepare() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
    }

    private func service() -> DMService {
        DMService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                 tokenProvider: StubTokenProvider(token: "t"), session: session))
    }

    private func answerOK() {
        StubProtocol.respond(status: 200, body: """
        {"success":true,"conversationId":"c","state":"inbox",
         "message":{"id":"k-12345678","from":"\(me)","mine":true,"text":"写真を送りました","t":"2026-11-11T00:00:00.000Z"}}
        """)
    }

    private func sentKey() throws -> String {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(StubProtocol.lastBody)) as? [String: String])
        return try XCTUnwrap(json["id"])
    }

    func testTextComesBackWhenReopened() {
        let drafts = Locked(TypingDrafts())
        FriendWishTalkModel(photoId: "p1", peerId: peer, drafts: drafts).text = "ここ、行ってみたいです"
        XCTAssertEqual(FriendWishTalkModel(photoId: "p1", peerId: peer, drafts: drafts).text, "ここ、行ってみたいです")
        XCTAssertEqual(FriendWishTalkModel(photoId: "p2", peerId: peer, drafts: drafts).text, "", "別の写真の欄に出た")
        XCTAssertEqual(FriendWishTalkModel(photoId: "p1", peerId: me, drafts: drafts).text, "", "別の相手の欄に出た")
    }

    /// 送れなかった文は残り、開き直して同じ文を送ると同じ鍵。文を変えたら別の鍵。送れたら忘れる
    func testRetryAfterReopeningUsesTheSameKey() async throws {
        prepare()
        let drafts = Locked(TypingDrafts())
        let first = FriendWishTalkModel(photoId: "p1", peerId: peer, drafts: drafts)
        first.text = "見ました"
        StubProtocol.respond(status: 502, body: "{}")
        let failed = await first.send(service: service(), me: me)
        XCTAssertFalse(failed)
        XCTAssertNotNil(first.failure)
        XCTAssertFalse(first.sending)
        let key = try sentKey()

        let again = FriendWishTalkModel(photoId: "p1", peerId: peer, drafts: drafts)
        XCTAssertEqual(again.text, "見ました", "送れなかった文が消えた")
        again.text = "見ました！"
        _ = await again.send(service: service(), me: me)
        XCTAssertNotEqual(try sentKey(), key, "文を変えたのに同じ1通として送る")

        again.text = "見ました"
        answerOK()
        let sent = await again.send(service: service(), me: me)
        XCTAssertTrue(sent)
        XCTAssertEqual(try sentKey(), key, "開き直したら鍵が替わった（二重に届く）")
        XCTAssertEqual(FriendWishTalkModel(photoId: "p1", peerId: peer, drafts: drafts).text, "", "送れた文が残った")

        // 送れたあとの同じ文は、別の1通
        again.text = "見ました"
        _ = await again.send(service: service(), me: me)
        XCTAssertNotEqual(try sentKey(), key)
    }

    /// 別の人が入ったら、文も鍵も捨てる
    func testAnotherPersonStartsClean() async throws {
        prepare()
        let drafts = Locked(TypingDrafts())
        TypingDrafts.userChanged(to: "a", in: drafts)
        let mine = FriendWishTalkModel(photoId: "p1", peerId: peer, drafts: drafts)
        mine.text = "見ました"
        StubProtocol.respond(status: 502, body: "{}")
        _ = await mine.send(service: service(), me: me)
        let key = try sentKey()
        TypingDrafts.userChanged(to: "b", in: drafts)
        let theirs = FriendWishTalkModel(photoId: "p1", peerId: peer, drafts: drafts)
        XCTAssertEqual(theirs.text, "")
        theirs.text = "見ました"
        _ = await theirs.send(service: service(), me: me)
        XCTAssertNotEqual(try sentKey(), key)
    }
}
