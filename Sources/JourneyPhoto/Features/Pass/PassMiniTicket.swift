import SwiftUI

/// 小さなきっぷ（**マルス券の縮小版・2026-10-17 判断**）。帳の札（`PassTicketSlot`）とホームの束（`PassMiniStack`）が使う。
///
/// - 地・写真の窓・縁は大きい札と同じ決まり（`PassFaceGround`・`PassTicketEdge`・`PassTicketGlow`）を縮めて使う。
///   特別な券面（Pro）は、その券面の地（真鍮・漆・革など）が分かる。傾きの光・弧をたどる光・細かい地紋は描かない
/// - 字は縮めない: 頭の「乗車券」（明朝 12・真鍮）と番号（11）・「東京 → フランス」（`PassCardStyle.miniRoute`・
///   発と着は同じ大きさ）・名前と種類の言葉（帳の札だけ）。入らない欄（経由・日付／区間／回数・ずっと有効）は省く
/// - 🔴 写真は `PassFacePhoto`（窓に収めて角を丸めるだけ）。写真の上には何も重ねない
struct PassMiniTicket: View {
    let face: PassTicketFace
    let size: CGSize
    /// 頭の右の番号（帳の札は「0087」・ホームの束は nil）
    var number: String? = nil
    /// 名前の行（と種類の言葉）を出すか（ホームの束は高さが足りないので出さない）
    var showsName: Bool = true

    /// 縁と後ろの光の種類（2026-10-17 の見直し）。種類を言葉で言えるとき（名前の行の種類の言葉）だけ種類ごとの縁と
    /// 「はじめて」の光にする。ホームの束は言葉が無いので、**縁の色と光だけで種類を伝えない**よう、ふつうの縁で光らせない
    /// （重ねた束では、上のきっぷの光が下のきっぷの写真にかかるのも避ける）
    nonisolated static func edgeKind(_ kind: PassTicket.Kind, showsName: Bool) -> PassTicket.Kind {
        showsName ? kind : .plain
    }
    private var edgeKind: PassTicket.Kind { Self.edgeKind(face.kind, showsName: showsName) }

    /// 角（板の束 9。特別な券面は表の角の比で: 10 硬券は小さく・26 革は大きく）
    nonisolated static func corner(_ style: PassTicketFaceStyle) -> CGFloat {
        PassCardStyle.miniCorner * PassCardFront.corner(style) / PassCardStyle.deckCorner
    }

    /// 字の色（券面ごと・大きい札と同じ組み合わせ）
    private struct Ink {
        let head: AnyShapeStyle
        let number: AnyShapeStyle
        let names: AnyShapeStyle
        let arrow: Color
        let meta: Color
        let kind: AnyShapeStyle
    }

    private var ink: Ink {
        let accent = AnyShapeStyle(WebTheme.accent)
        let foil = AnyShapeStyle(PassFaceColor.foil(.center))
        let text2 = PassFaceColor.of(PassFacePalette.text2)
        switch face.style {
        case .mars, .greatCircle:
            return Ink(head: accent, number: accent, names: AnyShapeStyle(WebTheme.text), arrow: WebTheme.accent,
                       meta: WebTheme.text2, kind: accent)
        case .brassPlate:
            // 真鍮の板の上は墨（真鍮の面に真鍮・白を置かない）
            let ink = PassFaceColor.of(PassFacePalette.brassInk)
            return Ink(head: AnyShapeStyle(ink), number: AnyShapeStyle(ink), names: AnyShapeStyle(ink), arrow: ink,
                       meta: PassFaceColor.of(PassFacePalette.brassInk, PassFacePalette.brassSmallInkOpacity),
                       kind: AnyShapeStyle(ink))
        case .foilHard:
            return Ink(head: foil, number: AnyShapeStyle(text2), names: foil, arrow: WebTheme.accent, meta: text2, kind: foil)
        case .urushi:
            return Ink(head: foil, number: foil, names: AnyShapeStyle(Color.white), arrow: WebTheme.accent, meta: text2,
                       kind: foil)
        case .leather:
            let number = AnyShapeStyle(PassFaceColor.of(PassFacePalette.leatherNumber))
            return Ink(head: foil, number: number, names: foil, arrow: WebTheme.accent,
                       meta: PassFaceColor.of(PassFacePalette.leatherName), kind: number)
        }
    }

