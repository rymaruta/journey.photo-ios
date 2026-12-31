import SwiftUI

/// 旅のトランクの画面の値（モック Main・Pocket・Reroll・Models・LabelArrived の CSS の値・2026-10-17）。
///
/// **v2 にそろえた（2026-11-12 判断・1.1.83 の案「トランクと旅の画面のデザイン」00 共通の直し）**: トランクの頁だけ
/// v1 の値（札 #121212・線と副ボタン #1A1A1A・届いた画面の札 #201B11）が残り、ほかの頁と並べると札が浮いて見えた。
/// 札は surface-1（`WebTheme.card`・#0E0E0F）に白 8% の縁（`trunkCard`）、区切り線と棒の溝は hairline（白 8%）、
/// 届いた画面の札は accent-soft（#1C170E・真鍮の字 7.77）。
/// 真鍮は**黒い地の上だけ**（眉ラベル・選んでいる縁・チェック・PRO の札・リンク）。写真の上には置かない。
@MainActor
enum TrunkStyle {
    /// 札・格子の地（v2 の surface-1 #0E0E0F）。縁は `trunkCard` で白 8% を足す
    static let cell = WebTheme.card
    /// 区切り線・棒の溝（v2 の hairline 白 8%）。副ボタンの地には使わない（副ボタンは白 14% の線・`TrunkButtonFace`）
    static let line = WebTheme.hairline
    /// 届いた画面の札の地（v2 の accent-soft #1C170E・真鍮の字）
    static let chip = WebTheme.accentSoft
    /// モックの #999（`text-3`）
    static let faint = WebTheme.text3
    /// モックの #B8B8B8（`text-2`）
    static let muted = WebTheme.text2

    /// 届いた画面・作り直しの地（`radial-gradient(120% 70% at 50% 32%, #17181B 0%, #050505 48%, #000 70%)`）
    static func stageBackground(centerY: Double) -> some View {
        GeometryReader { geo in
            let w = Double(geo.size.width), h = Double(geo.size.height)
            ZStack {
                Color.black
                EllipticalGradient(stops: [Gradient.Stop(color: Color(trunk: TrunkRGBA(0x17181B)), location: 0),
                                           Gradient.Stop(color: Color(trunk: TrunkRGBA(0x050505)), location: 0.48),
                                           Gradient.Stop(color: Color.black, location: 0.70),
                                           Gradient.Stop(color: Color.black, location: 1)],
                                   center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: w * 1.2 * 2, height: h * 0.7 * 2)
                    .position(x: w / 2, y: h * centerY)
            }
        }
        .ignoresSafeArea()
    }

    static let glowStrongCenter = 0.34
    static let glowStrongEdge = 0.09

