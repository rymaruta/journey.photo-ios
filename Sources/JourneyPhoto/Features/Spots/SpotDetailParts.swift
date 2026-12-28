import SwiftUI

/// 撮影スポットの画面で共用する部品。
///
/// `SpotDetailView`（撮影地の集まり・モック5）から**そのまま移した**もの。
/// 台帳の撮影スポット（`OfficialSpotView`・モック13）も同じ札・見出しで
/// 組むので、2つの画面が同じ形を二度書かないようにここに置く。
@MainActor
enum SpotDetailParts {

    /// 「行きたい」と「旅行プランに入れる」の幅の割合（板 SpotDetail の 1 対 1.3。長い名前の方を広く）
    nonisolated static let mainActionWeights: [CGFloat] = [1, 1.3]
    /// 大きなボタンの左右の内側（板の 12）
    nonisolated static let mainActionInset: CGFloat = JPSpace.s
    /// 大きなボタンの、名前のほかに要る幅（印、印と名前の間、左右の内側）
    nonisolated static let mainActionExtra: CGFloat = actionIconSize + JPSpace.xs + mainActionInset * 2
    static var wishActionTitle: String { L("行きたい", "Want to go") }
    static var tripActionTitle: String { L("旅行プランに入れる", "Add to trip") }

    /// 主ボタン「行きたい」（高さ 50）。まだなら白い塗りに墨、入れたら**真鍮の線と字と塗りの旗**
    /// （黒い地の上。入れる前と後がひと目で見分けられる）。印は旗（2026-11-14 判断・#593。いいねのハートと紛れない）
    static func wishActionLabel(wanted: Bool) -> some View {
        HStack(spacing: JPSpace.xs) {
            Image(systemName: wanted ? "flag.fill" : "flag")
                .font(.system(size: actionIconSize))
            Text(wishActionTitle)
        }
        .jpCapsuleFace(font: .callout.weight(.semibold),
                       text: wanted ? WebTheme.accent : WebTheme.accentText,
                       fill: wanted ? WebTheme.accentSoft : WebTheme.accentBackground,
                       border: wanted ? WebTheme.accent.opacity(0.55) : Color.clear,
                       fullWidth: true, minHeight: JPHeight.primaryButton, textInset: mainActionInset, wraps: true)
        .contentShape(Capsule())
    }

