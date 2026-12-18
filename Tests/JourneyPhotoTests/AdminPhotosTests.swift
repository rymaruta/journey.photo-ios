import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 管理画面の写真（2026-12-18）。サーバーの `GET /admin/photos`・`PUT /photos/{id}`・`DELETE /photos/{id}`
/// （`api/src/photos.ts`・`api/src/photosMutate.ts`）の形を、型の読み取り・絞り込み・権限が無いときの扱い・
/// 削除の確認の流れで確かめる。名前は見本の架空のもの
@MainActor
final class AdminPhotosTests: XCTestCase {

    private var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }

    override func setUp() {
        super.setUp()
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func service(token: String? = "ID-TOKEN") -> AdminPhotoService {
        AdminPhotoService(api: APIClient(baseURL: URL(string: "https://admin-api.example.test")!,
                                         tokenProvider: StubTokenProvider(token: token), session: session))
    }

    /// サーバーが返す形（下書き・公開範囲を絞った写真・おすすめ・原本の URL を含む）。1行は形が崩れている
    private let listJSON = """
    [
      {"id":"p1","src":"https://cdn.example.test/p1.jpg","title":{"ja":"夕暮れの棚田","en":"Terraces"},"displayName":"mio_sora",
       "published":true,"featured":true,"createdAt":"2026-12-18T00:12:00.000Z","srcOriginal":"https://cdn.example.test/orig/p1.jpg","key":"uploads/u/p1.jpg"},
      {"id":"p2","src":"https://cdn.example.test/p2.jpg","displayName":"ka_trip","createdAt":"2026-12-17T08:40:00.000Z"},
      {"id":"p3","src":"https://cdn.example.test/p3.jpg","displayName":"tabi_haru","published":false,"createdAt":"2026-12-16T13:05:00.000Z"},
      {"id":"p4","src":"https://cdn.example.test/p4.jpg","displayName":"mio_sora","published":true,"audience":"followers","createdAt":"2026-12-18T01:00:00.000Z"},
      {"id":"p5","src":"https://cdn.example.test/p5.jpg","published":true,"featured":true,"audience":"closeFriends","createdAt":"2026-12-18T02:00:00.000Z"},
      {"id":"p6","src":"https://cdn.example.test/p6.jpg","published":false,"audience":"followers","createdAt":"2026-12-10T02:00:00.000Z"},
      {"id":"bad","src":12,"published":"yes"}
    ]
    """

    private func book() async throws -> AdminPhotoBook {
        StubProtocol.respond(status: 200, body: listJSON)
        return try await service().list()
    }

    // MARK: - 型の読み取り

    func testListReadsRowsLeniently() async throws {
        let book = try await book()
        XCTAssertEqual(StubProtocol.lastRequest?.httpMethod, "GET")
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/admin/photos")
        XCTAssertEqual(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer ID-TOKEN")
        XCTAssertEqual(book.rows.count, 6)
        XCTAssertEqual(book.dropped, 1, "形が崩れた1行を黙って捨てている（数える）")
        // 新しい順（サーバーの並びに頼らない）
        XCTAssertEqual(book.rows.map(\.id), ["p5", "p4", "p1", "p2", "p3", "p6"])
        let first = try XCTUnwrap(book.rows.first { $0.id == "p1" })
        XCTAssertTrue(first.featured)
        XCTAssertEqual(AdminPhotoText.title(first.photo), "夕暮れの棚田")
    }

    func testPublishedMissingMeansPublic() async throws {
        let rows = try await book().rows
        let p2 = try XCTUnwrap(rows.first { $0.id == "p2" })
        XCTAssertTrue(p2.published, "published が無い行は公開")
        XCTAssertTrue(p2.isPublic)
    }

    func testListThatCannotBeReadAtAllFails() async {
        StubProtocol.respond(status: 200, body: #"[{"id":1},{"id":2}]"#)
        do {
            _ = try await service().list()
            XCTFail("1行も読めない答えを空の一覧として通している")
        } catch {
            guard case .decoding? = error as? APIError else { return XCTFail("読めない答えが読み取りの失敗になっていない: \(error)") }
        }
    }

    func testEmptyListIsNotAnError() async throws {
        StubProtocol.respond(status: 200, body: "[]")
        let book = try await service().list()
        XCTAssertTrue(book.rows.isEmpty)
        XCTAssertEqual(book.summary(), AdminSummary(published: 0, today: 0, drafts: 0, featured: 0))
    }

    // MARK: - 絞り込みと数

    func testFilters() async throws {
        let book = try await book()
        XCTAssertEqual(book.rows(for: .latest).map(\.id), ["p1", "p2"])
        XCTAssertEqual(book.rows(for: .drafts).map(\.id), ["p3"])
        XCTAssertEqual(book.rows(for: .featured).map(\.id), ["p1"])
        // 公開範囲を絞った写真は、どの札にも出さない（p4・p5・p6）
        let shown = Set(AdminPhotoFilter.allCases.flatMap { book.rows(for: $0).map(\.id) })
        XCTAssertTrue(shown.isDisjoint(with: ["p4", "p5", "p6"]))
        XCTAssertEqual(book.count(for: .latest), 2)
    }

    func testSummaryCountsTodayInTheGivenCalendar() async throws {
        let book = try await book()
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 2026-12-18 09:00 JST。p1（00:12Z＝09:12 JST）は今日。p2（12-17）は昨日
        let now = ServerDate.parse("2026-12-18T00:30:00Z")!
        XCTAssertEqual(book.summary(now: now, calendar: tokyo), AdminSummary(published: 2, today: 1, drafts: 1, featured: 1))
        // 暦が UTC でも、同じ12-18の写真（p1）は今日。翌日の昼なら0
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(book.summary(now: now, calendar: utc).today, 1)
        let nextDay = ServerDate.parse("2026-12-19T03:00:00Z")!
        XCTAssertEqual(book.summary(now: nextDay, calendar: utc).today, 0)
    }

    // MARK: - 書く口

    func testPublishAndFeaturedBodiesCarryOnlyTheirOwnField() async throws {
        StubProtocol.respond(status: 200, body: #"{"success":true}"#)
        try await service().setPublished("p1", false)
        XCTAssertEqual(StubProtocol.lastRequest?.httpMethod, "PUT")
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/photos/p1")
        XCTAssertEqual(try body(), ["published": false])
        try await service().setFeatured("p1", true)
        XCTAssertEqual(try body(), ["featured": true], "おすすめだけを送る（公開の状態を巻き込まない）")
    }

    func testDeleteSendsDeleteAndTreatsNotFoundAsDone() async throws {
        StubProtocol.respond(status: 200, body: #"{"success":true}"#)
        try await service().delete("p1")
        XCTAssertEqual(StubProtocol.lastRequest?.httpMethod, "DELETE")
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/photos/p1")
        // 先に別の所で消えていた回は、消せたのと同じ
        StubProtocol.respond(status: 404, body: #"{"error":"写真が見つかりません"}"#)
        try await service().delete("p1")
    }

    func testUnsafeIdentifierSendsNothing() async {
        StubProtocol.clearRequests()
        do {
            try await service().delete("../admin")
            XCTFail("パスに入れられない ID を送っている")
        } catch {
            XCTAssertEqual(error as? APIError, .invalidIdentifier)
        }
        XCTAssertEqual(StubProtocol.requestCount, 0)
    }

    private func body() throws -> [String: Bool] {
        let data = try XCTUnwrap(StubProtocol.lastBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Bool])
    }

    // MARK: - 権限が無いとき

    func testForbiddenAndNotFoundAreUnavailableButOtherFailuresAreNot() {
        XCTAssertTrue(AdminAccess.isUnavailable(APIError.server(status: 403, message: "権限がありません")))
        XCTAssertTrue(AdminAccess.isUnavailable(APIError.server(status: 404, message: "")))
        XCTAssertFalse(AdminAccess.isUnavailable(APIError.server(status: 500, message: "")))
        XCTAssertFalse(AdminAccess.isUnavailable(APIError.unreachable))
        XCTAssertFalse(AdminAccess.isUnavailable(APIError.server(status: 401, message: "")))
    }

    func testModelShowsNothingWhenServerSaysForbidden() async {
        let fake = FakeAdminService(listResult: .failure(APIError.server(status: 403, message: "管理者権限が必要です")))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        XCTAssertEqual(model.phase, .unavailable)
        XCTAssertNil(model.book, "権限が無いのに中身を持っている")
        XCTAssertFalse(AdminAccess.unavailableMessage.contains("管理者権限が必要です"), "サーバーの文を出している")
        XCTAssertEqual(AdminAccess.unavailableTitle, "この機能は使えません")
    }

    func testFailureIsNotZeroAndRetryRecovers() async throws {
        let fake = FakeAdminService(listResult: .failure(APIError.unreachable))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        guard case .failed(let message) = model.phase else { return XCTFail("失敗の状態になっていない: \(model.phase)") }
        XCTAssertEqual(message, APIError.unreachable.localizedDescription)
        XCTAssertNil(model.book, "読めなかったのに数を持っている（0 と見せてしまう）")
        fake.listResult = .success(try await book())
        await model.load(force: true)
        XCTAssertNotNil(model.book)
    }

    func testRefreshFailureKeepsTheListAndSaysSo() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        fake.listResult = .failure(APIError.unreachable)
        await model.load(force: true)
        XCTAssertEqual(model.book?.rows.count, 6, "読み直しの失敗で一覧が消えている")
        XCTAssertEqual(model.takeNotice()?.isFailure, true)
    }

    func testForbiddenOnAnActionHidesEverything() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        fake.writeError = APIError.server(status: 403, message: "編集権限がありません")
        await model.setFeatured("p2", true)
        XCTAssertEqual(model.phase, .unavailable)
    }

    // MARK: - 操作と削除の確認の流れ

    func testSetPublishedMovesThePhotoBetweenFilters() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        await model.setPublished("p2", false)
        XCTAssertEqual(fake.calls, ["published p2 false"])
        XCTAssertEqual(model.book?.rows(for: .drafts).map(\.id).sorted(), ["p2", "p3"])
        XCTAssertEqual(model.book?.rows(for: .latest).map(\.id), ["p1"])
        XCTAssertEqual(model.takeNotice()?.text, "非公開にしました")
        await model.setFeatured("p1", false)
        XCTAssertEqual(model.book?.rows(for: .featured).count, 0)
    }

    func testDeleteAsksFirstAndSendsNothingUntilConfirmed() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        model.requestDelete("p1")
        XCTAssertEqual(model.pendingDelete?.id, "p1")
        for _ in 0..<5 { await Task.yield() }   // 裏で送り始めていても見える
        XCTAssertTrue(fake.calls.isEmpty, "確認の前に消している")
        // キャンセル: 何も送らず、写真は残る
        model.cancelDelete()
        XCTAssertNil(model.pendingDelete)
        XCTAssertTrue(fake.calls.isEmpty)
        XCTAssertNotNil(model.row("p1"))
        // 確定: 1回だけ送り、一覧から外れる。
        // **確認の窓は「削除」を押すと閉じて、先に `cancelDelete` が呼ばれる**（`isPresented` の set）。
        // それでも押した時点の ID で消えること
        model.requestDelete("p1")
        model.cancelDelete()
        let done = await model.confirmDelete("p1")
        XCTAssertTrue(done)
        XCTAssertEqual(fake.calls, ["delete p1"])
        XCTAssertNil(model.row("p1"))
        XCTAssertNil(model.pendingDelete)
        XCTAssertEqual(model.takeNotice()?.text, "削除しました")
    }

    func testFailedDeleteKeepsThePhotoAndRetryDeletes() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        fake.writeError = APIError.unreachable
        model.requestDelete("p1")
        let first = await model.confirmDelete("p1")
        XCTAssertFalse(first)
        XCTAssertNotNil(model.row("p1"), "失敗したのに一覧から消している")
        let failure = try XCTUnwrap(model.failure)
        XCTAssertEqual(failure.action, .delete)
        XCTAssertEqual(failure.message, APIError.unreachable.localizedDescription)
        XCTAssertEqual(AdminAccess.failureMessage(APIError.server(status: 500, message: "DynamoDB ScanCommand failed")),
                       "うまくいきませんでした。もう一度お試しください", "サーバーの本文をそのまま出している")
        // 「もう一度」は確認を挟まずに送り直す（確認は済んでいる）
        fake.writeError = nil
        await model.retry(failure)
        XCTAssertNil(model.row("p1"))
        XCTAssertNil(model.failure)
    }

    func testRepublishAsksFirst() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        model.requestRepublish("p3")
        XCTAssertTrue(fake.calls.isEmpty)
        model.cancelRepublish()
        XCTAssertTrue(fake.calls.isEmpty, "キャンセルで送っている")
        // 窓は押すと閉じて `cancelRepublish` が先に呼ばれる。それでも押した時点の ID で公開に戻ること
        model.requestRepublish("p3")
        model.cancelRepublish()
        await model.confirmRepublish("p3")
        XCTAssertEqual(fake.calls, ["published p3 true"])
    }

    func testPhotoAlreadyGoneIsDroppedFromTheList() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        fake.writeError = APIError.server(status: 404, message: "写真が見つかりません")
        await model.setPublished("p2", false)
        XCTAssertNil(model.row("p2"))
        XCTAssertNotEqual(model.phase, .unavailable, "写真が無いだけで画面ごと使えなくしている")
    }

    func testSecondTapWhileBusyIsIgnored() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        fake.pause = true
        let model = AdminPhotosModel(service: fake)
        await model.load()
        async let first: Void = model.setFeatured("p2", true)
        while !model.busy.contains("p2") { await Task.yield() }
        await model.setFeatured("p2", true)
        fake.resume()
        await first
        XCTAssertEqual(fake.calls, ["featured p2 true"], "押し直しで二重に送っている")
    }


    // MARK: - 押した直後の更新・続きの読み込み

    func testChangeShowsAtOnceAndIsRolledBackWhenItFails() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        fake.pause = true
        let model = AdminPhotosModel(service: fake)
        await model.load()
        async let task: Void = model.setPublished("p2", false)
        while !model.busy.contains("p2") { await Task.yield() }
        // 返事の前に、もう画面は替わっている
        XCTAssertEqual(model.row("p2")?.published, false, "押した直後に効いていない")
        fake.writeError = APIError.unreachable
        fake.resume()
        await task
        XCTAssertEqual(model.row("p2")?.published, true, "失敗したのに戻していない")
        XCTAssertEqual(model.failure?.action, .setPublished(false))
        XCTAssertEqual(model.failureTick, 1)
        XCTAssertEqual(model.successTick, 0)
    }

    func testSuccessTicksOnce() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        await model.setFeatured("p2", true)
        XCTAssertEqual(model.successTick, 1)
    }

    func testListShowsAPageAtATimeAndResetsWhenTheFilterChanges() async throws {
        let rows = (0..<130).map {
            #"{"id":"a\#($0)","src":"https://cdn.example.test/\#($0).jpg","createdAt":"2026-12-01T00:00:\#(String(format: "%02d", $0 % 60))Z"}"#
        }
        StubProtocol.respond(status: 200, body: "[" + rows.joined(separator: ",") + "]")
        let big = try await service().list()
        let model = AdminPhotosModel(service: FakeAdminService(listResult: .success(big)))
        await model.load()
        XCTAssertEqual(model.visibleRows().rows.count, AdminPhotosModel.pageSize)
        XCTAssertTrue(model.visibleRows().hasMore)
        model.showMore(); model.showMore()
        XCTAssertEqual(model.visibleRows().rows.count, 130)
        XCTAssertFalse(model.visibleRows().hasMore)
        model.select(.drafts)
        model.select(.latest)
        XCTAssertEqual(model.visibleRows().rows.count, AdminPhotosModel.pageSize, "札を替えても続きの数が残っている")
    }

    func testRowLabelReadsEverythingAndNoIds() async throws {
        let rows = try await book().rows
        let p3 = try XCTUnwrap(rows.first { $0.id == "p3" })
        let label = AdminPhotoText.rowLabel(p3, now: ServerDate.parse("2026-12-18T00:30:00Z")!)
        XCTAssertTrue(label.contains("tabi_haru") && label.contains("非公開"), label)
        XCTAssertFalse(label.contains("p3"))
    }


    func testStaticPageNoticeFollowsTheWebWording() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        fake.staticPage = .pending
        let model = AdminPhotosModel(service: fake)
        await model.load()
        await model.setPublished("p2", false)
        XCTAssertEqual(model.takeNotice()?.text, "非公開にしました。検索から開ける個別ページは、次のサイト更新まで残ることがあります")
        fake.staticPage = .fresh
        await model.setPublished("p1", false)
        XCTAssertEqual(model.takeNotice()?.text, "非公開にしました", "印が無いのに残ると言っている")
        fake.staticPage = .pending
        model.requestDelete("p3")
        await model.confirmDelete("p3")
        XCTAssertEqual(model.takeNotice()?.text, "削除しました。検索から開ける個別ページは、次のサイト更新まで残ることがあります")
    }

    func testServiceReadsStaticMarks() async throws {
        StubProtocol.respond(status: 200, body: #"{"success":true,"staticStale":true}"#)
        let a = try await service().setPublished("p1", false)
        XCTAssertEqual(a, .pending)
        StubProtocol.respond(status: 200, body: #"{"success":true,"staticOutdated":true}"#)
        let b = try await service().setFeatured("p1", true)
        XCTAssertEqual(b, .outdated)
        StubProtocol.respond(status: 200, body: #"{"success":true}"#)
        let c = try await service().delete("p1")
        XCTAssertEqual(c, .fresh)
        StubProtocol.respond(status: 200, body: "")
        let d = try await service().delete("p1")
        XCTAssertEqual(d, .fresh)
    }

    func testListThatReturnsDuringAnActionIsDropped() async throws {
        let first = try await book()
        let fake = FakeAdminService(listResult: .success(first))
        let model = AdminPhotosModel(service: fake)
        await model.load()
        fake.pause = true
        async let action: Void = model.setPublished("p2", false)
        while !model.busy.contains("p2") { await Task.yield() }
        // 操作の最中に、操作の前の一覧が返ってくる
        await model.load(force: true)
        XCTAssertEqual(model.row("p2")?.published, false, "古い一覧が操作の結果を上書きしている")
        fake.resume()
        await action
        XCTAssertEqual(model.row("p2")?.published, false)
    }

    // MARK: - 言葉

    func testTextsHideIdsAndNeverUseMiddleDots() async throws {
        let rows = try await book().rows
        for row in rows {
            XCTAssertFalse(AdminPhotoText.author(row.photo).isEmpty)
            XCTAssertFalse(AdminPhotoText.title(row.photo).contains("uploads/"))
        }
        let nameless = try XCTUnwrap(rows.first { $0.id == "p5" })
        XCTAssertEqual(AdminPhotoText.author(nameless.photo), "名前なし", "名前の無い写真に ID を出している")
        let all = [AdminText.title, AdminText.review, AdminText.reviewDetail, AdminText.web, AdminText.webDetail,
                   AdminPhotoText.deleteTitle, AdminPhotoText.deleteMessage, AdminPhotoText.republishMessage]
            + AdminPhotoFilter.allCases.map(\.title) + AdminPhotoFilter.allCases.map(\.emptyText)
        for text in all {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
        }
        XCTAssertTrue(AdminPhotoText.deleteMessage.contains("元に戻せません"), "取り消せないと書いていない")
    }
}

/// 試験用の管理の口。呼ばれた操作を順に覚える
@MainActor
final class FakeAdminService: AdminPhotoServing {
    var listResult: Result<AdminPhotoBook, Error>
    var writeError: Error?
    private(set) var calls: [String] = []
    var pause = false
    var staticPage: AdminStaticPage = .fresh
    private var waiter: CheckedContinuation<Void, Never>?

    init(listResult: Result<AdminPhotoBook, Error>) { self.listResult = listResult }

    nonisolated func list() async throws -> AdminPhotoBook { try await MainActor.run { try listResult.get() } }

    nonisolated func setPublished(_ id: String, _ published: Bool) async throws -> AdminStaticPage {
        try await write("published \(id) \(published)")
    }

    nonisolated func setFeatured(_ id: String, _ featured: Bool) async throws -> AdminStaticPage {
        try await write("featured \(id) \(featured)")
    }

    nonisolated func delete(_ id: String) async throws -> AdminStaticPage { try await write("delete \(id)") }

    func resume() { pause = false; waiter?.resume(); waiter = nil }

    private func write(_ call: String) async throws -> AdminStaticPage {
        calls.append(call)
        if pause { await withCheckedContinuation { waiter = $0 } }
        if let writeError { throw writeError }
        return staticPage
    }
}
