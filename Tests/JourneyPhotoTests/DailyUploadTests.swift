import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 日常の投稿（2026-12-31 owner）: いつも旅から始まり、日常では位置も題も使わず、選んだ方が最後まで残る
@MainActor
final class DailyUploadTests: XCTestCase {

    private let defaults = UserDefaults(suiteName: "DailyUploadTests.\(UUID().uuidString)")!
    nonisolated private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("DailyUploadTests-\(UUID().uuidString)")

    override func setUp() async throws {
        try await super.setUp()
        ScriptedProtocol.reset()
    }

    override func tearDown() async throws {
        ScriptedProtocol.reset()
        try? FileManager.default.removeItem(at: directory)
        try await super.tearDown()
    }

    private func model() -> UploadViewModel {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        let session = URLSession(configuration: config)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                            session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.locationPreference = UploadLocationPreference(defaults: defaults)
        model.drafts = UploadDraftStore(defaults: defaults, directory: directory)
        model.recentPlaces = .places(defaults: defaults)
        model.draftOwner = "a"
        model.useLocationOwner("a")
        model.makeDraftThumbnail = { _ in nil }
        model.makeStripThumb = { _ in nil }
        return model
    }

    private func shot(_ byte: UInt8, coords: Photo.Coords? = Photo.Coords(lat: 35.65, lng: 136.05)) -> ImagePreparer.Prepared {
        ImagePreparer.Prepared(data: Data(repeating: byte, count: 16), fileName: "photo\(byte).jpg", contentType: "image/jpeg",
                               exif: nil, coords: coords, takenOn: "2026-12-12")
    }

    private func scriptUpload(save: Int = 200, count: Int = 3) {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = (1...count).map { n in
            .init(match: "/upload/presigned-url", status: 200, body: """
            {"presignedUrl":"https://s3.example.test/put?sig=\(n)","key":"uploads/a/\(n).jpg",
             "publicUrl":"https://cdn.example.test/uploads/a/\(n).jpg","photoId":"p\(n)","contentType":"image/jpeg"}
            """, once: true)
        } + [.init(match: "/put", status: 200, body: ""),
             .init(match: "/upload/save", status: save, body: """
             {"success":true,"photo":{"id":"p1","src":"https://x/p1.jpg","userId":"a","kind":"daily"},"label":null,"labelSkipped":"draft"}
             """)]
    }

