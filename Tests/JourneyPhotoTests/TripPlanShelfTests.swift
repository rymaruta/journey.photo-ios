import XCTest
@testable import JourneyPhoto

/// 旅の本棚の白い本（これからの旅行プラン・`TripPlanShelf`・2026-12-23 owner 承認）
final class TripPlanShelfTests: XCTestCase, TripShelfFixture {

    private typealias Shelf = TripPlanShelf

    private func draft(_ id: String = "p", title: String = "金沢の旅", start: String? = "2027-01-10", end: String? = "2027-01-12",
                       days: [[Shelf.Place]] = [[.init(name: "兼六園", prefecture: "石川県"), .init(name: "金沢城公園", prefecture: "石川県")],
                                                [.init(name: "ひがし茶屋街", prefecture: "石川県")], []]) -> Shelf.Draft {
        Shelf.Draft(planId: id, title: title, start: start, end: end, days: days)
    }

    private func plan(_ draft: Shelf.Draft, photos: [Photo] = [], today: String) throws -> Shelf.Plan {
        try XCTUnwrap(Shelf.plan(draft, photos: photos, today: today))
    }

    private func photoBook(_ id: String, _ start: String, _ end: String, photos: Int = 2) throws -> TripBookshelf.Book {
        let list = try (0..<photos).map { try photo("\(id)-\($0)", date: start) }
        return TripBookshelf.book(TripBook.Trip(id: id, place: "金沢", start: try XCTUnwrap(TripPlanText.date(fromYMD: start)),
                                                end: try XCTUnwrap(TripPlanText.date(fromYMD: end)), photos: list))
    }

    // MARK: - 帯

    func testBandCountsDaysFromTheDeviceToday() {
        func band(_ start: String?, _ end: String?, _ today: String) -> Shelf.Band? { Shelf.band(start: start, end: end, today: today) }
        XCTAssertEqual(band("2027-01-10", "2027-01-12", "2026-12-23"), .days(18))
        XCTAssertEqual(band("2027-12-23", nil, "2026-12-23"), .days(365))
        XCTAssertEqual(band("2027-01-10", "2027-01-12", "2027-01-08"), .days(2))
        XCTAssertEqual(band("2027-01-10", "2027-01-12", "2027-01-09"), .tomorrow)
        XCTAssertEqual(band("2027-01-10", "2027-01-12", "2027-01-10"), .today)
        XCTAssertEqual(band("2027-01-10", "2027-01-12", "2027-01-11"), .day(2))
        XCTAssertEqual(band("2027-01-10", "2027-01-12", "2027-01-12"), .day(3), "帰る日も旅の途中")
        XCTAssertNil(band("2027-01-10", "2027-01-12", "2027-01-13"), "終わったプランは並べない")
        XCTAssertNil(band("2027-01-10", nil, "2027-01-11"), "帰着日の無いプランは出発の日だけ")
        XCTAssertNil(band(nil, "2027-01-12", "2026-12-23"), "出発日の無いプランは並べない")
        XCTAssertNil(band(nil, nil, "2026-12-23"))
        XCTAssertNil(band("2027-02-30", nil, "2026-12-23"), "実在しない日")
        XCTAssertEqual(band("2027-01-10", "2027-01-05", "2027-01-10"), .today, "帰着が出発より前")
    }

    func testBandWords() {
        func words(_ band: Shelf.Band) -> [String?] { [band.lines.top, band.lines.main, band.lines.bottom] }
        XCTAssertEqual(words(.days(18)), ["あと", "18", "日"])
        XCTAssertEqual(words(.tomorrow), [nil, "あした", "出発"])
        XCTAssertEqual(words(.today), [nil, "きょう", "出発"])
        XCTAssertEqual(words(.day(2)), [nil, "2", "日目"])
        XCTAssertEqual([Shelf.Band.days(18), .tomorrow, .today, .day(2)].map(\.heading), ["あと18日", "あした出発", "きょう出発", "2日目"])
    }

