import XCTest
@testable import JourneyPhoto

/// `.equatable()` の `==` が「違う」と答えたとき、どの値が違ったかの名前（`PerfChangeLog.differences`・2026-11-28 札 #594）
final class PerfInputDifferencesTests: XCTestCase {

    private struct Inner: Equatable { let likes: Int; let title: String }
    private struct Inputs: Equatable { let photo: Inner; let large: Bool; let siblings: [Int] }
    private struct Described: Equatable, CustomDebugStringConvertible, CustomStringConvertible {
        nonisolated(unsafe) static var count = 0
        let n: Int
        var debugDescription: String { Self.count += 1; return "\(n)" }
        var description: String { debugDescription }
    }
    private struct Big: Equatable { let items: [Described]; let flag: Bool }

    func testNamesTheFieldsThatDiffer() {
        let base = Inputs(photo: Inner(likes: 1, title: "a"), large: false, siblings: [1])
        XCTAssertEqual(PerfChangeLog.differences(base, base, depth: 1), [])
        XCTAssertEqual(PerfChangeLog.differences(base, Inputs(photo: Inner(likes: 2, title: "a"), large: false, siblings: [1]), depth: 1),
                       ["photo.likes"], "写真の中の違う値まで名前にしない")
        XCTAssertEqual(PerfChangeLog.differences(base, Inputs(photo: Inner(likes: 1, title: "a"), large: true, siblings: [1, 2]), depth: 1),
                       ["large", "siblings.count"])
        XCTAssertEqual(PerfChangeLog.differences(base, Inputs(photo: Inner(likes: 2, title: "a"), large: false, siblings: [1]), depth: 0),
                       ["photo"])
        // 同じ数の並びは中へ入らず、名前1つ
        XCTAssertEqual(PerfChangeLog.differences(Inputs(photo: Inner(likes: 1, title: "a"), large: false, siblings: [1, 2, 3]),
                                                 Inputs(photo: Inner(likes: 1, title: "a"), large: false, siblings: [9, 8, 7]), depth: 1),
                       ["siblings"])
    }

    /// 🔴 値を文字にしない（前は `String(reflecting:)` で、数百枚の写真の並びを1枚ずつ文字にしていた）。
    /// 文字にされた回数を数える要素で確かめる
    func testValuesAreNotDescribed() {
        Described.count = 0
        let before = Big(items: (0..<500).map { Described(n: $0) }, flag: false)
        var items = before.items
        items[0] = Described(n: -1)
        XCTAssertEqual(PerfChangeLog.differences(before, Big(items: items, flag: true), depth: 1), ["items", "flag"])
        XCTAssertEqual(Described.count, 0, "比べるために値を文字にしている")
    }
}
