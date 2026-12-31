import SwiftUI
import UIKit
#if canImport(CoreText)
import CoreText
#endif

/// 書体。**見出しは明朝、本文はシステム、数字はシステムの等幅数字。**
///
/// | 役割 | 書体 | 同梱 |
/// |---|---|---|
/// | 見出し（写真の題・画面の題・名前） | Shippori Mincho B1 Bold | JIS 第1水準まで（2.7 MB・`Tools/make-display-font.py`。はじめから効く機能の字形だけ・2026-11-26） |
/// | 本文・ボタン・注記 | SF Pro ＋ ヒラギノ角ゴ（システム） | しない |
/// | 数字（撮影情報・距離・件数）・眉ラベル | SF Pro（システム）＋等幅の数字（`.monospacedDigit()`）。regular / medium、統計の大きい数字は semibold | しない（2026-10-02 に IBM Plex Mono から替えた） |
/// | ワードマーク | New York Bold 22・白1色（`docs/BRAND.md`） | しない |
/// | ストーリーの文字の「手書き風」 | Klee One SemiBold | JIS 第1水準まで（2.2 MB・同じスクリプト）。`TextOverlay.Face` だけが使う |
/// | ストーリーの文字の「マーカー」「丸文字」 | Yusei Magic・Hachi Maru Pop | JIS 第1水準まで（1.3 MB・1.8 MB・同じスクリプト）。`TextOverlay.Face` だけが使う |
///
/// **どれも `relativeTo:` を付けて、文字サイズの設定（Dynamic Type）に追従させる。**
/// 固定の大きさにすると、大きい文字を選んでいる人にだけ見出しが小さく残る。
///
/// ⚠️ **削った明朝に無い字は、端末のゴシックで出る。** 第1水準の外
/// （髙・﨑・第2水準の地名）がそれに当たる。本番の39枚の題と撮影地では
/// 212字中「諧」の1字だけ（2026-09-25 に数えた）。明朝へ落とす
/// （`UIFontDescriptor.cascadeList`）には `UIFont` を経由する必要があり、
/// そうすると Dynamic Type への追従を画面ごとに自前で書くことになる。
/// **追従の方を取った。** 大きさを固定する所（共有の絵の焼き込み・本棚の背）だけは、語ぜんぶを
/// 端末の明朝にする（`mincho(_:for:)`・`fixedMincho(_:for:)`）。
///
/// ⚠️ **明朝は 18pt 未満に使わない。** 黒地の上の細い横画は小さいと潰れる。
/// 例外: 旅の本棚の背の字（県名 15pt・月 12pt）は、owner が選んだ案A（2026-12-10）を取った（Bold を使う・`TripBookshelf`）
enum JPFont {

    /// 見出しの明朝。`Info.plist` の `UIAppFonts` に載っている名前（PostScript 名）
    static let displayName = "ShipporiMinchoB1-Bold"

    /// 見出し（明朝）。既定は画面の題の大きさ
    static func display(_ size: Double = 26, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom(displayName, size: size, relativeTo: style)
    }

    // MARK: 字の段（v2 の板 02・大きさは `JPTypeScale`）

    /// 写真の題（詳細画面のいちばん大きい見出し・v2 の Display 32）
    static let photoTitle = display(JPTypeScale.display, relativeTo: .largeTitle)
    /// 画面の題・人の名前（Title 1 · 26）
    static let screenTitle = display(JPTypeScale.title1, relativeTo: .title)
    /// カードの題・節の見出し（Title 2 · 22）
    static let cardTitle = display(JPTypeScale.title2, relativeTo: .title2)
    /// 空・失敗の状態の見出し（v2 Components 06 の 20）
    static let stateTitle = display(JPTypeScale.stateTitle, relativeTo: .title3)
    /// 格子・一覧の題。**明朝の下限**（Title 3 · 18）
    static let rowTitle = display(JPTypeScale.title3, relativeTo: .title3)

