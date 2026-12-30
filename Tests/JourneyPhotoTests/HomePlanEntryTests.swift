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
        // 行きたい場所をまだ数えていなければ骨組み（0 と言い切らない）
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [], load: .loaded, wishCount: nil), .planEntry(.loading))
    }

    /// 🔴 日付の無いプランがある人には「作る」を出さない。1つならそのプラン、いくつかなら一覧を開く札。
    /// 過ぎた旅のプランは数えない（次の旅を作る入口を隠さない）
    func testUndatedPlansOpenInsteadOfCreate() {
        let undated = plan("u", start: nil)
        let undated2 = plan("u2", start: nil)
        let past = plan("old", start: "2026-10-01", end: "2026-10-03")
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [undated], load: .loaded, wishCount: 5),
                       .planEntry(.existing(plan: undated, count: 1)))
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [undated, past], load: .loaded, wishCount: 5),
                       .planEntry(.existing(plan: undated, count: 1)), "過ぎた旅まで数えている")
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [undated, undated2], load: .loaded, wishCount: 0),
                       .planEntry(.existing(plan: nil, count: 2)))
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [past], load: .loaded, wishCount: 5),
                       .planEntry(.create(wishCount: 5)), "過ぎた旅だけの人に作る入口が出ない")
        XCTAssertEqual(HomeTopCard.planCard(today: today, plans: [past], load: .loaded, wishCount: 0), .planEntry(.explore))
        XCTAssertEqual(HomePlanEntryText.existingTitle(plan: undated, count: 1), "[u]")
        XCTAssertEqual(HomePlanEntryText.existingLine(plan: undated), L("日付はまだ決めていません", "No dates yet"))
        XCTAssertEqual(HomePlanEntryText.existingAction(plan: nil), L("一覧を開く", "Open the list"))
        XCTAssertEqual(HomePlanEntryText.existingTitle(plan: nil, count: 2), L("旅行プラン 2件", "2 trip plans"))
    }

    /// 🔴 行きたい場所の数は、公開の写真を全部読めてから数える。人が替わったら数え直すまで出さない（配線を見る）
    func testWishCountWaitsForTheWholeFeed() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/HomeTopCardView.swift")
        XCTAssertTrue(view.contains("guard spotsTried || !spots.isEmpty, inviteCensus.known else { return }"),
                      "途中の一覧で行きたい場所を数えている")
        let change = try XCTUnwrap(view.range(of: ".onChange(of: auth.userId) { _, userId in"))
        XCTAssertTrue(view[change.upperBound...].prefix(200).contains("wishPlaceCount = nil"), "人が替わっても前の人の数を出す")
        // ≡ の点は、いまの人の中身だけで決める
        let header = try AppSources.code("Sources/JourneyPhoto/Features/Common/AppHeader.swift")
        XCTAssertTrue(header.contains("auth.userId.flatMap { trunkEntry.state(for: $0) }?.pocket"))
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
        XCTAssertTrue(menu.contains("let pocket = trunkEntry.state(for: userId)?.pocket"))
    }

    /// 🔴 読み込みの状態（`HomeTopCardView` の配線の元）: 札に入れ終えるまでは骨組み、一度も読めずに失敗したら出さない、
    /// 一度入れたら読み直しの失敗では消さない
    func testPlanLoadFollowsWhatIsShown() {
        XCTAssertEqual(HomeTopCard.planLoad(me: "me", shownOwner: nil, failed: false), .loading,
                       "取れても札に入れる前に「作る」を出している")
        XCTAssertEqual(HomeTopCard.planLoad(me: "me", shownOwner: "me", failed: false), .loaded)
        XCTAssertEqual(HomeTopCard.planLoad(me: "me", shownOwner: "me", failed: true), .loaded, "読み直しの失敗で札が消える")
        XCTAssertEqual(HomeTopCard.planLoad(me: "me", shownOwner: nil, failed: true), .failed)
        XCTAssertEqual(HomeTopCard.planLoad(me: "me", shownOwner: "other", failed: false), .loading, "前の人のプランで札を出す")
        XCTAssertEqual(HomeTopCard.planLoad(me: nil, shownOwner: nil, failed: false), .loading)
        let view = try? AppSources.code("Sources/JourneyPhoto/Features/Gallery/HomeTopCardView.swift")
        XCTAssertTrue(view?.contains("HomeTopCard.planLoad(me: auth.userId, shownOwner: plansShownOwner, failed: plansFailed)") ?? false)
        XCTAssertTrue(view?.contains("plansShownOwner = plansOwner") ?? false, "札に入れたときに持ち主を書いていない")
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
        // 🔴 先頭が「観光スポットを探す」の日は、払う入口（同じ画面）を3枚の側から抜く
        let explore = HomeTopCard.lineup([.swipe(cover: nil), .theme], audience: .newcomer, plan: .planEntry(.explore))
        XCTAssertEqual(explore.map(\.slot), ["planEntry", "theme"], "同じ払う画面へ行く札が2枚並ぶ")
        let create = HomeTopCard.lineup([.swipe(cover: nil), .theme], audience: .newcomer, plan: .planEntry(.create(wishCount: 2)))
        XCTAssertTrue(create.contains { $0.slot == "spotSwipe" }, "作る札の日に払う入口まで抜いた")
        // 未ログイン（札なし）は今までの並び
        XCTAssertEqual(HomeTopCard.lineup([.theme], audience: .guest, plan: nil), HomeTopCard.arrange([.theme], audience: .guest))
    }

    // MARK: - 言葉

    /// 模型の言葉のまま。中黒を使わない
    func testWordsFollowTheMock() throws {
        XCTAssertEqual(HomePlanEntryText.createTitle(6), L("行きたい場所 6か所", "6 places to go"))
        XCTAssertEqual(HomePlanEntryText.createAction, L("旅行プランを作る", "Make a trip plan"))
        XCTAssertEqual(HomePlanEntryText.exploreAction, L("観光スポットを探す", "Find spots"))
        XCTAssertNil(HomePlanEntryText.face(.loading))
        for entry in [HomeTopCard.PlanEntry.create(wishCount: 128), .explore, .loading] {
            let spoken = HomePlanEntryText.spoken(entry)
            XCTAssertFalse(spoken.contains("・") || spoken.contains("·"), spoken)
        }
        XCTAssertEqual(MyPageWishlistText.makeTrip, L("この中から旅行プランを作る", "Make a trip plan from these"))
        // 🔴 トランクの入口はメニューへ移した。手持ちがいっぱいの知らせもメニューを案内する
        XCTAssertTrue(TrunkText.fullNotice.contains(L("メニューの「旅のトランク」", "Travel trunk in the menu")), TrunkText.fullNotice)
        XCTAssertFalse(TrunkText.fullNotice.contains(L("マイページ", "My Page")), "トランクの入口をマイページと案内している")
        // 「新しくなったこと」も今の入口を案内する（アプリの中で見られる）
        let news = WhatsNew.decode(try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json"))
        let trunk = try XCTUnwrap(news.flatMap(\.items).first { $0.title.ja == "旅のトランク" })
        XCTAssertTrue(trunk.detail.ja.contains("右上の ≡ のメニュー"), trunk.detail.ja)
        XCTAssertNil(trunk.destination, "マイページにトランクの入口は無い")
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
        // 🔴 札の数は作る流れと同じ数え方（引けない鍵は数えない）。上限を超えたら日付の段に1行
        XCTAssertEqual(WishlistTripStart.count(wishlistKeys: keys.union([SavedSpotKey.official("unknown")]), places: [place],
                                               index: index), 3, "引けない鍵まで数えている")
        XCTAssertEqual(WishlistTripStart.count(wishlistKeys: all, places: [], index: many), TripPicker.pickMax + 5)
        XCTAssertNil(WishlistTripStart.overflowNotice(total: TripPicker.pickMax))
        XCTAssertEqual(WishlistTripStart.overflowNotice(total: TripPicker.pickMax + 1),
                       L("40か所を選びました。ほかは「行き先を選ぶ」で選べます", "40 places picked. You can choose others in Choose places."))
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
        // 🔴 動かせる項目が1つ以下になったら「並べ替え」を終える（「完了」だけが残らない）
        XCTAssertTrue(TripPlanEdit.keepsReordering(true, days: two))
        XCTAssertFalse(TripPlanEdit.keepsReordering(true, days: one), "動かせないのに並べ替えのまま")
        XCTAssertFalse(TripPlanEdit.keepsReordering(false, days: two))
    }
}

/// 行きたい場所の見本（UI テストだけ）は、印が無ければ空（ふだんの利用者の行きたい場所に混ざらない）
final class WishlistPreviewSampleTests: XCTestCase {
    func testSampleIsEmptyWithoutTheFlag() {
        UserDefaults.standard.removeObject(forKey: "JPPreviewWishlist")
        XCTAssertEqual(PreviewSession.wishlistSample, [])
    }
}
