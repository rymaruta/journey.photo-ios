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

    private static let fixedNow = ServerDate.parse("2026-12-18T00:30:00Z")!

    /// 端末の置き場は試験ごとの空の箱（本物の `UserDefaults` を汚さない）。送る待ちは短くする
    private func makeModel(_ fake: FakeAdminService, now: Date = AdminPhotosTests.fixedNow) -> AdminPhotosModel {
        let defaults = UserDefaults(suiteName: "admin.tests.\(UUID().uuidString)")!
        return AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "t"),
                                now: { now }, deleteWait: .milliseconds(5))
    }

    private func context(now: Date = AdminPhotosTests.fixedNow, zone: String = "UTC") -> AdminFilterContext {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return AdminFilterContext(now: now, calendar: calendar, review: .initial(now: now))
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
        XCTAssertEqual(book.summary(context()), AdminSummary(published: 0, today: 0, drafts: 0, featured: 0, pending: 0, staleDrafts: 0))
    }

    // MARK: - 絞り込みと数

    func testFilters() async throws {
        let book = try await book()
        let c = context()
        XCTAssertEqual(book.rows(for: .latest, c).map(\.id), ["p1", "p2"])
        XCTAssertEqual(book.rows(for: .drafts, c).map(\.id), ["p3"])
        XCTAssertEqual(book.rows(for: .featured, c).map(\.id), ["p1"])
        XCTAssertEqual(book.rows(for: .today, c).map(\.id), ["p1"])
        // 確認待ち: 位置（初めての端末は7日前）より新しい公開の写真
        XCTAssertEqual(book.rows(for: .pending, c).map(\.id), ["p1", "p2"])
        // 公開範囲を絞った写真は、どの札にも出さない（p4・p5・p6）
        let shown = Set(AdminPhotoFilter.allCases.flatMap { book.rows(for: $0, c).map(\.id) })
        XCTAssertTrue(shown.isDisjoint(with: ["p4", "p5", "p6"]))
        XCTAssertEqual(book.count(for: .latest, c), 2)
    }

    func testSummaryCountsTodayInTheGivenCalendar() async throws {
        let book = try await book()
        // 2026-12-18 09:30 JST。p1（00:12Z＝09:12 JST）は今日。p2（12-17）は昨日
        XCTAssertEqual(book.summary(context(zone: "Asia/Tokyo")),
                       AdminSummary(published: 2, today: 1, drafts: 1, featured: 1, pending: 2, staleDrafts: 0))
        XCTAssertEqual(book.summary(context(zone: "UTC")).today, 1)
        let nextDay = ServerDate.parse("2026-12-19T03:00:00Z")!
        XCTAssertEqual(book.summary(context(now: nextDay, zone: "UTC")).today, 0)
    }

    func testStaleDraftsAndSearch() async throws {
        StubProtocol.respond(status: 200, body: """
        [{"id":"d1","src":"https://cdn.example.test/d1.jpg","title":{"ja":"古い棚田"},"location":"石川県","tags":["秋","棚田"],"displayName":"mio_sora",
          "published":false,"createdAt":"2026-11-20T00:00:00.000Z","updatedAt":"2026-11-21T00:00:00.000Z"},
         {"id":"d2","src":"https://cdn.example.test/d2.jpg","published":false,"createdAt":"2026-12-17T00:00:00.000Z"},
         {"id":"d3","src":"https://cdn.example.test/d3.jpg","published":false,"createdAt":"2026-11-01T00:00:00.000Z","updatedAt":"2026-12-17T00:00:00.000Z"},
         {"id":"d4","src":"https://cdn.example.test/d4.jpg","published":false,"audience":"followers","createdAt":"2026-10-01T00:00:00.000Z"}]
        """)
        let book = try await service().list()
        let c = context()
        // 2週間以上さわっていない下書きだけ（最近直した下書き・最近の下書き・範囲を絞った下書きは入れない）
        XCTAssertEqual(book.rows(for: .staleDrafts, c).map(\.id), ["d1"])
        XCTAssertEqual(book.summary(c).staleDrafts, 1)
        // 探す: 題、場所、タグ、投稿した人。語はすべて含むこと。大文字小文字は見ない
        let d1 = try XCTUnwrap(book.rows.first { $0.id == "d1" })
        XCTAssertTrue(d1.matches(query: "棚田"))
        XCTAssertTrue(d1.matches(query: "石川"))
        XCTAssertTrue(d1.matches(query: "秋"))
        XCTAssertTrue(d1.matches(query: "MIO"))
        XCTAssertTrue(d1.matches(query: "棚田 石川"))
        XCTAssertFalse(d1.matches(query: "棚田 京都"))
        XCTAssertTrue(d1.matches(query: "  "), "空の探す文字で全部を外している")
        XCTAssertFalse(book.rows[2].matches(query: "棚田"))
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
        let model = makeModel(fake)
        await model.load()
        XCTAssertEqual(model.phase, .unavailable)
        XCTAssertNil(model.book, "権限が無いのに中身を持っている")
        XCTAssertFalse(AdminAccess.unavailableMessage.contains("管理者権限が必要です"), "サーバーの文を出している")
        XCTAssertEqual(AdminAccess.unavailableTitle, "この機能は使えません")
    }

    func testFailureIsNotZeroAndRetryRecovers() async throws {
        let fake = FakeAdminService(listResult: .failure(APIError.unreachable))
        let model = makeModel(fake)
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
        let model = makeModel(fake)
        await model.load()
        fake.listResult = .failure(APIError.unreachable)
        await model.load(force: true)
        XCTAssertEqual(model.book?.rows.count, 6, "読み直しの失敗で一覧が消えている")
        XCTAssertEqual(model.takeNotice()?.isFailure, true)
    }

    func testForbiddenOnAnActionHidesEverything() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        fake.writeError = APIError.server(status: 403, message: "編集権限がありません")
        await model.setFeatured("p2", true)
        XCTAssertEqual(model.phase, .unavailable)
    }

    // MARK: - 操作と削除の確認の流れ

    func testSetPublishedMovesThePhotoBetweenFilters() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        await model.setPublished("p2", false)
        XCTAssertEqual(fake.calls, ["published p2 false"])
        model.select(.drafts)
        XCTAssertEqual(model.allRows().map(\.id).sorted(), ["p2", "p3"])
        model.select(.latest)
        XCTAssertEqual(model.allRows().map(\.id), ["p1"])
        XCTAssertEqual(model.takeNotice()?.text, "非公開にしました")
        await model.setFeatured("p1", false)
        model.select(.featured)
        XCTAssertEqual(model.allRows().count, 0)
    }

    func testDeleteAsksFirstAndSendsNothingUntilConfirmed() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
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
        XCTAssertTrue(model.deleting.contains("p1"), "待つ間は一覧から外している印が無い")
        XCTAssertNil(model.allRows().first { $0.id == "p1" })
        await model.flushDeletes()
        XCTAssertEqual(fake.calls, ["delete p1"])
        XCTAssertNil(model.row("p1"))
        XCTAssertNil(model.pendingDelete)
        XCTAssertEqual(model.takeNotice()?.text, "削除しました")
    }

    func testFailedDeleteKeepsThePhotoAndRetryDeletes() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        fake.writeError = APIError.unreachable
        model.requestDelete("p1")
        let accepted = await model.confirmDelete("p1")
        XCTAssertTrue(accepted)
        await model.flushDeletes()
        XCTAssertNotNil(model.row("p1"), "失敗したのに一覧から消している")
        XCTAssertFalse(model.deleting.contains("p1"), "失敗したのに一覧から外したまま")
        let failure = try XCTUnwrap(model.failure)
        let notice = try XCTUnwrap(model.takeNotice(), "削除の送りの失敗が知らせに出ない")
        XCTAssertTrue(notice.isFailure)
        XCTAssertEqual(notice.retry, failure, "「もう一度」が付いていない")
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
        let model = makeModel(fake)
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
        let model = makeModel(fake)
        await model.load()
        fake.writeError = APIError.server(status: 404, message: "写真が見つかりません")
        await model.setPublished("p2", false)
        XCTAssertNil(model.row("p2"))
        XCTAssertNotEqual(model.phase, .unavailable, "写真が無いだけで画面ごと使えなくしている")
    }

    func testSecondTapWhileBusyIsIgnored() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        fake.pause = true
        let model = makeModel(fake)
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
        let model = makeModel(fake)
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
        let model = makeModel(fake)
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
        let model = makeModel(FakeAdminService(listResult: .success(big)), now: ServerDate.parse("2026-12-02T00:00:00Z")!)
        await model.load()
        model.select(.latest)
        XCTAssertEqual(model.visibleRows().rows.count, AdminPhotosModel.pageSize)
        XCTAssertTrue(model.visibleRows().hasMore)
        model.select(.latest)
        XCTAssertEqual(model.visibleRows().rows.count, AdminPhotosModel.pageSize)
        model.showMore(); model.showMore()
        XCTAssertEqual(model.visibleRows().rows.count, 130)
        XCTAssertFalse(model.visibleRows().hasMore)
        model.select(.drafts)
        model.select(.latest)
        XCTAssertEqual(model.visibleRows().rows.count, AdminPhotosModel.pageSize, "札を替えても続きの数が残っている")
        model.showMore()
        model.query = "x"
        model.query = ""
        XCTAssertEqual(model.visibleRows().rows.count, AdminPhotosModel.pageSize, "探す文字を替えても続きの数が残っている")
    }

    func testRowLabelReadsEverythingAndNoIds() async throws {
        let rows = try await book().rows
        let p3 = try XCTUnwrap(rows.first { $0.id == "p3" })
        let label = AdminPhotoText.rowLabel(p3, context())
        XCTAssertTrue(label.contains("tabi_haru") && label.contains("非公開"), label)
        XCTAssertFalse(label.contains("p3"))
    }


    func testStaticPageNoticeFollowsTheWebWording() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        fake.staticPage = .pending
        let model = makeModel(fake)
        await model.load()
        await model.setPublished("p2", false)
        XCTAssertEqual(model.takeNotice()?.text, "非公開にしました。検索から開ける個別ページは、次のサイト更新まで残ることがあります")
        fake.staticPage = .fresh
        await model.setPublished("p1", false)
        XCTAssertEqual(model.takeNotice()?.text, "非公開にしました", "印が無いのに残ると言っている")
        fake.staticPage = .pending
        model.requestDelete("p3")
        await model.confirmDelete("p3")
        await model.flushDeletes()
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
        let model = makeModel(fake)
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


    // MARK: - 確認待ち（この端末が覚える位置）

    func testReviewMarkMovesAPhotoOutOfPendingAndUndoBringsItBack() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        XCTAssertEqual(model.summary?.pending, 2)
        model.markReviewed(["p2"])
        XCTAssertEqual(model.summary?.pending, 1)
        XCTAssertTrue(fake.calls.isEmpty, "確認済みはサーバーに送らない（端末の中だけ）")
        let notice = try XCTUnwrap(model.takeNotice())
        XCTAssertEqual(notice.undo, .unreview(["p2"]))
        XCTAssertEqual(notice.seconds, 8)
        await model.undo(try XCTUnwrap(notice.undo))
        XCTAssertEqual(model.summary?.pending, 2, "元に戻したのに確認待ちが戻らない")
    }

    func testReviewStateCompactsAndSurvivesRestartPerUser() async throws {
        let defaults = UserDefaults(suiteName: "admin.tests.\(UUID().uuidString)")!
        let list = try await book()
        let fake = FakeAdminService(listResult: .success(list))
        let first = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "u1"),
                                     now: { AdminPhotosTests.fixedNow }, deleteWait: .milliseconds(5))
        await first.load()
        first.markReviewed(["p1"])
        // 作り直しても（アプリを開き直しても）覚えている。別の人の分は混ざらない
        let again = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "u1"),
                                     now: { AdminPhotosTests.fixedNow }, deleteWait: .milliseconds(5))
        await again.load()
        XCTAssertEqual(again.summary?.pending, 1)
        let other = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "u2"),
                                     now: { AdminPhotosTests.fixedNow }, deleteWait: .milliseconds(5))
        await other.load()
        XCTAssertEqual(other.summary?.pending, 2)
        // 位置は、まだの写真のいちばん古いものの直前まで進み、覚える数が増え続けない
        var state = AdminReviewState.initial(now: AdminPhotosTests.fixedNow)
        state.markReviewed(["p1"])
        state.compact(list.rows)
        XCTAssertTrue(state.reviewed.isEmpty || state.reviewed == ["p1"])
        XCTAssertEqual(list.rows.filter { state.isPending($0) }.map(\.id), ["p2"])
        state.markReviewed(["p2"])
        state.compact(list.rows)
        XCTAssertTrue(state.reviewed.isEmpty, "全部確認したのに覚える数が残っている")
        XCTAssertTrue(list.rows.allSatisfy { !state.isPending($0) })
    }

    func testDeviceRecordHoldsNoNamesAndIsLimited() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let defaults = UserDefaults(suiteName: "admin.tests.\(UUID().uuidString)")!
        let model = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "u1"),
                                     now: { AdminPhotosTests.fixedNow }, deleteWait: .milliseconds(5))
        await model.load()
        model.markReviewed(["p1"])
        await model.setPublished("p2", false)
        XCTAssertEqual(model.log.entries.map(\.kind), [.hidden, .reviewed])
        let raw = try XCTUnwrap(defaults.data(forKey: "admin.log.v1.u1"))
        let text = String(decoding: raw, as: UTF8.self)
        for secret in ["mio_sora", "ka_trip", "夕暮れの棚田", "tabi_haru"] {
            XCTAssertFalse(text.contains(secret), "記録に題や名前が入っている: \(secret)")
        }
        var log = AdminActionLog()
        for index in 0..<(AdminActionLog.limit + 5) { log.add(.reviewed, ids: ["a\(index)"]) }
        XCTAssertEqual(log.entries.count, AdminActionLog.limit)
        XCTAssertEqual(log.entries.first?.photoId, "a24")
        model.clearLog()
        XCTAssertTrue(model.log.entries.isEmpty)
        XCTAssertTrue(AdminLogEntry(id: UUID(), at: Date(), kind: .hidden, count: 3, photoId: nil).text.contains("3枚を非公開"))
    }

    // MARK: - 元に戻す・続けて進める・まとめて

    func testHideCanBeUndoneAndCarriesEightSeconds() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        await model.setPublished("p2", false)
        let notice = try XCTUnwrap(model.takeNotice())
        XCTAssertEqual(notice.undo, .setPublished(["p2"], true))
        XCTAssertEqual(notice.seconds, 8)
        let ok = await model.undo(try XCTUnwrap(notice.undo))
        XCTAssertTrue(ok)
        XCTAssertEqual(model.row("p2")?.published, true)
        XCTAssertEqual(fake.calls, ["published p2 false", "published p2 true"])
    }

    func testDeleteWaitsAndCanBeCancelledBeforeItIsSent() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let defaults = UserDefaults(suiteName: "admin.tests.\(UUID().uuidString)")!
        // 取りやめてから、待ち時間が過ぎるのを見届ける
        let model = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "t"),
                                     now: { AdminPhotosTests.fixedNow }, deleteWait: .milliseconds(200))
        await model.load()
        model.requestDelete("p1")
        await model.confirmDelete("p1")
        let notice = try XCTUnwrap(model.takeNotice())
        XCTAssertEqual(notice.undo, .cancelDelete("p1"))
        XCTAssertEqual(notice.seconds, 8, "削除の待ちは元に戻すの8秒とそろえる")
        XCTAssertTrue(fake.calls.isEmpty, "待つ間に送っている")
        let cancelled = await model.undo(.cancelDelete("p1"))
        XCTAssertTrue(cancelled)
        XCTAssertNotNil(model.allRows().first { $0.id == "p1" }, "取りやめたのに一覧に戻らない")
        await model.flushDeletes()
        try await Task.sleep(for: .milliseconds(450))   // 待ち時間を過ぎても送らない
        XCTAssertTrue(fake.calls.isEmpty, "取りやめたのに送っている")
    }

    func testNeighborFollowsTheCurrentListAndSearch() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        model.select(.latest)
        XCTAssertEqual(model.neighbor(of: "p1", step: 1), "p2")
        XCTAssertNil(model.neighbor(of: "p1", step: -1))
        XCTAssertNil(model.neighbor(of: "p2", step: 1))
        model.query = "ka_trip"
        await model.flushSearch()
        XCTAssertEqual(model.allRows().map(\.id), ["p2"])
        XCTAssertNil(model.neighbor(of: "p2", step: -1), "探した一覧の外へ進んでいる")
        XCTAssertTrue(model.isListed("p2"))
        XCTAssertFalse(model.isListed("p1"))
    }

    func testBulkActionsAndTheConfirmThreshold() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        model.select(.latest)
        model.beginSelecting()
        model.toggleSelection("p1"); model.toggleSelection("p2")
        model.requestBulkHide()
        // 1枚でも2枚でも、確認が先
        XCTAssertEqual(model.pendingBulkHide?.count, 2)
        XCTAssertTrue(fake.calls.isEmpty, "確認の前に非公開にしている")
        await model.confirmBulkHide(try XCTUnwrap(model.pendingBulkHide))
        XCTAssertEqual(fake.calls, ["published p1 false", "published p2 false"])
        let notice = try XCTUnwrap(model.takeNotice())
        XCTAssertEqual(notice.text, "2枚を非公開にしました")
        XCTAssertEqual(notice.undo, .setPublished(["p1", "p2"], true))
        XCTAssertFalse(model.isSelecting)
        // 5枚以上は、確認が先
        let rows = (0..<6).map { #"{"id":"b\#($0)","src":"https://cdn.example.test/\#($0).jpg","createdAt":"2026-12-17T0\#($0):00:00Z"}"# }
        StubProtocol.respond(status: 200, body: "[" + rows.joined(separator: ",") + "]")
        let big = try await service().list()
        let fake2 = FakeAdminService(listResult: .success(big))
        let model2 = makeModel(fake2)
        await model2.load()
        model2.select(.latest)
        model2.beginSelecting()
        for row in big.rows.prefix(5) { model2.toggleSelection(row.id) }
        model2.requestBulkHide()
        XCTAssertEqual(model2.pendingBulkHide?.count, 5)
        XCTAssertTrue(fake2.calls.isEmpty, "確認の前に非公開にしている")
        // 窓は押すと閉じて `pendingBulkHide` が空になる。それでも押した時点の ID で送ること
        let ids = try XCTUnwrap(model2.pendingBulkHide)
        model2.cancelBulkHide()
        await model2.confirmBulkHide(ids)
        XCTAssertEqual(fake2.calls.count, 5)
    }

    func testBulkNeverDeletesAndSkipsRowsThatDoNotApply() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        model.select(.latest)
        model.beginSelecting()
        model.toggleSelection("p1")   // 公開・おすすめ済み
        await model.bulkFeature()
        XCTAssertTrue(fake.calls.isEmpty, "すでにおすすめの写真に送っている")
        model.beginSelecting()
        model.toggleSelection("p2")
        await model.bulkFeature()
        XCTAssertEqual(fake.calls, ["featured p2 true"])
        XCTAssertFalse(fake.calls.contains { $0.hasPrefix("delete") })
    }

    func testBrokenImagesAreMarkedAndClearedWhenTheyLoad() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        XCTAssertEqual(model.count(.broken), 0)
        model.noteImage("p2", loaded: false)
        model.select(.broken)
        XCTAssertEqual(model.allRows().map(\.id), ["p2"])
        let row = try XCTUnwrap(model.row("p2"))
        XCTAssertTrue(AdminPhotoText.marks(row, model.context).contains("画像が読めません"))
        model.noteImage("p2", loaded: true)
        XCTAssertEqual(model.count(.broken), 0)
    }


    // MARK: - 失敗の知らせ・待ち・閉じたとき

    func testFailuresFromTheListSurfaceAsNoticesWithRetry() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        // 一覧の払う操作（詳細の画面に居ない）でも、失敗は「もう一度」つきの知らせになる
        fake.writeError = APIError.unreachable
        await model.setPublished("p2", false)
        let single = try XCTUnwrap(model.takeNotice())
        XCTAssertTrue(single.isFailure)
        XCTAssertEqual(single.retry?.action, .setPublished(false))
        XCTAssertEqual(model.failureTick, 1)
        // まとめて
        model.select(.latest)
        model.beginSelecting()
        model.toggleSelection("p1")
        model.requestBulkHide()
        await model.confirmBulkHide(try XCTUnwrap(model.pendingBulkHide))
        XCTAssertEqual(model.takeNotice()?.retry?.action, .setPublished(false))
        // 「もう一度」は直った通信で通る
        fake.writeError = nil
        await model.retry(try XCTUnwrap(single.retry))
        XCTAssertEqual(model.row("p2")?.published, false)
    }

    func testNothingReplacesTheDeleteNoticeWhileWaiting() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let defaults = UserDefaults(suiteName: "admin.tests.\(UUID().uuidString)")!
        let model = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "t"),
                                     now: { AdminPhotosTests.fixedNow }, deleteWait: .milliseconds(300))
        await model.load()
        model.requestDelete("p3")
        await model.confirmDelete("p3")
        XCTAssertEqual(model.takeNotice()?.undo, .cancelDelete("p3"))
        // 待つ間の別の成功の知らせは出さない（取りやめる手立てを消さない）
        await model.setFeatured("p2", true)
        XCTAssertNil(model.takeNotice())
        // 失敗の知らせは出す
        fake.writeError = APIError.unreachable
        await model.setFeatured("p1", false)
        XCTAssertEqual(model.takeNotice()?.isFailure, true)
        fake.writeError = nil
        await model.flushDeletes()
    }

    func testLeavingTheScreenCancelsDeletesStillWaiting() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let defaults = UserDefaults(suiteName: "admin.tests.\(UUID().uuidString)")!
        let model = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "t"),
                                     now: { AdminPhotosTests.fixedNow }, deleteWait: .milliseconds(200))
        await model.load()
        model.requestDelete("p1")
        await model.confirmDelete("p1")
        XCTAssertEqual(model.cancelWaitingDeletes(), 1)
        XCTAssertNotNil(model.allRows().first { $0.id == "p1" } ?? model.row("p1"), "取りやめたのに写真が戻らない")
        XCTAssertFalse(model.deleting.contains("p1"))
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertTrue(fake.calls.isEmpty, "画面を閉じたのに削除を送っている")
        XCTAssertEqual(model.cancelWaitingDeletes(), 0)
    }

    func testUndoOfReviewFailsOnceThePositionMovedOn() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        model.markReviewed(["p1", "p2"])
        // 引いて更新（読み直し）で位置が進み、確認済みの印が整理される
        await model.load(force: true)
        let ok = await model.undo(.unreview(["p1"]))
        XCTAssertFalse(ok, "戻せなかったのに成功と答えている")
        XCTAssertEqual(model.summary?.pending, 0)
        XCTAssertFalse(AdminText.undoFailure(.unreview(["p1"])).contains("電波"), "端末の中の操作に通信の文を出している")
    }

    func testActionsDiscardedDuringAnActionAreReloadedAfterwards() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        fake.pause = true
        async let action: Void = model.setPublished("p2", false)
        while !model.busy.contains("p2") { await Task.yield() }
        await model.load(force: true)   // 操作の最中に返る読み込みは捨てる
        let before = fake.listCount
        fake.resume()
        await action
        for _ in 0..<200 where fake.listCount == before { await Task.yield() }
        XCTAssertGreaterThan(fake.listCount, before, "捨てた読み込みを、操作が済んだあとに読み直していない")
    }

    func testCountsAreKeptNotRecomputedAndFollowChanges() async throws {
        let fake = FakeAdminService(listResult: .success(try await book()))
        let model = makeModel(fake)
        await model.load()
        XCTAssertEqual(model.count(.latest), 2)
        XCTAssertEqual(model.summary?.published, 2)
        await model.setPublished("p2", false)
        XCTAssertEqual(model.count(.latest), 1, "操作のあとに数が更新されない")
        XCTAssertEqual(model.count(.drafts), 2)
        model.markReviewed(["p1"])
        XCTAssertEqual(model.count(.pending), 0)
        model.noteImage("p1", loaded: false)
        XCTAssertEqual(model.count(.broken), 1)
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
        let all = [AdminText.title, AdminText.review, AdminText.reviewDetail, AdminAiConfigText.title, AdminAiConfigText.detail,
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
    /// 読んだ回数（捨てた読み込みの読み直しを見る）
    private(set) var listCount = 0
    private var waiter: CheckedContinuation<Void, Never>?

    init(listResult: Result<AdminPhotoBook, Error>) { self.listResult = listResult }

    nonisolated func list() async throws -> AdminPhotoBook {
        try await MainActor.run { listCount += 1; return try listResult.get() }
    }

    nonisolated func setPublished(_ id: String, _ published: Bool) async throws -> AdminStaticPage {
        try await write("published \(id) \(published)") { $0.update(id) { $0.published = published } }
    }

    nonisolated func setFeatured(_ id: String, _ featured: Bool) async throws -> AdminStaticPage {
        try await write("featured \(id) \(featured)") { $0.update(id) { $0.featured = featured } }
    }

    nonisolated func delete(_ id: String) async throws -> AdminStaticPage { try await write("delete \(id)") { $0.remove(id) } }

    func resume() { pause = false; waiter?.resume(); waiter = nil }

    /// 書けたら、サーバーの一覧にも反映する（本物の読み直しと同じ）
    private func write(_ call: String, mirror: (inout AdminPhotoBook) -> Void) async throws -> AdminStaticPage {
        calls.append(call)
        if pause { await withCheckedContinuation { waiter = $0 } }
        if let writeError { throw writeError }
        if case .success(var book) = listResult { mirror(&book); listResult = .success(book) }
        return staticPage
    }
}
