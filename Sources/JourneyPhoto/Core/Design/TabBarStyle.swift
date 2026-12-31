import UIKit

/// 下のタブバーの色。**選んでいるタブは真鍮**。
///
/// 🔴 **TabView の `.tint` だけに頼らない。** SwiftUI は選択色を「選んでいるタブの中身の tint」（白）から拾うことがあり、OS の版で違う。
/// タブバーそのもの（`UITabBarAppearance`）に選択色を直に書く方が、tint より強い。
///
/// 背景は OS の既定のまま（下端まで送ったときは透明）
enum TabBarStyle {

    /// 選んでいるタブの色（真鍮 `#C9A66B`）。**黒い地の上だけ**に置く色（タブバーは黒い面の上）
    static let selectedHex: UInt32 = BrandPalette.accent

    /// アプリの起動時に一度だけ（`JourneyPhotoApp.init`）。これより後に作られるタブバーに効く`apply()` を呼んだ回数。
    /// **起動時に呼ばれていることを試験で確かめる印**（呼び出しを消すと、色の決まりだけの試験は通ったまま札が白に戻る）
    @MainActor private(set) static var appliedCount = 0

    @MainActor
    static func apply() {
        appliedCount += 1
        let brass = UIColor(red: Double((selectedHex >> 16) & 0xFF) / 255,
                            green: Double((selectedHex >> 8) & 0xFF) / 255,
                            blue: Double(selectedHex & 0xFF) / 255, alpha: 1)
        let standard = UITabBarAppearance()
        standard.configureWithDefaultBackground()
        paint(standard, selected: brass)
        let edge = UITabBarAppearance()
        edge.configureWithTransparentBackground()
        paint(edge, selected: brass)

        let bar = UITabBar.appearance()
        bar.standardAppearance = standard
        bar.scrollEdgeAppearance = edge
        bar.tintColor = brass
    }

    /// 縦並び・横並び・狭い横並びの3つ全部の「選んでいる」に色を書く（iPad・横向きで別の並びが使われる）
    @MainActor
    private static func paint(_ appearance: UITabBarAppearance, selected color: UIColor) {
        for item in [appearance.stackedLayoutAppearance,
                     appearance.inlineLayoutAppearance,
                     appearance.compactInlineLayoutAppearance] {
            item.selected.iconColor = color
            item.selected.titleTextAttributes = [.foregroundColor: color]
        }
    }
}
