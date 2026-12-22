import XCTest
@testable import JourneyPhoto

/// ほかの人の旅を同じ順で旅行プランにする（`TripRouteCopy`・2026-12-22）
final class TripRouteCopyTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!

    // MARK: - 材料

    private func photo(_ id: String, _ date: String, location: String? = nil, spotId: String? = nil,
                       audience: String? = nil, published: Bool? = nil, title: String? = nil) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "date": date, "userId": "other"]
        if let location { row["location"] = location }
        if let spotId { row["spotId"] = spotId }
        if let audience { row["audience"] = audience }
        if let published { row["published"] = published }
        if let title { row["title"] = ["ja": title] }
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func spot(_ id: String, _ name: String, lat: Double = 34.4, stage: String = "published") throws -> OfficialSpot {
        let json = #"{"spotId":"\#(id)","slug":"\#(id)","name":"\#(name)","stage":"\#(stage)","coords":{"lat":\#(lat),"lng":133.1},"region":{"prefecture":"広島県"}}"#
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private func route(_ photos: [Photo], shown: [Photo]? = nil, index: [OfficialSpot] = [],
                       links: SpotPhotoLinks = .empty) throws -> TripRouteCopy.Route {
        let trip = try XCTUnwrap(TripBook.trips(from: photos, timeZone: utc).first)
        return TripRouteCopy.route(of: trip, photos: shown ?? trip.photos, index: index, aliases: [:], links: links)
    }

    private func names(_ days: [[TripDraft.Place]]) -> [[String]] { days.map { $0.map(\.name) } }

    private func places(_ days: [[String]]) -> [[TripDraft.Place]] {
        days.map { $0.map { name in
            TripDraft.place(location: DerivedSpot.Place(label: name, slug: name, photos: [], broader: [], categories: [], coords: nil))
        } }
    }

    // MARK: - 道順

    /// 日の分け方、日の中の順、写真の無い日を一冊のまま写す。続けて同じ場所は1つ、間をはさんだ同じ場所は残す
    func testKeepsDaysAndOrder() throws {
        let made = try route([
            photo("1", "2026-10-10", location: "尾道"), photo("2", "2026-10-10", location: "尾道"),
            photo("3", "2026-10-10", location: "大山祇神社"), photo("4", "2026-10-10", location: "尾道"),
            photo("5", "2026-10-12", location: "亀老山展望公園"),
        ])
        XCTAssertEqual(names(made.days), [["尾道", "大山祇神社", "尾道"], [], ["亀老山展望公園"]])
        XCTAssertEqual(made.place, "尾道")
        XCTAssertEqual(made.unplacedPhotos, 0)
        XCTAssertNil(TripRouteCopy.notice(made))
    }

    /// 観光スポットは、本人が選んだ結び → 自動の結び → 撮影地の頭の語が同じ名前、の順で当てる。運営の下書きには結ばない
    func testFindsSpots() throws {
        let index = [try spot("sp_a", "千光寺"), try spot("sp_b", "大山祇神社"), try spot("sp_c", "亀老山展望公園"),
                     try spot("sp_d", "下書きの所", stage: "review")]
        let made = try route([
            photo("1", "2026-10-10", location: "尾道", spotId: "sp_a"),
            photo("2", "2026-10-10", location: "今治"),
            photo("3", "2026-10-11", location: "亀老山展望公園, 今治市"),
            photo("4", "2026-10-11", location: "耕三寺", spotId: "sp_d"),
        ], index: index, links: SpotPhotoLinks(links: ["2": "sp_b"]))
        XCTAssertEqual(names(made.days), [["千光寺", "大山祇神社"], ["亀老山展望公園", "耕三寺"]])
        XCTAssertEqual(made.stops.map(\.isSpot), [true, true, true, false])
    }

    /// みんなに公開された写真の場所だけを使う。ほかの範囲の写真は、あることも言わない（断りの枚数に数えない）
    func testUsesOnlyPublicPhotos() throws {
        let made = try route([
            photo("1", "2026-10-10", location: "尾道"), photo("2", "2026-10-10", location: "秘密の浜", audience: "followers"),
            photo("3", "2026-10-11", location: "自宅の近く", published: false), photo("4", "2026-10-11", location: "今治"),
            photo("5", "2026-10-11", audience: "closeFriends"),
        ])
        XCTAssertEqual(names(made.days), [["尾道"], ["今治"]])
        XCTAssertEqual(made.unplacedPhotos, 0)
        XCTAssertFalse(TripRouteCopy.hasNamedPlace([try photo("x", "2026-10-10", location: "浜", audience: "followers")]))
    }

    /// ブロックなどで落とした写真（渡した一覧に無いもの）は使わない
    func testUsesOnlyThePhotosItWasGiven() throws {
        let photos = [try photo("1", "2026-10-10", location: "尾道"), try photo("2", "2026-10-11", location: "今治")]
        XCTAssertTrue(try route(photos, shown: []).isEmpty)
        XCTAssertEqual(names(try route(photos, shown: [photos[1]]).days), [[], ["今治"]])
    }

    /// 場所の分からない写真は枚数を言う。1か所も無ければ空
    func testUnplacedPhotos() throws {
        let made = try route([photo("1", "2026-10-10", location: "尾道"), photo("2", "2026-10-10"), photo("3", "2026-10-10", location: "---")])
        XCTAssertEqual(made.unplacedPhotos, 2)
        XCTAssertEqual(TripRouteCopy.notice(made), "写真2枚は場所が分からないので入っていません")
        let none = [try photo("1", "2026-10-10"), try photo("2", "2026-10-10", location: " ")]
        XCTAssertTrue(try route(none).isEmpty)
        XCTAssertFalse(TripRouteCopy.hasNamedPlace(none))
    }

    /// 上限（40か所）で切り、切ったと言う
    func testCutsAtTheLimit() throws {
        let photos = try (0..<45).map { try photo(String(format: "%02d", $0), "2026-10-\(10 + $0 / 15)", location: "場所\($0)") }
        let made = try route(photos)
        XCTAssertEqual(made.stops.count, TripPicker.pickMax)
        XCTAssertEqual(made.stops.last?.name, "場所39")
        XCTAssertTrue(made.isCut)
        XCTAssertNotNil(TripRouteCopy.notice(made))
    }

    // MARK: - 日の数

    func testFittingKeepsOrder() {
        let days = places([["a", "b"], ["c"], [], ["d", "e", "f"]])
        XCTAssertEqual(names(TripRouteCopy.fitted(days, to: 5)), [["a", "b"], ["c"], [], ["d", "e", "f"], []])
        XCTAssertEqual(names(TripRouteCopy.fitted(days, to: 3)), [["a", "b"], ["c"], ["d", "e", "f"]])
        XCTAssertEqual(names(TripRouteCopy.fitted(days, to: 2)), [["a", "b", "c"], ["d", "e", "f"]])
        XCTAssertEqual(names(TripRouteCopy.fitted(places([["a"], ["a", "b"]]), to: 1)), [["a", "b"]], "つなぎ目の同じ場所は1つ")
    }

    /// 1日の上限を越えるまとめ方しか無ければ、均して切る。場所は落とさない
    func testFittingNeverOverfillsADay() {
        let days = places([(0..<18).map { "a\($0)" }, (0..<4).map { "b\($0)" }, (0..<18).map { "c\($0)" }])
        let two = TripRouteCopy.fitted(days, to: 2)
        XCTAssertEqual(two.map(\.count), [20, 20])
        XCTAssertEqual(two.flatMap { $0 }, days.flatMap { $0 })
        XCTAssertEqual(TripRouteCopy.fitted(days, to: 1).map(\.count), [20, 20], "1日に40か所は入らない")
    }

    /// 1日で上限を越える日は、日の数が足りていても分ける（サーバーが越えた分を黙って落とす）
    func testFittingSplitsADayOverTheLimit() {
        let long = (0..<25).map { "a\($0)" }
        let one = TripRouteCopy.fitted(places([long]), to: 1)
        XCTAssertEqual(one.map(\.count), [13, 12])
        let three = TripRouteCopy.fitted(places([["x"], long, ["y"]]), to: 3)
        XCTAssertTrue(three.allSatisfy { $0.count <= TripPlanService.itemsPerDayMax })
        XCTAssertEqual(three.count, 3)
        XCTAssertEqual(three.flatMap { $0.map(\.name) }, ["x"] + long + ["y"], "場所を落としている")
    }

    /// 日をまとめて見ている間に1つ外しても、元の日の分け方は残る
    func testRemovingKeepsTheOriginalDays() {
        let days = places([["a", "b"], ["b", "c"], ["a"]])
        let shown = TripRouteCopy.fitted(days, to: 1)
        XCTAssertEqual(names(shown), [["a", "b", "c", "a"]])
        XCTAssertEqual(names(TripRouteCopy.removing(day: 0, item: 2, shown: shown, from: days)), [["a", "b"], ["b"], ["a"]])
        XCTAssertEqual(names(TripRouteCopy.removing(day: 0, item: 3, shown: shown, from: days)), [["a", "b"], ["b", "c"], []],
                       "同じ名前の別の1つまで外している")
        XCTAssertEqual(names(TripRouteCopy.removing(day: 0, item: 1, shown: shown, from: days)), [["a"], ["c"], ["a"]],
                       "まとめた同じ場所が残って、もう一度出てくる")
        // 足した場所は元の並びに無い
        let added = [shown[0] + places([["z"]])[0]]
        XCTAssertEqual(names(TripRouteCopy.removing(day: 0, item: 4, shown: added, from: days)), names(days))
    }

    // MARK: - 日付と題

    /// 出発を押すと帰着も入り、続けて後ろの日を押すと帰着だけ変わる。もう一度押すと選び直し
    func testDateTaps() {
        let first = TripRouteCopy.tap(start: nil, end: nil, suggested: false, day: "2026-12-30", dayCount: 3)
        XCTAssertEqual(first.start, "2026-12-30")
        XCTAssertEqual(first.end, "2027-01-01")
        let second = TripRouteCopy.tap(start: first.start, end: first.end, suggested: first.suggested, day: "2026-12-31", dayCount: 3)
        XCTAssertEqual(second.start, "2026-12-30")
        XCTAssertEqual(second.end, "2026-12-31")
        let third = TripRouteCopy.tap(start: second.start, end: second.end, suggested: second.suggested, day: "2027-01-05", dayCount: 3)
        XCTAssertEqual(third.start, "2027-01-05")
        XCTAssertEqual(third.end, "2027-01-07")
        let earlier = TripRouteCopy.tap(start: third.start, end: third.end, suggested: third.suggested, day: "2027-01-02", dayCount: 3)
        XCTAssertEqual(earlier.end, "2027-01-04", "出発より前を押したら出発の選び直し")
    }

    func testTitle() {
        XCTAssertEqual(TripRouteCopy.title(place: "しまなみ海道", dayCount: 3), "しまなみ海道の3日")
        XCTAssertEqual(TripRouteCopy.title(place: "", dayCount: 2), "2日の旅")
        XCTAssertEqual(TripRouteCopy.title(place: "鎌倉", dayCount: 1), "鎌倉の日帰り旅")
    }

    // MARK: - 作る流れ

    /// 並べ直さず、日の数は一冊と同じで始まる。押した1つだけを外せる
    @MainActor
    func testCreateModelKeepsTheRoute() {
        let route = TripRouteCopy.Route(place: "しまなみ海道", days: places([["尾道", "因島"], ["今治", "尾道"]]),
                                        unplacedPhotos: 0, isCut: false)
        let model = TripCreateModel(route: route)
        XCTAssertEqual(model.count, 3)
        model.tap(day: "2026-12-26")
        XCTAssertEqual(model.end, "2026-12-27")
        XCTAssertEqual(names(model.days), [["尾道", "因島"], ["今治", "尾道"]])
        XCTAssertEqual(model.suggestedTitle, "しまなみ海道の2日")

        model.remove(day: 1, item: 1, from: model.days)
        XCTAssertEqual(names(model.days), [["尾道", "因島"], ["今治"]], "別の日の同じ場所は残す")
        model.remove(day: 0, item: 0, from: model.days)
        XCTAssertEqual(names(model.days), [["因島"], ["今治"]])
        XCTAssertEqual(model.count, 2)

        // 行き先の段で足した場所は最後の日へ
        model.add(places([["松山"]])[0][0])
        XCTAssertEqual(names(model.days), [["因島"], ["今治", "松山"]])
    }

    /// 間の場所を外して同じ場所が続いたら1つ
    @MainActor
    func testRemovingBetweenJoins() {
        let route = TripRouteCopy.Route(place: "", days: places([["a", "b", "a"]]), unplacedPhotos: 0, isCut: false)
        let model = TripCreateModel(route: route)
        model.undated = true
        model.remove(day: 0, item: 1, from: model.days)
        XCTAssertEqual(names(model.days), [["a"]])
    }

    /// ふだんの作る流れは今までどおり（1つ目で出発、2つ目で帰着）
    @MainActor
    func testOrdinaryFlowIsUnchanged() {
        let model = TripCreateModel(initial: places([["a", "b"]])[0])
        model.tap(day: "2026-12-26")
        XCTAssertNil(model.end)
        model.tap(day: "2026-12-28")
        XCTAssertEqual(model.end, "2026-12-28")
        XCTAssertFalse(model.isRoute)
    }
}
