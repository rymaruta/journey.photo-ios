import SwiftUI

/// 取り消せない「消す」の前の確かめ（2026-12-28 判断、札 #1108。`blockConfirmation` と同じ考え方）。
///
/// 形は中央の警告（板 Components「確認」）。文は `DeleteConfirmationText` に集める
extension View {
    func deleteConfirmation(_ text: DeleteConfirmationText, isPresented: Binding<Bool>,
                            onConfirm: @escaping () -> Void) -> some View {
        alert(text.title, isPresented: isPresented) {
            Button(DeleteConfirmationText.confirm, role: .destructive, action: onConfirm)
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(text.message)
        }
    }

    /// **押した時点の対象**を受け取る版。閉じるときの `set(false)` が `target` を先に nil にするので、
    /// ボタンの中で `target` を読まず、`presenting:` で渡された値をそのまま使う（読むと消えないことがあった）
    func deleteConfirmation<Target>(presenting target: Binding<Target?>,
                                    text: @escaping (Target) -> DeleteConfirmationText,
                                    onConfirm: @escaping (Target) -> Void) -> some View {
        alert(target.wrappedValue.map { text($0).title } ?? "",
              isPresented: Binding(get: { target.wrappedValue != nil },
                                   set: { if !$0 { target.wrappedValue = nil } }),
              presenting: target.wrappedValue) { pending in
            Button(DeleteConfirmationText.confirm, role: .destructive) { onConfirm(pending) }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: { pending in
            Text(text(pending).message)
        }
    }
}
