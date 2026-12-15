import SwiftUI

/// サイトのリンクでアプリが開いたとき、その頁をアプリで開く（札 #545 の第2段・デザインの頁25 案1・2026-12-16）。
///
/// 届き方は2つ:
/// - **ユニバーサルリンク**（LINE・メール・iPhone のカメラで読んだ QR・サイトの「アプリで開く」）: `NSUserActivityTypeBrowsingWeb`
/// - **Safari の上のアプリの案内**（Smart App Banner の「開く」。`app-argument` の https の URL）: `onOpenURL`
///
/// `onOpenURL` はログインの画面（Google の戻り）にもある。SwiftUI はどちらにも渡すので、ここではサイトの形だけを受ける
struct SiteLinkOpener: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                guard let url = activity.webpageURL else { return }
                AppShortcutRoutes.openSiteLink(url)
            }
            .onOpenURL { url in
                AppShortcutRoutes.openSiteLink(url)
            }
    }
}
