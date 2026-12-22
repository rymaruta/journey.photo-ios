import XCTest
@testable import JourneyPhoto

/// 途中で寄れる所（`TripVia`）: 出す区間、選び方、増える時間の目安、入れる位置、上限、言葉
final class TripViaTests: XCTestCase {

    private let a = Photo.Coords(lat: 34, lng: 131)
    private let b = Photo.Coords(lat: 34, lng: 131.4)   // まっすぐ約 36.8km

    private func spot(_ id: String, _ lat: Double, _ lng: Double, category: String = "寺社", stage: String = "published",
                      country: String? = nil) throws -> OfficialSpot {
        let abroad = country.map { ",\"country\":\"\($0)\"" } ?? ""
        let json = """
        {"spotId":"\(id)","slug":"\(id)","name":"\(id)","stage":"\(stage)","category":"\(category)",
         "coords":{"lat":\(lat),"lng":\(lng)},"region":{"prefecture":"山口県","city":"美祢市"\(abroad)}}
        """
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private func leg(_ from: Photo.Coords? = nil, _ to: Photo.Coords? = nil, numbers: (Int, Int) = (1, 2),
                     countries: (String?, String?) = ("日本", "日本"), crossesDay: Bool = false) -> TripTravel.Leg {
        TripTravel.Leg(from: .init(name: "別府弁天池", coords: from ?? a, number: numbers.0, country: countries.0),
                       to: .init(name: "角島大橋", coords: to ?? b, number: numbers.1, country: countries.1), crossesDay: crossesDay)
    }

    private func item(_ id: String) -> TripItem { .spot(spotId: id, note: nil) }
    private func ids(_ days: [TripDay]?) -> [[String]]? {
        days?.map { $0.items.map { SavedSpotsTrip.itemKey($0).replacingOccurrences(of: "spot:", with: "") } }
    }
    private func car(_ minutes: Int) -> [TripTravel.Estimate] {
        [.init(mode: .automobile, seconds: minutes * 60), .init(mode: .transit, seconds: 5400)]
    }

    // MARK: - 出す区間

    func testConsidersOnlyLegsYouCanDriveThrough() {
        XCTAssertTrue(TripVia.considers(leg()))
        XCTAssertFalse(TripVia.considers(leg(crossesDay: true)), "前の日からの移動は間に宿がある")
        XCTAssertFalse(TripVia.considers(leg(a, Photo.Coords(lat: 34.01, lng: 131))), "歩ける近さ")
        XCTAssertFalse(TripVia.considers(leg(a, Photo.Coords(lat: 36, lng: 131))), "150km より遠い")
        XCTAssertFalse(TripVia.considers(leg(countries: ("日本", "韓国"))), "国をまたぐ長い移動")
        XCTAssertTrue(TripVia.considers(leg(countries: (nil, "日本"))), "撮影地は国が分からないだけ")
    }

    /// 車の見込みを聞き終えて返らなかった区間（船で渡る島など）には出さない。聞いている間と圏外は出す（後から行が増えない）
    func testOffersUntilCarTurnsOutImpossible() {
        XCTAssertTrue(TripVia.offers(leg(), estimates: [], settled: false))
        XCTAssertTrue(TripVia.offers(leg(), estimates: car(65), settled: true))
        XCTAssertFalse(TripVia.offers(leg(), estimates: [], settled: true))
        XCTAssertFalse(TripVia.offers(leg(), estimates: [.init(mode: .transit, seconds: 3600)], settled: true))
        XCTAssertFalse(TripVia.offers(leg(crossesDay: true), estimates: car(65), settled: true))
    }

    // MARK: - 選び方

    func testPicksTheSmallestDetoursFirst() throws {
        let spots = try [
            spot("far", 34.2, 131.2),                       // 遠回り 約21km
            spot("off", 34.06, 131.25), spot("mid", 34.02, 131.2),
            spot("nearA", 34, 131.02), spot("nearB", 34, 131.38),   // 両端のすぐそば
            spot("draft", 34.02, 131.2, stage: "review"),
            spot("mountain", 34.02, 131.2, category: "山岳"),
            spot("abroad", 34.02, 131.2, country: "韓国"),
            spot("used", 34.02, 131.2),
            spot("mid", 34.02, 131.2),                      // 同じ鍵の行
        ]
        let found = TripVia.candidates(for: leg(), in: spots, used: ["used"])
        XCTAssertEqual(found.map(\.spot.spotId), ["mid", "off"])
        XCTAssertEqual(found[0].detourKm, 0.26, accuracy: 0.02)
        XCTAssertEqual(found[1].detourKm, 2.46, accuracy: 0.02)
        XCTAssertEqual(TripVia.candidates(for: leg(crossesDay: true), in: spots, used: []), [])
    }

    func testShowsAtMostSix() throws {
        let many = try (0..<20).map { try spot(String(format: "s%02d", $0), 34 + Double($0) * 0.002, 131.2) }
        XCTAssertEqual(TripVia.candidates(for: leg(), in: many, used: []).map(\.spot.spotId),
                       ["s00", "s01", "s02", "s03", "s04", "s05"])
    }

    /// 探す材料: 探さない区間を落とし、入っている場所は全部の日から集める。寄れる所の無い区間は答えに入らない
    func testFindIsKeyedByLeg() throws {
        let empty = leg(Photo.Coords(lat: 40, lng: 140), Photo.Coords(lat: 40, lng: 140.4), numbers: (3, 4))
        let days = [TripDay(items: [item("x")]), TripDay(items: [item("used"), .location(slug: "hagi", note: nil)])]
        let key = TripVia.Key(legs: [leg(), leg(crossesDay: true), empty],
                              index: try [spot("mid", 34.02, 131.2), spot("used", 34.02, 131.2)], days: days)
        XCTAssertEqual(key.legs, [leg(), empty])
        XCTAssertEqual(key.used, ["x", "used"])
        XCTAssertEqual(TripVia.find(key).mapValues { $0.map(\.spot.spotId) }, [leg().key: ["mid"]])
    }

    // MARK: - 増える時間

    /// 行に出ている車の見込みと同じ速さで数える。返る前の近い区間は日程の時刻と同じ見積もり。遠い区間は返るまで言わない
    func testMinutesFollowTheCarEstimate() throws {
        let known = try XCTUnwrap(TripVia.minutesPerKm(leg(), estimates: car(65), settled: true))
        XCTAssertEqual(known, 65 / 36.81, accuracy: 0.01)
        let rough = try XCTUnwrap(TripVia.minutesPerKm(leg(), estimates: [], settled: false))
        XCTAssertEqual(rough, 2.6, accuracy: 0.001)
        XCTAssertEqual(TripTimes.roughDriveMinutes(km: 10), 26, accuracy: 0.001)
        let long = leg(a, Photo.Coords(lat: 34, lng: 132))   // 約 92km
        XCTAssertNil(TripVia.minutesPerKm(long, estimates: [], settled: false))
        XCTAssertNotNil(TripVia.minutesPerKm(long, estimates: car(120), settled: false))
        XCTAssertNil(TripVia.minutesPerKm(leg(), estimates: [], settled: true), "車で行けない区間")
        XCTAssertEqual(TripVia.extraMinutes(km: 7, minutesPerKm: 1.7), 12)
        XCTAssertEqual(TripVia.extraMinutes(km: 0.2, minutesPerKm: 1.7), 5, "座標が粗いので 5 分より短くは言わない")
    }

    // MARK: - 入れる

    private struct Plan {
        let days: [TripDay]
        let target: TripVia.Target
        let mid: OfficialSpot
        let east: OfficialSpot
        let coords: (TripItem) -> Photo.Coords?
    }

    /// 2日目に A → （座標の無い場所）→ B → C。A と B の間に mid と east（B 寄り）
    private func plan() throws -> Plan {
        let mid = try spot("mid", 34.02, 131.2), east = try spot("east", 34.04, 131.3)
        let known = ["A": a, "B": b, "mid": Photo.Coords(lat: 34.02, lng: 131.2), "east": Photo.Coords(lat: 34.04, lng: 131.3)]
        let items = [item("A"), item("unknown"), item("B"), item("C")]
        let between = leg(numbers: (2, 4))
        let target = try XCTUnwrap(TripVia.target(between, day: 1, items: items, numbers: [2, 3, 4, 5],
                                                  candidates: [.init(spot: mid, detourKm: 0.26), .init(spot: east, detourKm: 1.37)]))
        return Plan(days: [TripDay(items: [item("Z")]), TripDay(date: "2026-12-26", items: items)], target: target,
                    mid: mid, east: east) { value in
            if case .spot(let id, _) = value { return known[id] } else { return nil }
        }
    }

    func testInsertsBetweenTheTwoPlaces() throws {
        let p = try plan()
        XCTAssertEqual(p.target.from, 0)
        let one = try XCTUnwrap(TripVia.inserting(p.mid, target: p.target, in: p.days, coordsOf: p.coords))
        XCTAssertEqual(ids(one), [["Z"], ["A", "unknown", "mid", "B", "C"]])
        XCTAssertEqual(one[1].date, "2026-12-26")
        // もう1か所は、行ったり来たりにならない間へ（mid より B 寄りなので mid の後ろ）
        XCTAssertEqual(ids(TripVia.inserting(p.east, target: p.target, in: one, coordsOf: p.coords)),
                       [["Z"], ["A", "unknown", "mid", "east", "B", "C"]])
        let other = try XCTUnwrap(TripVia.inserting(p.east, target: p.target, in: p.days, coordsOf: p.coords))
        XCTAssertEqual(ids(TripVia.inserting(p.mid, target: p.target, in: other, coordsOf: p.coords)),
                       [["Z"], ["A", "unknown", "mid", "east", "B", "C"]], "入れる順番が逆でも同じ並び")
        // 取り消すと元のまま（「場所を足す」のシートと同じ戻し方）
        XCTAssertEqual(TripPlanSearch.undoing(item("mid"), day: 1, in: one), p.days)
        XCTAssertNil(TripVia.inserting(p.mid, target: p.target, in: one, coordsOf: p.coords), "二重に入れない")
    }

    /// いっぱいの日には入れない（シートはわけを出す）
    func testFullDayRefuses() throws {
        let p = try plan()
        var days = p.days
        while days[1].items.count < TripPlanService.itemsPerDayMax { days[1].items.append(item("f\(days[1].items.count)")) }
        XCTAssertNil(TripVia.inserting(p.mid, target: p.target, in: days, coordsOf: p.coords))
        XCTAssertEqual(TripPlanSearch.state(of: item("mid"), days: days, selectedDay: 1, addedHere: []), .full)
        XCTAssertTrue(TripVia.fullNote.contains("\(TripPlanService.itemsPerDayMax)"))
    }

    /// シートを開いている間に仲間が日程を変えた: 位置がずれても同じ区間を見つけ、どちらかが無くなれば入れない
    func testFollowsThePlanWhileTheSheetIsOpen() throws {
        let p = try plan()
        var shifted = p.days
        shifted[1].items.insert(item("new"), at: 0)
        XCTAssertEqual(ids(TripVia.inserting(p.mid, target: p.target, in: shifted, coordsOf: p.coords))?[1],
                       ["new", "A", "unknown", "mid", "B", "C"])
        var gone = p.days
        gone[1].items.removeAll { $0 == item("B") }
        XCTAssertNil(TripVia.span(p.target, in: gone))
        XCTAssertNil(TripVia.inserting(p.mid, target: p.target, in: gone, coordsOf: p.coords))
        XCTAssertNil(TripVia.span(p.target, in: [p.days[0]]), "日ごと無くなった")
        var reversed = p.days
        reversed[1].items = [item("B"), item("A")]
        XCTAssertNil(TripVia.span(p.target, in: reversed), "順番が逆になった")
    }

    /// 同じ2点を1日に2回通る日程では、押した方の区間に入れる
    func testRepeatedPlacesUseTheTappedLeg() throws {
        let p = try plan()
        let items = [item("A"), item("B"), item("A"), item("B")]
        let second = try XCTUnwrap(TripVia.target(leg(numbers: (3, 4)), day: 0, items: items, numbers: [1, 2, 3, 4],
                                                  candidates: p.target.candidates))
        XCTAssertEqual(ids(TripVia.inserting(p.mid, target: second, in: [TripDay(items: items)], coordsOf: p.coords)),
                       [["A", "B", "A", "mid", "B"]])
    }

    func testNoTargetWithoutCandidatesOrPlaces() throws {
        XCTAssertNil(TripVia.target(leg(), day: 0, items: [item("A"), item("B")], numbers: [1, 2], candidates: []))
        XCTAssertNil(TripVia.target(leg(numbers: (1, 9)), day: 0, items: [item("A"), item("B")], numbers: [1, 2],
                                    candidates: [.init(spot: try spot("mid", 34.02, 131.2), detourKm: 1)]))
    }

    /// 行の順番は開いたときのまま。入れた所の数字は変えず、残りは今の日程で数え直す
    func testRowsKeepTheirOrder() throws {
        let p = try plan()
        let before = TripVia.rows(p.target, in: p.days, minutesPerKm: 10, coordsOf: p.coords)
        XCTAssertEqual(before.map(\.id), ["mid", "east"])
        XCTAssertEqual(before.map(\.extra), [5, 14])
        let one = try XCTUnwrap(TripVia.inserting(p.mid, target: p.target, in: p.days, coordsOf: p.coords))
        let after = TripVia.rows(p.target, in: one, minutesPerKm: 10, coordsOf: p.coords)
        XCTAssertEqual(after.map(\.id), ["mid", "east"])
        XCTAssertEqual(after.map(\.extra), [5, 11])
        XCTAssertEqual(TripVia.rows(p.target, in: p.days, minutesPerKm: nil, coordsOf: p.coords).map(\.extra), [nil, nil])
    }

    // MARK: - 位置を決めて入れる（`TripPlanEdit.adding`）

    func testAddingAtAPosition() {
        let days = [TripDay(items: [item("a"), item("b")])]
        XCTAssertEqual(ids(TripPlanEdit.adding(item("x"), to: days, day: 0, at: 1)), [["a", "x", "b"]])
        XCTAssertEqual(ids(TripPlanEdit.adding(item("x"), to: days, day: 0)), [["a", "b", "x"]])
        XCTAssertEqual(ids(TripPlanEdit.adding(item("x"), to: days, day: 0, at: .max)), [["a", "b", "x"]])
        XCTAssertEqual(ids(TripPlanEdit.adding(item("x"), to: days, day: 0, at: -1)), [["x", "a", "b"]])
    }

    // MARK: - 言葉

    func testWording() throws {
        XCTAssertEqual(TripVia.linkLabel(3), L("途中に3か所", "3 places on the way"))
        XCTAssertEqual(TripVia.linkSpoken(leg(), count: 3),
                       L("別府弁天池から角島大橋の途中で寄れる所、3か所", "3 places on the way from 別府弁天池 to 角島大橋"))
        XCTAssertEqual(TripVia.lead(leg()), L("別府弁天池から角島大橋まで。遠回りの少ない順", "別府弁天池 to 角島大橋, smallest detour first"))
        XCTAssertEqual(TripVia.extraLabel(8), L("＋8分", "+8 min"))
        XCTAssertEqual(TripVia.extraLabel(65), L("＋1時間5分", "+1 h 5 min"))
        let row = TripVia.Row(spot: try spot("秋芳洞", 34.2, 131.3), extra: 8)
        XCTAssertEqual(TripVia.spoken(row), L("秋芳洞、山口県\u{2002}美祢市、寄ると約8分増えます", "秋芳洞, 山口県\u{2002}美祢市, adds about 8 min"))
    }
}
