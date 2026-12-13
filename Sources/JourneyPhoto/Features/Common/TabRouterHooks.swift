import SwiftUI

/// 下の札の合図（`TabRouter`）を、**画面ではなくこの小さな部品だけが見る**（2026-12-13 軽量化・札 #899）。
///
/// 画面が `@ObservedObject` で `TabRouter` を丸ごと見ると、どの合図が増えても（メニューを開いた、
/// 下書きのシートを閉じた、別の札の「地図で見る」など）その画面の body を全部組み直す。
/// 合図を受けるだけの画面は、見えない部品にこの見張りを付け、そこで `onChange` を受ける
struct TabRouterReader<Content: View>: View {
    @ObservedObject private var tabRouter = TabRouter.shared
    private let content: (TabRouter) -> Content

    /// 見張る相手は1つだけなので、渡すのは中身だけ（`tabRouter` が private なので、作り方は自分で書く）
    init(@ViewBuilder content: @escaping (TabRouter) -> Content) {
        self.content = content
    }

    var body: some View { content(tabRouter) }
}

extension View {
    /// 画面を組み直さずに `TabRouter` の合図を受ける。`hooks` は `Color.clear.onChange(of: tabRouter.…)` の形で書く
    /// （後ろに敷くだけで、大きさ・押せる所・読み上げは変えない）
    func tabRouterHooks<Hooks: View>(@ViewBuilder _ hooks: @escaping (TabRouter) -> Hooks) -> some View {
        background {
            TabRouterReader { tabRouter in hooks(tabRouter) }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
