import SwiftUI

/// カードの見た目の決まり（**2026-10-16 判断（owner が案C を選んだ）**・板 AltC・CardKinds。
/// **2026-10-17 判断（owner「マルス券いいね」）**: 表と裏を候補の板 `Plain.dc.html` の「1. マルス券」と「裏」の寸法に
/// した）。テストで見張る
enum PassCardStyle {
    /// 束を開いた画面のカード（板 300×430・角 14・写真 214）
    static let deckSize = CGSize(width: 300, height: 430)
    static let deckCorner: CGFloat = 14
    /// 写真の高さ（マルス券の板 214。案C の 250 から下げて、欄の格子の場所を空けた）
    static let photoHeight: CGFloat = 214
    /// ホームの束の1枚（板 92×128・角 9・写真 76）
    static let stackSize = CGSize(width: 92, height: 128)
    static let stackCorner: CGFloat = 9
    /// 縁の真鍮の濃さ（板 rgba(201,166,107,.5)）
    static let edgeOpacity = 0.5
    static let footerLineOpacity = 0.35
    /// 破線・改札の穴の縁（板 .5）
    static let dashOpacity = 0.5
    /// 写真の下端の細い真鍮の線（マルス券の板 .55）。**写真の下の黒い地に引く**（写真には重ねない）
    static let photoRuleOpacity = 0.55
    /// 裏の帯の下の真鍮の線（板 .45）
    static let bandRuleOpacity = 0.45
    /// 裏の帯の高さ（板 44）。地は `WebTheme.accentSoft`（案内の帯）
    static let bandHeight: CGFloat = 44
    /// きっぷの地（板 #0E0D0B・黒に少し暖色を混ぜた紙）
    static let face = Color(red: 14 / 255, green: 13 / 255, blue: 11 / 255)
    /// 「遠くから」の縁の沈む側（板 #3A3020）
    static let farEdgeLow = Color(red: 58 / 255, green: 48 / 255, blue: 32 / 255)

    // MARK: 字組（マルス券の板）
    //
    // 2026-10-17 判断: きっぷの表と裏の字は**固定の大きさ**で描き、文字を大きくする設定では変わらない（区間の地名と
    // 同じ考え）。札は寸法の決まった物で、字だけ大きくすると欄の格子や裾の行が札からはみ出す。
    // **中身は読み上げで全部読める**（区間・欄・空の欄の「なし」・裏のひとことと裾まで）。だから表と裏には
    // `.dynamicTypeSize` を付けない（固定の字には効かず、効くように見えて紛らわしい）。小さなきっぷも同じ
    // （2026-10-17 判断: マルス券の縮小版にしたので、帳の札も固定の字にした・読み上げは札のボタンの名前）。
    // 板の明朝 15・12 は CLAUDE.md の明朝の下限 18 より小さいが、owner が選んだ板の字組を取った（本文系 12 は割らない）

    /// 内側の余白（板 左右 18・表の上 13・下 12）と、表の行の間（板 9）
    static let inset: CGFloat = 18
    static let frontTop: CGFloat = 13
    static let frontBottom: CGFloat = 12
    static let frontSpacing: CGFloat = 9
    /// 「乗車券」「ご案内」（明朝 15・字間 0.3em・真鍮）
    static let headSize: CGFloat = 15
    static let headTracking: CGFloat = 0.3
    /// No.（SF 600 11・字間 0.12em・等幅数字・真鍮）
    static let numberSize: CGFloat = 11
    static let numberTracking: CGFloat = 0.12
    /// 名前・経由（12）
    static let metaSize: CGFloat = 12
    /// 表の欄（ラベル 11・値 13）と、欄の上下の余白（板 8）
    static let fieldLabelSize: CGFloat = 11
    static let fieldValueSize: CGFloat = 13
    static let fieldPadding: CGFloat = 8
    /// 右下の「ずっと有効」（12・字間 0.04em）。板は 11・0.08em だが、本文系の下限 12 を守る（2026-10-17 判断）。
    /// 大きくした分、字間を詰めて名前の幅を残す
    static let validitySize: CGFloat = 12
    static let validityTracking: CGFloat = 0.04
    /// 裏: 余白と行の間（板 18・14）・作品名（明朝 18）・欄（ラベル 12・値 14）・裾（12・字間 0.06em）。
    /// 裾は板の 11 から本文系の下限 12 に上げ（2026-10-17 判断）、その分の縦を上の余白（18 → 16）から取った
    static let backPadding: CGFloat = 18
    static let backTop: CGFloat = 16
    static let backSpacing: CGFloat = 14
    static let backTitleSize: CGFloat = 18
    static let backLabelSize: CGFloat = 12
    static let backValueSize: CGFloat = 14
    /// 裏の欄の間（板 12）・ひとこと（板 15）
    static let backFieldGap: CGFloat = 12
    static let noteSize: CGFloat = 15
    static let footnoteSize: CGFloat = 12
    static let footnoteTracking: CGFloat = 0.06

