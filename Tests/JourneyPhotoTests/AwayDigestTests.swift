import XCTest
@testable import JourneyPhoto

/// 留守の間に届いたもの（頁32 下の案5・`AwayDigest`）。
///
/// 守るのは次の4つ:
/// 1. 数えるのはサーバーが未読と数えた行（新しい順の先頭 `unread` 件）だけ
/// 2. 受信箱に入ったストーリーの返信と、ブロックした人の行は数えない
/// 3. いいね、コメント、フォローがどれも無ければ出さない。顔は新しい順に3人まで、同じ人は1回
/// 4. 同じ未読で2回出さない（人ごとに覚える）。UI テストの引数では出さない
final class AwayDigestTests: XCTestCase {

    private func row(_ type: String, by: String, t: String, extra: String = "") throws -> AppNotification {
        let json = "{\"type\":\"\(type)\",\"t\":\"\(t)\",\"byId\":\"\(by)\",\"byName\":\"\(by)\"\(extra)}"
        return try JSONDecoder.api.decode(AppNotification.self, from: Data(json.utf8))
    }

    func testCountsOnlyUnreadRowsByKind() throws {
        let items = [
            try row("like", by: "a", t: "2026-12-19T10:00:00Z", extra: ",\"photoId\":\"p1\""),
            try row("comment", by: "b", t: "2026-12-19T09:00:00Z", extra: ",\"photoId\":\"p1\""),
            try row("commentmention", by: "c", t: "2026-12-19T08:00:00Z", extra: ",\"photoId\":\"p2\""),
            try row("follow", by: "d", t: "2026-12-19T07:00:00Z"),
            try row("like", by: "e", t: "2026-12-18T07:00:00Z", extra: ",\"photoId\":\"p3\""),
        ]
        let digest = try XCTUnwrap(AwayDigest.make(items: items, unread: 4))
        XCTAssertEqual(digest.likes, 1, "読んだあとのいいね（5件目）は数えない")
        XCTAssertEqual(digest.comments, 2, "コメントで呼ばれたのもコメントに数える")
        XCTAssertEqual(digest.follows, 1)
        XCTAssertEqual(digest.faces.map(\.id), ["a", "b", "c"], "顔は新しい順に3人まで")
        XCTAssertEqual(digest.newestId, items[0].id)
        XCTAssertEqual(digest.parts.map(\.kind), [.like, .comment, .follow])
    }

    func testSkipsMessagesBlockedAndOtherKinds() throws {
        let items = [
            try row("storyreply", by: "a", t: "2026-12-19T10:00:00Z", extra: ",\"dmConvId\":\"c1\""),
            try row("like", by: "blocked", t: "2026-12-19T09:00:00Z", extra: ",\"photoId\":\"p1\""),
            try row("badge", by: "", t: "2026-12-19T08:00:00Z", extra: ",\"key\":\"prefectures\",\"tier\":1"),
        ]
        XCTAssertNil(AwayDigest.make(items: items, unread: 3, blocked: ["blocked"]),
                     "受信箱の返信、ブロックした人、メダルだけなら札は出さない")
        XCTAssertNil(AwayDigest.make(items: items, unread: 0), "未読が無ければ出さない")
    }

    func testSamePersonShowsOneFaceAndZeroPartsAreHidden() throws {
        let items = [
            try row("like", by: "a", t: "2026-12-19T10:00:00Z", extra: ",\"photoId\":\"p1\""),
            try row("like", by: "a", t: "2026-12-19T09:00:00Z", extra: ",\"photoId\":\"p2\""),
        ]
        let digest = try XCTUnwrap(AwayDigest.make(items: items, unread: 2))
        XCTAssertEqual(digest.faces.map(\.id), ["a"])
        XCTAssertEqual(digest.parts.map(\.count), [2], "0 のコメントとフォローは並べない")
        XCTAssertFalse(AwayDigestText.spoken(digest).contains("・"), "中黒で区切らない")
    }

    func testMemoryShowsOncePerUnreadAndPerUser() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "AwayDigestTests"))
        defaults.removePersistentDomain(forName: "AwayDigestTests")
        defer { defaults.removePersistentDomain(forName: "AwayDigestTests") }
        let memory = AwayDigestMemory(defaults: defaults)
        let first = try XCTUnwrap(AwayDigest.make(items: [try row("follow", by: "a", t: "2026-12-19T10:00:00Z")], unread: 1))
        XCTAssertTrue(memory.isNew(first, for: "u1"))
        memory.markShown(first, for: "u1")
        XCTAssertFalse(memory.isNew(first, for: "u1"), "同じ未読で2回出さない")
        XCTAssertTrue(memory.isNew(first, for: "u2"), "人ごとに覚える")
        let next = try XCTUnwrap(AwayDigest.make(items: [try row("follow", by: "b", t: "2026-12-19T11:00:00Z")], unread: 1))
        XCTAssertTrue(memory.isNew(next, for: "u1"), "新しい未読が来たらまた出す")
    }

    func testGateIsOffForUITests() {
        XCTAssertFalse(AwayDigestGate.enabled(arguments: ["app", "-JPNoAwayDigest", "YES"]))
        XCTAssertTrue(AwayDigestGate.enabled(arguments: ["app"]))
    }
}
