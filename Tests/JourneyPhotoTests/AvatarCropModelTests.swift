import XCTest
import UIKit
@testable import JourneyPhoto

/// アイコンを選ぶ画面の読み込み（札 #1099）。完了で決まるのは、いつも印の付いた写真
@MainActor
final class AvatarCropModelTests: XCTestCase {

    private struct Boom: Error {}

    private func makeModel() -> AvatarCropModel { AvatarCropModel(prepare: { _ in UIImage() }) }

    private func wait(_ model: AvatarCropModel, for phase: AvatarCropModel.Phase,
                      file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(2)
        while model.phase != phase {
            if Date() > deadline { return XCTFail("\(phase) にならない（\(model.phase)）", file: file, line: line) }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    /// 読めなかったら、前の写真のまま決められない。「もう一度」で同じ写真を読み直す
    func testFailureCannotBeDecidedAndRetryLoadsTheSamePhoto() async {
        let model = makeModel()
        model.pick(.photo("a")) { Data([1]) }
        await wait(model, for: .ready)
        XCTAssertNotNil(model.ready)

        var tries = 0
        model.pick(.photo("b")) {
            tries += 1
            if tries == 1 { throw Boom() }
            return Data([2])
        }
        XCTAssertEqual(model.selected, .photo("b"))
        XCTAssertNil(model.ready, "読み込み中に、印の無い前の写真で決められる")
        await wait(model, for: .failed)
        XCTAssertNil(model.ready, "読めなかったのに前の写真で決められる")
        XCTAssertNil(model.image, "読めなかったのに前の写真を出している")

        model.retry()
        XCTAssertEqual(model.phase, .loading)
        await wait(model, for: .ready)
        XCTAssertEqual(tries, 2)
        XCTAssertEqual(model.selected, .photo("b"))
    }

    /// 続けて押したら前の読み込みを取り消し、遅れて届いた答えで最後の1枚を変えない（端末の写真も同じ）
    func testLastPickWins() async {
        let model = makeModel()
        let gate = Gate()
        var firstCancelled: Bool?
        model.pick(.photo("slow")) {
            await gate.wait()
            firstCancelled = Task.isCancelled
            throw Boom()
        }
        await gate.untilWaiting()
        model.pick(.device) { Data([2]) }
        await wait(model, for: .ready)
        await gate.open()
        let deadline = Date().addingTimeInterval(2)
        while firstCancelled == nil, Date() < deadline { try? await Task.sleep(nanoseconds: 2_000_000) }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(firstCancelled, true, "前の読み込みを取り消していない")
        XCTAssertEqual(model.selected, .device)
        XCTAssertEqual(model.phase, .ready, "遅れて届いた前の写真の失敗が、最後の1枚を消した")
    }

    /// 画像の無い写真を押しても、黙らずに失敗を出す。読めた写真の押し直しでは読み直さない
    func testSelectSamePhotoKeepsThePositionAndMissingImageFails() async throws {
        let model = makeModel()
        let blank = try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"x","src":""}"#.utf8))
        model.select(blank)
        await wait(model, for: .failed)

        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"a","src":"/u/a.jpg"}"#.utf8))
        model.pick(.photo("a")) { Data([1]) }
        await wait(model, for: .ready)
        model.zoom = 2
        model.select(photo)
        XCTAssertEqual(model.phase, .ready)
        XCTAssertEqual(model.zoom, 2, "同じ写真を押しただけで位置が戻った")
    }
}
