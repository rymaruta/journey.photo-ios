import XCTest
@testable import JourneyPhoto

/// デザインの案 第10章「どこに何を置くか」（2026-11-12）の置き場。札の並び（`HomeTopCardArrangeTests`）・
/// 設定（`SettingsOutlineTests`）・≡（`V2HomeSearchNotificationsTests`）・QR（`ProfileQRTests`）の外の分
final class PlaceChapterTests: XCTestCase {

    // MARK: - マップ＝計画する

    /// 地図の下の行きたい場所の札は、行きたい場所があり、札が出ていないときだけ
    /// （2026-12-11 案4: 地図はいつも出ている。一覧はシートなので切り替えの条件は無くした）
    func testMapWishlistLinkRule() {
        XCTAssertTrue(MapWishlistLink.shows(wishCount: 3, hasPlans: false, cardShown: false))
        XCTAssertTrue(MapWishlistLink.shows(wishCount: 0, hasPlans: true, cardShown: false), "旅行プランがあるのに出ない（札 #874 の1）")
        XCTAssertFalse(MapWishlistLink.shows(wishCount: 0, hasPlans: false, cardShown: false), "どちらも無いのに出す")
        XCTAssertFalse(MapWishlistLink.shows(wishCount: 3, hasPlans: true, cardShown: true), "札と重なる")
        // 板 18b（2026-12-20）: 左の口は「行きたい場所 N」だけ（旅行プランは右の口の件数）
        XCTAssertEqual(MapWishlistLink.title(count: 6), L("行きたい場所 6", "Wishlist 6"))
        XCTAssertEqual(MapWishlistLink.wishAccessibility(count: 12), L("行きたい場所 12か所", "Wishlist, 12 places"))
    }

    /// 行きたい場所も旅行プランも無いと分かっている人には、地図を開くたびに通信させない
    func testMapReadsPlansOnlyWhenTheyMayExist() {
        XCTAssertTrue(MapWishlistLink.readsPlans(hasWishes: true, hasPlans: false, knownNone: true), "件数を出す札があるのに読まない")
        XCTAssertTrue(MapWishlistLink.readsPlans(hasWishes: false, hasPlans: false, knownNone: false), "一度も確かめていない")
        XCTAssertTrue(MapWishlistLink.readsPlans(hasWishes: false, hasPlans: true, knownNone: true), "消したあとも古い件数の札が残る")
        XCTAssertFalse(MapWishlistLink.readsPlans(hasWishes: false, hasPlans: false, knownNone: true))
    }

    /// 板 18b: 旅行プランの件数は**読めたときだけ数**。読んでいる間は骨組み、読めなかったら「—」（「0」と言い切らない）
    func testMapTripPlanCount() {
        XCTAssertEqual(MapWishlistLink.planCount(status: .loading, count: 0), .loading)
        XCTAssertEqual(MapWishlistLink.planCount(status: .loaded, count: 0), .known(0))
        XCTAssertEqual(MapWishlistLink.planCount(status: .loaded, count: 3), .known(3))
        XCTAssertEqual(MapWishlistLink.planCount(status: .failed, count: 0), .failed, "読めなかったのに数で出す")
        XCTAssertEqual(MapWishlistLink.planCountText(.known(3)), "3")
        XCTAssertEqual(MapWishlistLink.planCountText(.failed), "—", "読めなかったのに「0」と出す")
        // 骨組みは数と同じ1桁の幅（読み終えて数が出ても札の幅が跳ねない）
        XCTAssertEqual(MapWishlistLink.planCountText(.loading).count, MapWishlistLink.planCountText(.known(1)).count)
        XCTAssertEqual(MapWishlistLink.planAccessibility(.known(1)), L("旅行プラン 1件", "Trip plans, 1"))
        XCTAssertEqual(MapWishlistLink.planAccessibility(.failed), L("旅行プラン", "Trip plans"))
        XCTAssertFalse(MapWishlistLink.planAccessibility(.loading).contains("0"), "読んでいる間に件数を読み上げる")
    }
}
