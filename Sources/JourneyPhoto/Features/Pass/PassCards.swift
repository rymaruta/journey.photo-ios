import SwiftUI

/// 種類ごとの縁（板 CardKinds: ふつう＝細い線・はじめて＝光る真鍮・また会えた＝2本線・遠くから＝沈む真鍮）。
/// **色だけで伝えない**: 眉ラベルの言葉（`PassTicket.eyebrow`）と裏の「回数」でも言う。
///
/// 🔴 **線はカードの外側に描く**（2026-10-16 の読み直し）。`strokeBorder` で内側に引くと、写真の上に真鍮が
/// 重なる（真鍮は黒い地の上だけ）。線の太さの分だけ外へ広げた形に引き、写真には一筋もかけない。
/// 「はじめて」の光も、カードの後ろに敷く（`PassTicketGlow`）——写真の上に光を落とさない
struct PassTicketEdge: View {
    let kind: PassTicket.Kind
    var corner: CGFloat = PassCardStyle.deckCorner
    /// 回しているときの光の位置（`SpinMotion.shine`）。nil なら光らない
    var shine: Double? = nil

    /// 線の太さ（種類ごと）
    nonisolated static func width(_ kind: PassTicket.Kind) -> CGFloat {
        switch kind {
        case .plain, .again: return JPStroke.hairline
        case .first: return JPStroke.emphasis
        case .far: return 1.5
        }
    }

    /// 「また会えた」の外の2本目まで（黒 3 のすき間＋線 1）
    static let secondRingGap: CGFloat = 3

