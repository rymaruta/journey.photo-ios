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

    /// 🔴 旅行プランの一覧の「自分で頼む」の行き先の札も、メインの外で1回だけ作る（札 #840）。
    /// 前は一覧の `body` の計算（`placeChoices`）で作り、一覧を描き直すたびに台帳を全部読んでいた（#837 と同じ重さ）。
    /// 行きたい場所の多い県を手がかりに渡す（台帳から行きたい場所を拾うのも、メインの外）
    @MainActor
    func testTripPlansChoicesAreMadeOnceOffTheMainThread() async throws {
        let kyoto = [try AIQuality1123Tests.spot("a", name: "A", prefecture: "京都府", city: "京都市"),
                     try AIQuality1123Tests.spot("b", name: "B", prefecture: "京都府", city: "京都市")]
        let chiba = try AIQuality1123Tests.spot("c", name: "C")
        let record = Record()
        let made = await TripPlansView.makePlaceChoices(wishlist: ["SPOT-a", "SPOT-b", "SPOT-c"], spots: kyoto + [chiba]) { first, spots in
            record.add(first, onMain: Thread.isMainThread)
            XCTAssertEqual(spots.count, 3, "台帳の全部を渡していない")
            return [TripAIPlaceChoice(label: "京都", prefectures: first, cities: [])]
        }
        XCTAssertEqual(made.map(\.label), ["京都"])
        XCTAssertEqual(record.all.count, 1, "行き先の札は1回だけ作る")
        XCTAssertEqual(record.all.first?.first, ["京都府", "千葉県"], "行きたい場所の多い県の順に渡していない")
        XCTAssertEqual(record.all.first?.onMain, false, "行き先の札をメインの流れで作っている")
    }

    /// 旅行プランの一覧の既定の作り方は、今までの `body` の計算と同じ答え（行きたい場所の県 → `TripAIPlaceChoices.make`）
    func testTripPlansDefaultMakerKeepsTheSameChoices() async throws {
        let spots = [try AIQuality1123Tests.spot("a", name: "A", prefecture: "京都府", city: "京都市"),
                     try AIQuality1123Tests.spot("c", name: "C")]
        let made = await TripPlansView.makePlaceChoices(wishlist: ["SPOT-a"], spots: spots)
        XCTAssertEqual(made, TripAIPlaceChoices.make(first: TripAIDestination.suggestions(wishlist: [spots[0]]), spots: spots))
    }

    /// 鍵は行きたい場所と台帳を入れ替えた回数で決まる（件数が同じまま中身が替わっても作り直す・確かめ役の指摘 2026-12-10）
    func testTripPlansChoicesKey() {
        typealias Key = TripPlansView.PlaceChoicesKey
        XCTAssertEqual(Key(wishlist: ["a"], spotsRevision: 3), Key(wishlist: ["a"], spotsRevision: 3))
        XCTAssertNotEqual(Key(wishlist: ["a"], spotsRevision: 3), Key(wishlist: ["a", "b"], spotsRevision: 3))
        XCTAssertNotEqual(Key(wishlist: ["a"], spotsRevision: 3), Key(wishlist: ["a"], spotsRevision: 4))
        XCTAssertNotEqual(AskPlanFlow.ChoicesKey(prefectures: ["京都府"], spotsRevision: 1),
                          AskPlanFlow.ChoicesKey(prefectures: ["京都府"], spotsRevision: 2))
    }
}
