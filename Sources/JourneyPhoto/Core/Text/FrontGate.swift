import Foundation

/// 画面が前に出たのが確定してから一覧を差し替える待ち（`FrontConfirm` の判定に、待つ仕事を足した物）。
/// 初めて出た回はすぐ、戻った回は少し待ってから `land` を呼ぶ。待つ間に画面を離れたら（戻るスワイプの取り消し）呼ばない
@MainActor
final class FrontGate {
    private var front = FrontConfirm()
    private var settle: Task<Void, Never>?
    private let settleNanoseconds: UInt64

    init(settleNanoseconds: UInt64 = FrontConfirm.settleNanoseconds) {
        self.settleNanoseconds = settleNanoseconds
    }

    var isConfirmed: Bool { front.isConfirmed }

    /// `land` には、初めて出た回かどうかを渡す
    func appear(_ land: @escaping @MainActor (_ isFirst: Bool) -> Void) {
        guard front.appear() == .returning else { return land(true) }
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(nanoseconds: settleNanoseconds)
            guard !Task.isCancelled, front.confirm() else { return }
            land(false)
        }
    }

    func disappear() {
        settle?.cancel()
        settle = nil
        front.disappear()
    }
}
