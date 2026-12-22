import XCTest
@testable import JourneyPhoto

/// 自分のフォロー中を、一覧（50人）の外まで名前で探す（「新しいメッセージ」とフォロー中の一覧で同じ物・2026-12-22）
@MainActor
final class FollowingSearchTests: XCTestCase {

    private struct Down: Error {}

    private func profiles() throws -> [UserProfile] {
        try JSONDecoder.api.decode([UserProfile].self, from: Data("""
        [{"userId":"u-51","displayName":"mika_trip"},{"userId":"u-1","displayName":"mika"},{"userId":"stranger","displayName":"mika2"}]
        """.utf8))
    }

    /// 51人目から先のフォロー中の人が見つかる。一覧にいる人と、フォローしていない人は足さない
    func testFindsPeopleBeyondTheLoadedPage() async throws {
        let answer = try profiles()
        let search = FollowingSearch()
        var asked: [String] = []
        await search.run(" mika ", followingIds: ["u-1", "u-51"], listed: [FollowUser(id: "u-1", name: "mika", deleted: nil)],
                         me: "me", blocked: [], wait: 0) { asked.append($0); return answer }
        XCTAssertEqual(asked, ["mika"])
        XCTAssertEqual(search.beyond.map(\.id), ["u-51"])
        XCTAssertFalse(search.searching)
        XCTAssertFalse(search.failed)

        // 字を消したら、前の結果も消える
        await search.run("", followingIds: ["u-51"], listed: [], me: "me", blocked: [], wait: 0) { _ in
            XCTFail("空の語で通信した")
            return []
        }
        XCTAssertTrue(search.beyond.isEmpty)
    }

    /// ほかの人の一覧とフォロワー（全員の ID が無い）では、人の検索を呼ばない
    func testDoesNotAskWithoutEveryId() async {
        let search = FollowingSearch()
        await search.run("mika", followingIds: nil, listed: [], me: "me", blocked: [], wait: 0) { _ in
            XCTFail("探せない一覧で通信した")
            return []
        }
        XCTAssertFalse(search.searching)
    }

    /// 探せなかったときは「見つかりませんでした」と混ぜない。「もう一度」で鍵が変わる
    func testFailureIsNotNoMatch() async {
        let search = FollowingSearch()
        await search.run("mika", followingIds: ["u-51"], listed: [], me: "me", blocked: [], wait: 0) { _ in throw Down() }
        XCTAssertTrue(search.failed)
        let before = search.attempt
        search.retry()
        XCTAssertNotEqual(search.attempt, before)
    }

    /// 全員ではない一覧の1行（探している間も人数を言う）
    func testPartialLine() {
        XCTAssertEqual(FollowListView.partialLine(total: 120, loaded: 50, typing: false), "全120人のうち50人を表示しています")
        XCTAssertEqual(FollowListView.partialLine(total: 120, loaded: 50, typing: true), "全120人のうち50人の中から探しています")
    }
}
