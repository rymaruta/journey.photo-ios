import SwiftUI

/// **節の見出し**（v2 の板 Search・Main・Notifications の空の状態・2026-10-14）。
///
/// 板の型は1つ: 眉（真鍮の字＋右へ消える線・`JPEyebrowLine`）と右の「すべて ›」の行 → 明朝 22 の題。
/// 探す・ホームの段がそれぞれ見出しを書いていて（12pt の灰の字・`subheadline` の白・明朝 18）、
/// 同じ「段の見出し」が画面ごとに3通りあった。ここに寄せる（2026-10-14 判断）。
///
/// **黒地の上だけ**（眉の真鍮は写真の上では読めない・CLAUDE.md）
///
/// **節の見出しはこれ1つ**（2026-10-14 判断）。撮影スポットの `SpotDetailParts.sectionHeader`（眉と題の間 12）・
/// 旅の一冊の日の見出し（間 4）・ここ（間 8）と、同じ形が3つあり間もずれていた。間は板 Components 05 の
/// 節の見出し（`gap: 6px`）にそろえて `JPSectionHeadingLayout.eyebrowGap` に置く。
/// 札の上の小さい灰の見出し（`JPSectionTitle`・12pt）は形が違う部品なので寄せない
struct JPSectionHeading<Trailing: View>: View {

    /// 眉（「いまの季節は秋」など。英語の表示は英字の大文字）。nil なら題だけ（撮影スポットの「地図」のような段）
    let eyebrow: String?
    /// 眉の読み上げ（英語の表示の大文字の眉を、ふつうの書き方で読ませる）。無ければ眉の字
    var spoken: String?
    /// 明朝の題。nil なら眉だけ（板 PlacesSearch の「種類から」のような小さい段）
    var title: String?
    /// 題の行の上限。nil なら折り返しきる（撮影スポットの節は件数入りの長い題があり、切らない）
    var titleLineLimit: Int?
    let trailing: Trailing

    init(eyebrow: String?, spoken: String? = nil, title: String? = nil, titleLineLimit: Int? = 2,
         @ViewBuilder trailing: () -> Trailing) {
        self.eyebrow = eyebrow
        self.spoken = spoken
        self.title = title
        self.titleLineLimit = titleLineLimit
        self.trailing = trailing()
    }

    @Environment(\.jpHeadingFocus) private var headingFocus

    var body: some View {
        // **#417 ②（2026-10-30 owner 採用）: 右の「すべて見る ›」は眉と同じ行・中央揃え。**
        // 以前は眉と題の組の右下（`.bottom` 揃え）に置いていたので、題のある段では「すべて見る ›」が
        // 題の行に落ち、眉の線より 15pt 上に浮いて見えた（Compare の板②）。眉の無い段は題の行の右
        VStack(alignment: .leading, spacing: JPSectionHeadingLayout.eyebrowGap) {
            if let eyebrow {
                HStack(alignment: .center, spacing: JPSpace.s) {
                    JPEyebrowLine(eyebrow, spoken: spoken)
                    if hasTrailing { trailingSlot }
                }
                // 「すべて見る」の当たり（上下へはみ出した 44）を、下の題より手前に置く（PR #422 の確かめ）
                .zIndex(1)
            }
            if let title {
                HStack(alignment: .center, spacing: JPSpace.s) {
                    Text(title)
                        .font(JPFont.cardTitle)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(titleLineLimit)
                        .accessibilityAddTraits(.isHeader)
                        // 読み上げの焦点をこの題へ移せる（探すの段へ飛ぶチップで飛んだ後・`jpHeadingFocus`）
                        .modifier(JPHeadingFocusModifier(focus: headingFocus))
                        // 題は押す物ではない。長い題が眉の行の「すべて見る」の当たりの下側を塞がない
                        .allowsHitTesting(false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if eyebrow == nil, hasTrailing { trailingSlot }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 右の行き先があるか（`EmptyView` の段は行を空けない）
    private var hasTrailing: Bool { Trailing.self != EmptyView.self }

    /// 右の行き先。**当たりは 44 のまま、行の背は眉の高さに保つ**（`JPSectionHeadingLayout.trailingBleed`）。
    /// 44 の箱をそのまま眉の行に入れると、行が 44 に伸びて眉と題の間が 6 → 約 21 に開く
    private var trailingSlot: some View {
        trailing.padding(.vertical, -JPSectionHeadingLayout.trailingBleed)
    }
}

extension JPSectionHeading where Trailing == EmptyView {
    init(eyebrow: String?, spoken: String? = nil, title: String? = nil, titleLineLimit: Int? = 2) {
        self.init(eyebrow: eyebrow, spoken: spoken, title: title, titleLineLimit: titleLineLimit) { EmptyView() }
    }
}

/// 節の見出しの寸法（型が総称なので値はここに置く）
enum JPSectionHeadingLayout {
    /// 眉と題の間（板 Components 05 の節の見出し `gap: 6px`）。**`JPSpace` の 4 の律動の外**——
    /// 眉（11pt）と明朝 22 の組を板が 6 で詰めているので、板の値をそのまま持つ（2026-10-14 判断）
    nonisolated static let eyebrowGap: CGFloat = 6
    /// 右の「すべて見る ›」（当たり 44）を眉の行に置くとき、上下へはみ出させる量（片側）。
    /// 44 − 16（眉の行の背の見込み）を半分ずつ。当たりは 44 のまま、行は眉の背で組む（#417 ②・2026-10-30 判断）
    nonisolated static let trailingBleed: CGFloat = (WebTheme.minTapTarget - 16) / 2
}

/// 節の右の「すべて ›」「地図で見る ›」（板の `.more`: 13・text-2・当たりは 44）。
/// **真鍮にしない**——節の行き先は合図ではなく道（板どおり灰）
struct MoreLink: View {
    let text: String
    /// 添える件数（「すべて 95件 ›」）。等幅の数字
    var count: String?

    var body: some View {
        HStack(spacing: JPSpace.xxs) {
            Text(text)
            if let count {
                Text(count)
                    .font(JPFont.number(JPTypeScale.footnote, weight: .regular, relativeTo: .footnote))
            }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .accessibilityHidden(true)
        }
        .font(JPFont.footnote)
        .foregroundStyle(WebTheme.text2)
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget, alignment: .trailing)
        .contentShape(Rectangle())
    }
}

/// 節の見出しの題へ読み上げの焦点を移す口（2026-12-04・探すの段へ飛ぶチップ）。
/// 飛ぶ先の段にだけ渡し、ほかの段は nil（焦点を当てない）
struct JPHeadingFocusKey: EnvironmentKey {
    static var defaultValue: AccessibilityFocusState<Bool>.Binding? { nil }
}

extension EnvironmentValues {
    var jpHeadingFocus: AccessibilityFocusState<Bool>.Binding? {
        get { self[JPHeadingFocusKey.self] }
        set { self[JPHeadingFocusKey.self] = newValue }
    }
}

/// 渡されたときだけ `accessibilityFocused` を付ける
struct JPHeadingFocusModifier: ViewModifier {
    let focus: AccessibilityFocusState<Bool>.Binding?

    func body(content: Content) -> some View {
        if let focus {
            content.accessibilityFocused(focus)
        } else {
            content
        }
    }
}
