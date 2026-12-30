import XCTest
@testable import JourneyPhoto

/// 観光スポットの一覧の「地図で見る」（2026-12-22）: 見ていた一覧だけを並べ、効いている絞り込みを題で言う
final class SpotListMapTests: XCTestCase {

    private func spot(_ slug: String, lat: Double? = 36.5, lng: Double? = 136.6, country: String? = nil) throws -> OfficialSpot {
        let coords = lat.flatMap { a in lng.map { b in ",\"coords\":{\"lat\":\(a),\"lng\":\(b)}" } } ?? ""
        let region = country.map { ",\"region\":{\"country\":\"\($0)\"}" } ?? ""
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data("""
        {"spotId":"sp_\(slug)","slug":"\(slug)","name":"\(slug)","stage":"published"\(region)\(coords)}
        """.utf8))
    }

    private func heading(_ kind: SpotListKind, _ state: SpotListState = SpotListState(), chip: String? = nil) -> String {
        let h = SpotListMap.heading(kind: kind, state: state, prefectureChip: chip, count: 3)
        return h.title + "|" + h.detail
    }

    func testHeadingNamesEveryFilterInEffect() {
        var winter = SpotListState()
        winter.filter = .season(.winter)
        XCTAssertEqual(heading(.prefecture("石川県"), winter), "冬に楽しめる|石川県\u{3000}3か所")
        winter.name = " 寺 "
        XCTAssertEqual(heading(.prefecture("石川県"), winter), "冬に楽しめる|「寺」\u{3000}石川県\u{3000}3か所")
        XCTAssertEqual(heading(.prefecture("石川県", city: "金沢市")), "金沢市|3か所")
        XCTAssertEqual(heading(.filtered(.season(.winter)), chip: "石川県"), "冬に楽しめる|石川県\u{3000}3か所")
        XCTAssertEqual(heading(.filtered(.season(.winter))), "冬に楽しめる|全国\u{3000}3か所")
        var castles = SpotListState()
        castles.category = "城"
        XCTAssertEqual(heading(.country("イギリス")), "イギリス|3か所")
        XCTAssertEqual(heading(.country("イギリス"), castles), "城|イギリス\u{3000}3か所")
        XCTAssertEqual(heading(.prefecture("石川県"), castles), "城|石川県\u{3000}3か所")
        XCTAssertEqual(heading(.near, castles), "城|近くの観光スポット\u{3000}3か所")
        castles.filter = .sight(.koyo)
        XCTAssertEqual(heading(.near, castles), "紅葉|城\u{3000}近くの観光スポット\u{3000}3か所")
        XCTAssertEqual(heading(.near), "近くの観光スポット|3か所")
        XCTAssertEqual(heading(.matched(query: "兼六", slugs: [])), "「兼六」|3か所")
    }

    /// 渡した行だけが並ぶ。座標の無い行は数えておく（黙って消さない）。枠は全部が入る
    func testMakesPinsOnlyFromTheGivenRows() throws {
        let map = SpotListMap(rows: [try spot("a"), try spot("b", lat: 37.4, lng: 137.2), try spot("c", lat: nil)],
                              kind: .prefecture("石川県"), state: SpotListState(), prefectureChip: nil, source: [])
        XCTAssertEqual(map.dots.map(\.id), ["spot:sp_a", "spot:sp_b"])
        XCTAssertEqual(map.spots["spot:sp_b"]?.slug, "b")
        XCTAssertEqual(map.unplaced, 1)
        XCTAssertEqual(TripMapLasso.visible(map.dots, in: try XCTUnwrap(map.frame)).count, 2)
    }

    // MARK: - 国の一覧の枠

    /// 国の一覧の地図。`rows` は絞り込みのあとの行（省けば全部）
    private func country(_ name: String, _ points: [(Double, Double)], showing rows: Range<Int>? = nil) throws -> SpotListMap {
        let all = try points.enumerated().map { i, p in try spot("c\(i)", lat: p.0, lng: p.1, country: name) }
        return SpotListMap(rows: rows.map { Array(all[$0]) } ?? all, kind: .country(name), state: SpotListState(),
                           prefectureChip: nil, source: all)
    }

    /// 本土の点が全部入り、幅は本土の広がりに余白を足した分
    private func assertFrame(_ frame: MapFraming.Frame?, holds main: [(Double, Double)], _ name: String,
                             line: UInt = #line) throws {
        XCTAssertEqual(frame, SavedSpotsMap.frame(for: main.map { Photo.Coords(lat: $0.0, lng: $0.1) }), name, line: line)
    }

    private let britain = [(51.51, -0.08), (51.18, -1.83), (50.07, -5.72), (53.14, -4.28), (53.96, -1.1), (54.62, -6.4),
                           (55.95, -3.2), (57.3, -4.45), (59.37, -2.43)]
    private let france = [(48.86, 2.29), (48.64, -1.51), (44.84, -0.58), (43.31, -1.64), (47.62, 1.52), (43.67, 4.64),
                          (45.85, 6.17), (48.08, 7.36), (49.44, 1.09), (42.83, -0.18)]
    private let states = [(37.82, -122.48), (46.85, -121.76), (36.1, -115.18), (37.73, -105.51), (32.18, -104.44), (29.43, -98.49),
                          (30.0, -90.1), (33.76, -84.4), (37.19, -86.1), (41.87, -87.65), (42.47, -82.67), (38.9, -77.03),
                          (40.69, -74.04), (42.32, -71.06), (43.84, -103.62), (45.16, -113.0)]

    /// 海外領土の数か所で、枠が海や世界全体にならない（イギリス、フランス、アメリカ、オランダ）。遠い所のピンの数は減らさない
    func testCountryFrameStaysOnTheMainland() throws {
        let uk = try country("イギリス", britain + [(-25.07, -130.11), (19.7, -79.81)])
        try assertFrame(uk.frame, holds: britain, "イギリス")
        XCTAssertEqual(uk.dots.count, britain.count + 2)
        let far = [(-16.28, -151.83), (-20.9, 167.2)]
        try assertFrame(try country("フランス", france + far).frame, holds: france, "フランス")
        try assertFrame(try country("アメリカ", states + [(14.15, 145.2), (-14.28, -170.55), (21.26, -157.81), (63.07, -151.01)]).frame,
                        holds: states, "アメリカ")
        let dutch = [(51.88, 4.64), (52.37, 4.9), (53.19, 5.54), (52.51, 6.09), (52.08, 4.3), (51.44, 5.48), (52.09, 5.12), (50.85, 5.69)]
        try assertFrame(try country("オランダ", dutch + [(17.63, -63.24), (17.5, -62.97)]).frame, holds: dutch, "オランダ")
    }

    /// 固まった国、少し離れた島のある国、遠い所のほうが多い国は、今までと同じ全部の枠。県の一覧も変えない
    func testOtherFramesAreUnchanged() throws {
        let taiwan = [(25.03, 121.56), (24.32, 121.42), (22.0, 120.75), (23.5, 119.6), (24.4, 118.3)]
        try assertFrame(try country("台湾", taiwan).frame, holds: taiwan, "台湾")
        let spain = [(40.42, -3.7), (41.4, 2.17), (37.18, -3.59), (43.26, -2.93), (42.88, -8.54), (37.39, -5.99), (39.47, -0.37),
                     (39.57, 2.65), (28.27, -16.64)]
        try assertFrame(try country("スペイン", spain).frame, holds: spain, "スペイン")
        let half = [(48.86, 2.29), (-16.28, -151.83)]
        try assertFrame(try country("フランス", half).frame, holds: half, "半分ずつ")

        let rows = try (britain + [(-25.07, -130.11)]).enumerated().map { i, p in try spot("p\(i)", lat: p.0, lng: p.1) }
        let map = SpotListMap(rows: rows, kind: .prefecture("東京都"), state: SpotListState(), prefectureChip: nil, source: rows)
        try assertFrame(map.frame, holds: britain + [(-25.07, -130.11)], "県")
    }

    /// 本土から離れた島々があるポルトガル。真ん中が海の上に来ない（マデイラは本土と続きに数える）
    func testPortugalStaysOnTheMainland() throws {
        let main = [(41.15, -8.61), (38.72, -9.14), (37.02, -7.93), (37.02, -8.99), (38.57, -7.91), (40.2, -8.42), (41.45, -8.3), (41.81, -6.76),
                    (39.6, -8.41), (32.65, -16.91)]
        let azores = [(37.76, -25.47), (39.47, -31.22)]
        try assertFrame(try country("ポルトガル", main + azores).frame, holds: main, "ポルトガル")
        // 島だけに絞り、多くがアゾレスなら、アゾレスに寄せる
        let points = main + azores + [(38.47, -28.4)]
        try assertFrame(try country("ポルトガル", points, showing: 9..<13).frame, holds: Array(points[10..<13]), "ポルトガルの島")
    }

    /// 種類で絞ったときも本土に寄せる（どこが続いた土地かは国の全部で決める）。絞った行が遠い所ばかりでも世界全体にせず、
    /// いちばん多い所に寄せる
    func testFilteredCountryFrame() throws {
        let points = [(-25.07, -130.11), (19.7, -79.81)] + britain
        try assertFrame(try country("イギリス", points, showing: 1..<4).frame, holds: Array(britain.prefix(2)), "本土が多い")
        try assertFrame(try country("イギリス", points, showing: 0..<3).frame, holds: Array(britain.prefix(1)), "同じ数なら本土")

        // フランスの「島」: ポリネシア、本土、カリブ海、ニューカレドニア
        let isles = [(-16.5, -151.74), (-17.65, -149.43), (-14.97, -147.64), (47.33, -3.18), (43.0, 6.2), (16.25, -61.55), (-20.9, 167.2)]
        let mainland = france + france.map { ($0.0 + 0.1, $0.1 + 0.1) }
        let french = try country("フランス", mainland + isles, showing: mainland.count..<(mainland.count + isles.count))
        XCTAssertEqual(french.dots.count, isles.count)
        try assertFrame(french.frame, holds: Array(isles.prefix(3)), "フランスの島")

        // アメリカの「島」: 本土の側は1つずつ離れているが、国の全部で見れば続いた土地。固まったハワイより多い
        let coast = [(48.53, -123.02), (34.01, -119.77), (44.34, -68.21), (24.56, -81.78)]
        let hawaii = [(20.8, -156.33), (21.44, -158.0), (22.05, -159.54)]
        let land = states + [(27.0, -81.0), (34.4, -118.5), (44.0, -70.5), (47.0, -106.0), (38.5, -92.0), (39.1, -96.6)]
        let american = try country("アメリカ", land + coast + hawaii + [(14.15, 145.2)], showing: land.count..<(land.count + 8))
        try assertFrame(american.frame, holds: coast, "アメリカの島")
    }

    /// 初めの枠から外した所があれば、60 か所までの国でも知らせる。引いて全部が見えたとき、寄せたとき、ほかへ動かしたときは出さない
    func testTellsWhenSomeSpotsAreLeftOut() throws {
        let dutch = [(51.88, 4.64), (52.37, 4.9), (53.19, 5.54), (52.51, 6.09), (52.08, 4.3), (51.44, 5.48), (52.09, 5.12), (50.85, 5.69)]
        let map = try country("オランダ", dutch + [(17.63, -63.24), (17.5, -62.97)])
        let start = try XCTUnwrap(map.frame)
        XCTAssertTrue(map.leavesOut(in: start))
        XCTAssertEqual(map.note(shown: map.dots, in: start), "地図を引くと、離れた所の観光スポットも出ます")
        // 地図は画面の縦横に合わせて、頼んだ枠より広く開く
        XCTAssertTrue(map.leavesOut(in: MapFraming.Frame(latitude: start.latitude, longitude: start.longitude,
                                                         latitudeSpan: start.latitudeSpan * 2, longitudeSpan: start.longitudeSpan)))
        XCTAssertFalse(map.leavesOut(in: MapFraming.Frame(latitude: 35, longitude: -29, latitudeSpan: 60, longitudeSpan: 90)), "全部見えている")
        XCTAssertFalse(map.leavesOut(in: MapFraming.Frame(latitude: 52.37, longitude: 4.9, latitudeSpan: 0.2, longitudeSpan: 0.2)), "寄せた")
        XCTAssertFalse(map.leavesOut(in: MapFraming.Frame(latitude: 17.6, longitude: -63.1, latitudeSpan: 1, longitudeSpan: 1)), "カリブ海へ動かした")
        let near = try country("オランダ", dutch)
        XCTAssertFalse(near.leavesOut(in: try XCTUnwrap(near.frame)), "外した所が無い")
    }

    /// 日付変更線の向こう側の、枠の中の所が落ちない（アメリカのロタ島、フランスのリフー島）
    func testPinsAcrossTheDateLine() throws {
        let points = (0..<80).map { i in (37.0, -122.0 + Double(i) * 0.02) } + [(14.15, 145.2)]
        let map = try country("アメリカ", points)
        let pacific = MapFraming.Frame(latitude: 25, longitude: -160, latitudeSpan: 80, longitudeSpan: 150)
        XCTAssertTrue(SpotListMap.shown(map.dots, in: pacific, keep: []).contains { $0.id == "spot:sp_c80" })
    }

    /// 地図の下の行は、国の一覧なら国の形（大きい写真と「種類　州」）で出す
    func testRowShapeFollowsTheList() throws {
        XCTAssertTrue(try country("イギリス", britain).abroad)
        XCTAssertFalse(SpotListMap(rows: [], kind: .prefecture("石川県"), state: SpotListState(), prefectureChip: nil, source: []).abroad)
        XCTAssertFalse(SpotListMap(rows: [], kind: .near, state: SpotListState(), prefectureChip: nil, source: []).abroad)
    }

    /// 60 か所までは、重なっていても全部置く。越えたら間引き、寄せると出てくる。押している所は消さない
    func testThinsOnlyLongLists() throws {
        let few = try (0..<60).map { try XCTUnwrap(TripMapLasso.dot(spot("f\($0)"))) }
        let wide = MapFraming.Frame(latitude: 36.5, longitude: 136.6, latitudeSpan: 2, longitudeSpan: 2)
        XCTAssertEqual(SpotListMap.shown(few, in: wide, keep: []).count, 60)
        XCTAssertFalse(SpotListMap.hidesSome(few, shown: few, in: wide))

        let many = try (0..<400).map { i in
            try XCTUnwrap(TripMapLasso.dot(spot("m\(i)", lat: 36 + Double(i / 20) * 0.05, lng: 136 + Double(i % 20) * 0.05)))
        }
        let shown = SpotListMap.shown(many, in: wide, keep: ["spot:sp_m7"])
        XCTAssertLessThan(shown.count, 100)
        XCTAssertTrue(shown.contains { $0.id == "spot:sp_m7" }, "押している所が消えた")
        XCTAssertTrue(SpotListMap.hidesSome(many, shown: shown, in: wide))
        let near = MapFraming.Frame(latitude: 36.5, longitude: 136.5, latitudeSpan: 0.12, longitudeSpan: 0.12)
        XCTAssertFalse(SpotListMap.hidesSome(many, shown: SpotListMap.shown(many, in: near, keep: []), in: near),
                       "寄せても残りが出ない")
    }
}
