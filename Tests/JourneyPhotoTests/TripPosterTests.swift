import XCTest
@testable import JourneyPhoto
import PhotosUI
import SwiftUI
import UIKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 見直しの画面から、投稿の画面を通らずに送る道（`TripPoster`・`TripPostCenter`・2026-12-28）
@MainActor
final class TripPosterTests: XCTestCase {

    private var session: URLSession!
    private let suite = "TripPosterTests.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("TripPosterTests-\(UUID().uuidString)", isDirectory: true)

    override func setUp() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        session = URLSession(configuration: config)
        ScriptedProtocol.reset()
        BackgroundWindow.beginTask = { _, _ in UIBackgroundTaskIdentifier(rawValue: 1) }
        BackgroundWindow.endTask = { _ in }
    }

    override func tearDown() async throws {
        ScriptedProtocol.reset()
        BackgroundWindow.beginTask = { name, expired in
            UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: expired)
        }
        BackgroundWindow.endTask = { UIApplication.shared.endBackgroundTask($0) }
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private func trip() -> LibraryTrip {
        let base = Date(timeIntervalSince1970: 1_798_250_400)
        let shots = (0..<6).map { LibraryShot(id: "k\($0)", date: base.addingTimeInterval(Double($0) * 3600), lat: 38.1361, lng: 140.4494) }
        return LibraryTrips.find(shots, home: (lat: 35.68, lng: 139.76), timeZone: TimeZone(identifier: "Asia/Tokyo")!)[0]
    }

    private let okama = UploadSpotTarget(spotId: "sp_okama", name: "御釜", coords: Photo.Coords(lat: 38.14, lng: 140.45))

    private func plan(_ ids: [String] = ["k0", "k1"]) -> TripPostPlan {
        TripPostPlan(trip: trip(), shotIds: ids, places: ["k0": TripShotPlace(okama), "k1": TripShotPlace(okama)],
                     name: "宮城の2泊3日", word: "風が強かったけど、来てよかった。", groupId: "trip-same")
    }

    private func model(readable: Set<String> = ["k0", "k1"], discovery: APIClient? = nil) -> UploadViewModel {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                            session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: discovery ?? api))
        model.locationPreference = UploadLocationPreference(defaults: defaults)
        model.recentPlaces = RecentSearchesStore.places(defaults: defaults)
        model.drafts = UploadDraftStore(defaults: defaults, directory: directory)
        model.makeDraftThumbnail = { _ in nil }
        model.readLibraryAsset = { id, _ in readable.contains(id) ? Data(id.utf8) : nil }
        model.prepareData = { data in
            ImagePreparer.Prepared(data: data, fileName: "photo.jpg", contentType: "image/jpeg", exif: nil,
                                   coords: Photo.Coords(lat: 38.14, lng: 140.45), takenOn: nil)
        }
        return model
    }

    private func center() -> PostUploadCenter {
        let center = PostUploadCenter()
        center.trips = TripPostCenter()
        center.trips.names = TripBookNames(defaults: defaults)
        center.trips.markedPrefectures = { _ in [] }
        center.tripDrafts = TripDraftShelf()
        return center
    }

    private func script(saveStatus: Int = 200) {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: """
            {"presignedUrl":"https://s3.example.test/put?sig=1","key":"uploads/me/a.jpg",
             "publicUrl":"https://cdn.example.test/uploads/me/a.jpg","photoId":"p1","contentType":"image/jpeg"}
            """),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: saveStatus, body: saved("p1", day: "2026-12-26"), once: true),
            .init(match: "/upload/save", status: saveStatus, body: saved("p2", day: "2026-12-27")),
        ]
    }

    private func saved(_ id: String, day: String) -> String {
        """
        {"success":true,"photo":{"id":"\(id)","src":"https://x/\(id).jpg","userId":"me","groupId":"trip-same",
         "date":"\(day)","location":"御釜, 宮城県"}}
        """
    }

    private func settle(_ center: PostUploadCenter, _ ready: () -> Bool) async {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if ready() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("送り終えない")
    }

    /// 「N枚を投稿」1回で、場所、ひとこと、一冊の束が付いて送られ、画面を待たせずに一冊が開き、上がり終えたら本物に替わる
    func testPostsWithPlacesWordAndBook() async throws {
        script()
        let center = center()
        var notices: [PostUploadCenter.Notice] = []
        center.onNotice = { notice, _ in notices.append(notice) }
        center.trips.readMine = { [] }
        center.trips.readSpots = { [] }
        let plan = plan()
        let outcome = await TripPoster().post(plan, userId: "me", center: center) { model() }
        XCTAssertEqual(outcome, .started)
        XCTAssertEqual(center.heldShotIds, Set(plan.shotIds), "送っている旅が下書きに残る（二重に載せられる）")

        // 見直しの画面が閉じきったら、上げ終わりを待たずに開く
        XCTAssertNil(center.trips.presented)
        center.trips.openWaiting()
        XCTAssertEqual(center.trips.presented?.id, plan.id)

        await settle(center) { center.trips.done.contains(plan.id) && center.jobs.isEmpty }
        let bodies = try ScriptedProtocol.calls.filter { $0.path == "/upload/save" }.map {
            try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap($0.body)) as? [String: Any])
        }
        XCTAssertEqual(bodies.count, 2)
        XCTAssertEqual(bodies.compactMap { $0["spotId"] as? String }, ["sp_okama", "sp_okama"])
        XCTAssertEqual(bodies.compactMap { $0["location"] as? String }, ["御釜", "御釜"])
        XCTAssertEqual(bodies.compactMap { $0["groupId"] as? String }, ["trip-same", "trip-same"], "残りの写真が別の一冊になる")
        XCTAssertEqual(bodies[0]["description"] as? String, plan.word)
        XCTAssertNotEqual(bodies[1]["description"] as? String, plan.word, "ひとことを全部の写真に写した")
        XCTAssertEqual((bodies[0]["title"] as? String) ?? "", "", "書いていない題をサーバーに書いた")
        XCTAssertFalse(ScriptedProtocol.calls.contains { $0.path.contains("reverse") }, "決まっている場所の地名を引き直した")

        let made = try XCTUnwrap(center.trips.finished[plan.id])
        XCTAssertEqual(made.book.photos.map(\.id), ["p1", "p2"])
        XCTAssertEqual(TripBook.title(of: made.book), "宮城の2泊3日")
        XCTAssertEqual(made.arrival, NewPrefecture(prefectures: ["宮城県"], total: 1))
        XCTAssertTrue(notices.isEmpty, "一冊が開いているのに、知らせも出した")
    }

    /// 画面を閉じていた人には「見る」付きの知らせ
    func testNoticeOpensTheBookWhenTheScreenWasClosed() async {
        script()
        let center = center()
        let toasts = ToastCenter()
        center.configure(toasts: toasts, currentUserId: { "me" })
        let plan = plan()
        _ = await TripPoster().post(plan, userId: "me", center: center) { model() }
        await settle(center) { toasts.current != nil }
        XCTAssertEqual(toasts.current?.actionTitle, L("見る", "View"))
        toasts.current?.action?()
        XCTAssertEqual(center.trips.presented?.id, plan.id)
        XCTAssertNil(center.trips.finished[plan.id]?.arrival, "自分の写真を読めなかったのに、県の数を言った")
        // 人が替わったら、前の人の一冊は閉じる
        center.userChanged(to: "you")
        XCTAssertNil(center.trips.presented)
        XCTAssertTrue(center.trips.finished.isEmpty)
    }

    /// 読めなかった写真があれば、送らずに知らせる（黙って減らさない）。1枚も読めなければ、選んだ写真のまま
    func testUnreadablePhotosStopBeforePosting() async {
        script()
        let center = center()
        let some = TripPoster()
        let partial = await some.post(plan(), userId: "me", center: center) { model(readable: ["k0"]) }
        XCTAssertEqual(partial, .unreadable(["k1"]))
        XCTAssertEqual(some.message, TripAlbumDraft.droppedLine(1))
        let none = TripPoster()
        let failed = await none.post(plan(), userId: "me", center: center) { model(readable: []) }
        XCTAssertEqual(failed, .failed)
        XCTAssertEqual(none.message, DevelopPhotos.unreadable)
        XCTAssertFalse(none.isWorking)
        XCTAssertTrue(center.jobs.isEmpty)
        XCTAssertTrue(ScriptedProtocol.calls.filter { $0.path == "/upload/save" }.isEmpty)
    }

    /// 送れなかった旅は、係が持っている間は下書きに出さず、手放したら戻る（札は「投稿した」にしない）
    func testFailedTripComesBackWhenLetGo() async throws {
        ScriptedProtocol.script = [.init(match: "/upload/presigned-url", status: 500, body: #"{"error":"x"}"#)]
        let center = center()
        center.onNotice = { _, _ in }
        let plan = plan()
        _ = await TripPoster().post(plan, userId: "me", center: center) { model() }
        await settle(center) { center.failedJob != nil }
        XCTAssertEqual(center.heldShotIds, Set(plan.shotIds))
        XCTAssertFalse(center.trips.done.contains(plan.id))
        let revision = center.tripDrafts.revision
        // 名前を `model` にしない: 上の閉包の `model()`（作る関数）が、Swift 6.3 ではこの変数と読まれて組めない（2026-12-31）
        let taken = try XCTUnwrap(center.takeForEditing())
        XCTAssertTrue(center.heldShotIds.isEmpty)
        XCTAssertGreaterThan(center.tripDrafts.revision, revision, "札に戻す知らせが出ない")
        XCTAssertEqual(taken.items.first?.location, "御釜", "直すために開いたら、決めた場所が消えていた")
        XCTAssertEqual(taken.items.first?.caption, plan.word)
    }

    // MARK: - 2026-12-29 の直し

    /// 読み込んでいる間に本人が替えた公開範囲を、読み終わりに戻さない（非公開にした写真が全体に公開された）
    func testVisibilityChosenWhileLoadingStays() async throws {
        let model = model()
        let gate = Locked(false)
        model.readLibraryAsset = { id, _ in
            while id == "k1", !gate.value { try? await Task.sleep(nanoseconds: 5_000_000) }
            return Data(id.utf8)
        }
        let plan = plan()
        let load = Task { await model.loadTrip(plan) }
        while model.items.isEmpty { await Task.yield() }
        XCTAssertTrue(model.published)
        model.chooseVisibility(published: false, audience: nil)
        gate.value = true
        _ = await load.value
        XCTAssertEqual(model.items.count, 2)
        XCTAssertFalse(model.published, "読み込みの終わりに、全体に公開へ戻った")
        XCTAssertEqual(model.groupId, plan.groupId)
        XCTAssertEqual(model.items.first?.caption, plan.word)
    }

    /// 地名を待っている間に「閉じる」を押したら、閉じきる前に待ちが終わっても送らない
    func testClosingWhileWaitingForPlacesPostsNothing() async {
        script()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SilentProtocol.self]
        let silent = APIClient(baseURL: URL(string: "https://silent.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                               session: URLSession(configuration: config))
        let center = center()
        let poster = TripPoster()
        var plan = plan()
        plan.places = [:]
        let made = model(discovery: silent)  // 閉包に試験のクラスを持ち込まない（Swift 6.3・2026-12-31）
        let posting = Task { await poster.post(plan, userId: "me", center: center) { made } }
        while poster.progress?.done != 2 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(poster.isWorking, "地名を待っていない")
        poster.stop()
        let outcome = await posting.value
        XCTAssertEqual(outcome, .failed)
        XCTAssertTrue(center.jobs.isEmpty, "閉じたのに送り始めた")
    }

    /// 「1枚ずつ直す」で外した写真と直したひとことが、送っている間の一冊にそのまま出る。1枚になったら一冊は開かない
    func testPlanFollowsWhatIsReallySent() async throws {
        script()
        let center = center()
        center.onNotice = { _, _ in }
        let model = model(readable: ["k0", "k1", "k2"])
        model.draftOwner = "me"
        let plan = plan(["k0", "k1", "k2"])
        _ = await model.loadTrip(plan)
        model.remove(model.items[1].id)
        model.items[0].caption = "直した文"
        XCTAssertTrue(center.start(model))
        let sent = try XCTUnwrap(model.tripPlan)
        XCTAssertEqual(sent.id, plan.id)
        XCTAssertEqual(sent.shotIds, ["k0", "k2"])
        XCTAssertEqual(sent.word, "直した文")
        XCTAssertEqual(center.heldShotIds, ["k0", "k2"])
        center.trips.openWaiting()
        XCTAssertEqual(center.trips.presented?.shotIds, ["k0", "k2"], "外した写真が、送っている画面に並んだ")
        await settle(center) { center.jobs.isEmpty }

        let one = self.model()
        one.draftOwner = "me"
        _ = await one.loadTrip(self.plan())
        one.remove(one.items[1].id)
        one.settleTripPlan()
        XCTAssertEqual(one.tripPlan?.opensBook, false)
        one.items[0].libraryId = "elsewhere"
        one.settleTripPlan()
        XCTAssertNil(one.tripPlan, "旅の写真が無いのに、旅の投稿のまま")
        XCTAssertNil(one.groupId, "旅でない写真が、旅の一冊に入る")
        XCTAssertFalse(one.fromTripImport)

        // 旅でない写真だけになっても、写真ごとの撮影地を先頭の撮影地で上書きしない
        let two = self.model()
        _ = await two.loadTrip(self.plan())
        two.items[0].libraryId = "x"
        two.items[1].libraryId = "y"
        two.settleTripPlan()
        XCTAssertFalse(two.sharesFields)
    }

    /// 読めなかった写真を下書きから読み直しても、家の近くの写真に位置を付けず、見直しで決めた撮影地とひとことを忘れない
    func testUnreadablePhotosKeepTheirPlacesThroughADraft() async throws {
        let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(UUID().uuidString))
        let model = model(readable: ["k0"])
        model.drafts = store
        model.draftOwner = "me"
        model.keepableLibraryIds = { $0 }
        var plan = plan(["k0", "k1", "k2"])
        plan.places = ["k0": TripShotPlace(okama), "k2": TripShotPlace(okama)]
        plan.withoutLocation = ["k1"]
        _ = await model.loadTrip(plan)
        XCTAssertEqual(model.unreadableLibraryIds, ["k1", "k2"])
        XCTAssertTrue(model.saveDraft())

        let next = self.model(readable: ["k0", "k1", "k2"])
        next.drafts = store
        next.draftOwner = "me"
        next.useLocationOwner("me")
        let restored = await next.restoreDraft(from: .entry(try XCTUnwrap(store.entryId)))
        XCTAssertTrue(restored)
        let deadline = Date().addingTimeInterval(5)
        while next.items.count < 3, Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        await next.waitForPlaceNames(seconds: 1)
        let home = try XCTUnwrap(next.items.first { $0.libraryId == "k1" })
        XCTAssertNil(home.prepared.coords, "家の位置が付いた")
        XCTAssertEqual(home.location, "")
        XCTAssertEqual(next.items.first { $0.libraryId == "k2" }?.pickedSpot, okama)
        XCTAssertEqual(next.tripPlan?.word, plan.word)

        // 2枚目にも説明を書いた下書きでも、旅のひとことのまま
        next.items[1].caption = "二枚目"
        next.settleTripPlan()
        XCTAssertEqual(next.tripPlan?.word, plan.word)
    }

    /// 「もう一度」で読み直しても、替えた公開範囲のまま
    func testReadingAgainKeepsTheVisibility() async throws {
        let model = model(readable: ["k0"])
        _ = await model.loadTrip(plan())
        model.chooseVisibility(published: false, audience: nil)
        model.remove(model.items[0].id)
        model.readLibraryAsset = { id, _ in Data(id.utf8) }
        _ = await model.loadTrip(try XCTUnwrap(model.unreadDraft))
        XCTAssertEqual(model.items.count, 1)
        XCTAssertFalse(model.published, "全体に公開へ戻った")
    }

    /// 旅のひとことを書かずに写真ごとの説明を書いた投稿では、先頭の説明を旅のひとことにしない
    func testCaptionsOnEveryPhotoAreNotTheTripWord() async {
        let model = model()
        var plan = plan()
        plan.word = ""
        _ = await model.loadTrip(plan)
        for index in model.items.indices { model.items[index].caption = "説明\(index)" }
        model.settleTripPlan()
        XCTAssertEqual(model.tripPlan?.word, "")
    }

    /// 途中で止まって「もう一度」で送り終えた回も、一冊と新しい県の1行は両方の回の写真で決める。
    /// 上がった分は、ホームが読み直す前に旅の下書きの材料へ入る
    func testRetryKeepsWhatWentUpBefore() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: """
            {"presignedUrl":"https://s3.example.test/put?sig=1","key":"uploads/me/a.jpg",
             "publicUrl":"https://cdn.example.test/uploads/me/a.jpg","photoId":"p1","contentType":"image/jpeg"}
            """),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved("p1", day: "2026-12-26"), once: true),
            .init(match: "/upload/save", status: 400, body: #"{"error":"x"}"#, once: true),
            .init(match: "/upload/save", status: 200, body: saved("p2", day: "2026-12-27")),
        ]
        let center = center()
        center.onNotice = { _, _ in }
        let first = try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"p1","src":"https://x/p1.jpg","userId":"me","groupId":"trip-same","date":"2026-12-26","location":"御釜, 宮城県"}"#.utf8))
        center.trips.readMine = { [first] }
        center.trips.readSpots = { [] }
        center.tripDrafts.note(photos: [], owner: "me")
        let plan = plan()
        _ = await TripPoster().post(plan, userId: "me", center: center) { model() }
        await settle(center) { center.failedJob != nil }
        XCTAssertEqual(center.tripDrafts.added.map(\.id), ["p1"], "一部だけ上がった写真が、旅の下書きに残る")
        center.retry()
        await settle(center) { center.trips.done.contains(plan.id) && center.jobs.isEmpty }
        XCTAssertEqual(ScriptedProtocol.calls.filter { $0.path == "/upload/save" }.count, 3)
        let made = try XCTUnwrap(center.trips.finished[plan.id])
        XCTAssertEqual(made.book.photos.map(\.id), ["p1", "p2"])
        XCTAssertEqual(made.arrival, NewPrefecture(prefectures: ["宮城県"], total: 1), "先に上がった写真を、前からある写真と数えた")
        XCTAssertEqual(center.tripDrafts.added.map(\.id), ["p1", "p2"])
    }

    /// 観光スポットの索引が読めなかった回は、県のことを言わない
    func testNoPrefectureLineWithoutTheIndex() async throws {
        script()
        let center = center()
        center.onNotice = { _, _ in }
        center.trips.readMine = { [] }
        let plan = plan()
        _ = await TripPoster().post(plan, userId: "me", center: center) { model() }
        await settle(center) { center.trips.done.contains(plan.id) }
        XCTAssertNil(try XCTUnwrap(center.trips.finished[plan.id]).arrival)
    }

    /// 下書きに残した旅の投稿は、開き直してもどの旅のどの写真かを覚えている。残っている間は、旅の下書きに並べない
    func testDraftRemembersTheTrip() async throws {
        let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(UUID().uuidString))
        let model = model()
        model.drafts = store
        model.draftOwner = "me"
        let plan = plan()
        _ = await model.loadTrip(plan)
        model.items[1].caption = "二枚目"
        XCTAssertTrue(store.tripShotIds(for: "me").isEmpty)
        XCTAssertTrue(model.saveDraft())
        XCTAssertEqual(store.tripShotIds(for: "me"), ["k0", "k1"])
        XCTAssertTrue(store.tripShotIds(for: "you").isEmpty)

        let shelf = TripDraftShelf()
        XCTAssertEqual(shelf.heldShotIds(for: "me", drafts: store), ["k0", "k1"])

        let next = self.model()
        next.drafts = store
        next.draftOwner = "me"
        let restored = await next.restoreDraft(from: .entry(try XCTUnwrap(store.entryId)))
        XCTAssertTrue(restored)
        let back = try XCTUnwrap(next.tripPlan, "開き直したら、旅の投稿でなくなった")
        XCTAssertEqual(back.trip.id, plan.trip.id)
        XCTAssertEqual(back.trip.end, plan.trip.end)
        XCTAssertEqual(back.name, plan.name)
        XCTAssertEqual(back.groupId, plan.groupId)
        XCTAssertEqual(back.shotIds, ["k0", "k1"])
        next.settleTripPlan()
        XCTAssertEqual(next.tripPlan?.shotIds, ["k0", "k1"])
        store.clear(for: "me")
        XCTAssertTrue(shelf.heldShotIds(for: "me", drafts: store).isEmpty, "下書きを消しても、旅が戻らない")
    }

    /// 旅の写真の入った下書きを残した、消したら、ホームの札に知らせる（知らせないと、同じ旅がもう一度載せられた）
    func testDraftsTellTheHomeCard() async throws {
        let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(UUID().uuidString))
        let model = model()
        model.drafts = store
        model.draftOwner = "me"
        _ = await model.loadTrip(plan())
        var seen = TripDraftShelf.shared.revision
        func told() async -> Bool {
            for _ in 0..<50 { await Task.yield() }
            defer { seen = TripDraftShelf.shared.revision }
            return TripDraftShelf.shared.revision > seen
        }
        XCTAssertTrue(model.saveDraft())
        let saved = await told()
        XCTAssertTrue(saved, "下書きに残した旅が、札に残る")
        let key = try XCTUnwrap(store.draft(for: "me")?.items.first?.key)
        store.setInFlight(true, key: key, for: "me")
        let marked = await told()
        XCTAssertFalse(marked, "写真が変わっていないのに、ホームを描き直した")
        store.clear(for: "me")
        let cleared = await told()
        XCTAssertTrue(cleared, "下書きを消しても、札が戻らない")
    }

    /// もう投稿の途中か下書きにある写真は、見直しから送らない
    func testHeldPhotosAreTakenOut() {
        let poster = TripPoster()
        XCTAssertTrue(poster.alreadyHeld(plan(), held: ["x"]).isEmpty)
        XCTAssertNil(poster.message)
        XCTAssertEqual(poster.alreadyHeld(plan(), held: ["k1", "x"]), ["k1"])
        XCTAssertEqual(poster.message, TripAlbumDraft.heldLine(1))
    }

    /// 家の近くの写真は、町の名前も位置も付けずに載せる
    func testPhotosNearHomeGoWithoutLocation() async {
        let model = model()
        model.useLocationOwner("me")
        var plan = plan()
        plan.places = ["k0": TripShotPlace(okama)]
        plan.withoutLocation = ["k1"]
        _ = await model.loadTrip(plan)
        XCTAssertNotNil(model.items[0].prepared.coords)
        XCTAssertNil(model.items[1].prepared.coords)
        await model.waitForPlaceNames(seconds: 1)
        XCTAssertEqual(model.items[1].location, "")
        XCTAssertNil(model.items[1].coordsToSend(spots: []))
    }

    /// 「追加」（OS の写真選び）から入れ直した家の近くの写真にも、位置を付けない。開き直した下書きでも、見直しで選ばなかった写真でも同じ。
    /// もう並んでいる写真を選び直しても、2枚にならない
    func testAddingFromThePickerKeepsTheTripRules() async throws {
        let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(UUID().uuidString))
        func open() -> UploadViewModel {
            let model = self.model(readable: ["k0", "k1", "k2"])
            model.drafts = store
            model.draftOwner = "me"
            model.useLocationOwner("me")
            model.loadPickedData = { Data(($0.itemIdentifier ?? "").utf8) }
            return model
        }
        func count(_ model: UploadViewModel, _ wanted: Int) async {
            let deadline = Date().addingTimeInterval(5)
            while model.items.count < wanted || model.isLoadingPicked, Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        }
        func pick(_ ids: [String], in model: UploadViewModel) {
            let kept = model.pickerItems.filter { ids.contains($0.itemIdentifier ?? "") }
            let have = Set(kept.compactMap(\.itemIdentifier))
            model.pickerItems = kept + ids.filter { !have.contains($0) }.map { PhotosPickerItem(itemIdentifier: $0) }
        }
        var trip = self.trip()
        trip.nearHomeIds = ["k1", "k2"]
        var plan = TripPostPlan(trip: trip, shotIds: ["k0", "k1"], groupId: "trip-same")
        plan.withoutLocation = ["k1"]
        let model = open()
        _ = await model.loadTrip(plan)
        // k1 を外して選び直す。k2 は見直しで選ばなかった、家の近くの写真
        model.remove(try XCTUnwrap(model.items.first { $0.libraryId == "k1" }).id)
        XCTAssertTrue(model.saveDraft())
        pick(["k0", "k1", "k2"], in: model)
        await count(model, 3)
        await model.waitForPlaceNames(seconds: 1)
        XCTAssertEqual(model.items.compactMap(\.libraryId), ["k0", "k1", "k2"])
        XCTAssertNotNil(model.items[0].prepared.coords)
        for item in model.items.dropFirst() {
            XCTAssertNil(item.prepared.coords, "\(item.libraryId ?? "") に家の位置が付いた")
            XCTAssertNil(item.coordsToSend(spots: []))
        }

        // 下書きには k0 だけ。開き直しても、選び直した k1 に位置を付けない。k0 は並んでいるので読まない
        let next = open()
        let restored = await next.restoreDraft(from: .entry(try XCTUnwrap(store.entryId)))
        XCTAssertTrue(restored)
        next.items[0].title = "書いた題"
        pick(["k0", "k1"], in: next)
        await count(next, 2)
        XCTAssertEqual(next.items.compactMap(\.libraryId), ["k0", "k1"], "同じ写真が2枚並んだ")
        XCTAssertEqual(next.items[0].title, "書いた題")
        XCTAssertNil(next.items[1].prepared.coords, "開き直した下書きで、家の位置が付いた")
        // 選択から外せば、戻した写真も外れる
        pick(["k1"], in: next)
        let deadline = Date().addingTimeInterval(5)
        while next.items.count > 1, Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(next.items.compactMap(\.libraryId), ["k1"])
    }

    /// 途中まで上がった旅の続きだと、送り直しても、控えから開き直しても分かる（ひとことが消えない、束が割れない）
    func testContinuingSurvivesRetryAndReopening() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: """
            {"presignedUrl":"https://s3.example.test/put?sig=1","key":"uploads/me/a.jpg",
             "publicUrl":"https://cdn.example.test/uploads/me/a.jpg","photoId":"p1","contentType":"image/jpeg"}
            """, once: true),
            .init(match: "/upload/presigned-url", status: 500, body: #"{"error":"x"}"#),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved("p1", day: "2026-12-26")),
        ]
        let center = center()
        center.onNotice = { _, _ in }
        let model = model()
        model.draftOwner = "me"
        let plan = plan()
        _ = await model.loadTrip(plan)
        XCTAssertTrue(center.start(model))
        await settle(center) { center.failedJob != nil }
        XCTAssertEqual(model.items.compactMap(\.libraryId), ["k1"])
        XCTAssertEqual(model.drafts?.journals(for: "me").first?.draft.trip?.hasPosted, true, "ここでアプリが終わると、続きだと分からない")
        let failures = center.failures
        center.retry()
        await settle(center) { center.failures > failures }
        XCTAssertTrue(model.savedPhotos.isEmpty, "1枚も上がらなかった送り直しを試していない")

        // 控えから開き直した
        let store = try XCTUnwrap(model.drafts)
        let journal = try XCTUnwrap(store.journals(for: "me").first)
        let next = self.model()
        next.draftOwner = "me"
        let restored = await next.restoreDraft(from: .send(journal.id))
        XCTAssertTrue(restored)
        next.settleTripPlan()
        XCTAssertEqual(next.tripPlan?.word, plan.word, "開き直して送ったら、旅のひとことが消えた")
        XCTAssertEqual(next.groupId, plan.groupId)

        // 投稿の画面で、残りを旅でない写真に替えた
        let taken = try XCTUnwrap(center.takeForEditing())
        taken.items[0].libraryId = "elsewhere"
        taken.settleTripPlan()
        XCTAssertEqual(taken.groupId, plan.groupId, "先に上がった写真と、別の投稿に割れた")
        XCTAssertEqual(taken.tripPlan?.word, plan.word)
    }

    /// 残りの1枚だけを送った回も、前に載せた分と合わせて一冊ができていれば「見る」を付ける（2026-12-30）。はじめての1枚なら付けない
    func testLastPhotoOfATripStillOffersTheBook() async throws {
        for earlier in [true, false] {
            script()
            let center = center()
            var notices: [PostUploadCenter.Notice] = []
            center.onNotice = { notice, _ in notices.append(notice) }
            let before = try JSONDecoder.api.decode(Photo.self, from: Data(#"""
            {"id":"p0","src":"https://x/p0.jpg","userId":"me","groupId":"trip-same","date":"2026-12-26","location":"御釜, 宮城県"}
            """#.utf8))
            center.trips.readMine = { earlier ? [before] : [] }
            center.trips.readSpots = { [] }
            _ = await TripPoster().post(plan(["k1"]), userId: "me", center: center) { model() }
            await settle(center) { center.jobs.isEmpty && !notices.isEmpty }
            XCTAssertEqual(notices.contains(.tripPosted), earlier, "前に載せた写真: \(earlier)")
            ScriptedProtocol.reset()
        }
    }

    /// 前の版の下書きと控え（続きの印が無い）も読める。1枚も上がっていない旅には印を書かない
    func testDraftsWithoutTheContinuingMarkStillRead() throws {
        typealias Trip = UploadDraftStore.Draft.Trip
        var plan = plan()
        let before = try JSONEncoder().encode(Trip(plan, holding: plan.shotIds))
        XCTAssertFalse(String(decoding: before, as: UTF8.self).contains("hasPosted"))
        XCTAssertFalse(try JSONDecoder().decode(Trip.self, from: before).plan(published: true, audience: .everyone, groupId: nil).hasPosted)
        plan.hasPosted = true
        let after = try JSONEncoder().encode(Trip(plan, holding: plan.shotIds))
        XCTAssertTrue(try JSONDecoder().decode(Trip.self, from: after).plan(published: true, audience: .everyone, groupId: nil).hasPosted)
    }

    /// 編集した写真は、送っている間の一冊にも編集後の絵で出す。送り終えたら放す
    func testEditedPhotosAreShownEditedWhileSending() async throws {
        script()
        let center = center()
        center.onNotice = { _, _ in }
        center.trips.readMine = { [] }
        center.trips.readSpots = { [] }
        let model = model()
        model.draftOwner = "me"
        model.renderStripPreview = { _, _ in UIImage() }
        model.exportEdited = { _, _, base in base }
        let plan = plan()
        _ = await model.loadTrip(plan)
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(exposure: 0.4))
        await model.waitForStripRenders()
        XCTAssertTrue(center.start(model))
        let edited = try XCTUnwrap(center.trips.edited[plan.id], "編集前の絵が出る")
        XCTAssertEqual(Array(edited.keys), ["k0"], "編集していない写真の絵まで抱えた")
        XCTAssertNotNil(edited["k0"]?.image)
        await settle(center) { center.trips.done.contains(plan.id) && center.jobs.isEmpty }
        XCTAssertNotNil(center.trips.finished[plan.id])
        XCTAssertTrue(center.trips.edited.isEmpty, "送り終えても絵を抱えている")
    }

    /// 「完了」のすぐあとに投稿した: 描き終えるまで編集前の絵は出さず、描けたら入れる。直すために引き取られたら放す
    func testEditedPhotoArrivesAfterStarting() async throws {
        ScriptedProtocol.script = [.init(match: "/upload/presigned-url", status: 500, body: #"{"error":"x"}"#)]
        let center = center()
        center.onNotice = { _, _ in }
        let model = model()
        model.draftOwner = "me"
        let gate = DispatchSemaphore(value: 0)
        model.renderStripPreview = { _, _ in gate.wait(); return UIImage() }
        model.exportEdited = { _, _, base in base }
        let plan = plan()
        _ = await model.loadTrip(plan)
        model.applyEdit(model.items[1].id, recipe: PhotoRecipe(exposure: 0.4))
        XCTAssertTrue(center.start(model))
        let waiting = try XCTUnwrap(center.trips.edited[plan.id]?["k1"], "描き終えるまで、編集前の絵が出る")
        XCTAssertNil(waiting.image)
        gate.signal()
        await settle(center) { center.failedJob != nil && center.trips.edited[plan.id]?["k1"]?.image != nil }
        XCTAssertNotNil(center.takeForEditing())
        XCTAssertTrue(center.trips.edited.isEmpty)
        center.trips.editedArrived(["k1": .init(image: Image(uiImage: UIImage()), ratio: 1)], for: plan)
        XCTAssertTrue(center.trips.edited.isEmpty, "放したあとに届いた絵を抱えた")
    }

    /// 一冊にならなかった投稿は、画面が出ている間だけ持つ（見ている最中に編集前の絵へ戻さない）。縦横比も編集後の値で並べる
    func testEditedPhotosStayWhileTheScreenIsOpen() async {
        let trips = TripPostCenter()
        trips.names = TripBookNames(defaults: defaults)
        trips.markedPrefectures = { _ in [] }
        trips.readMine = { [] }
        let plan = plan()
        let shot = TripPostCenter.EditedShot(image: Image(uiImage: UIImage()), ratio: 1)
        trips.started(plan, ownerId: "me", edited: ["k0": shot])
        trips.openWaiting()
        trips.presented = plan
        let made = await trips.finish(plan, ownerId: "me")
        XCTAssertFalse(made)
        XCTAssertNotNil(trips.edited[plan.id]?["k0"], "見ている最中に、編集前の絵へ戻った")
        trips.presented = nil
        XCTAssertTrue(trips.edited.isEmpty)
        // 人が替わったら、前の人の絵を持たない
        trips.started(plan, ownerId: "me", edited: ["k0": shot])
        trips.userChanged(to: "you")
        XCTAssertTrue(trips.edited.isEmpty)

        XCTAssertEqual(TripPostedView.ratios(["k0": 1.5, "k1": 0.75], edited: ["k0": shot, "k1": .init(image: nil, ratio: nil)]),
                       ["k0": 1, "k1": 0.75])
        XCTAssertEqual(TripPostCenter.EditedShot.ratio(of: CGSize(width: 360, height: 240)), 1.5)
        XCTAssertNil(TripPostCenter.EditedShot.ratio(of: .zero))
    }

    /// シートの中の知らせで「見る」を押したら、シートを閉じてから開く（そのまま入れると、押しても何も起きない）
    func testSeeWaitsForTheSheetToClose() {
        let trips = TripPostCenter()
        let plan = plan()
        trips.isFree = { false }
        trips.open(plan)
        XCTAssertNil(trips.presented)
        XCTAssertEqual(trips.openRequests, 1)
        XCTAssertEqual(trips.takeRequested()?.id, plan.id)
        XCTAssertNil(trips.takeRequested())
        trips.isFree = { true }
        trips.open(plan)
        XCTAssertEqual(trips.presented?.id, plan.id)
    }
}

/// 答えを返さない通信（地名を待っている間を作る）
private final class SilentProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}
