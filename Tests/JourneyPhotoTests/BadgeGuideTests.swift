import XCTest
@testable import JourneyPhoto

/// 棚の「まだ」のバッジのもらい方、手に取った画面の数と段、3つの分け方（2026-12-22）
final class BadgeGuideTests: XCTestCase {

    private let counted = BadgeCatalog.kinds.filter { !$0.closed && $0.key != "first" }.map(\.key)

    func testHowToSaysTheRuleAndTheCurrentCount() {
        XCTAssertEqual(BadgeGuide.howTo("castle", progress: BadgeProgress(count: 2, tier: 0, next: 3)),
                       "城や城跡を3か所で撮ると、銅のメダル。\nいまは2か所です。")
        XCTAssertEqual(BadgeGuide.howTo("seasons", progress: BadgeProgress(count: 1, tier: 0, next: 2)),
                       "同じ年に2つの季節で撮ると、銅のメダル。\nいまは1つです。")
        XCTAssertEqual(BadgeGuide.howTo("place", progress: BadgeProgress(count: 0, tier: 0, next: 1)),
                       "同じ観光スポットを春夏秋冬に撮ると、銅のメダル。\nいまは0か所です。")
        XCTAssertEqual(BadgeGuide.howTo("countries", progress: BadgeProgress(count: 2, tier: 0, next: 3)),
                       "3の国と地域で撮ると、銅のメダル。\nいまは2か所です。")
        // 進み具合が読めない回は数を言わない（0 と言わない）
        XCTAssertFalse(BadgeGuide.howTo("castle", progress: nil).contains("0"))
    }

    /// 数えるバッジは全部、もらい方と「数えているもの」の文を持つ。中黒を使わない
    func testEveryCountedBadgeHasCopy() {
        for key in counted {
            XCTAssertNotNil(BadgeGuide.counted(key), key)
            for (tier, next) in [(0, 1), (0, 3), (1, 10), (3, 12)] {
                let text = BadgeGuide.howTo(key, progress: BadgeProgress(count: 0, tier: tier, next: next))
                XCTAssertFalse(BadgeGuide.condition(key, next).isEmpty, key)
                XCTAssertFalse(text.contains("・"), text)
            }
        }
        XCTAssertFalse(BadgeGuide.howTo("first", progress: nil).isEmpty)
    }

    /// 🔴 日付はいま持っている段だけ。次の段は「あと72枚」、その先は何も言わない
    func testStepsShowOnlyTheKnownDate() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let now = try XCTUnwrap(ServerDate.parse("2026-12-24T00:00:00Z"))
        let badge = EarnedBadge(key: "evening", tier: 3, at: "2026-12-23T03:00:00Z")
        let steps = BadgeGuide.steps(badge, progress: BadgeProgress(count: 128, tier: 3, next: 200), now: now, timeZone: utc)
        XCTAssertEqual(steps.map(\.name), ["銅", "銀", "金", "虹"])
        XCTAssertEqual(steps.map(\.state), [.earned, .earned, .current, .next])
        XCTAssertEqual(steps.map(\.note), [nil, nil, "12月23日", "あと72枚"])
        XCTAssertEqual(steps[2].label, "金、受け取りました、12月23日")
        XCTAssertEqual(steps[3].label, "虹、あと72枚")

