import XCTest
import UserNotifications
@testable import JourneyPhoto

/// 旅の前の晩と、帰った次の日の知らせ（`TripReminder`・`LocalReminderCenter`・2026-12-30）
final class TripReminderTests: XCTestCase {

    private let zone = TimeZone(identifier: "Asia/Tokyo")!

    private func at(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
        LocalReminderTime.date(day: day, hour: hour, zone: zone)!.addingTimeInterval(Double(minute) * 60)
    }

    private let spot = TripItem.spot(spotId: "sp_ken", note: nil)

    private func plan(_ start: String?, _ end: String?, id: String = "p", title: String = "金沢の旅",
                      days: [TripDay]? = nil) -> TripPlan {
        TripPlan(planId: id, title: title, startDate: start, endDate: end, days: days ?? [TripDay(items: [spot]), TripDay()])
    }

    private func eve(_ plans: [TripPlan], now: Date, start: Int? = nil, name: String? = "兼六園",
                     rung: String? = nil) -> TripReminder.Plan? {
        TripReminder.eve(TripReminder.trips(plans), now: now, zone: zone, rung: rung, start: { _ in start }, name: { _ in name })
    }

    private func back(_ plans: [TripPlan], now: Date, storyDay: String? = nil, rung: String? = nil,
                      posted: Bool? = false, stayedHome: Bool = false) -> TripReminder.Back {
        TripReminder.back(TripReminder.trips(plans), now: now, zone: zone, storyDay: storyDay, rung: rung,
                          posted: { _, _ in posted }, stayedHome: { _ in stayedHome })
    }

    private func backDay(_ result: TripReminder.Back) -> String? {
        if case .set(let plan) = result { return plan?.day }
        return "keep"
    }

    // MARK: - 前の晩

    /// 前の晩の20時に1回。出発の時刻は、選んだ人にだけ言う
    func testEveWords() throws {
        let trip = plan("2027-01-10", "2027-01-12")
        let made = try XCTUnwrap(eve([trip], now: at("2027-01-01", 9), start: 8 * 60))
        XCTAssertEqual(made.day, "2027-01-09")
        XCTAssertEqual(made.fireAt.hour, 20)
        XCTAssertEqual(made.fireAt.day, 9)
        XCTAssertNil(made.fireAt.timeZone, "時刻帯を付けると、旅先で深夜に鳴りうる")
        XCTAssertEqual(made.title, "金沢の旅")
        XCTAssertEqual(made.body, "明日は8時に出発。1か所目は兼六園")
        XCTAssertEqual(eve([trip], now: at("2027-01-01", 9))?.body, "明日は出発の日。1か所目は兼六園", "選んでいない9時を言っている")
        XCTAssertEqual(eve([trip], now: at("2027-01-01", 9), start: 450, name: nil)?.body, "明日は7時30分に出発")
        XCTAssertEqual(eve([plan("2027-01-10", nil, title: " ")], now: at("2027-01-01", 9))?.title, "旅行プラン")
    }

    /// 過ぎた晩、場所の無いプラン、日付の無いプランは知らせない。次の旅を選ぶ
    func testEveSkips() {
        let soon = plan("2027-01-10", "2027-01-12", id: "a")
        let later = plan("2027-02-10", "2027-02-12", id: "b")
        XCTAssertEqual(eve([later, soon], now: at("2027-01-09", 19, 58))?.planId, "a")
        XCTAssertEqual(eve([later, soon], now: at("2027-01-09", 20))?.planId, "b")
        XCTAssertNil(eve([plan("2027-01-10", nil, days: [TripDay()])], now: at("2027-01-01", 9)))
        XCTAssertNil(eve([plan(nil, nil)], now: at("2027-01-01", 9)))
        // 1日目に場所が無ければ、2日目の場所を「1か所目」と言わない
        let second = plan("2027-01-10", "2027-01-11", days: [TripDay(), TripDay(items: [spot])])
        XCTAssertEqual(eve([second], now: at("2027-01-01", 9))?.body, "明日は出発の日")
    }

    /// ほかの旅の途中の晩には知らせない（帰る日の晩なら知らせる）
    func testEveDuringAnotherTrip() {
        let long = plan("2027-01-05", "2027-01-12", id: "a")
        XCTAssertNil(eve([long, plan("2027-01-10", "2027-01-11", id: "b")], now: at("2027-01-06", 9)))
        XCTAssertEqual(eve([long, plan("2027-01-13", "2027-01-14", id: "b")], now: at("2027-01-06", 9))?.day, "2027-01-12")
    }

