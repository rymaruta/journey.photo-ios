import SwiftUI

/// 設定の「管理画面」（管理者だけ・設定のアカウントの節のいちばん下から開く）。
///
/// 2026-12-16 ひゃんさん「入口はマイページの設定に管理画面というのを追加して」「管理画面入れるの私だけにして」。
/// 前はメニュー（≡）の「ほか」の下に管理者の行が2つ並んでいた。管理の項目はここに集め、メニューからは外した。
/// 出すかどうかは `AuthStore.isAdmin`（Cognito の `admin` のグループ）で決める。サーバーの口も同じグループで断る
struct AdminSettingsPage: View {

    @Environment(\.openURL) private var openURL

    var body: some View {
        SettingsPage(AdminText.title) {
            SettingsGroup(nil) {
                NavigationLink { SiteHeroAdminView() } label: {
                    JPRowLabel(title: AdminText.siteHero,
                               detail: L("固定かランダムかを選ぶ", "Pick one photo or shuffle"))
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("admin.siteHero")
                JPCardDivider()
                // Web の管理画面（写真の管理）は Safari で開く（アプリの外へ出るので ↗）
                Button {
                    openURL(AppConfig.siteBaseURL.appendingPathComponent("admin"))
                } label: {
                    JPRowLabel(title: AdminText.webPhotos, external: true)
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityHint(L("Web の管理画面を開きます", "Opens the admin page on the web"))
                .accessibilityIdentifier("admin.webPhotos")
            }
        }
    }
}

/// 管理画面の文言（試験で名前を確かめるため、ここに置く）
enum AdminText {
    /// 設定の行の名前と、開いた画面の題
    static var title: String { L("管理画面", "Admin") }
    /// Web のトップに大きく出す写真を決める（アプリの中の画面・`SiteHeroAdminView`）
    static var siteHero: String { L("Web のトップの写真", "Website top photo") }
    /// Web の /admin（写真の管理）を開く。2026-11-15 判断（owner 承認「たのむ」）で、何をする所かと
    /// アプリの外へ出ることを名前で言う（前は「管理」だけだった）
    static var webPhotos: String { L("写真の管理（Web）", "Manage photos (Web)") }
}
