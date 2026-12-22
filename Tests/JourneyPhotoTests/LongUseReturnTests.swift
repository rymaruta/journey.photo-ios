import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// アプリを終了しないで使い続ける人が、前面に戻ったとき（ホームの写真・端末の控え・時間帯）。
final class LongUseReturnTests: XCTestCase {

    private let left = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - ホームの写真

    func testHomeRefreshesOnlyAfterThreeHours() {
        var away = HomeReturn()
        away.left(at: left)
        XCTAssertFalse(away.returned(at: left.addingTimeInterval(3 * 3600 - 1), isOnTop: true, offline: false),
                       "短い離席で並びを替えている")
        XCTAssertNil(away.leftAt, "短い離席を足し合わせている")

        away.left(at: left)
        XCTAssertTrue(away.returned(at: left.addingTimeInterval(3 * 3600), isOnTop: true, offline: false),
                      "3時間離れたのに古い写真のまま")
        XCTAssertTrue(away.refreshed(), "フィードを並べ直す合図が出ない")
        XCTAssertNil(away.leftAt)
        XCTAssertFalse(away.refreshed(), "ふつうの引き下げでもフィードを並べ直している")
    }

    /// 🔴 別のタブや詳細を開いたまま離れた人は、ホームに着いたときに1回読む
    func testHomeRefreshesOnLandingWhenAnotherScreenWasOpen() {
        var away = HomeReturn()
        XCTAssertFalse(away.refreshesOnLanding(offline: false), "ふつうに戻ったときまで並びを替えている")
        away.left(at: left)
        XCTAssertFalse(away.refreshesOnLanding(offline: false), "離れた途端に読み直そうとしている")
        XCTAssertFalse(away.returned(at: left.addingTimeInterval(4 * 3600), isOnTop: false, offline: false))
        XCTAssertFalse(away.refreshesOnLanding(offline: true))
        XCTAssertTrue(away.refreshesOnLanding(offline: false), "ホームに着いても昨日の写真のまま")
        XCTAssertTrue(away.refreshed())
        XCTAssertFalse(away.refreshesOnLanding(offline: false), "着くたびに読み直している")
    }

    /// 詳細やシートを開いたまま戻った・圏外の回は読まず、次に戻ったときに読む
    func testHomeWaitsUntilItIsOnTopAndOnline() {
        var away = HomeReturn()
        away.left(at: left)
        let back = left.addingTimeInterval(5 * 3600)
        XCTAssertFalse(away.returned(at: back, isOnTop: false, offline: false), "開いている詳細が閉じる")
        XCTAssertFalse(away.returned(at: back, isOnTop: true, offline: true))
        away.left(at: back.addingTimeInterval(60))
        XCTAssertTrue(away.returned(at: back.addingTimeInterval(120), isOnTop: true, offline: false),
                      "読み直せなかった回を忘れている")
    }

    func testHomeDoesNotRefreshAtLaunch() {
        var away = HomeReturn()
        XCTAssertFalse(away.returned(at: left, isOnTop: true, offline: false))
    }

    /// フィードは見ていた1枚を残し、その次からまだ見ていない写真
    func testFeedResumesFromTheCurrentPhoto() throws {
        func photo(_ id: String) throws -> Photo {
            try JSONDecoder.api.decode(Photo.self, from: Data("{\"id\":\"\(id)\",\"src\":\"https://x/\(id).jpg\"}".utf8))
        }
        let arranged = DiscoverFeed.Arranged(fresh: [try photo("新1"), try photo("新2")],
                                             seen: [try photo("前1"), try photo("今"), try photo("前2")])
        let resumed = DiscoverFeed.resumed(arranged, from: "今")
        XCTAssertEqual(resumed.fresh.map(\.id), ["今", "新1", "新2"])
        XCTAssertEqual(resumed.seen.map(\.id), ["前1", "前2"])
        XCTAssertEqual(DiscoverFeed.resumed(arranged, from: "消えた"), arranged)
    }
}

/// ブロック・保存・いいね・行きたい場所を、裏から戻ったときにも合わせる（`AccountListSync`）
@MainActor
final class AccountListSyncTests: XCTestCase {

