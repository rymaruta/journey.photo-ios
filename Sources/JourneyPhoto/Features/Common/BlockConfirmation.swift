import SwiftUI

/// 人をブロックする前の確認。どの入口でも、文言と形（alert）はここ1つ（`unfollowConfirmation` と同じ考え方）。
/// 解除できると書くのは、ブロックの重さを怖がらせすぎないため
extension View {
    func blockConfirmation(isPresented: Binding<Bool>,
                           onConfirm: @escaping () -> Void) -> some View {
        alert(BlockConfirmationText.title, isPresented: isPresented) {
            Button(BlockConfirmationText.confirm, role: .destructive, action: onConfirm)
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(BlockConfirmationText.message)
        }
    }

    /// **押した時点の相手**を受け取る版。写真の詳細のように、確認を
    /// 出している間に相手が替わりうる所（写真を送ると持ち主が替わる・コメントは行ごとに相手が違う）で使う。
    /// 閉じるときの `set(false)` が `target` を先に nil にするので、ボタンの中で
    /// `target` を読まず、`presenting:` で渡された値をそのまま使う（コメントの削除の確認と同じ理由）
    func blockConfirmation<Target>(presenting target: Binding<Target?>,
                                   onConfirm: @escaping (Target) -> Void) -> some View {
        alert(BlockConfirmationText.title,
              isPresented: Binding(get: { target.wrappedValue != nil },
                                   set: { if !$0 { target.wrappedValue = nil } }),
              presenting: target.wrappedValue) { pending in
            Button(BlockConfirmationText.confirm, role: .destructive) { onConfirm(pending) }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: { _ in
            Text(BlockConfirmationText.message)
        }
    }
}

/// ブロックの文言はここに1つずつ（確認・知らせ・説明。どの画面もここの文を使う）
enum BlockConfirmationText {
    static var title: String { L("この人をブロックしますか？", "Block this person?") }
    /// 名前の分かる所（DM、グループ、旅行プランの共有）の確認の題
    static func title(_ name: String) -> String {
        L("\(name)さんをブロックしますか？", "Block \(name)?")
    }
    static var confirm: String { L("ブロック", "Block") }
    /// ブロックで何が起きるか。見えなくなる物を4つとも言う（「投稿とメッセージ」だけだと、ストーリーと通知は残ると読まれる）。
    ///
    /// **全体に公開した写真は、ブロックした相手にも見え続ける**（だれが見ているか分からない口から配っている）。見えなくなるとは言わない
    static var effect: String {
        sentences(L("相手の投稿が見えなくなり、ストーリー、メッセージ、通知はおたがいに見えなくなります。",
                    "You won't see their posts, and you won't see each other's stories, messages or notifications."),
                  publicPhotosStay)
    }
    /// ブロックしても変わらないこと
    private static var publicPhotosStay: String {
        L("あなたが全体に公開した写真は、相手にも見えます。", "They can still see photos you share with everyone.")
    }
    /// 戻し方
    static var undo: String { L("設定から解除できます。", "You can undo this in Settings.") }
    /// 何が起きるかと戻し方（通報の「この人をブロックする」の説明）
    static var effectAndUndo: String { sentences(effect, undo) }
    /// 確認の本文。相手に知らされないことも言う（DM の確認にあった一言を、すべての入口にそろえた）
    static var message: String {
        sentences(effect, L("相手には知らされません。", "They won't be told."), undo)
    }
    /// ブロックしたあとの知らせ
    static var done: String { sentences(L("ブロックしました。", "Blocked."), undo) }
    /// ブロックできなかったとき（サーバーの断りの文が無いとき）
    static var failed: String { L("ブロックできませんでした", "Couldn't block") }

    /// ブロックしている人のページ
    static var blockedTitle: String { L("ブロックしています", "You've blocked this person") }
    static var blockedMessage: String {
        sentences(L("相手の投稿は表示されません。ストーリー、メッセージ、通知はおたがいに見えません。",
                    "Their posts are hidden, and you can't see each other's stories, messages or notifications."),
                  publicPhotosStay,
                  L("設定の「ブロックした人」から解除できます。", "You can undo this in Settings under Blocked people."))
    }

    /// 文をつなぐ（日本語は「。」で続け、英語は空白を挟む）
    private static func sentences(_ parts: String...) -> String { parts.joined(separator: L("", " ")) }
}
