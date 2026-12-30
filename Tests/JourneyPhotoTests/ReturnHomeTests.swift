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
        let longer = trip(lastHour: 15)
        XCTAssertEqual(longer.id, first.id)
        XCTAssertTrue(store.hidden(for: "me", books: [longer]).isEmpty, "旅が続いたのに札が戻らない")
    }

    // MARK: - 同じ写真を二度差し出さない（2026-12-29）

    /// 日帰りの旅と、同じ日の今日の写真。片方を送っている間、載せたあとは、もう片方も出さない
    func testTheSamePhotosAreNotOfferedTwice() throws {
        let suite = "ReturnHomeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevelopProgressStore(defaults: defaults)
        let shots = (0..<6).map { LibraryShot(id: "d\($0)", date: at(28, 9 + $0), lat: 38.1361, lng: 140.4494) }
        let dinner = (0..<2).map { LibraryShot(id: "h\($0)", date: at(28, 19, $0), lat: 35.68, lng: 139.76) }
        let day = LibraryTrips.find(shots + dinner, home: home, timeZone: tokyo)[0]
        let today = try XCTUnwrap(TodayDraft.trip(shots: shots + dinner, posted: [], now: at(28, 21), timeZone: tokyo))
        func shown(held: Set<String> = [], today: LibraryTrip? = nil) -> LibraryTrip? {
            DevelopTrips.homeDraft(books: [day], today: today, hidden: store.hidden(for: "me", books: [day] + (today.map { [$0] } ?? [])),
                                   held: held, posted: store.postedSpans(for: "me", except: today?.id), plans: [],
                                   todayKey: "2026-12-28", now: at(28, 21), timeZone: tokyo)
        }
        XCTAssertEqual(shown(today: today)?.id, day.id)
        XCTAssertNil(shown(held: ["d1"], today: today), "送っている写真が、今日の写真の札で出た")
        XCTAssertEqual(DevelopTrips.closed([], books: [day], held: ["d1"]), [day.id])
        XCTAssertTrue(DevelopTrips.closed([], books: [day], held: ["x"]).isEmpty)

        // 載せたあと: 残りは家の夕食の2枚だけ
        store.markPosted(day, for: "me")
        XCTAssertEqual(shown(today: today)?.shots.map(\.id), ["h0", "h1"], "載せた旅の残りが、今日の写真で出た")
    }

    /// 旅行プランから載せても、ホームの同じ旅の札が下りる。今日の写真を載せただけなら、旅の札は残る
    func testPostingUnderAnotherIdHidesTheSameTrip() throws {
        let suite = "ReturnHomeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevelopProgressStore(defaults: defaults)
        let book = trip()
        let today = try XCTUnwrap(TodayDraft.trip(shots: book.shots + [LibraryShot(id: "f3", date: at(28, 14), lat: 38.04, lng: 140.53)],
                                                  posted: [], now: at(28, 20), timeZone: tokyo))
        store.markPosted(today, for: "me")
        XCTAssertFalse(store.hidden(for: "me", books: [book]).contains(book.id), "今日の分だけ載せたのに、旅の札が下りた")
        let plan = try XCTUnwrap(TripHomecoming.trip(planId: "p", start: "2026-12-26", end: "2026-12-28", shots: book.shots, posted: [],
                                                     timeZone: tokyo))
        store.markPosted(plan, for: "me")
        XCTAssertTrue(store.hidden(for: "me", books: [book]).contains(book.id))
    }

    // MARK: - 2026-12-30 の直し

    /// 自分の写真を読めるまで、「まだ載せていない」と言わない。投稿の途中の写真は、旅でない投稿の分も外す
    func testHomeWaitsForMyPhotosAndLeavesOutPhotosBeingPosted() throws {
        let book = trip(), old = LibraryTrips.find((0..<5).map {
            LibraryShot(id: "old\($0)", date: at(23, 9 + $0), lat: 34.39, lng: 132.45)
        }, home: home, timeZone: tokyo)[0]
        func shown(loose: Set<String> = [], known: Bool = true) -> LibraryTrip? {
            DevelopTrips.homeDraft(books: [book, old], today: nil, hidden: [], held: [], loose: loose, posted: [], knowsPosted: known,
                                   plans: [], todayKey: "2026-12-29", now: at(29, 20), timeZone: tokyo)
        }
        XCTAssertEqual(shown()?.id, book.id)
        XCTAssertNil(shown(known: false), "載せた写真が分からないまま差し出した")
        XCTAssertEqual(shown(loose: ["o1", "f2"])?.shots.map(\.id), ["o2", "o3", "f1"], "グループに足している写真を、もう一度差し出した")
        XCTAssertEqual(shown(loose: ["o1"])?.postedCount, 0, "まだ上がっていない写真を、載せた枚数に数えた")
        XCTAssertNil(shown(loose: ["o1", "o2", "o3", "f1"]), "残りが1枚の旅か、代わりに古い旅を出した")
    }

    /// × で閉じた旅は、最初の写真を端末で消しても（旅の id が替わる）、旅先でさらに撮っても、また出ない
    func testClosedTripStaysClosedWhenItsFirstPhotoIsDeleted() throws {
        let suite = "ReturnHomeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevelopProgressStore(defaults: defaults)
        let book = trip()
        store.close(book, for: "me")
        let rest = LibraryTrips.find(Array(book.shots.dropFirst()) + [LibraryShot(id: "f3", date: at(28, 15), lat: 38.04, lng: 140.53)],
                                     home: home, timeZone: tokyo)[0]
        XCTAssertNotEqual(rest.id, book.id)
        XCTAssertEqual(store.hidden(for: "me", books: [rest]), [book.id, rest.id], "閉じた札がまた出た")
        // 同じ日の今日の写真の札は別。今日の札を閉じても、旅の札は閉じない
        let today = try XCTUnwrap(TodayDraft.trip(shots: rest.shots, posted: [], now: at(28, 20), timeZone: tokyo))
        XCTAssertFalse(store.hidden(for: "me", books: [today]).contains(today.id))
        let other = DevelopProgressStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite + ".b")))
        defer { UserDefaults(suiteName: suite + ".b")?.removePersistentDomain(forName: suite + ".b") }
        other.close(today, for: "me")
        XCTAssertFalse(other.hidden(for: "me", books: [book]).contains(book.id), "今日の札を閉じたら、旅の札まで消えた")
    }
}
