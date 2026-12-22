import SwiftUI
import UIKit

/// 地図の上に出す現在地の様子の1本（マップのタブと、観光スポットの一覧の地図で同じ物）。探している間は短い札、
/// 使えない・取れなかったはその場で直せる帯（2026-12-22。前は「設定で変更できます」と字で言うだけで、設定を自分で探させていた）
struct MapLocationBand: View {
    let note: CurrentLocation.Note
    /// 「もう一度試す」
    let retry: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        switch note {
        case .searching:
            Text(L("現在地を探しています…", "Finding your location…"))
                .font(.subheadline)
                .foregroundStyle(WebTheme.foreground)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                // 地図の上の札はガラス（v2 の板 Map・`jpGlass`）
                .jpGlass(in: Capsule())
        case .off:
            JPStateBand(kind: .empty(symbol: "location.slash"),
                        title: L("現在地を使えません", "Can't use your location"),
                        message: L("位置情報がオフになっています", "Location is turned off"),
                        skin: .glass, actionTitle: L("設定を開く", "Open Settings"),
                        actionIdentifier: "map.location.settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .failed:
            JPStateBand(kind: .partial, title: L("現在地を取れませんでした", "Couldn't get your location"),
                        skin: .glass, actionTitle: Labels.Common.retry,
                        actionIdentifier: "map.location.retry", action: retry)
        }
    }
}
