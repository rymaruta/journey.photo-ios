import XCTest
@testable import JourneyPhoto

/// 大きな文字のときの並べ方（案8・板 P120LargeText）
final class LargeTextLayoutTests: XCTestCase {

    func testNamesWrapToTwoLinesOnlyAtAccessibilitySizes() {
        XCTAssertEqual(LargeTextLayout.nameLines(isAccessibilitySize: false), 1)
        XCTAssertEqual(LargeTextLayout.nameLines(isAccessibilitySize: true), 2)
    }
}
