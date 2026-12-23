import XCTest
@testable import JourneyPhoto

/// 観光スポットの一覧の「地図で見る」（2026-12-22）: 見ていた一覧だけを並べ、効いている絞り込みを題で言う
final class SpotListMapTests: XCTestCase {

    private func spot(_ slug: String, lat: Double? = 36.5, lng: Double? = 136.6) throws -> OfficialSpot {
        let coords = lat.flatMap { a in lng.map { b in ",\"coords\":{\"lat\":\(a),\"lng\":\(b)}" } } ?? ""
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data("""
        {"spotId":"sp_\(slug)","slug":"\(slug)","name":"\(slug)","stage":"published"\(coords)}
        """.utf8))
    }

    private func heading(_ kind: SpotListKind, _ state: SpotListState = SpotListState(), chip: String? = nil) -> String {
        let h = SpotListMap.heading(kind: kind, state: state, prefectureChip: chip, count: 3)
        return h.title + "|" + h.detail
    }

    func testHeadingNamesEveryFilterInEffect() {
        var winter = SpotListState()
        winter.filter = .season(.winter)
        XCTAssertEqual(heading(.prefecture("石川県"), winter), "冬に楽しめる|石川県\u{3000}3件")
        winter.name = " 寺 "
        XCTAssertEqual(heading(.prefecture("石川県"), winter), "冬に楽しめる|「寺」\u{3000}石川県\u{3000}3件")
        XCTAssertEqual(heading(.prefecture("石川県", city: "金沢市")), "金沢市|3件")
        XCTAssertEqual(heading(.filtered(.season(.winter)), chip: "石川県"), "冬に楽しめる|石川県\u{3000}3件")
        XCTAssertEqual(heading(.filtered(.season(.winter))), "冬に楽しめる|全国\u{3000}3件")
        var castles = SpotListState()
        castles.category = "城"
        XCTAssertEqual(heading(.country("イギリス")), "イギリス|3か所")
        XCTAssertEqual(heading(.country("イギリス"), castles), "城|イギリス\u{3000}3か所")
        XCTAssertEqual(heading(.near), "近くの観光スポット|3件")
        XCTAssertEqual(heading(.matched(query: "兼六", slugs: [])), "「兼六」|3件")
    }

    /// 渡した行だけが並ぶ。座標の無い行は数えておく（黙って消さない）。枠は全部が入る
    func testMakesPinsOnlyFromTheGivenRows() throws {
        let map = SpotListMap(rows: [try spot("a"), try spot("b", lat: 37.4, lng: 137.2), try spot("c", lat: nil)],
                              kind: .prefecture("石川県"), state: SpotListState(), prefectureChip: nil)
        XCTAssertEqual(map.dots.map(\.id), ["spot:sp_a", "spot:sp_b"])
        XCTAssertEqual(map.spots["spot:sp_b"]?.slug, "b")
        XCTAssertEqual(map.unplaced, 1)
        XCTAssertEqual(TripMapLasso.visible(map.dots, in: try XCTUnwrap(map.frame)).count, 2)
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