    /// 3桁、4桁の日数でも帯の幅に入る。2桁までは見本の大きさのまま
    func testBandNumberFitsTheNarrowestSpine() {
        XCTAssertEqual(Shelf.bandMainSize("18"), 23)
        XCTAssertEqual(Shelf.bandMainSize("2"), 23)
        for number in ["18", "365", "1200"] {
            let size = Shelf.bandMainSize(number)
            XCTAssertLessThanOrEqual(Double(number.count) * size * Shelf.digitWidth, Shelf.bandTextWidth, number)
            XCTAssertGreaterThanOrEqual(size, 12, "\(number) が 12pt より小さい")
        }
        XCTAssertLessThanOrEqual(Shelf.bandTextWidth, TripBookshelf.spineMinWidth - TripBookshelf.grooveInset * 2)
        // 「あした」「きょう」は3字
        XCTAssertLessThanOrEqual(Shelf.bandMainSize("あした") * 3, TripBookshelf.spineMinWidth)
    }

    /// 背の題は、いちばん低い背で印が付いても帯に重ならない
    func testTitleStaysAboveTheBand() throws {
        let long = try plan(draft(title: "北海道をぐるっと一周", end: nil, days: []), today: "2026-12-23")
        let book = Shelf.book(long)
        XCTAssertEqual(book.spineLetters, ["北", "海", "道", "を", "︙"])
        let bandTop = TripBookshelf.spineHeight(days: 1) - Shelf.bandBottom - Shelf.bandHeight
        for marks in 0...1 {
            XCTAssertLessThanOrEqual(TripBookshelf.titleEnd(characters: Shelf.titleLimit, marks: marks), bandTop, "印 \(marks)")
        }
        XCTAssertGreaterThan(TripBookshelf.titleEnd(characters: TripBookshelf.spineTitleLimit, marks: 1), bandTop, "6字なら重なる（上限を下げた理由）")
    }

    func testClothAndBandContrast() {
        func ratio(_ a: UInt32, _ b: UInt32) -> Double {
            let x = Self.luminance(Self.rgb(a)), y = Self.luminance(Self.rgb(b))
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }
        XCTAssertGreaterThan(ratio(Shelf.clothInk, Shelf.clothColor), 7)
        for color in Shelf.bandColors { XCTAssertGreaterThan(ratio(0xFFFFFF, color.color), 7) }
    }

    // MARK: - 並べる

    func testPlansStandInTheYearTheyLeave() throws {
        let photoBooks = [try photoBook("a", "2026-12-05", "2026-12-06"), try photoBook("b", "2026-05-01", "2026-05-02")]
        let plans = Shelf.plans([draft("winter"), draft("spring", start: "2027-04-02", end: "2027-04-03"),
                                 draft("eve", start: "2026-12-30", end: "2027-01-02"), draft("undated", start: nil, end: nil),
                                 draft("past", start: "2026-11-01", end: "2026-11-02")], photos: [], today: "2026-12-23")
        let shelves = TripBookshelf.shelves(Shelf.shelf(photoBooks, plans: plans))
        XCTAssertEqual(shelves.map(\.year), [2027, 2026])
        XCTAssertEqual(shelves[0].books.map(\.id), ["plan-spring", "plan-winter"], "新しい旅が左")
        XCTAssertEqual(shelves[1].books.map(\.id), ["plan-eve", "posted-a", "posted-b"], "年をまたぐ旅は出発の年")
        // 見出し: 白い本は数えない。白い本だけの年は「これから」
        let lines = TripBookshelf.lines(shelves, rowWidth: 342)
        let headers = lines.compactMap { line -> (Int, String?)? in
            guard case .header(let count) = line.kind else { return nil }
            return (count, line.upcoming?.label)
        }
        XCTAssertEqual(headers.map(\.0), [0, 2])
        XCTAssertEqual(headers.map(\.1), ["これから", nil])
    }

    /// 高さは写真の背と同じ決まり（旅の日数）、厚さは1つ
    func testPlanSpineSize() throws {
        let three = Shelf.book(try plan(draft(), today: "2026-12-23"))
        XCTAssertEqual(three.days, 3)
        XCTAssertEqual(TripBookshelf.spineHeight(days: three.days), 210)
        XCTAssertEqual(three.spineWidth, 46)
        XCTAssertGreaterThanOrEqual(three.hitWidth, 44)
        let row = TripBookshelf.rows(widths: Array(repeating: three.hitWidth, count: 7), available: 342, gap: 0)
        XCTAssertEqual(row.map(\.count), [6, 1], "入りきらない分は下の段へ")
        // 写真の背の厚さは前のまま
        let photo = try photoBook("a", "2026-12-05", "2026-12-06")
        XCTAssertEqual(photo.spineWidth, TripBookshelf.spineWidth(photos: 2))
        XCTAssertEqual(photo.spineLetters, TripBookshelf.spineTitle(photo.spineText))
    }

