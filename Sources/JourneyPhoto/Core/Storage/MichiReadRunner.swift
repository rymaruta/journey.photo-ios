import Foundation

/// 道の駅のスタンプの読み取りを、専用の列（`DispatchQueue`）で、**時間を区切って**走らせる。
///
/// 🔴 `Task.detached` に置かない。Vision の読み取りは同期で1枚に数秒かかり、Swift の並行処理の共有の糸（CPU の数だけ）を占め続けて、
/// 投稿のあとの画面の仕事が待たされる（模擬機では UI テストごと固まった）。
///
/// 上限（`limit` 秒）を過ぎたら待たずに諦め（`nil`）、読み取りの頼みを取り消す（`MichiReadDeadline.cancel`）。読む側は写真ごと、
/// 段ごとに `isOver` を見て、続きを始めない
final class MichiReadDeadline: @unchecked Sendable {
    private let lock = NSLock()
    private let end: Date
    private var cancelled = false
    private var cancelHandlers: [() -> Void] = []

    init(seconds: TimeInterval, now: Date = Date()) {
        end = now.addingTimeInterval(seconds)
    }

    /// 上限を過ぎたか、取り消されたか
    var isOver: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled || Date() >= end
    }

    /// 走っている頼みを取り消す口を足す（取り消し済みならすぐ呼ぶ）
    func onCancel(_ handler: @escaping () -> Void) {
        lock.lock()
        if cancelled {
            lock.unlock()
            handler()
            return
        }
        cancelHandlers.append(handler)
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        guard !cancelled else {
            lock.unlock()
            return
        }
        cancelled = true
        let handlers = cancelHandlers
        cancelHandlers = []
        lock.unlock()
        // 後から足した口から先に呼ぶ。読み取りの取り消し（`work` が足す）を、呼んだ側へ答える口（`run` が先に足す）より
        // 先に済ませ、答えを受けた時には読み取りが止まっているようにする
        handlers.reversed().forEach { $0() }
    }
}

enum MichiReadRunner {

    /// 投稿のあとに読む上限（秒）。超えたら諦める（聞かない。帳面は頁から撮れば押せる）
    static let postedLimit: TimeInterval = 12
    /// 頁から撮った・選んだ写真を読む上限（秒。待っている人がいるので、それより長くは回さない）
    static let captureLimit: TimeInterval = 15

    /// 一度だけ答える箱（読み終わりと上限のどちらか早い方）
    private final class Once<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private let continuation: CheckedContinuation<T?, Never>
        init(_ continuation: CheckedContinuation<T?, Never>) { self.continuation = continuation }
        func resume(_ value: T?) {
            lock.lock()
            guard !done else {
                lock.unlock()
                return
            }
            done = true
            lock.unlock()
            continuation.resume(returning: value)
        }
    }

    /// `work` を専用の列で走らせる。`limit` 秒を過ぎたら待たずに nil（`work` には取り消しを伝える）。
    /// 呼んだ側の Task が止められても nil
    static func run<T: Sendable>(limit: TimeInterval, qos: DispatchQoS.QoSClass = .background,
                                 _ work: @escaping @Sendable (MichiReadDeadline) -> T?) async -> T? {
        let deadline = MichiReadDeadline(seconds: limit)
        let queue = DispatchQueue(label: "michi-stamp-read", qos: DispatchQoS(qosClass: qos, relativePriority: 0))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
                let once = Once(continuation)
                // 答える口は、読み取りを走らせる前に足す。後に足すと、読み取りが先に足した取り消しの口より先に呼ばれ
                // （後から足した口から呼ぶ・`cancel`）、読み取りが止まる前に答えてしまう
                deadline.onCancel { once.resume(nil) }
                queue.async {
                    let value = deadline.isOver ? nil : work(deadline)
                    once.resume(deadline.isOver ? nil : value)
                }
                // 上限の見張りは、読み取りより低い優先度にしない（混んだ機械で、低い列の時計が読み取りの3秒の間に
                // 一度も動かなかった・PR #846 の検証）。読み取りと同じか、それより高い優先度で回す
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + limit) {
                    deadline.cancel()
                    once.resume(nil)
                }
            }
        } onCancel: {
            deadline.cancel()
        }
    }
}
