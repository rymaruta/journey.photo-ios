import XCTest
@testable import JourneyPhoto

/// 測り用の枝だけ: 県の一覧から頁を開く所の記録（`PlaceListProbe`）の数え方と行の形
final class PlaceListProbeTests: XCTestCase {

    private final class Clock { var ms = 0 }

    private func makeProbe(_ clock: Clock) -> PlaceListProbe {
        PlaceListProbe(enabled: true, origin: 0) { Double(clock.ms) / 1000 + 0.0001 }
    }

    /// 押す前と押したあとを分け、初め・最後・押したあとの初めの時刻を残す
    @MainActor
    func testCountsBeforeAndAfterTheTap() {
        let clock = Clock(), probe = makeProbe(clock)
        for ms in [100, 200] { clock.ms = ms; probe.hit(.list) }
        XCTAssertEqual(probe.turns, 0, "押す前は輪に数えない")
        clock.ms = 300
        probe.markOpen()
        for ms in [400, 500, 600] { clock.ms = ms; probe.hit(.list) }
        clock.ms = 700
        probe.hit(.listSame)
        XCTAssertEqual(probe.turns, 3)
        XCTAssertEqual(probe.summary(), "list:5@100/600/400/2,e.list.same:1@700/700/700/0,open:1@300/300/300/0,starve:0@0/0/0/0,low:0@0/0/0/0")
        // 2回目の「押した」では、押す前の数を取り直さない
        probe.markOpen()
        XCTAssertEqual(probe.turns, 3)
    }

    /// 並びは終わったばかりの周だけ。置き場を1周しても順が崩れない
    @MainActor
    func testRecentTurnsKeepTheOrderAfterTheRingWraps() {
        let clock = Clock(), probe = makeProbe(clock)
        for turn in 0..<100 {
            clock.ms = turn * 10
            probe.hit(.list)
            for _ in 0..<5 { probe.hit(.row) }
            probe.hit(.thin)
        }
        XCTAssertEqual(PlaceListProbe.describe(probe.recentTurns(2)), "list@970 > row×5 > thin > list@980 > row×5 > thin")
    }

    /// 主スレッドの外で数えた分は別に出す（主スレッドの置き場に触らない）
    func testCountsOffTheMainThreadSeparately() {
        let probe = makeProbe(Clock())
        let done = expectation(description: "別の糸")
        Thread { probe.hit(.listSame); done.fulfill() }.start()
        wait(for: [done], timeout: 5)
        XCTAssertEqual(probe.slot(.listSame).count, 0)
        XCTAssertTrue(probe.summary().hasSuffix("off.e.list.same:1@0/0/0/0"))
    }

    func testFindsVariableNamesInBytes() {
        let bytes = Array("abc\0AG_ASYNC_LAYOUTS\0x\0AG_PRINT_LAYOUTS\0AG_ASYNC_LAYOUTS\0LAYOUT".utf8)
        bytes.withUnsafeBytes {
            XCTAssertEqual(PlaceListProbe.strings(in: $0, containing: "_LAYOUTS"), ["AG_ASYNC_LAYOUTS", "AG_PRINT_LAYOUTS"])
            XCTAssertEqual(PlaceListProbe.strings(in: $0, containing: "NOTHING"), [])
        }
    }
}