    // MARK: - 帰った次の日

    func testBackTheDayAfter() throws {
        let trip = plan("2027-01-10", "2027-01-12")
        guard case .set(let made?) = back([trip], now: at("2027-01-01", 9), posted: nil) else { return XCTFail("旅の前に予約していない") }
        XCTAssertEqual(made.day, "2027-01-13")
        XCTAssertEqual(made.title, "おかえりなさい")
        XCTAssertEqual(made.body, "「金沢の旅」の写真を見て、載せるものを選べます")
        XCTAssertNil(backDay(back([trip], now: at("2027-01-13", 20))), "過ぎた晩に予約している")
        // いつ帰るか分からない旅、撮影地だけの旅
        XCTAssertNil(backDay(back([plan("2027-01-10", nil)], now: at("2027-01-01", 9))))
        XCTAssertNil(backDay(back([plan("2027-01-10", "2027-01-10", days: [TripDay(items: [.location(slug: "金沢", note: nil)])])],
                                  now: at("2027-01-01", 9))))
    }

    /// 載せた旅、出かけていない旅は知らせない。自分の写真がまだ読めていなければ、前の予約に触らない
    func testBackStopsWhenPosted() {
        let trip = plan("2027-01-10", "2027-01-12")
        let now = at("2027-01-13", 9)
        XCTAssertEqual(backDay(back([trip], now: now)), "2027-01-13")
        XCTAssertNil(backDay(back([trip], now: now, posted: true)))
        XCTAssertNil(backDay(back([trip], now: now, stayedHome: true)))
        XCTAssertEqual(back([trip], now: now, posted: nil), .keep)
        XCTAssertEqual(backDay(back([trip], now: at("2027-01-12", 9), stayedHome: true)), "2027-01-13", "旅の途中に、出かけていないと決めている")
        XCTAssertNil(backDay(back([trip], now: now, rung: "p@2027-01-10")))
        XCTAssertNil(backDay(back([plan("2027-01-10", "2027-01-13")], now: at("2027-01-13", 21), rung: "p@2027-01-10")),
                     "帰る日を直した人に、もう一度鳴る")
    }

    /// ほかの知らせと同じ日に重ねない
    func testBackMovesOffOtherDays() {
        let trip = plan("2027-01-10", "2027-01-12", id: "a")
        let now = at("2027-01-11", 9)
        XCTAssertEqual(backDay(back([trip], now: now, storyDay: "2027-01-13")), "2027-01-14")
        // 次の日は次の旅の前の晩、その次の日も旅: この旅の分は出さず、次の旅の分だけ
        XCTAssertEqual(backDay(back([trip, plan("2027-01-14", "2027-01-15", id: "b")], now: now)), "2027-01-16")
        XCTAssertEqual(TripReminder.busyDays(TripReminder.trips([trip]), storyDay: nil),
                       ["2027-01-09", "2027-01-10", "2027-01-11", "2027-01-12", "2027-01-13"])
    }

