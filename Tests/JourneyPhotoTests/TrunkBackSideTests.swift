import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// トランクの背面にもラベルを貼る（2026-12-11・板の頁17）: 置き場の面の読み書き・面ごとの並べ方・
/// 背面を知らないサーバーの見分け・背面を描けることをサーバーに伝える問い合わせ
final class TrunkBackSideTests: XCTestCase {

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

    private func service() -> TrunkService {
        TrunkService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                    tokenProvider: StubTokenProvider(token: "t"), session: session))
    }

    private func label(_ id: String, pos: TrunkPos? = nil) -> TrunkLabel {
        TrunkLabel(id: id, photoId: id, kind: .place, place: .init(name: id, latin: nil, country: nil), seed: 1,
                   at: "2026-01-01T00:00:00Z", pos: pos)
    }

    // MARK: 置き場の面

    func testPosWritesSideOnlyForTheBack() throws {
        let front = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TrunkPos(x: 0.5, y: 0.5, rot: 0))) as? [String: Any]
        XCTAssertNil(front?["side"], "正面にも面を書いた（古いサーバーが知らない欄を送る）")
        let back = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TrunkPos(x: 0.5, y: 0.5, rot: 0, side: .back)))
            as? [String: Any]
        XCTAssertEqual(back?["side"] as? String, "back")
    }

    func testPosReadsSideAndDefaultsToTheFront() throws {
        let old = try JSONDecoder().decode(TrunkPos.self, from: Data(#"{"x":0.2,"y":0.3,"rot":4}"#.utf8))
        XCTAssertEqual(old.side, .front, "面の無い置き場を正面として読んでいない")
        let back = try JSONDecoder().decode(TrunkPos.self, from: Data(#"{"x":0.2,"y":0.3,"rot":4,"side":"back"}"#.utf8))
        XCTAssertEqual(back.side, .back)
        XCTAssertThrowsError(try JSONDecoder().decode(TrunkPos.self, from: Data(#"{"x":0.2,"y":0.3,"rot":4,"side":"top"}"#.utf8)),
                             "知らない面を読んで、正面に紛れて描く")
    }

    func testMovingKeepsTheSpotAndTurningKeepsTheSide() {
        let p = TrunkPos(x: 0.3, y: 0.6, rot: 12)
        let moved = p.on(.back)
        XCTAssertEqual([moved.x, moved.y, moved.rot], [0.3, 0.6, 12], "面を移すと置き場が変わった")
        XCTAssertEqual(moved.side, .back)
        XCTAssertEqual(TrunkPlacement.rotated(moved, by: 8).side, .back, "回すと正面に戻った")
        XCTAssertEqual(TrunkPlacement.clamp(moved).side, .back)
        XCTAssertNotEqual(TrunkPlacement.clamp(p), TrunkPlacement.clamp(moved), "面だけ移した1手を、何もしていないと見なす")
    }

    // MARK: 面ごとの並べ方

    func testLayoutDrawsEachFaceOnItsOwn() {
        let b = label("b", pos: TrunkPos(x: 0.5, y: 0.5, rot: 0, side: .back))
        let f = label("f", pos: TrunkPos(x: 0.4, y: 0.4, rot: 0))
        let loose = label("l")
        let stuck = [b, f, loose]
        XCTAssertEqual(Set(TrunkPlacement.layout(stuck, stage: 0).map(\.label.id)), ["f", "l"], "背面のラベルを正面に描いた")
        XCTAssertEqual(TrunkPlacement.layout(stuck, stage: 0, side: .back).map(\.label.id), ["b"],
                       "おまかせのラベルを背面に描いた（おまかせは正面だけ）")
    }

    func testMovingALabelToTheBackDoesNotShiftTheOtherSuggestedSpots() {
        // おまかせの3枚と、置き場つきの1枚。置き場つきを背面へ移しても、おまかせの3枚の置き場は同じ
        let loose = [label("c"), label("b"), label("a")]
        let placed = label("p", pos: TrunkPos(x: 0.8, y: 0.3, rot: 0))
        let before = TrunkPlacement.layout(loose + [placed], stage: 0).filter { $0.label.id != "p" }
        let after = TrunkPlacement.layout(loose + [placed], stage: 0,
                                          overrides: ["p": TrunkPos(x: 0.8, y: 0.3, rot: 0, side: .back)])
        XCTAssertEqual(after.map(\.label.id), before.map(\.label.id))
        XCTAssertEqual(after.map(\.x), before.map(\.x), "背面へ移すと、正面のおまかせのラベルが動いた")
        XCTAssertEqual(after.map(\.y), before.map(\.y))
    }

    func testOverridesChooseTheFace() {
        let f = label("f", pos: TrunkPos(x: 0.4, y: 0.4, rot: 0))
        let moved = ["f": TrunkPos(x: 0.4, y: 0.4, rot: 0, side: .back)]
        XCTAssertTrue(TrunkPlacement.layout([f], stage: 0, overrides: moved).isEmpty, "移している途中の1枚を正面に残した")
        XCTAssertEqual(TrunkPlacement.layout([f], stage: 0, overrides: moved, side: .back).map(\.label.id), ["f"])
    }

    // MARK: サーバー

    func testStateNoticesServersThatKnowTheBack() throws {
        let new = try JSONDecoder.api.decode(TrunkState.self, from: Data(#"{"pocket":[],"stuck":[],"sides":true}"#.utf8))
        XCTAssertTrue(new.supportsSides)
        let old = try JSONDecoder.api.decode(TrunkState.self, from: Data(#"{"pocket":[],"stuck":[]}"#.utf8))
        XCTAssertFalse(old.supportsSides, "背面を知らないサーバーで「正面 | 背面」を出す")
    }

    func testRequestsSayTheAppCanDrawTheBack() async throws {
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[],"sides":true}"#)
        _ = try await service().state()
        let query = StubProtocol.lastRequest?.url?.query ?? ""
        XCTAssertTrue(query.contains("sides=1"), "背面を描けることを伝えていない（サーバーは背面のラベルを返さない）")
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[],"sides":true}"#)
        _ = try await service().stick("x", at: TrunkPos(x: 0.5, y: 0.5, rot: 0, side: .back))
        XCTAssertTrue(StubProtocol.lastRequest?.url?.query?.contains("sides=1") == true, "貼った後の状態に背面が入らない")
    }
}