        let bronze = BadgeGuide.steps(EarnedBadge(key: "castle", tier: 1, at: "2025-02-01T00:00:00Z"), progress: nil, now: now, timeZone: utc)
        XCTAssertEqual(bronze.map(\.note), ["2025年2月1日", nil, nil, nil], "進み具合が無いのに数を言った")
        XCTAssertEqual(bronze[3].label, "虹、まだ持っていません")
        // 段の無いバッジは並びを出さない。続けた年は3段
        XCTAssertTrue(BadgeGuide.steps(EarnedBadge(key: "first", tier: 1, at: nil), progress: nil).isEmpty)
        XCTAssertTrue(BadgeGuide.steps(EarnedBadge(key: "proAutumn2026", tier: 1, at: nil), progress: nil).isEmpty)
        XCTAssertEqual(BadgeGuide.steps(EarnedBadge(key: "supporterYear", tier: 1, at: nil), progress: nil).map(\.name),
                       ["1年目", "2年目", "3年目"])
    }

    func testCountLineAndTitles() {
        XCTAssertEqual(BadgeGuide.countLine("evening", progress: BadgeProgress(count: 128, tier: 3, next: 200)),
                       "日の入り前の1時間に撮った写真\u{2002}128枚")
        XCTAssertNil(BadgeGuide.countLine("evening", progress: nil), "読めていない数を出した")
        XCTAssertEqual(BadgeGuide.amount("countries", 12), "12か所")
        XCTAssertEqual(BadgeGuide.earnedTitle(EarnedBadge(key: "evening", tier: 3, at: nil)), "夕方の光が、\n金になりました")
        XCTAssertEqual(BadgeGuide.earnedTitle(EarnedBadge(key: "castle", tier: 1, at: nil)), "城のメダルを\n手に入れました")
        XCTAssertEqual(BadgeGuide.earnedTitle(EarnedBadge(key: "first", tier: 1, at: nil)), "最初の一枚のメダルを\n手に入れました")
    }

    /// 小さい iPhone でも、硬貨の下に名前・段・ボタンの高さが残る
    func testViewerLayoutKeepsRoomForDetails() {
        for (width, height) in [(320.0, 548.0), (375, 647), (393, 759), (440, 860)] {
            for map in [false, true] {
                let size = MedalViewerLayout.make(width: width, height: height, showsMap: map)
                XCTAssertLessThanOrEqual(size.coin, width - 40)
                XCTAssertGreaterThanOrEqual(size.coin, 160)
                XCTAssertEqual(size.top + size.coin + size.details, height, accuracy: 0.001)
                if size.coin > 160 {
                    XCTAssertGreaterThanOrEqual(size.details, MedalViewerLayout.detailsHeight + (map ? MedalViewerLayout.mapButtonHeight : 0) - 0.001)
                }
            }
        }
    }
}

/// 場所のバッジから開く地図（「近くの城を地図で見る」）
final class BadgePlaceTests: XCTestCase {

    private func spot(_ slug: String, _ category: String, _ lat: Double, _ lng: Double) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data("""
        {"spotId":"sp_\(slug)","slug":"\(slug)","name":"\(slug)","stage":"published","category":"\(category)","coords":{"lat":\(lat),"lng":\(lng)}}
        """.utf8))
    }

    func testIncludesTheSameCategoriesAsTheServer() throws {
        XCTAssertTrue(BadgePlace.castle.includes(try spot("a", "城跡", 35, 135)))
        XCTAssertFalse(BadgePlace.castle.includes(try spot("b", "寺社", 35, 135)))
        XCTAssertTrue(BadgePlace.ends.includes(try spot("sata-misaki", "岬", 31, 130)))
        XCTAssertFalse(BadgePlace.ends.includes(try spot("ashizuri-misaki", "岬", 32, 133)))
        // 1つの分類は1つのバッジだけに入る
        let all = BadgePlace.allCases.flatMap { Array($0.categories) }
        XCTAssertEqual(all.count, Set(all).count)
        for place in BadgePlace.allCases { XCTAssertNotNil(BadgeCatalog.kind(place.rawValue), place.rawValue) }
        XCTAssertNil(BadgePlace(badge: "photos"))
        XCTAssertEqual(BadgePlace.castle.mapButton, "近くの城を地図で見る")
    }

    /// 引いていても、近くに無くても、当てはまる所の印を近い順に置く
    func testPinsIgnoreZoomAndPreferNear() throws {
        let spots = [try spot("far", "城", 43, 141), try spot("temple", "寺社", 35, 135), try spot("near", "城", 35.2, 135)]
        let wide = MapFraming.Frame(latitude: 35, longitude: 135, latitudeSpan: 6, longitudeSpan: 6)
        XCTAssertTrue(OfficialPins.visible(spots, frame: wide).isEmpty)
        XCTAssertEqual(OfficialPins.visible(spots, frame: wide, place: .castle).map(\.slug), ["near", "far"])
    }

    func testFrameFitsHereAndTheNearest() throws {
        let spots = try (1...6).map { try spot("c\($0)", "城", 35 + Double($0) * 0.1, 135) }
        let here = Photo.Coords(lat: 35, lng: 135)
        let frame = try XCTUnwrap(BadgePlace.castle.frame(spots, from: here))
        XCTAssertTrue(MapSearch.contains(frame, latitude: 35, longitude: 135))
        XCTAssertTrue(MapSearch.contains(frame, latitude: 35.3, longitude: 135))
        XCTAssertFalse(MapSearch.contains(frame, latitude: 35.6, longitude: 135), "遠い所まで入れて引きすぎる")
        XCTAssertNil(BadgePlace.castle.frame(spots, from: nil), "位置が分からないのに動かした")
        let ends = [try spot("soya-misaki", "岬", 45.5, 141.9), try spot("sata-misaki", "岬", 31, 130.7)]
        let whole = try XCTUnwrap(BadgePlace.ends.frame(ends, from: nil))
        XCTAssertTrue(MapSearch.contains(whole, latitude: 45.5, longitude: 141.9) && MapSearch.contains(whole, latitude: 31, longitude: 130.7))
    }

    @MainActor
    func testRouterHandsThePlaceOverOnce() async {
        let router = TabRouter()
        router.openMap(query: "京都")
        router.openMap(place: .castle)
        XCTAssertTrue(router.hasPendingMapFilter)
        XCTAssertNil(router.takePendingMapQuery(rootOnScreen: true), "前の語が残っている")
        XCTAssertNil(router.takePendingMapPlace(rootOnScreen: false))
        XCTAssertEqual(router.takePendingMapPlace(rootOnScreen: true), .castle)
        XCTAssertNil(router.takePendingMapPlace(rootOnScreen: true))
        router.openMap(place: .castle)
        router.openMap()
        XCTAssertFalse(router.hasPendingMapFilter)
    }
}

