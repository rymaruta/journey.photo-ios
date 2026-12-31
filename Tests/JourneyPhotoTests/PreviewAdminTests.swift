import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 管理画面の UI テストの見本（`-JPPreviewAdmin`・2026-12-30）。形が本物の型で読めることと、頼んでいない回は答えないこと
@MainActor
final class PreviewAdminTests: XCTestCase {

    private static let now = ServerDate.parse("2026-12-18T03:00:00Z")!

    private func get(_ route: [String], admin: Bool = true, method: String = "GET") async -> PreviewBackend.Reply {
        await PreviewBackend.reply(method: method, route: route, body: nil, userId: "me", now: Self.now,
                                   store: PreviewBackend.Store(), admin: admin,
                                   publicFeed: {
                                       (0..<6).map { ["id": "p\($0)", "src": "https://cdn.example.test/\($0).jpg",
                                                      "userId": $0 == 0 ? "me" : "someone-\($0)", "displayName": "名前"] }
                                   }, publicLikes: { _ in nil })
    }

    func testPhotosGiveThreeToReviewAndOneOfMine() async throws {
        let answer = await get(["prod", "admin", "photos"])
        let list = try JSONDecoder().decode(LenientPhotoList.self, from: answer.body)
        XCTAssertEqual(list.dropped, 0)
        var book = AdminPhotoBook(photos: list.photos)
        book.markOwn("me")
        let context = AdminFilterContext(now: Self.now, review: .initial(now: Self.now))
        let pending = book.rows(for: .pending, context)
        XCTAssertEqual(pending.count, 3)
        XCTAssertEqual(book.rows.count, 6)
        let hidden = book.rows(for: .drafts, context)
        XCTAssertEqual(hidden.map(\.hiddenByAdmin), [true, false], "運営の印のある写真と、無い写真が1枚ずつ")
        let first = try XCTUnwrap(pending.first)
        XCTAssertTrue(book.firstPostIds.contains(first.id))
        XCTAssertNotNil(AdminPhotoText.description(first.photo))
        XCTAssertNotNil(AdminPhotoText.tags(first.photo))
    }

    func testMyNewestPhotoIsHiddenByTheOperator() async throws {
        let list = try JSONDecoder().decode(LenientPhotoList.self, from: await get(["user", "photos"]).body)
        XCTAssertEqual(list.photos.map(\.isHiddenByAdmin), [true])
    }

    func testInboxAndUsageAreReadByTheRealTypes() async throws {
        let reports = try JSONDecoder().decode(AdminInboxPage<AdminReportItem>.self, from: await get(["user", "admin", "reports"]).body)
        XCTAssertEqual(reports.items.count, 2)
        let feedback = try JSONDecoder().decode(AdminInboxPage<AdminFeedbackItem>.self, from: await get(["user", "admin", "feedback"]).body)
        XCTAssertEqual(feedback.items.filter(\.wantsReply).count, 1)
        XCTAssertTrue((reports.items.map(\.arrival) + feedback.items.map(\.arrival)).allSatisfy { $0.at != nil })
        let usage = try JSONDecoder().decode(AdminAiUsage.self, from: await get(["user", "admin", "ai-usage"]).body)
        XCTAssertEqual(AdminTodoModel.alert(usage.thisMonth).value??.level, .near)
    }

    func testAnswersNothingUnlessAskedAndNeverWrites() async {
        let off = await get(["user", "admin", "reports"], admin: false)
        XCTAssertEqual(off.status, 503)
        let write = await get(["user", "admin", "reports"], method: "DELETE")
        XCTAssertEqual(write.status, 503)
        XCTAssertFalse(PreviewSession.admin, "頼んでいないのに管理者になっている")
    }

    // MARK: - 画面の model まで（UI テストと同じ起動の引数で）

    private static let args = [PreviewSession.defaultsKey: "me", PreviewSession.localBackendKey: "YES", PreviewSession.adminKey: "YES",
                               "admin.inbox.v1.reports.me": "", "admin.inbox.v1.feedback.me": ""]

