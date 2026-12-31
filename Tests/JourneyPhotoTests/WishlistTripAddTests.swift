import XCTest
@testable import JourneyPhoto

/// 行きたい場所の一覧の「旅行プランに入れる」（2026-12-30 owner 承認）
final class WishlistTripAddTests: XCTestCase {

    private let today = "2026-12-30"

    private func item(_ id: String) -> TripItem { .spot(spotId: id, note: nil) }
    private func days(_ ids: [[String]]) -> [TripDay] { ids.map { TripDay(items: $0.map(item)) } }
    private func ids(_ days: [TripDay]?) -> [[String]]? {
        days?.map { $0.items.map { if case .spot(let id, _) = $0 { return id } else { return "" } } }
    }
    private func plan(_ id: String, start: String? = nil, end: String? = nil) -> TripPlan {
        TripPlan(planId: id, title: id, startDate: start, endDate: end, days: [])
    }
    private func place(_ id: String) -> TripDraft.Place { TripDraft.place(for: item(id), index: [], places: []) }

    /// 🔴 終わっていないプランがあれば選ぶ画面、無ければ1回で日付の段。日付の無いプランは終わっていない側
    func testOpensTheChooserOnlyWithUnfinishedPlans() {
        func way(_ plans: [TripPlan], removed: Set<String> = []) -> WishlistTripStart.Way {
            WishlistTripStart.way(openPlans: TripPlanEdit.openPlans(plans, removed: removed, today: today))
        }
        let past = plan("past", start: "2026-12-01", end: "2026-12-29")
        XCTAssertEqual(way([]), .create)
        XCTAssertEqual(way([past]), .create, "過ぎた旅しか無いのに、選ぶ画面を挟んだ")
        XCTAssertEqual(way([past, plan("undated")]), .choose)
        XCTAssertEqual(way([plan("last", start: "2026-12-28", end: today)]), .choose, "帰る日はまだ旅の途中")
        XCTAssertEqual(way([plan("next", start: "2027-01-10")]), .choose)
        XCTAssertEqual(way([plan("gone", start: "2027-01-10")], removed: ["gone"]), .create, "消したばかりのプランを出した")
    }

    /// 🔴 何か所かをまとめて同じ日へ。もう入っている場所は二重に入れず、入りきらなければ一部だけも入れない
    func testAddsSeveralPlacesAtOnce() {
        let d = days([["a"], ["b"]])
        XCTAssertEqual(ids(TripPlanEdit.adding([item("x"), item("b"), item("y")], to: d, day: 1)), [["a"], ["b", "x", "y"]])
        XCTAssertEqual(ids(TripPlanEdit.adding([item("a"), item("x")], to: d, day: nil)), [["a"], ["b"], ["a", "x"]], "新しい日は1日だけ足す")
        XCTAssertNil(TripPlanEdit.adding([item("b")], to: d, day: 1))
        XCTAssertNil(TripPlanEdit.adding([TripItem](), to: d, day: 1))
        let almost = [TripDay(items: (1..<TripPlanService.itemsPerDayMax).map { item("s\($0)") })]
        XCTAssertNotNil(TripPlanEdit.adding([item("x")], to: almost, day: 0))
        XCTAssertNil(TripPlanEdit.adding([item("x"), item("y")], to: almost, day: 0), "入りきらない分を黙って落とした")
    }

    /// 開いている間にほかの所で1か所入っていても、残りは入る
    func testAddsTheRestWhenOneArrivedMeanwhile() {
        let shown = days([["a"], ["b"]])
        let fresh = TripPlan(planId: "p", title: "旅", days: days([["a"], ["b", "x"]]))
        XCTAssertEqual(ids(TripAddSheet.daysAdding([item("x"), item("y")], to: "p", day: 1, shown: shown, in: [fresh])),
                       [["a"], ["b", "x", "y"]])
    }