    // MARK: 裏の欄の値の行数（2026-10-18）
    //
    // 「有効」の値（`PassTicket.validity`「ずっと（帳に綴じる）」）は 14pt で幅がおよそ 140 あり、欄（126）に1行では
    // 入らず末尾が「…」で切れていた。**字は縮めず、この欄だけ2行まで許す**（日本語は折れ目を改行で決めてある）。行は上でそろえる（`HStack(alignment: .top)`）
    // ので、隣の欄と格子は崩れず、増えた1行ぶんは作品名と欄の間の空き（Spacer）が受け持つ

    /// 欄の値の行数の上限。「有効」だけ2行、ほかは1行（入らなければ末尾を「…」）
    nonisolated static func backValueLines(_ field: PassTicket.Field) -> Int {
        [PassTicket.validityJa, PassTicket.validityEn].contains(field.value) ? 2 : 1
    }

    /// 本文の字（SF・ヒラギノ角ゴ）の幅の見積もり: 和文は1字＝1em、欧文・数字・記号は `bodyLatinEm`
    nonisolated static let bodyLatinEm = 0.56
    nonisolated static func bodyEms(_ text: String) -> Double {
        text.reduce(0) { $0 + ($1.isASCII ? bodyLatinEm : 1) }
    }

    /// 語の切れ目で折った行（見積もり）。改行（`\n`）はそこで折る。欧文は空白で区切った語を詰め、和文の
    /// ひと続き（空白の無いまとまり）は1語として扱う。**1語が幅に入らなければ nil**（＝語の途中で折れる）
    nonisolated static func wrappedLines(_ text: String, size: Double, width: Double) -> [String]? {
        var lines: [String] = []
        for paragraph in text.components(separatedBy: "\n") {
            var line = ""
            for word in paragraph.split(separator: " ").map(String.init) {
                guard bodyEms(word) * size <= width else { return nil }
                let joined = line.isEmpty ? word : line + " " + word
                if bodyEms(joined) * size <= width {
                    line = joined
                } else {
                    lines.append(line)
                    line = word
                }
            }
            lines.append(line)
        }
        return lines
    }

    /// 裏の欄1つの値に使える幅（券面ごと・いちばん狭い欄）。札 300 − 左右の内側 18 × 2 を2つに分け、
    /// 罫で区切る券面は罫の右の字下げ、型押しの欄は箱の内側の余白を引く（`PassBackFields`）
    nonisolated static func backValueWidth(_ style: PassTicketFaceStyle) -> Double {
        let inner = 300 - Double(backPadding) * 2
        let column = (inner - Double(backFieldGap)) / 2
        switch style {
        case .mars, .greatCircle, .urushi: return column
        case .brassPlate, .foilHard: return column - Double(PassBackFields.ruleIndent)
        case .leather: return column - Double(PassBackFields.debossPadding) * 2
        }
    }

    // MARK: 裏の縦の配分（2026-10-18 の見直し・札 #306）
    //
    // 札は 430 で決まっていて、作品名（2行まで）・ひとこと（`PassExchange.noteLimit` 字＝2行）・注記（2行）・
    // 「有効」（2行）・裾（2行）が**全部いちばん長いとき**でも、どれも「…」で切れずに収まるよう縦を配る。
    // 見積もりの行の高さは字の大きさ × `minchoLineHeight`（明朝）・`bodyLineHeight`（本文）。
    // **実機の字の高さでは測っていない**（Linux の見積もり）。画面写真で確かめる

    /// 行の高さの見積もり（字の大きさに掛ける）
    nonisolated static let minchoLineHeight = 1.4
    nonisolated static let bodyLineHeight = 1.25

    /// 裏の縦の寸法（券面ごと）。`PassBackLayout`・`PassBackFields` はこの値で描く（見積もりと描き方を1つにする）
    struct BackMetrics: Equatable {
        /// 帯を札の上から離す（26: ステッチの内側）
        var bandTop: CGFloat = 0
        /// 帯（44）の中で字を下げる（21: 覆輪の内側）
        var bandInnerTop: CGFloat = 0
        /// 帯の下の線の太さ（線が無ければ 0）
        var rule: CGFloat = JPStroke.hairline
        /// 本文の上の余白
        var bodyTop: CGFloat = PassCardStyle.backTop
        /// 本文の段の間
        var spacing: CGFloat = PassCardStyle.backSpacing
        /// 欄の上の余白（上の線から値まで）。型押しの欄は 0（箱の中の余白で取る）
        var fieldTop: CGFloat = PassCardStyle.backFieldGap
        /// 欄の箱の上下の余白（型押しの欄だけ）
        var cellVertical: CGFloat = 0
        /// 破線の太さ
        var dash: CGFloat = 1
    }

