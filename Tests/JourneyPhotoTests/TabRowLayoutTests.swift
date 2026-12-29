import XCTest
@testable import JourneyPhoto

/// マイページのタブの並べ方（板 05c の flex-grow）
final class TabRowLayoutTests: XCTestCase {

    /// 入るなら、どの札も中身の幅以上（長い名前が切れない）で、余りは等分
    func testFitsGivesEachAtLeastItsIdealWidth() {
        let ideals: [CGFloat] = [47, 73, 99, 86]
        let widths = TabRowLayout.widths(ideals: ideals, available: 343)
        XCTAssertEqual(widths.reduce(0, +), 343, accuracy: 0.001)
        for (width, ideal) in zip(widths, ideals) {
            XCTAssertGreaterThanOrEqual(width, ideal, "等分だと「行きたい場所」(99) が 86 に押し込まれた")
        }
    }

    /// 入らなければ中身の比で縮める（長い名前ほど広い）
    func testOverflowShrinksProportionally() {
        let widths = TabRowLayout.widths(ideals: [50, 100], available: 120)
        XCTAssertEqual(widths[0], 40, accuracy: 0.001)
        XCTAssertEqual(widths[1], 80, accuracy: 0.001)
    }

    /// 入らないときも、短い札は下限の幅を残す（押す所が細くならない）。残りを長い札が比で分ける
    func testOverflowKeepsTheMinimum() {
        // 幅 390、文字の大きさ xxxLarge の「くわしく」の6つの札
        let ideals: [CGFloat] = [94, 73, 31, 52, 52, 94]
        let widths = TabRowLayout.widths(ideals: ideals, available: 382, minimum: 44)
        XCTAssertEqual(widths.reduce(0, +), 382, accuracy: 0.001)
        XCTAssertEqual(widths[2], 44, accuracy: 0.001)
        XCTAssertEqual(widths[0] / widths[1], 94.0 / 73, accuracy: 0.001)
        // 比で縮めた後に下限を割る札も留める
        let narrow = TabRowLayout.widths(ideals: ideals, available: 312, minimum: 44)
        XCTAssertEqual(narrow.reduce(0, +), 312, accuracy: 0.001)
        XCTAssertTrue(narrow.allSatisfy { $0 >= 43.999 }, "\(narrow)")
        // 全部を下限にしても入らなければ等分
        XCTAssertEqual(TabRowLayout.widths(ideals: [10, 90], available: 60, minimum: 44), [30, 30])
    }

    func testEmpty() {
        XCTAssertEqual(TabRowLayout.widths(ideals: [], available: 100), [])
    }
}
