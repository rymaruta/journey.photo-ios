import SwiftUI

/// まだ持っていないバッジを押したときの下からの札（板 Bg3New・2026-12-22）: メダル、名前、もらい方の1文。
/// 場所のバッジは「近くの城を地図で見る」で、数える観光スポットだけに絞った地図へ
struct LockedBadgeSheet: View {
    let key: String
    let progress: BadgeProgress?
    /// 地図を開く（場所のバッジだけ）
    let onOpenMap: (BadgePlace) -> Void

    @State private var height: CGFloat = 380

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                RasterBadgeArt(image: BadgeCatalog.largeImage(key, tier: 1), side: 150)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text(BadgeCatalog.name(key))
                        .font(JPFont.cardTitle)
                        .foregroundStyle(WebTheme.foreground)
                        .accessibilityAddTraits(.isHeader)
                    Text(BadgeGuide.howTo(key, progress: progress))
                        .font(JPFont.body)
                        .lineSpacing(4)
                        .foregroundStyle(WebTheme.text2)
                        .accessibilityIdentifier("lockedBadge.howTo")
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                if let place = BadgePlace(badge: key) {
                    Button { onOpenMap(place) } label: {
                        Text(place.mapButton).jpPillButton(.main(onPhoto: false))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lockedBadge.map")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 30)
            .padding(.bottom, JPSpace.m)
            .frame(maxWidth: .infinity)
            .background {
                GeometryReader { geo in
                    Color.clear.onChange(of: geo.size.height, initial: true) { _, now in height = now }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .jpSheetDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(WebTheme.sheet)
    }
}
