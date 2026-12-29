import XCTest
@testable import JourneyPhoto

/// 旅の下書きの札を、帰った日から出す（2026-12-28 owner「帰った後にアップする」・`DevelopTrips.isBackHome`）
final class ReturnHomeTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private let home = (lat: 35.68, lng: 139.76)

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// 宮城の2泊3日（12/26〜28）。最後の写真は 28 日の `lastHour` 時。`extra` は旅先でない写真も足せる
    private func trip(lastHour: Int = 13, extra: [LibraryShot] = []) -> LibraryTrip {
        var shots = [
            LibraryShot(id: "o1", date: at(26, 10), lat: 38.1361, lng: 140.4494),
            LibraryShot(id: "o2", date: at(26, 11), lat: 38.1362, lng: 140.4495),
            LibraryShot(id: "o3", date: at(27, 9), lat: 38.1363, lng: 140.4496),
            LibraryShot(id: "f1", date: at(27, 14), lat: 38.0436, lng: 140.5311),
            LibraryShot(id: "f2", date: at(28, lastHour), lat: 38.0437, lng: 140.5312),
        ]
        shots += extra
        return LibraryTrips.find(shots, home: home, timeZone: tokyo)[0]
    }

    private func spots() throws -> [OfficialSpot] {
        [
            try AskSamples.spot("okama", name: "御釜", prefecture: "宮城県", city: "蔵王町", lat: 38.1361, lng: 140.4494),
            try AskSamples.spot("fox", name: "宮城蔵王キツネ村", prefecture: "宮城県", city: "白石市", lat: 38.0436, lng: 140.5311),
        ]
    }

    // MARK: - 帰った日から出す

    /// 家の近くの写真が1枚あれば、その日のうちに出す
    func testCardShowsOnTheDayOfReturnWhenAPhotoWasTakenNearHome() {
        let back = trip(extra: [LibraryShot(id: "h", date: at(28, 17), lat: 35.69, lng: 139.70)])
        XCTAssertTrue(back.hasPhotoBackHome)
        XCTAssertEqual(DevelopTrips.candidate(books: [back], now: at(28, 17, 30), closed: [], timeZone: tokyo)?.id, back.id)
        // 載せたコマを外しても、日を切り直しても、帰ったことは忘れない
        XCTAssertTrue(LibraryTrips.recut(back, timeZone: tokyo).hasPhotoBackHome)
        XCTAssertTrue(LibraryTrips.keeping(back, shots: back.shots, postedCount: 1).hasPhotoBackHome)
        // 出かける前に家の近くで撮った写真は、帰った印にしない
        let before = trip(extra: [LibraryShot(id: "h", date: at(26, 6), lat: 35.69, lng: 139.70)])
        XCTAssertFalse(before.hasPhotoBackHome)
    }

    /// 帰り道に撮らなかった人は、その日の夜に出す
    func testCardShowsThatEveningWithoutAPhotoNearHome() {
        let quiet = trip(lastHour: 13)
        let show = { (now: Date) in DevelopTrips.candidate(books: [quiet], now: now, closed: [], timeZone: self.tokyo) != nil }
        XCTAssertFalse(show(at(28, 17)), "夕方より前に出した")
        XCTAssertTrue(show(at(28, 18)), "帰った日の夜に出ない")
    }

    /// 旅の途中の人に「帰った」と言わない: 夕食を撮った夜、宿で寝た翌朝、日付のある旅行プランの最中
    func testNeverShowsInTheMiddleOfATrip() {
        let dinner = trip(lastHour: 19)
        let show = { (trip: LibraryTrip, now: Date) in
            DevelopTrips.candidate(books: [trip], now: now, closed: [], timeZone: self.tokyo) != nil
        }
        XCTAssertFalse(show(dinner, at(28, 22)), "夕食を撮った夜に、帰ったと決めた")
        XCTAssertFalse(show(dinner, at(29, 8)), "宿で寝た翌朝に、帰ったと決めた")
        XCTAssertTrue(show(dinner, at(29, 12)))

        let plan = TripPlan(planId: "p", title: "宮城", startDate: "2026-12-26", endDate: "2026-12-30", createdAt: nil)
        XCTAssertTrue(DevelopTrips.isTravelling(dinner, plans: [plan], today: "2026-12-29"))
        XCTAssertFalse(DevelopTrips.isTravelling(dinner, plans: [plan], today: "2026-12-30"), "帰る日になっても出さない")
        let back = trip(extra: [LibraryShot(id: "h", date: at(28, 17), lat: 35.69, lng: 139.70)])
        XCTAssertFalse(DevelopTrips.isTravelling(back, plans: [plan], today: "2026-12-29"), "早く帰った人にも出さない")
    }

    /// 公開した投稿が少ない人でも、旅の下書きがある日は1番目。今日の写真の札は今までの順位のまま
    func testTripDraftComesFirstForNewcomers() throws {
        let theme = HomeTopCard.Choice.theme
        let season = HomeTopCard.Choice.inSeason(spot: try spots()[0], season: "winter", guide: "")
        let ready = HomeTopCard.Choice.bookReady(trip: TripBook.Trip(id: "t", place: "", start: Date(), end: Date(), photos: []))
        let all = [ready, .develop(trip: trip(), name: nil), .swipe(cover: nil), season, theme]
        for audience in [HomeTopCard.Audience.newcomer, .regular] {
            let shown = HomeTopCard.arrange(all, audience: audience)
            XCTAssertEqual(shown.first?.slot, "develop", "\(audience)")
            XCTAssertEqual(shown.count, 3)
            XCTAssertTrue(shown.contains(theme))
        }
        let shots = (0..<3).map { LibraryShot(id: "t\($0)", date: at(28, 9 + $0), lat: 35.68, lng: 139.76) }
        let today = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], now: at(28, 15), timeZone: tokyo))
        let withToday = HomeTopCard.arrange([.develop(trip: today, name: nil), .swipe(cover: nil), season, theme], audience: .newcomer)
        XCTAssertEqual(withToday.first, theme)
    }

    // MARK: - やめた人には札が戻る

    /// 札が下りるのは写真が上がったときだけ。旅先でさらに撮ったら、また出る。残りは投稿の入口に並ぶ
    func testCardLeavesOnlyAfterPosting() throws {
        let suite = "ReturnHomeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevelopProgressStore(defaults: defaults)
        let first = trip(lastHour: 10)
        XCTAssertTrue(store.hidden(for: "me", books: [first]).isEmpty)
        store.markPosted(first, for: "me")
        XCTAssertEqual(store.hidden(for: "me", books: [first]), [first.id])
        XCTAssertTrue(store.closed(for: "me").isEmpty, "残りの写真を載せる入口まで閉じた")
        let longer = trip(lastHour: 15)
        XCTAssertEqual(longer.id, first.id)
        XCTAssertTrue(store.hidden(for: "me", books: [longer]).isEmpty, "旅が続いたのに札が戻らない")
    }
}
