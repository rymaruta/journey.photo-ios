import XCTest
@testable import JourneyPhoto

/// いいねの手触り（案1・2026-12-11）
final class LikePopTests: XCTestCase {

    /// 2回たたいても、付いているいいねは外さない（合図だけ）。付いていなければ押したのと同じ道で付ける
    func testDoubleTapOnlyAddsLike() {
        XCTAssertEqual(HomeLikeGate.doubleTap(alreadyLiked: false), .toggle)
        XCTAssertEqual(HomeLikeGate.doubleTap(alreadyLiked: true), .popOnly)
    }

    /// 粒は真上から時計回りに等しく並ぶ（1つ目が真上・数が0でも落ちない）
    func testSparksSpreadEvenlyFromTop() {
        XCTAssertEqual(LikePop.sparkAngle(0), -.pi / 2, accuracy: 0.0001)
        let step = LikePop.sparkAngle(1) - LikePop.sparkAngle(0)
        XCTAssertEqual(step, 2 * .pi / Double(LikePop.sparkCount), accuracy: 0.0001)
        XCTAssertEqual(LikePop.sparkAngle(3, of: 0), 0)
    }

    /// 弾みは控えめに（板 15a: 1.3 倍まで・粒が消えるまで 0.5 秒ほど）
    func testPopStaysSubtle() {
        XCTAssertLessThanOrEqual(LikePop.popScale, 1.3)
        XCTAssertLessThanOrEqual(LikePop.popHoldMs + LikePop.sparkMs, 600)
    }
}
