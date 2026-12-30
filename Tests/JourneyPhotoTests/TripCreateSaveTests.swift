import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 旅行プランを作る流れの保存（`TripCreateModel.save`・2026-11-12）。DM から作る流れは日付の段で保存するので、
/// **保存の最中にもう一度押しても二重に作らない**・選んだ場所が無ければ送らない、を縛る
@MainActor
final class TripCreateSaveTests: XCTestCase {

    /// 通信は `URLProtocol` で差し替える（`TripPlansModelTests` と同じ組み立て）
    private func environment(tokens: TokenProviding = StubTokenProvider(token: "t")) -> AppEnvironment {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let session = URLSession(configuration: config)
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
        let gallery = PublicGalleryService(
            url: URL(string: "https://site.example.test/app/data/photos.json")!,
            session: session,
            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)
        )
        let index = OfficialSpotService(
            url: URL(string: "https://site.example.test/app/data/spots.json")!,
            session: session,
            snapshot: SpotSnapshotStore(fileName: UUID().uuidString)
        )
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: tokens, session: session)
        return AppEnvironment(tokenProvider: tokens, gallery: gallery, spots: index, trips: TripPlanService(api: api))
    }

    override func setUp() async throws {
        try await super.setUp()
        StubProtocol.reset()
    }

    override func tearDown() async throws {
        StubProtocol.reset()
        AppConfig.testOverrides = nil
        try await super.tearDown()
    }

    private func place() -> TripDraft.Place {
        TripDraft.place(location: DerivedSpot.Place(label: "兼六園", slug: "kenrokuen", photos: [], broader: [],
                                                    categories: [], coords: Photo.Coords(lat: 36.56, lng: 136.66)))
    }

    func testSavesOnceAndReturnsThePlan() async {
        let env = environment()
        StubProtocol.respond(path: "/user/trips", status: 200, body: #"{"plans":[{"planId":"new","title":"旅","days":[]}]}"#)
        let model = TripCreateModel(initial: [place()])
        model.title = "旅"
        model.start = "2026-11-22"
        model.end = "2026-11-23"
        let made = await model.save(plans: TripPlansModel(), environment: env)
        XCTAssertEqual(made, "new")
        XCTAssertEqual(StubProtocol.requestCount, 1)
        XCTAssertFalse(model.saving)
    }

    /// 保存の最中（二度押し）は通信しない
    func testSecondSaveWhileSavingDoesNothing() async {
        let env = environment()
        StubProtocol.respond(path: "/user/trips", status: 200, body: #"{"plans":[{"planId":"new","title":"旅","days":[]}]}"#)
        let model = TripCreateModel(initial: [place()])
        model.saving = true
        let made = await model.save(plans: TripPlansModel(), environment: env)
        XCTAssertNil(made)
        XCTAssertEqual(StubProtocol.requestCount, 0, "保存の最中にもう一度送った")
        XCTAssertTrue(model.saving, "最中の印を下ろさない（1回目がまだ終わっていない）")
    }

    /// 1回目が通信している間の2回目も送らない（印は押した瞬間に立つ）
    func testOverlappingSavesSendOnce() async {
        let gate = Gate(holds: 1)
        let env = environment(tokens: GatedTokenProvider(token: "t", gate: gate))
        StubProtocol.respond(path: "/user/trips", status: 200, body: #"{"plans":[{"planId":"new","title":"旅","days":[]}]}"#)
        let model = TripCreateModel(initial: [place()])
        let plans = TripPlansModel()
        let first = Task { await model.save(plans: plans, environment: env) }
        await gate.untilWaiting()
        XCTAssertTrue(model.saving)
        let second = await model.save(plans: plans, environment: env)
        await gate.open()
        let made = await first.value
        XCTAssertNil(second)
        XCTAssertEqual(made, "new")
        XCTAssertEqual(StubProtocol.requestCount, 1, "二重に作っている")
    }

    /// 先に戻った別のプランを後ろで送っている間に押しても、終わるのを待って作る・送る（押しても何も起きない回を作らない）
    func testWritesWaitForAnotherPlansWrite() async {
        /// 1つ目の書き込みを止めている間に `next` を始め、離してから答えを見る
        func whileAnotherIsSending(_ next: @escaping @MainActor (TripPlansModel, AppEnvironment) async -> String?) async -> String? {
            StubProtocol.reset()
            StubProtocol.respondInOrder([(200, #"{"plans":[]}"#), (200, #"{"plans":[{"planId":"new","title":"旅","days":[]}]}"#)])
            let gate = Gate(holds: 1)
            let env = environment(tokens: GatedTokenProvider(token: "t", gate: gate))
            let plans = TripPlansModel()
            let first = Task { await plans.update("a", TripPlanService.Patch(title: "A"), environment: env) }
            await gate.untilWaiting()
            XCTAssertEqual(plans.busy, "a")
            let second = Task { await next(plans, env) }
            try? await Task.sleep(nanoseconds: 100_000_000)
            XCTAssertEqual(StubProtocol.requestCount, 0)
            await gate.open()
            let ok = await first.value
            XCTAssertTrue(ok)
            return await second.value
        }
        let model = TripCreateModel(initial: [place()])
        model.title = "旅"
        let made = await whileAnotherIsSending { plans, env in await model.save(plans: plans, environment: env) }
        XCTAssertEqual(made, "new", "新しいプランの保存を押しても、何も起きない")
        let updated = await whileAnotherIsSending { plans, env in
            await plans.update("b", TripPlanService.Patch(title: "B"), environment: env) ? "b" : nil
        }
        XCTAssertEqual(updated, "b", "別のプランの直しが送れない")
    }

    /// 選んだ場所が無ければ送らない（空のプランを作らない）
    func testNothingPickedDoesNotSend() async {
        let env = environment()
        let model = TripCreateModel(initial: [])
        let made = await model.save(plans: TripPlansModel(), environment: env)
        XCTAssertNil(made)
        XCTAssertEqual(StubProtocol.requestCount, 0)
    }

    // MARK: - 返事が届かなかった回のあとの押し直し（2026-12-30）

    private func plansJSON(title: String = "旅", at date: Date = Date()) -> String {
        """
        {"plans":[{"planId":"landed","title":"\(title)","startDate":"2026-11-22","endDate":"2026-11-23",
        "days":[{"items":[{"kind":"location","slug":"kenrokuen"}]},{"items":[]}],"createdAt":"\(ISO8601DateFormatter().string(from: date))"}]}
        """
    }

    private func modelToSave() -> TripCreateModel {
        let model = TripCreateModel(initial: [place()])
        model.title = "旅"
        model.start = "2026-11-22"
        model.end = "2026-11-23"
        return model
    }

    /// 書けたのに返事だけ届かなかったら、押し直しは作らずに、前の回のプランを返す
    func testResendAfterALostReplyFindsThePlan() async {
        let env = environment()
        let model = modelToSave(), plans = TripPlansModel()
        StubProtocol.fail(with: URLError(.timedOut))
        let first = await model.save(plans: plans, environment: env)
        XCTAssertNil(first)
        XCTAssertNotNil(model.error)
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/trips", status: 200, body: plansJSON())
        let second = await model.save(plans: plans, environment: env)
        XCTAssertEqual(second, "landed")
        XCTAssertEqual(StubProtocol.requests, ["GET /user/trips"], "同じプランを2つ作った")
    }

    /// 届いていなかった・前からある同じ中身のプランだけだったら、作り直す
    func testResendCreatesWhenNothingLanded() async {
        let env = environment()
        let model = modelToSave(), plans = TripPlansModel()
        StubProtocol.fail(with: URLError(.timedOut))
        _ = await model.save(plans: plans, environment: env)
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/trips", status: 200, body: plansJSON(at: Date(timeIntervalSinceNow: -86_400)))
        _ = await model.save(plans: plans, environment: env)
        XCTAssertEqual(StubProtocol.requests, ["GET /user/trips", "POST /user/trips"], "前からあったプランを、作れたプランと取り違えた")
    }

    /// 確かめの読みも届かなければ、作らずに失敗を出す
    func testResendDoesNotCreateWithoutChecking() async {
        let env = environment()
        let model = modelToSave(), plans = TripPlansModel()
        StubProtocol.fail(with: URLError(.timedOut))
        _ = await model.save(plans: plans, environment: env)
        StubProtocol.clearRequests()
        let made = await model.save(plans: plans, environment: env)
        XCTAssertNil(made)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(StubProtocol.requests.contains("POST /user/trips"))
    }

    /// AI の日程と「旅行プランにする」の口（送る前に一覧を読む）も同じ
    func testCreateOnceWithoutAKnownList() async throws {
        let env = environment()
        let maker = TripCreateOnce()
        let days = [TripDay(items: [.location(slug: "kenrokuen", note: nil)]), TripDay()]
        func make() async throws -> TripAISaved? {
            try await maker.create(title: "旅", days: days, startDate: "2026-11-22", endDate: "2026-11-23", trips: env.trips).made
        }
        // 1回目: 一覧は読めて、作る返事が 503
        StubProtocol.respondInOrder([(200, #"{"plans":[]}"#), (503, "")])
        do { _ = try await make(); XCTFail("失敗のはず") } catch {}
        XCTAssertEqual(StubProtocol.requests, ["GET /user/trips", "POST /user/trips"])
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/trips", status: 200, body: plansJSON())
        let made = try await make()
        XCTAssertEqual(made, TripAISaved(planId: "landed", certain: true))
        XCTAssertEqual(StubProtocol.requests, ["GET /user/trips"])
    }
}
