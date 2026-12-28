import SwiftUI

/// マップのシートの行きたい場所のいちばん下に置く、夕方の天気の案内（Pro でない人だけ。札 #874 の1、札 #1108）。
/// 押すと Pro の案内を開く（設定の行と同じ `proPaywall`）。
/// 案内はシートの側に付ける（購入が届くと天気を読み直してこの行が消えるので、行に付けると案内まで閉じる）。
/// 出すかどうかは `MapWishlistSheetText.showsProLine`
struct MapWishProLine: View {

    let open: () -> Void

    var body: some View {
        Button(action: open) {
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
    }
}
