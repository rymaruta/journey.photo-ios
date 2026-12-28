import SwiftUI

/// マップのシートの行きたい場所のいちばん下に置く、夕方の天気の案内（Pro でない人だけ。札 #874 の1、札 #1108）。
/// 押すと Pro の案内を開く（設定の行と同じ `proPaywall`）。出すかどうかは `MapWishlistSheetText.showsProLine`
struct MapWishProLine: View {

    @EnvironmentObject private var store: StoreService
    @State private var paywall = ProPaywallGate()

    var body: some View {
        Button { paywall.open(store: store) } label: {
            HStack(spacing: JPSpace.xxs) {
                Text(MapWishlistSheetText.proLine)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .webTappable(width: false, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MapWishlistSheetText.proLine)
        .accessibilityHint(ProPaywallGate.hint)
        .accessibilityIdentifier("map.wishSheet.pro")
        .proPaywall($paywall)
    }
}