    func testDuringTheTripTheYearSaysSo() throws {
        let books = Shelf.shelf([], plans: [try plan(draft(), today: "2027-01-11"), try plan(draft("later", start: "2027-03-01", end: nil), today: "2027-01-11")])
        XCTAssertEqual(Shelf.upcoming(in: books), .during)
        XCTAssertEqual(Shelf.upcoming(in: books)?.label, "旅の途中")
        XCTAssertEqual(Shelf.upcoming(in: [Shelf.book(try plan(draft(), today: "2027-01-10"))]), .ahead, "出発の日の朝はまだ「これから」")
    }

    // MARK: - 同じ旅を2冊出さない

    func testATripThatBecameABookIsNotShownTwice() throws {
        let book = try photoBook("a", "2027-01-10", "2027-01-11")
        let shelf = Shelf.shelf([book], plans: [try plan(draft(), today: "2027-01-11")])
        XCTAssertEqual(shelf.map(\.id), ["posted-a"], "写真の一冊ができたら白い本は出さない")
        XCTAssertEqual(shelf.first?.band, .day(2), "旅の途中は帯が残る")
        XCTAssertEqual(shelf.first?.planId, "p")
        XCTAssertNil(Shelf.upcoming(in: shelf), "本があるので「1冊」")
        // 帰ったら帯も外れる（終わったプランは棚に渡らない）
        XCTAssertNil(Shelf.plan(draft(), photos: [], today: "2027-01-13"))
        XCTAssertNil(Shelf.shelf([book], plans: []).first?.band)
        // 同じ期間のプランが2つあっても、2冊目を出さない
        let twice = Shelf.shelf([book], plans: [try plan(draft("p"), today: "2027-01-11"), try plan(draft("q"), today: "2027-01-11")])
        XCTAssertEqual(twice.map(\.id), ["posted-a"])
        XCTAssertEqual(twice.first?.planId, "p")
    }

    func testOnlyMostlyOverlappingBooksAreTheSameTrip() throws {
        let trip = try plan(draft(), today: "2027-01-11")
        XCTAssertTrue(Shelf.sameTrip(try photoBook("a", "2027-01-09", "2027-01-11"), trip), "前の日の空港の1枚から始まる一冊")
        XCTAssertFalse(Shelf.sameTrip(try photoBook("b", "2027-01-07", "2027-01-10"), trip), "帰った日に次の旅へ出た、前の旅の一冊")
        XCTAssertFalse(Shelf.sameTrip(try photoBook("c", "2027-01-03", "2027-01-04"), trip))
        // 前の旅の一冊は残り、白い本も出る
        let shelf = Shelf.shelf([try photoBook("b", "2027-01-07", "2027-01-10")], plans: [trip])
        XCTAssertEqual(shelf.map(\.id), ["posted-b", "plan-p"])
        XCTAssertNil(shelf[0].band)
        // まだ始まっていない旅は、どの一冊とも比べない
        let future = Shelf.shelf([try photoBook("a", "2027-01-10", "2027-01-11")], plans: [try plan(draft(), today: "2027-01-09")])
        XCTAssertEqual(future.count, 2)
    }