    /// 見本の答えを通信に置いて、本物の口（`APIClient`）を作る。日付は今から作る（画面の「前に見た所」は今日から数える）
    private func sampleAPI(_ routes: [[String]]) async -> APIClient {
        StubProtocol.reset()
        for route in routes {
            let answer = await PreviewBackend.reply(method: "GET", route: route, body: nil, userId: PreviewSession.userId,
                                                    store: PreviewBackend.Store(), admin: PreviewSession.admin,
                                                    publicFeed: { (0..<6).map { ["id": "p\($0)", "src": "https://cdn.example.test/\($0).jpg",
                                                                                 "userId": $0 % 2 == 0 ? "me" : "other"] } },
                                                    publicLikes: { _ in nil })
            StubProtocol.respond(path: "/" + route.joined(separator: "/"), status: answer.status,
                                 body: String(decoding: answer.body, as: UTF8.self))
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                         session: URLSession(configuration: config))
    }

    private func setArgs() {
        for (key, value) in Self.args { UserDefaults.standard.set(value, forKey: key) }
        let keys = Array(Self.args.keys) + ["admin.review.v1.me"]
        addTeardownBlock { for key in keys { UserDefaults.standard.removeObject(forKey: key) } }
    }

    /// 「今日やること」に、写真3枚、通報2件、返信を希望するご意見、AI の費用が並ぶ
    func testTodayBoardHasEveryCardOnTheSampleLaunch() async throws {
        setArgs()
        XCTAssertTrue(PreviewSession.admin)
        let api = await sampleAPI([["admin", "photos"], ["user", "admin", "reports"], ["user", "admin", "feedback"],
                                   ["user", "admin", "ai-usage"]])
        let store = AdminDeviceStore(userId: "me")
        let photos = AdminPhotosModel(service: AdminPhotoService(api: api), store: store, me: "me")
        let todo = AdminTodoModel(inbox: AdminInboxService(api: api), usage: AdminAiUsageService(api: api), store: store)
        XCTAssertNil(AdminTodoItem.board(phase: photos.phase, summary: photos.summary, todo: todo), "読む前は骨組み")
        await photos.load()
        await todo.load()
        let board = try XCTUnwrap(AdminTodoItem.board(phase: photos.phase, summary: photos.summary, todo: todo),
                                  "骨組みのまま: \(photos.phase) \(todo.reports) \(todo.feedback) \(todo.ai)")
        XCTAssertEqual(board.failed, [])
        XCTAssertEqual(board.items.map(\.identifier), ["admin.todo.pending", "admin.todo.reports", "admin.todo.feedback", "admin.todo.ai"])
        XCTAssertEqual(board.items.map(\.number), ["3", "2", "3", "83%"])
        XCTAssertTrue(board.items[2].detail.contains("1件は返信を希望"))
        XCTAssertEqual(photos.summary?.drafts, 2)
        XCTAssertEqual(photos.summary?.published, 4)
    }

    /// マイページは公開の一覧ではなく自分の一覧（`/user/photos`）を読む。先頭は運営が非公開にした写真で、
    /// 編集の画面がその印から理由の1行を出せる（前は公開の一覧を読み、印のある写真がどこにも無かった）
    func testMyPageStartsWithTheHiddenPhotoOnTheSampleLaunch() async throws {
        setArgs()
        let api = await sampleAPI([["user", "photos"]])
        StubProtocol.respond(path: "/profile/me", status: 200, body: #"{"userId":"me","pinnedPhotoIds":["p4"]}"#)
        let gallery = PublicGalleryService(url: URL(string: "https://site.example.test/none.json")!, session: .shared,
                                           snapshot: PhotoSnapshotStore(fileName: UUID().uuidString))
        let model = MyPageViewModel(api: api, gallery: gallery)
        await model.load(for: "me")
        XCTAssertEqual(model.photos.map(\.id), ["p0", "p2", "p4"])
        let first = try XCTUnwrap(model.photos.first)
        XCTAssertTrue(EditPhotoChanges.Fields(opening: first).hiddenByOperator, "編集の画面に理由の1行が出ない")
    }
}
