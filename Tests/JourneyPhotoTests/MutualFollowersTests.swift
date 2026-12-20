import XCTest
@testable import JourneyPhoto

/// 人のページの共通のフォロー（2026-12-19 板「最高の案」の案8）
final class MutualFollowersTests: XCTestCase {

    private func user(_ id: String, _ name: String? = nil, deleted: Bool? = nil) -> FollowUser {
        FollowUser(id: id, name: name ?? id, deleted: deleted)
    }

    /// 相手のフォロワーのうち、自分がフォローしている人だけ。並びは相手のフォロワーの順
    func testIntersectsInFollowerOrder() throws {
        let summary = try XCTUnwrap(MutualFollowers.summary(
            followers: [user("a"), user("x"), user("b"), user("c")], total: 4,
            myFollowing: ["c", "a", "b", "z"], me: "me"))
        XCTAssertEqual(summary.people.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(summary.named.map(\.id), ["a", "b"])
        XCTAssertEqual(summary.others, 1)
        XCTAssertFalse(summary.partial)
    }

    /// 自分、退会した人、ブロックの関係の人、重複は入れない。0人なら行ごと出さない
    func testDropsSelfDeletedHiddenAndEmpty() {
        let summary = MutualFollowers.summary(
            followers: [user("me"), user("gone", deleted: true), user("blocked"), user("a"), user("a")], total: 5,
            myFollowing: ["me", "gone", "blocked", "a"], me: "me", hidden: ["blocked"])
        XCTAssertEqual(summary?.people.map(\.id), ["a"])
        XCTAssertNil(MutualFollowers.summary(followers: [user("x")], total: 1, myFollowing: ["a"], me: "me"))
        XCTAssertNil(MutualFollowers.summary(followers: [user("a")], total: 1, myFollowing: ["a"], me: nil))
    }

    /// 板 40p の文。名前は2人まで、残りは「ほか N人」
    func testLineFollowsTheBoard() throws {
        let three = try XCTUnwrap(MutualFollowers.summary(
            followers: [user("1", "haru_photo"), user("2", "tabi_kumo"), user("3", "mio")], total: 3,
            myFollowing: ["1", "2", "3"], me: "me"))
        XCTAssertEqual(MutualFollowers.line(three),
                       L("haru_photo、tabi_kumo ほか1人がフォローしています",
                         "haru_photo, tabi_kumo and 1 other follow this account"))
        // 名前の切れ目だけ白の太字にする
        XCTAssertEqual(MutualFollowers.segments(three).filter(\.isName).map(\.text), ["haru_photo", "tabi_kumo"])

        let one = try XCTUnwrap(MutualFollowers.summary(followers: [user("1", "haru_photo")], total: 1,
                                                        myFollowing: ["1"], me: "me"))
        XCTAssertEqual(MutualFollowers.line(one), L("haru_photo がフォローしています", "haru_photo follows this account"))
    }

    /// 🔴 **相手のフォロワーを全部は見ていないとき（サーバーが50人で切った）は、人数を言い切らない**
    func testPartialListDoesNotClaimAnExactCount() throws {
        let partial = try XCTUnwrap(MutualFollowers.summary(
            followers: [user("1", "a"), user("2", "b"), user("3", "c")], total: 318,
            myFollowing: ["1", "2", "3"], me: "me"))
        XCTAssertTrue(partial.partial)
        XCTAssertEqual(MutualFollowers.line(partial),
                       L("a、b ほか1人以上がフォローしています", "a, b and 1+ others follow this account"))
        XCTAssertTrue(MutualFollowers.accessibilityLabel(partial).contains(L("3人以上", "3+ people")))
    }
}