    private var stores: AccountListSync.Stores!
    private var calls: [String] = []
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        stores = AccountListSync.Stores(hidden: ModerationStore(defaults: defaults), saved: SavedPhotosStore(defaults: defaults),
                                        favorites: FavoritesStore(defaults: defaults), wishlist: WishlistStore(defaults: defaults))
        use("u1")
        calls = []
    }

    private func use(_ user: String) {
        stores.hidden.use(userId: user)
        stores.saved.use(userId: user)
        stores.favorites.use(userId: user)
        stores.wishlist.use(userId: user)
    }

    /// 一覧を取る口。始めと終わりを覚える（重なって走っていないかを見る）
    private func server(blocks: [String]? = ["いや"], saves: [String] = ["s"], likes: [String] = ["l"],
                        wishes: Bool = true, during: @escaping @MainActor () -> Void = {}) -> AccountListSync.Server {
        func load(_ name: String, _ ids: [String]?) -> () async throws -> [String] {
            { @MainActor [self] in
                calls.append(name + ">")
                await Task.yield()
                during()
                calls.append(name + "<")
                guard let ids else { throw URLError(.notConnectedToInternet) }
                return ids
            }
        }
        return .init(blocks: load("blocks", blocks), saves: load("saves", saves), likes: load("likes", likes),
                     wishes: { @MainActor [self] _ in calls.append("wishes"); return wishes })
    }

    private func run(_ sync: AccountListSync, _ server: AccountListSync.Server, owner: String = "u1", at date: Date? = nil,
                     marks: AccountListSync.Marks? = nil, isCurrent: @escaping () -> Bool = { true }) async {
        await sync.run(owner: owner, marks: marks ?? AccountListSync.marks(of: stores), stores: stores, server: server,
                       now: { date ?? self.now }, isCurrent: isCurrent, blocksApplied: { self.calls.append("applied") })
    }

    /// 🔴 ブロックを最初に、1本ずつ順に（同時に出さない）
    func testBlocksComeFirstAndOneAtATime() async {
        await run(AccountListSync(), server())
        XCTAssertEqual(calls, ["blocks>", "blocks<", "applied", "saves>", "saves<", "likes>", "likes<", "wishes"])
        XCTAssertEqual(stores.hidden.blockedUserIds, ["いや"])
        XCTAssertEqual(stores.saved.ids, ["s"])
        XCTAssertEqual(stores.favorites.ids, ["l"])
    }

    func testDueAfterThirtyMinutes() async {
        let sync = AccountListSync()
        XCTAssertTrue(sync.returned(owner: "u1", now: now))
        await run(sync, server())
        XCTAssertFalse(sync.returned(owner: "u1", now: now.addingTimeInterval(29 * 60)), "戻るたびに取り直している")
        XCTAssertTrue(sync.returned(owner: "u1", now: now.addingTimeInterval(30 * 60)))
        XCTAssertTrue(sync.returned(owner: "u2", now: now), "別の人の時刻で待たせている")
    }

    /// 取れなかった一覧があれば、控えは残し、30分待たずに取り直す
    func testFailureKeepsListsAndRetriesOnTheNextReturn() async {
        stores.hidden.block("前から")
        let sync = AccountListSync()
        await run(sync, server(blocks: nil))
        XCTAssertEqual(stores.hidden.blockedUserIds, ["前から"], "取れなかったのに空にしている")
        XCTAssertEqual(stores.favorites.ids, ["l"], "1つ落ちたら残りも止まっている")
        XCTAssertTrue(sync.returned(owner: "u1", now: now), "落ちた回を合わせ終えたことにしている")
    }

    /// 同期の最中に戻ってきても、もう1本始めない
    func testDoesNotStartTwiceAtOnce() async {
        let sync = AccountListSync()
        var due: [Bool] = []
        await run(sync, server(during: { due.append(sync.returned(owner: "u1", now: self.now)) }))
        XCTAssertEqual(due, [false, false, false])
    }

    /// 🔴 同期の途中で裏へ回って落ちた回は、戻っていれば続けてもう1回だけ取る
    func testReturnDuringABrokenRunFetchesOnceMore() async {
        let sync = AccountListSync()
        var tries = 0
        let base = server()
        let flaky = AccountListSync.Server(blocks: {
            tries += 1
            if tries == 1 {
                XCTAssertFalse(sync.returned(owner: "u1", now: self.now))
                throw URLError(.networkConnectionLost)
            }
            return ["いや"]
        }, saves: base.saves, likes: base.likes, wishes: base.wishes)
        await run(sync, flaky)
        XCTAssertEqual(tries, 2, "次に裏から戻るまで取り直さない")
        XCTAssertEqual(stores.hidden.blockedUserIds, ["いや"])
        XCTAssertFalse(sync.returned(owner: "u1", now: now))

        // 戻っていなければ、落ちたままで終わる（使っていない間に繰り返さない）
        tries = 0
        await run(AccountListSync(), .init(blocks: { tries += 1; throw URLError(.timedOut) }, saves: base.saves,
                                           likes: base.likes, wishes: base.wishes))
        XCTAssertEqual(tries, 1)
    }

    /// 途中で人が替わったら書かない・合わせ終えたことにしない
    func testStopsWritingWhenThePersonChanges() async {
        let sync = AccountListSync()
        var current = true
        await run(sync, server(during: { current = false; self.use("u2") }), isCurrent: { current })
        XCTAssertTrue(stores.hidden.blockedUserIds.isEmpty)
        XCTAssertEqual(calls, ["blocks>", "blocks<"], "替わった後も取りに行っている")
        XCTAssertTrue(sync.returned(owner: "u1", now: now))
    }

    /// 🔴 **戻る直前に押したいいねを消さない。** 取りに行く前に押していても、サーバーにまだ書かれていないことがある
    func testKeepsWhatWasPressedJustBefore() async {
        stores.favorites.set("いま押した", favorite: true)
        stores.hidden.block("いまブロックした人")
        let recent = Date().addingTimeInterval(-AccountListSync.recentEdits)
        await run(AccountListSync(), server(), marks: AccountListSync.marks(of: stores, keepingSince: recent))
        XCTAssertEqual(stores.favorites.ids, ["l", "いま押した"], "押したばかりのいいねが消えた")
        XCTAssertEqual(stores.hidden.blockedUserIds, ["いや", "いまブロックした人"])
    }

    /// ずっと前に押した分は、サーバーの一覧に合わせる（Web で外した写真を残さない）
    func testOldEditsFollowTheServer() {
        var edits = LocalEdits()
        edits.reset(owner: "u1")
        edits.note("前", on: true, at: now.addingTimeInterval(-600))
        edits.note("今", on: true, at: now)
        XCTAssertEqual(edits.merged([], since: edits.mark(keepingSince: now.addingTimeInterval(-60))), ["今"])
        XCTAssertEqual(edits.merged([], since: edits.mark(keepingSince: now.addingTimeInterval(1))), [])
    }
}

