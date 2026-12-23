import XCTest
@testable import JourneyPhoto

/// 札 #1057（2026-12-23）: 海外の観光スポットの一覧が、流している途中で一番上に戻る件と、
/// 海外が「47都道府県」に混ざる件
final class OverseasListTests: XCTestCase {

    /// 索引の行（`indexOnly` なら索引だけの行・写真と季節は印だけ持つ）
    private func spot(_ slug: String, country: String? = "フランス", prefecture: String? = nil,
                      hasImage: Bool = false, seasonKinds: [String] = []) throws -> OfficialSpot {
        let region = [("country", country), ("prefecture", prefecture)]
            .compactMap { key, value in value.map { "\"\(key)\":\"\($0)\"" } }.joined(separator: ",")
        let kinds = seasonKinds.map { "\"\($0)\"" }.joined(separator: ",")
        var spot = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            ("{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"reading\":\"\(slug)\",\"stage\":\"published\","
             + "\"coords\":{\"lat\":48,\"lng\":2},\"region\":{\(region)},\"hasImage\":\(hasImage),\"seasons\":[\(kinds)]}").utf8))
        spot.isIndexOnly = true
        return spot
    }

    /// 詳細（索引の印は「写真あり」でも、作者が欠けて写真は読めない・季節の案内は1件も残らない）
    private func detail(_ slug: String) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            ("{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"published\","
             + "\"image\":{\"url\":\"https://journey-photo.com/i/\(slug).jpg\"},\"seasonalGuide\":[{\"season\":\"x\",\"text\":\"\"}]}").utf8))
    }

    /// 🔴 詳細を重ねても、おすすめ順の並びは変わらない。前は `hasPhoto` と `hasSeason` が詳細を重ねると答えを変え、
    /// 詳細を読むたび（流す30行ごと）に行が入れ替わっていた
    func testRecommendedOrderDoesNotChangeWhenDetailsArrive() throws {
        let slugs = ["a", "b", "c", "d", "e", "f"]
        let flags = [true, true, false, true, false, true]
        let listed = try zip(slugs, flags).enumerated().map { i, pair in
            try spot(pair.0, hasImage: pair.1, seasonKinds: i % 2 == 0 ? ["winter"] : [])
        }
        let before = SpotListRules.sorted(listed, by: .recommended, month: 12, here: nil).map(\.spot.slug)
        // 先頭の3行だけ詳細を重ねる（流すと頭から頁ごとに重なる）
        let merged = try listed.enumerated().map { i, row in i < 3 ? row.merged(with: try detail(row.slug)) : row }
        XCTAssertFalse(merged[0].isIndexOnly, "前提: 詳細が重なっていない")
        let after = SpotListRules.sorted(merged, by: .recommended, month: 12, here: nil).map(\.spot.slug)
        XCTAssertEqual(before, after, "詳細を重ねたら並びが変わった")
        let country = SpotListRules.countryRows(merged, country: "フランス", category: nil, month: 12).map(\.spot.slug)
        XCTAssertEqual(country.count, slugs.count)
    }

    /// 並べる印は、索引の印があればそれ。印の無い古い行は、写真と季節の案内の文で決める
    func testListMarksPreferIndexMarks() throws {
        let marked = try spot("m", hasImage: true, seasonKinds: ["winter"]).merged(with: try detail("m"))
        XCTAssertTrue(marked.listHasPhoto)
        XCTAssertTrue(marked.listHasSeason("winter"))
        XCTAssertFalse(marked.listHasSeason("summer"))
        let plain = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_p\",\"slug\":\"p\",\"name\":\"p\",\"stage\":\"published\"}".utf8))
        XCTAssertFalse(plain.listHasPhoto)
        XCTAssertFalse(plain.listHasSeason("winter"))
    }

    /// 🔴 国が日本の外の行は、県の欄が47の名前と同じでも県に数えない（47都道府県の件数にも、県の段にも入れない）
    func testAbroadSpotIsNeverAPrefecture() throws {
        let abroad = try spot("fr", country: "フランス", prefecture: "京都府")
        let kyoto = try spot("kyoto", country: nil, prefecture: "京都府")
        XCTAssertNil(abroad.japanPrefecture)
        XCTAssertEqual(kyoto.japanPrefecture, "京都府")
        let counts = SearchPlaceCounts.count([abroad, kyoto, try spot("it", country: "イタリア")])
        XCTAssertEqual(counts.prefectures, ["京都府": 1], "海外の行を県に数えた")
        XCTAssertEqual(counts.abroad, 2, "海外の数が合わない")
        let keys = RegionList.sections(photos: [], spots: [abroad, kyoto], from: nil).map(\.key)
        XCTAssertEqual(keys, [.prefecture("京都府"), .country("フランス")])
        let list = SpotListRules.scoped([abroad, kyoto], kind: .prefecture("京都府"), here: nil)
        XCTAssertEqual(list.map(\.slug), ["kyoto"], "京都府の一覧に海外の行が入った")
    }

    /// 海外の入口を出すかは、数える前（既定）は 0
    func testAbroadCountDefaultsToZero() {
        XCTAssertEqual(SearchPlaceCounts().abroad, 0)
        XCTAssertNotEqual(SearchDestination.countries, SearchDestination.prefectures)
    }

    /// 🔴 印が無い索引だけの行は、詳細を重ねる前も後も「写真なし・この季節の案内なし」のまま（重ねたあとの写真や案内の文で変えない）
    func testUnmarkedIndexRowKeepsMarksAfterMerge() throws {
        var row = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_u\",\"slug\":\"u\",\"name\":\"u\",\"stage\":\"published\"}".utf8))
        row.isIndexOnly = true
        let full = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            ("{\"spotId\":\"sp_u\",\"slug\":\"u\",\"name\":\"u\",\"stage\":\"published\","
             + "\"image\":{\"url\":\"https://journey-photo.com/i/u.jpg\",\"author\":\"A\",\"license\":\"CC BY 4.0\"},"
             + "\"seasonalGuide\":[{\"season\":\"winter\",\"text\":\"雪\"}]}").utf8))
        let merged = row.merged(with: full)
        XCTAssertNotNil(merged.photo, "前提: 詳細の写真が読めていない")
        for spot in [row, merged] {
            XCTAssertFalse(spot.listHasPhoto)
            XCTAssertFalse(spot.listHasSeason("winter"))
        }
        // 古い置き場の行（最初から全部載っている）は、写真と案内の文で決める
        XCTAssertTrue(full.listHasPhoto)
        XCTAssertTrue(full.listHasSeason("winter"))
    }

    /// 日本の県に数えるかは1か所で決める（スタンプ帳・候補の件数・県の結びの表も）。国が海外なら数えない
    func testPrefectureDecisionIsSharedByAllCounters() throws {
        let abroad = try spot("fr", country: "フランス", prefecture: "京都府")
        let japan = try spot("kyoto", country: nil, prefecture: "京都府")
        XCTAssertEqual(SearchSuggestions.Index(spots: [abroad, japan]).prefectureCounts, ["京都府": 1])
        let resolver = PrefectureResolver(spots: [abroad, japan])
        XCTAssertNil(resolver.spotPrefectures["sp_fr"])
        XCTAssertEqual(resolver.spotPrefectures["sp_kyoto"], "京都府")
    }

    /// 「海外の国と地域から選ぶ」: 読めなかった・海外が0件は出さない。読み込み中と数える間は骨組み。数え終えて海外があれば出す
    func testCountriesEntryDecision() {
        XCTAssertEqual(CountriesEntry.make(load: .failed, hasSpots: true, abroad: 5), .hidden)
        XCTAssertEqual(CountriesEntry.make(load: .loading, hasSpots: false, abroad: nil), .loading)
        XCTAssertEqual(CountriesEntry.make(load: .ready, hasSpots: true, abroad: nil), .loading)
        XCTAssertEqual(CountriesEntry.make(load: .ready, hasSpots: true, abroad: 0), .hidden)
        XCTAssertEqual(CountriesEntry.make(load: .ready, hasSpots: true, abroad: 3), .shown)
        XCTAssertEqual(CountriesEntry.make(load: .ready, hasSpots: false, abroad: nil), .hidden)
    }
}
