import SwiftUI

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
