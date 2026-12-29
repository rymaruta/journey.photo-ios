import XCTest
@testable import JourneyPhoto

/// 写真を大きく見る画面の拡大と移動（2026-09-30 のレビュー: ピンチを離すと 1 倍に戻る・
/// 拡大したまま動かせない）
final class ZoomPanTests: XCTestCase {
    /// 縦の画面（390×800）に、横長の写真（収めると 390×260）
    private let screen = CGSize(width: 390, height: 800)
    private let landscape = CGSize(width: 390, height: 260)

    /// 🔴 離しても倍率を保つ（以前は `onEnded { scale = 1 }`）
    func testPinchKeepsTheScaleAfterRelease() {
        var z = ZoomPan()
        z.endPinch(2, container: screen, content: landscape)
        XCTAssertEqual(z.scale, 2)
        XCTAssertTrue(z.isZoomed)
        // 続けてつまむと掛け算で積もる
        z.endPinch(1.5, container: screen, content: landscape)
        XCTAssertEqual(z.scale, 3)
    }

    func testScaleIsClampedBetweenOneAndFour() {
        var z = ZoomPan()
        z.endPinch(10, container: screen, content: landscape)
        XCTAssertEqual(z.scale, ZoomPan.maxScale)
        XCTAssertEqual(z.liveScale(pinch: 0.1), 1)
        XCTAssertEqual(ZoomPan.clampScale(.nan), 1)
    }

    /// 1.05 倍未満まで戻したら 1 倍・中央へ（中途半端に拡大したまま残さない）
    func testNearlyOneSnapsBackToOneAndCenters() {
        var z = ZoomPan()
        z.endPinch(3, container: screen, content: landscape)
        z.endDrag(CGSize(width: 200, height: 0), container: screen, content: landscape)
        XCTAssertNotEqual(z.offset, .zero)
        z.endPinch(1.02 / 3, container: screen, content: landscape)
        XCTAssertEqual(z.scale, 1)
        XCTAssertEqual(z.offset, .zero)
        XCTAssertFalse(z.isZoomed)
    }

    /// 🔴 拡大したまま動かせる。**はみ出している分だけ**（写真の端が画面の内側へ入り込まない）
    func testDragIsLimitedToTheOverflow() {
        var z = ZoomPan()
        z.endPinch(2, container: screen, content: landscape)
        // 横: 390×2=780 → はみ出しは片側 195。縦: 260×2=520 < 800 → 動かない
        z.endDrag(CGSize(width: 1_000, height: 1_000), container: screen, content: landscape)
        XCTAssertEqual(z.offset.width, 195, accuracy: 0.001)
        XCTAssertEqual(z.offset.height, 0, accuracy: 0.001)
        z.endDrag(CGSize(width: -2_000, height: -50), container: screen, content: landscape)
        XCTAssertEqual(z.offset.width, -195, accuracy: 0.001)
        XCTAssertEqual(z.offset.height, 0, accuracy: 0.001)
    }

    /// 動かしたあと縮めたら、位置をその倍率の範囲へ収め直す（端が内側へ入らない）
    func testZoomingOutReclampsTheOffset() {
        var z = ZoomPan()
        z.endPinch(4, container: screen, content: landscape)
        z.endDrag(CGSize(width: 1_000, height: 0), container: screen, content: landscape)
        XCTAssertEqual(z.offset.width, 585, accuracy: 0.001)   // (1560-390)/2
        z.endPinch(0.5, container: screen, content: landscape)  // → 2 倍
        XCTAssertEqual(z.offset.width, 195, accuracy: 0.001)
    }

    /// 等倍のときは動かさない（横スワイプは写真の送りに渡す）
    func testDragDoesNothingAtOneTimes() {
        var z = ZoomPan()
        z.endDrag(CGSize(width: 300, height: 0), container: screen, content: landscape)
        XCTAssertEqual(z.offset, .zero)
    }

    /// 写真の大きさが測れていなければ画面の大きさで代える
    func testUnknownContentFallsBackToContainer() {
        let o = ZoomPan.clampOffset(CGSize(width: 1_000, height: 1_000), scale: 2, container: screen, content: .zero)
        XCTAssertEqual(o.width, 195, accuracy: 0.001)
        XCTAssertEqual(o.height, 400, accuracy: 0.001)
    }

    /// つまんでいる最中の位置は、つまんでいる倍率で範囲を取る（縮める途中で端が内側へ入らない）
    func testLiveOffsetUsesTheLiveScale() {
        var z = ZoomPan()
        z.endPinch(4, container: screen, content: landscape)
        z.endDrag(CGSize(width: 1_000, height: 0), container: screen, content: landscape)
        let whilePinching = z.liveOffset(drag: .zero, scale: z.liveScale(pinch: 0.5), container: screen, content: landscape)
        XCTAssertEqual(whilePinching.width, 195, accuracy: 0.001)   // 2 倍の範囲
    }

