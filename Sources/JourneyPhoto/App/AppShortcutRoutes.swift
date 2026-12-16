import Foundation

/// Siri・ショートカット（App Intents）と端末の検索（Spotlight）と、サイトのリンクから、アプリの画面へ渡す口（案8・2026-12-11）。
///
/// 行き先は今ある道（`TabRouter`）だけを使う。冷えた起動でも `TabRouter` が持ち越して、
/// 画面が出たところで開く（見頃のお知らせと同じ道）。
@MainActor
enum AppShortcutRoutes {

    /// 旅の記録（マイページの「旅の記録」）
    static func openTrips() {
        TabRouter.shared.openMyPage(tab: .trips)
    }

    /// 場所の写真（地図で、その場所を探す）。空の言葉なら地図だけ開く
    static func openPlace(_ raw: String) {
        TabRouter.shared.openMap(query: ShortcutPlace.query(raw))
    }

    /// 端末の検索で押された自分の旅・写真
    static func openSpotlight(identifier: String) {
        switch OwnSpotlight.route(forIdentifier: identifier) {
        case .trips?: TabRouter.shared.openMyPage(tab: .trips)
        case .posts?: TabRouter.shared.openMyPage(tab: .posts)
        case nil: break
        }
    }

    /// サイトのリンク（写真・人・QR・観光スポット）。ホームに積んで開く（`SiteLink`・札 #545 の第2段）。
    /// サイトの形でなければ何もしないで false（Google のログインの戻りなど、ほかの URL はほかの口が受ける）
    @discardableResult
    static func openSiteLink(_ url: URL, base: URL = AppConfig.siteBaseURL) -> Bool {
        guard let link = SiteLink.parse(url, base: base) else { return false }
        TabRouter.shared.openOnHome(.siteLink(link))
        return true
    }
}