    /// 載せたかは、撮った日で見る。自分の写真を読むまでは「分からない」
    @MainActor
    func testHasPostedLooksAtTheDayTaken() throws {
        let shelf = TripDraftShelf()
        func posted() -> Bool? { shelf.hasPosted(from: "2027-01-10", to: "2027-01-12", for: "me") }
        XCTAssertNil(posted())
        func photo(_ date: String) throws -> Photo {
            try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"p\#(date)","src":"https://example.com/a.jpg","date":"\#(date)"}"#.utf8))
        }
        shelf.note(photos: [try photo("2027-01-09"), try photo("2027-01-13")], owner: "me")
        XCTAssertEqual(posted(), false)
        shelf.add([try photo("2027-01-12")], for: "me")
        XCTAssertEqual(posted(), true)
        XCTAssertNil(shelf.hasPosted(from: "2027-01-10", to: "2027-01-12", for: "you"), "前の人の写真で決めている")
    }

    /// 圏外で日付を直した旅は、直した日で知らせる
    func testUnsentEditIsUsed() {
        let mine = TripPlanUnsent.Draft(days: [TripDay(items: [spot])], start: "2027-01-20", end: "2027-01-20", title: "加賀")
        let made = eve([LocalReminderCenter.edited(plan("2027-01-10", "2027-01-12"), mine)], now: at("2027-01-01", 9))
        XCTAssertEqual(made?.day, "2027-01-19")
        XCTAssertEqual(made?.title, "加賀")
    }

    // MARK: - 押した先

    @MainActor
    func testTapOpensTheTrip() {
        let router = TabRouter()
        guard case .tripReminder(let eve) = NotificationTap.resolve(["kind": TripReminder.eveKind, "planId": "abc-1"]) else {
            return XCTFail("前の晩の知らせがお知らせ画面へ行く")
        }
        router.openTripReminder(eve)
        XCTAssertEqual(router.takePendingHomeScreen(), .trip(planId: "abc-1", back: false))
        router.openTripReminder(TripReminder.destination(["kind": TripReminder.backKind, "planId": "abc-1"])!)
        XCTAssertEqual(router.takePendingHomeScreen(), .trip(planId: "abc-1", back: true))
        router.openTripReminder(TripReminder.destination(["kind": TripReminder.backKind, "planId": "../x"])!)
        XCTAssertEqual(router.takePendingHomeScreen(), .tripPlans)
        XCTAssertNil(TripReminder.destination(["type": "like"]))
        for kind in [TripReminder.eveKind, TripReminder.backKind] { XCTAssertFalse(NotificationTap.countsAsActivity(kind: kind)) }
    }

    // MARK: - 予約の入れ替え

    /// 通知の窓口の代わり。いま入っている予約を持つ
    private final class Box: @unchecked Sendable {
        var pending: [String: UNNotificationRequest] = [:]
        var now = Date()
        var posted: Bool? = false
        var storyFireAt: Date?
        var start: Int?
        var zone = TimeZone(identifier: "Asia/Tokyo")!
        var eve: String? { body(TripReminder.eveIdentifier) }
        var back: String? { body(TripReminder.backIdentifier) }
        var season: String? { body(SeasonReminder.identifier) }
        private func body(_ id: String) -> String? { pending[id]?.content.body }
    }

    @MainActor
    private func makeCenter(_ box: Box, defaults: UserDefaults) -> LocalReminderCenter {
        var sources = LocalReminderCenter.Sources()
        sources.visible = { plans, _ in plans }
        sources.posted = { _, _, _ in box.posted }
        sources.stayedHome = { _, _ in false }
        sources.start = { _, _ in box.start }
        sources.storyFireAt = { box.storyFireAt }
        sources.now = { box.now }
        sources.zone = { box.zone }
        let add: (UNNotificationRequest) async throws -> Void = { box.pending[$0.identifier] = $0 }
        let remove: ([String]) async -> Void = { ids in ids.forEach { box.pending[$0] = nil } }
        return LocalReminderCenter(sources: sources, defaults: defaults, season: SeasonReminderScheduler(add: add, removePending: remove),
                                   add: add, removePending: remove, isPending: { box.pending[$0] != nil })
    }

    private func freshDefaults() -> UserDefaults {
        let name = "TripReminderTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func gardens() throws -> [OfficialSpot] { try gardens(#"{"season":"spring","text":"春"}"#) }
    private func springAndSummer() throws -> [OfficialSpot] {
        try gardens(#"{"season":"spring","text":"春"},{"season":"summer","text":"夏"}"#)
    }

    private func gardens(_ seasons: String) throws -> [OfficialSpot] {
        let json = #"[{"spotId":"sp_ken","slug":"kenrokuen","name":"兼六園","stage":"published","seasonalGuide":[\#(seasons)]}]"#
        return try JSONDecoder.api.decode([OfficialSpot].self, from: Data(json.utf8))
    }

    @MainActor
    private func adopt(_ center: LocalReminderCenter, _ plans: [TripPlan]) async {
        center.adopt(TripPlanList(plans: plans), ticket: center.ticket())
        center.refresh()
        await center.settled()
    }

    /// 日付を変えたら入れ直し、消したら消す。圏外で開いた（プランが読めない）だけでは消さない
    @MainActor
    func testFollowsThePlan() async throws {
        let box = Box()
        box.now = at("2027-01-01", 9)
        let center = makeCenter(box, defaults: freshDefaults())
        center.update(userId: "me", allowed: true, spots: try gardens(), wishlist: [])
        await adopt(center, [plan("2027-01-10", "2027-01-12")])
        XCTAssertEqual(box.eve, "明日は出発の日。1か所目は兼六園")
        XCTAssertNotNil(box.back)
        XCTAssertEqual(box.pending[TripReminder.eveIdentifier]?.content.userInfo["planId"] as? String, "p")

        box.start = 10 * 60
        await adopt(center, [plan("2027-01-20", "2027-01-22")])
        XCTAssertEqual(box.eve, "明日は10時に出発。1か所目は兼六園")
        let trigger = box.pending[TripReminder.eveIdentifier]?.trigger as? UNCalendarNotificationTrigger
        XCTAssertEqual(trigger?.dateComponents.day, 19, "古い日のまま")

        let reopened = makeCenter(box, defaults: freshDefaults())
        reopened.update(userId: "me", allowed: nil, spots: [], wishlist: [])
        reopened.refresh()
        await reopened.settled()
        reopened.update(userId: "me", allowed: true, spots: [], wishlist: [])
        reopened.refresh()
        await reopened.settled()
        XCTAssertNotNil(box.eve, "プランを読む前に、前の予約を消している")

        await adopt(reopened, [])
        XCTAssertNil(box.eve)
        XCTAssertNil(box.back)
    }

    /// 載せたら「おかえりなさい」だけを消す
    @MainActor
    func testPostingCancelsBack() async throws {
        let box = Box()
        box.now = at("2027-01-13", 9)
        let center = makeCenter(box, defaults: freshDefaults())
        center.update(userId: "me", allowed: true, spots: [], wishlist: [])
        await adopt(center, [plan("2027-01-10", "2027-01-12", id: "a"), plan("2027-03-10", "2027-03-12", id: "b")])
        XCTAssertEqual(box.back, "「金沢の旅」の写真を見て、載せるものを選べます")
        box.posted = nil
        center.refresh()
        await center.settled()
        XCTAssertNotNil(box.back, "写真を読み直している間に消している")
        box.posted = true
        center.refresh()
        await center.settled()
        XCTAssertNotNil(box.eve)
        let next = box.pending[TripReminder.backIdentifier]?.content.userInfo["planId"] as? String
        XCTAssertEqual(next, "b", "載せた旅の知らせが残っている")
    }

    /// 通知をオフにした、ログアウトした、人が替わった: 全部消す。前の人の一覧が遅れて届いても入れない
    @MainActor
    func testStopsForPersonAndSetting() async throws {
        let box = Box()
        box.now = at("2027-01-01", 9)
        let center = makeCenter(box, defaults: freshDefaults())
        let spots = try gardens()
        let wish: Set<String> = [SavedSpotKey.official("kenrokuen")]
        let trip = plan("2027-01-10", "2027-01-12")
        func fill(_ me: String) async {
            center.update(userId: me, allowed: true, spots: spots, wishlist: wish)
            await adopt(center, [trip])
            XCTAssertEqual(box.pending.count, 3)
        }
        await fill("me")
        await center.turnOff()
        XCTAssertTrue(box.pending.isEmpty, "通知をオフにしても残っている")

        await fill("me")
        let late = center.ticket()
        await center.forget(leaving: "me")
        XCTAssertTrue(box.pending.isEmpty, "ログアウトしても残っている")
        center.update(userId: "you", allowed: true, spots: spots, wishlist: [])
        center.adopt(TripPlanList(plans: [trip]), ticket: late)
        center.refresh()
        await center.settled()
        XCTAssertTrue(box.pending.isEmpty, "前の人の旅を予約している")

        // 後始末が遅れても、次の人の分は残る
        await fill("you")
        await center.forget(leaving: "me")
        center.refresh()
        await center.settled()
        XCTAssertEqual(box.pending.count, 3)
    }

    /// 見頃のお知らせは旅の知らせと同じ日に鳴らさない。「おかえりなさい」は、鳴ったあとに日がずれても2度鳴らさない
    @MainActor
    func testNeverTwoOnOneDayAndNeverTwice() async throws {
        let box = Box()
        box.now = at("2027-02-20", 9)
        let defaults = freshDefaults()
        let center = makeCenter(box, defaults: defaults)
        func day(_ id: String) -> Int? {
            (box.pending[id]?.trigger as? UNCalendarNotificationTrigger)?.dateComponents.day
        }
        center.update(userId: "me", allowed: true, spots: try gardens(), wishlist: [SavedSpotKey.official("kenrokuen")])
        await adopt(center, [])
        XCTAssertEqual(day(SeasonReminder.identifier), 1)
        await adopt(center, [plan("2027-02-26", "2027-02-28")])
        XCTAssertEqual(day(TripReminder.backIdentifier), 1)
        XCTAssertEqual(day(SeasonReminder.identifier), 2, "旅の知らせと同じ日に鳴る")

        // 3月1日の20時に鳴ったあと、その夜にストーリーの知らせが入った
        box.now = at("2027-03-01", 21)
        box.pending = [:]
        box.storyFireAt = at("2027-03-01", 22)
        center.refresh()
        await center.settled()
        XCTAssertNil(box.back, "同じ旅の知らせが2度鳴る")
    }

    /// 鳴ったあとに開くと次の予約に替わる。そのあとで日がずれても、もう鳴った旅の分は鳴らさない
    @MainActor
    func testRungSurvivesTheNextReservation() async throws {
        let box = Box()
        box.now = at("2027-02-20", 9)
        let center = makeCenter(box, defaults: freshDefaults())
        func month(_ id: String) -> Int? {
            (box.pending[id]?.trigger as? UNCalendarNotificationTrigger)?.dateComponents.month
        }
        let done = plan("2027-02-25", "2027-02-28", id: "a")
        let next = plan("2027-05-10", "2027-05-12", id: "b")
        center.update(userId: "me", allowed: true, spots: [], wishlist: [])
        await adopt(center, [done, next])
        XCTAssertEqual(month(TripReminder.backIdentifier), 3)

        box.now = at("2027-03-01", 21)
        await adopt(center, [done, next])
        XCTAssertEqual(month(TripReminder.backIdentifier), 5)
        // 鳴った日の夜に、ストーリーの知らせが入った（「おかえりなさい」を1日遅らせる決まりが働く）
        box.storyFireAt = at("2027-03-01", 22)
        await adopt(center, [done, next])
        XCTAssertEqual(month(TripReminder.backIdentifier), 5, "同じ旅の「おかえりなさい」が2度鳴る")
    }

    /// 見頃のお知らせも同じ。鳴ったあとに、1日を含む旅を足しても、その季節の2度目は鳴らさない
    @MainActor
    func testSeasonRungSurvivesTheNextReservation() async throws {
        let box = Box()
        box.now = at("2027-02-20", 9)
        let center = makeCenter(box, defaults: freshDefaults())
        func month(_ id: String) -> Int? {
            (box.pending[id]?.trigger as? UNCalendarNotificationTrigger)?.dateComponents.month
        }
        center.update(userId: "me", allowed: true, spots: try springAndSummer(), wishlist: [SavedSpotKey.official("kenrokuen")])
        await adopt(center, [])
        XCTAssertEqual(month(SeasonReminder.identifier), 3)
        box.now = at("2027-03-01", 10)
        await adopt(center, [])
        XCTAssertEqual(month(SeasonReminder.identifier), 6)
        await adopt(center, [plan("2027-03-01", "2027-03-04", id: "c")])
        XCTAssertEqual(month(SeasonReminder.identifier), 6, "同じ季節の知らせが2度鳴る")
    }

    /// 前の晩の20時に鳴ったあと、日付が戻る土地（羽田からホノルル）に着いて開いても、もう一度は鳴らさない
    @MainActor
    func testEveRingsOnceAcrossTheDateLine() async throws {
        let box = Box()
        box.now = at("2027-01-09", 9)
        let defaults = freshDefaults()
        let center = makeCenter(box, defaults: defaults)
        center.update(userId: "me", allowed: true, spots: [], wishlist: [])
        await adopt(center, [plan("2027-01-10", "2027-01-15")])
        XCTAssertNotNil(box.eve)

        box.pending[TripReminder.eveIdentifier] = nil
        box.now = at("2027-01-10", 8)
        box.zone = TimeZone(identifier: "Pacific/Honolulu")!
        let reopened = makeCenter(box, defaults: defaults)
        reopened.update(userId: "me", allowed: true, spots: [], wishlist: [])
        await adopt(reopened, [plan("2027-01-10", "2027-01-15")])
        XCTAssertNil(box.eve, "着いた日の晩に、もう一度鳴る")
    }

    /// 鳴る前に西の土地へ移ったら、予約は着いた土地の時刻で鳴る。それまでに開いても、鳴ったことにして消さない
    @MainActor
    func testReservationStaysAfterFlyingWestBeforeItRings() async throws {
        let box = Box()
        box.now = at("2027-02-26", 9)
        let defaults = freshDefaults()
        let trips = [plan("2027-02-20", "2027-02-28", id: "a"), plan("2027-03-02", "2027-03-05", id: "b")]
        let spots = try springAndSummer()
        func open() async -> LocalReminderCenter {
            let center = makeCenter(box, defaults: defaults)
            center.update(userId: "me", allowed: true, spots: spots, wishlist: [SavedSpotKey.official("kenrokuen")])
            await adopt(center, trips)
            return center
        }
        func day(_ id: String) -> DateComponents? { (box.pending[id]?.trigger as? UNCalendarNotificationTrigger)?.dateComponents }
        _ = await open()
        let eve = day(TripReminder.eveIdentifier), back = day(TripReminder.backIdentifier), season = day(SeasonReminder.identifier)
        XCTAssertEqual(eve?.day, 1)
        XCTAssertNotNil(back)
        XCTAssertNotNil(season)

        // 東京の3月1日21時は、ロサンゼルスの朝4時
        box.now = at("2027-03-01", 21)
        box.zone = TimeZone(identifier: "America/Los_Angeles")!
        let there = await open()
        XCTAssertEqual(day(TripReminder.eveIdentifier), eve)
        XCTAssertEqual(day(TripReminder.backIdentifier), back)
        XCTAssertEqual(day(SeasonReminder.identifier), season)

        // 着いた土地の20時に鳴った。もう一度は鳴らさない
        box.pending = [:]
        box.now = at("2027-03-01", 20).addingTimeInterval(17 * 3600 + 60)
        await adopt(there, trips)
        XCTAssertNil(box.eve)
    }

    /// 東の土地では、覚えた瞬間より早く鳴る。鳴ったあとに日がずれても、もう一度は鳴らさない
    @MainActor
    func testRungAfterFlyingEast() async throws {
        let box = Box()
        box.now = at("2027-02-27", 9)
        let center = makeCenter(box, defaults: freshDefaults())
        center.update(userId: "me", allowed: true, spots: [], wishlist: [])
        let trips = [plan("2027-02-25", "2027-02-28", id: "a")]
        await adopt(center, trips)
        XCTAssertNotNil(box.back)
        // オークランドの20時半は、東京の16時半
        box.pending = [:]
        box.zone = TimeZone(identifier: "Pacific/Auckland")!
        box.now = at("2027-03-01", 16, 30)
        box.storyFireAt = box.now.addingTimeInterval(600)
        await adopt(center, trips)
        XCTAssertNil(box.back, "同じ旅の「おかえりなさい」が2度鳴る")
    }

    /// ログアウトの途中に前の人のまま読んだ一覧を、次の人の予約に使わない
    @MainActor
    func testListReadWhileSigningOutIsNotUsed() async throws {
        let box = Box()
        box.now = at("2027-01-01", 9)
        let center = makeCenter(box, defaults: freshDefaults())
        center.update(userId: "me", allowed: true, spots: [], wishlist: [])
        await center.forget(leaving: "me")
        await adopt(center, [plan("2027-01-10", "2027-01-12")])
        let late = center.ticket()
        center.update(userId: "you", allowed: true, spots: [], wishlist: [])
        center.adopt(TripPlanList(plans: [plan("2027-01-10", "2027-01-12")]), ticket: late)
        center.refresh()
        await center.settled()
        XCTAssertTrue(box.pending.isEmpty, "前の人の旅を予約している")
        await adopt(center, [plan("2027-01-20", "2027-01-22")])
        XCTAssertEqual(box.pending.count, 2, "次の人の旅を予約していない")
    }

    /// アプリを閉じている間にログインが切れ、別の人が入った: プランを読めなくても、前の人の予約を消す
    @MainActor
    func testLeftoverOfAnotherPersonIsRemovedOnLaunch() async throws {
        let box = Box()
        box.now = at("2027-01-01", 9)
        let defaults = freshDefaults()
        let before = makeCenter(box, defaults: defaults)
        before.update(userId: "me", allowed: true, spots: [], wishlist: [])
        await adopt(before, [plan("2027-01-10", "2027-01-12")])

        let same = makeCenter(box, defaults: defaults)
        same.update(userId: "me", allowed: true, spots: [], wishlist: [])
        await same.settled()
        XCTAssertEqual(box.pending.count, 2, "同じ人が圏外で開いただけで消している")

        let other = makeCenter(box, defaults: defaults)
        other.update(userId: "you", allowed: true, spots: [], wishlist: [])
        await other.settled()
        XCTAssertTrue(box.pending.isEmpty, "前の人の旅の名前で鳴る")
    }
}
