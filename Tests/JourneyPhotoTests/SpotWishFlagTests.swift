import XCTest
@testable import JourneyPhoto

/// 観光スポットの一覧の行の「行きたい」の旗（2026-12-22）
final class SpotWishFlagTests: XCTestCase {

    /// 当たりは 44 のまま、旗の見た目の右端が行の中身の右端にそろう
    func testFlagLinesUpWithRowEdge() {
        XCTAssertEqual(SpotWishFlag.slack * 2 + SpotWishFlag.symbolWidth, 44)
        XCTAssertEqual(SpotWishFlag.reserved + SpotWishFlag.slack, 44, "空けた幅と張り出しを足すと、ちょうど当たりの幅")
    }

    /// 行の部品は旗の場所だけを空けるので、使う画面は必ず旗を重ねる（忘れると右がただ空く）。
    /// `NavigationLink` のラベル（行の部品のすぐ外）ではなく、`.buttonStyle(.plain)` を付けたリンクの外に付ける
    func testEveryRowGetsAFlagOutsideTheLink() throws {
        for (path, rows) in [("Features/Search/PlaceSpotListView.swift", 1),
                             ("Features/Spots/OfficialSpotIndexView.swift", 1),
                             ("Features/Map/MapListSheet.swift", 2),
                             ("Features/Search/SearchView.swift", 2)] {
            let code = try AppSources.code("Sources/JourneyPhoto/" + path)
            let parts = code.components(separatedBy: ".spotWishFlag(")
            XCTAssertEqual(parts.count - 1, rows, path)
            for before in parts.dropLast() {
                XCTAssertTrue(before.suffix(220).contains(".buttonStyle(.plain)"), "\(path): 旗がリンクの中にある")
            }
        }
    }
}
