import XCTest
@testable import JourneyPhoto

/// 1枚頼んで答えを待つ所（`PhotoShutter`。撮影の画面とストーリーのカメラで同じもの）
@MainActor
final class PhotoShutterTests: XCTestCase {

    private var shot: ComposeShot { ComposeShot(data: Data([1]), metadata: [:], capturedAt: Date()) }

    /// 撮れた写真が返る
    func testReturnsTheShot() async {
        let shutter = PhotoShutter()
        let shot = shot
        let got = await shutter.take { $0.finish(shot) }
        XCTAssertEqual(got?.data, Data([1]))
        XCTAssertEqual(shutter.waiting, 0)
    }

    /// 映像が止まって何も届かなくても必ず返り、次の1枚が撮れる（返らないと、カメラを開き直すまで撮れなかった）
    func testGivesUpWhenNothingArrives() async {
        let shutter = PhotoShutter()
        let missed = await shutter.take(limit: 0.01) { _ in }
        XCTAssertNil(missed)
        XCTAssertEqual(shutter.waiting, 0)
        let shot = shot
        let next = await shutter.take { $0.finish(shot) }
        XCTAssertNotNil(next)
    }

    /// 写真が届かないまま頼みが終わった
    func testFinishedWithoutAPhoto() async {
        let missed = await PhotoShutter().take { $0.finish(nil) }
        XCTAssertNil(missed)
    }

    /// 写真を待つ間は、前後のカメラを切り替えない
    func testFlipIsLockedWhileTakingAPhoto() {
        XCTAssertFalse(StoryCameraRules.allowsModeAndFlip(isRecording: false, counting: false, takingPhoto: true))
    }
}
