import XCTest
@testable import JourneyPhoto

/// 札 #875 の3「旅行プランの入口」と、12-02 の決定の残り（マイページの行きたい場所・旅行プランの日程の ≡）。2026-12-11 owner 承認。
/// どれも動きで確かめる（戻すと落ちる）
final class HomePlanEntryTests: XCTestCase {

    private let today = TripPlanText.date(fromYMD: "2026-12-11")!

    private func plan(_ id: String, start: String?, end: String? = nil) -> TripPlan {
        TripPlan(planId: id, title: "[\(id)]", startDate: start, endDate: end, createdAt: nil)
    }

    private func spot(_ slug: String, name: String) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(name)\",\"stage\":\"published\",\"region\":{\"prefecture\":\"京都府\"}}".utf8))
    }

    // MARK: - 先頭の旅行プランの札（どれを出すか）

    /// 読めなかった日は出さない（ホームは壊さない）。読んでいる間は骨組み
    func testFailedHidesAndLoadingShowsSkeleton() {
        XCTAssertNil(HomeTopCard.planCard(today: today, plans: [], load: .failed, wishCount: 3))
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [], load: .loading, wishCount: 3), .planEntry(.loading))
    }

    /// プランが無い: 行きたい場所があれば「作る」、無ければ「観光スポットを探す」
    func testNoPlanChoosesCreateOrExplore() {
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [], load: .loaded, wishCount: 6), .planEntry(.create(wishCount: 6)))
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [], load: .loaded, wishCount: 0), .planEntry(.explore))
        // 日付の無いプラン・終わったプランだけなら、作る札
        let past = plan("old", start: "2026-10-01", end: "2026-10-03")
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [plan("u", start: nil), past], load: .loaded, wishCount: 2),
                       .planEntry(.create(wishCount: 2)))
    }

    /// 🔴 日付のあるプランの出発前は、7日より先でも今の出発前の札（模型の「出発まで10日」）。前は7日より先だと札が無かった
    func testUpcomingPlanBeyondTheWeekStillLeads() {
        let far = plan("far", start: "2026-12-21")
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [far], load: .loaded, wishCount: 6),
                       .departure(plan: far, daysUntil: 10))
        // 近い方
        let near = plan("near", start: "2026-12-14")
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [far, near], load: .loaded, wishCount: 0),
                       .departure(plan: near, daysUntil: 3))
        // ほかの札（3枚の並び）の出発前は今までどおり7日まで
        XCTAssertNil(HomeTopCard.departure(today: today, plans: [far]))
    }

    /// 旅の最中は、出発の近いほかのプランより前（いま要るのは今日の日程）
    func testOnTripWinsOverAnUpcomingPlan() {
        let going = plan("going", start: "2026-12-10", end: "2026-12-12")
        let next = plan("next", start: "2026-12-12")
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [next, going], load: .loaded, wishCount: 0),
                       .onTrip(plan: going, dayNumber: 2))
    }

    // MARK: - 並び

    /// 🔴 旅行プランの札はいつも先頭。3枚の数に入れず、3枚の側の出発前・旅の途中は抜く（同じプランを2枚出さない）
    func testPlanCardAlwaysLeadsOutsideTheThree() {
        let p = plan("p", start: "2026-12-13")
        let all: [HomeTopCard.Choice] = [.departure(plan: p, daysUntil: 2),
                                         .bookReady(trip: TripBook.Trip(id: "t", place: "", start: Date(), end: Date(), photos: [])),
                                         .theme]
        for audience in [HomeTopCard.Audience.newcomer, .regular] {
            let lineup = HomeTopCard.lineup(all, audience: audience, plan: .departure(plan: p, daysUntil: 2))
            XCTAssertEqual(lineup.first?.slot, "departure", "\(audience) の先頭が旅行プランでない")
            XCTAssertEqual(lineup.filter { HomeTopCard.planSlots.contains($0.slot) }.count, 1, "\(audience) に旅行プランの札が2枚")
            XCTAssertTrue(lineup.contains(.theme), "\(audience) から今週のお題が押し出された")
            XCTAssertTrue(lineup.contains { $0.slot == "bookReady" }, "\(audience) の旅の一冊の枠を出発前の札が使っている")
            XCTAssertLessThanOrEqual(lineup.count - 1, HomeTopCard.maxCards)
        }
        let entry = HomeTopCard.lineup([.theme], audience: .regular, plan: .planEntry(.create(wishCount: 3)))
        XCTAssertEqual(entry.map(\.slot), ["planEntry", "theme"])
        // 未ログイン（札なし）は今までの並び
        XCTAssertEqual(HomeTopCard.lineup([.theme], audience: .guest, plan: nil), HomeTopCard.arrange([.theme], audience: .guest))
    }

    // MARK: - 言葉

    /// 模型の言葉のまま。中黒を使わない
    func testWordsFollowTheMock() {
        XCTAssertEqual(HomePlanEntryText.createTitle(6), L("行きたい場所 6か所", "6 places to go"))
        XCTAssertEqual(HomePlanEntryText.createAction, L("旅行プランを作る", "Make a trip plan"))
        XCTAssertEqual(HomePlanEntryText.exploreAction, L("観光スポットを探す", "Find spots"))
        XCTAssertNil(HomePlanEntryText.face(.loading))
        for entry in [HomeTopCard.PlanEntry.create(wishCount: 128), .explore, .loading] {
            let spoken = HomePlanEntryText.spoken(entry)
            XCTAssertFalse(spoken.contains("・") || spoken.contains("·"), spoken)
        }
        XCTAssertEqual(MyPageWishlistText.makeTrip, L("この中から旅行プランを作る", "Make a trip plan from these"))
    }

    // MARK: - 行きたい場所から作る（ホームの札とマイページの同じ行き先）

    /// 🔴 行きたい場所を全部選んでおく。台帳のスポットと撮影地の両方、作る流れの上限まで
    func testWishlistPlacesArePreselected() throws {
        let index = [try spot("fushimi", name: "伏見稲荷大社"), try spot("kifune", name: "貴船神社"), try spot("other", name: "ほか")]
        let place = DerivedSpot.Place(label: "兼六園", slug: "kenrokuen", photos: [], broader: [], categories: [],
                                      coords: Photo.Coords(lat: 36.56, lng: 136.66))
        let keys: Set<String> = [SavedSpotKey.official("fushimi"), SavedSpotKey.official("kifune"), "kenrokuen"]
        let picked = WishlistTripStart.places(wishlistKeys: keys, places: [place], index: index)
        XCTAssertEqual(Set(picked.map(\.name)), ["伏見稲荷大社", "貴船神社", LocationMatch.display("兼六園")])
        XCTAssertFalse(picked.contains { $0.name == "ほか" }, "行きたい場所でない場所が入った")
        // 上限より多いときは上限まで
        let many = try (0..<(TripPicker.pickMax + 5)).map { try spot("s\($0)", name: "場所\($0)") }
        let all = Set(many.map { SavedSpotKey.official($0.slug) })
        XCTAssertEqual(WishlistTripStart.places(wishlistKeys: all, places: [], index: many).count, TripPicker.pickMax)
        XCTAssertTrue(WishlistTripStart.places(wishlistKeys: [], places: [place], index: index).isEmpty)
    }

    // MARK: - 旅行プランの日程の ≡（12-02 の決定）

    /// 🔴 ≡ は「並べ替え」を押している間だけ。動かせる項目が1つ以下なら「並べ替え」も ≡ も出さない
    func testHandlesOnlyWhileReordering() {
        let two = [TripDay(items: [.spot(spotId: "a", note: nil)]), TripDay(items: [.location(slug: "b", note: nil)])]
        let one = [TripDay(items: [.spot(spotId: "a", note: nil)]), TripDay(items: [])]
        XCTAssertTrue(TripPlanEdit.canReorder(two))
        XCTAssertFalse(TripPlanEdit.canReorder(one))
        XCTAssertFalse(TripPlanEdit.showsHandles(reordering: false, days: two), "並べ替えていないのに ≡ が出る")
        XCTAssertTrue(TripPlanEdit.showsHandles(reordering: true, days: two))
        XCTAssertFalse(TripPlanEdit.showsHandles(reordering: true, days: one), "動かせないのに ≡ が出る")
        XCTAssertEqual(TripPlanEdit.reorderTitle(reordering: false), L("並べ替え", "Reorder"))
        XCTAssertEqual(TripPlanEdit.reorderTitle(reordering: true), L("完了", "Done"))
    }
}

