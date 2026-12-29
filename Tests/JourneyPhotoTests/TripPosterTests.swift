import XCTest
@testable import JourneyPhoto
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
        try await super.setUp()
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
        try await super.tearDown()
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

    private func model(readable: Set<String> = ["k0", "k1"]) -> UploadViewModel {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                            session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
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
        let plan = plan()
        let outcome = await TripPoster().post(plan, userId: "me", center: center) { model() }
        XCTAssertEqual(outcome, .started)
        XCTAssertEqual(center.heldTripIds, [plan.trip.id], "送っている旅が下書きに残る（二重に載せられる）")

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
        XCTAssertEqual(center.heldTripIds, [plan.trip.id])
        XCTAssertFalse(center.trips.done.contains(plan.id))
        let revision = center.tripDrafts.revision
        let model = try XCTUnwrap(center.takeForEditing())
        XCTAssertTrue(center.heldTripIds.isEmpty)
        XCTAssertGreaterThan(center.tripDrafts.revision, revision, "札に戻す知らせが出ない")
        XCTAssertEqual(model.items.first?.location, "御釜", "直すために開いたら、決めた場所が消えていた")
        XCTAssertEqual(model.items.first?.caption, plan.word)
    }
}
