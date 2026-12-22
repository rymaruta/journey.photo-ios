import XCTest
@testable import JourneyPhoto

/// 旅のストーリーをハイライトにまとめる提案（板 43h・`StoryTripHighlight`）
final class StoryTripHighlightTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }
    private let now = ServerDate.parse("2026-12-18T03:00:00Z")!

    private func story(_ id: String, _ day: String, _ location: String? = nil, video: Bool = false,
                       coords: (Double, Double)? = nil, audience: String? = nil) throws -> Story {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x.test/\(id)\"", "\"userId\":\"me\"",
                      "\"createdAt\":\"\(day)T05:00:00.000Z\"", "\"mediaType\":\"\(video ? "video" : "image")\""]
        if let location { fields.append("\"location\":\"\(location)\"") }
        if let audience { fields.append("\"audience\":\"\(audience)\"") }
        if let coords { fields.append("\"coords\":{\"lat\":\(coords.0),\"lng\":\(coords.1)}") }
        return try JSONDecoder.api.decode(Story.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func highlight(cover: String) throws -> Highlight {
        try JSONDecoder.api.decode(Highlight.self, from: Data(
            "{\"id\":\"h\",\"title\":\"t\",\"count\":1,\"cover\":{\"src\":\"\(cover)\",\"mediaType\":\"image\"}}".utf8))
    }

    private func suggest(_ archive: [Story], highlights: [Highlight] = [], closed: Set<String> = [],
                         now: Date? = nil) -> StoryTripHighlight.Suggestion? {
        StoryTripHighlight.suggestion(archive: archive, highlights: highlights, closed: closed,
                                      region: { StoryTripHighlight.region(of: $0, resolver: .empty) },
                                      now: now ?? self.now, calendar: calendar)
    }

    private func kyoto() throws -> [Story] {
        [try story("k3", "2026-12-16", "京都府京都市"), try story("v", "2026-12-15", video: true),
         try story("k1", "2026-12-14", "京都府京都市"), try story("k2", "2026-12-15", "嵐山, 京都府")]
    }

    func testATripIsBundledInOrderWithTheVideoInsideIt() throws {
        let s = try XCTUnwrap(suggest(try kyoto()))
        XCTAssertEqual(s.storyIds.first, "k1")
        XCTAssertEqual(Set(s.storyIds), ["k1", "k2", "k3", "v"], "旅の間の動画が抜けた")
        XCTAssertEqual(s.storyIds.last, "k3")
        XCTAssertEqual(s.title, "京都")
        XCTAssertEqual(StoryTripHighlight.dateRange(s, calendar: calendar), "12月14日〜16日")
        XCTAssertEqual(StoryTripHighlight.heading(s), "京都のストーリー 4本を、ハイライトにまとめる")
    }

    /// 毎週載せている近所は旅にしない。帰ってからの近所の1本があっても、その手前の旅を出す
    func testTheUsualPlaceIsNotATrip() throws {
        let home = try ["2026-11-02", "2026-11-10", "2026-11-18", "2026-11-26", "2026-12-13", "2026-12-17"]
            .enumerated().map { try story("t\($0.offset)", $0.element, "東京都渋谷区") }
        XCTAssertNil(suggest(home), "近所のストーリーをまとめようとした")
        let s = try XCTUnwrap(suggest(home + (try kyoto())))
        XCTAssertEqual(s.title, "京都")
        XCTAssertFalse(s.storyIds.contains { $0.hasPrefix("t") }, "近所の1本が混ざった")
    }

    /// 1回の旅は、日数が長くても「ふだんいる所」にならない
    func testOneLongTripIsStillATrip() throws {
        let trip = try (1...16).map { try story("f\($0)", String(format: "2026-12-%02d", $0), "パリ, フランス") }
        XCTAssertEqual(suggest(trip)?.title, "フランス")
    }

    /// 親しい友達だけの1本は材料にしない（場所の名前がフォロワー全員に出る・2026-12-22）
    func testCloseFriendsStoriesDoNotNameTheHighlight() throws {
        let secret = try story("s", "2026-12-15", "大阪府大阪市", audience: "close")
        let s = try XCTUnwrap(suggest(try kyoto() + [secret]))
        XCTAssertEqual(s.title, "京都", "親しい友達にだけ見せた場所が名前に出た")
        XCTAssertFalse(s.storyIds.contains("s"))
    }

    func testTwoStoriesOrAnOldTripAreNotSuggested() throws {
        XCTAssertNil(suggest([try story("a", "2026-12-14", "京都府"), try story("b", "2026-12-15", "京都府")]))
        XCTAssertNil(suggest(try kyoto(), now: ServerDate.parse("2027-01-10T03:00:00Z")!), "昔の旅を持ち出した")
        XCTAssertNil(suggest([try story("a", "2026-12-14"), try story("b", "2026-12-15"), try story("c", "2026-12-16")]),
                     "場所の分からない束に名前は付けられない")
    }

    /// 断った束・もうまとめた束は出さない（1本でも重なれば同じ旅）
    func testAnsweredTripsDoNotComeBack() throws {
        XCTAssertNil(suggest(try kyoto(), closed: ["k2"]))
        XCTAssertNil(suggest(try kyoto(), highlights: [try highlight(cover: "https://x.test/k1")]), "自分で作った分と重ねた")
        XCTAssertNotNil(suggest(try kyoto(), highlights: [try highlight(cover: "https://x.test/other")]))
        let full = try (0..<HighlightService.perUser).map { _ in try highlight(cover: "https://x.test/other") }
        XCTAssertNil(suggest(try kyoto(), highlights: full), "上限に当たる人に出すと、押しても断られる")
    }

    /// 間が空いたら別の旅。出すのは新しい方だけ
    func testAGapSplitsTrips() throws {
        let old = try ["2026-12-05", "2026-12-06", "2026-12-07"].enumerated()
            .map { try story("o\($0.offset)", $0.element, "大阪府") }
        let s = try XCTUnwrap(suggest(old + (try kyoto())))
        XCTAssertEqual(s.title, "京都")
        XCTAssertFalse(s.storyIds.contains("o0"))
    }

    func testTitlesOfSeveralPlacesFitTheServerLimit() {
        XCTAssertEqual(StoryTripHighlight.title(of: ["京都府", "大阪府", "京都府"]), "京都と大阪")
        XCTAssertEqual(StoryTripHighlight.title(of: ["大阪府", "京都府", "京都府", "奈良県"]), "京都ほか")
        let long = String(repeating: "あ", count: 40)
        XCTAssertLessThanOrEqual(StoryTripHighlight.title(of: [long]).utf16.count, HighlightService.titleMax)
    }

    /// 国の名前は日本の外だけ。「タイル」を「タイ」に読まない。「日本」では広すぎる
    func testRegionsDoNotMistakeWordsForCountries() throws {
        let region = { (s: Story) in StoryTripHighlight.region(of: s, resolver: .empty) }
        XCTAssertEqual(region(try story("a", "2026-12-14", "タイルの広場", coords: (35.0, 135.7))), "タイルの広場")
        XCTAssertEqual(region(try story("b", "2026-12-14", "山中湖, 日本")), "山中湖")
        XCTAssertEqual(region(try story("c", "2026-12-14", "バンコク, タイ")), "タイ")
        XCTAssertNil(region(try story("d", "2026-12-14")))
    }

    /// 県名の無い撮影地は、座標の近くの観光スポットの県で読む
    func testCoordinatesGiveThePrefecture() throws {
        let resolver = PrefectureResolver(spotPrefectures: [:], anchors: [
            .init(coords: Photo.Coords(lat: 35.33, lng: 139.55), prefecture: "神奈川県")])
        let s = try story("a", "2026-12-14", "明月院", coords: (35.33, 139.55))
        XCTAssertEqual(StoryTripHighlight.region(of: s, resolver: resolver), "神奈川県")
        XCTAssertTrue(StoryTripHighlight.needsSpotIndex([s]))
        XCTAssertFalse(StoryTripHighlight.needsSpotIndex(try kyoto()), "要らないのに索引を読みに行く")
    }

    /// 表紙は写真から（動画は輪の絵として読めない）
    func testTheCoverIsAPhoto() throws {
        let s = try XCTUnwrap(suggest([try story("v", "2026-12-14", "京都府", video: true),
                                       try story("p", "2026-12-15", "京都府"), try story("q", "2026-12-16", "京都府")]))
        XCTAssertEqual(s.storyIds.first, "v")
        XCTAssertEqual(s.cover?.id, "p")
    }

    func testClosedTripsAreKeptPerPersonAndRemoved() {
        let defaults = UserDefaults(suiteName: "StoryTripHighlightTests")!
        defaults.removePersistentDomain(forName: "StoryTripHighlightTests")
        let store = StoryTripHighlightStore(defaults: defaults)
        store.close(["a", "b"], userId: "me")
        store.close((0..<StoryTripHighlightStore.limit).map { "n\($0)" }, userId: "other")
        XCTAssertEqual(store.closed(userId: "me"), ["a", "b"])
        store.close(["z"], userId: "other")
        XCTAssertEqual(store.closed(userId: "other").count, StoryTripHighlightStore.limit, "控えが増え続ける")
        XCTAssertTrue(store.closed(userId: "other").contains("z"))
        store.removeData(for: "me")
        XCTAssertTrue(store.closed(userId: "me").isEmpty)
    }
}