/// 違う国へ着いたとき
@MainActor
final class TimeZoneChangeTests: XCTestCase {

    private var zone = "Asia/Tokyo"

    override func setUp() async throws {
        StubProtocol.reset()
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
    }

    override func tearDown() async throws {
        StubProtocol.reset()
        NSTimeZone.default = NSTimeZone.system
    }

    private func center(enabled: Bool) -> PushCenter {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        defaults.set(String(repeating: "ab", count: 32), forKey: "photo-gallery-apns-token")
        defaults.set(enabled, forKey: "photo-gallery-push-enabled.a")
        defaults.set(true, forKey: "photo-gallery-push-owner-known")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let session = URLSession(configuration: config)
        return PushCenter(service: {
            PushService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                       tokenProvider: StubTokenProvider(token: "t"), session: session))
        }, defaults: defaults, releaseDevice: {}, readAuthorization: { true }, readPermission: { .allowed },
           currentTimeZone: { [unowned self] in zone })
    }

    private func sentZones() -> [String] {
        StubProtocol.bodies.compactMap { (try? JSONSerialization.jsonObject(with: $0) as? [String: Any])?["timeZone"] as? String }
    }

    /// 🔴 時間帯が変わったら、戻ったときに1回だけ送り直す
    func testTimeZoneChangeRegistersAgainOnce() async {
        let push = center(enabled: true)
        await push.use(userId: "a")
        await push.registerIfPossible()
        await push.use(userId: "a")
        XCTAssertEqual(sentZones(), ["Asia/Tokyo"], "同じ国で送り直している")

        zone = "Pacific/Honolulu"
        await push.use(userId: "a")
        await push.use(userId: "a")
        XCTAssertEqual(sentZones(), ["Asia/Tokyo", "Pacific/Honolulu"])
    }

    /// 送れなかったら、次に戻ったときにやり直せる
    func testFailedTimeZoneIsNotRemembered() async {
        let push = center(enabled: true)
        await push.use(userId: "a")
        await push.registerIfPossible()
        zone = "Pacific/Honolulu"
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        await push.use(userId: "a")
        XCTAssertFalse(push.isRegistered)
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        await push.registerIfPossible()
        XCTAssertEqual(sentZones().last, "Pacific/Honolulu")
        XCTAssertTrue(push.isRegistered)
    }

    func testTimeZoneChangeDoesNotRegisterWhenTurnedOff() async {
        let push = center(enabled: false)
        await push.use(userId: "a")
        zone = "Pacific/Honolulu"
        await push.use(userId: "a")
        XCTAssertEqual(StubProtocol.requests, [])
    }

    /// 🔴 すれちがいの「今日」も新しい国の日付で決める（起動からずっと1つの入れ物なので）
    func testPassDayFollowsTheNewTimeZone() {
        NSTimeZone.default = TimeZone(identifier: "Asia/Tokyo")!
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pass-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PassStore(root: root, defaults: UserDefaults(suiteName: UUID().uuidString)!, schedule: { _, _, _, _ in })
        store.use(userId: "me")
        // 日本は 10月20日 10時、ハワイはまだ 10月19日
        let moment = ISO8601DateFormatter().date(from: "2026-10-20T01:00:00Z")!
        store.noteAway(true, now: moment)
        XCTAssertEqual(store.awayToday(now: moment), true)
        NSTimeZone.default = TimeZone(identifier: "Pacific/Honolulu")!
        XCTAssertNil(store.awayToday(now: moment), "前の国の日付のまま「今日」を決めている")
    }
}
