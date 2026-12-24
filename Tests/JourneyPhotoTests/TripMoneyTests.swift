import XCTest
@testable import JourneyPhoto

/// 旅行プランのお金のメモ（2026-12-13・案4・札 #896）の数と言葉
final class TripMoneyTests: XCTestCase {

    private func book(_ items: [(String, Int, String)], members: [String]) -> TripMoney.Book {
        TripMoney.Book(items: items.enumerated().map { index, item in
            .init(id: "e\(index)", title: item.0, amount: item.1, paidBy: item.2, createdBy: nil, createdAt: nil)
        }, members: members.map { .init(userId: $0, name: "name-\($0)") })
    }

    /// 板の例: 3人で 62,900円、1人あたり 20,967円。ken から自分へ 14,667円、mika から自分へ 8,167円
    func testBoardExample() {
        let b = book([("宿", 34_200, "me"), ("車", 12_800, "mika"), ("昼", 6_300, "ken"), ("夜", 9_600, "me")],
                     members: ["me", "mika", "ken"])
        XCTAssertEqual(TripMoney.total(b), 62_900)
        XCTAssertEqual(TripMoney.perPerson(b), 20_967)
        let t = TripMoney.settlements(b)
        XCTAssertEqual(Set(t.map { "\($0.from)>\($0.to):\($0.amount)" }), ["ken>me:14667", "mika>me:8167"])
        // 送った合計ともらう合計が合う（1円もずれない）
        XCTAssertEqual(t.reduce(0) { $0 + $1.amount }, 14_667 + 8_167)
    }

    /// 割り切れない額でも、送ると全員の負担の差が1円以内になる
    func testRemainderStaysWithinOneYen() {
        let b = book([("a", 1_000, "x")], members: ["x", "y", "z"])
        let t = TripMoney.settlements(b)
        var paid = ["x": 1_000, "y": 0, "z": 0]
        for transfer in t { paid[transfer.from]! += transfer.amount; paid[transfer.to]! -= transfer.amount }
        let values = paid.values
        XCTAssertLessThanOrEqual(values.max()! - values.min()!, 1)
        XCTAssertEqual(values.reduce(0, +), 1_000)
    }

    /// 抜けた人の払いは精算に入れない。名前は「抜けた人」
    func testFormerMemberIsLabeledAndLeftOut() {
        let b = book([("a", 3_000, "gone"), ("b", 2_000, "x")], members: ["x", "y"])
        XCTAssertEqual(TripMoney.payerName("gone", book: b, me: "x"), L("抜けた人", "A former member"))
        XCTAssertEqual(TripMoney.payerName("x", book: b, me: "x"), L("あなた", "You"))
        XCTAssertEqual(TripMoney.settlements(b), [.init(from: "y", to: "x", amount: 1_000)])
    }

    /// 1人だけ、空のときは送り方を出さない
    func testNoTransfersWhenAloneOrEmpty() {
        XCTAssertEqual(TripMoney.settlements(book([("a", 500, "x")], members: ["x"])), [])
        XCTAssertEqual(TripMoney.settlements(book([], members: ["x", "y"])), [])
        XCTAssertNil(TripMoney.perPerson(book([], members: [])))
    }

    func testParseAmount() {
        XCTAssertEqual(TripMoney.parseAmount("12,800"), 12_800)
        XCTAssertEqual(TripMoney.parseAmount("１２８００円"), 12_800)
        XCTAssertNil(TripMoney.parseAmount(""))
        XCTAssertNil(TripMoney.parseAmount("0"))
        XCTAssertNil(TripMoney.parseAmount("10000001"))
        XCTAssertEqual(TripMoney.parseAmount("10000000"), 10_000_000)
    }

    /// 壊れた1件で一覧ごと落とさない
    func testDecodeSkipsBrokenItems() throws {
        let json = #"{"currency":"JPY","items":[{"id":"abcd1234","title":"宿","amount":100,"paidBy":"u1"},{"id":1}],"members":[{"userId":"u1","name":"a"}]}"#
        let b = try JSONDecoder().decode(TripMoney.Book.self, from: Data(json.utf8))
        XCTAssertEqual(b.items.map(\.id), ["abcd1234"])
        XCTAssertEqual(b.members.count, 1)
    }

    /// 言葉に中黒を使わない
    func testNoMiddleDots() {
        let b = book([("a", 1_000, "x")], members: ["x", "y"])
        let total = TripMoney.totalParts(people: 2, total: 1_000)
        XCTAssertEqual(total.lead + total.amount + total.tail, "2人で 1,000円")
        // 名前のすぐあとに「から」（前は「y から」と空いていた）
        XCTAssertEqual(TripMoney.transferLine(.init(from: "y", to: "x", amount: 500), book: b, me: "x"), "name-yからあなたへ")
        let lines = [total.lead + total.amount + total.tail, TripMoney.paidLine("x", book: b, me: nil),
                     TripMoney.transferLine(.init(from: "y", to: "x", amount: 500), book: b, me: "x")]
        for line in lines { XCTAssertFalse(line.contains("・") || line.contains("·"), line) }
    }
}
