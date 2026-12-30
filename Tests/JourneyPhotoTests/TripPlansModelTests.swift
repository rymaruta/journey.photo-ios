import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 旅行プランの一覧の状態（キャンバス 17）。
///
/// **「まだ」「聞けなかった」「0件」を混ぜない**・**書き込みの応答をそのまま映す**・
/// **連打で二重に作らない**（Web の `useTripPlans` と同じ約束）。
@MainActor
final class TripPlansModelTests: XCTestCase {

    /// 通信は `URLProtocol` で差し替える（`PhotoMapViewModelTests` と同じ組み立て）。
    /// 写真の一覧と索引も差し替えておく——既定のままだと本物のサイトを見にいく
    private func environment(tokens: TokenProviding = StubTokenProvider(token: "t"),
                             gates: PathGates? = nil) -> AppEnvironment {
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
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: tokens, session: session,
                            beforeRequest: gates.map { gates in { @Sendable (request: URLRequest) async in await gates.wait(for: request) } })
        return AppEnvironment(tokenProvider: tokens, gallery: gallery, spots: index,
                              trips: TripPlanService(api: api))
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

    /// 取れなかったら「失敗」。**0件とは言わない**。赤い行も重ねない（再試行の1行が出る）
    func testFailedLoadIsNotEmpty() async {
        StubProtocol.respond(status: 500, body: "")
        let model = TripPlansModel()
        await model.load(environment: environment())
        XCTAssertEqual(model.status, .failed)
        XCTAssertTrue(model.plans.isEmpty)
        XCTAssertNil(model.errorMessage, "「読み込めませんでした」の1行と赤い行が重なる")
    }