    nonisolated static func backMetrics(_ style: PassTicketFaceStyle) -> BackMetrics {
        switch style {
        case .mars, .greatCircle:
            return BackMetrics()
        case .brassPlate:
            return BackMetrics(rule: 2, bodyTop: backTop - 1)
        case .foilHard:
            return BackMetrics(rule: 2, bodyTop: backTop - 1)
        case .urushi:
            return BackMetrics(bandInnerTop: 4, rule: 1.5)
        case .leather:
            // 帯をステッチの内側へ 16 下げ、箱の上下 6 を足した分を、段の間（14 → 10）と本文の上（16 → 12）で返す
            return BackMetrics(bandTop: 16, rule: 0, bodyTop: backTop - 4, spacing: 10, fieldTop: 0, cellVertical: 6,
                               dash: 1.2)
        }
    }

    /// いちばん長い中身のときの裏の高さの見積もり（430 以下なら、どれも切れずに収まる）
    nonisolated static func worstBackHeight(_ style: PassTicketFaceStyle) -> Double {
        let m = backMetrics(style)
        let body = bodyLineHeight
        let label = Double(backLabelSize) * body
        let value = Double(backValueSize) * body
        let title = 2 * Double(backTitleSize) * minchoLineHeight
        let note = 2 * Double(noteSize) * body + 5 + Double(JPSpace.xxs) + 2 * label
        let cell = 2 * Double(m.cellVertical) + label + 2
        let fields = Double(m.fieldTop) + (cell + 2 * value) + Double(backFieldGap) + (cell + value)
        let footnote = 2 * Double(footnoteSize) * body + 4
        let gaps = 5 * Double(m.spacing)
        return Double(m.bandTop) + Double(bandHeight) + Double(m.rule) + Double(m.bodyTop) + title + note + fields
            + Double(m.dash) + footnote + gaps + Double(backPadding)
    }

    /// 区間の地名（明朝 30）。長い地名は縮める——**明朝 13 まで**。
    ///
    /// 2026-10-16 判断（読み直し）: 発・着の両方を自分で書く（6 字＋6 字）と、明朝の下限 18（× 0.6）では片側
    /// 5 字ほどしか入らなかった。区間の地名だけ、明朝の下限を下げる（大きな札の中の見出しで、本文系の
    /// 12pt は割らない）。収まるかは `routeFits` で数えて見張る。
    ///
    /// 2026-10-17 判断（マルス券）: 名の後ろに「発」「着」（明朝 12）を添えるので、片側の欄にその分（`markWidth`）
    /// が要る。矢印と欄の幅は板（98・68・98）のまま、下限を 15 から 13 に下げた（6 字＋「発」が 98 に収まる）
    static let routeSize: Double = 30
    static let routeMinSize: Double = 13
    /// 区間の並びの幅（きっぷ 300 − 左右の内側 18 × 2）・矢印の幅・矢印の左右のすき間
    static let routeWidth: Double = 264
    static let arrowWidth: Double = 56
    static let arrowGap: Double = 6
    /// 「発」「着」の大きさ（明朝 12・text-2）と、名とのすき間（板 2）
    static let markSize: Double = 12
    static let markGap: Double = 2

    /// 明朝は1字がほぼ1字幅（全角）。両側に `chars` 字ずつを、いちばん縮めた大きさで並べて収まるか
    /// （片側の欄 `routeColumnWidth` に `chars` 字と「発」が入るか。左右は同じ幅なので片側で数えれば足りる）
    nonisolated static func routeFits(chars: Int) -> Bool {
        Double(chars) * routeMinSize + markWidth(origin: PassTicket.originMark, destination: PassTicket.destinationMark)
            <= routeColumnWidth
    }

    /// 区間の左右の欄の幅（並びの幅から矢印とすき間を引いて半分）。**矢印をいつもカードの中央に置く**
    nonisolated static var routeColumnWidth: Double { (routeWidth - arrowWidth - arrowGap * 2) / 2 }

    /// 片側の欄で「発」「着」（英語は from / to）とすき間が取る幅。長い方で数える（左右の大きさをそろえるため）
    nonisolated static func markWidth(origin: String, destination: String) -> Double {
        let ems = max(routeEms(origin), routeEms(destination))
        return ems > 0 ? ems * markSize + markGap : 0
    }

    /// 字の幅を全角1字＝1 で数える（明朝の和文は 1・欧文と数字は `latinEm`）。
    /// 欧文は字ごとの幅が違うので少し広めに見積もる
    nonisolated static let latinEm = 0.62
    nonisolated static func routeEms(_ text: String) -> Double {
        text.reduce(0) { $0 + ($1.isASCII ? latinEm : 1) }
    }

