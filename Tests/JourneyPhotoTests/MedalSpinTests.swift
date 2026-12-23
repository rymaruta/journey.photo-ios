import XCTest
@testable import JourneyPhoto

/// メダルの回り方（2026-12-22 owner「リアルすぎてちょっと気持ち悪い」「少し重い」「自然さが必要」）。
/// 勝手に回り続けない・だんだん遅くなる・表か裏の正面で止まる・行きすぎない・止まったら刻みを止められる
final class MedalSpinTests: XCTestCase {

    private let frame = 1.0 / 60

    /// 止まるまで進め、通った向きと速さを返す。10 秒で止まらなければ落とす
    private func settle(_ spin: inout MedalSpin, dt: Double? = nil, file: StaticString = #filePath, line: UInt = #line) -> [(yaw: Double, velocity: Double)] {
        var path: [(Double, Double)] = [(spin.yaw, spin.velocity)]
        let step = dt ?? frame
        for _ in 0..<Int(10 / step) {
            if spin.isResting { return path }
            spin.step(step, reduceMotion: false)
            path.append((spin.yaw, spin.velocity))
        }
        XCTFail("10 秒たっても止まらない（勝手に回り続けている）", file: file, line: line)
        return path
    }

    private func released(yaw: Double, speed: Double) -> MedalSpin {
        var spin = MedalSpin(yaw: yaw)
        spin.grab()
        // 速さ（ラジアン/秒）になる指の速さ
        spin.release(vx: speed * 300 / SpinMotion.turnPerWidth, width: 300, reduceMotion: false)
        return spin
    }

    /// 🔴 どこから・どんな速さで離しても、正面で止まり、**止まる先を一度も越えない**
    func testAlwaysStopsOnAFaceWithoutOvershoot() {
        for yaw in stride(from: -3.3, through: 3.3, by: 0.17) {
            for speed in stride(from: -12.0, through: 12.0, by: 0.7) {
                var spin = released(yaw: yaw, speed: speed)
                guard let goal = spin.goal else { return XCTFail("離したのに止まる先が無い") }
                XCTAssertEqual((goal / .pi).rounded() * .pi, goal, accuracy: 1e-9, "正面でない所へ向かう")
                let side = spin.yaw < goal ? -1.0 : 1.0
                for point in settle(&spin) {
                    XCTAssertGreaterThanOrEqual((point.yaw - goal) * side, -1e-9, "行きすぎた（\(yaw) から \(speed)）")
                }
                XCTAssertEqual(spin.yaw, goal)
                XCTAssertEqual(spin.velocity, 0)
            }
        }
    }

    /// 勢いよく払ったら、止まるまで一度も速くならない（途中で押されたように見えない）
    func testFastFlickOnlySlowsDown() {
        for speed in [5.0, 7, 9] {
            var spin = released(yaw: 0, speed: speed)
            let path = settle(&spin)
            for (a, b) in zip(path, path.dropFirst()) {
                XCTAssertLessThanOrEqual(abs(b.velocity), abs(a.velocity) + 1e-9, "途中で速くなった（\(speed)）")
            }
            XCTAssertGreaterThan(abs(spin.yaw), .pi / 2, "払ったのに回らない")
        }
    }

    /// 速い払いほど多く回る。軽く払えば裏が見える。ゆっくり離せば、いちばん近い面へ戻る
    func testFlickTurnsAndSlowReleaseReturns() {
        var slow = released(yaw: 0.6, speed: 0.2)
        _ = settle(&slow)
        XCTAssertEqual(slow.yaw, 0)
        var light = released(yaw: 0.4, speed: 2)
        _ = settle(&light)
        XCTAssertEqual(light.yaw, .pi, accuracy: 1e-9)
        var hard = released(yaw: 0.4, speed: 9)
        _ = settle(&hard)
        XCTAssertGreaterThan(hard.yaw, light.yaw)
    }

    /// 画面のコマの間隔（60・120・落ちた 20）が違っても、同じ所で止まる
    func testSameStopAtAnyFrameRate() {
        var stops: Set<Double> = []
        for dt in [1.0 / 120, 1.0 / 60, 1.0 / 20] {
            var spin = released(yaw: 0.2, speed: 6)
            _ = settle(&spin, dt: dt)
            stops.insert(spin.yaw)
        }
        XCTAssertEqual(stops.count, 1)
    }

    /// 開いたときは少し斜めから表の正面へ回って止まる。止まったあとは進めても動かない（刻みを止めてよい）
    func testOpensTowardTheFrontThenRests() {
        var spin = MedalSpin()
        XCTAssertFalse(spin.isResting)
        _ = settle(&spin)
        XCTAssertEqual(spin.yaw, 0)
        let resting = spin
        for _ in 0..<600 { spin.step(frame, reduceMotion: false) }
        XCTAssertEqual(spin, resting, "止まったあとに動き出した")
    }

    /// 押す（読み上げの「裏返す」）と半周先の正面へ。続けて押すと次の面へ
    func testFlipGoesToTheOtherFace() {
        var spin = MedalSpin(yaw: 0)
        spin.flip()
        spin.step(frame, reduceMotion: false)
        spin.flip()
        XCTAssertEqual(spin.goal ?? 0, 2 * .pi, accuracy: 1e-9, "回っている間の2度目が効かない")
        _ = settle(&spin)
        spin.flip()
        _ = settle(&spin)
        XCTAssertTrue(SpinMotion.showsBack(spin.yaw))
    }

    /// 触れている間は指だけが動かす。傾きは狭い幅に収まり、離すとまっすぐに戻る
    func testDraggingFollowsTheFingerAndPitchReturns() {
        var spin = MedalSpin(yaw: 0)
        spin.grab()
        spin.drag(dx: 30, dy: 900, width: 300)
        XCTAssertEqual(spin.yaw, SpinMotion.yawDelta(dx: 30, width: 300), accuracy: 1e-9)
        XCTAssertEqual(spin.pitch, MedalSpin.pitchLimit)
        let held = spin
        spin.step(frame, reduceMotion: false)
        XCTAssertEqual(spin, held, "触れているのに勝手に動いた")
        spin.release(vx: 0, width: 300, reduceMotion: false)
        _ = settle(&spin)
        XCTAssertEqual(spin.pitch, 0)
    }

    /// 「視差効果を減らす」: 惰性なし。近い面へ、1コマで
    func testReduceMotionSettlesAtOnce() {
        var spin = MedalSpin(yaw: 0)
        spin.grab()
        spin.drag(dx: 120, dy: 20, width: 300)
        spin.release(vx: 5000, width: 300, reduceMotion: true)
        spin.step(frame, reduceMotion: true)
        XCTAssertTrue(spin.isResting)
        XCTAssertEqual(spin.yaw, .pi, accuracy: 1e-9)
    }
}
