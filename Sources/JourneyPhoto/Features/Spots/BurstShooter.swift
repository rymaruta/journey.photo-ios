import Combine
import Foundation

/// 続けて撮るときに要る、カメラの口（`ComposeCamera`。試験では偽物）
@MainActor
protocol BurstCamera: AnyObject {
    /// 撮り始める。撮れる状態でなければ false
    func beginSeries() -> Bool
    /// 1枚撮る。撮れなければ nil。**必ず返る**（`BurstShooting.answerLimit`）
    func seriesShot() async -> ComposeShot?
    func endSeries()
}

/// 押し続けている間、1枚ずつ続けて撮る係（`BurstShooting`・2026-12-22）。
///
/// 前の1枚が撮れてから次を頼む（重ねて頼むと、処理を待つ原寸の写真がメモリに積み上がる）。
/// 終わりは `BurstShooting.Run` だけが決め、終わったら `done` を1回呼ぶ。撮った写真はこの係に残さない
@MainActor
final class BurstShooter: ObservableObject {

    struct Result {
        let shots: [ComposeShot]
        let end: BurstShooting.End
    }

    /// 撮れた枚数。撮っていなければ nil（終わりを決めてから、頼んである1枚が届くまでは撮っている扱い）
    @Published private(set) var count: Int?

    var isShooting: Bool { count != nil }

    private var run = BurstShooting.Run()
    private var task: Task<Void, Never>?
    private let isHot: () -> Bool
    private let pause: (TimeInterval) async -> Void

    init(isHot: @escaping () -> Bool = {
             let heat = ProcessInfo.processInfo.thermalState
             return heat == .serious || heat == .critical
         },
         pause: @escaping (TimeInterval) async -> Void = { seconds in
             try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
         }) {
        self.isHot = isHot
        self.pause = pause
    }

    /// 撮り始める。撮れる状態でなければ何もせず false
    @discardableResult
    func start(_ camera: BurstCamera, limit: Int = BurstShooting.limit, done: @escaping (Result) -> Void) -> Bool {
        guard !isShooting, camera.beginSeries() else { return false }
        run = BurstShooting.Run(limit: limit)
        count = 0
        task = Task {
            var shots: [ComposeShot] = []
            while run.end == nil, !Task.isCancelled {
                let asked = Date()
                let shot = await camera.seriesShot()
                if let shot { shots.append(shot) }
                run.answered(bytes: shot?.data.count)
                count = shots.count
                // 1枚は必ず撮ってから見る（熱いときも、押せば1枚は撮れる）
                if isHot() { run.stop(.hot) }
                if run.end == nil { await pause(BurstShooting.wait(sinceLast: Date().timeIntervalSince(asked))) }
            }
            camera.endSeries()
            count = nil
            task = nil
            // 画面が閉じた（`discard`）ら、撮った分は渡さない
            guard !Task.isCancelled else { return }
            done(Result(shots: shots, end: run.end ?? .released))
        }
        return true
    }

    /// 終える。頼んである1枚が届いてから `done` を呼ぶ
    func stop(_ reason: BurstShooting.End) {
        run.stop(reason)
    }

    /// 撮った分も渡さずに終える（カメラの画面を閉じた）
    func discard() {
        run.stop(.interrupted)
        task?.cancel()
    }
}
