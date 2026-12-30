import SwiftUI

/// 自動保存の送りを**1本にまとめる**。送る口（日程の画面の `flush()`）は、待ち・戻るとき・裏に回るときなどから呼ばれ、
/// 重なると後の1本が断られたり、誤って「別の端末の変更」になる。
/// いま走っている1本が終わるのを待ってから自分の分を走らせる（直しが残っていなければ何も送らない）
@MainActor
final class TripAutosaveFlusher {

    private var running: Task<Bool, Never>?
    /// 走っているものと、順番を待っているものの数
    private var calls = 0

    func run(_ body: @escaping @MainActor () async -> Bool) async -> Bool {
        calls += 1
        defer { calls -= 1 }
        while let current = running {
            _ = await current.value
            // 待っている間に別の呼び出しが先に走り始めたら、それも待つ
            if running == current { running = nil }
        }
        let task = Task { @MainActor in await body() }
        running = task
        let result = await task.value
        if running == task { running = nil }
        return result
    }

    /// 走っている送りと、順番を待っている送りが、全部終わるのを待つ（自分では送らない）
    func waitUntilIdle() async {
        while calls > 0 {
            if let current = running { _ = await current.value }
            await Task.yield()
        }
    }
}

extension TripAutosave {
    /// 裏に回るときに送るか。**background のときだけ**（inactive と background の2回で2本にしない）
    static func sendsOnScenePhase(_ phase: ScenePhase) -> Bool {
        phase == .background
    }
}
