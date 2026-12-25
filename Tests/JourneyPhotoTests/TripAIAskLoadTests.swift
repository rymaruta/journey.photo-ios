import XCTest
@testable import JourneyPhoto

/// 「自分で頼む」のシートが索引を待つ決まり（`TripAIAskLoad`・2026-12-25）
@MainActor
final class TripAIAskLoadTests: XCTestCase {

    private let load = TripAIAskLoad()
    private var made: [Int] = []

    private func rows(_ count: Int) throws -> [OfficialSpot] {
        let json = (0..<count).map { n in
            #"{"spotId":"sp_\#(n)","slug":"s\#(n)","name":"所","coords":{"lat":35,"lng":139},"category":"temple","stage":"published","summary":"文"}"#
        }
        return try JSONDecoder().decode([OfficialSpot].self, from: Data("[\(json.joined(separator: ","))]".utf8))
    }

    private func run(_ spots: [OfficialSpot], during: @escaping @MainActor () -> Void = {}) async {
        await load.load({ during(); return spots }, make: { self.made.append($0.count) })
    }

    /// 読んでいる間に押したら待ち、読めたら押し直さずに続ける（読めた索引を渡す・1回だけ）
    func testPressWhileLoadingContinues() async throws {
        await run(try rows(2)) {
            XCTAssertFalse(self.load.isWaiting, "押していないのにボタンを止めた")
            self.load.press()
            XCTAssertTrue(self.load.isWaiting)
        }
        XCTAssertEqual(made, [2])
        XCTAssertFalse(load.isWaiting)
        await run(try rows(2))
        XCTAssertEqual(made, [2], "押していないのに、もう一度作り始めた")
    }

    /// 読めなければわけを出し、「もう一度」で読めたら続ける。読み直している間も帯は残す
    func testFailureThenRetryContinues() async throws {
        load.press()
        await run([])
        XCTAssertTrue(load.hasFailed)
        XCTAssertFalse(load.isWaiting, "読めなかったのにボタンが止まったまま")
        XCTAssertEqual(made, [], "空の索引で作り始めた")
        await run(try rows(1)) { XCTAssertTrue(self.load.hasFailed, "読み直しの間に帯が消えて、並びが動く") }
        XCTAssertFalse(load.hasFailed)
        XCTAssertEqual(made, [1])
    }

    /// 押していなければ読むだけ。待つ間に札を変えた・シートを閉じた回も、勝手に始めない
    func testNothingStartsWithoutAPress() async throws {
        await run(try rows(1))
        load.press()
        await run(try rows(1)) { self.load.cancelPress() }
        XCTAssertEqual(made, [])
        XCTAssertFalse(load.hasFailed)
    }

    /// 二重に押しても、読むのも作るのも1回
    func testDoesNotLoadTwiceAtOnce() async throws {
        let spots = try rows(1)
        var fetches = 0
        load.press()
        await load.load({
            fetches += 1
            await self.load.load({ fetches += 1; return spots }, make: { self.made.append($0.count) })
            return spots
        }, make: { self.made.append($0.count) })
        XCTAssertEqual(fetches, 1)
        XCTAssertEqual(made, [1])
    }

    /// 索引が空だと「おまかせ」の行き先も決まらない（だから読めるまで待つ）
    func testAutoPlaceNeedsTheIndex() {
        let ask = TripAIAsk(place: "", prefectures: [], cities: [], days: 2, preference: nil)
        XCTAssertFalse(ask.withAutoPlace(spots: [], wishlist: []).isComplete)
    }

    /// 札が無いときに「上のカード」と言わない
    func testEmptyMessageFollowsCards() {
        XCTAssertTrue(TripPlansView.emptyMessage(hasCards: true).hasPrefix("上のカードを押すと"))
        XCTAssertTrue(TripPlansView.emptyMessage(hasCards: false).hasPrefix("「自分で頼む」を押すと"))
    }
}
