import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// カプセルの機械は、トランクを読めるまで「0 枚」「写真を投稿する」を出さない（札 #1099）
@MainActor
final class TrunkGachaReadingTests: XCTestCase {

    private func makeModel() -> TrunkViewModel {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        ScriptedProtocol.reset()
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: URLSession(configuration: config))
        let model = TrunkViewModel(preview: nil)
        model.bind(TrunkService(api: api))
        return model
    }

    func testUnreadIsNotZeroCoinsAndRetryReads() async {
        let model = makeModel()
        XCTAssertEqual(model.reading, .loading)

        ScriptedProtocol.script = [.init(match: "/user/trunk", status: 500, body: "{}")]
        await model.load(offline: false)
        guard case .failed = model.reading else { return XCTFail("失敗を出していない（\(model.reading)）") }

        ScriptedProtocol.script = [.init(match: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"coins":4}"#)]
        await model.load(offline: false)
        XCTAssertEqual(model.reading, .ready)
        XCTAssertEqual(model.state?.coins, 4)

        // 一度読めたら、読み直しの失敗で操作を消さない
        ScriptedProtocol.script = [.init(match: "/user/trunk", status: 500, body: "{}")]
        await model.load(offline: false)
        XCTAssertEqual(model.reading, .ready)
        ScriptedProtocol.reset()
    }

    /// 枚数は読めるまで「—」（nil）。前の画面が知っている数があれば先に使い、読めたらサーバーの数
    func testShownCoinsUntilRead() {
        XCTAssertNil(TrunkGachaFlow.shownCoins(stored: nil, known: nil, phase: .idle, inserting: false))
        XCTAssertEqual(TrunkGachaFlow.shownCoins(stored: nil, known: 12, phase: .idle, inserting: false), 12)
        XCTAssertEqual(TrunkGachaFlow.shownCoins(stored: 3, known: 12, phase: .idle, inserting: false), 3)
        XCTAssertEqual(TrunkGachaFlow.shownCoins(stored: 3, known: 12, phase: .turning, inserting: false), 2)
        XCTAssertNotEqual(TrunkGachaText.spinTitle(coins: nil), TrunkGachaText.spinTitle(coins: 0), "読む前に「硬貨がありません」と読み上げる")
    }

    /// 数を先に出しても、読めるまでは回せない
    func testCannotTurnUntilRead() {
        for reading in [TrunkGachaFlow.Reading.loading, .offline, .failed("x")] {
            let idle = TrunkGachaFlow.idle(reading: reading, coins: 12, offline: false)
            XCTAssertFalse(idle.canTurn, "\(reading)")
            XCTAssertFalse(idle.crankTurns, "\(reading)")
        }
        XCTAssertTrue(TrunkGachaFlow.idle(reading: .ready, coins: 12, offline: false).canTurn)
    }

    /// 読めなかったら、カプセルの機械も部品箱も、わけの文を持つ。圏外は圏外と言う。枚数の話にはしない（渡された枚数が出ている）
    func testUnreadFailureTexts() async throws {
        XCTAssertNil(TrunkGachaFlow.Reading.loading.failure)
        XCTAssertNil(TrunkGachaFlow.Reading.ready.failure)

        let model = makeModel()
        defer { ScriptedProtocol.reset() }
        ScriptedProtocol.script = [.init(match: "/user/trunk", status: 500, body: "{}")]
        await model.loadOrSaved(offline: false)
        let failed = try XCTUnwrap(model.reading.failure)
        XCTAssertEqual(failed.title, "トランクを読み込めませんでした")
        XCTAssertFalse(failed.message.isEmpty)
        XCTAssertFalse(failed.isOffline)

        ScriptedProtocol.script = [.init(match: "/user/trunk", status: 0, body: "", offline: true)]
        await model.loadOrSaved(offline: true)
        let offline = try XCTUnwrap(model.reading.failure)
        XCTAssertEqual(offline.title, JPStateBand.offlineTitle)
        XCTAssertTrue(offline.isOffline)
    }

    /// 部品箱は、読めなければ失敗を出し、「もう一度」で読めたら中身を出す（骨組みのまま終わっていた）
    func testPartsBoxShowsFailureThenContent() async {
        let model = makeModel()
        defer { ScriptedProtocol.reset() }
        guard case .loading = model.partsBox else { return XCTFail("読む前から失敗か中身を出している") }

        ScriptedProtocol.script = [.init(match: "/user/trunk", status: 500, body: "{}")]
        await model.loadOrSaved(offline: false)
        guard case .unread = model.partsBox else { return XCTFail("読めなかったのに骨組みのまま") }

        ScriptedProtocol.script = [.init(match: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"coins":4}"#)]
        await model.loadOrSaved(offline: false)
        guard case .content = model.partsBox else { return XCTFail("読み直せたのに中身を出していない") }
    }

    /// 読めていない回は、0枚でも「写真を投稿する」を出さない。渡された枚数があっても回すボタンを出さない
    func testUnreadComesBeforeOfferingToPost() {
        for reading in [TrunkGachaFlow.Reading.loading, .offline, .failed("x")] {
            XCTAssertEqual(TrunkGachaFlow.bottom(reading: reading, coins: 0, complete: false), .unread, "\(reading)")
            XCTAssertEqual(TrunkGachaFlow.bottom(reading: reading, coins: 12, complete: false), .unread, "\(reading)")
        }
        XCTAssertEqual(TrunkGachaFlow.bottom(reading: .ready, coins: 0, complete: false), .post)
        XCTAssertEqual(TrunkGachaFlow.bottom(reading: .ready, coins: 1, complete: false), .spin)
        XCTAssertEqual(TrunkGachaFlow.bottom(reading: .ready, coins: 1, complete: true), .complete)
    }
}