    /// 端末の旅は、撮った土地の暦の日で比べる
    func testDeviceTripTakesTheBand() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-09T23:00:00Z"))   // 日本の1月10日の朝8時
        let device = LibraryTrip(id: "d", shots: [], start: start, end: start.addingTimeInterval(3600), days: [], center: nil, timeZone: zone)
        let book = TripBookshelf.book(device, name: "金沢")
        let shelf = Shelf.shelf([book], plans: [try plan(draft(end: "2027-01-10"), today: "2027-01-10")])
        XCTAssertEqual(shelf.map(\.id), ["device-d"])
        XCTAssertEqual(shelf.first?.band, .today)
    }

    // MARK: - 旅の途中の写真

    func testPhotosTakenDuringTheTripFillTheSpine() throws {
        var secret = "{\"id\":\"secret\",\"src\":\"https://x/s.jpg\",\"userId\":\"owner\",\"date\":\"2027-01-10\",\"published\":false}"
        let hidden = try JSONDecoder.api.decode(Photo.self, from: Data(secret.utf8))
        secret = "{\"id\":\"undated\",\"src\":\"https://x/u.jpg\",\"userId\":\"owner\",\"createdAt\":\"2027-01-11T00:00:00Z\"}"
        let undated = try JSONDecoder.api.decode(Photo.self, from: Data(secret.utf8))
        let photos = [try photo("second", date: "2027-01-11"), try photo("first", date: "2027-01-10"), try photo("before", date: "2027-01-08"),
                      hidden, undated]
        let during = try plan(draft(), photos: photos, today: "2027-01-11")
        XCTAssertEqual(during.photos.map(\.id), ["first", "second"], "撮影日が期間に入る公開の写真だけ・撮った順")
        let book = Shelf.book(during)
        XCTAssertEqual(book.postedCover?.id, "first")
        XCTAssertEqual(during.frames.map { $0.photo?.id }, ["first", "second"])
        // 写真が届いたら背を描き直す
        let empty = Shelf.book(try plan(draft(), today: "2027-01-11"))
        XCTAssertNotEqual(TripBookshelf.SpineLook(empty), TripBookshelf.SpineLook(book))
        XCTAssertNotEqual(empty, book, "中身が変わったのに、棚が前の並びの控えを使う")
        // 出発の前は、期間に入る写真があっても見ない
        XCTAssertTrue(try plan(draft(), photos: photos, today: "2027-01-09").photos.isEmpty)
    }

    /// 帯だけが変わった日も、背と並びの控えを作り直す
    func testANewDayRedrawsTheBand() throws {
        let a = Shelf.book(try plan(draft(), today: "2026-12-23")), b = Shelf.book(try plan(draft(), today: "2026-12-24"))
        XCTAssertEqual(a.id, b.id)
        XCTAssertNotEqual(a, b)
        XCTAssertNotEqual(TripBookshelf.SpineLook(a), TripBookshelf.SpineLook(b))
    }

    // MARK: - だれの棚か

    /// 🔴 人の棚には、旅行プランを1つも出さない
    @MainActor
    func testOthersShelfNeverShowsPlans() throws {
        let shown = Shelf.Shown(plans: [try plan(draft(), today: "2026-12-23")], isKnown: true)
        XCTAssertEqual(shown.plans(isMine: true).count, 1)
        XCTAssertTrue(shown.plans(isMine: false).isEmpty)
        // 渡さなければ何も出ない（人のページは渡さない）
        XCTAssertTrue(TripShelfList(trips: [], isMine: false).upcoming.plans.isEmpty)
        XCTAssertNil(TripShelfList(trips: [], isMine: false).onNewTrip)
    }

    func testSharedPlansOnlyWhenIAmIn() {
        func shared(_ members: [String]) -> TripPlan {
            TripPlan(planId: "s", title: "", share: TripShare(ownerId: "owner", memberIds: members, rev: 1))
        }
        XCTAssertTrue(Shelf.isMine(TripPlan(planId: "a", title: ""), userId: "me"))
        XCTAssertTrue(Shelf.isMine(shared(["owner", "me"]), userId: "me"))
        XCTAssertTrue(Shelf.isMine(shared([]), userId: "owner"))
        XCTAssertFalse(Shelf.isMine(shared(["owner", "other"]), userId: "me"), "抜けたプランを出した")
        XCTAssertFalse(Shelf.isMine(shared(["owner"]), userId: nil))
    }

    // MARK: - 点線の背

    func testNewTripSpineOnlyWhenTheShelfIsNearlyEmpty() throws {
        let one = [try photoBook("a", "2026-12-05", "2026-12-06")]
        let two = one + [try photoBook("b", "2026-05-01", "2026-05-02")]
        XCTAssertTrue(Shelf.showsNewTrip([], plansKnown: true))
        XCTAssertTrue(Shelf.showsNewTrip(one, plansKnown: true))
        XCTAssertFalse(Shelf.showsNewTrip(two, plansKnown: true))
        XCTAssertFalse(Shelf.showsNewTrip(one, plansKnown: false), "読めていないのに、これからの旅が無いと決めた")
        XCTAssertFalse(Shelf.showsNewTrip(Shelf.shelf([], plans: [try plan(draft(), today: "2026-12-23")]), plansKnown: true))
        let during = Shelf.shelf([try photoBook("a", "2027-01-10", "2027-01-11")], plans: [try plan(draft(), today: "2027-01-11")])
        XCTAssertFalse(Shelf.showsNewTrip(during, plansKnown: true), "旅の途中")
    }

    /// 写真の本が無くても、これからの旅があれば棚を出す（「まだ旅はありません」にしない）
    func testShelfWithOnlyPlans() {
        let empty = TripShelfList.ShelfInput(posted: [], device: [], names: [:])
        XCTAssertEqual(TripShelfList.content(input: empty, cached: nil, built: nil, hasPlans: true), .shelf([]))
        XCTAssertEqual(TripShelfList.content(input: empty, cached: nil, built: nil, hasPlans: false), .empty)
    }

    // MARK: - 見開き

    func testPeriod() throws {
        func period(_ a: String, _ b: String) throws -> String {
            Shelf.period(start: try XCTUnwrap(TripPlanText.date(fromYMD: a)), end: try XCTUnwrap(TripPlanText.date(fromYMD: b)))
        }
        XCTAssertEqual(try period("2027-01-10", "2027-01-12"), "1月10日から12日まで")
        XCTAssertEqual(try period("2027-01-30", "2027-02-02"), "1月30日から2月2日まで")
        XCTAssertEqual(try period("2026-12-30", "2027-01-02"), "12月30日から2027年1月2日まで")
        XCTAssertEqual(try period("2027-01-10", "2027-01-10"), "1月10日")
    }

    func testLongPlansShowTheDaysAroundToday() throws {
        let days = (1...12).map { [Shelf.Place(name: "場所\($0)")] }
        let long = draft(start: "2027-01-10", end: "2027-01-21", days: days)
        let before = try plan(long, today: "2026-12-23").visibleRows(limit: 3)
        XCTAssertEqual(before.rows.map(\.number), [1, 2, 3])
        XCTAssertEqual(before.rest, 9)
        XCTAssertEqual(Shelf.restLine(before.rest), "ほか9日")
        XCTAssertEqual(try plan(long, today: "2027-01-15").visibleRows(limit: 3).rows.map(\.number), [6, 7, 8], "旅の途中は今日から")
        XCTAssertEqual(try plan(long, today: "2027-01-21").visibleRows(limit: 3).rows.map(\.number), [10, 11, 12], "終わりの日でも3日分")
        let short = try plan(draft(), today: "2026-12-23").visibleRows(limit: 3)
        XCTAssertEqual(short.rows.count, 3)
        XCTAssertEqual(short.rest, 0)
    }

    func testDaysWithoutPlaces() throws {
        let plan = try plan(draft(), today: "2026-12-23")
        XCTAssertEqual(plan.rows.map(\.text), ["兼六園、金沢城公園", "ひがし茶屋街", "場所はまだありません"])
        XCTAssertEqual(plan.frames.map(\.caption), ["兼六園", "金沢城公園"])
        let empty = try self.plan(draft(days: []), today: "2026-12-23")
        XCTAssertEqual(empty.rows.map(\.text), ["場所はまだありません"])
        XCTAssertEqual(empty.frames.count, 2)
        XCTAssertTrue(empty.frames.allSatisfy { $0.caption == nil && $0.photo == nil })
    }

    /// 見出しとボタンが、小さい iPhone の見えている所に収まる
    func testStageLeavesRoomAboveAndBelow() {
        for height in [598.0, 700, 850] {
            let center = Shelf.stageCenter(visibleHeight: height), half = Shelf.pageHeight / 2
            XCTAssertGreaterThanOrEqual(center - half - Shelf.stageGap, Shelf.headingSpace, "\(height)")
            XCTAssertLessThanOrEqual(center + half + Shelf.stageGap + Shelf.buttonSpace, height, "\(height)")
        }
        XCTAssertEqual(Shelf.spreadScale(screen: 390), 1)
        XCTAssertLessThanOrEqual(Shelf.spreadWidth * Shelf.spreadScale(screen: 320), 320 - 24 + 0.001)
    }

    // MARK: - 読み上げ

    func testSpokenLabels() throws {
        XCTAssertEqual(TripBookshelf.spokenLabel(Shelf.book(try plan(draft(), today: "2026-12-23"))), "これからの旅、石川、あと18日")
        XCTAssertEqual(TripBookshelf.spokenLabel(Shelf.book(try plan(draft(), today: "2027-01-11"))), "旅の途中、石川、2日目")
        let plain = try photoBook("a", "2027-01-10", "2027-01-11")
        XCTAssertEqual(TripBookshelf.spokenLabel(plain), "旅、金沢、2027年1月、2枚", "ふつうの一冊の読み上げは変えない")
        let banded = try XCTUnwrap(Shelf.shelf([plain], plans: [try plan(draft(), today: "2027-01-11")]).first)
        XCTAssertEqual(TripBookshelf.spokenLabel(banded), "旅、金沢、2027年1月、2枚、旅の途中、2日目")
        XCTAssertEqual(Shelf.spokenSpread(try plan(draft(), today: "2026-12-23")),
                       "金沢の旅、1月10日から12日まで、1日目 兼六園、金沢城公園、2日目 ひがし茶屋街、3日目 場所はまだありません")
    }

    // MARK: - 県と名前

    private func spot(_ id: String, name: String, region: String) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data("""
        {"spotId":"\(id)","slug":"\(id)","name":"\(name)","stage":"published","region":\(region)}
        """.utf8))
    }

    func testPrefectureComesFromThePlaces() throws {
        let index = [try spot("sp_a", name: "兼六園", region: "{\"prefecture\":\"石川県\",\"city\":\"金沢市\"}"),
                     try spot("sp_b", name: "東尋坊", region: "{\"prefecture\":\"福井県\",\"city\":\"坂井市\"}"),
                     try spot("sp_c", name: "エッフェル塔", region: "{\"country\":\"フランス\"}")]
        func book(_ items: [TripItem], title: String = "冬の旅") throws -> TripBookshelf.Book {
            let source = TripPlan(planId: "p", title: title, startDate: "2027-01-10", days: [TripDay(items: items)])
            let draft = Shelf.draft(source, lookup: TripPlanText.SpotLookup(index), places: [], resolver: .empty)
            return Shelf.book(try plan(draft, today: "2026-12-23"))
        }
        XCTAssertEqual(try book([.spot(spotId: "sp_b", note: nil), .spot(spotId: "sp_a", note: nil), .spot(spotId: "sp_a", note: nil)]).spineText,
                       "石川", "多い方の県")
        XCTAssertEqual(try book([.spot(spotId: "sp_c", note: nil)]).spineText, "フランス")
        XCTAssertEqual(try book([.location(slug: "金沢, 石川県", note: nil)]).spineText, "石川")
        XCTAssertEqual(try book([]).spineText, "冬の旅", "県が決まらなければ題")
        XCTAssertEqual(try book([.spot(spotId: "sp_none", note: nil)]).spineText, "冬の旅", "索引を読めないとき")
        XCTAssertEqual(try book([], title: " ").spineText, "無題のプラン")
    }

    /// 圏外で一覧を読めないとき、端末に保存した旅の分は出る
    func testSavedTripBecomesAPlan() throws {
        let stop = OfflineTripManifest.Stop(number: 1, key: "spot:sp_a", name: "兼六園", address: "石川県 金沢市", coords: nil, note: nil,
                                            light: nil, samples: [], map: nil)
        let saved = OfflineTripManifest(planId: "p", title: "金沢の旅", startDate: "2027-01-10", endDate: "2027-01-11", savedAt: Date(),
                                        print: OfflineTripPrint(TripPlan(planId: "p", title: "金沢の旅")),
                                        days: [.init(number: 1, date: "2027-01-10", stops: [stop]), .init(number: 2, date: "2027-01-11", stops: [])],
                                        overviewMap: nil, bytes: 0)
        let book = Shelf.book(try plan(Shelf.draft(saved), today: "2027-01-08"))
        XCTAssertEqual(TripBookshelf.spokenLabel(book), "これからの旅、石川、あと2日")
        XCTAssertEqual(book.plan?.rows.map(\.text), ["兼六園", "場所はまだありません"])
    }

    // MARK: - ほかの一冊との間

    func testPlansAreNotNeighborsOfABook() throws {
        let a = try photoBook("a", "2026-05-01", "2026-05-02"), b = try photoBook("b", "2026-12-05", "2026-12-06")
        let books = Shelf.shelf([b, a], plans: [try plan(draft(), today: "2026-12-23")])
        let near = TripBookReading.neighbors(of: b.id, in: books, isMine: true)
        XCTAssertEqual(near.previous?.id, "posted-a")
        XCTAssertNil(near.next, "一冊の頁の無い白い本を、次の一冊に出した")
    }
}

