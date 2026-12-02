import Foundation

/// 主スレッドの外で作る（札 #797・2026-12-02）。
///
/// `Task.detached` は呼んだ側の task が取り消されても止まらない。`.task(id:)` で打つたびに作り直す所では、
/// 前の字の分が最後まで走り続け、重なるほど遅くなる。ここを通すと、呼んだ側が取り消されたときに作っている途中の物も
/// 取り消す（作る側は `Task.isCancelled` を見て早めに抜ける・`SearchSuggestions.build`）
enum OffMain {
    static func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        let job = Task.detached(priority: .userInitiated, operation: work)
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
    }
}
