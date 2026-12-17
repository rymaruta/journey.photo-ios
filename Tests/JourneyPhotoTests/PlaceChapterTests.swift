import XCTest
@testable import JourneyPhoto

/// デザインの案 第10章「どこに何を置くか」（2026-11-12）の置き場。札の並び（`HomeTopCardArrangeTests`）・
/// 設定（`SettingsOutlineTests`）・≡（`V2HomeSearchNotificationsTests`）・QR（`ProfileQRTests`）の外の分
final class PlaceChapterTests: XCTestCase {

    // MARK: - マップ＝計画する

    /// 地図の下の「行きたい場所 N · 旅行プランを作る」は、行きたい場所があり、札が出ていないときだけ
    /// （2026-12-11 案4: 地図はいつも出ている。一覧はシートなので切り替えの条件は無くした）
    func testMapWishlistLinkRule() {
        XCTAssertTrue(MapWishlistLink.shows(wishCount: 3, cardShown: false))
        XCTAssertFalse(MapWishlistLink.shows(wishCount: 0, cardShown: false), "行きたい場所が無いのに出す")
        XCTAssertFalse(MapWishlistLink.shows(wishCount: 3, cardShown: true), "札と重なる")
        XCTAssertEqual(MapWishlistLink.title(count: 6), L("行きたい場所 6\u{2002}旅行プランを作る", "Wishlist 6 · Plan a trip"))
    }
}