/// 行きたい場所の見本（UI テストだけ）は、印が無ければ空（ふだんの利用者の行きたい場所に混ざらない）
final class WishlistPreviewSampleTests: XCTestCase {
    func testSampleIsEmptyWithoutTheFlag() {
        UserDefaults.standard.removeObject(forKey: "JPPreviewWishlist")
        XCTAssertEqual(PreviewSession.wishlistSample, [])
    }
}

/// マイページの留まった区分の札に、系統の上の端の効果（iOS 26）の入れ物が重ならない（札 #875・Mac run 2387、2399、2400 の数）
final class MyPagePinnedTabsEdgeTests: XCTestCase {
    func testMyPageHidesTheSystemTopScrollEdge() throws {
        let page = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        let scroll = try XCTUnwrap(page.range(of: ".refreshable { await reloadAll() }"))
        XCTAssertTrue(page[scroll.upperBound...].prefix(300).contains(".hidesSystemTopScrollEdge()"),
                      "マイページの縦の送りが系統の上の端の効果を出している（留まった札の上半分が押せない）")
        let scrim = try AppSources.code("Sources/JourneyPhoto/Features/Profile/TopBarScrim.swift")
        XCTAssertTrue(scrim.contains("self.scrollEdgeEffectHidden(true, for: .top)"))
    }
}