    /// ナビ・シートの題（Headline · SF 600 · 17）
    static let headline = Font.headline
    /// 本文・説明文（Body · SF 400 · 15）。**v2 の本文は 15**——`.body`（17）ではなく `.subheadline`
    static let body = Font.subheadline
    /// ボタン・作者名（Callout · SF 600 · 15）
    static let bodyEmphasis = Font.subheadline.weight(.semibold)
    /// 削除の確かめの札のボタン（Body · SF 600 · 17・文字の大きさに追従）。板の系統の確認の「削除する」と同じ 17
    /// （2026-11-21 判断・札 #679・`JPOutlineSize.confirm`）
    static let confirmButton = Font.body.weight(.semibold)
    /// 副文・文字ボタン（Footnote · 13）
    static let footnote = Font.footnote
    /// 注記（Caption · 12）。**本文系の最小**
    static let caption = Font.caption
    /// 大きな数字（旅の記録の距離・旅の一冊・反応・保存した旅の容量。板は 30、出るのは `.title` の 28——
    /// `JPTypeScale.figureLarge`）。**太さは数の段（`statNumber`）と同じ semibold**（2026-10-14 owner
    /// 「旅の記録のフォントが細いので他のと統一したい」。板の SF 300 の細い数字はやめた）
    static let figureWeight: Font.Weight = .semibold
    static let figureLarge = number(JPTypeScale.figureLarge, weight: figureWeight, relativeTo: .title)
    /// 撮影情報・座標・時刻（Meta · 12・等幅）
    static let meta = mono(JPTypeScale.meta)

    /// 数字。撮影情報・距離・件数。**SF Pro ＋ 等幅の数字**（桁がそろう・iOS の
    /// ヘルスケアや写真の数字と同じ素直な形）。名前は昔の等幅書体の名残で `mono` のまま
    /// （呼ぶ側 50 か所を触らないため）。
    ///
    /// **2026-10-02 判断: `Font.system(<文字の種類>, weight:)` に `.monospacedDigit()` を付ける。**
    /// `size` は「いちばん近い大きさの文字の種類」を選ぶのに使い（`numberStyle`）、
    /// 出る大きさはその種類の標準（大きさの設定が既定のとき 11/12/13/15/16/17/20/22/28/34pt）。
    /// 頼まれた大きさとは最大 2pt ずれるが、それを許して Dynamic Type への追従を取った。
    /// - `Font.system(size:weight:design:)` は文字サイズの設定に追従しないので使わない
    /// - `.custom` で SF を名前で引くのは非公開の名前に頼るので使わない
    /// - `UIFontMetrics` で拡大した `UIFont` から作る `Font` は作った時の大きさで止まり、
    ///   `static let` に置くと設定を変えても追従しない
    ///
    /// - Parameter style: 近さが同じ2つのどちらを取るか迷ったときの決め手（無ければ大きい方）
    static func mono(_ size: Double = 12, medium: Bool = false,
                     relativeTo style: Font.TextStyle = .caption) -> Font {
        number(size, weight: medium ? .medium : .regular, relativeTo: style)
    }

    static func number(_ size: Double, weight: Font.Weight,
                       relativeTo style: Font.TextStyle = .caption) -> Font {
        Font.system(numberStyle(size: size, relativeTo: style), weight: weight).monospacedDigit()
    }

    /// 文字の種類の標準の大きさ（大きさの設定が既定＝Large のとき。Apple の HIG の表）。
    /// `headline` は `body` と同じ 17pt で太さだけ違うので選ばない
    static let standardSizes: [(style: Font.TextStyle, size: Double)] = [
        (.caption2, 11), (.caption, 12), (.footnote, 13), (.subheadline, 15), (.callout, 16),
        (.body, 17), (.title3, 20), (.title2, 22), (.title, 28), (.largeTitle, 34),
    ]

    /// 頼まれた大きさにいちばん近い文字の種類。同じ近さなら `style`、それも無ければ大きい方
    static func numberStyle(size: Double, relativeTo style: Font.TextStyle) -> Font.TextStyle {
        var best = standardSizes[0]
        for candidate in standardSizes.dropFirst() {
            let d = abs(candidate.size - size), bestD = abs(best.size - size)
            if d < bestD || (d == bestD && best.style != style) {
                best = candidate
            }
        }
        return best.style
    }

    /// 統計の大きい数字（投稿・フォロワー・km）。**title3（20pt）の semibold**——白い大きい数字を
    /// SF らしく締める（2026-10-02 の owner の好み）
    static let statNumber = Font.system(.title3, weight: .semibold).monospacedDigit()

    /// 眉ラベルの字（SF 600 · 11・等幅の数字）。`jpEyebrow()` と `JPEyebrowLine` が使う
    static let eyebrow = number(JPTypeScale.eyebrow, weight: .semibold, relativeTo: .caption2)

    /// ワードマーク「Journey Photo」。**サイトと同じ New York Bold 22・固定**
    /// （ロゴは文字サイズの設定で伸び縮みさせない。`docs/BRAND.md`）
    static let wordmark = Font.system(size: 22, weight: .bold, design: .serif)

    // MARK: 同梱の明朝に無い字（2026-12-10 判断: 共有の絵の描き手ごとに写していた同じ関数を、ここ1か所にまとめた）

