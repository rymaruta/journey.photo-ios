import XCTest
@testable import JourneyPhoto

/// 「行きたい場所」の地図から旅行プランを作る（`SavedSpotsTrip`）。
///
/// 選択の出し入れ・近い順の案（同じ座標・1件・日付変更線の付近）・プランへ渡す中身・
/// どのプランに入っているかの突き合わせ
final class SavedSpotsTripTests: XCTestCase {

    private func spot(_ slug: String, name: String, coords: (Double, Double)?,
                      prefecture: String = "京都府") throws -> OfficialSpot {
        let c = coords.map { ",\"coords\":{\"lat\":\($0.0),\"lng\":\($0.1)}" } ?? ""
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(name)\",\"stage\":\"published\",\"region\":{\"prefecture\":\"\(prefecture)\"}\(c)}".utf8))
    }

    private func official(_ slug: String, _ lat: Double, _ lng: Double,
                          prefecture: String = "京都府") throws -> SavedSpotsMap.Item {
        let rows = OfficialWishlist.rows(keys: ["SPOT-\(slug)"],
                                         index: [try spot(slug, name: slug, coords: (lat, lng), prefecture: prefecture)])
        return SavedSpotsMap.item(try XCTUnwrap(rows.first))
    }

    private func place(_ slug: String, _ lat: Double, _ lng: Double) -> SavedSpotsMap.Item {
        SavedSpotsMap.item(DerivedSpot.Place(label: slug.capitalized, slug: slug, photos: [], broader: [],
                                             categories: [], coords: Photo.Coords(lat: lat, lng: lng)))
    }

    // MARK: - 選択の出し入れ

    /// 押すと入り、押し直すと外れる。押した順を覚える
    func testToggleAddsAndRemovesInOrder() {
        var s = SavedSpotsTrip.Selection()
        XCTAssertTrue(s.isEmpty)
        XCTAssertTrue(s.toggle("a"))
        XCTAssertTrue(s.toggle("b"))
        XCTAssertTrue(s.toggle("c"))
        XCTAssertEqual(s.keys, ["a", "b", "c"])
        XCTAssertTrue(s.toggle("b"), "押し直すと外れる")
        XCTAssertEqual(s.keys, ["a", "c"])
        XCTAssertFalse(s.contains("b"))
        s.remove("a")
        XCTAssertEqual(s.keys, ["c"])
        XCTAssertEqual(s.count, 1)
    }

    /// 上限を越えては足さない（外すのはできる）
    func testToggleStopsAtTheLimit() {
        var s = SavedSpotsTrip.Selection()
        for i in 0..<SavedSpotsTrip.selectMax { XCTAssertTrue(s.toggle("k\(i)")) }
        XCTAssertFalse(s.toggle("over"))
        XCTAssertEqual(s.count, SavedSpotsTrip.selectMax)
        XCTAssertTrue(s.toggle("k0"), "上限でも外せる")
        XCTAssertTrue(s.toggle("over"))
    }

    /// 地図に無い鍵（開いている間に外れたもの）は数えない
    func testSelectionItemsDropMissingKeys() {
        let a = place("a", 35, 135)
        var s = SavedSpotsTrip.Selection()
        s.toggle("gone")
        s.toggle("a")
        XCTAssertEqual(s.items(in: [a]).map(\.key), ["a"])
    }

    /// シートを開いている間に行きたいを外した場所は、選びからも落とす（番号と数を詰める）
    func testKeepDropsUnlistedKeysAndRenumbers() {
        var s = SavedSpotsTrip.Selection()
        s.toggle("a")
        s.toggle("gone")
        s.toggle("b")
        s.keep(only: ["b", "a", "c"])
        XCTAssertEqual(s.keys, ["a", "b"])
        XCTAssertEqual(s.number(of: "b"), 2)
    }

    /// 選べるのはプランに入れる鍵があるものだけ（スラッグの無い撮影地は選べない）
    func testCanSelect() throws {
        XCTAssertTrue(SavedSpotsTrip.canSelect(try official("a", 35, 135)))
        XCTAssertTrue(SavedSpotsTrip.canSelect(place("kyoto", 35, 135)))
        let noSlug = SavedSpotsMap.item(DerivedSpot.Place(label: "名前だけ", slug: "", photos: [], broader: [],
                                                          categories: [], coords: Photo.Coords(lat: 1, lng: 1)))
        XCTAssertFalse(SavedSpotsTrip.canSelect(noSlug))
        let unknown = SavedSpotsMap.item(OfficialWishlist.rows(keys: ["SPOT-gone"], index: [])[0])
        XCTAssertFalse(SavedSpotsTrip.canSelect(unknown), "索引に無いスポットは spotId が無い")
    }

    /// `SPOT-` で始まるスラッグの撮影地は `.location` にしない（スポットの鍵と混ぜない・`SavedSpotKey`）
    func testPlaceWithOfficialLookingSlugIsNotSelectable() {
        let odd = SavedSpotsMap.item(DerivedSpot.Place(label: "紛らわしい", slug: "SPOT-kiyomizu", photos: [],
                                                       broader: [], categories: [],
                                                       coords: Photo.Coords(lat: 35, lng: 135)))
        XCTAssertNil(SavedSpotsTrip.tripItem(odd))
        XCTAssertFalse(SavedSpotsTrip.canSelect(odd))
        XCTAssertNil(SavedSpotsTrip.draft([odd]))
    }

    // MARK: - ピンを押す（2026-12-11・札 #875 の案7）

    /// 押すと選び、同時にその場所の札を出す。番号は選んだ順。押す回数は増やさない:
    /// 開くのは「ピン、開く」の2回、3か所でプランを作るのは「ピン3、作る」の4回
    func testTapSelectsAndShowsTheCard() throws {
        let a = try official("a", 35, 135), b = try official("b", 35.1, 135.1), c = place("c", 35.2, 135.2)
        var tap = SavedSpotsTrip.tap(a, selection: .init(), focused: nil)
        XCTAssertEqual(tap.selection.keys, ["SPOT-a"])
        XCTAssertEqual(tap.focused, "SPOT-a", "1回押したのに札が出ない（開くまで2回で済まない）")
        XCTAssertFalse(tap.hitLimit)
        tap = SavedSpotsTrip.tap(b, selection: tap.selection, focused: tap.focused)
        tap = SavedSpotsTrip.tap(c, selection: tap.selection, focused: tap.focused)
        XCTAssertEqual(tap.selection.keys, ["SPOT-a", "SPOT-b", "c"], "3回押して3か所選べない（作るまで4回で済まない）")
        XCTAssertEqual(tap.focused, "c", "札は最後に押した場所")
        XCTAssertEqual(tap.selection.number(of: "SPOT-a"), 1)
        XCTAssertEqual(tap.selection.number(of: "c"), 3)
        XCTAssertNil(tap.selection.number(of: "SPOT-x"))
    }

    /// 押し直すと外れる。札がその場所なら、残りの最後に選んだ場所へ移す（無ければ下ろす）。ほかの場所の札はそのまま
    func testTapAgainDeselectsAndMovesTheCard() throws {
        let a = try official("a", 35, 135), b = try official("b", 35.1, 135.1)
        var tap = SavedSpotsTrip.tap(a, selection: .init(), focused: nil)
        tap = SavedSpotsTrip.tap(b, selection: tap.selection, focused: tap.focused)
        let afterB = SavedSpotsTrip.tap(b, selection: tap.selection, focused: tap.focused)
        XCTAssertEqual(afterB.selection.keys, ["SPOT-a"])
        XCTAssertEqual(afterB.focused, "SPOT-a", "外したのに札が外した場所のまま")
        let afterA = SavedSpotsTrip.tap(a, selection: tap.selection, focused: "SPOT-b")
        XCTAssertEqual(afterA.focused, "SPOT-b", "見ている札を、別の場所を外しただけで替えた")
        let none = SavedSpotsTrip.tap(a, selection: afterB.selection, focused: afterB.focused)
        XCTAssertTrue(none.selection.isEmpty)
        XCTAssertNil(none.focused, "何も選んでいないのに札が残る")
    }

    /// 選べない場所（プランに入れる鍵が無い）は選ばずに札だけ出す
    func testUnselectablePinOnlyShowsTheCard() throws {
        let a = try official("a", 35, 135)
        let noSlug = SavedSpotsMap.item(DerivedSpot.Place(label: "名前だけ", slug: "", photos: [], broader: [],
                                                          categories: [], coords: Photo.Coords(lat: 1, lng: 1)))
        let picked = SavedSpotsTrip.tap(a, selection: .init(), focused: nil)
        let tap = SavedSpotsTrip.tap(noSlug, selection: picked.selection, focused: picked.focused)
        XCTAssertEqual(tap.selection, picked.selection, "選べない場所を選んだ")
        XCTAssertEqual(tap.focused, noSlug.key)
    }

    /// 上限のときは選ばずに札だけ出す（知らせも出す）。前は札も変えず、押したのに何も起きないように見えた
    func testTapAtTheLimitShowsTheCardWithoutSelecting() throws {
        var full = SavedSpotsTrip.Selection()
        for i in 0..<SavedSpotsTrip.selectMax { full.toggle("k\(i)") }
        let tap = SavedSpotsTrip.tap(try official("over", 35, 135), selection: full, focused: "k3")
        XCTAssertTrue(tap.hitLimit)
        XCTAssertEqual(tap.selection, full, "上限を越えて選んだ")
        XCTAssertEqual(tap.focused, "SPOT-over", "上限のとき、押した場所の札が出ない")
    }

    /// 札の並びの1行（「1. A、2. B」）と、押すと選んだ順に札を替える
    func testOrderLineAndNextFocus() throws {
        let a = try official("a", 35, 135), b = try official("b", 35.1, 135.1), c = place("c", 35.2, 135.2)
        var s = SavedSpotsTrip.Selection()
        s.toggle(a.key); s.toggle(b.key); s.toggle(c.key)
        XCTAssertEqual(SavedSpotsTrip.orderLine(s.items(in: [c, b, a])), L("1. a、2. b、3. C", "1. a, 2. b, 3. C"),
                       "並びが選んだ順でない")
        XCTAssertEqual(SavedSpotsTrip.nextFocus(after: "SPOT-a", in: s), "SPOT-b")
        XCTAssertEqual(SavedSpotsTrip.nextFocus(after: "c", in: s), "SPOT-a", "最後から最初へ回らない")
        XCTAssertEqual(SavedSpotsTrip.nextFocus(after: "not-selected", in: s), "SPOT-a")
        XCTAssertEqual(SavedSpotsTrip.nextFocus(after: nil, in: s), "SPOT-a")
        XCTAssertNil(SavedSpotsTrip.nextFocus(after: "SPOT-a", in: .init()))
    }

    // MARK: - プランへの受け渡し

    /// 中身: 作る流れと同じ割り振り（地域で束ねる → 近い順 → 日へ）の `TripItem`・日付なし・題は地域から。
    /// 🔴 2026-11-10（札 #521）: 以前は近い順に並べて全部1日目だった。日付を決めない下書きは
    /// **地域を1日に混ぜない**（`TripPicker.days`）ので、京都・奈良・撮影地は3日に分かれる
    func testDraftUsesTheSameAllocationAsTheCreateFlow() throws {
        let kyoto = try official("kiyomizu", 34.99, 135.78)
        let nara = try official("todaiji", 34.69, 135.84, prefecture: "奈良県")
        let osaka = place("osaka", 34.69, 135.50)
        // 選んだ順: 清水寺・大阪・東大寺 → 地域の順: 京都府（最初に選んだ）→ 奈良県（清水寺から約 34km）→ 撮影地（約 42km）
        let draft = try XCTUnwrap(SavedSpotsTrip.draft([kyoto, osaka, nara]))
        XCTAssertNil(draft.days[0].date, "日付は作る流れの日付の段・日程の画面で入れる（送らない）")
        XCTAssertEqual(draft.days.map(\.items), [
            [.spot(spotId: "sp_kiyomizu", note: nil)],
            [.spot(spotId: "sp_todaiji", note: nil)],
            [.location(slug: "osaka", note: nil)],
        ])
        XCTAssertEqual(draft.title, "京都府、奈良県の旅")
        // 作る流れの割り振りと同じ答え
        let places = SavedSpotsTrip.draftPlaces([kyoto, osaka, nara])
        XCTAssertEqual(TripDraft.tripDays(TripDraft.plan(places, dayCount: nil)), draft.days)
    }

    /// 撮影地だけなら地域が無いので「行きたい場所の旅」
    func testDraftTitleFallsBackWithoutRegions() throws {
        let draft = try XCTUnwrap(SavedSpotsTrip.draft([place("a", 1, 1)]))
        XCTAssertEqual(draft.title, "行きたい場所の旅")
        XCTAssertEqual(draft.days[0].items, [.location(slug: "a", note: nil)])
    }

    /// 25 か所の撮影地: 1日 4 か所前後に均す（以前は 20・5）。上限を越えず、場所は落とさない
    func testDraftSpreadsAboutFourADayWithinTheServerLimit() throws {
        let items = (0..<25).map { place("p\($0)", 35 + Double($0) * 0.01, 135) }
        let draft = try XCTUnwrap(SavedSpotsTrip.draft(items))
        XCTAssertEqual(draft.days.map(\.items.count), [4, 4, 4, 4, 3, 3, 3])
        XCTAssertTrue(draft.days.allSatisfy { $0.items.count <= TripPlanService.itemsPerDayMax })
        XCTAssertEqual(draft.days.flatMap(\.items).count, 25)
    }

    /// 入れられる場所が無ければ作らない
    func testDraftIsNilWithoutUsableItems() {
        let noSlug = SavedSpotsMap.item(DerivedSpot.Place(label: "x", slug: "", photos: [], broader: [],
                                                          categories: [], coords: Photo.Coords(lat: 1, lng: 1)))
        XCTAssertNil(SavedSpotsTrip.draft([noSlug]))
        XCTAssertNil(SavedSpotsTrip.draft([]))
    }

    func testCreateLabel() {
        XCTAssertEqual(SavedSpotsTrip.createLabel(count: 3), "この3か所で旅行プランを作る")
    }

    // MARK: - どのプランに入っているか

    func testMembershipMatchesPlans() throws {
        let kyoto = try official("kiyomizu", 34.99, 135.78)
        let osaka = place("osaka", 34.69, 135.50)
        let other = place("nara", 34.68, 135.80)
        let plans = [
            TripPlan(planId: "p1", title: "関西の旅", days: [
                TripDay(items: [.spot(spotId: "sp_kiyomizu", note: nil), .location(slug: "osaka", note: "朝")]),
                TripDay(items: [.spot(spotId: "sp_kiyomizu", note: nil)]),   // 同じプランに2度でも1度
            ]),
            TripPlan(planId: "p2", title: "", days: [TripDay(items: [.spot(spotId: "sp_kiyomizu", note: nil)])]),
        ]
        let m = SavedSpotsTrip.membership(plans)
        XCTAssertEqual(SavedSpotsTrip.plans(containing: kyoto, in: m), ["関西の旅", "無題のプラン"])
        XCTAssertEqual(SavedSpotsTrip.plans(containing: osaka, in: m), ["関西の旅"], "ひとことが付いていても同じ場所")
        XCTAssertEqual(SavedSpotsTrip.plans(containing: other, in: m), [])
        XCTAssertEqual(SavedSpotsTrip.membershipPhrase(["関西の旅"]), "旅行プラン「関西の旅」に入っています")
        XCTAssertEqual(SavedSpotsTrip.membershipPhrase(["a", "b"]), "旅行プラン2件に入っています")
        XCTAssertNil(SavedSpotsTrip.membershipPhrase([]))
    }
}
