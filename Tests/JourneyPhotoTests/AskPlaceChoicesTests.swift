import XCTest
@testable import JourneyPhoto

/// 「AI に頼む」の旅行プランの行き先の札（札 #837）。台帳を全部読む重い計算を、メインの流れで走らせない
final class AskPlaceChoicesTests: XCTestCase {

    /// 作り方の呼ばれ方を控える（メインの外から書くので鍵を掛ける）
    private final class Record: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [(first: [String], onMain: Bool)] = []
        var all: [(first: [String], onMain: Bool)] { lock.withLock { calls } }
        func add(_ first: [String], onMain: Bool) { lock.withLock { calls.append((first, onMain)) } }
    }

    /// 🔴 画面（メイン）から呼んでも、行き先の札はメインの外で1回だけ作る。
    /// 前は画面の `body` で作り、描き直すたびにメインの流れが 0.9〜1.3 秒止まっていた
    /// （Mac の回 2179: `choicesStart@1014, choicesEnd@2315, hitch2404@2342`。引き始めにも作り、試験の指が止めた指にならなかった）
    @MainActor
    func testChoicesAreMadeOnceOffTheMainThread() async {
        let record = Record()
        let made = await AskPlanFlow.placeChoices(first: ["京都府"], spots: []) { first, _ in
            record.add(first, onMain: Thread.isMainThread)
            return [TripAIPlaceChoice(label: "京都", prefectures: first, cities: [])]
        }
        XCTAssertEqual(made.map(\.label), ["京都"])
        XCTAssertEqual(record.all.count, 1, "行き先の札は1回だけ作る")
        XCTAssertEqual(record.all.first?.first, ["京都府"], "会話の県を手がかりに渡す")
        XCTAssertEqual(record.all.first?.onMain, false, "行き先の札をメインの流れで作っている")
    }

    /// 既定の作り方は、旅行プランの画面と同じ並び（`TripAIPlaceChoices.make`）。写しを作らない
    func testDefaultMakerIsTheSharedRule() async {
        let made = await AskPlanFlow.placeChoices(first: [], spots: [])
        XCTAssertEqual(made, TripAIPlaceChoices.make(first: [], spots: []))
    }
}
