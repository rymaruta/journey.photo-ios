import XCTest
@testable import JourneyPhoto

/// 地図に置く撮影スポットのピン。
///
/// **1,417件を常時 Annotation で置かない。** 寄せたとき（緯度幅 0.5° ≈ 55km
/// 未満）だけ、枠の中を近い順に最大60本。名前で絞っているときは倍率に
/// 関係なく当たったものを出す（owner が名前で探す入口）。
final class OfficialPinsTests: XCTestCase {

    private func spot(_ slug: String, lat: Double?, lng: Double?, name: String? = nil,
                      reading: String? = nil, stage: String = "review") throws -> OfficialSpot {
        let coords = (lat != nil && lng != nil) ? ",\"coords\":{\"lat\":\(lat!),\"lng\":\(lng!)}" : ""
        let r = reading.map { ",\"reading\":\"\($0)\"" } ?? ""
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(name ?? slug)\",\"stage\":\"\(stage)\"\(coords)\(r)}".utf8))
    }

    private func frame(lat: Double, lng: Double, span: Double) -> MapFraming.Frame {
        MapFraming.Frame(latitude: lat, longitude: lng, latitudeSpan: span, longitudeSpan: span)
    }

    /// 枠が届く前は何も置かない
    func testNoFrameNoPins() throws {
        let spots = [try spot("a", lat: 35.0, lng: 135.0)]
        XCTAssertTrue(OfficialPins.visible(spots, frame: nil).isEmpty)
    }

    /// **引いているときは置かない。** 日本全体では重なるだけ
    func testWideFrameShowsNothing() throws {
        let spots = [try spot("a", lat: 35.0, lng: 135.0)]
        XCTAssertTrue(OfficialPins.visible(spots, frame: frame(lat: 35.0, lng: 135.0, span: 0.6)).isEmpty)
        XCTAssertTrue(OfficialPins.visible(spots, frame: frame(lat: 35.0, lng: 135.0, span: OfficialPins.maxLatitudeSpan)).isEmpty,
                      "線の上は「引いている」側")
        XCTAssertEqual(OfficialPins.visible(spots, frame: frame(lat: 35.0, lng: 135.0, span: 0.4)).count, 1)
    }

    /// 枠の中だけ・近い順・同じ距離は slug 順
    func testInsideTheFrameNearestFirst() throws {
        let spots = [
            try spot("far", lat: 35.10, lng: 135.0),
            try spot("outside", lat: 36.0, lng: 135.0),
            try spot("near-b", lat: 35.01, lng: 135.0),
            try spot("near-a", lat: 35.01, lng: 135.0),
        ]
        let pins = OfficialPins.visible(spots, frame: frame(lat: 35.0, lng: 135.0, span: 0.4))
        XCTAssertEqual(pins.map(\.slug), ["near-a", "near-b", "far"])
    }

    func testStopsAtTheLimit() throws {
        let spots = try (0..<80).map { i in
            try spot(String(format: "s%03d", i), lat: 35.0 + Double(i) * 0.001, lng: 135.0)
        }
        let pins = OfficialPins.visible(spots, frame: frame(lat: 35.0, lng: 135.0, span: 0.4))
        XCTAssertEqual(pins.count, OfficialPins.limit)
        XCTAssertEqual(pins.first?.slug, "s000", "近い順に切っていない")
    }

    /// 座標の無い行は地図に置けない
    func testSpotsWithoutCoordinatesAreNeverPins() throws {
        let spots = [try spot("nowhere", lat: nil, lng: nil), try spot("here", lat: 35.0, lng: 135.0)]
        let pins = OfficialPins.visible(spots, frame: frame(lat: 35.0, lng: 135.0, span: 0.4))
        XCTAssertEqual(pins.map(\.slug), ["here"])
        XCTAssertEqual(OfficialPins.visible(spots, frame: nil, query: "nowhere").count, 0,
                       "名前で当たっても座標が無ければ置けない")
    }

    /// ピンは下書きかどうかを持って出る（札に「下書き」と書くため）
    func testPinCarriesTheDraftFlag() throws {
        let spots = [try spot("d", lat: 35.0, lng: 135.0), try spot("p", lat: 35.0, lng: 135.0, stage: "published")]
        let pins = OfficialPins.visible(spots, frame: frame(lat: 35.0, lng: 135.0, span: 0.4))
        XCTAssertEqual(pins.first { $0.slug == "d" }?.isDraft, true)
        XCTAssertEqual(pins.first { $0.slug == "p" }?.isDraft, false)
    }

    // MARK: - 名前で絞っているとき（倍率に関係なく出す）

    /// 名前・読みで当たったものは、引いていても・枠が無くても出る
    func testQueryMatchesRegardlessOfZoom() throws {
        let spots = [
            try spot("takaya-jinja", lat: 34.14, lng: 133.68, name: "高屋神社", reading: "たかやじんじゃ"),
            try spot("other", lat: 35.0, lng: 135.0, name: "別の場所"),
        ]
        XCTAssertEqual(OfficialPins.visible(spots, frame: nil, query: "高屋").map(\.slug), ["takaya-jinja"])
        XCTAssertEqual(OfficialPins.visible(spots, frame: frame(lat: 40, lng: 140, span: 30), query: "たかや").map(\.slug),
                       ["takaya-jinja"])
        XCTAssertTrue(OfficialPins.visible(spots, frame: frame(lat: 40, lng: 140, span: 30), query: "   ").isEmpty,
                      "空白だけは「絞っていない」")
    }

    /// 🔴 **語で絞っても枠は捨てない。** 京都に寄せて「寺」と打てば京都の寺が
    /// 先頭（枠の中・近い順）、そのあとに枠の外を中心から近い順。
    /// slug 順の先頭60本にすると、寄せた場所と無関係な寺が並ぶ
    func testQueryPrefersSpotsInsideTheFrameThenByDistance() throws {
        let spots = [
            try spot("asakusa", lat: 35.71, lng: 139.80, name: "浅草寺"),
            try spot("kiyomizu", lat: 34.99, lng: 135.78, name: "清水寺"),
            try spot("zenkoji", lat: 36.66, lng: 138.19, name: "善光寺"),
            try spot("kinkaku", lat: 35.04, lng: 135.73, name: "金閣寺"),
        ]
        let kyoto = frame(lat: 35.01, lng: 135.76, span: 0.3)
        XCTAssertEqual(OfficialPins.visible(spots, frame: kyoto, query: "寺").map(\.slug),
                       ["kiyomizu", "kinkaku", "zenkoji", "asakusa"])
        // 枠が無ければ名前の一致順（同じ段の中は索引の順）のまま
        XCTAssertEqual(OfficialPins.visible(spots, frame: nil, query: "寺").map(\.slug),
                       ["asakusa", "kiyomizu", "zenkoji", "kinkaku"])
    }

    func testQueryMatchesStopAtTheLimit() throws {
        let spots = try (0..<80).map { i in
            try spot(String(format: "s%03d", i), lat: 35.0 + Double(i) * 0.001, lng: 135.0, name: "神社 \(i)")
        }
        XCTAssertEqual(OfficialPins.visible(spots, frame: nil, query: "神社").count, OfficialPins.limit)
    }

    /// そろえ終えた索引を渡せば、それで当てる（語のたびに全件をそろえ直さない）。返すのは今の一覧の行で、並びも同じ
    func testQueryUsesThePreparedIndexAndTheCurrentRows() throws {
        let before = [try spot("a", lat: 35.0, lng: 135.0, name: "清水寺"), try spot("b", lat: 35.1, lng: 135.0, name: "金閣寺")]
        let index = OfficialSpotIndex.Prepared(before, aliases: ["b": ["鹿苑寺"]])
        // 詳細が重なった後の行（下書きの札が外れた）
        let now = [before[0], try spot("b", lat: 35.1, lng: 135.0, name: "金閣寺", stage: "published")]
        let pins = OfficialPins.visible(now, frame: nil, query: "鹿苑寺", index: index)
        XCTAssertEqual(pins.map(\.slug), ["b"], "渡した索引（別名つき）を使っていない")
        XCTAssertEqual(pins.first?.isDraft, false, "索引を作ったときの古い行を返した")
        XCTAssertEqual(OfficialPins.visible(now, frame: nil, query: "寺", index: index).map(\.slug),
                       OfficialPins.visible(now, frame: nil, query: "寺").map(\.slug))
        XCTAssertEqual(OfficialPins.visible(now, frame: nil, query: "寺", excluding: ["sp_a"], index: index).map(\.slug), ["b"])
    }

    // MARK: - 入れ替えの判断

    /// **id の集まりで比べる。** 並びが違うだけでは入れ替えない
    /// （入れ替えるたびに描き直し → カメラの知らせ → … と回る種になる）
    func testChangedComparesTheIdSet() throws {
        let a = try spot("a", lat: 35.0, lng: 135.0)
        let b = try spot("b", lat: 35.01, lng: 135.0)
        let ab = OfficialPins.visible([a, b], frame: frame(lat: 35.0, lng: 135.0, span: 0.4))
        let ba = OfficialPins.visible([b, a], frame: frame(lat: 35.02, lng: 135.0, span: 0.4))
        XCTAssertEqual(ab.map(\.slug), ["a", "b"])
        XCTAssertEqual(ba.map(\.slug), ["b", "a"])
        XCTAssertFalse(OfficialPins.changed(ab, ba), "同じ集まりを「変わった」と言っている")
        XCTAssertTrue(OfficialPins.changed(ab, Array(ab.prefix(1))))
        XCTAssertTrue(OfficialPins.changed([], ab))
        XCTAssertFalse(OfficialPins.changed([], []))
    }

    /// 🔴 **id が同じでも中身が変わったら入れ替える**（索引を読み直して写真・出典・
    /// 下書きの札が変わったのに、地図の印と札が古いまま残っていた）
    func testChangedNoticesSameIdWithNewContent() throws {
        let frame = frame(lat: 35.0, lng: 135.0, span: 0.4)
        let draft = OfficialPins.visible([try spot("a", lat: 35.0, lng: 135.0, stage: "review")], frame: frame)
        let published = OfficialPins.visible([try spot("a", lat: 35.0, lng: 135.0, stage: "published")], frame: frame)
        XCTAssertEqual(draft.map(\.id), published.map(\.id))
        XCTAssertNotEqual(draft.first?.isDraft, published.first?.isDraft)
        XCTAssertTrue(OfficialPins.changed(draft, published), "中身の変わったピンを入れ替えていない")
    }
}
