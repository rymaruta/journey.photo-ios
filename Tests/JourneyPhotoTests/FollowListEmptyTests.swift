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

    /// 一覧の側の取得が失敗しても、マイページで読めているプロフィールで「プロフィールを送る」を出す。新しく読めたらそちら
    func testSendsTheProfileMyPageAlreadyHas() throws {
        func profile(_ name: String) throws -> UserProfile {
            try JSONDecoder.api.decode(UserProfile.self, from: Data(#"{"userId":"me","displayName":"\#(name)"}"#.utf8))
        }
        let known = try profile("前"), loaded = try profile("今")
        XCTAssertEqual(FollowListView.profileToSend(loaded: nil, known: known)?.displayName, "前")
        XCTAssertEqual(FollowListView.profileToSend(loaded: loaded, known: known)?.displayName, "今")
        XCTAssertNil(FollowListView.profileToSend(loaded: nil, known: nil))
    }

    /// 0人の一覧のまま、だれかをフォローした（この一覧の札、QR で読み取った人、ホームから戻った）: 残さず読み直す
    func testReloadsOnlyAfterFollowingSomeone() {
        func reloads(mine: Bool = true, total: Int? = 0, _ old: Set<String>?, _ new: Set<String>?) -> Bool {
            FollowListEmpty.reloads(isMine: mine, total: total, from: old, to: new)
        }
        XCTAssertTrue(reloads([], ["a"]), "フォローしたのに「まだだれも…」が残る")
        XCTAssertTrue(reloads(nil, ["a"]))
        XCTAssertFalse(reloads(["a"], []), "0人に戻っただけで読み直す")
        XCTAssertFalse(reloads([], nil), "分からないのに読み直す")
        XCTAssertFalse(reloads(total: nil, [], ["a"]), "読めていない一覧を0人と見ている")
        XCTAssertFalse(reloads(total: 1, [], ["a"]))
        XCTAssertFalse(reloads(mine: false, [], ["a"]), "ほかの人の0人で読み直す")
    }

    /// 一覧がフォローに追いつかず、読み直しても0人と返り続ける: 読み直しは1回で止まる
    func testReloadDoesNotRepeatWhenListLags() {
        var following: Set<String>? = []
        var loads = 0
        /// 画面と同じ: フォロー中の人を書くと見直し、要れば一覧を読む。読むとフォロー中の人もまた書く
        func write(_ next: Set<String>) {
            let old = following
            following = next
            guard loads < 10, FollowListEmpty.reloads(isMine: true, total: 0, from: old, to: next) else { return }
            loads += 1
            write(["a"])
        }
        write(["a"])
        XCTAssertEqual(loads, 1, "読み直しが続く")
    }
}
