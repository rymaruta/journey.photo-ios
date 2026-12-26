import XCTest
@testable import JourneyPhoto

/// フォローの一覧が0人の画面（2026-12-26・`FollowListEmpty`）。自分の一覧だけ、次の一手を1つ出す
final class FollowListEmptyTests: XCTestCase {

    private func empty(_ kind: FollowListView.Kind, mine: Bool = true, profile: Bool = true) -> FollowListEmpty {
        .of(kind, isMine: mine, hasProfile: profile)
    }

    func testOwnListsOfferOneNextStep() {
        XCTAssertEqual(empty(.following), .myFollowing)
        XCTAssertEqual(empty(.following).actionTitle, "写真を見に行く")
        XCTAssertEqual(empty(.followers), .myFollowers(canSend: true))
        XCTAssertEqual(empty(.followers).actionTitle, "プロフィールを送る")
        for state in [empty(.following), empty(.followers)] {
            XCTAssertNotNil(state.title)
            XCTAssertNotNil(state.identifier)
        }
    }

    /// ほかの人の0人には、見る人にできることが無い。今までどおり一言だけ
    func testOthersListsHaveNoButton() {
        for kind in FollowListView.Kind.order {
            XCTAssertEqual(empty(kind, mine: false), .theirs)
            XCTAssertNil(empty(kind, mine: false).actionTitle)
            XCTAssertEqual(empty(kind, mine: false).message, "まだいません")
        }
    }

    /// 自分のプロフィールを読めていない: 押しても何も出ないボタンと、それを勧める文を出さない
    func testNoSendButtonWithoutProfile() {
        XCTAssertNil(empty(.followers, profile: false).actionTitle)
        XCTAssertEqual(empty(.followers, profile: false).message, "フォロワーはまだいません")
        XCTAssertNotNil(empty(.following, profile: false).actionTitle, "ホームへ行くのにプロフィールは要らない")
    }

    /// ホームでだれかをフォローして戻った: 「まだだれもフォローしていません」を残さず読み直す
    func testStaleOnlyAfterFollowingSomeone() {
        XCTAssertTrue(FollowListEmpty.isStale(isMine: true, total: 0, myFollowing: ["a"]))
        XCTAssertFalse(FollowListEmpty.isStale(isMine: true, total: 0, myFollowing: []), "0人のまま戻るたびに読み直す")
        XCTAssertFalse(FollowListEmpty.isStale(isMine: true, total: 0, myFollowing: nil), "分からないのに読み直す")
        XCTAssertFalse(FollowListEmpty.isStale(isMine: true, total: nil, myFollowing: ["a"]), "読めていない一覧を0人と見ている")
        XCTAssertFalse(FollowListEmpty.isStale(isMine: true, total: 1, myFollowing: ["a"]))
        XCTAssertFalse(FollowListEmpty.isStale(isMine: false, total: 0, myFollowing: ["a"]), "ほかの人の0人で読み直す")
    }
}
