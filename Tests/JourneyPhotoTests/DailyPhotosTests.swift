import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 日常の写真（2026-12-31 owner）: 読む、分ける、入れ替える
@MainActor
final class DailyPhotosTests: XCTestCase {

    override func setUp() async throws {
        ScriptedProtocol.reset()
    }

    override func tearDown() async throws {
        ScriptedProtocol.reset()
    }

    private func api() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        return APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                         session: URLSession(configuration: config))
    }

    private func daily() -> DailyService {
        DailyService(api: api(), publicPhotosURL: URL(string: "https://api.example.test/photos")!)
    }

    private static func gallery() -> PublicGalleryService {
        PublicGalleryService(url: URL(string: "https://site.example.test/photos.json")!)
    }

    static func photo(_ id: String, daily: Bool = false, _ extra: [String: Any] = [:]) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "userId": "me", "published": true,
                                  "createdAt": "2026-12-01T00:00:00Z"]
        if daily { row["kind"] = "daily" }
        row.merge(extra) { $1 }
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private let mixed = """
    [{"id":"d1","src":"https://x/d1.jpg","userId":"me","kind":"daily","createdAt":"2026-12-03T00:00:00Z"},
     {"id":"t1","src":"https://x/t1.jpg","userId":"me","createdAt":"2026-12-02T00:00:00Z"},
     {"id":"d2","src":"https://x/d2.jpg","userId":"me","kind":"daily","published":false,"createdAt":"2026-12-01T00:00:00Z"}]
    """

    // MARK: - 読む

    func testOnlyDailyKindIsDaily() throws {
        XCTAssertTrue(try Self.photo("a", daily: true).isDaily)
        XCTAssertFalse(try Self.photo("a").isDaily, "印の無い写真は旅")
        XCTAssertFalse(try Self.photo("a", ["kind": "trip"]).isDaily)
        XCTAssertFalse(try Self.photo("a", ["kind": 3]).isDaily, "形の違う値で行ごと落とさない")
    }

    /// 旅の一覧に日常が混ざって返っても、`myPhotos()` は旅だけ。両方要る所は `kind=all`
    func testMyPhotosAreTripsOnly() async throws {
        ScriptedProtocol.script = [.init(match: "/user/photos", status: 200, body: mixed)]
        let service = PhotoService(api: api())
        let trips = try await service.myPhotos()
        XCTAssertEqual(trips.map(\.id), ["t1"])
        let volume = try await service.completeMyPhotos()
        XCTAssertEqual(volume?.map(\.id), ["t1"], "雑誌の番号に日常を数えている")
        XCTAssertNil(ScriptedProtocol.calls.first?.query ?? nil)

        ScriptedProtocol.reset()
        ScriptedProtocol.script = [.init(match: "/user/photos", status: 200, body: mixed)]
        let all = try await service.allMyPhotos()
        XCTAssertEqual(all.map(\.id), ["d1", "t1", "d2"])
        XCTAssertEqual(ScriptedProtocol.calls.first?.query, "kind=all")
    }

    /// 1枚を引く口: 404（見られない、口が無い）は nil、ほかの失敗は投げる
    func testSinglePhotoTellsGoneFromFailed() async throws {
        let service = PhotoService(api: api())
        let gone = try await service.photo(id: "p1")
        XCTAssertNil(gone)
        ScriptedProtocol.script = [.init(match: "/user/photos/p1", status: 500, body: "{}")]
        do {
            _ = try await service.photo(id: "p1")
            XCTFail("失敗を「無い」と言っている")
        } catch {}
    }

    /// `kind` を知らないサーバーは旅を返す。日常の札に旅を並べない
    func testTripsFromAnOldServerAreNotDaily() async throws {
        ScriptedProtocol.script = [.init(match: "/user/daily/u1", status: 200, body: #"{"items":\#(mixed),"nextCursor":"c"}"#)]
        let page = try await daily().of(userId: "u1", cursor: nil, signedIn: true)
        XCTAssertEqual(page.items.map(\.id), ["d1", "d2"])
        XCTAssertEqual(page.nextCursor, "c")
    }

    func testAvailabilityNeedsAnAnswer() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let availability = DailyAvailability(defaults: defaults)
        XCTAssertFalse(availability.isAvailable, "分かるまで日常の字を出さない")
        availability.note(APIError.unreachable)
        XCTAssertFalse(availability.isAvailable)
        availability.note(nil)
        XCTAssertTrue(DailyAvailability(defaults: defaults).isAvailable, "次に開いたとき覚えていない")
        availability.note(APIError.unreachable)
        XCTAssertTrue(availability.isAvailable, "一時の失敗で隠している")

        // 道の無い 404（API Gateway の形）
        ScriptedProtocol.script = [.init(match: "/feed/daily", status: 404, body: #"{"message":"Not Found"}"#)]
        do {
            _ = try await daily().home(cursor: nil)
            XCTFail("404 が読めたことになっている")
        } catch { availability.note(error) }
        XCTAssertFalse(availability.isAvailable, "口の無いサーバーで日常の字を出している")
    }

    // MARK: - 少しずつ読む

    func testPagesReadOnPastEmptyOnesAndStopAtTheEnd() async throws {
        let pages = DailyPages()
        let a = try Self.photo("a", daily: true), b = try Self.photo("b", daily: true)
        var asked: [String?] = []
        await pages.load { cursor in
            asked.append(cursor)
            switch cursor {
            case nil: return FeedPage(items: [], nextCursor: "1")
            case "1": return FeedPage(items: [a], nextCursor: "2")
            default: return FeedPage(items: [a, b], nextCursor: nil)
            }
        }
        XCTAssertEqual(asked, [nil, "1"], "空の頁で止まっている")
        XCTAssertEqual(pages.photos?.map(\.id), ["a"])
        XCTAssertTrue(pages.hasMore)
        await pages.loadMore()
        XCTAssertEqual(pages.photos?.map(\.id), ["a", "b"], "同じ写真を2枚並べている")
        XCTAssertFalse(pages.hasMore)
        await pages.loadMore()
        XCTAssertEqual(asked.count, 3)
    }

    /// 写真の URL を取り直すときは、並んでいる所まで読む。引いて更新は1頁目から
    func testReloadKeepsTheLength() async throws {
        let pages = DailyPages()
        let rows = try ["a", "b", "c"].map { try Self.photo($0, daily: true) }
        let read: DailyPages.Read = { cursor in
            let n = Int(cursor ?? "0")!
            return FeedPage(items: [rows[n]], nextCursor: n < 2 ? String(n + 1) : nil)
        }
        await pages.load(read)
        await pages.loadMore()
        await pages.load(keepingPages: true, read)
        XCTAssertEqual(pages.photos?.map(\.id), ["a", "b"], "読み直しで、見ている所が消える")
        XCTAssertTrue(pages.hasMore)
        await pages.load(read)
        XCTAssertEqual(pages.photos?.map(\.id), ["a"])
    }

    /// 続きを読めなかったら「もう一度」。前の写真は残す。人が替わったら、前の人の答えを捨てる
    func testPagesKeepPhotosOnFailure() async throws {
        let pages = DailyPages()
        let a = try Self.photo("a", daily: true)
        await pages.load { cursor in
            guard cursor == nil else { throw APIError.unreachable }
            return FeedPage(items: [a], nextCursor: "1")
        }
        await pages.loadMore()
        XCTAssertTrue(pages.moreFailed)
        XCTAssertEqual(pages.photos?.map(\.id), ["a"])

        let outcome = await pages.load { _ in
            pages.clear()
            return FeedPage(items: [a], nextCursor: nil)
        }
        guard case .dropped = outcome else { return XCTFail("前の人の答えを入れている") }
        XCTAssertNil(pages.photos)
    }

    /// 続きを読んでいる途中に読み直して、その読み直しが失敗しても、続きが止まらない
    func testFailedReloadDoesNotStopTheNextPage() async throws {
        let pages = DailyPages()
        let a = try Self.photo("a", daily: true), b = try Self.photo("b", daily: true)
        var asked = 0
        await pages.load { cursor in
            guard cursor != nil else { return FeedPage(items: [a], nextCursor: "1") }
            asked += 1
            if asked == 1 { _ = await pages.load { _ in throw APIError.unreachable } }
            return FeedPage(items: [b], nextCursor: nil)
        }
        await pages.loadMore()
        for _ in 0..<200 where pages.hasMore { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertFalse(pages.isLoadingMore, "輪が回ったまま")
        XCTAssertEqual(pages.photos?.map(\.id), ["a", "b"])
    }

    /// 初めから読んでいる間に頼まれた続きは、読み終えてから新しい続きの印で読む
    func testNextPageWaitsForTheReload() async throws {
        let pages = DailyPages()
        let rows = try ["a", "b", "c"].map { try Self.photo($0, daily: true) }
        await pages.load { _ in FeedPage(items: [rows[0]], nextCursor: "old") }
        var asked: [String?] = []
        await pages.load { cursor in
            asked.append(cursor)
            if cursor == nil { await pages.loadMore() }
            return cursor == nil ? FeedPage(items: [rows[1]], nextCursor: "new") : FeedPage(items: [rows[2]], nextCursor: nil)
        }
        for _ in 0..<200 where pages.hasMore { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(asked, [nil, "new"])
        XCTAssertEqual(pages.photos?.map(\.id), ["b", "c"])
    }

    // MARK: - 札

    func testShelves() throws {
        let trip = try Self.photo("t"), daily = try Self.photo("d", daily: true)
        let both = ProfileShelves(trips: [trip], daily: [daily])
        XCTAssertTrue(both.showsDaily)
        XCTAssertEqual(both.posts, [trip])
        XCTAssertEqual(both.dailyTab, [daily])
        // 日常だけの人は「投稿」に並べ、中身の無い札を出さない
        let only = ProfileShelves(trips: [], daily: [daily])
        XCTAssertFalse(only.showsDaily)
        XCTAssertEqual(only.posts, [daily])
        XCTAssertFalse(ProfileShelves(trips: [trip], daily: []).showsDaily)
        // 自分のページは、日常が0枚でも札を出す。日常だけでも「投稿」と混ぜない
        for shelves in [ProfileShelves(trips: [trip], daily: [], alwaysShowsDaily: true),
                        ProfileShelves(trips: [], daily: [], alwaysShowsDaily: true)] {
            XCTAssertTrue(shelves.showsDaily)
            XCTAssertTrue(shelves.dailyTab.isEmpty)
        }
        let mine = ProfileShelves(trips: [], daily: [daily], alwaysShowsDaily: true)
        XCTAssertEqual(mine.dailyTab, [daily])
        XCTAssertTrue(mine.posts.isEmpty, "同じ写真が2つの札に並ぶ")
        XCTAssertEqual(ProfileTab.tabs(isMe: true, showsDaily: true, showsPopular: true), [.posts, .daily, .popular, .trips])
        XCTAssertEqual(ProfileTab.tabs(isMe: false, showsDaily: true), [.posts, .daily])
    }

    /// 日常は、人気、乗車券、観光スポットの作例に入らない
    func testDailyStaysOutOfTripThings() throws {
        let daily = try (0..<20).map { try Self.photo("d\($0)", daily: true, ["likes": 9]) }
        XCTAssertFalse(ProfilePopular(daily).isEnough)
        XCTAssertTrue(ProfilePopular(daily).photos.isEmpty)
        XCTAssertFalse(PassExchange.isPublicCard(daily[0]))
        XCTAssertTrue(PostedPhotos.publicShowable(daily).isEmpty, "投稿したばかりの日常を公開の一覧に重ねている")
        let links = SpotPhotoLinks(links: ["d0": "sp_1", "t": "sp_1"])
        XCTAssertNil(links.spotId(for: daily[0]), "日常を観光スポットに結んでいる")
        XCTAssertNil(links.candidate(for: daily[0]))
        XCTAssertEqual(links.spotId(for: try Self.photo("t")), "sp_1")
    }

    /// 「日常」は覚えない（次に開くと、ふだんの見方に戻る）
    func testHomeDoesNotRememberDaily() {
        let memory = DiscoverFeedMemory(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        memory.setSide(.list, for: "a")
        memory.noteLastSide(.list)
        memory.setSide(.daily, for: "a")
        memory.noteLastSide(.daily)
        XCTAssertEqual(memory.side(for: "a"), .list)
        XCTAssertEqual(memory.lastSide, .list)
    }

    func testOthersCountSaysThereIsMore() {
        func value(_ more: Bool, _ count: ProfileLine.PhotoCount) -> String? {
            ProfileLine.counts(followers: .pending, following: .pending, photos: count, photosHaveMore: more).first?.value
        }
        XCTAssertEqual(value(true, .loaded(72)), "72+")
        XCTAssertEqual(value(false, .loaded(72)), "72")
        XCTAssertEqual(value(true, .failed), ProfileLine.failedMark)
        XCTAssertNil(value(true, .pending))
    }

    // MARK: - マイページ

    /// 旅と日常を分け、数は合計。旅から作る物には旅だけが渡る
    func testMyPageSplitsTripsAndDaily() async throws {
        ScriptedProtocol.script = [
            .init(match: "/user/profile", status: 200, body: #"{"userId":"me","displayName":"私","pinnedPhotoIds":["d2"]}"#),
            .init(match: "/user/photos", status: 200, body: mixed),
        ]
        let model = MyPageViewModel(api: api(), gallery: Self.gallery())
        await model.load(for: "me")
        XCTAssertEqual(model.photos.map(\.id), ["t1"])
        XCTAssertEqual(model.daily.map(\.id), ["d2", "d1"], "日常の中でもピン留めが先頭")
        XCTAssertEqual(model.photoCount, .loaded(3))
        XCTAssertEqual(model.serverRead?.publishedIds, ["d1", "t1"])
        XCTAssertEqual(model.serverRead?.openIds, ["t1"], "日常を乗車券にできる写真に数えている")

        // 投稿したばかりの日常は、日常の側へ
        model.showPosted([try Self.photo("d3", daily: true, ["createdAt": "2026-12-05T00:00:00Z"])], for: "me")
        XCTAssertEqual(model.photos.map(\.id), ["t1"])
        XCTAssertTrue(model.daily.contains { $0.id == "d3" })
        model.forgetPhotos(for: "other")
        XCTAssertTrue(model.daily.isEmpty, "前の人の日常が残る")
    }

    // MARK: - 入れ替え

    private func titled(_ id: String, group: String? = "g") throws -> Photo {
        var extra: [String: Any] = ["title": "題", "location": "敦賀", "coords": ["lat": 35.65, "lng": 136.05], "tags": ["海"],
                                    "category": "海", "spotId": "sp_1", "description": "ひとこと"]
        extra["groupId"] = group
        return try Self.photo(id, extra)
    }

    /// 移した姿には場所と題が無い。ひとことと並びの元は残る
    func testMovedPhotoHasNoPlace() throws {
        let photo = try titled("p")
        let daily = DailyMove.moved(photo, toDaily: true)
        XCTAssertTrue(daily.isDaily)
        XCTAssertNil(daily.location)
        XCTAssertNil(daily.coords)
        XCTAssertNil(daily.spotId)
        XCTAssertNil(daily.tags)
        XCTAssertEqual(daily.displayTitle, "")
        XCTAssertEqual(daily.paragraphs, ["ひとこと"])
        XCTAssertEqual(daily.accessibilityText, "ひとこと", "日常のマスを「写真」としか読まない")
        XCTAssertEqual(daily.createdAt, photo.createdAt)
        XCTAssertFalse(DailyMove.moved(daily, toDaily: false).isDaily)
    }

    /// 投稿の写真を全部移し、「元に戻す」で題と撮影地ごと戻す。並び順は変わらない
    func testMovesTheWholePostAndUndoes() async throws {
        let move = DailyMove(), toasts = ToastCenter(), ledger = PhotoEditLedger()
        let post = [try titled("p1"), try titled("p2")]
        var sent: [String] = []
        let send: DailyMove.Send = { id, patch in
            let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(patch)) as? [String: Any]
            XCTAssertEqual(body?.keys.sorted(), ["kind"], "入れ替えで、ほかの欄も送っている")
            sent.append("\(id):\(body?["kind"] as? String ?? "")")
        }
        await move.run(post, toDaily: true, ledger: ledger, toasts: toasts, send: send)
        XCTAssertEqual(sent, ["p1:daily", "p2:daily"])
        XCTAssertEqual(toasts.current?.text, "日常に移しました")
        XCTAssertEqual(move.applied(to: post).map(\.isDaily), [true, true])
        XCTAssertEqual(ledger.apply(to: post).map(\.isDaily), [true, true], "古い一覧に、移した姿が重ならない")

        let undone = await toasts.undo?.run()
        XCTAssertEqual(undone, true)
        XCTAssertEqual(sent.suffix(2), ["p1:trip", "p2:trip"])
        let back = move.applied(to: post.map { DailyMove.moved($0, toDaily: true) })
        XCTAssertEqual(back.map(\.location), ["敦賀", "敦賀"])
        XCTAssertEqual(back.map(\.createdAt), post.map(\.createdAt))
        XCTAssertEqual(ledger.apply(to: post).map(\.isDaily), [false, false], "元に戻したのに日常のまま")
        XCTAssertEqual(move.revision, 2)
    }

    /// 途中で止まったら、残りをもう一度送れる
    func testStoppedMoveCanBeRetried() async throws {
        let move = DailyMove(), toasts = ToastCenter()
        var sent: [String] = []
        var broken = true
        await move.run([try titled("p1"), try titled("p2")], toDaily: true, ledger: PhotoEditLedger(), toasts: toasts) { id, _ in
            if id == "p2", broken { throw APIError.unreachable }
            sent.append(id)
        }
        XCTAssertEqual(toasts.current?.text, "2枚のうち1枚を移せませんでした")
        XCTAssertNil(toasts.undo)
        broken = false
        toasts.current?.action?()
        for _ in 0..<200 where sent.last != "p2" { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(sent.last, "p2", "残りが送られない")
    }

    /// 日常へ移した写真は、作り直す前の公開の一覧からも消える
    func testMovedPhotoLeavesThePublicList() async throws {
        let gallery = Self.gallery()
        let photo = try titled("p", group: nil)
        let before = await gallery.presentFeed([photo], reachedEnd: true)
        XCTAssertEqual(before.map(\.id), ["p"])
        gallery.edits.record(DailyMove.moved(photo, toDaily: true), since: gallery.edits.mark)
        let after = await gallery.presentFeed([photo], reachedEnd: true)
        XCTAssertTrue(after.isEmpty, "日常へ移した写真が旅の一覧に残る")
        let mixed = await gallery.presentFeed([try Self.photo("d", daily: true)], reachedEnd: true)
        XCTAssertTrue(mixed.isEmpty)
    }

    // MARK: - 1枚ずつ引く

    func testLooseAsksOnlyForUnknownOnesOnce() async throws {
        let loose = LoosePhotos()
        let asked = Locked<[String]>([])
        let daily = try Self.photo("d", daily: true), known = try Self.photo("t")
        let fetch: LoosePhotos.Fetch = { id in
            asked.withLock { $0.append(id) }
            return id == "d" ? daily : nil
        }
        let off = await loose.photos(["d", "t"], missingFrom: [[known]], owner: "a", available: false, fetch: fetch)
        XCTAssertTrue(off.isEmpty)
        XCTAssertTrue(asked.withLock { $0 }.isEmpty, "日常の口が無いサーバーに聞いている")
        for _ in 0..<2 {
            let found = await loose.photos(["d", "t", "gone"], missingFrom: [[known]], owner: "a", available: true, fetch: fetch)
            XCTAssertEqual(found.map(\.id), ["d"])
        }
        XCTAssertEqual(asked.withLock { $0 }.sorted(), ["d", "gone"], "知っている写真か、無いと分かった写真をまた聞いている")
        _ = await loose.photos(["d"], missingFrom: [], owner: "b", available: true, fetch: fetch)
        XCTAssertEqual(asked.withLock { $0 }.count, 3, "前の人の控えを使っている")
    }

    // MARK: - 見本の通信

    func testPreviewBackendMovesPhotosBothWays() async throws {
        let store = PreviewBackend.Store()
        nonisolated(unsafe) let feed: [[String: Any]] = [["id": "mine", "src": "s", "userId": "me", "title": "題", "location": "敦賀"],
                                                         ["id": "f1", "src": "s", "userId": "friend", "location": "京都"]]
        func ask(_ method: String, _ path: [String], _ body: [String: Any] = [:]) async -> PreviewBackend.Reply {
            await PreviewBackend.reply(method: method, route: path, body: try? JSONSerialization.data(withJSONObject: body), userId: "me",
                                       store: store, myDaily: 1, publicFeed: { feed }, publicLikes: { _ in nil })
        }
        func ids(_ reply: PreviewBackend.Reply) throws -> [String] {
            let page = try JSONDecoder.api.decode(FeedPage.self, from: reply.body)
            XCTAssertTrue(page.items.allSatisfy { $0.isDaily && $0.location == nil && $0.title == nil })
            return page.items.map(\.id)
        }
        let home = await ask("GET", ["feed", "daily"])
        XCTAssertEqual(try ids(home), ["preview-daily-1", "preview-daily-friend-1"])
        _ = await ask("PUT", ["photos", "mine"], ["kind": "daily"])
        let mine = await ask("GET", ["user", "daily", "me"])
        XCTAssertEqual(try ids(mine), ["preview-daily-1", "mine"])
        _ = await ask("PUT", ["photos", "mine"], ["kind": "trip"])
        let back = await ask("GET", ["user", "daily", "me"])
        XCTAssertEqual(try ids(back), ["preview-daily-1"])
        let one = await ask("GET", ["user", "photos", "mine"])
        XCTAssertEqual(one.status, 404)
    }
}
