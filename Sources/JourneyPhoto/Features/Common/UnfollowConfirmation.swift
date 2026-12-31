import SwiftUI

/// フォローを外す前の確認。**外すときだけ聞く**（指が触れただけで外れないように。フォローする側は押し直せば戻る）。
/// 文言が割れないように、どの画面もここを使う
extension View {
    func unfollowConfirmation(isPresented: Binding<Bool>,
                              onConfirm: @escaping () -> Void) -> some View {
        confirmationDialog(L("フォローを外しますか？", "Unfollow?"),
                           isPresented: isPresented, titleVisibility: .visible) {
            Button(L("フォローを外す", "Unfollow"), role: .destructive, action: onConfirm)
            Button(Labels.Common.cancel, role: .cancel) { }
        }
    }
}
