import XCTest
@testable import JourneyPhoto

/// 地図を指で囲んで行き先を選ぶ（`TripMapLasso`・`TripMapPickModel`・2026-12-22）
final class TripMapLassoTests: XCTestCase {

    // MARK: - 材料

    private func spot(_ id: String, lat: Double?, lng: Double?, stage: String = "published", country: String? = nil,
                      photo: Bool = false) throws -> OfficialSpot {
        var row: [String: Any] = ["spotId": id, "slug": id, "name": id, "stage": stage]
        if let lat, let lng { row["coords"] = ["lat": lat, "lng": lng] }
        if let country { row["region"] = ["country": country] }
        if photo { row["image"] = ["url": "https://x/\(id).jpg", "author": "a", "license": "CC0"] }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func dot(_ id: String, _ lat: Double, _ lng: Double, photo: Bool = false) throws -> TripMapLasso.Dot {
        try XCTUnwrap(TripMapLasso.dots([spot(id, lat: lat, lng: lng, photo: photo)]).first)
    }

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    /// 経度と緯度の四角の輪
    private func box(lng: ClosedRange<CGFloat>, lat: ClosedRange<CGFloat>) -> [CGPoint] {
        [p(lng.lowerBound, lat.lowerBound), p(lng.upperBound, lat.lowerBound),
         p(lng.upperBound, lat.upperBound), p(lng.lowerBound, lat.upperBound)]
    }

    private func wish(_ id: String) -> String { SavedSpotKey.official(id) }

    // MARK: - 置く点

    func testDotsAreJapanesePublishedSpotsWithCoordinates() throws {
        let dots = TripMapLasso.dots([
            try spot("a", lat: 37, lng: 137), try spot("draft", lat: 37, lng: 137, stage: "review"),
            try spot("paris", lat: 48.8, lng: 2.3, country: "フランス"), try spot("nowhere", lat: nil, lng: nil),
        ])
        XCTAssertEqual(dots.map(\.place.name), ["a"])
    }

    // MARK: - 指の跡

    func testStrokeKinds() {
        XCTAssertEqual(TripMapLasso.kind(of: []), .tap)
        XCTAssertEqual(TripMapLasso.kind(of: [p(100, 100), p(104, 103)]), .tap)
        XCTAssertEqual(TripMapLasso.kind(of: [p(0, 0), p(30, 0), p(30, 30), p(0, 30)]), .tooSmall)
        XCTAssertEqual(TripMapLasso.kind(of: [p(0, 0), p(300, 0)]), .tooSmall, "2点では輪にならない")
        XCTAssertEqual(TripMapLasso.kind(of: [p(0, 0), p(60, 0), p(60, 60), p(0, 60)]), .loop)
    }

    func testStrokeSkipsTinySteps() {
        XCTAssertTrue(TripMapLasso.extends([], with: p(0, 0)))
        XCTAssertFalse(TripMapLasso.extends([p(0, 0)], with: p(2, 2)))
        XCTAssertTrue(TripMapLasso.extends([p(0, 0)], with: p(4, 0)))
    }

    // MARK: - 中か外か

    /// 閉じていない輪も始まりとつないで見る。向きは問わない
    func testInsideASimpleLoop() {
        let loop = [p(0, 0), p(10, 0), p(10, 10), p(0, 10)]
        for ring in [loop, loop.reversed()] {
            XCTAssertTrue(TripMapLasso.contains(p(5, 5), in: ring))
            XCTAssertTrue(TripMapLasso.contains(p(1, 5), in: ring), "閉じる辺の近く")
            XCTAssertFalse(TripMapLasso.contains(p(15, 5), in: ring))
            XCTAssertFalse(TripMapLasso.contains(p(-1, 5), in: ring))
            XCTAssertFalse(TripMapLasso.contains(p(5, 10.5), in: ring))
        }
        XCTAssertFalse(TripMapLasso.contains(p(5, 0), in: [p(0, 0), p(10, 0)]))
    }

    /// へこんだ輪（U の字）のへこみは外
    func testConcaveLoop() {
        let u = [p(0, 0), p(10, 0), p(10, 10), p(7, 10), p(7, 3), p(3, 3), p(3, 10), p(0, 10)]
        XCTAssertTrue(TripMapLasso.contains(p(1, 8), in: u))
        XCTAssertTrue(TripMapLasso.contains(p(9, 8), in: u))
        XCTAssertFalse(TripMapLasso.contains(p(5, 8), in: u))
    }

    /// 8 の字は両方の丸の中、二重になぞった輪は重なった所も中
    func testCrossedLoops() {
        let eight = [p(0, 0), p(10, 10), p(10, 0), p(0, 10)]
        XCTAssertTrue(TripMapLasso.contains(p(1, 5), in: eight))
        XCTAssertTrue(TripMapLasso.contains(p(9, 5), in: eight))
        XCTAssertFalse(TripMapLasso.contains(p(5, 1), in: eight))
        let twice = [p(0, 0), p(10, 0), p(10, 10), p(0, 10), p(0, 0), p(9, 1), p(9, 9), p(1, 9)]
        XCTAssertTrue(TripMapLasso.contains(p(5, 5), in: twice))
    }

    func testEnclosedAndVisible() throws {
        let dots = [try dot("in", 37.2, 137.2), try dot("out", 37.2, 138.5), try dot("north", 38.4, 137.2)]
        XCTAssertEqual(TripMapLasso.enclosed(dots, by: box(lng: 137...138, lat: 37...38)).map(\.place.name), ["in"])
        XCTAssertEqual(TripMapLasso.enclosed(dots, by: []), [])
        let frame = MapFraming.Frame(latitude: 37.5, longitude: 137.5, latitudeSpan: 2, longitudeSpan: 1)
        XCTAssertEqual(TripMapLasso.visible(dots, in: frame).map(\.place.name), ["in", "north"])
    }

    // MARK: - 選ぶ

    /// 入りきるなら全部、もう選んである所は数えない
    func testChoosesAllWhenTheyFit() throws {
        let dots = [try dot("a", 37, 137), try dot("b", 37, 137.1), try dot("c", 37, 137.2)]
        let choice = TripMapLasso.choose(dots, selected: [dots[0].id], wished: [], center: p(137, 37), room: 2)
        XCTAssertEqual(choice.added.map(\.place.name), ["b", "c"])
        XCTAssertFalse(choice.isCut)
    }

    /// 入りきらないときは、行きたい場所 → 写真のある所 → 輪の真ん中に近い所
    func testChoosesByPriorityWhenCut() throws {
        let dots = [try dot("far", 37, 139), try dot("near", 37, 137.1), try dot("photoFar", 37, 138.5, photo: true),
                    try dot("photoNear", 37, 137.5, photo: true), try dot("wish", 37, 140)]
        func names(_ room: Int) -> [String] {
            TripMapLasso.choose(dots, selected: [], wished: [wish("wish")], center: p(137, 37), room: room).added.map(\.place.name)
        }
        XCTAssertEqual(names(4), ["wish", "photoNear", "photoFar", "near"])
        XCTAssertEqual(names(0), [])
        XCTAssertTrue(TripMapLasso.choose(dots, selected: [], wished: [], center: p(137, 37), room: 0).isCut)
    }

    // MARK: - 間引く

    /// 1升に1点。選んだ点は間引かず、行きたい場所と写真のある所を残す
    func testThinning() throws {
        let crowd = try (0..<50).map { try dot(String(format: "s%02d", $0), 37.001 + Double($0) * 0.0001, 137.001) }
        let photo = try dot("photo", 37.002, 137.002, photo: true)
        let away = try dot("away", 40, 140)
        let frame = MapFraming.Frame(latitude: 37, longitude: 137, latitudeSpan: 1, longitudeSpan: 1)
        let all = crowd + [photo, away]
        XCTAssertEqual(TripMapLasso.thinned(all, in: frame, keep: [], wished: []).map(\.place.name), ["photo"])
        XCTAssertEqual(TripMapLasso.thinned(all, in: frame, keep: [], wished: [wish("s07")]).map(\.place.name), ["s07"])
        XCTAssertEqual(Set(TripMapLasso.thinned(all, in: frame, keep: [crowd[3].id, away.id], wished: []).map(\.place.name)),
                       ["s03", "away", "photo"])
    }

    /// 少し動かしただけでは、描く点は入れ替わらない
    func testThinningIsStable() throws {
        let dots = try (0..<400).map { i in
            try dot("d\(i)", 36.6 + Double(i % 20) * 0.04, 136.6 + Double(i / 20) * 0.04)
        }
        func ids(_ longitude: Double) -> Set<String> {
            Set(TripMapLasso.thinned(dots, in: MapFraming.Frame(latitude: 37, longitude: longitude, latitudeSpan: 2, longitudeSpan: 2),
                                     keep: [], wished: []).map(\.id))
        }
        XCTAssertEqual(ids(137), ids(137.05))
        XCTAssertLessThan(ids(137).count, dots.count)
    }

    /// 日付変更線をまたぐ枠では、線の両側の点を見えている点に数え、升にも置く
    func testDateLine() throws {
        let east = try dot("lifou", -20.9, 167.2), west = try dot("tupai", -16.28, -151.83), far = try dot("paris", 48.86, 2.29)
        for longitude in [175.0, -175.0] {
            let frame = MapFraming.Frame(latitude: -18, longitude: longitude, latitudeSpan: 40, longitudeSpan: 80)
            XCTAssertEqual(TripMapLasso.visible([east, west, far], in: frame).map(\.place.name), ["lifou", "tupai"])
            XCTAssertEqual(Set(TripMapLasso.thinned([east, west, far], in: frame, keep: [], wished: []).map(\.place.name)),
                           ["lifou", "tupai"])
        }
        // 線をはさんで隣り合う2点は、同じ升なら1つにまとまる
        let pair = [try dot("a", 0.5, 179.9), try dot("b", 0.5, -177)]
        let wide = MapFraming.Frame(latitude: 0, longitude: 170, latitudeSpan: 150, longitudeSpan: 150)
        XCTAssertEqual(TripMapLasso.thinned(pair, in: wide, keep: [], wished: []).count, 1)
    }

    // MARK: - 点を押す、始まりの範囲、言葉

    func testNearestDot() {
        let points: [CGPoint?] = [p(0, 0), nil, p(30, 0), p(38, 0)]
        XCTAssertEqual(TripMapLasso.nearest(to: p(35, 0), in: points), 3)
        XCTAssertEqual(TripMapLasso.nearest(to: p(10, 0), in: points), 0)
        XCTAssertNil(TripMapLasso.nearest(to: p(0, 60), in: points))
    }

    func testStartFrame() throws {
        let dots = [try dot("a", 37, 137), try dot("b", 34, 133)]
        XCTAssertEqual(TripMapLasso.startFrame(dots, selected: [], wished: []), TripMapLasso.japan)
        let wished = TripMapLasso.startFrame(dots, selected: [], wished: [wish("b")])
        XCTAssertEqual(wished.latitude, 34, accuracy: 0.01)
        XCTAssertEqual(wished.latitudeSpan, 0.5, accuracy: 0.01, "1か所だけのときも周りを囲める広さ")
        XCTAssertEqual(TripMapLasso.startFrame(dots, selected: [dots[0].id], wished: [wish("b")]).latitude, 37, accuracy: 0.01)
    }

    func testLines() {
        XCTAssertEqual(TripMapLasso.countLine(8), "8か所、2日でちょうどよさそう")
        XCTAssertEqual(TripMapLasso.Note.cut.text, "40か所まで選びました")
        XCTAssertEqual(TripMapLasso.guideLine(hasPicked: true, isDrawing: true, note: .cut), TripMapLasso.Note.cut.text)
        XCTAssertNotEqual(TripMapLasso.guideLine(hasPicked: false, isDrawing: true, note: nil),
                          TripMapLasso.guideLine(hasPicked: true, isDrawing: true, note: nil))
    }

    // MARK: - 状態

    /// 囲む → 外す → もう一度囲むと足される → やり直すで、ここで選んだ分だけ消える
    @MainActor
    func testPickModel() throws {
        let trip = TripCreateModel(initial: [try dot("wished", 30, 130).place])
        let map = trip.map
        map.setDots([try dot("a", 37.2, 137.2), try dot("b", 37.4, 137.4), try dot("c", 37.4, 138.4)])
        map.select(inside: box(lng: 137...138, lat: 37...38), trip: trip, wished: [])
        XCTAssertEqual(trip.picked.map(\.name), ["wished", "a", "b"])
        XCTAssertNil(map.note)

        map.toggle(map.dots[0], trip: trip)
        XCTAssertEqual(trip.picked.map(\.name), ["wished", "b"])
        XCTAssertEqual(map.note, .removed("a"))
        XCTAssertEqual(map.removed, [map.dots[0].id])

        map.select(inside: box(lng: 138...139, lat: 37...38), trip: trip, wished: [])
        XCTAssertEqual(trip.picked.map(\.name), ["wished", "b", "c"])

        map.select(inside: box(lng: 140...141, lat: 37...38), trip: trip, wished: [])
        XCTAssertEqual(map.note, .nothingInside)
        XCTAssertEqual(trip.count, 3, "空の輪で選んだ所は消えない")

        XCTAssertTrue(map.canClear(trip: trip))
        map.clear(trip: trip)
        XCTAssertEqual(trip.picked.map(\.name), ["wished"], "行きたい場所のタブで選んだ所は残す")
        XCTAssertFalse(map.canClear(trip: trip))
    }

    /// 上限で切ったら言う。いっぱいのときに点を押しても足さない
    @MainActor
    func testPickModelStopsAtTheLimit() throws {
        let trip = TripCreateModel()
        let map = trip.map
        map.setDots(try (0..<50).map { try dot("s\($0)", 37 + Double($0) * 0.01, 137) })
        map.frame = MapFraming.Frame(latitude: 37.2, longitude: 137, latitudeSpan: 2, longitudeSpan: 2)
        map.selectVisible(trip: trip, wished: [wish("s49")])
        XCTAssertEqual(trip.count, TripPicker.pickMax)
        XCTAssertEqual(map.note, .cut)
        XCTAssertTrue(trip.picked.contains { $0.name == "s49" }, "行きたい場所に入れている所は先に選ぶ")

        let left = try XCTUnwrap(map.dots.first { !trip.isSelected($0.id) })
        map.toggle(left, trip: trip)
        XCTAssertEqual(map.note, .full)
        XCTAssertEqual(trip.count, TripPicker.pickMax)
    }
}
