import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 管理画面の「AI の使用量」（2026-12-18）。サーバーの `GET /user/admin/ai-usage`
/// （photo-gallery `api-user/src/adminAiUsage.ts`）の形の読み取りと、画面の文、権限が無いときの扱いを確かめる。
/// 数は見本。上限の数（サーバーの設定）は、試験でも仮の値を使い、アプリが決め打ちしていないことを見る
@MainActor
final class AdminAiUsageTests: XCTestCase {

    override func setUp() {
        super.setUp()
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func decode(_ json: String) throws -> AdminAiUsage {
        try JSONDecoder().decode(AdminAiUsage.self, from: Data(json.utf8))
    }

    private func service(token: String? = "ID-TOKEN") -> AdminAiUsageService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return AdminAiUsageService(api: APIClient(baseURL: URL(string: "https://user-api.example.test")!,
                                                  tokenProvider: StubTokenProvider(token: token),
                                                  session: URLSession(configuration: config)))
    }

    /// 仮の上限（サーバーの本物の設定とは別の値。アプリが決め打ちしていないことを見る）
    private let fullJSON = """
    {
      "generatedAt": "2026-12-18T05:00:00.000Z",
      "limits": { "globalMonthCapYen": 123, "userMonthCapYen": 45 },
      "thisMonth": {
        "month": "2026-12", "costYen": 61.5, "capYen": 123, "usedRatio": 0.5,
        "calls": 30,
        "days": [
          { "date": "2026-12-03", "calls": 10, "costYen": 20.5 },
          { "date": "2026-12-05", "calls": 20, "costYen": 41 }
        ]
      },
      "lastMonth": {
        "month": "2026-11", "costYen": 80, "capYen": 123, "usedRatio": 0.65,
        "calls": 50,
        "days": [ { "date": "2026-11-30", "calls": 50, "costYen": 80 } ]
      },
      "people": null
    }
    """

    // MARK: - 読み取り

    func testDecodesFullAnswerWithoutPeople() throws {
        let usage = try decode(fullJSON)
        XCTAssertEqual(usage.limits?.globalMonthCapYen, 123)
        XCTAssertEqual(usage.limits?.userMonthCapYen, 45)
        XCTAssertEqual(usage.thisMonth?.costYen, 61.5)
        XCTAssertEqual(usage.thisMonth?.usedRatio, 0.5)
        XCTAssertEqual(usage.thisMonth?.days.map(\.date), ["2026-12-03", "2026-12-05"])
        XCTAssertEqual(usage.lastMonth?.calls, 50)
        XCTAssertNil(usage.people, "内訳を頼んでいないのに入っている")
    }

    func testNullMonthsAndMissingFieldsStayNil() throws {
        let usage = try decode("""
        { "limits": { "globalMonthCapYen": 123 },
          "thisMonth": { "month": "2026-12", "costYen": null, "capYen": 123, "usedRatio": null, "calls": null, "days": [] },
          "lastMonth": null }
        """)
        XCTAssertNil(usage.lastMonth, "行が無い月を 0 の月にしている")
        XCTAssertNil(usage.thisMonth?.costYen, "null を 0 円にしている")
        XCTAssertNil(usage.thisMonth?.usedRatio)
        XCTAssertNil(usage.thisMonth?.calls)
        XCTAssertEqual(usage.thisMonth?.days.count, 0)
        XCTAssertNil(usage.limits?.userMonthCapYen, "欠けた上限を作っている")

        let empty = try decode("{}")
        XCTAssertNil(empty.limits)
        XCTAssertNil(empty.thisMonth)
        XCTAssertNil(empty.people)
    }

    func testBrokenDayRowIsDroppedAndRestSurvives() throws {
        let usage = try decode("""
        { "thisMonth": { "month": "2026-12", "days": [
            { "calls": 3, "costYen": 1 },
            { "date": "2026-12-02", "calls": "x", "costYen": 2 },
            { "date": "2026-12-04", "calls": 4 }
        ] } }
        """)
        let days = try XCTUnwrap(usage.thisMonth?.days)
        XCTAssertEqual(days.map(\.date), ["2026-12-02", "2026-12-04"], "日付の無い行は捨て、ほかは生かす")
        XCTAssertNil(days[0].calls, "読めない回数を 0 にしている")
        XCTAssertEqual(days[0].costYen, 2)
        XCTAssertNil(days[1].costYen)
    }