    /// ラベルの後ろの真鍮の淡い光（`radial-gradient(closest-side, rgba(201,166,107,0.22), …0.05 60%, transparent)`）
    ///
    /// `strong` は節目と箔押しのとき（2026-11-08・案 A）。中心 0.22 → 0.34、すそ 0.05 → 0.09 の一段だけ強くする
    static func glow(width: Double, height: Double, strong: Bool = false) -> some View {
        EllipticalGradient(stops: [Gradient.Stop(color: WebTheme.accent.opacity(strong ? glowStrongCenter : 0.22), location: 0),
                                   Gradient.Stop(color: WebTheme.accent.opacity(strong ? glowStrongEdge : 0.05), location: 0.6),
                                   Gradient.Stop(color: Color.clear, location: 1)],
                           center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: width, height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 手持ちの棒（溝 #1A1A1A・真鍮の伸び・角は高さの半分）
struct TrunkPocketBar: View {
    let count: Int
    let limit: Int
    /// 太さ。手持ちの画面は 6、届いた画面の1行は 4
    var height: CGFloat = 6

    var body: some View {
        let fraction = TrunkText.pocketFraction(count: count, limit: limit)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                TrunkStyle.line
                WebTheme.accent.frame(width: Double(geo.size.width) * fraction)
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// トランクの頁のボタン。**v2 の板の2つの高さだけ**（2026-11-12 判断・案の 00 共通の直し）:
/// 主ボタンは 50 の丸（写真の無い画面は真鍮の塗り＋墨、写真のある画面は白 94%＋墨・`JPPillStyle.main(onPhoto:)`）、
/// 副ボタンは 44 の丸で白 14% の線。前は自前の形（高さ 52・角 14・副は #1A1A1A の塗り・48）だった。
/// 面は `jpCapsuleFace`（丸いボタンの値はそこ1つを通る）
struct TrunkButtonFace: View {
    let title: String
    var kind: Kind = .main
    /// 前に置く記号（届いた画面の「共有」）
    var symbol: String?
    /// 幅いっぱいにするか。主ボタンの横に並べる副ボタンは、字の幅だけにする
    var fullWidth = true

    @Environment(\.dynamicTypeSize) private var typeSize
    /// 押せない間（`.disabled`）。真鍮の主ボタンは灰の面に灰の字（薄くすると茶に黒の字で読めない）、ほかは薄くする
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let main = kind == .main || kind == .mainOnPhoto
        let gray = kind == .main && !isEnabled
        HStack(spacing: JPSpace.xs) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(title)
        }
            // アクセシビリティの大きさでは折り返す（1行のままでは「はがして手持ちに戻す」が切れる）
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, typeSize.isAccessibilitySize ? 8 : 0)
            .jpCapsuleFace(font: main ? .callout.weight(.semibold)
                               : (kind == .danger ? JPFont.body.weight(.medium) : JPOutlineSize.regular.font),
                           text: gray ? WebTheme.text3 : main ? WebTheme.accentText : (kind == .danger ? WebTheme.danger : WebTheme.foreground),
                           fill: gray ? WebTheme.surface4 : Self.fill(kind),
                           border: kind == .secondary || kind == .secondaryTall ? WebTheme.line : Color.clear,
                           fullWidth: fullWidth, minHeight: Self.height(kind),
                           textInset: fullWidth ? nil : (kind == .danger ? 10 : 14))
            .opacity(isEnabled || gray ? 1 : 0.4)
            // 当たり: 44（下の高さのシートは 46・`webTappable`・札 #768）。見た目は板の 50・44 のまま
            .webTappable(width: false)
    }
}

extension TrunkButtonFace {
    enum Kind {
        /// 写真の無い画面の主ボタン（真鍮の塗り＋墨）
        case main
        /// 写真のある画面の主ボタン（白 94%＋墨・ラベルが届いた画面など）
        case mainOnPhoto
        /// 副ボタン（白 14% の線・白の字）
        case secondary
        /// 主ボタンの横や下に、同じ高さ（50）で並べる副ボタン
        case secondaryTall
        /// 消す入口（手持ちのラベルの「削除」）。赤い字だけ。2026-12-29 判断（板 TrunkPocket）: 「貼る」と並べると
        /// 赤の塗り（2026-11-21・札 #679）は主ボタンと同じ強さに見えた。消す前に必ず確かめるので、入口は控えめにする
        case danger
    }

    /// 地（主は真鍮か白・副と消すは無し）
    @MainActor static func fill(_ kind: Kind) -> Color {
        switch kind {
        case .main: return JPPillStyle.accent.fill
        case .mainOnPhoto: return JPPillStyle.primary.fill
        case .danger, .secondary, .secondaryTall: return Color.clear
        }
    }

    /// 高さ（主 50・副 44・主と並べる副 50）
    nonisolated static func height(_ kind: Kind) -> Double {
        switch kind {
        case .main, .mainOnPhoto, .secondaryTall: return Double(JPHeight.primaryButton)
        case .secondary, .danger: return Double(JPHeight.secondaryButton)
        }
    }
}

extension View {
    /// トランクの札（v2 の surface-1 に白 8% の縁・2026-11-12 判断）。前は #121212 の塗りだけで縁が無かった
    func trunkCard(radius: CGFloat = 14, border: Color = WebTheme.hairline) -> some View {
        self
            .background(TrunkStyle.cell, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(border, lineWidth: JPStroke.hairline))
    }
}

/// ラベルを決まった枠の中に、形の縦横の比を保って描く（格子の札・最近貼ったラベル）
struct TrunkLabelThumb: View {
    let label: TrunkLabel
    let maxWidth: Double
    let maxHeight: Double
    var rot: Double?

    var body: some View {
        let size = TrunkLabelDesign.spec(for: label).shape.fitted(maxWidth: maxWidth, maxHeight: maxHeight)
        TrunkLabelView(label: label, w: size.w, h: size.h, rot: rot)
            .equatable()
            .frame(width: maxWidth, height: maxHeight)
    }
}
