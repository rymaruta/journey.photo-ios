import SwiftUI

/// 頭の写真の枠（2026-12-27 owner 承認: 切らずに全体を見せる）。観光スポットの頁、撮影地の頁、旅の一冊の表紙で同じ部品。
///
/// 幅は画面いっぱい、高さは写真の縦横比から決める（`SpotScreen.heroHeight`・上限 460）。**置く場所の幅を受け取ったその場で
/// 決まる**ので、幅を測ってから組み直す形（`GeometryReader`）と違い、最初の1枚から高さが合う
struct SpotHeroFrame: Layout {
    /// 写真の縦横比（幅 ÷ 高さ）。分からなければ nil（3 対 2 の枠）
    var ratio: Double?
    /// 高さの決まり
    var fit: SpotScreen.HeroFit = .single
    /// 高さの上限（観光スポットの頁の頭は `SpotScreen.heroMaxHeight`、会話の札はもっと低い）
    var maxHeight: Double = SpotScreen.heroMaxHeight
    /// 写真を裏へ伸ばす上のバーの高さ（伸ばさない頁は 0・`SpotScreen.heroRise`）
    var barHeight: Double = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = Self.width(proposed: proposal.width.map { Double($0) }, ratio: ratio, maxHeight: maxHeight)
        let photo = SpotScreen.heroHeight(width: width, ratio: ratio, fit: fit, maxHeight: maxHeight)
        return CGSize(width: width, height: photo - SpotScreen.heroRise(height: photo, barHeight: barHeight))
    }

    /// 枠の幅。置く場所の幅のとおり。幅の決まっていない提案（ちょうどよい大きさを聞かれた回）には、上限の高さに合う幅を返す
    static func width(proposed: Double?, ratio: Double?, maxHeight: Double = SpotScreen.heroMaxHeight) -> Double {
        if let proposed, proposed.isFinite { return max(0, proposed) }
        return maxHeight * (LenientPhotoRatio(ratio).value ?? SpotScreen.heroFallbackRatio)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let photo = SpotScreen.heroHeight(width: Double(bounds.width), ratio: ratio, fit: fit, maxHeight: maxHeight)
        let rise = SpotScreen.heroRise(height: photo, barHeight: barHeight)
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY - CGFloat(rise)),
                          proposal: ProposedViewSize(width: bounds.width, height: CGFloat(photo)))
        }
    }
}

/// 頭の写真のすぐ下の行: 左に眉、同じ行の右に写真の出典。
///
/// **出典は字数で変わる（届くまで分からない）ので、2行分の高さを初めから取っておく。** 長い出典はその中で折り返し、
/// 下の名前とボタンは動かない（2026-12-27 に数えた約1万枚では、幅 390・ふつうの字の大きさで、1行に入るのが約9割、
/// 2行までで 99.5%）。それより長い出典は、作者とライセンスを省かずに行を足す。
/// 大きな文字では横に並ばないので、出典を眉の次の行に置く（`stacks`）
struct SpotHeroCreditRow<Eyebrow: View>: View {
    /// 写真。住所を待つ間は nil（場所だけ取る）
    let photo: SpotImage?
    @ViewBuilder let eyebrow: () -> Eyebrow

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if SpotHeroCredit.stacks(typeSize) {
            VStack(alignment: .leading, spacing: 0) {
                eyebrow()
                SpotHeroCredit(photo: photo, trailing: false)
            }
        } else {
            HStack(alignment: .bottom, spacing: JPSpace.s) {
                eyebrow().fixedSize()
                SpotHeroCredit(photo: photo, trailing: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

/// 頭の写真の出典。押せる範囲は 44pt で、足りない分は**上（押せない写真の側）へ**広げる。下の名前の行とは重ならない
struct SpotHeroCredit: View {
    let photo: SpotImage?
    /// 右にそろえる（眉と同じ行）。false なら左（眉の次の行）
    let trailing: Bool

    var body: some View {
        ZStack(alignment: trailing ? .bottomTrailing : .topLeading) {
            // 2行分の場所（字の大きさに合わせて伸び縮みする）
            Text(verbatim: Self.placeholder)
                .font(.caption)
                .hidden()
            if let photo {
                CreditLinksMenu(links: photo.creditLinks, accessibilityLabel: photo.credit,
                                alignment: trailing ? .bottomTrailing : .bottomLeading) {
                    SpotImageCredit(photo: photo)
                        .font(.caption)
                        .foregroundStyle(WebTheme.text3)
                        .multilineTextAlignment(trailing ? .trailing : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Self.tapLift)
                }
                .padding(.top, -Self.tapLift)
                .accessibilityIdentifier("spot.official.photoCredit")
            }
        }
    }

    /// 写真と、この行の間
    nonisolated static let topSpace: CGFloat = 2

    /// 押せる範囲を行の上へ広げる高さ。ふつうの字の2行（32pt）に足して 44pt になる
    nonisolated static let tapLift: CGFloat = 12

    /// 場所を取る字。出典と同じく日本語と英字を入れる（行の高さが同じになるように）
    static var placeholder: String {
        let line = L("写真: A", "Photo: A")
        return line + "\n" + line
    }

    /// 眉の横に置かず、次の行に置く字の大きさか
    nonisolated static func stacks(_ size: DynamicTypeSize) -> Bool { size >= .xxLarge }
}