/// 新しい段に気づく（1度だけ・いちばん高い1枚・最初の1回は出さない）
@MainActor
final class MedalEarnedCenterTests: XCTestCase {

    private var defaults: UserDefaults!
    private let suite = "MedalEarnedCenterTests"

    override func setUp() async throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func status(_ tiers: [String: Int], newServer: Bool = true) -> BadgeStatus {
        BadgeStatus(badges: BadgeSet(tiers.map { EarnedBadge(key: $0.key, tier: $0.value, at: nil) }),
                    progress: newServer ? ["photos": BadgeProgress(count: 100, tier: 3, next: 500)] : [:])
    }

    func testFirstReadIsSilentThenANewTierShowsOnce() async {
        let center = MedalEarnedCenter(defaults: defaults)
        XCTAssertTrue(center.needsBaseline(for: "u1"))
        center.note(status(["photos": 2, "castle": 1, "evening": 3]), for: "u1")
        XCTAssertNil(center.pending, "更新した直後の最初の読み込みで出した")
        XCTAssertFalse(center.needsBaseline(for: "u1"))

        center.note(status(["photos": 3, "castle": 1, "evening": 3]), for: "u1")
        XCTAssertEqual(center.pending?.badge.key, "photos")
        XCTAssertEqual(center.pending?.progress?.count, 100)
        center.present()
        XCTAssertEqual(center.presented?.badge.tier, 3)
        XCTAssertNil(center.pending)
        center.presented = nil
        center.note(status(["photos": 3, "castle": 1, "evening": 3]), for: "u1")
        XCTAssertNil(center.pending, "同じ段を2度出した")
        // 開き直しても出さない
        let reopened = MedalEarnedCenter(defaults: defaults)
        reopened.note(status(["photos": 3, "castle": 1, "evening": 3]), for: "u1")
        XCTAssertNil(reopened.pending)
    }

    func testManyAtOnceShowsOnlyTheHighest() async {
        let center = MedalEarnedCenter(defaults: defaults)
        center.note(status(["photos": 1]), for: "u1")
        center.note(status(["photos": 2, "castle": 1, "night": 4, "shrine": 2]), for: "u1")
        XCTAssertEqual(center.pending?.badge.key, "night")
        // 待っている間にもっと低い段が来ても、入れ替えない
        center.note(status(["photos": 2, "castle": 2, "night": 4, "shrine": 2]), for: "u1")
        XCTAssertEqual(center.pending?.badge.key, "night")
    }

