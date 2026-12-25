import XCTest

/// 空の絵の見分け（`BlankDrawing`・札 #817）の確かめ。`ImageRenderer` を使わないので Linux でも流れる
final class BlankDrawingTests: XCTestCase {
    private let blank = [UInt8](repeating: 0, count: 8)
    private let size = CGSize(width: 2, height: 1)

    /// 描く関数が呼ばれなかった回（大きさも無い）のあとも作り直し、描けた絵を返す
    func testRetriesUntilSomethingIsDrawn() throws {
        var results = [BlankDrawing.Drawn(rgba: blank, size: nil), .init(rgba: blank, size: size),
                       .init(rgba: [0, 0, 0, 0, 9, 9, 9, 255], size: size)]
        let drawn = try BlankDrawing.retry { results.removeFirst() }
        XCTAssertEqual(drawn.rgba, [0, 0, 0, 0, 9, 9, 9, 255])
        XCTAssertEqual(drawn.size, size)
        XCTAssertTrue(results.isEmpty)
    }

    /// 3回とも空なら、通さずに理由を付けて投げる
    func testThrowsWithReasonsWhenEveryDrawingIsBlank() {
        var calls = 0
        XCTAssertThrowsError(try BlankDrawing.retry {
            calls += 1
            return BlankDrawing.Drawn(rgba: blank, size: calls == 1 ? nil : size)
        }) { error in
            let text = String(describing: error)
            XCTAssertTrue(text.contains("1 回目は描く関数が呼ばれなかった"), text)
            XCTAssertTrue(text.contains("3 回目は 2×1 で描く関数が呼ばれたが"), text)
        }
        XCTAssertEqual(calls, 3)
    }

    /// 1 点でも描けていれば（黒でも）作り直さず、見た目の違いは試験に見せる
    func testDoesNotRetryWhenAnythingIsDrawn() throws {
        var calls = 0
        let black = [UInt8](repeating: 0, count: 7) + [255]
        let drawn = try BlankDrawing.retry {
            calls += 1
            return BlankDrawing.Drawn(rgba: black, size: size)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(drawn.rgba, black)
    }
}