    /// 主ボタンの様子と字
    func testButtonSaysWhatWillHappen() {
        let d = days([["a"], ["b"]])
        XCTAssertEqual(TripAddSheet.addState([], days: d, day: 0), .nothing)
        XCTAssertEqual(TripAddSheet.addState([item("a")], days: d, day: 0), .already)
        XCTAssertEqual(TripAddSheet.addState([item("a"), item("x")], days: d, day: 0), .ready)
        let many = (0...TripPlanService.itemsPerDayMax).map { item("s\($0)") }
        XCTAssertEqual(TripAddSheet.addState(many, days: d, day: nil), .full)
        XCTAssertEqual(TripAddSheet.addTitle(day: 1, count: 3), "3か所を2日目に入れる")
        XCTAssertEqual(TripAddSheet.addTitle(day: nil, count: 2), "2か所を新しい日に入れる")
        XCTAssertEqual(TripAddSheet.addTitle(day: 1), "2日目に入れる", "1か所の画面の字は変えない")
        XCTAssertEqual(TripAddSheet.addTitle(day: 1, state: .nothing, count: 0), "入れる場所を選んでください")
        XCTAssertEqual(TripAddSheet.newPlanNote([place("a"), place("b")]), "2か所から作る")
    }

    /// 🔴 行きたい場所が1か所だけの人にも、終わったプランは並べない（場所のページからは今までどおり並べる）
    func testWishlistNeverOffersFinishedPlans() {
        let plans = [plan("past", start: "2026-12-01", end: "2026-12-29"), plan("next", start: "2027-01-10"), plan("gone")]
        func shown(_ target: TripAddTarget) -> [String] {
            TripAddSheet.plansToShow(plans, fromWishlist: target.fromWishlist, removed: ["gone"], today: today).map(\.planId)
        }
        XCTAssertEqual(shown(TripAddTarget(wishes: [place("a")], all: true)), ["next"])
        XCTAssertEqual(shown(TripAddTarget(wishes: [place("a"), place("b")], all: true)), ["next"])
        XCTAssertEqual(shown(TripAddTarget(place: place("a"), wishKey: "SPOT-a")), ["past", "next"])
    }

    /// 「新しい旅行プラン」の1行は、作る流れに渡す数を言う（上限より多く言わない）
    func testNewPlanNoteSaysTheNumberHandedOver() {
        let many = (0..<(TripPicker.pickMax + 5)).map { place("s\($0)") }
        XCTAssertEqual(TripAddSheet.newPlanNote(many), "\(WishlistTripStart.initial(many).places.count)か所から作る")
    }

    /// 選ばずに押したら場所は未選択で並ぶ（全部がいきなり1日に入らない）。一覧で選んだ場所と、1か所だけのときは選んだまま
    func testNothingIsPickedUntilThePersonChooses() {
        let two = [place("a"), place("b")]
        XCTAssertTrue(TripAddTarget(wishes: two, all: true).picked.isEmpty)
        XCTAssertEqual(TripAddTarget(wishes: two, all: false).picked, Set(two.map(\.id)))
        XCTAssertEqual(TripAddTarget(wishes: [two[0]], all: true).picked, [two[0].id])
        XCTAssertNil(TripAddTarget(wishes: two, all: true).wishKey, "もう行きたい場所に入っている")
    }

    /// 先に選ぶ日は、選んだ場所が全部入っている日だけを避ける
    func testSuggestedDaySkipsOnlyFullyTakenDays() {
        let p = TripPlan(planId: "p", title: "旅", days: days([["a"], ["a", "b"]]))
        XCTAssertEqual(TripPlanEdit.suggestedDay(in: p, adding: [item("a"), item("b")], coords: nil, today: today) { _ in nil }, 0)
        XCTAssertEqual(TripPlanEdit.suggestedDay(in: p, adding: [item("b"), item("x")], coords: nil, today: today) { _ in nil }, 1)
        XCTAssertEqual(TripPlanEdit.suggestedDay(in: p, adding: [], coords: nil, today: today) { _ in nil }, 1)
    }
}
