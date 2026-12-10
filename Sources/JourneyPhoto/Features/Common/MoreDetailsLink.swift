import SwiftUI

/// 要点の下の「くわしく ↗」。押すと、くわしい説明の載った Web の頁（プライバシーポリシーの当たる節・使い方）を開く。
///
/// 2026-12-10 判断（設定の案 A・owner「長すぎる」、行き先は同日 owner 了承）: 長い説明は要点だけを見せ、細かい点は
/// プライバシーポリシーの当たる節（`LegalConsent.privacySectionURL`）か使い方（`HelpLink.url`）へ移した。
/// 開き方はポリシーのほかの入口と同じ `Link`（Safari）。アプリの外が開くので右は ↗（設定の行の決まり `JPRowStyle.Trailing`）。
/// 字は説明と同じ 13 の text-2（`JPRowStyle`）、押せる当たりは 44
struct MoreDetailsLink: View {

    let url: URL
    /// 試験の目印
    var identifier: String?

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 4) {
                Text(MoreDetailsText.open)
                Image(systemName: JPRowStyle.Trailing.external.symbol ?? "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .font(JPRowStyle.detailFont)
            .foregroundStyle(JPRowStyle.detailColor)
            .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(MoreDetailsText.hint)
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// 「くわしく」の言葉（テストで見張る）
enum MoreDetailsText {
    static var open: String { L("くわしく", "More") }
    static var hint: String { L("Web のページを開きます", "Opens a web page") }
}