    /// 明朝の `UIFont`（共有の絵に焼き込む字）。同梱の Shippori Mincho B1（JIS 第1水準まで）に無い字が1つでもあれば、
    /// **語ぜんぶを端末の明朝にする**（1語の中で字の形が混ざらないように。啓蟄の「蟄」・地名の「髙」など）
    static func mincho(_ size: CGFloat, for text: String) -> UIFont {
        if let font = UIFont(name: displayName, size: size), covers(font, text) { return font }
        let base = UIFont.systemFont(ofSize: size, weight: .bold)
        return base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? base
    }

    /// 大きさを固定した明朝の `Font`（旅の本棚の背の縦の字・大きな文字の設定で伸ばさない所だけ）。決まりは `mincho(_:for:)` と同じ
    static func fixedMincho(_ size: Double, for text: String) -> Font {
        if let font = UIFont(name: displayName, size: size), covers(font, text) { return .custom(displayName, fixedSize: size) }
        return .system(size: size, weight: .bold, design: .serif)
    }

    /// 文字の大きさの設定に付いて伸びる明朝。決まりは `mincho(_:for:)` と同じ（「真鍮」の「鍮」が同梱の明朝に無い）
    static func display(_ size: Double, relativeTo style: Font.TextStyle, for text: String) -> Font {
        if let font = UIFont(name: displayName, size: size), covers(font, text) { return display(size, relativeTo: style) }
        return .system(style, design: .serif, weight: .bold)
    }

    /// 書体が字をすべて持っているか
    static func covers(_ font: UIFont, _ text: String) -> Bool {
        #if canImport(CoreText)
        var units = Array(text.utf16)
        guard !units.isEmpty else { return true }
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(font as CTFont, &units, &glyphs, units.count)
        #else
        return true
        #endif
    }
}

/// 文字の種類の標準に無い大きさ（板の 14 など）を、**文字の種類と同じだけ伸び縮みさせて**出す。
///
/// 2026-10-16 判断: `@ScaledMetric` で大きさを伸ばしてから SF を当てる。`Font.system(size:)` を
/// そのまま書くと文字サイズの設定に付いてこない（`StoryDynamicTypeTests`）。`@ScaledMetric` は
/// 画面の `dynamicTypeSize` を読むので、写真の上の飾りの上限（`StoryViewerView.chromeTypeLimit`）も効く
struct JPScaledSystemFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight

    init(size: CGFloat, weight: Font.Weight, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight))
    }
}

extension Text {

    /// 眉ラベルの字（`Text(eyebrow: L("1日目", "Day 1")).jpEyebrow()`）。**字に合う字間を `Text` に付ける**
    /// （和文は詰める・`JPTypeScale.eyebrowTracking(for:)`・2026-11-23 判断）。`Text` に付けた字間は、
    /// 外の `jpEyebrow()` の字間（英字の 0.14em）より優先される。英字だけの決まった字（"PRO"）は `Text("PRO")` のままでよい
    ///
    /// 英字と和文が混ざった眉（「SHARED ALBUM　招待されています」）は、英字の語に 0.14em・和文の語に 0.04em を
    /// 付けて `Text` をつなぐ（`JPTypeScale.eyebrowRuns`。つないでも1つの `Text` なので、折り返し・読み上げは割れない）
    init(eyebrow text: String) {
        var joined: Text?
        for run in JPTypeScale.eyebrowRuns(text) {
            let piece = Text(run.text).tracking(CGFloat(run.tracking))
            joined = joined.map { $0 + piece } ?? piece
        }
        self = joined ?? Text(text)
    }
}

extension View {

    /// `size` の SF を、`style` の文字の種類と同じだけ伸び縮みさせて当てる（`JPScaledSystemFont`）
    func jpSystemFont(_ size: CGFloat, weight: Font.Weight = .regular,
                      relativeTo style: Font.TextStyle = .subheadline) -> some View {
        modifier(JPScaledSystemFont(size: size, weight: weight, relativeTo: style))
    }

    /// 眉ラベル（`TODAY'S THEME`・`TRIP BOOK` の類）。SF Pro・字間を空けた小さい大文字。
    /// 11pt（caption2）は本文系の最小 12pt の、眉ラベルだけの例外。
    ///
    /// **v2（2026-10-14）: medium → semibold・字間 0.14em（1.54pt）**（板 02 の Eyebrow · SF 600 · 11）。
    /// 黒地で右へ消えていく線まで付けるなら `JPEyebrowLine`。
    ///
    /// **色は呼ぶ側が決める。** 黒地の上なら真鍮、**写真の上なら白**
    /// （真鍮は夕日の写真の上で 1.03 まで落ちる）。
    func jpEyebrow() -> some View {
        self
            .font(JPFont.eyebrow)
            .tracking(JPTypeScale.eyebrowTracking)
            .textCase(.uppercase)
    }
}