    private func saves() throws -> [[String: Any]] {
        try ScriptedProtocol.calls.filter { $0.path == "/upload/save" }.map {
            try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap($0.body)) as? [String: Any])
        }
    }

    func testStartsWithTrip() {
        let model = model()
        XCTAssertFalse(model.isDaily)
        XCTAssertTrue(model.mayChooseKind)
        model.spot = UploadSpotTarget(spotId: "sp_1", name: "気比の松原", coords: nil)
        XCTAssertFalse(model.mayChooseKind, "観光スポットの頁から来た投稿で、日常を選べる")
    }

    /// 日常で送るのは、写真、ひとこと、撮影日、公開範囲だけ。複数枚は1つの投稿で、ひとことは全部に付く
    func testDailySendsNoPlaceTitleOrTags() async throws {
        let model = model()
        model.append(shot(1))
        model.append(shot(2))
        model.items[0].title = "旅の題"
        model.items[0].location = "敦賀"
        model.items[0].caption = "散歩"
        model.items[1].caption = "消える"
        model.tagsText = "海"
        model.category = "海"
        model.companions = [FollowUser(id: "u2", name: "友", deleted: nil, username: nil)]
        model.inspired = InspiredBy.Pick(photo: try DailyPhotosTests.photo("src"))
        model.groupsAsOnePost = false
        model.chooseVisibility(published: true, audience: .followers)
        model.chooseKind(daily: true)
        scriptUpload()
        await model.submit()

        let bodies = try saves()
        XCTAssertEqual(bodies.count, 2)
        for body in bodies {
            XCTAssertEqual(body["kind"] as? String, "daily")
            XCTAssertEqual(body["description"] as? String, "散歩")
            XCTAssertEqual(body["audience"] as? String, "followers")
            XCTAssertEqual(body["date"] as? String, "2026-12-12")
            for key in ["title", "location", "coords", "category", "tags", "spotId", "spotAuto", "inspiredBy"] {
                XCTAssertNil(body[key], "日常で \(key) を送っている")
            }
        }
        let groups = Set(bodies.compactMap { $0["groupId"] as? String })
        XCTAssertEqual(groups.count, 1, "まとめて選んだ日常が、別々の投稿になる")
        XCTAssertFalse(UploadGrouping.isTripGroup(groups.first))
        XCTAssertTrue(ScriptedProtocol.calls.allSatisfy { !$0.path.contains("companions") }, "一緒に行った人を付けている")
        XCTAssertTrue(model.postedDaily)
        XCTAssertNil(model.quietPostedCard)
        XCTAssertTrue(model.recentPlaceNames().isEmpty, "日常の写真の撮影地を覚えている")
        XCTAssertFalse(model.isDaily, "次の投稿が旅から始まらない")
    }

    func testTripSendsNoKind() async throws {
        let model = model()
        model.append(shot(1))
        model.items[0].title = "題"
        scriptUpload()
        await model.submit()
        let body = try XCTUnwrap(try saves().first)
        XCTAssertNil(body["kind"])
        XCTAssertEqual(body["title"] as? String, "題")
        XCTAssertNotNil(body["coords"])
    }

    /// 日常にすると、写真の位置から入れた地名を外し、位置を聞きにも行かない。旅に戻すと引き直す。書いた題は残る
    func testDailyNeverAsksForThePlace() async throws {
        let model = model()
        model.chooseKind(daily: true)
        model.append(shot(1))
        XCTAssertNil(model.items[0].prepared.coords, "日常で選んだ写真の位置を持っている")
        XCTAssertTrue(model.placeTasks.isEmpty)
        await model.fillPlaceName(for: model.items[0].id, lat: 35.65, lng: 136.05)
        XCTAssertTrue(ScriptedProtocol.calls.isEmpty, "日常で位置を問い合わせている")
        XCTAssertFalse(model.mayShowToAI(model.items[0].id, userId: "a"))

        let other = self.model()
        other.append(shot(2))
        other.items[0].title = "題"
        other.items[0].fillAutomatically("敦賀")
        XCTAssertFalse(other.placeTasks.isEmpty)
        XCTAssertEqual(other.placeItems.map(\.id), other.items.map(\.id))
        other.chooseKind(daily: true)
        XCTAssertTrue(other.placeTasks.isEmpty, "日常にしても、引いている地名が止まらない")
        XCTAssertTrue(other.placeItems.isEmpty, "日常に撮影地の欄を出し、候補を探している")
        XCTAssertEqual(other.items[0].location, "", "写真の位置から入れた地名が残る")
        other.chooseKind(daily: false)
        await other.readLocations()
        XCTAssertFalse(other.placeTasks.isEmpty, "旅に戻しても撮影地を引かない")
        XCTAssertEqual(other.items[0].title, "題")
    }

    /// 下書きは日常のまま戻り、位置を持たない
    func testDraftKeepsDaily() async throws {
        let first = model()
        first.append(shot(1))
        first.chooseKind(daily: true)
        first.items[0].caption = "散歩"
        XCTAssertTrue(first.saveDraft())
        let saved = try XCTUnwrap(first.drafts?.draft(for: "a"))
        XCTAssertEqual(saved.kind, "daily")
        XCTAssertNil(saved.items.first?.coords, "日常の下書きに位置を残している")
        XCTAssertTrue(DraftPlaceStore.searchItems(of: saved).isEmpty, "日常の下書きの撮影地を探している")

        let next = model()
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        XCTAssertTrue(next.isDaily, "日常のつもりの下書きが旅になる")
        XCTAssertEqual(next.items.first?.caption, "散歩")
        XCTAssertFalse(next.kindLocked)

        // 前の版の下書き（印が無い）は旅
        next.chooseKind(daily: false)
        XCTAssertTrue(next.saveDraft())
        XCTAssertNil(next.drafts?.draft(for: "a")?.kind)
    }

    /// 送れなかった投稿は日常のまま。アプリが終わっても、控えから日常のまま送り直せる。途中で旅に替えられない
    func testRetryAndJournalKeepDaily() async throws {
        let model = model()
        model.append(shot(1))
        model.append(shot(2))
        model.items[0].caption = "散歩"
        model.chooseKind(daily: true)
        ScriptedProtocol.script = [.init(match: "/upload/presigned-url", status: 500, body: "{}")]
        await model.submit()
        XCTAssertTrue(model.isDaily, "失敗したら旅に戻る")
        XCTAssertEqual(model.items.count, 2)
        let journal = try XCTUnwrap(model.journalId)

        let next = self.model()
        let restored = await next.restoreDraft(from: .send(journal))
        XCTAssertTrue(restored)
        XCTAssertTrue(next.isDaily)
        XCTAssertTrue(next.kindLocked, "送り始めた投稿の途中で、旅と日常が割れる")
        next.chooseKind(daily: false)
        XCTAssertTrue(next.isDaily)
        scriptUpload(count: 4)
        await next.submit()
        XCTAssertEqual(try saves().compactMap { $0["kind"] as? String }, ["daily", "daily"])
    }

    /// 旅の下書きを読み込んだら旅に戻す
    func testTripPlanTurnsDailyOff() async throws {
        let model = model()
        model.chooseKind(daily: true)
        let shot = LibraryShot(id: "s1", date: Date(timeIntervalSince1970: 1_790_000_000), lat: nil, lng: nil)
        let trip = LibraryTrip(id: "t", shots: [shot], start: shot.date, end: shot.date, days: [], center: nil,
                               timeZone: .current, zoneIsKnown: true)
        model.readLibraryAsset = { _, _ in nil }
        await model.loadTrip(TripPostPlan(trip: trip, shotIds: ["s1"], places: [:], withoutLocation: [], name: "旅", word: "",
                                          published: true, audience: .everyone))
        XCTAssertFalse(model.isDaily)
    }

    // MARK: - 言葉とプレビュー

    func testButtonSaysWhere() {
        XCTAssertEqual(UploadSubmitBar.title(count: 1, daily: false), "旅に投稿する")
        XCTAssertEqual(UploadSubmitBar.title(count: 3, daily: true), "日常に3枚投稿する")
        XCTAssertEqual(UploadSubmitBar.title(count: 3, daily: nil), UploadSubmitBar.title(count: 3), "選べない画面で行き先を言っている")
        XCTAssertFalse(Audience.everyone.photoNote(daily: true).contains("検索から見つけ"))
        XCTAssertEqual(Audience.followers.photoNote(daily: true), Audience.followers.photoNote)
    }

    func testPreviewShowsDaily() throws {
        let item = PostPreview.Item(title: "", caption: "散歩", location: "", imageURL: URL(fileURLWithPath: "/tmp/a.jpg"))
        let photos = PostPreview.photos([item], userId: "me", displayName: nil, published: true, audience: .everyone, grouped: true,
                                        category: "", tags: [], daily: true, now: Date())
        XCTAssertEqual(photos.first?.isDaily, true)
        XCTAssertTrue(PostPreview.audienceLine(published: true, audience: .everyone, daily: true).text.contains("検索には出ません"))
    }

    /// 係の知らせは「日常に投稿しました」
    func testCenterSaysDaily() async throws {
        let model = model()
        model.append(shot(1))
        model.chooseKind(daily: true)
        scriptUpload()
        let center = PostUploadCenter()
        var notices: [PostUploadCenter.Notice] = []
        center.onNotice = { notice, _ in notices.append(notice) }
        XCTAssertTrue(center.start(model))
        for _ in 0..<400 where !center.jobs.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(notices, [.dailyPosted])
    }
}
