import XCTest
@testable import JourneyPhoto

/// 行きたい場所の一覧と旅行プランをつなぐ決まり（`SavedSpotsTrip`）。
///
/// 選択の出し入れ、プランへ渡す場所、どのプランに入っているかの突き合わせ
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
        XCTAssertEqual(s.count, 2)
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
    }

    // MARK: - プランへの受け渡し

    /// 選んだ順のまま渡す。同じ場所は1度、プランに入れられない場所は落とす
    func testDraftPlacesKeepTheOrderAndDropUnusable() throws {
        let kyoto = try official("kiyomizu", 34.99, 135.78), osaka = place("osaka", 34.69, 135.50)
        let noSlug = SavedSpotsMap.item(DerivedSpot.Place(label: "x", slug: "", photos: [], broader: [],
                                                          categories: [], coords: Photo.Coords(lat: 1, lng: 1)))
        XCTAssertEqual(SavedSpotsTrip.draftPlaces([osaka, noSlug, kyoto, osaka]).map(\.item),
                       [.location(slug: "osaka", note: nil), .spot(spotId: "sp_kiyomizu", note: nil)])
        XCTAssertTrue(SavedSpotsTrip.draftPlaces([noSlug]).isEmpty)
    }

    /// 一覧のボタンも、場所のページと同じ「旅行プランに入れる」
    @MainActor
    func testAddLabel() {
        XCTAssertEqual(SavedSpotsTrip.addLabel(), SpotDetailParts.tripActionTitle)
        XCTAssertEqual(SavedSpotsTrip.addLabel(count: 3), "この3か所を旅行プランに入れる")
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
