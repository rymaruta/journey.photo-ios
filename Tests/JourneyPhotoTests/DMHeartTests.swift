import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// DM の1通にハート（2026-12-19 板「最高の案」の案7）。サーバーは journey.photo-web `api-user/src/dm.ts` の `reactMessage`
final class DMHeartTests: XCTestCase {

    private static let me = "11111111-1111-4111-8111-111111111111"
    private static let peer = "22222222-2222-4222-8222-222222222222"
    private static let conv = "\(me)_\(peer)"

    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func service() -> DMService {
        DMService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                 tokenProvider: StubTokenProvider(token: "t"), session: session,
                                 retryPause: { _ in }))
    }

    private func message(_ id: String, mine: Bool, heart: Bool = false) -> DMMessage {
        DMMessage(id: id, from: mine ? Self.me : Self.peer, mine: mine, text: id, t: "2026-12-19T00:00:0\(id.count % 9).000Z",
                  heart: heart)
    }

    /// 口は送る口（`POST /dm/{id}/messages`）の本文 `{react, heart}` だけ（経路を足さない・本文に text を載せない）
    func testReactPostsOnlyMessageIdAndHeart() async throws {
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        try await service().react(Self.conv, messageId: "k-12345678", heart: true)
        XCTAssertEqual(StubProtocol.requests.last, "POST /dm/\(Self.conv)/messages")
        let body = try XCTUnwrap(StubProtocol.lastBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["react"] as? String, "k-12345678")
        XCTAssertEqual(json["heart"] as? Bool, true)
        XCTAssertEqual(json.count, 2, "本文にハートと id 以外を載せている")
    }

    /// 自分の通への断り（400 `ownMessage`）は投げる（画面は戻して1行で知らせる）
    func testRefusalThrows() async {
        StubProtocol.respond(status: 400, body: #"{"error":"自分のメッセージにはハートを付けられません","code":"ownMessage"}"#)
        do {
            try await service().react(Self.conv, messageId: "k-12345678", heart: true)
            XCTFail("断りが投げられていない")
        } catch {}
    }

    /// 読むとき: `heart: true` の通だけ立つ。欄が無い・壊れていても1通は落とさない
    func testDecodesHeart() throws {
        let items = try JSONDecoder.api.decode([DMMessage].self, from: Data("""
        [{"id":"a","from":"x","mine":false,"text":"来週行きます","t":"t1","heart":true},
         {"id":"b","from":"y","mine":true,"text":"いいですね","t":"t2"},
         {"id":"c","from":"y","mine":true,"text":"壊れた","t":"t3","heart":"yes"}]
        """.utf8))
        XCTAssertEqual(items.map(\.heart), [true, false, false])
    }

    /// 🔴 付けられるのは相手の通だけ（自分の通・無い id は何もしない）。戻すと元に戻る
    func testLogSetHeartOnlyOnPeerMessages() {
        var log = DMThreadLog(messages: [message("p-0000001", mine: false), message("m-0000002", mine: true)])
        XCTAssertNil(log.setHeart("m-0000002", true), "自分の通にハートを付けた")
        XCTAssertNil(log.setHeart("z-9999999", true))
        XCTAssertEqual(log.setHeart("p-0000001", true), false)
        XCTAssertEqual(log.messages.first?.heart, true)
        log.setHeart("p-0000001", false)
        XCTAssertEqual(log.messages.first?.heart, false)
    }

    /// 読み直しで届いたサーバーの姿（相手が外した・付けた）は、同じ id の1通を置き換えて映る
    func testMergeCarriesServerHeart() {
        var log = DMThreadLog(messages: [message("m-0000002", mine: true)])
        log.merge([message("m-0000002", mine: true, heart: true)])
        XCTAssertEqual(log.messages.first?.heart, true)
    }

    /// 言葉: 長押しのメニューと読み上げ（板 40n）
    func testWording() {
        XCTAssertEqual(DMHeart.menuTitle(on: false), L("ハートを付ける", "Add a heart"))
        XCTAssertEqual(DMHeart.menuTitle(on: true), L("ハートを外す", "Remove heart"))
        XCTAssertEqual(DMHeart.spoken(mine: false), L("あなたがハートを付けました", "You added a heart"))
        XCTAssertEqual(DMHeart.spoken(mine: true), L("相手がハートを付けました", "They added a heart"))
        XCTAssertFalse(DMHeart.canHeart(DMMessage(id: "g", from: "x", mine: false, text: "", t: "",
                                                  groupEvent: GroupEvent(type: "created"))), "グループの真ん中の1行に付けられる")
    }
}
