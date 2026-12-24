import SwiftUI

/// メダルの全画面（手に取った画面 `MedalViewerView` と、新しい段の画面 `MedalEarnedView`）で同じに使う部品

@MainActor enum MedalStage {
    /// 地（板: 左寄りに少し明るい丸いグラデーション）
    static var background: some View {
        RadialGradient(colors: [ProMarkColors.color(0x17181B), ProMarkColors.color(0x050505), Color.black],
                       center: UnitPoint(x: 0.3, y: 0.45), startRadius: 0, endRadius: 520)
            .ignoresSafeArea()
    }
}

/// 手に取った画面の割り付け（画面に依らない・テストで見張る）。硬貨は幅いっぱいを上限に、
/// **下の名前・段・ボタンが画面に収まる高さを先に取って**から決める（小さい iPhone で下が切れない）
struct MedalViewerLayout: Equatable {
    /// 硬貨の上の余白（閉じる・シェアの丸の下）
    let top: Double
    let coin: Double
    /// 下の文と段に残る高さ
    let details: Double

    static let topInset = 68.0
    /// 下の文と段が、ふつうの文字で使う高さ
    static let detailsHeight = 300.0
    /// 「行った県の地図を見る」を足したときの高さ（44 と間の 18）
    static let mapButtonHeight = 62.0

    static func make(width: Double, height: Double, showsMap: Bool = false) -> MedalViewerLayout {
        let needed = detailsHeight + (showsMap ? mapButtonHeight : 0)
        let coin = max(160, min(MedalTextureLayout.coinSide(screenWidth: width), height - topInset - needed))
        return MedalViewerLayout(top: topInset, coin: coin, details: max(0, height - topInset - coin))
    }
}

/// 銅・銀・金・虹の並び。持っている段は色つき、いまの段は白 8% の地、まだの段は色を抜いて 35%（棚と同じ）
struct MedalStepsRow: View {
    let badgeKey: String
    let steps: [BadgeGuide.Step]

    static let artSide = 54.0

    var body: some View {
        HStack(alignment: .top, spacing: JPSpace.xs) {
            ForEach(steps) { step in cell(step) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("medalViewer.steps")
    }

    private func cell(_ step: BadgeGuide.Step) -> some View {
        let owned = step.state == .earned || step.state == .current
        return VStack(spacing: JPSpace.xxs) {
            RasterBadgeArt(image: BadgeCatalog.largeImage(badgeKey, tier: step.tier), side: Self.artSide)
                .grayscale(owned ? 0 : 1)
                .opacity(owned ? 1 : 0.35)
            Text(step.name)
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(owned ? WebTheme.foreground : WebTheme.text2)
            // 言えることが無い段も、行の高さは同じに取る
            Text(step.note ?? " ")
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, JPSpace.xs)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(step.state == .current ? 0.08 : 0),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step.label)
    }
}

/// 「名前の横に飾る」（飾っていれば「外す」）。写真の無い画面の主ボタンなので真鍮の塗りに墨（CLAUDE.md の owner の好み）
struct MedalDecorateButton: View {
    let decorated: Bool
    let saving: Bool
    let errorMessage: String?
    let action: () -> Void

    static func title(decorated: Bool) -> String {
        decorated ? L("名前の横から外す", "Remove from my name") : L("名前の横に飾る", "Show next to my name")
    }

    var body: some View {
        VStack(spacing: JPSpace.xs) {
            if let errorMessage {
                Text(errorMessage)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .multilineTextAlignment(.center)
            }
            Button(action: action) {
                ZStack {
                    if saving {
                        ProgressView().tint(decorated ? WebTheme.foreground : WebTheme.accentText)
                    } else {
                        Text(Self.title(decorated: decorated))
                    }
                }
                .jpPillButton(decorated ? .outline : .main(onPhoto: false), height: JPHeight.primaryButton)
            }
            .buttonStyle(.plain)
            .disabled(saving)
            .accessibilityLabel(decorated ? L("名前の横から外す", "Remove from next to my name") : Self.title(decorated: false))
            .accessibilityIdentifier("medalViewer.decorate")
        }
    }
}

/// 画面の角の丸いガラスのボタン（閉じる・シェア）
struct MedalCornerButton: View {
    let symbol: String
    let corner: CornerTapArea.Corner
    let label: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .jpGlass(in: Circle())
                // 角の物は当たりを角の側へ 60pt 四方まで広げる（見た目はそのまま・`CornerTapArea`・2026-11-14）
                .cornerTapArea(corner)
        }
        .buttonStyle(.plain)
        .padding(corner == .topLeading ? .leading : .trailing, JPSpace.gutter)
        .padding(.top, 8)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// シェアする1枚（メダルと名前の正方形の絵・`MedalShareArt`）
struct MedalShareItem: Identifiable {
    let id = UUID()
    let data: Data

    /// 絵は画面の処理の外で描く
    static func make(badge: EarnedBadge, name: String) async -> MedalShareItem? {
        let data = await NameBadgeRaster.onRenderQueue { MedalShareArt.jpeg(badge: badge, ownerName: name) }
        return data.map(MedalShareItem.init(data:))
    }
}