    /// 区間の発・着の並べ方（**2026-10-16 判断**・owner「東京 ──→ フランス で左右の幅も字の大きさもそろわない」）。
    ///
    /// 前は発・着がそれぞれ `minimumScaleFactor` で別々に縮み、長い方だけ小さくなり、矢印も中央からずれた。
    /// - 矢印はいつも並びの中央（`arrowCenter` = 並びの幅の半分）
    /// - 発・着は同じ幅の左右の欄。**発は欄の中で右寄せ・着は左寄せ**（矢印に寄せて「東京発 → フランス着」を
    ///   一続きに読ませる）
    /// - 字の大きさは**発・着で同じ**: 長い方が「発」「着」と一緒に欄に収まる大きさ（`routeSize` まで・下限 `routeMinSize`）
    struct RouteLayout: Equatable {
        /// 発・着の両方の字の大きさ
        let fontSize: Double
        /// 左右の欄の幅（同じ）
        let columnWidth: Double
        /// 矢印の中心（並びの左端から）
        let arrowCenter: Double
        /// 片側の欄で「発」「着」が取る幅（名に使えるのは `columnWidth − markWidth`）
        let markWidth: Double
    }

    /// `width` と `maxSize` は特別な券面（2026-10-17・モックの区間は幅 260・明朝 24.5）。マルス券は既定のまま。
    /// `minSize`・`arrow`・`slack` は小さなきっぷ（`PassMiniTicket`・2026-10-17）。並べ方の決まりは大きい札と同じ。
    /// `slack` は欄に残す余裕（字幅の見積もりが外れても「…」で切れないように）
    nonisolated static func routeLayout(origin: String, destination: String,
                                        marks: (origin: String, destination: String) =
                                            (PassTicket.originMark, PassTicket.destinationMark),
                                        width: Double = routeWidth, maxSize: Double = routeSize,
                                        minSize: Double = routeMinSize,
                                        arrow: (width: Double, gap: Double) =
                                            (PassCardStyle.arrowWidth, PassCardStyle.arrowGap),
                                        slack: Double = 0) -> RouteLayout {
        let column = (width - arrow.width - arrow.gap * 2) / 2
        let longest = max(routeEms(origin), routeEms(destination))
        let marked = markWidth(origin: marks.origin, destination: marks.destination)
        let room = column - marked - slack
        let size = longest > 0 ? min(maxSize, max(minSize, room / longest)) : maxSize
        return RouteLayout(fontSize: size, columnWidth: column,
                           arrowCenter: column + arrow.gap + arrow.width / 2, markWidth: marked)
    }

    // MARK: 小さなきっぷ（帳の札・ホームの束・**2026-10-17 判断**: マルス券の縮小版）
    //
    // 地・写真の窓・縁は大きい札と同じ決まり（`PassFaceGround`・`PassTicketEdge`）を縮めて使う。字は縮めない
    // （本文系 12・番号と種類の言葉だけ 11）。入らない欄（経由・日付／区間／回数・ずっと有効）は省く。
    // 「発」「着」の字（12）も 100pt 幅の札には入らないので省き、矢印で向きを言う（読み上げは今と同じ）。
    // 字は表と裏と同じく固定の大きさ（文字を大きくする設定では変わらない・札からはみ出さない）

    /// 左右の内側の余白・行の間
    static let miniInset: CGFloat = 4
    static let miniSpacing: CGFloat = 2
    /// 「乗車券」（明朝 12・字間は表と同じ 0.3em）
    static let miniHeadSize: CGFloat = 12
    /// 区間の地名（明朝 14 から、長い地名は本文系の下限 12 まで。発・着は同じ大きさ）
    static let miniRouteSize: Double = 14
    static let miniRouteMinSize: Double = 12
    /// 区間の矢印（幅 8・左右のすき間 1）。ホームの束（92）でも3字の地名が 12 で、1pt 以上の余裕を持って入る幅を残す
    static let miniArrow: (width: Double, gap: Double) = (8, 1)
    /// 区間の欄に残す余裕（2026-10-17 の見直し: 束の3字がぴったりで余裕が無かった）
    static let miniRouteSlack: Double = 1
    /// 小さなきっぷの角（板の束 9）。特別な券面は表の角の比で（`PassMiniTicket.corner`）
    static let miniCorner: CGFloat = stackCorner

    /// 小さなきっぷの区間（`routeLayout` を幅だけ変えて使う・「発」「着」は省く）
    nonisolated static func miniRoute(origin: String, destination: String, width: Double) -> RouteLayout {
        routeLayout(origin: origin, destination: destination, marks: ("", ""), width: width,
                    maxSize: miniRouteSize, minSize: miniRouteMinSize, arrow: miniArrow, slack: miniRouteSlack)
    }
}