    /// 副のボタン「旅行プランに入れる」（線のボタン。隣の主ボタンと高さをそろえて 50）
    static func tripActionLabel() -> some View {
        HStack(spacing: JPSpace.xs) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: actionIconSize))
            Text(tripActionTitle)
        }
        .jpCapsuleFace(font: JPFont.bodyEmphasis, text: WebTheme.foreground, fill: Color.clear, border: WebTheme.line,
                       fullWidth: true, minHeight: JPHeight.primaryButton, textInset: mainActionInset, wraps: true)
        .contentShape(Capsule())
    }

    /// 行動の小さい札（経路・地図で見る・下見、写真の詳細の「次の旅へ」）。`filled` は白地＝押した状態。
    ///
    /// **v2（2026-10-14・板 SpotDetail の `.act`）**: 同じ幅の大きな札（高さ 64・角 14・白 7%）に
    /// 印（18pt）と 13pt の太字の名前を縦に積む。印も白（押した状態は白 94% に墨）。v1 は 48 の横並び
    ///
    /// `note` は名前の右の小さな真鍮の字（「経路」の「車 1時間12分」・頁40 案2。2026-12-28 の板で名前の下から右へ）。
    /// **所要時間は札の幅にも高さにも効かない**（名前だけで大きさを決め、入る幅のときだけ右に添える）。時間が届く前後や
    /// 英語、大きめの字で、札の並びが1段と縦積みの間を跳ねない。入らないときも読み上げと経路の画面では分かる
    /// `fillsHeight` は、渡された高さまで札を伸ばす（`ActionTilesLayout` の並びで、名前が折り返して1つだけ高くなっても
    /// 札の高さがそろう）。高さを決めない並び（縦に積む・スクロールの中）では今までどおりの高さ
    /// `notePending` は `note` を待っている間の骨組み（同じ字の大きさの灰の棒）
    static func actionLabel(icon: String, title: String, filled: Bool, note: String? = nil,
                            notePending: Bool = false, fillsHeight: Bool = false) -> some View {
        VStack(spacing: JPSpace.xxs) {
            Image(systemName: icon)
                .font(.system(size: actionIconSize))
            if note == nil && !notePending {
                actionName(title)
            } else {
                actionName(title)
                    .hidden()
                    .frame(maxWidth: .infinity)
                    .overlay {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: noteGap) {
                                actionName(title)
                                actionNote(note, filled: filled)
                            }
                            .padding(.horizontal, JPSpace.xxs)
                            actionName(title)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
        .frame(minHeight: actionHeight)
        .background(filled ? AnyShapeStyle(WebTheme.accentBackground) : AnyShapeStyle(WebTheme.surface),
                    in: RoundedRectangle(cornerRadius: JPRadius.m))
        .foregroundStyle(filled ? WebTheme.accentText : WebTheme.foreground)
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
    }

    /// 札の名前
    private static func actionName(_ title: String) -> some View {
        Text(title)
            .font(actionTitleFont)
            .lineLimit(1)
            .minimumScaleFactor(WebTheme.minimumScale(forTextSize: JPTypeScale.footnote))
    }

    /// 名前の右の所要時間。nil は待っている間の灰の棒
    private static func actionNote(_ note: String?, filled: Bool) -> some View {
        Text(note ?? L("車 0時間00分", "Drive 0 hr 00 min"))
            .font(JPFont.number(12, weight: .medium, relativeTo: .caption))
            .lineLimit(1)
            .foregroundStyle(note == nil ? Color.clear : filled ? WebTheme.accentText : WebTheme.accent)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(note == nil ? 0.08 : 0)))
            .accessibilityHidden(note == nil)
    }

    /// 撮影地の頁の「マップで開く」の行。アプリの外へ出るので、右に「↗」を出す（板 Components 07）
    static func mapRowLabel(title: String) -> some View {
        HStack(spacing: JPSpace.s) {
            Image(systemName: "map")
                .font(.system(size: 16))
                .foregroundStyle(WebTheme.text2)
                .accessibilityHidden(true)
            Text(title)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.foreground)
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, JPSpace.m)
        .frame(maxWidth: .infinity, minHeight: JPHeight.row)
        .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
    }

    /// 行動の札の名前の字（13 の太字・字の大きさの設定に追従）。字が入るかを測る `ActionRowFitProbe` も同じ字で組む
    static let actionTitleFont: Font = .footnote.weight(.semibold)

    /// 行動の札の高さ（板 64）・印の大きさ（板 18）
    nonisolated static let actionHeight: CGFloat = JPHeight.tallRow
    nonisolated static let actionIconSize: CGFloat = 18
    /// 札の行の幅の割合。所要時間が付く「経路」だけ広い（板の 1.4 対 1）
    nonisolated static let tileWeights: [CGFloat] = [1.4, 1, 1]
    /// 札の名前と、右の所要時間の間
    nonisolated static let noteGap: CGFloat = 6

    /// 数え札。**数えたものだけ**に使う
    static func statPill(icon: String, value: String, label: String) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption)
                Text(value).font(.headline)
            }
            .foregroundStyle(WebTheme.foreground)
            Text(label)
                .font(.caption)  // 標準で 12pt（本文の最小）・字の大きさの設定に追従
                .foregroundStyle(WebTheme.faint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, JPSpace.s)
        // v2 の札（surface-1・白 8% の縁・角 16）
        .jpCardFace()
    }

    /// 節の見出し。**v2（2026-10-14・板 SpotDetail の節）**: 真鍮の眉ラベルと消えていく線（`JPEyebrowLine`・
    /// 任意）→ 明朝 22 の見出し。黒地の上だけで使う（真鍮）
    ///
    /// 形は共通の `JPSectionHeading`（2026-10-14 判断: 同じ形を2つ持たない）。題は件数入りで長くなるので
    /// 行を切らない（`titleLineLimit: nil`）
    ///
    /// - Parameters:
    ///   - eyebrow: 眉の字（「ABOUT」「LIGHT · 時間帯」）。無ければ見出しだけ
    ///   - spoken: 眉の読み上げ（英字の眉を日本語で読ませる）
    static func sectionHeader(_ title: String, eyebrow: String? = nil, spoken: String? = nil) -> some View {
        sectionHeader(title, eyebrow: eyebrow, spoken: spoken) { EmptyView() }
    }

    /// 眉の行の右に、押す物を1つ置く形（「見どころを聞く」）
    static func sectionHeader<Trailing: View>(_ title: String, eyebrow: String? = nil, spoken: String? = nil,
                                              @ViewBuilder trailing: () -> Trailing) -> some View {
        JPSectionHeading(eyebrow: eyebrow, spoken: spoken, title: title, titleLineLimit: nil) { trailing() }
            .padding(.horizontal, JPSpace.m)
    }

    /// 近くの撮影地の札（表紙つき）
    static func nearbyCard(_ other: DerivedSpot.Place, km: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .overlay {
                    RemoteImage(url: other.cover?.gridImageURL, alignment: .center)
                }
                .clipped()
            VStack(alignment: .leading, spacing: 3) {
                Text(LocationMatch.display(other.label))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                // **距離は計算したもの。** 言い方は「近くの写真」と
                // 同じ関数に寄せる（`NearbyPhotos.label`）——2つ持つと、
                // 同じ距離が画面によって「約42.7km」と「約43km」に割れる
                Text(NearbyPhotos.label(km: km))
                    .font(JPFont.meta)
                    .foregroundStyle(WebTheme.text3)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 180)
        // v2 の札（surface-1・白 8% の縁・角 14）
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
    }
}