    /// サーバーが12種を数え始めた最初の回（前からの写真の分がまとめて付く）は出さない
    func testServerUpgradeIsSilent() async {
        let center = MedalEarnedCenter(defaults: defaults)
        center.note(status(["morning": 3], newServer: false), for: "u1")
        center.note(status(["morning": 4, "photos": 3, "castle": 2]), for: "u1")
        XCTAssertNil(center.pending)
    }

    /// 退会で、端末に残した段の控えも消える
    func testAccountRemovalClearsTheMemory() async {
        let center = MedalEarnedCenter(defaults: defaults)
        center.note(status(["photos": 1]), for: "u1")
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        AccountLocalData.remove(userId: "u1", username: nil, defaults: defaults, draftDirectory: temp, offlineTripsRoot: temp, passRoot: temp)
        XCTAssertTrue(center.needsBaseline(for: "u1"))
    }

    /// 人が替わったら前の人の分を捨てる。初期ユーザーと Pro は別の画面があるので入れない
    func testUserChangeAndClosedKinds() async {
        let center = MedalEarnedCenter(defaults: defaults)
        center.note(status(["photos": 1]), for: "u1")
        center.note(status(["photos": 1, "earlyUser": 1, "supporter": 1]), for: "u1")
        XCTAssertNil(center.pending)
        center.note(status(["photos": 2]), for: "u1")
        XCTAssertNotNil(center.pending)
        center.noteUser("u2")
        XCTAssertNil(center.pending)
        center.note(status(["photos": 4]), for: nil)
        XCTAssertNil(center.pending)
    }

    // MARK: - 買った直後の Pro のメダル（2026-12-23）

    private func medal(_ key: String) -> EarnedBadge { EarnedBadge(key: key, tier: 1, at: "2026-12-23T09:00:00Z") }

    /// 課金のあとは、サポーター章を見せ、閉じたら季節の章（1枚ずつ）。見終えたら知らせ。
    /// 進み具合は無い（「あと◯」の行が出ない）
    func testPurchasedMedalsAreShownOneAtATimeThenThanks() async {
        let center = MedalEarnedCenter(defaults: defaults)
        var thanked = 0
        center.offerPurchased([medal("supporter"), medal("proWinter2026")], userId: "u1") { thanked += 1 }
        XCTAssertEqual(center.pending?.badge.key, "supporter")
        XCTAssertNil(center.pending?.progress)
        XCTAssertNil(BadgeGuide.countLine("supporter", progress: nil))
        XCTAssertNil(BadgeGuide.countLine("proWinter2026", progress: nil))
        center.present()
        XCTAssertEqual(center.presented?.badge.key, "supporter")
        XCTAssertEqual(thanked, 0, "全画面と知らせが重なった")
        center.presented = nil
        XCTAssertEqual(center.pending?.badge.key, "proWinter2026")
        XCTAssertEqual(thanked, 0)
        center.present()
        center.presented = nil
        XCTAssertNil(center.pending)
        XCTAssertEqual(thanked, 1)
    }

    /// 同じ取引が届き直しても、見せた鍵は2度見せない（開き直しても）。見せるものが無ければ知らせだけすぐ出す
    func testPurchasedMedalsAreNotShownTwice() async {
        let center = MedalEarnedCenter(defaults: defaults)
        center.offerPurchased([medal("supporter")], userId: "u1")
        center.present()
        center.presented = nil
        var thanked = 0
        center.offerPurchased([medal("supporter")], userId: "u1") { thanked += 1 }
        XCTAssertNil(center.pending, "同じメダルをもう一度見せた")
        XCTAssertEqual(thanked, 1)
        let reopened = MedalEarnedCenter(defaults: defaults)
        reopened.offerPurchased([medal("supporter"), medal("proWinter2026")], userId: "u1")
        XCTAssertEqual(reopened.pending?.badge.key, "proWinter2026", "見せ終えた鍵は覚えている")
    }