    var body: some View {
        let sx = size.width / PassFaceGround.size.width
        let sy = size.height / PassFaceGround.size.height
        let window = PassFaceGround.window(face.style)
        let corner = Self.corner(face.style)
        let ink = ink
        // 字は窓（と写真の下端の線）の下から
        let textTop: CGFloat = (window.maxY + CGFloat(6)) * sy + CGFloat(2)
        ZStack(alignment: .topLeading) {
            PassFaceGround(style: face.style, behindText: true)
                .scaleEffect(x: sx, y: sy, anchor: .topLeading)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            PassFacePhoto(photo: face.photo, width: window.width * sx, height: window.height * sy,
                          corner: PassFaceGround.windowCorner(face.style) * sx)
                .offset(x: window.minX * sx, y: window.minY * sy)
            VStack(alignment: .leading, spacing: PassCardStyle.miniSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(PassTicket.headline(.plain))
                        .font(.custom(JPFont.displayName, fixedSize: PassCardStyle.miniHeadSize))
                        .tracking(PassCardStyle.miniHeadSize * PassCardStyle.headTracking)
                        .foregroundStyle(ink.head)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let number {
                        Text(number)
                            .font(.system(size: PassCardStyle.numberSize, weight: .semibold).monospacedDigit())
                            .foregroundStyle(ink.number)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                route(ink)
                if showsName {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(face.name)
                            .font(.system(size: PassCardStyle.metaSize))
                            .foregroundStyle(ink.meta)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                        if let kind = PassTicket.miniKind(face.kind) {
                            Text(kind)
                                .font(.system(size: PassCardStyle.numberSize, weight: .semibold))
                                .foregroundStyle(ink.kind)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                }
            }
            .padding(.horizontal, PassCardStyle.miniInset)
            .frame(width: size.width, alignment: .topLeading)
            .offset(y: textTop)
            .viewTypeBoundary()
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .background { PassTicketGlow(kind: edgeKind, corner: corner) }
        // 縁は外側に（写真の上に真鍮をかけない）
        .overlay(PassTicketEdge(kind: edgeKind, corner: corner))
    }

    /// 区間（大きい札と同じ並べ方: 矢印は中央・発と着は同じ幅の欄に同じ大きさ。`minimumScaleFactor` を付けない）
    private func route(_ ink: Ink) -> some View {
        let width = Double(size.width - PassCardStyle.miniInset * 2)
        let route = PassCardStyle.miniRoute(origin: face.origin, destination: face.destination, width: width)
        return HStack(alignment: .center, spacing: 0) {
            routeName(face.origin, route, ink)
                .frame(width: CGFloat(route.columnWidth), alignment: .trailing)
            PassTicketArrow(color: ink.arrow, lineWidth: 1.2, width: CGFloat(PassCardStyle.miniArrow.width))
                .padding(.horizontal, CGFloat(PassCardStyle.miniArrow.gap))
            routeName(face.destination, route, ink)
                .frame(width: CGFloat(route.columnWidth), alignment: .leading)
        }
        .frame(width: CGFloat(width))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PassTicket.spokenRoute(origin: face.origin, destination: face.destination))
    }

    private func routeName(_ text: String, _ route: PassCardStyle.RouteLayout, _ ink: Ink) -> some View {
        Text(text)
            .font(.custom(JPFont.displayName, fixedSize: CGFloat(route.fontSize)))
            .foregroundStyle(ink.names)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// 帳の綴じの小さなきっぷ（マルス券の縮小版 `PassMiniTicket`・番号と名前と種類の言葉つき）。
/// 読み上げは札のボタンの名前（`PassBookView`「〇〇 のカード」）
struct PassTicketSlot: View {
    let content: PassCardContent

    var body: some View {
        Color.clear
            .aspectRatio(5.0 / 7.0, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    PassMiniTicket(face: content.face(), size: geo.size,
                                   number: PassExchange.shortNumber(content.card.number))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: PassMiniTicket.corner(content.faceStyle)))
    }
}

/// ホームの低い帯の束の絵（#417 ①・板 Main の 44×54）。3枚の小さなきっぷ（`PassMiniTicket`・名前の行なし）を
/// 少しずつ傾けて重ね、縮める——券面（Pro の地）はそのまま見える
struct PassMiniStack: View {

    let faces: [PassTicketFace]

    /// 帯の絵の枠（板 44×54）と、きっぷを縮める比（前の1枚の高さを板の 50 に）
    nonisolated static let bandSize = CGSize(width: 44, height: 54)
    nonisolated static let bandScale: CGFloat = 50 / PassCardStyle.stackSize.height
    /// **いちばん上を真っすぐ**に、下の1枚を左へ傾ける（板: 後ろ -8°・前 0°）。縮める前の座標
    private static let tilts: [Double] = [6, -8, 0]
    private static let lefts: [CGFloat] = [0, 13, 20]

    var body: some View {
        // 3枚より少ないときも、いちばん上（最後の1枚）を真っすぐにする
        let tilts = Array(Self.tilts.suffix(min(faces.count, 3)))
        ZStack(alignment: .topLeading) {
            ForEach(Array(faces.prefix(3).enumerated()), id: \.offset) { index, face in
                PassMiniTicket(face: face, size: PassCardStyle.stackSize, showsName: false)
                    .shadow(color: Color.black.opacity(0.6), radius: 9, x: 0, y: 10)
                    .rotationEffect(.degrees(tilts[index]))
                    .offset(x: Self.lefts[index], y: 6)
            }
        }
        .frame(width: 140, height: 144, alignment: .topLeading)
        .scaleEffect(Self.bandScale, anchor: .topLeading)
        .frame(width: Self.bandSize.width, height: Self.bandSize.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}