    /// **人が替わったら前の人のプランを残さない**（画面は残り、中身だけログイン画面に替わる）
    func testForgetDropsThePreviousUsersPlans() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await model.load(environment: env)
        model.forget()
        XCTAssertTrue(model.plans.isEmpty, "前の人のプランが残っている")
        XCTAssertEqual(model.status, .loading)
        // 次の人の読み込みは通る
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p2","title":"夏","days":[]}]}"#)
        await model.load(environment: env)
        XCTAssertEqual(model.plans.map(\.planId), ["p2"])
    }

    /// 持ち主を決める。人が替わった（この画面の中でログインした）ときだけ、前の一覧と失敗を捨てて読み直せる形に戻す
    func testUseForgetsOnlyWhenThePersonChanges() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 401, body: "")
        await model.load(environment: env)
        XCTAssertEqual(model.status, .failed, "試験の前提")
        XCTAssertTrue(model.use(owner: "u1"))
        XCTAssertEqual(model.status, .loading, "ログインしたのに、前の失敗が残っている")
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await model.load(environment: env)
        XCTAssertFalse(model.use(owner: "u1"))
        XCTAssertEqual(model.plans.map(\.planId), ["p1"], "同じ人なのに一覧を捨てた")
        XCTAssertTrue(model.use(owner: nil))
        XCTAssertTrue(model.plans.isEmpty)
    }

    /// 旅行プランを作る前のログイン: ログインしていない人には登録の側を先に出す。ログイン中と確かめの間はそのまま作る画面へ
    func testCreatingAsksToSignInFirst() {
        XCTAssertEqual(TripSignInGate.request(userId: nil, isResolving: false)?.entry, .signUp)
        XCTAssertEqual(TripSignInGate.request(userId: nil, isResolving: false)?.reason, SignUpBenefit.tripPlan.signUpReason)
        XCTAssertNil(TripSignInGate.request(userId: "u1", isResolving: false))
        XCTAssertNil(TripSignInGate.request(userId: nil, isResolving: true))
    }

    /// 🔴 **人が替わった後に返った前の人の書き込みは、次の人の画面に何も書かない**
    /// （前の人のプランが「読み込み済み」で出続け、次の人の読み込みも捨てられていた）
    func testWriteAnsweredAfterForgetIsDropped() async {
        // 前の人の書き込み（/user/trips/p1）の返事を止めておく（遅い口）
        let gate = Gate()
        let env = environment(gates: PathGates(["/user/trips/p1": gate]))
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await model.load(environment: env)
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/trips/p1", status: 200,
                             body: #"{"plans":[{"planId":"p1","title":"前の人","days":[]}]}"#)
        StubProtocol.respond(path: "/user/trips", status: 200,
                             body: #"{"plans":[{"planId":"p2","title":"次の人","days":[]}]}"#)
        var patch = TripPlanService.Patch()
        patch.title = "前の人"
        let writing = Task { await model.update("p1", patch, environment: env) }
        await gate.untilWaiting()
        model.forget()                                   // 待っている間に人が替わった
        await model.load(environment: env)               // 次の人の読み込み
        await gate.open()
        _ = await writing.value
        XCTAssertEqual(model.plans.map(\.planId), ["p2"], "前の人の書き込みの答えが次の人の画面に入った")
        XCTAssertNil(model.busy)
    }

    /// 取れていた一覧は、取り直しに失敗しても消さない（引き下げ更新で消さない）
    func testRefreshFailureKeepsTheList() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await model.load(environment: env)
        StubProtocol.respond(status: 500, body: "")
        await model.load(environment: env)
        XCTAssertEqual(model.status, .loaded)
        XCTAssertEqual(model.plans.map(\.planId), ["p1"])
        XCTAssertNotNil(model.errorMessage, "取り直せなかったことを黙っている")
    }

    /// 会話の「＋」: 0件と読めたあとに、別の画面（観光スポットの頁）で作って戻った。札を開き直すと出る。
    /// そのあと読めない回があっても、一覧は消さない
    func testTrayReadsPlansMadeElsewhere() async {
        let env = environment()
        let model = TripPlansModel()
        let tray = DMAttachModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[]}"#)
        await tray.load(.plan, me: "me", wishKeys: [], plans: model, environment: env)
        XCTAssertEqual(DMAttachModel.plans(status: model.status, plans: model.plans, me: "me"), .loaded([]))
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await tray.load(.plan, me: "me", wishKeys: [], plans: model, environment: env)
        XCTAssertEqual(model.plans.map(\.planId), ["p1"], "作って戻っても「まだありません」のまま")
        StubProtocol.respond(status: 500, body: "")
        await tray.load(.plan, me: "me", wishKeys: [], plans: model, environment: env)
        XCTAssertEqual(DMAttachModel.plans(status: model.status, plans: model.plans, me: "me").items?.map(\.planId), ["p1"])
    }

    /// 作ったら**増えた1件**を返す（作った直後にそのプランを開く）。一覧は応答そのもの
    func testCreateReturnsTheNewPlan() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"old","title":"前","days":[]}]}"#)
        await model.load(environment: env)
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"new","title":"冬","days":[]},{"planId":"old","title":"前","days":[]}]}"#)
        let made = await model.create(title: "冬", environment: env)
        XCTAssertEqual(made?.planId, "new")
        XCTAssertEqual(model.plans.map(\.planId), ["new", "old"])
        XCTAssertNil(model.busy)
    }

    /// 🔴 **最初の読み込みに失敗していても、既にある別のプランを開かない。**
    /// 手元が空だと全部が「増えた」に入るので、題と作った時刻で選ぶ
    func testCreateAfterFailedLoadPicksTheNewPlan() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 500, body: "{}")
        await model.load(environment: env)
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"old","title":"前","days":[],"createdAt":"2026-09-01T00:00:00Z"},{"planId":"old2","title":"冬","days":[],"createdAt":"2026-09-02T00:00:00Z"},{"planId":"new","title":"冬","days":[],"createdAt":"2026-09-27T00:00:00Z"}]}"#)
        let made = await model.create(title: "冬", environment: env)
        XCTAssertEqual(made?.planId, "new")
    }

    /// 🔴 **日程・日付は作る1回（POST）で送る。** 以前は作ってから PUT で送っていたので、
    /// 2回目で落ちると空のプランが残った（行きたい場所から作る下書き）
    func testCreateSendsDaysAndDatesInOneRequest() async throws {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"new","title":"冬","days":[]}]}"#)
        let days = [TripDay(items: [.spot(spotId: "sp_a", note: nil)])]
        let made = await model.create(title: "冬", days: days, startDate: "2026-12-01", endDate: "2026-12-02",
                                      environment: env)
        XCTAssertEqual(made?.planId, "new")
        XCTAssertEqual(StubProtocol.requests, ["POST /user/trips"])
        let body = try XCTUnwrap(StubProtocol.lastBody)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["title"] as? String, "冬")
        XCTAssertEqual(json["startDate"] as? String, "2026-12-01")
        XCTAssertEqual(json["endDate"] as? String, "2026-12-02")
        let sentDays = try XCTUnwrap(json["days"] as? [[String: Any]])
        XCTAssertEqual(sentDays.count, 1)
        XCTAssertEqual((sentDays[0]["items"] as? [Any])?.count, 1)
    }

    /// 題だけで作るときは、日程・日付の鍵を送らない（一覧の「新しく作る」）
    func testCreateWithTitleOnlySendsNoDays() async throws {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"new","title":"冬","days":[]}]}"#)
        _ = await model.create(title: "冬", environment: env)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(StubProtocol.lastBody)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["title"])
    }

    /// **連打で二重に作らない。** 書き込み中の2回目は通信しない
    func testSecondWriteWhileBusyDoesNothing() async {
        // 1回目だけトークンの手前で止める（2回目が通信しに来たら止めずに通す）
        let gate = Gate(holds: 1)
        let env = environment(tokens: GatedTokenProvider(token: "t", gate: gate))
        let model = TripPlansModel()
        StubProtocol.respond(path: "/user/trips", status: 200,
                             body: #"{"plans":[{"planId":"new","title":"冬","days":[]}]}"#)
        let first = Task { await model.create(title: "冬", environment: env) }
        // 1回目が飛んでから押す
        await gate.untilWaiting()
        let second = await model.create(title: "冬", environment: env)
        await gate.open()
        _ = await first.value
        XCTAssertNil(second)
        XCTAssertEqual(StubProtocol.requestCount, 1, "二重に作っている")
    }

    /// 断られたら**サーバーの言い分**を出し、一覧は書き換えない
    func testRefusalKeepsListAndShowsServerMessage() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await model.load(environment: env)
        StubProtocol.respond(status: 403, body: #"{"error":"旅行プランは50個までです"}"#)
        let made = await model.create(title: "51件目", environment: env)
        XCTAssertNil(made)
        XCTAssertEqual(model.plans.map(\.planId), ["p1"])
        XCTAssertEqual(model.errorMessage, "旅行プランは50個までです")
    }

    /// **取り直しが成功したら、前の失敗の文は消える**（残ると一覧にも詳細にも出続ける）
    func testSuccessfulReloadClearsTheError() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await model.load(environment: env)
        StubProtocol.respond(status: 500, body: "")
        await model.load(environment: env)
        XCTAssertNotNil(model.errorMessage, "前提: 失敗の文が出ている")
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await model.load(environment: env)
        XCTAssertNil(model.errorMessage, "成功したのに赤い行が残っている")
    }

    /// **打ち切りは失敗にしない**（画面を離れて `.task` が打ち切られただけ）。
    ///
    /// 打ち切るのは**トークンを待っている間**。通信の途中で打ち切ると、Linux の
    /// FoundationNetworking が遅れて届く後始末でプロセスごと落ちる（実測）ので、
    /// 通信に入る前の await で打ち切る——画面で起きるのと同じ「待っている間の打ち切り」
    func testCancelledLoadIsNotAFailure() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 200, body: #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#)
        await model.load(environment: env)
        let slow = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                  gallery: env.gallery, spots: env.spots,
                                  trips: TripPlanService(api: APIClient(
                                      baseURL: URL(string: "https://api.example.test")!,
                                      tokenProvider: SlowTokenProvider())))
        let task = Task { await model.load(environment: slow) }
        try? await Task.sleep(nanoseconds: 50_000_000)
        task.cancel()
        await task.value
        XCTAssertNil(model.errorMessage, "打ち切りを失敗の文にしている")
        XCTAssertEqual(model.status, .loaded)
        XCTAssertEqual(model.plans.map(\.planId), ["p1"])
    }

    /// 🔴 **作る前に始めた読み込みが後から返っても、作ったプランを消さない**
    /// （バグ探し 2026-09-27 L-6）。読み込みはトークン待ちで遅らせ、その間に作る
    func testLoadStartedBeforeCreateDoesNotDropTheNewPlan() async {
        let env = environment()
        let model = TripPlansModel()
        // 1本目に届くのは「作る」（作った後の一覧）、2本目が遅れた読み込み（作る前の姿）
        StubProtocol.respondInOrder([
            (200, #"{"plans":[{"planId":"new","title":"夏","days":[]},{"planId":"p1","title":"冬","days":[]}]}"#),
            (200, #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#),
        ])
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let slow = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                  gallery: env.gallery, spots: env.spots,
                                  trips: TripPlanService(api: APIClient(
                                      baseURL: URL(string: "https://api.example.test")!,
                                      tokenProvider: DelayedTokenProvider(),
                                      session: URLSession(configuration: config))))
        let loading = Task { await model.load(environment: slow) }
        try? await Task.sleep(nanoseconds: 50_000_000)
        let created = await model.create(title: "夏", environment: env)
        XCTAssertEqual(created?.planId, "new", "前提: 作れていない")
        await loading.value
        XCTAssertEqual(model.plans.map(\.planId), ["new", "p1"], "作る前の読み込みの答えで、作ったプランを消している")
        XCTAssertEqual(model.status, .loaded)
    }

    /// **読み込み同士では捨て合わない**（6a9efb6 のレビュー）。先に始めた読み込みの成功を、
    /// 後から始めて先に失敗した読み込みのせいで捨てていた
    func testOverlappingLoadsDoNotDiscardEachOther() async {
        let env = environment()
        let model = TripPlansModel()
        // 1本目に届くのは後から始めた読み込み（失敗）、2本目が遅らせた読み込み（成功）
        StubProtocol.respondInOrder([
            (500, ""),
            (200, #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#),
        ])
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let slow = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                  gallery: env.gallery, spots: env.spots,
                                  trips: TripPlanService(api: APIClient(
                                      baseURL: URL(string: "https://api.example.test")!,
                                      tokenProvider: DelayedTokenProvider(),
                                      session: URLSession(configuration: config))))
        let first = Task { await model.load(environment: slow) }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await model.load(environment: env)
        await first.value
        XCTAssertEqual(model.status, .loaded, "先に始めた読み込みの成功を捨てている")
        XCTAssertEqual(model.plans.map(\.planId), ["p1"])
    }

    /// **後から始めた読み込みが成功した後に、古い読み込みの失敗を出さない**（72c2539 のレビュー）
    func testStaleFailureAfterNewerSuccessIsIgnored() async {
        let env = environment()
        let model = TripPlansModel()
        // 1本目に届くのは後から始めた読み込み（成功）、2本目が遅らせた読み込み（失敗）
        StubProtocol.respondInOrder([
            (200, #"{"plans":[{"planId":"p1","title":"冬","days":[]}]}"#),
            (500, ""),
        ])
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let slow = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                  gallery: env.gallery, spots: env.spots,
                                  trips: TripPlanService(api: APIClient(
                                      baseURL: URL(string: "https://api.example.test")!,
                                      tokenProvider: DelayedTokenProvider(),
                                      session: URLSession(configuration: config))))
        let first = Task { await model.load(environment: slow) }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await model.load(environment: env)
        await first.value
        XCTAssertEqual(model.status, .loaded)
        XCTAssertNil(model.errorMessage, "新しい一覧を出しているのに、古い読み込みの失敗を出している")
        XCTAssertEqual(model.plans.map(\.planId), ["p1"])
    }

    /// 自動保存を送っている最中に「削除する」を押したら、保存の返事を待ってから消す（断られて失敗の帯が出ない）
    func testRemoveWaitsForTheSaveInFlight() async {
        let (gate, env, model, saving) = await savingInFlight()
        let removing = Task { await model.remove("p1", environment: env) }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(StubProtocol.allRequests.contains { $0.httpMethod == "DELETE" }, "保存の返事の前に消しに行った")
        await gate.open()
        _ = await saving.value
        let removed = await removing.value
        XCTAssertTrue(removed, "保存の最中に押した削除が断られた")
        XCTAssertEqual(StubProtocol.allRequests.last?.httpMethod, "DELETE")
        XCTAssertNil(model.busy)
    }

    /// 待っている間に人が替わったら、前の人の削除を次の人として送らない
    func testWaitingRemoveIsDroppedWhenTheUserChanges() async {
        let (gate, env, model, saving) = await savingInFlight()
        let removing = Task { await model.remove("p1", environment: env) }
        for _ in 0..<20 { await Task.yield() }
        model.forget()
        await gate.open()
        _ = await saving.value
        let removed = await removing.value
        XCTAssertFalse(removed)
        XCTAssertFalse(StubProtocol.allRequests.contains { $0.httpMethod == "DELETE" }, "人が替わったのに消しに行った")
    }

    /// p1 の保存がトークンの手前で止まっている（`busy`）ところまで進める
    private func savingInFlight() async -> (Gate, AppEnvironment, TripPlansModel, Task<Bool, Never>) {
        let gate = Gate(holds: 1)
        let env = environment(tokens: GatedTokenProvider(token: "t", gate: gate))
        let model = TripPlansModel()
        StubProtocol.respond(path: "/user/trips/p1", status: 200, body: #"{"plans":[]}"#)
        var patch = TripPlanService.Patch()
        patch.title = "冬"
        let saving = Task { await model.update("p1", patch, environment: env) }
        await gate.untilWaiting()
        return (gate, env, model, saving)
    }

    /// 失敗したあとも `busy` は戻る（戻らないと、以後どのボタンも押せない）
    func testBusyResetsAfterFailure() async {
        let env = environment()
        let model = TripPlansModel()
        StubProtocol.respond(status: 500, body: "")
        _ = await model.create(title: "冬", environment: env)
        XCTAssertNil(model.busy)
        XCTAssertNotNil(model.errorMessage)
    }

    /// 混み合っている・サーバーの不調は、届かなかった回と同じくあとで送り直す。本当の断りだけを断りとして扱う
    func testServerTroubleIsSentAgainLater() async {
        let env = environment()
        let model = TripPlansModel()
        for (status, later) in [(503, true), (500, true), (429, true), (400, false), (403, false), (409, false)] {
            StubProtocol.reset()
            StubProtocol.respond(status: status, body: #"{"error":"x"}"#)
            _ = await model.update("p", .init(title: "冬"), environment: env)
            XCTAssertEqual(model.lastUnreachable, later, "\(status)")
        }
    }
}

/// トークンを返すまで待つ（その間に打ち切られると `CancellationError`）
/// 通信に入る前に少しだけ待つ（読み込みの要求を「作る」より後に届かせる）
private struct DelayedTokenProvider: TokenProviding {
    func idToken() async throws -> String? {
        try await Task.sleep(nanoseconds: 300_000_000)
        return "t"
    }
}

private struct SlowTokenProvider: TokenProviding {
    func idToken() async throws -> String? {
        try await Task.sleep(nanoseconds: 2_000_000_000)
        return "t"
    }
}
