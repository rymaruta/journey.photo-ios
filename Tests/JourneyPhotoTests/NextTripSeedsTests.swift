import XCTest
@testable import JourneyPhoto

/// 次の旅の種（`NextTripSeeds`・2026-12-14 板 頁23 案5）
final class NextTripSeedsTests: XCTestCase {

    /// 2026-12-14（月）
    private let today = (year: 2026, month: 12, day: 14)
    private let tokyo = TimeZone(identifier: "Asia/Tokyo") ?? .current

    // MARK: - 材料

    private func photo(_ id: String, date: String? = nil, lat: Double? = nil, lng: Double? = nil) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "tags": [String]()]
        if let date { row["date"] = date }
        if let lat, let lng { row["coords"] = ["lat": lat, "lng": lng] }
        let data = try JSONSerialization.data(withJSONObject: row)
        return try JSONDecoder.api.decode(Photo.self, from: data)
    }

    private func spot(_ id: String, _ name: String, lat: Double, lng: Double, stage: String = "published") throws -> OfficialSpot {
        let json = #"{"spotId":"\#(id)","slug":"\#(id)","name":"\#(name)","stage":"\#(stage)","coords":{"lat":\#(lat),"lng":\#(lng)}}"#
        return try JSONDecoder().decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private func day(_ ymd: String) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        let (y, m, d) = try XCTUnwrap(TakenDay.ymd(ymd))
        return try XCTUnwrap(calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12)))
    }

    /// 2026-11-20〜22 の金沢の一冊。兼六園（結びの表で結ばれた写真）と、ひがし茶屋街の近く（座標だけ）で撮った
    private func book() throws -> TripBook.Trip {
        TripBook.Trip(id: "b", place: "金沢", start: try day("2026-11-20"), end: try day("2026-11-22"),
                      photos: [try photo("p1", lat: 36.5621, lng: 136.6623),
                               try photo("p2", lat: 36.5727, lng: 136.6668)],
                      timeZone: tokyo)
    }

    private func index() throws -> [OfficialSpot] {
        [try spot("sp_kenroku", "兼六園", lat: 36.5625, lng: 136.6625),
         try spot("sp_higashi", "ひがし茶屋街", lat: 36.5725, lng: 136.6666),
         try spot("sp_shirakawa", "白川郷", lat: 36.2577, lng: 136.9064),
         try spot("sp_noto", "見附島", lat: 37.4135, lng: 137.2766),
         try spot("sp_draft", "下書きの場所", lat: 36.6, lng: 136.6, stage: "review")]
    }

    private func plan(_ id: String = "p", start: String = "2026-11-20", end: String = "2026-11-22",
                      items: [TripItem]) -> TripPlan {
        TripPlan(planId: id, title: "金沢の旅", startDate: start, endDate: end, days: [TripDay(items: items)])
    }

    /// 兼六園のみんなの写真は4月が5枚、11月が1枚（11月は少なめ）
    private func feed() throws -> [Photo] {
        try (1...5).map { try photo("s\($0)", date: "2025-04-0\($0)") } + [try photo("n1", date: "2025-11-21")]
    }

    private var links: SpotPhotoLinks {
        SpotPhotoLinks(links: ["p1": "sp_kenroku", "s1": "sp_kenroku", "s2": "sp_kenroku", "s3": "sp_kenroku",
                               "s4": "sp_kenroku", "s5": "sp_kenroku", "n1": "sp_kenroku"])
    }

    // MARK: - 旅行プランを選ぶ

    func testPicksThePlanThatOverlapsTheBookTheMost() throws {
        let short = plan("short", start: "2026-11-22", end: "2026-11-25", items: [])
        let long = plan("long", start: "2026-11-19", end: "2026-11-23", items: [])
        let other = plan("other", start: "2026-10-01", end: "2026-10-03", items: [])
        let undated = TripPlan(planId: "undated", title: "日付なし")
        XCTAssertEqual(NextTripSeeds.plan(for: try book(), in: [short, long, other, undated])?.planId, "long")
        XCTAssertNil(NextTripSeeds.plan(for: try book(), in: [other, undated]))
    }

    func testTripMonthUsesTheBooksTimeZone() throws {
        XCTAssertEqual(NextTripSeeds.tripMonth(try book()), 11)
    }

    // MARK: - 種

    /// 行けなかった場所が先、季節を変えてまた行く場所が後。行った所・近くで撮った所・座標の無い所は入れない
    func testSeedsListMissedPlacesThenAnotherSeason() throws {
        let trip = try book()
        let plan = plan(items: [.spot(spotId: "sp_kenroku", note: nil), .spot(spotId: "sp_higashi", note: nil),
                                .spot(spotId: "sp_shirakawa", note: nil), .spot(spotId: "sp_gone", note: nil),
                                .location(slug: "unknown", note: nil)])
        let seeds = NextTripSeeds.seeds(book: trip, plan: plan, index: try index(), places: [], feed: try feed(),
                                        links: links, today: today)
        XCTAssertEqual(seeds.map(\.name), ["白川郷", "兼六園"])
        XCTAssertEqual(seeds.map(\.kind), [.missed, .season(month: 4)])
        XCTAssertEqual(seeds[0].seasonLabel(tripMonth: 11), SpotBodyText.seasonLabel("autumn"))
        XCTAssertEqual(seeds[1].seasonLabel(tripMonth: 11), SpotBodyText.seasonLabel("spring"))
        XCTAssertEqual(seeds[1].why, "みんなの写真は4月がいちばん多い場所です")
    }

    /// 旅行プランが無くても、季節の種は出る。季節が同じなら出さない
    func testSeasonSeedOnlyWhenTheBestMonthIsAnotherSeason() throws {
        let trip = try book()
        let spring = NextTripSeeds.seeds(book: trip, plan: nil, index: try index(), places: [], feed: try feed(),
                                         links: links, today: today)
        XCTAssertEqual(spring.map(\.kind), [.season(month: 4)])

        let autumnFeed = try (1...5).map { try photo("s\($0)", date: "2025-10-0\($0)") }
        let autumn = NextTripSeeds.seeds(book: trip, plan: nil, index: try index(), places: [], feed: autumnFeed,
                                         links: links, today: today)
        XCTAssertTrue(autumn.isEmpty, "10月と11月は同じ秋")
    }

    /// 旅の月にもよく撮られている場所は、季節を変える理由にならない
    func testSeasonSeedNeedsTheTripMonthToBeQuiet() throws {
        let busy = try feed() + [try photo("n2", date: "2024-11-20"), try photo("n3", date: "2023-11-20")]
        var table = links.links
        table["n2"] = "sp_kenroku"
        table["n3"] = "sp_kenroku"
        let seeds = NextTripSeeds.seeds(book: try book(), plan: nil, index: try index(), places: [], feed: busy,
                                        links: SpotPhotoLinks(links: table), today: today)
        XCTAssertTrue(seeds.isEmpty, "4月5枚、11月3枚は少なめではない")
    }

    func testAtMostThreeSeedsAndNoDuplicates() throws {
        let far = ["sp_shirakawa", "sp_noto"]
        let plan = plan(items: (far + far).map { .spot(spotId: $0, note: nil) })
        let seeds = NextTripSeeds.seeds(book: try book(), plan: plan, index: try index(), places: [], feed: try feed(),
                                        links: links, today: today)
        XCTAssertEqual(seeds.map(\.name), ["白川郷", "見附島", "兼六園"])
        XCTAssertLessThanOrEqual(seeds.count, NextTripSeeds.maximum)
    }

    func testMissedNeedsCoordsAndNoNearbyPhoto() throws {
        let shirakawa = TripDraft.place(spot: try spot("sp_shirakawa", "白川郷", lat: 36.2577, lng: 136.9064))
        let near = Photo.Coords(lat: 36.2580, lng: 136.9060)
        XCTAssertTrue(NextTripSeeds.missed(shirakawa, visitedSpots: [], shotAt: []))
        XCTAssertFalse(NextTripSeeds.missed(shirakawa, visitedSpots: [], shotAt: [near]), "近くで撮った")
        XCTAssertFalse(NextTripSeeds.missed(shirakawa, visitedSpots: ["sp_shirakawa"], shotAt: []), "結ばれた写真がある")
        let unknown = TripDraft.place(for: .location(slug: "x", note: nil), index: [], places: [])
        XCTAssertFalse(NextTripSeeds.missed(unknown, visitedSpots: [], shotAt: []), "座標が無いと行ったか分からない")
    }

    // MARK: - 下書き

    func testDraftsGroupMissedPlacesAndTakeTheFirstSeason() throws {
        let trip = try book()
        let plan = plan(items: [.spot(spotId: "sp_shirakawa", note: nil), .spot(spotId: "sp_noto", note: nil)])
        let seeds = NextTripSeeds.seeds(book: trip, plan: plan, index: try index(), places: [], feed: try feed(),
                                        links: links, today: today)
        let drafts = NextTripSeeds.drafts(seeds, tripMonth: 11, today: today)
        XCTAssertEqual(drafts.map(\.name), ["行けなかった場所をまわる", "4月の兼六園"])
        XCTAssertEqual(drafts[0].places.map(\.name), ["白川郷", "見附島"])
        XCTAssertEqual(drafts[0].start, "2027-11-06")
        XCTAssertEqual(drafts[1].start, "2027-04-03")
        XCTAssertEqual(drafts[1].places.map(\.name), ["兼六園"])
        XCTAssertTrue(NextTripSeeds.drafts([], tripMonth: 11, today: today).isEmpty)
    }

    func testDraftNoteAndStartLabel() throws {
        let now = try day("2026-12-14")
        XCTAssertEqual(NextTripSeeds.startLabel("2027-04-03", now: now), "2027年4月3日（土）")
        XCTAssertNil(NextTripSeeds.startLabel(nil, now: now))
        let draft = NextTripSeeds.Draft(kind: .missed, name: "行けなかった場所をまわる", start: "2027-11-06",
                                        places: [TripDraft.place(spot: try spot("sp_a", "白川郷", lat: 36.2, lng: 136.9)),
                                                 TripDraft.place(spot: try spot("sp_b", "見附島", lat: 37.4, lng: 137.2))])
        XCTAssertEqual(draft.note(now: now), "2027年11月6日（土）から。白川郷、見附島")
    }

    // MARK: - 言葉

    func testWordingFollowsTheScreenRules() throws {
        let seeds = NextTripSeeds.seeds(book: try book(),
                                        plan: plan(items: [.spot(spotId: "sp_shirakawa", note: nil)]),
                                        index: try index(), places: [], feed: try feed(), links: links, today: today)
        let words = [NextTripSeeds.eyebrow, NextTripSeeds.makeTitle, NextTripSeeds.sheetTitle, NextTripSeeds.sheetNote,
                     NextTripSeeds.sheetButton, NextTripSeeds.madeLine("冬の金沢")] + seeds.map(\.why)
        for word in words {
            for banned in ["・", "·", "捨てる", "撮りどき", "この場所"] {
                XCTAssertFalse(word.contains(banned), "「\(word)」に「\(banned)」")
            }
        }
        XCTAssertEqual(NextTripSeeds.madeLine("冬の金沢"), "旅行プラン「冬の金沢」を作りました")
    }

    /// 自分の一冊にだけ、奥付の上に置く
    func testSectionSitsOnlyInYourOwnBook() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Trips/TripBookView.swift")
        XCTAssertTrue(view.contains("if isMine {\n                    NextTripSeedsSection(book: book)"))
        let section = try XCTUnwrap(view.range(of: "NextTripSeedsSection(book: book)"))
        let colophon = try XCTUnwrap(view.range(of: "TripBookColophon(note:"))
        XCTAssertLessThan(section.lowerBound, colophon.lowerBound)
    }
}
