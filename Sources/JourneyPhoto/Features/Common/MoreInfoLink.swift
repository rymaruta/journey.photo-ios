import SwiftUI

/// 長い説明を縮めた所の行き先（2026-12-10 owner「過剰な説明はプライバシーポリシーとかなどの方に移設したい」）。
///
/// 画面には、その場で要る要点だけを残す。データの扱いの細かい点はプライバシーポリシーの節、
/// 使い方の細かい点は使い方（Web の `/help`）の頁へ移し、「くわしく ›」で飛べるようにする（案の頁「長い説明の移し先」）。
enum MoreInfo: Equatable {
    /// プライバシーポリシーの節（Web の見出しの `id="section-<番号>"`）
    case privacy(section: Int)
    /// 使い方の頁（`/help/<slug>`）。nil なら使い方の目次（その機能の頁がまだ無いとき）
    case help(page: String?)

    /// 3節「写真の位置情報（GPS）の扱い」
    static let privacyLocation = MoreInfo.privacy(section: 3)
    /// 5節「機能ごとの情報の扱い」（すれちがい、端末の中だけで動く機能など）
    static let privacyFeatures = MoreInfo.privacy(section: 5)

    var url: URL {
        switch self {
        case .privacy(let section): return LegalConsent.privacyURL(section: section)
        case .help(let page): return page.map(HelpLink.url(page:)) ?? HelpLink.url
        }
    }

    /// 押す前に、どこへ行くかが分かる字（ポリシーは名前を言う。使い方はその機能の続きなので「くわしく」だけ）
    var label: String {
        switch self {
        case .privacy: return L("くわしくはプライバシーポリシー", "More in the Privacy Policy")
        case .help: return L("くわしく", "Learn more")
        }
    }
}

/// 「くわしく ›」の行（真鍮の字・黒い地の上だけ。押せる高さは 44pt）。
///
/// 開き方は今の開き方に合わせる（写しを作らない）: ポリシーは規約の行と同じく Safari（`openURL`・`Link` と同じ）、
/// 使い方は設定の「使い方」と同じくアプリの中の Safari（`InAppSafariView`）で開き、「閉じる」で元の画面へ戻る。
struct MoreInfoLink: View {

    let destination: MoreInfo

    @Environment(\.openURL) private var openURL
    @State private var showHelp = false

    init(_ destination: MoreInfo) {
        self.destination = destination
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                Text(destination.label)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            .font(JPFont.footnote.weight(.semibold))
            .foregroundStyle(WebTheme.accent)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("moreInfo")
        .fullScreenCover(isPresented: $showHelp) {
            InAppSafariView(url: destination.url)
                .ignoresSafeArea()
        }
    }

    private func open() {
        switch destination {
        case .privacy: openURL(destination.url)
        case .help: showHelp = true
        }
    }
}
