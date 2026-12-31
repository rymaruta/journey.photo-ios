import SwiftUI

/// 🔴 ブロック・通報した写真を落とすための控えを、**画面に戻ったときに取り直す**
/// ——見ている最中に絞ると、詳細でブロックした瞬間に押した元の行が消えて詳細が閉じる。
/// 戻るスワイプの途中では取り直さない（`FrontGate`）
private struct FrontModeration: ViewModifier {
    let take: (ModerationSnapshot) -> Void
    @EnvironmentObject private var hidden: ModerationStore
    @State private var front = FrontGate()

    func body(content: Content) -> some View {
        content
            .onAppear { front.appear { _ in take(hidden.snapshot) } }
            .onDisappear { front.disappear() }
    }
}

extension View {
    /// 写真の一覧の画面で、見せない写真の控えを持つ
    func frontModeration(_ dropped: Binding<ModerationSnapshot>) -> some View {
        modifier(FrontModeration { dropped.wrappedValue = $0 })
    }

    /// 控えを取る前は絞らない画面（控えが nil で始まる）
    func frontModeration(_ dropped: Binding<ModerationSnapshot?>) -> some View {
        modifier(FrontModeration { dropped.wrappedValue = $0 })
    }
}
