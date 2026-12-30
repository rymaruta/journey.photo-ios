import XCTest
@testable import JourneyPhoto

/// 戻るスワイプ途中の `onAppear` で一覧を差し替えない印（`FrontConfirm`）
final class FrontConfirmTests: XCTestCase {

    func testFirstAppearIsConfirmedImmediately() {
        var front = FrontConfirm()
        XCTAssertEqual(front.appear(), .first)
        XCTAssertTrue(front.isConfirmed)
        XCTAssertFalse(front.confirm(), "初回はすでに確定済み")
    }

    /// 戻り appear → すぐ disappear（スワイプキャンセル）では確定しない
    func testReturningAppearNeedsConfirmAndCancelDropsIt() {
        var front = FrontConfirm()
        _ = front.appear()
        front.disappear()
        XCTAssertEqual(front.appear(), .returning)
        XCTAssertFalse(front.isConfirmed)
        front.disappear()
        XCTAssertFalse(front.confirm(), "キャンセル後に確定してはいけない")
        XCTAssertFalse(front.isConfirmed)
    }

    /// 本当に戻った回は confirm で確定する
    func testConfirmAfterReturningAppear() {
        var front = FrontConfirm()
        _ = front.appear()
        front.disappear()
        _ = front.appear()
        XCTAssertTrue(front.confirm())
        XCTAssertTrue(front.isConfirmed)
        XCTAssertFalse(front.confirm(), "二重確定しない")
    }
}

/// 待つ仕事まで持つ `FrontGate`。初めてはすぐ、戻りは待ってから、途中で離れたら入れない
@MainActor
final class FrontGateTests: XCTestCase {

    func testFirstLandsAtOnceAndReturnLandsAfterTheWait() async throws {
        let gate = FrontGate(settleNanoseconds: 1_000_000)
        var landed: [Bool] = []
        gate.appear { landed.append($0) }
        XCTAssertEqual(landed, [true])
        gate.disappear()
        gate.appear { landed.append($0) }
        XCTAssertEqual(landed, [true], "戻った瞬間に入れている")
        XCTAssertFalse(gate.isConfirmed)
        for _ in 0..<500 where landed.count < 2 { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertEqual(landed, [true, false])
        XCTAssertTrue(gate.isConfirmed)
    }

    func testLeavingDuringTheWaitDoesNotLand() async throws {
        let gate = FrontGate(settleNanoseconds: 1_000_000)
        var landed: [Bool] = []
        gate.appear { landed.append($0) }
        gate.disappear()
        gate.appear { landed.append($0) }
        gate.disappear()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(landed, [true])
        XCTAssertFalse(gate.isConfirmed)
    }
}
