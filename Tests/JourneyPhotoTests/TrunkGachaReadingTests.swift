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

    /// 画面の並び: 読めていない回の分けが「写真を投稿する」より先
    func testViewAsksReadingBeforeOfferingToPost() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkGachaView.swift")
        let unread = try XCTUnwrap(view.range(of: "case .idle where !ready:"))
        let post = try XCTUnwrap(view.range(of: "tabRouter.openPost(.photo)"))
        XCTAssertLessThan(unread.lowerBound, post.lowerBound)
    }
}