    /// メダルが無い購入（Sandbox・復元）では全画面を出さず、知らせだけ。覚えは新しい段の道（`medals.seen`）と混ぜない
    func testPurchasedOfferWithNothingAndSeparateMemory() async {
        let center = MedalEarnedCenter(defaults: defaults)
        var thanked = 0
        center.offerPurchased([], userId: "u1") { thanked += 1 }
        XCTAssertNil(center.pending)
        XCTAssertEqual(thanked, 1)
        center.offerPurchased([medal("supporter")], userId: "u1")
        XCTAssertTrue(center.needsBaseline(for: "u1"), "買ったことで、最初の1回は出さない目印を消した")
        // 新しい段の道は今までどおり（Pro のメダルでは出さない）
        center.present(); center.presented = nil
        center.note(status(["photos": 1, "supporter": 1]), for: "u1")
        XCTAssertNil(center.pending)
        // 退会で覚えも消える
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        AccountLocalData.remove(userId: "u1", username: nil, defaults: defaults, draftDirectory: temp, offlineTripsRoot: temp, passRoot: temp)
        XCTAssertNil(defaults.stringArray(forKey: MedalEarnedCenter.shownKey("u1")))
    }

    private func shownKeys() -> [String] { defaults.stringArray(forKey: MedalEarnedCenter.shownKey("u1")) ?? [] }

    /// 🔴 見せた鍵は、**実際に出した時に**1枚ずつ覚える。待っている間（アプリ終了・待ちきれない）は覚えない
    func testShownKeyIsRememberedWhenPresentedNotWhenOffered() async {
        let center = MedalEarnedCenter(defaults: defaults)
        center.offerPurchased([medal("supporter"), medal("proWinter2026")], userId: "u1")
        XCTAssertEqual(shownKeys(), [], "出す前に覚えた")
        center.present()
        XCTAssertEqual(shownKeys(), ["supporter"], "1枚めだけ覚える")
        center.presented = nil
        XCTAssertEqual(shownKeys(), ["supporter"])
        center.present()
        XCTAssertEqual(shownKeys(), ["proWinter2026", "supporter"])
        // 待ちきれず諦めた分は覚えない（次の購入の届き直しで見せられる）
        let other = MedalEarnedCenter(defaults: defaults)
        defaults.removeObject(forKey: MedalEarnedCenter.shownKey("u1"))
        var thanked = 0
        other.offerPurchased([medal("supporter")], userId: "u1") { thanked += 1 }
        other.dropPurchase()
        XCTAssertNil(other.pending)
        XCTAssertEqual(shownKeys(), [])
        XCTAssertEqual(thanked, 1, "諦めても知らせは出す")
    }

    /// 出せずに待たされたら、知らせだけ先に出す（1度だけ。見終えたあとにもう一度出さない）
    func testThanksCanBeReleasedEarlyOnce() async {
        let center = MedalEarnedCenter(defaults: defaults)
        var thanked = 0
        center.offerPurchased([medal("supporter")], userId: "u1") { thanked += 1 }
        center.releasePurchaseThanks()
        XCTAssertEqual(thanked, 1)
        center.present(); center.presented = nil
        XCTAssertEqual(thanked, 1, "知らせを2度出した")
    }

    /// 待たせている普通の新しい段のメダルを、買った直後のメダルで消さない（順番を待たせる）。逆も同じ
    func testPurchasedDoesNotReplaceWaitingMedalAndViceVersa() async {
        let center = MedalEarnedCenter(defaults: defaults)
        center.note(status(["photos": 1]), for: "u1")
        center.note(status(["photos": 2]), for: "u1")
        XCTAssertEqual(center.pending?.badge.key, "photos")
        center.offerPurchased([medal("supporter")], userId: "u1")
        XCTAssertEqual(center.pending?.badge.key, "photos", "待っていたメダルを上書きした")
        center.present()
        XCTAssertEqual(center.presented?.badge.key, "photos")
        XCTAssertEqual(shownKeys(), [], "買った直後ではない1枚で覚えた")
        center.presented = nil
        XCTAssertEqual(center.pending?.badge.key, "supporter")

        // 買った直後のメダルを待たせているところへ、新しい段が来ても消えない
        let again = MedalEarnedCenter(defaults: defaults)
        again.offerPurchased([medal("proWinter2026")], userId: "u2")
        again.note(status(["photos": 1]), for: "u2")
        again.note(status(["photos": 2]), for: "u2")
        XCTAssertEqual(again.pending?.badge.key, "photos")
        again.present(); again.presented = nil
        XCTAssertEqual(again.pending?.badge.key, "proWinter2026", "買った直後のメダルが消えた")
    }
}