/// メモリだけの控え（`TripPlanMemory`）
@MainActor
final class TripPlanMemoryTests: XCTestCase {

    private func plan(_ id: String) -> TripPlan { TripPlan(planId: id, title: id) }

    /// 🔴 人が替わったあとに届いた前の人の答えを入れない。ログアウトで空にする
    func testForgetsWhenThePersonChanges() {
        let memory = TripPlanMemory()
        memory.use("a")
        let late = memory.ticket(revision: 0)
        memory.adopt([plan("a1")], ticket: memory.ticket(revision: 0))
        memory.shown = TripPlanShelf.Shown(plans: [], isKnown: true)
        memory.use("a")
        XCTAssertEqual(memory.plans?.map(\.planId), ["a1"], "同じ人なら残す")
        memory.use("b")
        XCTAssertNil(memory.plans)
        XCTAssertFalse(memory.shown.isKnown)
        memory.adopt([plan("a2")], ticket: late)
        XCTAssertNil(memory.plans, "前の人の答えを次の人に入れた")
        memory.adopt([plan("b1")], ticket: memory.ticket(revision: 0))
        memory.clear()
        XCTAssertNil(memory.plans)
        memory.adopt([plan("c")], ticket: memory.ticket(revision: 0))
        XCTAssertNil(memory.plans, "だれの棚も開いていないのに覚えた")
    }

