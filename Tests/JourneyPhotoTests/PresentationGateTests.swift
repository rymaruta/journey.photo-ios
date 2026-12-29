import SwiftUI
import XCTest
@testable import JourneyPhoto

/// 画面を出す印の守り（`PresentationGate`・2026-12-29）。待ちは差し替えて、時間に頼らない
@MainActor
final class PresentationGateTests: XCTestCase {

    /// 印と、画面が出ているかの模型。`accepts` が偽の間は、印を立てても画面が出ない（SwiftUI が無視した回）
    private final class Screen {
        var accepts = true
        /// 立った印の中身。nil なら下りている
        var mark: String? {
            didSet {
                // 下りている印が立ったときだけ、画面を出そうとする（立ったままの印を立て直しても何も起きない）
                if mark == nil { shown = nil } else if oldValue == nil, accepts { shown = mark }
            }
        }
        private(set) var shown: String?
        var otherIsUp = false
        var isPresenting: Bool { otherIsUp || shown != nil }
        var item: Binding<String?> { Binding(get: { self.mark }, set: { self.mark = $0 }) }
        var flag: Binding<Bool> { Binding(get: { self.mark != nil }, set: { self.mark = $0 ? "on" : nil }) }
    }

    private func gate(_ screen: Screen, onWait: @escaping @MainActor (UInt64) -> Void = { _ in }) -> PresentationGate {
        PresentationGate(isPresenting: { screen.isPresenting }, wait: { onWait($0) })
    }

    /// 🔴 ほかの画面が閉じる途中に押して出なかった回: 印を残さない。もう一度押せば開く
    func testDroppedOpenDoesNotBlockTheNextPress() async {
        let screen = Screen()
        screen.accepts = false
        screen.otherIsUp = true
        let gate = gate(screen) { delay in if delay == PresentationGate.confirmDelay { screen.otherIsUp = false } }
        var dropped = 0
        await gate.open(screen.flag, onDropped: { dropped += 1 }).value
        XCTAssertNil(screen.mark, "出ていないのに印が残った（この先何度押しても効かない）")
        XCTAssertEqual(dropped, 1)
        screen.accepts = true
        await gate.open(screen.flag, onDropped: { dropped += 1 }).value
        XCTAssertEqual(screen.shown, "on")
        XCTAssertEqual(dropped, 1, "開いているのに、出なかったことにした")
    }

    /// 🔴 印がもう残っている回: 1回の押しで、戻してから立て直して開く
    func testStuckMarkIsLoweredThenRaised() async {
        let screen = Screen()
        screen.accepts = false
        screen.mark = "old"
        screen.accepts = true
        await gate(screen).open(screen.item, item: "new").value
        XCTAssertEqual(screen.shown, "new", "印が立ったままで、押しても開かない")
    }

    /// ストーリーの輪（中身のある印）も、出なければ戻す
    func testDroppedItemIsCleared() async {
        let screen = Screen()
        screen.accepts = false
        var dropped = 0
        await gate(screen).open(screen.item, item: "story", onDropped: { dropped += 1 }).value
        XCTAssertNil(screen.mark)
        XCTAssertEqual(dropped, 1)
    }

    /// ほかの画面がまだ出ている間は戻さない（自分の画面が出ている回と見分けられない。次に押したときに戻す）
    func testKeepsTheMarkWhileSomethingIsPresented() async {
        let screen = Screen()
        await gate(screen).open(screen.flag).value
        XCTAssertEqual(screen.shown, "on", "出ている画面を閉じた")
        await gate(screen).resetIfNotShown(screen.flag).value
        XCTAssertEqual(screen.shown, "on")
    }

    /// 立て直すのを待つ間に、人が替わった・ほかの画面が出た・やめた: 開かない
    func testReopenGivesUpWhenThingsChanged() async {
        func stuck() -> Screen {
            let screen = Screen()
            screen.accepts = false
            screen.mark = "old"
            screen.accepts = true
            return screen
        }
        let other = stuck()
        await gate(other).open(other.item, item: "new", stillWanted: { false }).value
        XCTAssertNil(other.mark, "替わった人に開いた")

        let covered = stuck()
        await gate(covered, onWait: { _ in covered.otherIsUp = true }).open(covered.item, item: "new").value
        XCTAssertNil(covered.mark, "ほかの画面の裏で印を立てた")

        let left = stuck()
        let leaving = gate(left)
        let task = leaving.open(left.item, item: "new")
        leaving.cancel()
        await task.value
        XCTAssertNil(left.mark, "やめたのに開いた")
    }

    /// `open` を通らずに立てた印（通知から開くお知らせ）も戻す
    func testResetsAMarkRaisedElsewhere() async {
        let screen = Screen()
        screen.accepts = false
        screen.mark = "on"
        await gate(screen).resetIfNotShown(screen.flag).value
        XCTAssertNil(screen.mark)
    }
}
