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
    /// 4節「公開プロフィールに表示される情報」（Google などの検索に出さない）
    static let privacyProfile = MoreInfo.privacy(section: 4)
    /// 5節「機能ごとの情報の扱い」（すれちがい、旅のトランク、端末の中だけで動く機能など）
    static let privacyFeatures = MoreInfo.privacy(section: 5)
    /// 9節「第三者への提供・委託先」（AI への送信）
    static let privacyThirdParties = MoreInfo.privacy(section: 9)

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

    /// 右の印。設定の行の決まり（`JPRowStyle.Trailing`）と同じ考え: アプリの外（Safari）で開くポリシーは ↗、
    /// アプリの中で開く使い方は ›
    var symbol: String {
        switch self {
        case .privacy: return JPRowStyle.Trailing.external.symbol ?? "arrow.up.right"
        case .help: return "chevron.right"
        }
    }
}

/// 「くわしく」の行（真鍮の 13pt の字・黒い地の上だけ。押せる高さは 44pt）。アプリで「くわしく」はこの部品1つだけ。
///
/// 2026-12-10 判断: 設定の案 A の「くわしく ↗」（前の `MoreDetailsLink`・灰色の字）と、長い説明の移し先の「くわしく ›」を
/// この部品にまとめた。字は真鍮（黒地の上のリンクは真鍮・CLAUDE.md の owner の好み）。
/// 開き方は今の開き方に合わせる（写しを作らない）: ポリシーは規約の行と同じく Safari（`openURL`・`Link` と同じ）で ↗、
/// 使い方は設定の「使い方」と同じくアプリの中の Safari（`InAppSafariView`）で開いて ›。「閉じる」で元の画面へ戻る。
struct MoreInfoLink: View {

    let destination: MoreInfo
    /// 試験の目印（画面ごとに分けたいとき）
    let identifier: String

    @Environment(\.openURL) private var openURL
    @State private var showHelp = false

    init(_ destination: MoreInfo, identifier: String = "moreInfo") {
        self.destination = destination
        self.identifier = identifier
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                Text(destination.label)
                Image(systemName: destination.symbol)
                    .font(.system(size: 11, weight: .bold))
                    .accessibilityHidden(true)
            }
            .font(JPFont.footnote.weight(.semibold))
            .foregroundStyle(WebTheme.accent)
            .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier(identifier)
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
