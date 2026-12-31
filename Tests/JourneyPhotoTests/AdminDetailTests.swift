import XCTest
@testable import JourneyPhoto

/// 管理画面の1枚の画面に出す、説明、タグ、「初めての投稿」（2026-12-30）。名前は見本の架空のもの
@MainActor
final class AdminDetailTests: XCTestCase {

    private func book(_ rows: [String]) throws -> AdminPhotoBook {
        let list = try JSONDecoder().decode(LenientPhotoList.self, from: Data("[\(rows.joined(separator: ","))]".utf8))
        return AdminPhotoBook(photos: list.photos, dropped: list.dropped)
    }

    private func row(_ id: String, _ owner: String?, at: String?, extra: String = "") -> String {
        let user = owner.map { #","userId":"\#($0)""# } ?? ""
        let created = at.map { #","createdAt":"\#($0)""# } ?? ""
        return #"{"id":"\#(id)","src":"https://cdn.example.test/\#(id).jpg"\#(user)\#(created)\#(extra)}"#
    }

    func testFirstPostIsTheOldestPhotoOfEachPerson() throws {
        let book = try book([
            row("a2", "u1", at: "2026-12-18T00:00:00.000Z"),
            row("a1", "u1", at: "2026-12-10T00:00:00.000Z"),
            row("b1", "u2", at: "2026-12-17T00:00:00.000Z"),
        ])
        XCTAssertEqual(book.firstPostIds, ["a1", "b1"])
    }

    func testFirstPostCountsDraftsAndRestrictedPhotosAsEarlierPosts() throws {
        let book = try book([
            row("pub", "u1", at: "2026-12-18T00:00:00.000Z"),
            row("draft", "u1", at: "2026-12-10T00:00:00.000Z", extra: #","published":false"#),
            row("pub2", "u2", at: "2026-12-18T00:00:00.000Z"),
            row("friends", "u2", at: "2026-12-11T00:00:00.000Z", extra: #","audience":"followers""#),
        ])
        XCTAssertFalse(book.firstPostIds.contains("pub"), "先に下書きがある人の2枚目を「初めて」にしている")
        XCTAssertFalse(book.firstPostIds.contains("pub2"), "先に範囲を絞った投稿がある人の2枚目を「初めて」にしている")
    }

    func testFirstPostCoversTheWholeGroupedPost() throws {
        let book = try book([
            row("g1", "u1", at: "2026-12-10T00:00:00.000Z", extra: #","groupId":"g""#),
            row("g2", "u1", at: "2026-12-10T00:00:01.000Z", extra: #","groupId":"g""#),
            row("later", "u1", at: "2026-12-11T00:00:00.000Z"),
        ])
        XCTAssertEqual(book.firstPostIds, ["g1", "g2"], "まとめて載せた1つの投稿は、全部の写真に印が付く")
    }

    func testFirstPostIsNotClaimedWhenItCannotBeKnown() throws {
        let book = try book([
            row("x", nil, at: "2026-12-10T00:00:00.000Z"),
            row("y1", "u1", at: nil),
            row("y2", "u1", at: "2026-12-10T00:00:00.000Z"),
        ])
        XCTAssertEqual(book.firstPostIds, [], "持ち主や投稿の時刻が分からないのに「初めて」と言っている")
    }

    func testRemovingTheFirstPhotoDoesNotPromoteTheSecond() async throws {
        let fake = FakeAdminService(listResult: .success(try book([
            row("a1", "u1", at: "2026-12-10T00:00:00.000Z"), row("a2", "u1", at: "2026-12-18T00:00:00.000Z"),
        ])))
        let defaults = UserDefaults(suiteName: "admin.detail.\(UUID().uuidString)")!
        let model = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "t"),
                                     deleteWait: .milliseconds(5))
        XCTAssertFalse(model.isFirstPost("a1"), "読む前に「初めて」と言っている")
        await model.load()
        XCTAssertTrue(model.isFirstPost("a1"))
        await model.confirmDelete("a1")
        await model.flushDeletes()
        XCTAssertNil(model.row("a1"), "下ごしらえ")
        XCTAssertFalse(model.isFirstPost("a2"))
    }

    func testDescriptionAndTagsAreShownAsPlainTextAndAbsentWhenEmpty() throws {
        let rows = try book([
            row("a", "u1", at: "2026-12-10T00:00:00.000Z",
                extra: ##","description":{"ja":["1段落目 [開く](https://evil.example.test)","2段落目"]},"tags":["夕焼け","#夕焼け","海"]"##),
            row("b", "u1", at: "2026-12-09T00:00:00.000Z", extra: #","description":{"ja":["  "]},"tags":[]"#),
        ]).rows
        XCTAssertEqual(AdminPhotoText.description(rows[0].photo), "1段落目 [開く](https://evil.example.test)\n2段落目")
        XCTAssertEqual(AdminPhotoText.tags(rows[0].photo), "#夕焼け  #海", "同じ字のタグを2度並べている")
        XCTAssertNil(AdminPhotoText.description(rows[1].photo))
        XCTAssertNil(AdminPhotoText.tags(rows[1].photo))
    }
}
