import XCTest
@testable import JourneyPhoto

/// 観光スポットの一覧の行の「行きたい」の旗（2026-12-22）
final class SpotWishFlagTests: XCTestCase {

    /// 当たりは 44 のまま、旗の見た目の右端が行の中身の右端にそろう
    func testFlagLinesUpWithRowEdge() {
        XCTAssertEqual(SpotWishFlag.slack * 2 + SpotWishFlag.symbolWidth, 44)
        XCTAssertEqual(SpotWishFlag.reserved + SpotWishFlag.slack, 44, "空けた幅と張り出しを足すと、ちょうど当たりの幅")
    }
}