    private var lineWidth: CGFloat { Self.width(kind) }
    private var outer: CGFloat { corner + lineWidth }
    private var secondOuter: CGFloat { corner + lineWidth + Self.secondRingGap + JPStroke.hairline }
    private var secondInset: CGFloat { -(lineWidth + Self.secondRingGap + JPStroke.hairline) }
    private var firstInset: CGFloat { -lineWidth }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: outer)
        Group {
            switch kind {
            case .plain:
                shape.strokeBorder(WebTheme.accent.opacity(PassCardStyle.edgeOpacity), lineWidth: lineWidth)
            case .first:
                shape.strokeBorder(LinearGradient(colors: WebTheme.accentMetal + [WebTheme.accentMetal[0]],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing),
                                   lineWidth: lineWidth)
            case .again:
                shape.strokeBorder(WebTheme.accent.opacity(PassCardStyle.edgeOpacity), lineWidth: lineWidth)
            case .far:
                shape.strokeBorder(LinearGradient(colors: [WebTheme.accent, PassCardStyle.farEdgeLow],
                                                  startPoint: .top, endPoint: .bottom),
                                   lineWidth: lineWidth)
            }
        }
        .overlay {
            if let light = PassTicketShine.style(at: shine) {
                shape.strokeBorder(light, lineWidth: lineWidth)
            }
        }
        .padding(firstInset)
        .overlay {
            if case .again = kind {
                // 外にもう1本（黒 3 のすき間を空けて）
                RoundedRectangle(cornerRadius: secondOuter)
                    .strokeBorder(WebTheme.accent.opacity(0.45), lineWidth: JPStroke.hairline)
                    .padding(secondInset - firstInset)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 回したときに縁と破線を流れる光（`SpinMotion.shine` の位置に細い明るい帯）。**真鍮の線の上だけ**に乗せる
/// （縁はカードの外・破線は黒い地の上。写真には乗せない）。位置が 0〜1 から外れていれば出さない
enum PassTicketShine {
    static let halfWidth = 0.12

    static func stops(at position: Double) -> [Gradient.Stop]? {
        guard position > -halfWidth, position < 1 + halfWidth else { return nil }
        let lo = max(0, position - halfWidth), hi = min(1, position + halfWidth)
        let mid = min(max(position, lo), hi)
        guard lo < mid || mid < hi else { return nil }
        let bright = WebTheme.accentMetal[0]
        return [Gradient.Stop(color: Color.clear, location: lo), Gradient.Stop(color: bright, location: mid),
                Gradient.Stop(color: Color.clear, location: hi)]
    }

    @MainActor
    static func style(at position: Double?) -> LinearGradient? {
        guard let position, let stops = stops(at: position) else { return nil }
        return LinearGradient(stops: stops, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// カードの後ろの地と光（「はじめて」だけ真鍮の光・ほかは黒の影）。**カードの後ろに敷く**ので、
/// 不透明なカードの下に隠れて、光は外側にだけ出る
struct PassTicketGlow: View {
    let kind: PassTicket.Kind
    var corner: CGFloat = PassCardStyle.deckCorner

    var body: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(PassCardStyle.face)
            .shadow(color: kind == .first ? WebTheme.accent.opacity(0.28) : Color.clear, radius: 12)
            .accessibilityHidden(true)
    }
}

/// 真鍮の破線（板 4 引いて 4 空ける）
struct PassTicketDash: View {
    /// 回しているときの光の位置（縁と同じ流れ）
    var shine: Double? = nil

    var body: some View {
        Rectangle()
            .stroke(WebTheme.accent.opacity(PassCardStyle.dashOpacity), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .overlay {
                if let light = PassTicketShine.style(at: shine) {
                    Rectangle().stroke(light, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// 区間の矢印（板: 56×14 の細い線・真鍮）。01 真鍮の金属板は墨（2026-10-17）
struct PassTicketArrow: View {
    var color: Color = WebTheme.accent
    var lineWidth: CGFloat = 1.6
    /// 幅（大きい札 56・小さなきっぷ `PassCardStyle.miniArrow`）
    var width: CGFloat = CGFloat(PassCardStyle.arrowWidth)

    var body: some View {
        // 大きい札は板の形のまま（2→50・頭 6）。小さなきっぷは幅いっぱいに引き、頭を小さく
        let large = width >= 24
        let start: CGFloat = large ? 2 : 1
        let end: CGFloat = large ? width - 6 : width - 1
        let head: CGFloat = large ? 6 : 3.5
        let half = head * 5 / 6
        return Path { p in
            p.move(to: CGPoint(x: start, y: 7))
            p.addLine(to: CGPoint(x: end, y: 7))
            p.move(to: CGPoint(x: end - head, y: 7 - half))
            p.addLine(to: CGPoint(x: end, y: 7))
            p.addLine(to: CGPoint(x: end - head, y: 7 + half))
        }
        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        .frame(width: width, height: 14)
        .accessibilityHidden(true)
    }
}

/// きっぷの表（**マルス券・2026-10-17 判断**・候補の板 `Plain.dc.html` の「1. マルス券」）: 上に写真と下端の真鍮の線、
/// 種類の名（「乗車券」）と No.・「東京発 → フランス着」・「経由 〇〇」・日付／区間／回数の3つの欄・名前と
/// 「すれちがいの日から ずっと有効」。
///
/// **写真の下は黒い地**なので真鍮が置ける。写真の上には何も置かない（写真を押すと全面で見られる・`onPhotoTap`）
struct PassCardFront: View {

    let face: PassTicketFace
    /// 写真を押した（束の画面: 全面で見る）。nil なら写真も裏返しの一部
    var onPhotoTap: (() -> Void)?
    /// 回しているときの縁と線の光の位置（`SpinMotion.shine`）
    var shine: Double? = nil
    /// 表がいま見えているか（裏を見ている・全面の写真が上にある間は false）。特別な券面の光を止める
    var visible: Bool = true

    /// 券面ごとの角（2026-10-17・モック: 10 箔押しの硬券は 10・26 型押しの革は 16・ほかは 14）
    nonisolated static func corner(_ style: PassTicketFaceStyle) -> CGFloat {
        switch style {
        case .foilHard: return 10
        case .leather: return 16
        case .mars, .brassPlate, .greatCircle, .urushi: return PassCardStyle.deckCorner
        }
    }

    var body: some View {
        let corner = Self.corner(face.style)
        Group {
            if face.style == .mars {
                marsFace
            } else {
                // 特別な券面（Pro・2026-10-17）。縁・後ろの光・影・字の大きさの上限はマルス券と同じものを使う
                PassSpecialFace(face: face, onPhotoTap: onPhotoTap, shine: shine, visible: visible)
            }
        }
        .frame(width: PassCardStyle.deckSize.width, height: PassCardStyle.deckSize.height)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .background { PassTicketGlow(kind: face.kind, corner: corner) }
        .overlay(PassTicketEdge(kind: face.kind, corner: corner, shine: shine))
        .shadow(color: Color.black.opacity(0.7), radius: 24, x: 0, y: 24)
    }

    /// マルス券（既定の券面）
    private var marsFace: some View {
        VStack(spacing: 0) {
            PassFacePhoto(photo: face.photo, width: PassCardStyle.deckSize.width, height: PassCardStyle.photoHeight,
                          gone: face.photoGone, onTap: onPhotoTap)
            // 写真の下端の細い真鍮の線（黒い地の側に引く・写真には重ねない）
            PassTicketRule(opacity: PassCardStyle.photoRuleOpacity, shine: shine)
            VStack(alignment: .leading, spacing: PassCardStyle.frontSpacing) {
                HStack(alignment: .firstTextBaseline) {
                    // 種類の名（ふつう＝「乗車券」・ほか＝「はじめての乗車券」など）。色や縁だけで種類を伝えない
                    PassTicketHead(text: face.headline)
                    Spacer(minLength: JPSpace.xs)
                    if let number = face.number { PassTicketNumber(text: number) }
                }
                route
                if let via = face.via {
                    Text(via)
                        .font(.system(size: PassCardStyle.metaSize))
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                // 値のある欄が1つも無い（自分のカードの見本など）なら、細い線だけの空の段を置かない
                if !PassTicket.shown(face.fields).isEmpty {
                    fieldGrid
                }
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                    Text(face.name)
                        .font(.system(size: PassCardStyle.metaSize))
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    Text(PassTicket.frontValidity)
                        .font(.system(size: PassCardStyle.validitySize))
                        .tracking(PassCardStyle.validitySize * PassCardStyle.validityTracking)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, PassCardStyle.inset)
            .padding(.top, PassCardStyle.frontTop)
            .padding(.bottom, PassCardStyle.frontBottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(PassCardStyle.face)
    }

    /// 区間。矢印はいつも中央・発と着は同じ幅の欄に同じ大きさで（`PassCardStyle.routeLayout`・2026-10-16 判断）。
    /// 名の後ろに小さな「発」「着」（英語は前に from / to・2026-10-17 判断）。読み上げは「東京発、フランス着」
    private var route: some View {
        let route = PassCardStyle.routeLayout(origin: face.origin, destination: face.destination)
        return HStack(alignment: .center, spacing: 0) {
            routeColumn(face.origin, mark: PassTicket.originMark, route)
                .frame(width: CGFloat(route.columnWidth), alignment: .trailing)
            PassTicketArrow()
                .padding(.horizontal, CGFloat(PassCardStyle.arrowGap))
            routeColumn(face.destination, mark: PassTicket.destinationMark, route)
                .frame(width: CGFloat(route.columnWidth), alignment: .leading)
        }
        .frame(width: CGFloat(PassCardStyle.routeWidth))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PassTicket.spokenRoute(origin: face.origin, destination: face.destination))
    }

    /// 片側の欄: 地名と「発」「着」を字の並びの線（下）でそろえる
    private func routeColumn(_ text: String, mark: String, _ route: PassCardStyle.RouteLayout) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CGFloat(PassCardStyle.markGap)) {
            if PassTicket.marksLead { routeMark(mark) }
            routeName(text, route)
            if !PassTicket.marksLead { routeMark(mark) }
        }
    }

    private func routeMark(_ mark: String) -> some View {
        Text(mark)
            .font(.custom(JPFont.displayName, fixedSize: CGFloat(PassCardStyle.markSize)))
            .foregroundStyle(WebTheme.text2)
            .lineLimit(1)
            .fixedSize()
    }

    /// 区間の地名。**大きさは発・着で同じ**（`route.fontSize`）。札は寸法が決まっていて、字の大きさは並びに
    /// 収まるよう数えて決めるので、文字の大きさの設定では動かさない（動かすと片側だけ欄からはみ出して縮み、
    /// 左右がまたそろわなくなる）。
    ///
    /// 🔴 **`minimumScaleFactor` を付けない**（2026-10-17 判断）。付けていた版では、Mac の画面写真
    /// （「東京 → フランス」）で欄に十分収まる「東京」だけが下限（12pt）まで縮み、発と着がそろわなかった。
    /// 大きさは `routeLayout` で欄に収まるよう数えて決めてあるので、縮めずにその大きさで描く。
    /// 数え方が外れて収まらないときは、縮めずに末尾を「…」で切る（左右の大きさは崩さない）
    private func routeName(_ text: String, _ route: PassCardStyle.RouteLayout) -> some View {
        Text(text)
            .font(.custom(JPFont.displayName, fixedSize: CGFloat(route.fontSize)))
            .foregroundStyle(WebTheme.text)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    /// 日付・区間・回数の3つの欄（上下に白の細い線・`PassTicket.frontFields`）。
    /// 値が無い欄は出さない（`PassTicket.shown`・2026-10-21。前は「—」を出していた）
    private var fieldGrid: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(PassTicket.shown(face.fields).enumerated()), id: \.offset) { _, field in
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.label)
                        .font(.system(size: PassCardStyle.fieldLabelSize))
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                    Text(field.value)
                        .font(.system(size: PassCardStyle.fieldValueSize).monospacedDigit())
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(1)
                        // 欄からはみ出しそうなときだけ 12 まで（本文系の最小）
                        .minimumScaleFactor(PassCardStyle.metaSize / PassCardStyle.fieldValueSize)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PassTicket.spokenField(field))
            }
        }
        .padding(.vertical, PassCardStyle.fieldPadding)
        .overlay(alignment: .top) { PassTicketHairline() }
        .overlay(alignment: .bottom) { PassTicketHairline() }
    }
}

/// 「乗車券」「ご案内」の字組（明朝 15・字間 0.3em・真鍮）。表と裏で同じ
struct PassTicketHead: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.custom(JPFont.displayName, fixedSize: PassCardStyle.headSize))
            .tracking(PassCardStyle.headSize * PassCardStyle.headTracking)
            .foregroundStyle(WebTheme.accent)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// 「No.0087」（SF 600 11・字間 0.12em・等幅数字・真鍮）。表と裏で同じ
struct PassTicketNumber: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: PassCardStyle.numberSize, weight: .semibold).monospacedDigit())
            .tracking(PassCardStyle.numberSize * PassCardStyle.numberTracking)
            .foregroundStyle(WebTheme.accent)
            .lineLimit(1)
            .fixedSize()
    }
}

/// 真鍮の細い線（写真の下端・裏の帯の下）。回しているときは縁と同じ光が流れる
struct PassTicketRule: View {
    let opacity: Double
    var shine: Double? = nil

    var body: some View {
        Rectangle()
            .fill(WebTheme.accent.opacity(opacity))
            .overlay {
                if let light = PassTicketShine.style(at: shine) { Rectangle().fill(light) }
            }
            .frame(height: JPStroke.hairline)
            .accessibilityHidden(true)
    }
}

/// 欄の格子の白の細い線（板は白 10%。アプリの決まりの「札の中の行の間」＝`WebTheme.hairline`（8%）を使う）
struct PassTicketHairline: View {
    var body: some View {
        Rectangle()
            .fill(WebTheme.hairline)
            .frame(height: JPStroke.hairline)
            .accessibilityHidden(true)
    }
}

/// きっぷの裏（**マルス券・2026-10-17 判断**・候補の板 `Plain.dc.html` の「裏」）: 上に高さ 44 の帯
/// （案内の帯の地・下に真鍮の線）に「ご案内」と No.、作品名・ひとこと、発行／有効／区間／回数の4つの欄、
/// 真鍮の破線、裾に由来の一行。
///
/// **2026-10-18（札 #306）: 裏も券面で描き分ける**。マルス券はこのまま、特別な券面（Pro）は `PassSpecialBack`
/// （板「すれちがい乗車券の裏面」https://claude.ai/artifact/BgPadmCAZRPVjoicuTWyJ7）。並び・寸法・字の大きさは
/// どの券面も同じで、地・字の色・飾りだけを表の券面に合わせる。縁・後ろの光・影はマルス券と同じものを使う
struct PassCardBack: View {

    let face: PassTicketBackFace
    /// 回しているときの縁の光の位置
    var shine: Double? = nil
    /// 角の丸み（**表の券面の角に合わせる**・`PassCardFront.corner`・2026-10-17）
    var corner: CGFloat = PassCardStyle.deckCorner
    /// 裏がいま見えているか（表を見ている・全面の写真や Pro の案内が上にある間は false）。特別な券面の光を止める
    var visible: Bool = true

    var body: some View {
        Group {
            if face.style == .mars {
                marsBack
            } else {
                PassSpecialBack(face: face, shine: shine, visible: visible)
            }
        }
        .frame(width: PassCardStyle.deckSize.width, height: PassCardStyle.deckSize.height)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .background { PassTicketGlow(kind: face.kind, corner: corner) }
        .overlay(PassTicketEdge(kind: face.kind, corner: corner, shine: shine))
        .shadow(color: Color.black.opacity(0.7), radius: 24, x: 0, y: 24)
        .accessibilityElement(children: .combine)
    }

    /// マルス券の裏（既定の券面）
    private var marsBack: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                PassTicketHead(text: L("ご案内", "NOTICE"))
                Spacer(minLength: JPSpace.xs)
                if let number = face.number { PassTicketNumber(text: number) }
            }
            .padding(.horizontal, PassCardStyle.inset)
            .frame(maxWidth: .infinity)
            .frame(height: PassCardStyle.bandHeight)
            .background(WebTheme.accentSoft)
            PassTicketRule(opacity: PassCardStyle.bandRuleOpacity, shine: shine)
            VStack(alignment: .leading, spacing: PassCardStyle.backSpacing) {
                Text(face.title)
                    .font(.custom(JPFont.displayName, fixedSize: PassCardStyle.backTitleSize))
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(2)
                if !face.note.isEmpty {
                    // 🔴 **ひとことには署名が無い**（電波の中身は誰でも書ける）。届いた文だと分かる書き方にする
                    VStack(alignment: .leading, spacing: JPSpace.xxs) {
                        Text(L("「\(face.note)」", "\u{201C}\(face.note)\u{201D}"))
                            .font(.system(size: PassCardStyle.noteSize))
                            .lineSpacing(5)
                            .foregroundStyle(WebTheme.text)
                            .lineLimit(3)
                        Text(PassPrivacyText.noteSource)
                            .font(.system(size: PassCardStyle.backLabelSize))
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(2)
                    }
                } else if face.noteHidden {
                    Text(L("ひとことは伏せています", "Note hidden"))
                        .font(.system(size: PassCardStyle.backLabelSize))
                        .foregroundStyle(WebTheme.text3)
                }
                Spacer(minLength: 0)
                fieldGrid
                PassTicketDash(shine: shine)
                Text(face.footnote)
                    .font(.system(size: PassCardStyle.footnoteSize))
                    .tracking(PassCardStyle.footnoteSize * PassCardStyle.footnoteTracking)
                    .lineSpacing(4)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, PassCardStyle.backPadding)
            .padding(.top, PassCardStyle.backTop)
            .padding(.bottom, PassCardStyle.backPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: PassCardStyle.deckSize.width, height: PassCardStyle.deckSize.height)
        .background(PassCardStyle.face)
    }

    /// 発行・有効・区間・回数の 2×2（上に白の細い線・`PassTicket.backFields`）。値が無い欄は詰める（`PassTicket.shown`）
    private var fieldGrid: some View {
        let fields = PassTicket.shown(face.fields)
        return VStack(alignment: .leading, spacing: PassCardStyle.backFieldGap) {
            ForEach(Array(stride(from: 0, to: fields.count, by: 2)), id: \.self) { row in
                HStack(alignment: .top, spacing: PassCardStyle.backFieldGap) {
                    field(fields[row])
                    if row + 1 < fields.count { field(fields[row + 1]) }
                }
            }
        }
        .padding(.top, PassCardStyle.backFieldGap)
        .overlay(alignment: .top) { PassTicketHairline() }
    }

    private func field(_ field: PassTicket.Field) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(field.label)
                .font(.system(size: PassCardStyle.backLabelSize))
                .foregroundStyle(WebTheme.text3)
                .lineLimit(1)
            Text(field.value)
                .font(.system(size: PassCardStyle.backValueSize).monospacedDigit())
                .foregroundStyle(WebTheme.text)
                // 「有効」だけ2行まで（字は縮めない・`PassCardStyle.backValueLines`）
                .lineLimit(PassCardStyle.backValueLines(field))
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PassTicket.spokenField(field))
    }
}

/// 束の画面で写真を押したときの全面（**写真の上は白だけ**）。払う・× で閉じる
struct PassPhotoFullView: View {
    let photo: Photo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            DownsampledRemoteImage(url: photo.detailImageURL ?? photo.gridImageURL, contentMode: .fit,
                                   aspectRatio: photo.aspectRatio.map { CGFloat($0) })
                .ignoresSafeArea()
                .accessibilityLabel(photo.displayTitle)
            VStack {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color.white)
                            .frame(width: 44, height: 44)
                            .jpGlass(in: Circle())
                            // 角の物は当たりを角の側へ 60pt 四方まで広げる（見た目はそのまま・`CornerTapArea`・2026-11-14）
                            .cornerTapArea(.topTrailing)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Labels.Common.close)
                    .accessibilityIdentifier("pass.photo.close")
                }
                .padding(.horizontal, JPSpace.gutter)
                Spacer()
                Text(photo.displayTitle)
                    .font(JPFont.cardTitle)
                    .foregroundStyle(Color.white)
                    .jpPhotoTextShadow()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.bottom, JPSpace.m)
                    .accessibilityHidden(true)
            }
        }
        .preferredColorScheme(.dark)
    }
}
