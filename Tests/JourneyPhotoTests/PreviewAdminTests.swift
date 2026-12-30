import XCTest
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
}