    /// 書いたあとの一覧を、先に始めた読み込みの古い答えで戻さない
    func testLateReadDoesNotUndoAWrite() {
        let memory = TripPlanMemory()
        memory.use("a")
        let read = memory.ticket(revision: 0), write = memory.ticket(revision: 0)
        memory.adopt([plan("new")], ticket: write)
        memory.adopt([plan("old")], ticket: read)
        XCTAssertEqual(memory.plans?.map(\.planId), ["new"])
    }

    func testFreshnessLimitsReads() {
        let memory = TripPlanMemory(), now = Date(timeIntervalSince1970: 1_800_000_000)
        memory.use("a")
        XCTAssertFalse(memory.isFresh(revision: 0, now: now))
        memory.adopt([], ticket: memory.ticket(revision: 0), now: now)
        XCTAssertTrue(memory.isFresh(revision: 0, now: now.addingTimeInterval(59)), "開き直しただけで読み直した")
        XCTAssertFalse(memory.isFresh(revision: 0, now: now.addingTimeInterval(61)))
        XCTAssertFalse(memory.isFresh(revision: 1, now: now), "ほかの画面で書き換えたのに読み直さない")
    }

    /// 「1つも無い」と読めていれば、マップを開くたびには聞き直さない（札 #874 の1）
    func testKnowsThereAreNoPlans() {
        let memory = TripPlanMemory(), now = Date(timeIntervalSince1970: 1_800_000_000)
        memory.use("a")
        XCTAssertFalse(memory.knowsNone(revision: 0, now: now), "読めていないのに「無い」と決めた")
        memory.adopt([], ticket: memory.ticket(revision: 0), now: now)
        XCTAssertTrue(memory.knowsNone(revision: 0, now: now.addingTimeInterval(599)))
        XCTAssertFalse(memory.knowsNone(revision: 0, now: now.addingTimeInterval(601)), "ほかの端末で作った分がいつまでも出ない")
        XCTAssertFalse(memory.knowsNone(revision: 1, now: now))
        memory.adopt([plan("a1")], ticket: memory.ticket(revision: 0), now: now)
        XCTAssertFalse(memory.knowsNone(revision: 0, now: now), "作ったばかりのプランを見落とした")
    }
}