    /// 2本指を離したとき、移動の終わりがつまむの終わりより先に来ても、見えていた位置で決まる
    func testDragEndingBeforePinchKeepsTheVisiblePosition() {
        var z = ZoomPan()
        z.endPinch(2, container: screen, content: landscape)
        // 2倍 → 3倍へつまみ広げながら右へ寄せ、移動の onEnded が先に来た
        z.endDrag(CGSize(width: 1_000, height: 0), scale: z.liveScale(pinch: 1.5), container: screen, content: landscape)
        XCTAssertEqual(z.offset.width, 390, accuracy: 0.001)   // 3倍の範囲 (1170-390)/2
        z.endPinch(1.5, container: screen, content: landscape)
        XCTAssertEqual(z.scale, 3)
        XCTAssertEqual(z.offset.width, 390, accuracy: 0.001)   // 跳ねない
    }

    func testResetReturnsToOneTimesAndCenter() {
        var z = ZoomPan()
        z.endPinch(3, container: screen, content: landscape)
        z.endDrag(CGSize(width: 100, height: 0), container: screen, content: landscape)
        z.reset()
        XCTAssertEqual(z, ZoomPan())
    }

    // MARK: - 送りを止める・つまみ終え（バグ探し 2026-10-03）

    /// 🔴 **つまんでいる最中も送りを止める。** 等倍からつまみ始めた間は `isZoomed` がまだ偽で、
    /// 2本指の重心が横へ流れると隣の写真へ送られていた
    func testPagingIsLockedWhilePinching() {
        let z = ZoomPan()
        XCTAssertFalse(z.locksPaging(pinch: 1), "等倍で触っていないのに送りを止めている")
        XCTAssertTrue(z.locksPaging(pinch: 1.3), "つまみ広げている最中に送れる")
        XCTAssertTrue(z.locksPaging(pinch: 0.8), "つまみ縮めている最中に送れる")
        var zoomed = ZoomPan()
        zoomed.endPinch(2, container: screen, content: landscape)
        XCTAssertTrue(zoomed.locksPaging(pinch: 1), "拡大中に送れる")
    }

    /// 🔴 **つまみ始めたページと今のページが同じときだけ畳む。** 替わっていたら、前の写真で
    /// つまんだ倍率を替わった先の写真に掛けない
    func testPinchEndAppliesOnlyOnTheSamePage() {
        XCTAssertTrue(ZoomPan.appliesPinchEnd(startedOn: 2, current: 2))
        XCTAssertFalse(ZoomPan.appliesPinchEnd(startedOn: 2, current: 3), "替わった先の写真に倍率を掛けた")
        XCTAssertFalse(ZoomPan.appliesPinchEnd(startedOn: 3, current: 2))
    }

    // MARK: - 指の真ん中で広げる（写真の編集・2026-12-29）

    /// 指の下の所が指の下に残る。動かしながら広げても、写真の端は枠の内側へ入らない
    func testStepKeepsThePointUnderTheFingers() {
        var z = ZoomPan()
        let box = CGSize(width: 390, height: 400)
        z.step(pinch: 2, at: CGSize(width: 60, height: -40), container: box, content: box)
        XCTAssertEqual(z.scale, 2)
        // 広げる前に指の下（60, −40）にあった所は、今も 60, −40 にある: 所 × 倍率 ＋ 位置
        XCTAssertEqual(60 * z.scale + Double(z.offset.width), 60, accuracy: 1e-6)
        XCTAssertEqual(-40 * z.scale + Double(z.offset.height), -40, accuracy: 1e-6)
        z.step(pinch: 1, at: .zero, moved: CGSize(width: 10, height: 5), container: box, content: box)
        XCTAssertEqual(z.offset, CGSize(width: -50, height: 45))
        z.step(pinch: 1, at: .zero, moved: CGSize(width: 9_999, height: 0), container: box, content: box)
        XCTAssertEqual(z.offset.width, 195)
        z.step(pinch: 100, at: .zero, container: box, content: box)
        XCTAssertEqual(z.scale, 4)
        z.step(pinch: 0, at: .zero, container: box, content: box)
        z.step(pinch: .nan, at: .zero, container: box, content: box)
        XCTAssertEqual(z.scale, 4, "壊れた値では動かさない")
    }

    /// 枠の大きさが変わっても倍率は保ち、位置だけ新しい範囲に収める
    func testRefitKeepsTheScale() {
        var z = ZoomPan()
        let box = CGSize(width: 390, height: 400)
        z.step(pinch: 3, at: .zero, moved: CGSize(width: 0, height: 999), container: box, content: box)
        XCTAssertEqual(z.offset.height, 400)
        let small = CGSize(width: 390, height: 300)
        z.refit(container: small, content: small)
        XCTAssertEqual(z.scale, 3)
        XCTAssertEqual(z.offset.height, 300)
    }

    /// 離したとき、ほとんど等倍なら等倍と中央に揃える。広げていればそのまま
    func testSettle() {
        var z = ZoomPan()
        let box = CGSize(width: 390, height: 400)
        z.step(pinch: 1.04, at: CGSize(width: 100, height: 0), container: box, content: box)
        XCTAssertTrue(z.isZoomed)
        z.settle()
        XCTAssertEqual(z, ZoomPan())
        z.step(pinch: 1.5, at: .zero, container: box, content: box)
        z.settle()
        XCTAssertEqual(z.scale, 1.5)
        z.step(pinch: 0.1, at: .zero, container: box, content: box)
        XCTAssertFalse(z.isZoomed)
        XCTAssertEqual(z.offset, .zero, "等倍では真ん中")
    }
}