    func testDecodesPeopleAvailableAndUnavailable() throws {
        let ok = try decode("""
        { "people": { "available": true, "usersWithUse": 12, "usersAtCostCap": 1,
                      "byKind": { "trip": { "calls": 30 }, "ask": { "calls": 70 } } } }
        """)
        let people = try XCTUnwrap(ok.people)
        XCTAssertTrue(people.available)
        XCTAssertEqual(people.usersWithUse, 12)
        XCTAssertEqual(people.usersAtCostCap, 1)
        XCTAssertEqual(people.tripCalls, 30)
        XCTAssertEqual(people.askCalls, 70)

        let none = try decode(#"{ "people": { "available": false, "usersWithUse": null, "usersAtCostCap": null, "byKind": null } }"#)
        XCTAssertEqual(none.people?.available, false)
        XCTAssertNil(none.people?.usersWithUse, "数えられなかった人数を 0 にしている")
        XCTAssertNil(none.people?.tripCalls)

        let missing = try decode(#"{ "people": { "usersWithUse": 5 } }"#)
        XCTAssertEqual(missing.people?.available, false, "available が欠けたら数えられなかった側に倒す")
    }

    // MARK: - 通信

    func testServiceCallsTheAdminPathAndOnlyAddsPeopleWhenAsked() async throws {
        StubProtocol.respond(status: 200, body: fullJSON)
        _ = try await service().load(people: false)
        let plain = try XCTUnwrap(StubProtocol.lastRequest)
        XCTAssertEqual(plain.httpMethod, "GET")
        XCTAssertEqual(plain.url?.path, "/user/admin/ai-usage")
        XCTAssertNil(plain.url?.query, "押していないのに重い読み取りを頼んでいる")
        XCTAssertEqual(plain.value(forHTTPHeaderField: "Authorization"), "Bearer ID-TOKEN")

        _ = try await service().load(people: true)
        XCTAssertEqual(StubProtocol.lastRequest?.url?.query, "people=1")
    }

    // MARK: - 画面の文

    func testYenAndCountsShowDashForNilNotZero() {
        XCTAssertEqual(AdminAiUsageText.yen(nil), "—")
        XCTAssertEqual(AdminAiUsageText.yen(0), "0円", "本当の 0 円は 0 円と出す（—と区別する）")
        XCTAssertEqual(AdminAiUsageText.yen(142), "142円")
        XCTAssertEqual(AdminAiUsageText.yen(1204.5), "1,204.5円")
        XCTAssertEqual(AdminAiUsageText.callCount(nil), "—")
        XCTAssertEqual(AdminAiUsageText.callCount(1204), "1,204回")
        XCTAssertEqual(AdminAiUsageText.peopleCount(nil), "—")
        XCTAssertEqual(AdminAiUsageText.percent(nil), "—")
        XCTAssertEqual(AdminAiUsageText.percent(0.356), "36%")
        XCTAssertEqual(AdminAiUsageText.monthName("2026-12"), "12月")
        XCTAssertEqual(AdminAiUsageText.dayName("2026-12-05"), "12月5日")
    }

    func testLevelIsNearFromEightyPercentAndReachedAtOne() {
        XCTAssertEqual(AdminAiUsageText.level(ratio: nil), .unknown)
        XCTAssertEqual(AdminAiUsageText.level(ratio: 0), .normal)
        XCTAssertEqual(AdminAiUsageText.level(ratio: 0.79), .normal)
        XCTAssertEqual(AdminAiUsageText.level(ratio: 0.8), .near)
        XCTAssertEqual(AdminAiUsageText.level(ratio: 0.99), .near)
        XCTAssertEqual(AdminAiUsageText.level(ratio: 1), .reached)
        XCTAssertEqual(AdminAiUsageText.level(ratio: 1.02), .reached, "止めの手前で 1 を少し越えることがある")
    }

    func testNearAndReachedAreSaidInWordsAndShape_NotOnlyColor() throws {
        XCTAssertNil(AdminAiUsageText.levelText(.normal))
        XCTAssertNil(AdminAiUsageText.levelSymbol(.normal))
        XCTAssertNil(AdminAiUsageText.levelText(.unknown), "割合が分からないのに「近い」と言っている")
        let near = try XCTUnwrap(AdminAiUsageText.levelText(.near))
        let reached = try XCTUnwrap(AdminAiUsageText.levelText(.reached))
        XCTAssertTrue(near.contains("月の枠が近づいています"))
        XCTAssertTrue(reached.contains("月の上限に達しました。サーバーの AI は止まっています"))
        XCTAssertFalse(near.contains("止まっていません"), "日割りの止めは分からないので、止まっていないとは言わない")
        XCTAssertNotEqual(AdminAiUsageText.levelSymbol(.near), AdminAiUsageText.levelSymbol(.reached), "形（印）も分ける")
        XCTAssertNotNil(AdminAiUsageText.levelSymbol(.near))
    }

    func testLimitNoteShowsOnlyWhatTheServerSent() {
        let note = AdminAiUsageText.limitNote(AdminAiUsage.Limits(globalMonthCapYen: 123, userMonthCapYen: 45), fallbackGlobal: nil)
        XCTAssertTrue(note.contains("123円"))
        XCTAssertTrue(note.contains("45円"))
        // アプリの中に金額を持っていない（サーバーの設定が変わっても、ここは追従する）
        XCTAssertFalse(note.contains("400"))
        XCTAssertFalse(note.contains("90円"))

        let missing = AdminAiUsageText.limitNote(nil, fallbackGlobal: nil)
        XCTAssertFalse(missing.contains("0円"), "欠けた上限を 0 円と見せている")
        XCTAssertTrue(missing.contains("—"))

        let usage = AdminAiUsage(limits: nil, thisMonth: AdminAiUsage.Month(capYen: 77))
        XCTAssertEqual(AdminAiUsageText.globalCap(usage), 77, "limits が無いときだけ月の行の上限を使う")
        let both = AdminAiUsage(limits: AdminAiUsage.Limits(globalMonthCapYen: 123), thisMonth: AdminAiUsage.Month(capYen: 77))
        XCTAssertEqual(AdminAiUsageText.globalCap(both), 123, "サーバーが返した limits を先に使う")
    }

    func testWordingDoesNotClaimMonthlyShareIsTheStopLine() {
        XCTAssertEqual(AdminAiUsageText.usedShare, "月の上限に対する割合")
        XCTAssertTrue(AdminAiUsageText.dailyStopNote.contains("日割り"))
        XCTAssertTrue(AdminAiUsageText.dailyStopNote.contains("月の途中でも止まることがあります"))
        XCTAssertTrue(AdminAiUsageText.peopleNote.contains("端末の AI"))
        XCTAssertNotEqual(AdminAiUsageText.peopleFailedTitle, AdminAiUsageText.loadFailedTitle)
    }

    func testAsOfShowsTimeOnlyWhenReadable() {
        XCTAssertEqual(AdminAiUsageText.asOf("2026-12-18T05:00:00.000Z"), "12月18日 14:00 時点")
        XCTAssertNil(AdminAiUsageText.asOf(nil))
        XCTAssertNil(AdminAiUsageText.asOf("昨日"))
    }

    func testDailySlotsLeaveGapsForDaysWithoutRecords() throws {
        let usage = try decode(fullJSON)
        let month = try XCTUnwrap(usage.thisMonth)
        let slots = AdminAiUsageText.slots(month)
        XCTAssertEqual(slots.count, 31, "12月は31日ぶんの枠")
        XCTAssertEqual(slots.filter { $0.entry != nil }.map(\.day), [3, 5])
        XCTAssertNil(slots[3].entry, "記録の無い日を 0 の日にしている")
        XCTAssertEqual(AdminAiUsageText.peak(month)?.date, "2026-12-05")
        let summary = AdminAiUsageText.chartSummary(month)
        XCTAssertTrue(summary.contains("記録のある日 2日"))
        XCTAssertTrue(summary.contains("12月5日"))
        XCTAssertEqual(AdminAiUsageText.chartSummary(AdminAiUsage.Month(month: "2026-12")), "記録がありません")
        XCTAssertEqual(AdminAiUsageText.daysInMonth("2028-02"), 29)
    }

    // MARK: - 状態

    func testModelLoadsAndKeepsPeopleUntilAskedThenRefreshResetsIt() async throws {
        let fake = FakeAiUsage(plain: .success(try decode(fullJSON)),
                               people: .success(try decode(#"{ "people": { "available": true, "usersWithUse": 3, "usersAtCostCap": 0 } }"#)))
        let model = AdminAiUsageModel(service: fake)
        await model.load()
        XCTAssertEqual(model.usage?.thisMonth?.costYen, 61.5)
        XCTAssertEqual(model.peoplePhase, .idle)
        XCTAssertEqual(fake.peopleCalls, 0, "押す前に重い読み取りをしている")

        await model.loadPeople()
        XCTAssertEqual(fake.peopleCalls, 1)
        if case .loaded(let people) = model.peoplePhase { XCTAssertEqual(people.usersWithUse, 3) } else { XCTFail("内訳を持っていない") }

        await model.load(force: true)
        XCTAssertEqual(model.peoplePhase, .idle, "古い内訳が新しい読み込みのあとにも残っている")
        XCTAssertEqual(fake.peopleCalls, 1, "引いて更新で重い読み取りをしている")
    }

    func testPeopleThatCannotBeCountedIsNotShownAsZero() async throws {
        let fake = FakeAiUsage(plain: .success(try decode(fullJSON)),
                               people: .success(try decode(#"{ "people": { "available": false, "usersWithUse": null, "usersAtCostCap": null, "byKind": null } }"#)))
        let model = AdminAiUsageModel(service: fake)
        await model.load()
        await model.loadPeople()
        guard case .loaded(let people) = model.peoplePhase else { return XCTFail("状態が違う") }
        XCTAssertFalse(people.available)
        XCTAssertEqual(AdminAiUsageText.peopleUnavailable, "今は数えられません")
        XCTAssertEqual(AdminAiUsageText.peopleCount(people.usersWithUse), "—")

        // 答えに people が無いのも、数えられなかったのと同じ（0 人と見せない）
        let noPeople = FakeAiUsage(plain: .success(try decode(fullJSON)), people: .success(try decode(fullJSON)))
        let model2 = AdminAiUsageModel(service: noPeople)
        await model2.load()
        await model2.loadPeople()
        XCTAssertEqual(model2.peoplePhase, .loaded(AdminAiUsage.People(available: false)))
    }

    func testForbiddenShowsNothing() async throws {
        let fake = FakeAiUsage(plain: .failure(APIError.server(status: 404, message: "見つかりません")),
                               people: .failure(APIError.server(status: 404, message: "")))
        let model = AdminAiUsageModel(service: fake)
        await model.load()
        XCTAssertEqual(model.phase, .unavailable)
        XCTAssertNil(model.usage, "権限が無いのに中身を持っている")
        XCTAssertEqual(AdminAccess.unavailableTitle, "この機能は使えません")
        XCTAssertFalse(AdminAccess.unavailableMessage.contains("見つかりません"), "サーバーの文を出している")
    }

    func testForbiddenOnPeopleAlsoHidesEverything() async throws {
        let fake = FakeAiUsage(plain: .success(try decode(fullJSON)), people: .failure(APIError.server(status: 404, message: "")))
        let model = AdminAiUsageModel(service: fake)
        await model.load()
        XCTAssertNotNil(model.usage)
        await model.loadPeople()
        XCTAssertEqual(model.phase, .unavailable, "内訳の口だけ断られたとき、先に読んだ数を残している")
        XCTAssertNil(model.usage)
    }

    func testFailureKeepsNoNumbersAndRetryReads() async throws {
        let fake = FakeAiUsage(plain: .failure(APIError.server(status: 500, message: "boom")), people: .failure(APIError.unreachable))
        let model = AdminAiUsageModel(service: fake)
        await model.load()
        guard case .failed(let message) = model.phase else { return XCTFail("失敗の状態ではない") }
        XCTAssertFalse(message.contains("boom"), "サーバーの文を出している")
        XCTAssertNil(model.usage, "読めなかったのに数を持っている（0 と見せてしまう）")
        XCTAssertEqual(AdminAiUsageText.yen(model.usage?.thisMonth?.costYen), "—")

        fake.plain = .success(try decode(fullJSON))
        await model.load(force: true)
        XCTAssertEqual(model.usage?.thisMonth?.costYen, 61.5, "「もう一度」で読み直せない")
    }

    func testPeopleFailureStaysInThePeopleSection() async throws {
        let fake = FakeAiUsage(plain: .success(try decode(fullJSON)), people: .failure(APIError.server(status: 500, message: "")))
        let model = AdminAiUsageModel(service: fake)
        await model.load()
        await model.loadPeople()
        if case .failed = model.peoplePhase {} else { XCTFail("内訳の失敗を出していない") }
        XCTAssertNotNil(model.usage, "内訳の失敗で、読めている全体の数まで消している")
    }
}

/// 答えを決め打ちで返す口。内訳（`people: true`）を呼んだ回数を数える
@MainActor
final class FakeAiUsage: AdminAiUsageServing {
    var plain: Result<AdminAiUsage, Error>
    var people: Result<AdminAiUsage, Error>
    private(set) var peopleCalls = 0

    init(plain: Result<AdminAiUsage, Error>, people: Result<AdminAiUsage, Error>) {
        self.plain = plain
        self.people = people
    }

    nonisolated func load(people wantPeople: Bool) async throws -> AdminAiUsage {
        try await MainActor.run {
            if wantPeople { peopleCalls += 1; return try people.get() }
            return try plain.get()
        }
    }
}
