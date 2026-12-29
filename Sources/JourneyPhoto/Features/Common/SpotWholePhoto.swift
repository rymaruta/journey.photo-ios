import SwiftUI

/// 観光スポットの写真を**切らずに全体で**見せる枠（「AI に頼む」の札・2026-12-28。板 AskThread、AskThreadWide、AskThreadStack）。
///
/// - `rowHeight` があれば、その高さの枠に全体を収める（横に送る並び。札どうしの高さをそろえる）
/// - 無ければ、幅いっぱいで写真の縦横比どおりの高さ（上限 `maxHeight`。縦長はその中に全体を収める）
/// - 縦横比が分からない写真と、写真の無い所は `unknownHeight` の枠
///
/// 🔴 **枠の形は最初に出したときに決めて、変えない**（`SpotScreen.HeroShape`）。詳細があとから届いて縦横比が分かっても
/// 高さを動かさない——会話の途中で行の高さが替わると、読んでいる所がずれる
struct SpotWholePhoto: View {
    let spot: OfficialSpot
    var rowHeight: CGFloat? = nil
    let unknownHeight: CGFloat

    @State private var pinned: SpotScreen.HeroShape?

    nonisolated static let maxHeight: CGFloat = 360

    private var ratio: Double? { SpotScreen.heroShape(pinned: pinned, spot: spot).ratio }

    var body: some View {
        frame
            .contentShape(Rectangle())
            .onAppear { pinned = SpotScreen.heroShape(pinned: pinned, spot: spot) }
    }

    @ViewBuilder
    private var frame: some View {
        if rowHeight == nil, let ratio {
            SpotHeroFrame(ratio: ratio, maxHeight: Self.maxHeight) { face }
        } else {
            face.frame(height: rowHeight ?? unknownHeight)
        }
    }

    private var face: some View {
        ZStack {
            WebTheme.surface4
            if let image = spot.photo {
                SpotThumbImage(image: image, contentMode: .fit, aspectRatio: spot.knownPhotoRatio.map { CGFloat($0) },
                               // 写真が枠より小さいときの空きは、札の地になじませる
                               letterbox: WebTheme.card)
            } else {
                // 写真を控えていない所は印だけ（模型の圏外）
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 22))
                    .foregroundStyle(WebTheme.accent)
            }
        }
        // minWidth: 0 で、写真の枠を札の幅に合わせる（大きい子に押し広げられない・回 1650）
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    /// 横に送る並びの写真の高さ。並びの中でいちばん高さの要る写真に合わせ、`upper` で止める。
    /// 縦横比の分からない写真が1枚でもあれば、`unknown` より低くしない
    /// - Parameter ratios: 写真のある札の縦横比（分からなければ nil）。写真の無い札は入れない
    nonisolated static func rowHeight(width: Double, ratios: [Double?], unknown: Double, upper: Double) -> Double {
        ratios.map { ratio in
            LenientPhotoRatio(ratio).value.map { min(upper, width / $0) } ?? unknown
        }.max() ?? unknown
    }
}

/// 札の中の写真の出典の1行（CC の表示条件）。**写真がまだ届いていない間も1行ぶんの場所を取る**
/// （詳細が届いたときに下の字とボタンを動かさない）
struct SpotCardCreditLine: View {
    let spot: OfficialSpot

    var body: some View {
        Text(spot.photo?.credit ?? " ")
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text3)
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityHidden(spot.photo == nil)
    }
}
