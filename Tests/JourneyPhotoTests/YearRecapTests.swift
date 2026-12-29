import XCTest
@testable import JourneyPhoto

/// 今年の旅（`YearRecap`・2026-12-12 案「次のおすすめ6案」の1）
final class YearRecapTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!

    private func photo(_ id: String, date: String? = nil, created: String? = nil, likes: Int? = nil,
                       place: String? = nil, published: Bool? = nil, audience: String? = nil,
                       coords: (Double, Double)? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"me\""]
        if let date { fields.append("\"date\":\"\(date)\"") }
        if let created { fields.append("\"createdAt\":\"\(created)\"") }
        if let likes { fields.append("\"likes\":\(likes)") }
        if let place { fields.append("\"location\":\"\(place)\"") }
        if let published { fields.append("\"published\":\(published)") }
        if let audience { fields.append("\"audience\":\"\(audience)\"") }
        if let coords { fields.append("\"coords\":{\"lat\":\(coords.0),\"lng\":\(coords.1)}") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func day(_ ymd: String) -> Date { TripPlanText.date(fromYMD: ymd)! }

    /// 2026 年の写真（春の京都、夏の那覇、秋の金沢、冬の札幌と1月の東京、パリ）
    private func year2026() throws -> [Photo] {
        [
            try photo("jan", date: "2026-01-10", likes: 2, place: "東京都 渋谷区", coords: (35.66, 139.70)),
            try photo("spring", date: "2026-04-03", likes: 5, place: "京都府 京都市", coords: (35.01, 135.77)),
            try photo("summer", date: "2026-07-20", likes: 1, place: "沖縄県 那覇市", coords: (26.21, 127.68)),
            try photo("paris", date: "2026-08-15", likes: 0, place: "パリ, フランス", coords: (48.86, 2.35)),
            try photo("autumn", date: "2026-11-02", likes: 42, place: "石川県 金沢市", coords: (36.56, 136.65)),
            try photo("dec", date: "2026-12-05", likes: 3, place: "北海道 札幌市", coords: (43.06, 141.35)),
        ]
    }

    // MARK: - 時期

    func testShowsInDecemberAndTheFirstWeekOfJanuary() {
        XCTAssertEqual(YearRecap.year(for: day("2026-12-01")), 2026)
        XCTAssertEqual(YearRecap.year(for: day("2026-12-31")), 2026)
        XCTAssertEqual(YearRecap.year(for: day("2027-01-07")), 2026)
        XCTAssertNil(YearRecap.year(for: day("2027-01-08")))
        XCTAssertNil(YearRecap.year(for: day("2026-11-30")))
        XCTAssertNil(YearRecap.year(for: day("2026-06-15")))
    }

    func testNoSummaryOutsideTheSeason() throws {
        XCTAssertNil(YearRecap.summary(today: day("2026-11-30"), myPhotos: try year2026(), timeZone: utc))
        XCTAssertNotNil(YearRecap.summary(today: day("2026-12-12"), myPhotos: try year2026(), timeZone: utc))
    }

    // MARK: - 数える写真

    func testNeedsEnoughPhotosInThatYear() throws {
        let few = Array(try year2026().prefix(YearRecap.minimumPhotos - 1))
        XCTAssertNil(YearRecap.summary(year: 2026, myPhotos: few, timeZone: utc))
        // 前の年の写真は数えない
        let lastYear = try photo("old", date: "2025-12-24")
        XCTAssertNil(YearRecap.summary(year: 2026, myPhotos: few + [lastYear], timeZone: utc))
    }

    /// 🔴 下書きと、公開範囲を絞った写真は使わない（ストーリーに載る絵に写るので）
    func testDraftsAndRestrictedPhotosAreLeftOut() throws {
        let secret = try photo("secret", date: "2026-05-01", likes: 99, place: "長野県 松本市", audience: "closeFriends")
        let draft = try photo("draft", date: "2026-05-02", likes: 99, place: "長野県 松本市", published: false)
        let summary = try XCTUnwrap(YearRecap.summary(year: 2026, myPhotos: try year2026() + [secret, draft], timeZone: utc))
        XCTAssertEqual(summary.photoCount, 6)
        XCTAssertEqual(summary.best?.id, "autumn")
        XCTAssertFalse(summary.prefectures.contains("長野"))
        XCTAssertFalse(summary.seasons.map(\.photo.id).contains("secret"))
    }

    // MARK: - 中身

    func testSummaryCountsPlacesAndPicksPhotos() throws {
        let summary = try XCTUnwrap(YearRecap.summary(year: 2026, myPhotos: try year2026(), timeZone: utc))
        XCTAssertEqual(summary.year, 2026)
        XCTAssertEqual(summary.photoCount, 6)
        XCTAssertEqual(summary.prefectures.count, 5)
        XCTAssertEqual(summary.foreignCountries, ["フランス"])
        XCTAssertGreaterThan(summary.kilometers, 10_000)
        XCTAssertEqual(summary.best?.id, "autumn")
        // 季節は春から順。冬は1月と12月から、いいねの多い12月
        XCTAssertEqual(summary.seasons.map(\.season), [.spring, .summer, .autumn, .winter])
        XCTAssertEqual(summary.seasons.map(\.photo.id), ["spring", "summer", "autumn", "dec"])
        // 札の写真は3枚まで・重ならない
        XCTAssertLessThanOrEqual(summary.covers.count, YearRecap.coverCount)
        XCTAssertEqual(Set(summary.covers.map(\.id)).count, summary.covers.count)
    }

    func testOnePhotoForEachMonthThatHasOne() throws {
        let more = try year2026() + [photo("aprLiked", date: "2026-04-20", likes: 9), photo("apr0", date: "2026-04-25"),
                                     photo("secretMay", date: "2026-05-01", likes: 99, audience: "friends")]
        let summary = try XCTUnwrap(YearRecap.summary(year: 2026, myPhotos: more, timeZone: utc))
        XCTAssertEqual(summary.months.map(\.month), [1, 4, 7, 8, 11, 12])
        // いいねの多い1枚。公開範囲を絞った写真は、その月に1枚しかなくても出さない
        XCTAssertEqual(summary.months.map(\.photo.id), ["jan", "aprLiked", "summer", "paris", "autumn", "dec"])
        XCTAssertTrue(summary.showsMonths)
    }

    func testFewMonthsStaySeasons() throws {
        let april = try (1...5).map { try photo("a\($0)", date: "2026-04-0\($0)") }
        let summary = try XCTUnwrap(YearRecap.summary(year: 2026, myPhotos: april, timeZone: utc))
        XCTAssertEqual(summary.months.map(\.photo.id).count, 1)
        XCTAssertFalse(summary.showsMonths)
    }

    /// 旅の記録からは1年中開ける。その年の写真が足りないうちは前の年
    func testLatestOpensAllYearAndFallsBackToLastYear() throws {
        let photos = try year2026()
        XCTAssertEqual(YearRecap.latest(today: day("2026-10-01"), myPhotos: photos, timeZone: utc)?.year, 2026)
        XCTAssertEqual(YearRecap.latest(today: day("2027-02-10"), myPhotos: photos, timeZone: utc)?.year, 2026)
        XCTAssertNil(YearRecap.latest(today: day("2028-02-10"), myPhotos: photos, timeZone: utc))
    }

    func testHeadlineWords() throws {
        let summary = try XCTUnwrap(YearRecap.summary(year: 2026, myPhotos: try year2026(), timeZone: utc))
        XCTAssertEqual(summary.headline.0, L("5つの県と1つの国を", "5 prefectures and 1 countries"))
        XCTAssertTrue(summary.headline.1.hasSuffix(L("km 旅しました", "km traveled")))
        XCTAssertEqual(summary.cardTitle, L("5つの県と1つの国を旅しました", "5 prefectures and 1 countries traveled"))
        XCTAssertEqual(YearRecap.counted(9), "9つの")
        XCTAssertEqual(YearRecap.counted(12), "12の")
        // 画面の字に「・」を使わない
        for text in [summary.headline.0, summary.headline.1, summary.cardTitle, summary.cardDetail, summary.eyebrow] {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
        }
    }

    func testWithoutPlacesTheHeadlineSaysThePhotoCount() throws {
        let plain = try (1...5).map { try photo("p\($0)", date: "2026-0\($0)-01") }
        let summary = try XCTUnwrap(YearRecap.summary(year: 2026, myPhotos: plain, timeZone: utc))
        XCTAssertEqual(summary.headline.0, L("5枚の写真を", "5 photos"))
        XCTAssertNil(summary.best, "いいねが無ければ「いちばんの1枚」は出さない")
        XCTAssertEqual(summary.stats.map(\.label).first, L("写真", "Photos"))
    }

    // MARK: - ホームの札

    func testHomeCardAppearsForRegularsInDecember() throws {
        let photos = try year2026()
        let now = day("2026-12-12").addingTimeInterval(12 * 3600)
        let all = HomeTopCard.cards(now: now, plans: [], myPhotos: photos, openedBookDays: [], timeZone: utc)
        XCTAssertTrue(all.contains { $0.slot == "yearRecap" })
        XCTAssertTrue(HomeTopCard.arrange(all, audience: .regular).contains { $0.slot == "yearRecap" })
        // 常連の表では旅の札（いちばん後ろは今日撮った写真の札）のすぐ後ろ（未ログインの人は自分の写真が無いので当たらない）
        let regular = HomeTopCard.priority(for: .regular)
        XCTAssertEqual(regular.firstIndex(of: "yearRecap"), regular.firstIndex(of: HomeTopCard.todayDraftKey).map { $0 + 1 })
        XCTAssertFalse(HomeTopCard.priority(for: .guest).contains("yearRecap"))
        // 12月でなければ出ない
        let june = day("2026-06-12").addingTimeInterval(12 * 3600)
        XCTAssertFalse(HomeTopCard.cards(now: june, plans: [], myPhotos: photos, openedBookDays: [], timeZone: utc)
            .contains { $0.slot == "yearRecap" })
    }

    func testMemoizedPhotoCardsCarryTheYearRecap() throws {
        let photos = try year2026()
        let now = day("2026-12-12").addingTimeInterval(12 * 3600)
        let memo = HomeTopCardMemo()
        let key = HomeTopCardMemo.PhotoCardsKey(myPhotos: photos, openedBookDays: [],
                                                today: HomeTopCard.today(now, in: utc), timeZone: utc)
        let before = HomeTopCard.cards(now: now, plans: [], myPhotos: photos, openedBookDays: [], timeZone: utc)
        let after = HomeTopCard.cards(now: now, plans: [], myPhotos: photos, openedBookDays: [],
                                      photoCards: memo.photoCards(key), timeZone: utc)
        XCTAssertEqual(after, before)
    }

    /// 「もう一度」は止まった操作をやり直す（保存で止まったのにストーリーを作り始めない・札 #1099）
    func testRetryRepeatsTheFailedAction() {
        for action in [YearRecapProgress.Action.save, .story] {
            var progress = YearRecapProgress()
            XCTAssertTrue(progress.begin(action))
            XCTAssertFalse(progress.begin(action == .save ? .story : .save), "動いている間に別の操作が始まる")
            progress.prepared(false)
            progress.end()
            XCTAssertEqual(progress.failed, action, "止まった操作と違うものをやり直す")
            // やり直している間は帯を残し、うまくいったら消す
            XCTAssertTrue(progress.begin(action))
            XCTAssertEqual(progress.failed, action)
            progress.prepared(true)
            progress.end()
            XCTAssertNil(progress.failed)
            XCTAssertNil(progress.working)
        }
        XCTAssertNotEqual(YearRecapProgress.title(.save), YearRecapProgress.title(.story))
    }
}
