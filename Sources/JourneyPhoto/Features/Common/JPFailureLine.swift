import SwiftUI
import UIKit

/// 押した所のすぐ近くに出す、失敗の1行（丸に「!」、13、危険の色）。
/// 「もう一度」まで要る所は `JPFailureBand`。こちらは、同じボタンを押し直せばよい所に使う
struct JPFailureLine: View {
    let message: String
    var identifier = ""

    var body: some View {
        Label {
            Text(message)
        } icon: {
            Image(systemName: "exclamationmark.circle")
        }
        .font(JPFont.footnote)
        .foregroundStyle(WebTheme.danger)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

extension View {
    /// 人の行のすぐ下に、フォローできなかった訳を出す（お知らせ、おすすめの人、いいねした人、フォロー一覧）。
    /// 2026-12-28 判断: 中央の警告と短い知らせをやめ、板 DesignSystem 06「起きた所のすぐ近く」にそろえた。
    /// 閉じるための1回が要らず、どの人の失敗かも分かる
    func followFailure(_ message: String?, identifier: String) -> some View {
        modifier(FollowFailureBelow(message: message, identifier: identifier))
    }
}

private struct FollowFailureBelow: ViewModifier {
    let message: String?
    let identifier: String

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            if let message {
                JPFailureLine(message: message, identifier: identifier)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, JPSpace.xs)
            }
        }
        // 警告の窓と短い知らせは出たときに読み上げられていた。行の下の1行でも同じく読む
        .onChange(of: message) { _, now in
            if let now { UIAccessibility.post(notification: .announcement, argument: now) }
        }
    }
}
