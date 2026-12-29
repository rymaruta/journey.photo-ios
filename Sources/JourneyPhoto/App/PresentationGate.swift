import SwiftUI

/// **画面を出す印（`isPresented`・`item`）が、出ないまま残るのを防ぐ**。
///
/// ほかの画面が出ている間や閉じている途中に印を立てると、SwiftUI は黙って無視することがある。印は立ったまま残るので、
/// そのあと何度押しても「変わっていない」と見なされて何も起きない。
/// ホームのベルと吹き出しの守りを、ストーリーの「＋」と輪でも使えるように出した（2026-12-29）
@MainActor
final class PresentationGate {
    /// 印を戻してから立て直すまで
    static let reopenDelay: UInt64 = 300_000_000
    /// 印を立ててから、本当に出たかを見るまで（描画が済むのを待つ）
    static let confirmDelay: UInt64 = 1_000_000_000

    private let isPresenting: @MainActor () -> Bool
    private let wait: @MainActor (UInt64) async -> Void
    private var reopen: Task<Void, Never>?

    /// 試験では、画面が出ているかの答えと待ち方を差し替える
    init(isPresenting: @escaping @MainActor () -> Bool = { ModalProbe.isPresenting() },
         wait: @escaping @MainActor (UInt64) async -> Void = { try? await Task.sleep(nanoseconds: $0) }) {
        self.isPresenting = isPresenting
        self.wait = wait
    }

    /// 押したので開く。**印が立ったまま出ていない回**は、一度戻してから立て直す。立てたあと、出なかったら戻す
    /// - Parameters:
    ///   - stillWanted: 立て直すまでに人が替わったら開かない、など
    ///   - onDropped: 出なかったので戻した（印が立っている間に止めていた読み直しなどを、ここで拾う）
    @discardableResult
    func open(_ shown: Binding<Bool>, stillWanted: @escaping @MainActor () -> Bool = { true },
              onDropped: @escaping @MainActor () -> Void = {}) -> Task<Void, Never> {
        open(Mark(shown), stillWanted: stillWanted, onDropped: onDropped)
    }

    @discardableResult
    func open<Item>(_ shown: Binding<Item?>, item: Item, stillWanted: @escaping @MainActor () -> Bool = { true },
                    onDropped: @escaping @MainActor () -> Void = {}) -> Task<Void, Never> {
        open(Mark(shown, item: item), stillWanted: stillWanted, onDropped: onDropped)
    }

    /// 立て直すのを待っている仕事をやめる（裏に回った・画面が消えた）
    func cancel() {
        reopen?.cancel()
        reopen = nil
    }

    /// 開いたはずなのに出ていなければ戻す（`open` を通らずに印を立てた所から呼ぶ）
    @discardableResult
    func resetIfNotShown(_ shown: Binding<Bool>) -> Task<Void, Never> {
        confirm(Mark(shown), onDropped: {})
    }

    /// 印1つ（真偽と、中身のある印を同じに扱う）
    @MainActor
    private struct Mark {
        let isOn: @MainActor () -> Bool
        let raise: @MainActor () -> Void
        let lower: @MainActor () -> Void

        init(_ shown: Binding<Bool>) {
            isOn = { shown.wrappedValue }
            raise = { shown.wrappedValue = true }
            lower = { shown.wrappedValue = false }
        }

        init<Item>(_ shown: Binding<Item?>, item: Item) {
            isOn = { shown.wrappedValue != nil }
            raise = { shown.wrappedValue = item }
            lower = { shown.wrappedValue = nil }
        }
    }

    private func open(_ mark: Mark, stillWanted: @escaping @MainActor () -> Bool,
                      onDropped: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        reopen?.cancel()
        guard mark.isOn(), !isPresenting() else {
            mark.raise()
            return confirm(mark, onDropped: onDropped)
        }
        mark.lower()
        let task = Task { @MainActor in
            await wait(Self.reopenDelay)
            // 待つ間にほかの画面が出た・人が替わった・もう開いた: 開かない
            // （ほかの画面の裏で立てると、また出ないまま残る）
            guard !Task.isCancelled, stillWanted(), !mark.isOn(), !isPresenting() else { return }
            mark.raise()
            await confirm(mark, onDropped: onDropped).value
        }
        reopen = task
        return task
    }

    private func confirm(_ mark: Mark, onDropped: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task { @MainActor in
            guard mark.isOn() else { return }
            await wait(Self.confirmDelay)
            guard mark.isOn(), !isPresenting() else { return }
            mark.lower()
            onDropped()
        }
    }
}
