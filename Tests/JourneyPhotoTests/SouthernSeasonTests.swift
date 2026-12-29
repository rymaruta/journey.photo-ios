import XCTest
@testable import JourneyPhoto

/// 南半球の観光スポットの季節（半年ずれる）。12月のシドニーで、6月から10月の冬の案内が「いま」と出ていた
final class SouthernSeasonTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!

    private func spot(_ id: String, lat: Double?) throws -> OfficialSpot {
        let coords = lat.map { ",\"coords\":{\"lat\":\($0),\"lng\":150}" } ?? ""
        let json = """
        {"spotId":"\(id)","slug":"\(id)","name":"[\(id)]","stage":"published"\(coords),
         "seasonalGuide":[{"season":"summer","text":"夏の案内"},{"season":"winter","text":"冬の案内"}]}
        """
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private func date(_ ymd: String) throws -> Date { try XCTUnwrap(TripPlanText.date(fromYMD: ymd)) }

    /// 緯度が負なら逆の季節。分からなければ北半球
    func testSeasonByLatitude() throws {
        XCTAssertEqual(SpotBodyText.season(ofMonth: 12, latitude: -33.9), "summer")
        XCTAssertEqual(SpotBodyText.season(ofMonth: 4, latitude: -33.9), "autumn")
        XCTAssertEqual(SpotBodyText.season(ofMonth: 12, latitude: 35), "winter")
        XCTAssertEqual(SpotBodyText.season(ofMonth: 12, latitude: nil), "winter")
        XCTAssertEqual(SpotBodyText.currentSeason(now: try date("2026-12-28"), latitude: -33.9, timeZone: utc), "summer")
    }

    /// 旅行プランの12月の日には、夏の案内を「夏（12月）」と添える
    func testTripDayUsesTheLocalSeason() throws {
        XCTAssertEqual(TripDraft.seasonLine(try spot("sydney", lat: -33.9), ymd: "2026-12-24"), "夏（12月）\u{2002}夏の案内")
        XCTAssertEqual(TripDraft.seasonLine(try spot("kyoto", lat: 35), ymd: "2026-12-24"), "冬（12月）\u{2002}冬の案内")
    }

    /// 写真から選ぶ札のひとこと
    func testPickerHint() throws {
        let hint = TripPicker.seasonHint(try spot("sydney", lat: -33.9), now: try date("2026-12-24"), timeZone: utc)
        XCTAssertEqual(hint?.text, "夏の案内")
    }

    /// ホーム: 冬を名乗る段には南半球を入れず、行きたい場所の札はその土地の季節で出す
    func testHomeCards() throws {
        let today = try date("2026-12-24")
        let spots = [try spot("sp_a_sydney", lat: -33.9), try spot("sp_b_kyoto", lat: 35)]
        let guides = HomeTopCard.seasonGuides(today: today, spots: spots)
        XCTAssertEqual(guides.season, "winter")
        XCTAssertEqual(guides.rows.map(\.spot.spotId), ["sp_b_kyoto"])
        XCTAssertEqual(HomeTopCard.wishlistSeason(today: today, spots: spots, wishlist: [SavedSpotKey.official("sp_a_sydney")]),
                       .wishlistSeason(spot: spots[0], season: "summer", guide: "夏の案内"))
    }

    /// 季節の知らせ: 1通で言う季節は1つ。日本と同じ季節の場所を先にし、無ければその土地の季節で知らせる
    func testReminderNamesTheLocalSeason() throws {
        let sydney = try spot("sydney", lat: -33.9), kyoto = try spot("kyoto", lat: 35)
        let now = try date("2026-10-10")
        func plan(_ spots: [OfficialSpot]) -> SeasonReminder.Plan? {
            SeasonReminder.plan(now: now, spots: [sydney, kyoto], wishlist: Set(spots.map { SavedSpotKey.official($0.slug) }),
                                calendar: TripPlanText.calendar)
        }
        XCTAssertEqual(plan([sydney])?.season, "summer")
        XCTAssertEqual(plan([sydney])?.body, "行きたい場所の「[sydney]」に夏の撮影ガイドがあります。")
        XCTAssertEqual(plan([sydney, kyoto])?.season, "winter")
        XCTAssertEqual(plan([sydney, kyoto])?.slugs, ["kyoto"])
    }

    /// 一覧の「おすすめ」は、その土地でいまの季節の案内がある所が先
    func testRecommendedOrder() throws {
        func only(_ id: String, _ season: String) throws -> OfficialSpot {
            try JSONDecoder.api.decode(OfficialSpot.self, from: Data("""
            {"spotId":"\(id)","slug":"\(id)","name":"\(id)","stage":"published","coords":{"lat":-33.9,"lng":150},
             "seasonalGuide":[{"season":"\(season)","text":"x"}]}
            """.utf8))
        }
        let rows = SpotListRules.sorted([try only("a", "winter"), try only("b", "summer")], by: .recommended, month: 12, here: nil)
        XCTAssertEqual(rows.map(\.spot.spotId), ["b", "a"])
    }

    /// 投稿の題の候補（決まった文の型）と、AI に渡す材料
    func testPostTitleIdeas() {
        var input = PostSuggest.Input(place: "シドニー", takenOn: "2026-12-24", latitude: -33.9)
        XCTAssertEqual(PostTitleIdeas.titles(input), ["夏のシドニー"])
        XCTAssertTrue(PostSuggest.prompt(input).contains("2026年12月24日（夏）"), PostSuggest.prompt(input))
        let south = PostSuggest.key(input)
        input.latitude = 35
        XCTAssertEqual(PostTitleIdeas.titles(input), ["冬のシドニー"])
        XCTAssertNotEqual(PostSuggest.key(input), south, "季節が変わるのに候補を作り直さない")
    }
}
