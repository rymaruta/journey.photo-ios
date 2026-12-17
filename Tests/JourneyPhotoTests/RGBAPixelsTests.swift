#if !os(Linux)
import XCTest
import UIKit

/// 画素を読む試験の道具（`RGBAPixels`）の確かめ（2026-12-17・札 #610）
final class RGBAPixelsTests: XCTestCase {
    /// 2色の縞（左 赤・右 青）と、上下で色の違う絵
    private func makeImage(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CGImage {
        let uiImage = UIGraphicsImageRenderer(size: size, format: .unitScale).image { draw($0.cgContext) }
        return try XCTUnwrap(uiImage.cgImage)
    }

    /// `Reader` が返す点は、1点ごとに読む `pixel` と同じ。絵が替われば読み直す（前の絵の画素を返さない）
    func testReaderMatchesPixelAndFollowsTheImage() throws {
        let stripes = try makeImage(CGSize(width: 8, height: 4)) { cg in
            UIColor.red.setFill(); cg.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            UIColor.blue.setFill(); cg.fill(CGRect(x: 4, y: 0, width: 4, height: 4))
        }
        let bands = try makeImage(CGSize(width: 8, height: 4)) { cg in
            UIColor.green.setFill(); cg.fill(CGRect(x: 0, y: 0, width: 8, height: 2))
            UIColor.white.setFill(); cg.fill(CGRect(x: 0, y: 2, width: 8, height: 2))
        }
        let reader = RGBAPixels.Reader()
        for image in [stripes, bands, stripes] {
            for y in 0..<4 {
                for x in 0..<8 {
                    XCTAssertEqual(try reader.pixel(image, x, y), try RGBAPixels.pixel(image, x, y), "(\(x), \(y))")
                }
            }
        }
        XCTAssertEqual(try reader.pixel(stripes, 1, 1).prefix(3).map(Int.init), [255, 0, 0])
        XCTAssertEqual(try reader.pixel(stripes, 6, 1).prefix(3).map(Int.init), [0, 0, 255])
    }

    /// 絵の外の点は、その1本だけが失敗する形で投げる（範囲の確かめを外すと、右の端の次の行の画素や配列の外を読む）
    func testReaderThrowsOutsideTheImage() throws {
        let image = try makeImage(CGSize(width: 8, height: 4)) { _ in }
        let reader = RGBAPixels.Reader()
        XCTAssertNoThrow(try reader.pixel(image, 7, 3))
        for (x, y) in [(8, 0), (-1, 0), (0, 4), (0, -1), (7, 4)] {
            XCTAssertThrowsError(try reader.pixel(image, x, y), "(\(x), \(y))")
        }
    }

    /// 見本の絵は、書いた大きさのとおりの画素で作る（画面の倍率に引きずられない）
    func testUnitScaleMakesOnePixelPerPoint() throws {
        let image = try makeImage(CGSize(width: 30, height: 20)) { _ in }
        XCTAssertEqual(image.width, 30)
        XCTAssertEqual(image.height, 20)
    }
}
#endif
