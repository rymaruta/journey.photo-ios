import XCTest
@testable import JourneyPhoto

/// 「載せる」の焼き込みを主スレッドの外で（2026-12-25・`StoryShotBurn`）。
/// 枚数ぶん主スレッドで描いていたので、押したあと画面が固まっていた
final class StoryShotBurnTests: XCTestCase {

    private func burns(_ count: UInt8) -> [StoryShotBurn] {
        (0..<count).map { StoryShotBurn(data: Data([$0])) }
    }

    /// 並びの順のまま、1枚に1つ返す（順が替わると、別の写真に別の投票や撮影地が付く）
    func testRendersInOrder() async {
        let images = await StoryShotBurn.renderAll(burns(5), render: { Data([$0.data[0] + 10]) })
        XCTAssertEqual(images, [Data([10]), Data([11]), Data([12]), Data([13]), Data([14])])
    }

    /// 🔴 画面から呼んでも、描くのは主スレッドの外
    @MainActor
    func testRendersOffTheMainThread() async {
        let images = await StoryShotBurn.renderAll(burns(3), render: { _ in Data([Thread.isMainThread ? 1 : 0]) })
        XCTAssertEqual(images, [Data([0]), Data([0]), Data([0])], "主スレッドで焼き込んでいる")
    }

    /// 閉じた・やめたら nil（呼ぶ側は出さない）。残りの写真も描かない
    func testCancelledRenderReturnsNothing() async {
        let drawn = Locked(0)
        let list = burns(50)
        let task = Task { () -> [Data]? in
            await StoryShotBurn.renderAll(list, render: { burn in
                drawn.withLock { $0 += 1 }
                Thread.sleep(forTimeInterval: 0.02)
                return burn.data
            })
        }
        for _ in 0..<500 where drawn.withLock({ $0 }) == 0 { try? await Task.sleep(nanoseconds: 1_000_000) }
        task.cancel()
        let images = await task.value
        XCTAssertNil(images, "やめたのに焼いた画像を返した（閉じたあとに載る）")
        XCTAssertLessThan(drawn.withLock { $0 }, 50, "やめても残りを全部描いている")
    }

    /// 焼くものが無い写真・表紙の1コマは元のデータのまま（読み書きの往復で画質を落とさない）
    func testNothingToBurnKeepsTheOriginal() {
        let data = Data("元の写真".utf8)
        XCTAssertEqual(StoryShotBurn(data: data).render(), data)
        XCTAssertEqual(StoryShotBurn(data: data, isVideoCover: true).render(), data)
    }
}
