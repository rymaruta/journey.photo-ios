import XCTest
@testable import JourneyPhoto
import StoreKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 使い続けて数や期限に当たったとき（行きたい場所の上限・Pro の支払い・すれちがいの人数）
@MainActor
final class LongUseLimitsTests: XCTestCase {

    private var api: APIClient!
    private var session: URLSession!

    override func setUp() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
        api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                        tokenProvider: StubTokenProvider(token: "t"), session: session)
    }

    override func tearDown() async throws { StubProtocol.reset() }

    // MARK: - 行きたい場所

    private func wishlist(_ count: Int, user: String? = "u1") -> WishlistStore {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        defaults.set((0..<count).map { "SPOT-\($0)" }, forKey: "journey-photo-wishlist" + (user.map { ":\($0)" } ?? ""))
        let store = WishlistStore(defaults: defaults)
        store.use(userId: user)
        return store
    }

    /// 🔴 500か所あるときは足さずに理由を言う（サーバーは一番古い場所を黙って落とす）
    func testFullWishlistStopsBeforeSending() async {
        StubProtocol.respond(status: 200, body: #"{"saved":true,"slugs":[]}"#)
        let store = wishlist(500)
        let outcome = await WishlistSync.toggle("SPOT-new", store: store, service: SavedSpotService(api: api))
        XCTAssertEqual(outcome, .full(removing: 1))
        XCTAssertFalse(store.contains("SPOT-new"))
        XCTAssertEqual(StubProtocol.requests, [], "送ると一番古い場所が消える")
        XCTAssertEqual(WishlistSync.notice(for: outcome)?.text, "行きたい場所は500か所までです。どこかを外すと入れられます")
        XCTAssertEqual(WishlistSync.addProblemNotice(for: outcome)?.kind, .failure)
        XCTAssertNil(WishlistSync.noticeAction(for: outcome))
        XCTAssertFalse(SpotWants.counts(outcome), "入っていないのに「行きたい」に数えている")

        // もう入っている場所・外す操作・外した後の追加は止めない
        let again = await WishlistSync.set("SPOT-1", wanted: true, store: store, service: SavedSpotService(api: api))
        XCTAssertEqual(again, .synced(wanted: true))
        let removed = await WishlistSync.toggle("SPOT-0", store: store, service: SavedSpotService(api: api))
        XCTAssertEqual(removed, .synced(wanted: false))
        let added = await WishlistSync.toggle("SPOT-new", store: store, service: SavedSpotService(api: api))
        XCTAssertEqual(added, .synced(wanted: true))
    }

    /// 上限を超えて持っている人には、1か所外しても入らないので数で言う
    func testOverfullWishlistSaysHowManyToRemove() async {
        let outcome = await WishlistSync.toggle("SPOT-new", store: wishlist(503), service: SavedSpotService(api: api))
        XCTAssertEqual(outcome, .full(removing: 4))
        XCTAssertEqual(WishlistSync.notice(for: outcome)?.text, "行きたい場所は500か所までです。4か所外すと入れられます")
    }

    /// Web で付け直したいいねは、この端末で外した印が残っていても「いいねした写真」に出る
    func testRelikedElsewhereComesBackToTheList() {
        let likes = FavoritesStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        likes.use(userId: "u1")
        likes.set("付け直した", favorite: false)
        likes.set("外したまま", favorite: false)
        likes.replace(with: ["付け直した"], for: "u1", since: likes.syncMark)
        XCTAssertEqual(likes.listedIds(server: ["付け直した", "外したまま"]), ["付け直した"])
    }

    /// 🔴 端末にしか無い分を送る同期でも、上限を超えて送らない（残りは端末に残す）
    func testSyncSendsOnlyWhatFits() async throws {
        let server = (0..<499).map { "SPOT-s\($0)" }
        let list = String(data: try JSONSerialization.data(withJSONObject: ["slugs": server]), encoding: .utf8)!
        StubProtocol.respondInOrder([(200, list), (200, #"{"saved":true,"slugs":[]}"#)])
        let store = wishlist(3)
        await WishlistSync.sync(owner: "u1", since: store.syncMark, store: store, service: SavedSpotService(api: api),
                                isCurrent: { true })
        XCTAssertEqual(StubProtocol.requests, ["GET /user/spots", "POST /user/spots"], "入らない分まで送っている")
        XCTAssertEqual(store.spotIds.count, 502, "送れない分を端末からも消している")
    }

    // MARK: - Pro の支払い

    private func subscription(_ payment: ProSubscriptionState.Payment) -> ProSubscriptionState {
        ProSubscriptionState(plan: .monthly, renewalDate: Date(timeIntervalSince1970: 1_800_000_000),
                             willAutoRenew: true, displayPrice: "¥500", payment: payment)
    }

    private let problem = "お支払いを確認できませんでした、App Store で管理"

    /// 🔴 猶予の間は、過ぎた日付ではなく理由を出す
    func testGraceReplacesThePastDate() {
        XCTAssertEqual(ProStatusText.renewalLine(isPro: true, state: subscription(.grace)), "お支払いを確認できませんでした")
        XCTAssertEqual(ProStatusText.settingsDetail(isPro: true, state: subscription(.grace)), problem)
        XCTAssertTrue(ProStatusText.renewalLine(isPro: true, state: subscription(.fine))?.hasPrefix("次の更新") == true)
    }

    /// 🔴 **別の Apple ID で払い直した人に言わない**（サーバーは Pro・この端末には前の購読がやり直しのまま残る）。
    /// 過ぎた日付も出さない。Pro か分からないときも言わない
    func testRetryingIsSilentWhileTheServerSaysPro() {
        for isPro in [true, nil] as [Bool?] {
            XCTAssertNil(ProStatusText.renewalLine(isPro: isPro, state: subscription(.retrying)))
            XCTAssertEqual(ProStatusText.settingsDetail(isPro: isPro, state: subscription(.retrying)), "App Store で管理")
        }
    }

    /// Pro が切れた後も、もう一度買う案内ではなく支払い方法を直す所へ
    func testPaymentProblemLeadsToManageEvenWithoutPro() {
        XCTAssertEqual(ProStatusText.settingsAction(isPro: false, state: subscription(.retrying)), .manage)
        XCTAssertEqual(ProStatusText.settingsAction(isPro: false, state: subscription(.fine)), .paywall)
        XCTAssertEqual(ProStatusText.settingsAction(isPro: true, state: subscription(.grace)), .page)
        XCTAssertEqual(ProStatusText.settingsDetail(isPro: false, state: subscription(.retrying)), problem)
    }

    // MARK: - すれちがいの持ち主

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func card(_ photo: String, owner: String?, opened: Bool) -> PassEncounter {
        PassEncounter(id: photo, photoId: photo, note: "", showsFrom: true, metHour: now, deliverAt: now, placeName: nil,
                      placeLat: nil, placeLng: nil, number: 1, opened: opened, ownerId: owner)
    }

    func testHomeAsksOnlyForUnopenedOwners() {
        let cards = [card("p1", owner: "a", opened: true), card("p2", owner: "b", opened: false),
                     card("p3", owner: "b", opened: false), card("p4", owner: nil, opened: false)]
        XCTAssertEqual(PassOwnerFetch.ids(for: cards, scope: .unopened, fetchedAt: [:], now: now), ["b"])
        XCTAssertEqual(PassOwnerFetch.ids(for: cards, scope: .book, fetchedAt: [:], now: now), ["a", "b"])
        XCTAssertEqual(PassOwnerFetch.ids(for: cards, scope: .photosOnly, fetchedAt: [:], now: now), [])
    }

    /// 覚えた分は3日使い、過ぎた分は1回20人まで引き直す
    func testStaleOwnersAreRefreshedALittleAtATime() {
        let people = (0..<50).map { String(format: "u%02d", $0) }
        let cards = people.map { card("p-" + $0, owner: $0, opened: true) } + [card("p-new", owner: "new", opened: true)]
        let recent = Dictionary(uniqueKeysWithValues: people.map { ($0, now.addingTimeInterval(-2 * 86_400)) })
        XCTAssertEqual(PassOwnerFetch.ids(for: cards, scope: .book, fetchedAt: recent, now: now), ["new"])
        let old = recent.mapValues { $0.addingTimeInterval(-2 * 86_400) }
        XCTAssertEqual(PassOwnerFetch.ids(for: cards, scope: .book, fetchedAt: old, now: now),
                       ["new"] + people.prefix(20))
    }

    /// 🔴 取り消された読み込みに返る端末の古い一覧で、「写真が一覧に無い」と決めない（知らせを押した合図を捨てていた）
    func testCancelledResolveDecidesNothing() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pass-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PassStore(root: root, defaults: UserDefaults(suiteName: UUID().uuidString)!, schedule: { _, _, _, _ in })
        store.use(userId: "me")
        store.update { $0.enabled = true; $0.cardPhotoId = "mine" }
        XCTAssertNotNil(store.record(.init(photoId: "new", showsFrom: true, note: ""), at: now.addingTimeInterval(-60)))
        let snapshot = PhotoSnapshotStore(fileName: UUID().uuidString)
        snapshot.save(Data(#"[{"id":"old","src":"https://x/old.jpg","userId":"ann"}]"#.utf8))
        let gallery = PublicGalleryService(url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                           session: session, snapshot: snapshot)
        let profiles = ProfileService(api: api), now = now
        let task = Task { await store.resolve(gallery: gallery, profiles: profiles, now: now) }
        task.cancel()
        _ = await task.value
        XCTAssertTrue(store.hasUnchecked(now: now), "古い一覧で確かめ終えたことにした")
        XCTAssertNil(store.encounters.first?.photoMissing)
    }

    /// 🔴 圏外（サーバーの不調）で返る端末の控えでも決めない。この起動で前に網から読んだ控えでも同じ。
    /// 網で確かめられたら決める
    func testOfflineResolveDecidesNothingUntilTheNetworkAnswers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pass-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PassStore(root: root, defaults: UserDefaults(suiteName: UUID().uuidString)!, schedule: { _, _, _, _ in })
        store.use(userId: "me")
        store.update { $0.enabled = true; $0.cardPhotoId = "mine" }
        let list = #"[{"id":"old","src":"https://x/old.jpg","userId":"ann"}]"#
        let gallery = PublicGalleryService(url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                           session: session, snapshot: PhotoSnapshotStore(fileName: UUID().uuidString))
        StubProtocol.respond(path: "photos.json", status: 200, body: list)
        let before = try await gallery.fetchPhotosTagged(force: true)
        XCTAssertTrue(before.confirmed)

        StubProtocol.reset()
        StubProtocol.respond(status: 503, body: "{}")
        let fallback = try await gallery.fetchPhotosTagged(force: true)
        XCTAssertEqual(fallback.photos.map(\.id), ["old"])
        XCTAssertFalse(fallback.confirmed, "読めなかった回の控えを、網で確かめた一覧と言った")

        XCTAssertNotNil(store.record(.init(photoId: "new", showsFrom: true, note: ""), at: now.addingTimeInterval(-60)))
        // 60秒の控えを持たない別の口（起動し直した後と同じ）で、端末の控えだけが返る
        let snapshot = PhotoSnapshotStore(fileName: UUID().uuidString)
        snapshot.save(Data(list.utf8))
        let relaunched = PublicGalleryService(url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                              session: session, snapshot: snapshot)
        let profiles = ProfileService(api: api)
        await store.resolve(gallery: relaunched, profiles: profiles, scope: .photosOnly, now: now)
        XCTAssertNil(store.encounters.first?.photoMissing, "圏外の古い一覧で「写真が無い」と決めた")
        XCTAssertTrue(store.hasUnchecked(now: now))

        StubProtocol.respond(path: "photos.json", status: 200, body: list)
        await store.resolve(gallery: relaunched, profiles: profiles, scope: .photosOnly, now: now)
        XCTAssertEqual(store.encounters.first?.photoMissing, true)
        XCTAssertFalse(store.hasUnchecked(now: now))
    }

    /// 🔴 一度引いた持ち主は、アプリを開き直しても引き直さない。帳から消した・退会した分は残さない
    func testOwnersSurviveARelaunch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pass-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        func store() -> PassStore {
            let store = PassStore(root: root, defaults: defaults, schedule: { _, _, _, _ in })
            store.use(userId: "me")
            return store
        }
        let list = #"[{"id":"p1","src":"https://x/p1.jpg","userId":"ann"},{"id":"p2","src":"https://x/p2.jpg","userId":"bob"}]"#
        StubProtocol.respond(path: "photos.json", status: 200, body: list)
        StubProtocol.respond(path: "/profile/ann", status: 200,
                             body: #"{"userId":"ann","displayName":"アン","homeLocation":"京都市","passFace":true,"bio":"ひみつ"}"#)
        StubProtocol.respond(path: "/profile/bob", status: 200, body: #"{"userId":"bob","username":"bob"}"#)
        let gallery = PublicGalleryService(url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                           session: session, snapshot: PhotoSnapshotStore(fileName: UUID().uuidString))
        func asked() -> [String] { StubProtocol.requests.filter { $0.contains("/profile/") }.sorted() }

        let first = store()
        first.update { $0.enabled = true; $0.cardPhotoId = "mine"; $0.delivery = .instant }
        let met = now.addingTimeInterval(-3600)
        let one = try XCTUnwrap(first.record(.init(photoId: "p1", showsFrom: true, note: ""), at: met))
        XCTAssertNotNil(first.record(.init(photoId: "p2", showsFrom: true, note: ""), at: met))
        first.markOpened([one.id])
        await first.resolve(gallery: gallery, profiles: ProfileService(api: api), scope: .unopened, now: now)
        XCTAssertEqual(asked(), ["GET /profile/bob"], "開いたカードの持ち主までホームで引いている")
        await first.resolve(gallery: gallery, profiles: ProfileService(api: api), now: now)
        XCTAssertEqual(asked(), ["GET /profile/ann", "GET /profile/bob"])

        StubProtocol.clearRequests()
        let reopened = store()
        XCTAssertEqual(reopened.ownerNames, ["ann": "アン", "bob": "bob"])
        XCTAssertEqual(reopened.owners["ann"]?.showsPassFace, true)
        XCTAssertEqual(reopened.owners["bob"]?.showsPassFace, false)
        XCTAssertEqual(reopened.ownerPrefectures["ann"], first.ownerPrefectures["ann"])
        XCTAssertNil(reopened.owners["ann"]?.bio, "券面に出さない物まで端末に残している")
        await reopened.resolve(gallery: gallery, profiles: ProfileService(api: api), now: now)
        XCTAssertEqual(asked(), [], "開き直すたびに全員を引いている")

        reopened.remove(one.id)
        XCTAssertEqual(store().ownerNames, ["bob": "bob"], "帳から消した人が端末に残っている")
        PassStore.removeData(for: "me", root: root, defaults: defaults)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
    }
}
