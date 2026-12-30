import XCTest
import SwiftUI
@testable import JourneyPhoto

/// 編集画面で点や枠を引く指（`PhotoEditGrab`・`PhotoCurveEditor`）と、切り抜いた写真の書き出しの大きさ（2026-12-30）
@MainActor
final class PhotoEditGrabTests: XCTestCase {

    /// 取り消された指（着信など）のあとは、今の枠から引き直す。古い起点に戻らない
    func testACancelledDragStartsAgainFromTheCurrentValue() {
        var grab = PhotoEditGrab<String, Double>()
        XCTAssertEqual(grab.start("frame", at: 0.1), 0.1)
        XCTAssertEqual(grab.start("frame", at: 0.5), 0.1, "引いている間は、引き始めから数える")
        XCTAssertTrue(grab.end("frame"))
        XCTAssertFalse(grab.end("frame"), "離れた知らせが2度来ても、1手にまとめるのは1回")
        XCTAssertNil(grab.handle)
        XCTAssertEqual(grab.start("frame", at: 0.7), 0.7)
    }

    /// 2本の指で2つの隅を引いても、先の指だけを受ける。残った指は、離すまで受けない（動きがもう一度足されて跳ぶ）
    func testOnlyOneFingerDragsAtATime() {
        var grab = PhotoEditGrab<String, Double>()
        XCTAssertEqual(grab.start("a", at: 0), 0)
        XCTAssertNil(grab.start("b", at: 0.2))
        XCTAssertFalse(grab.end("b"), "受けていない指が離れて、引いている途中が1手に区切られた")
        XCTAssertEqual(grab.handle, "a")
        XCTAssertNil(grab.start("b", at: 0.2))
        XCTAssertTrue(grab.end("a"))
        XCTAssertNil(grab.start("b", at: 0.3), "残った指を途中から受けた")
        _ = grab.end("b")
        XCTAssertEqual(grab.start("b", at: 0.4), 0.4)
    }

    /// トーンカーブの点は、触れただけでは動かず、引いた分だけ動く
    func testCurvePointMovesByTheDragOnly() throws {
        XCTAssertNil(PhotoCurveEditor.height(from: 0.5, moved: 0, box: 108, moves: false))
        XCTAssertNil(PhotoCurveEditor.height(from: 0.5, moved: -3, box: 108, moves: false), "指が少し揺れただけで写真が明るくなる")
        XCTAssertEqual(try XCTUnwrap(PhotoCurveEditor.height(from: 0.5, moved: -27, box: 108, moves: false)), 0.75, accuracy: 0.001)
        // 引き始めたあとは、元の高さへも戻せる
        XCTAssertEqual(try XCTUnwrap(PhotoCurveEditor.height(from: 0.5, moved: 1, box: 108, moves: true)), 0.491, accuracy: 0.001)
        XCTAssertNil(PhotoCurveEditor.height(from: 0.5, moved: 30, box: 0, moves: true))
    }

    /// 切り抜いた写真は、仕上がりが上限の大きさに届くように読む。メモリのための上限は超えない
    func testCroppedPhotosAreReadLarger() {
        func read(_ width: Double, _ height: Double, _ geometry: PhotoGeometry, _ limit: Int = 1920) -> Int {
            PhotoRenderer.readPixelSize(width: width, height: height, geometry: geometry, maxPixelSize: limit)
        }
        XCTAssertEqual(read(4032, 3024, PhotoGeometry()), 1920)
        XCTAssertEqual(read(4032, 3024, PhotoGeometry(quarterTurns: 1)), 1920)
        // 横の写真から 9:16 の縦: 高さいっぱい（幅の 0.75）が残る
        let tall = PhotoGeometry(crop: PhotoCropRect(x: 0.3, y: 0, width: 0.421875, height: 1))
        let size = read(4032, 3024, tall)
        let output = PhotoGeometryPlan.outputSize(width: Double(size), height: (Double(size) * 0.75).rounded(), geometry: tall)
        XCTAssertGreaterThan(output.height, 1900, "縮めてから切っている")
        XCTAssertLessThanOrEqual(output.height, 1920, "上限を超えると、書き出しが失敗する")
        // 幅も高さも3分の1: 上限（6144）で止める
        let third = PhotoGeometry(crop: PhotoCropRect(x: 0, y: 0, width: 1.0 / 3, height: 1.0 / 3))
        XCTAssertEqual(read(8064, 6048, third), 5757)
        XCTAssertEqual(read(8064, 6048, third, 4096), PhotoRenderer.maxReadPixelSize)
    }
}
