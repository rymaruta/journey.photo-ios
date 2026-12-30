import SwiftUI

// 乗車券の特別な券面（Pro・**2026-10-17 owner が確定**）。
//
// 見本は Artifact「特別な乗車券 10案」（https://claude.ai/artifact/4LjfJ456ruQtL4S66QDtCG の `project/Main.dc.html`）の
// 「· 確定」の5つ: 01 真鍮の金属板・06 大圏航路・10 箔押しの硬券・21 漆と蒔絵・26 型押しの革。寸法はモックの
// 300×430 の座標のまま置く。
//
// 🔴 **設定した写真は一切加工しない**（owner の決まり）。写真は `PassFacePhoto` だけが描き、枠に収めて角を丸める
// だけ。光・映り込み・金粉などの層は**すべて写真より下**に重ね、写真の上には何も重ねない（モックは光が写真の上も
// 通るが、ここでは写真の窓の外だけを走る）。`PassFaceWiringTests` が書き方を見張る。
//
// 真鍮・箔は黒（暗い地）の上だけ。01 は真鍮の面に墨の字（accent-fill ＋ 墨の組み合わせ）。
// 文字と地の比は `PassFacePalette.pairs` を `PassFaceContrastTests` で測る。

/// 券面の色（`PassFacePalette` の 16 進の値から）
@MainActor
enum PassFaceColor {
    static func of(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255).opacity(opacity)
    }

    /// 箔（10・21・26）。傾けると明るい所が字の上を左右に滑る（モック `foil`・暗い所は `foilDark`）
    static func foil(_ light: PassFaceLight.Point) -> LinearGradient {
        let p = PassFaceLight.foilCenter(light)
        // モックの 100deg・p±50% の幅。0〜1 の外は端の色が伸びる
        let band = PassFaceLight.bandPoints(center: p, half: 0.5, cssDegrees: 100)
        return LinearGradient(stops: [
            Gradient.Stop(color: of(PassFacePalette.foilDark), location: 0),
            Gradient.Stop(color: of(PassFacePalette.foilMid), location: 0.3),
            Gradient.Stop(color: of(PassFacePalette.foilLight), location: 0.5),
            Gradient.Stop(color: of(PassFacePalette.foilMid), location: 0.7),
            Gradient.Stop(color: of(PassFacePalette.foilDark), location: 1),
        ], startPoint: UnitPoint(x: band.start.x, y: band.start.y), endPoint: UnitPoint(x: band.end.x, y: band.end.y))
    }
}

/// 特別な券面の入れ物: 傾き（`PassTiltMotion`）を**光が動く券面が出ている間だけ**読み、光の位置を決めて描く。
/// 「視差効果を減らす」・背面では読まない（光は正面のまま）。読むかどうかは裏と同じ `PassTiltHold`
struct PassSpecialFace: View {
    let face: PassTicketFace
    var onPhotoTap: (() -> Void)?
    var shine: Double?
    /// 表がいま見えているか（裏を見ている・全面の写真や Pro の案内が上にある間は false）
    var visible: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PassTiltLight(visible: visible, shine: shine) { light in
            PassFaceBody(face: face, light: light, reduceMotion: reduceMotion, visible: visible, onPhotoTap: onPhotoTap)
        }
        .modifier(PassTiltHold(style: face.style, visible: visible))
    }
}

/// 光の位置を渡して描く。**見えている面だけ**傾き（`PassTiltMotion`）を見て描き直し、見えていない面（裏返して透明度
/// 0 の面）は正面の光で止めて、傾きの知らせ（30 回/秒）で描き直さない（2026-10-18 の見直し）
struct PassTiltLight<Content: View>: View {
    let visible: Bool
    let shine: Double?
    let content: (PassFaceLight.Point) -> Content

    init(visible: Bool, shine: Double?, @ViewBuilder content: @escaping (PassFaceLight.Point) -> Content) {
        self.visible = visible
        self.shine = shine
        self.content = content
    }

    var body: some View {
        if visible {
            PassTiltReader(shine: shine, content: content)
        } else {
            content(.center)
        }
    }
}

/// 傾きを見る側（`PassTiltLight` の見えている面だけが置く）
private struct PassTiltReader<Content: View>: View {
    let shine: Double?
    let content: (PassFaceLight.Point) -> Content

    @ObservedObject private var tilt = PassTiltMotion.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content(PassFaceLight.resolved(tilt: tilt.light, shine: shine, reduceMotion: reduceMotion))
    }
}

/// 傾きを読むかを決め、読む間だけ `PassTiltMotion` を握る（表の `PassSpecialFace`・裏の `PassSpecialBack` が使う）。
/// 表と裏が同時に握っても、数えて持つ（`PassTiltMotion.hold`）ので、両方が離すまで止めない。
///
/// **離すのは少し遅らせる**（`releaseDelay`・2026-10-18 の見直し）。裏返すと、表が離すのと裏が握るのが同じ描き直しで
/// 起き、離すのが先だと数が 0 になって止まり（`stop` で光が正面へ戻る）、すぐ握り直して光が正面から跳ねる。
/// 握るのはすぐ・離すのは後なので、裏返す間も数は 0 にならない
struct PassTiltHold: ViewModifier {
    let style: PassTicketFaceStyle
    /// その面がいま見えているか
    let visible: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var appeared = false
    @State private var holding = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                appeared = true
                updateHold()
            }
            .onDisappear {
                appeared = false
                updateHold()
            }
            // 前面・「視差効果を減らす」・券面・見えているかが変わったら、読むかを決め直す
            .onChange(of: scenePhase) { _, _ in updateHold() }
            .onChange(of: reduceMotion) { _, _ in updateHold() }
            .onChange(of: style) { _, _ in updateHold() }
            .onChange(of: visible) { _, _ in updateHold() }
    }

    /// 傾きを読むか（`PassFaceLight.readsTilt`）
    private func updateHold() {
        let wants = PassFaceLight.readsTilt(appeared: appeared, visible: visible, foreground: scenePhase == .active,
                                            style: style, reduceMotion: reduceMotion)
        guard wants != holding else { return }
        holding = wants
        if wants {
            PassTiltMotion.shared.hold()
        } else {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: Self.releaseDelay)
                PassTiltMotion.shared.release()
            }
        }
    }

    /// 離すのを遅らせる長さ（裏返す 0.5 秒のばねの途中で、もう一方の面が握るのを待つ）
    nonisolated static let releaseDelay: UInt64 = 600_000_000
}

/// 券面ごとに描き分ける（光の位置は渡されたものだけを使う）
struct PassFaceBody: View {
    let face: PassTicketFace
    let light: PassFaceLight.Point
    let reduceMotion: Bool
    var visible: Bool = true
    var onPhotoTap: (() -> Void)?

    var body: some View {
        switch face.style {
        case .mars:
            // マルス券は `PassCardFront` が描く（ここへは来ない）
            EmptyView()
        case .brassPlate:
            PassBrassPlateFace(face: face, light: light, onPhotoTap: onPhotoTap)
        case .greatCircle:
            PassGreatCircleFace(face: face, reduceMotion: reduceMotion, visible: visible, onPhotoTap: onPhotoTap)
        case .foilHard:
            PassFoilHardFace(face: face, light: light, onPhotoTap: onPhotoTap)
        case .urushi:
            PassUrushiFace(face: face, light: light, onPhotoTap: onPhotoTap)
        case .leather:
            PassLeatherFace(face: face, light: light, onPhotoTap: onPhotoTap)
        }
    }
}

// MARK: - 共通の部品

/// 字の影（彫り込み・箔押しの縁）。半径 0 の1本
struct PassFaceTextShadow {
    let color: Color
    let y: Double

    /// 01 の真鍮の板の彫り込み（表と裏）: 下に明るい縁、上に少し暗い縁
    @MainActor static var engraved: [PassFaceTextShadow] {
        [PassFaceTextShadow(color: PassFaceColor.of(0xFFF4D6, 0.55), y: 1),
         PassFaceTextShadow(color: Color.black.opacity(0.25), y: -1)]
    }
}

/// 10 の空押しの番号（色なしの型押し・表と裏）: 右下に明るい縁、左上に暗い縁だけ。置き場は使う側が決める
struct PassEmbossedNumber: View {
    let text: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Text(text).foregroundStyle(Color.black.opacity(0.9)).offset(x: -1, y: -1)
            Text(text).foregroundStyle(Color.white.opacity(0.06)).offset(x: 1, y: 1)
        }
        .font(.custom(JPFont.displayName, fixedSize: size))
        .lineLimit(1)
        .fixedSize()
    }
}

/// 21 の金の覆輪（太さ 3・表は写真の窓の外、裏は札の縁）。傾けると光る所が動く
struct PassGoldRim: View {
    let light: PassFaceLight.Point
    let size: CGSize

    var body: some View {
        RoundedRectangle(cornerRadius: 9)
            .strokeBorder(LinearGradient(stops: [
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.rimDark), location: 0),
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.rimLight), location: PassFaceLight.rimStop(light)),
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.rimDark), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 3)
            .frame(width: size.width, height: size.height)
            .accessibilityHidden(true)
    }
}

/// 区間（「東京発 → フランス着」）。並べ方はマルス券と同じ `PassCardStyle.routeLayout`（矢印はいつも中央・
/// 発と着は同じ大きさ）。モックの区間の幅（260 など）と明朝 24.5 まで
struct PassFaceRoute: View {
    let face: PassTicketFace
    let width: CGFloat
    let names: AnyShapeStyle
    let marks: AnyShapeStyle
    let arrow: Color
    var shadows: [PassFaceTextShadow] = []

    nonisolated static let maxSize = 24.5

    var body: some View {
        let route = PassCardStyle.routeLayout(origin: face.origin, destination: face.destination,
                                              width: Double(width), maxSize: Self.maxSize)
        return HStack(alignment: .center, spacing: 0) {
            column(face.origin, mark: PassTicket.originMark, route)
                .frame(width: CGFloat(route.columnWidth), alignment: .trailing)
            PassTicketArrow(color: arrow, lineWidth: 1.4)
                .padding(.horizontal, CGFloat(PassCardStyle.arrowGap))
            column(face.destination, mark: PassTicket.destinationMark, route)
                .frame(width: CGFloat(route.columnWidth), alignment: .leading)
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PassTicket.spokenRoute(origin: face.origin, destination: face.destination))
    }

    private func column(_ text: String, mark: String, _ route: PassCardStyle.RouteLayout) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CGFloat(PassCardStyle.markGap)) {
            if PassTicket.marksLead { markText(mark) }
            Text(text)
                .font(.custom(JPFont.displayName, fixedSize: CGFloat(route.fontSize)))
                .foregroundStyle(names)
                .lineLimit(1)
                .truncationMode(.tail)
            if !PassTicket.marksLead { markText(mark) }
        }
        .passFaceShadows(shadows)
    }

    private func markText(_ mark: String) -> some View {
        Text(mark)
            .font(.custom(JPFont.displayName, fixedSize: CGFloat(PassCardStyle.markSize)))
            .foregroundStyle(marks)
            .lineLimit(1)
            .fixedSize()
    }
}

extension View {
    /// 字の影を重ねる（彫り込み・箔の縁）。最大2本
    func passFaceShadows(_ shadows: [PassFaceTextShadow]) -> some View {
        let first = shadows.first, second = shadows.count > 1 ? shadows[1] : nil
        return self
            .shadow(color: first?.color ?? Color.clear, radius: 0, x: 0, y: first.map(\.y) ?? 0)
            .shadow(color: second?.color ?? Color.clear, radius: 0, x: 0, y: second.map(\.y) ?? 0)
    }
}

/// 「乗車券」と No. の段（明朝 15・字間 0.3em／SF 11・字間 0.12em）。読み上げでは券面の名前を添える
struct PassFaceHeadRow: View {
    let face: PassTicketFace
    let headline: String
    let head: AnyShapeStyle
    let number: AnyShapeStyle
    var numberWeight: Font.Weight = .semibold
    var shadows: [PassFaceTextShadow] = []

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(headline)
                .font(.custom(JPFont.displayName, fixedSize: PassCardStyle.headSize))
                .tracking(PassCardStyle.headSize * PassCardStyle.headTracking)
                .foregroundStyle(head)
                .lineLimit(1)
                .passFaceShadows(shadows)
                .accessibilityLabel(face.style.spokenHeadline(headline))
            Spacer(minLength: JPSpace.xs)
            if let value = face.number {
                Text(value)
                    .font(.system(size: PassCardStyle.numberSize, weight: numberWeight).monospacedDigit())
                    .tracking(PassCardStyle.numberSize * PassCardStyle.numberTracking)
                    .foregroundStyle(number)
                    .lineLimit(1)
                    .fixedSize()
                    .passFaceShadows(shadows)
            }
        }
    }
}

/// 日付・区間・回数の3つの欄（モック: ラベル 11・値 13・上下に線・上下 7）
struct PassFaceFields: View {
    let fields: [PassTicket.Field]
    let label: Color
    let value: Color
    var valueWeight: Font.Weight = .regular
    let topLine: Color
    let bottomLine: Color

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                VStack(alignment: .leading, spacing: 1) {
                    Text(field.label)
                        .font(.system(size: PassCardStyle.fieldLabelSize))
                        .foregroundStyle(label)
                        .lineLimit(1)
                    Text(field.value)
                        .font(.system(size: PassCardStyle.fieldValueSize, weight: valueWeight).monospacedDigit())
                        .foregroundStyle(value)
                        .lineLimit(1)
                        // 欄からはみ出しそうなときだけ 12 まで（本文系の最小・マルス券と同じ）
                        .minimumScaleFactor(PassCardStyle.metaSize / PassCardStyle.fieldValueSize)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // 空の欄「—」は「なし」と読む（マルス券と同じ・`PassTicket.spokenField`）
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PassTicket.spokenField(field))
            }
        }
        .padding(.vertical, 7)
        .overlay(alignment: .top) { Rectangle().fill(topLine).frame(height: JPStroke.hairline).accessibilityHidden(true) }
        .overlay(alignment: .bottom) { Rectangle().fill(bottomLine).frame(height: JPStroke.hairline).accessibilityHidden(true) }
    }
}

/// 名前と「ずっと有効」の段（名前 12・ずっと有効 12 字間 0.04em・`PassCardStyle.validitySize` と同じ）
struct PassFaceFooter: View {
    let name: String
    let nameColor: Color
    var nameWeight: Font.Weight = .regular
    let validityColor: Color
    var shadows: [PassFaceTextShadow] = []

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
            Text(name)
                .font(.system(size: PassCardStyle.metaSize, weight: nameWeight))
                .foregroundStyle(nameColor)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Text(PassTicket.shortValidity)
                .font(.system(size: PassCardStyle.validitySize))
                .tracking(PassCardStyle.validitySize * PassCardStyle.validityTracking)
                .foregroundStyle(validityColor)
                .lineLimit(1)
                .fixedSize()
        }
        .passFaceShadows(shadows)
    }
}

// MARK: - 01 真鍮の金属板

/// 01 真鍮の金属板: 券全体が真鍮の板（ヘアライン）。字は墨で彫り込み（下に明るい縁）。写真は窓にはめ込み。
/// 傾けると光の帯が金属を滑る
struct PassBrassPlateFace: View {
    let face: PassTicketFace
    let light: PassFaceLight.Point
    var onPhotoTap: (() -> Void)?

    private var ink: Color { PassFaceColor.of(PassFacePalette.brassInk) }
    private var smallInk: Color { PassFaceColor.of(PassFacePalette.brassInk, PassFacePalette.brassSmallInkOpacity) }

    var body: some View {
        let engraved = PassFaceTextShadow.engraved
        ZStack(alignment: .topLeading) {
            PassBrassMaterial(light: light)
            // 窓の縁（窓の外に 1px ずつ: 上は暗く・下は明るく。写真には重ねない）
            Rectangle().fill(Color.black.opacity(0.35)).frame(width: 268, height: 1).offset(x: 16, y: 13)
                .accessibilityHidden(true)
            Rectangle().fill(PassFaceColor.of(0xFFF4D6, 0.5)).frame(width: 268, height: 1).offset(x: 16, y: 210)
                .accessibilityHidden(true)
            PassFacePhoto(photo: face.photo, width: 272, height: 196, corner: 8, gone: face.photoGone, onTap: onPhotoTap)
                .offset(x: 14, y: 14)
            VStack(alignment: .leading, spacing: 9) {
                PassFaceHeadRow(face: face, headline: face.headline, head: AnyShapeStyle(ink), number: AnyShapeStyle(ink),
                                numberWeight: .bold, shadows: [engraved[0]])
                PassFaceRoute(face: face, width: 260, names: AnyShapeStyle(ink), marks: AnyShapeStyle(ink), arrow: ink,
                              shadows: engraved)
                PassFaceFields(fields: face.fields, label: smallInk, value: ink, valueWeight: .semibold,
                               topLine: PassFaceColor.of(PassFacePalette.brassInk, 0.35),
                               bottomLine: PassFaceColor.of(PassFacePalette.brassInk, 0.35))
                Spacer(minLength: 0)
                PassFaceFooter(name: face.name, nameColor: ink, nameWeight: .semibold, validityColor: smallInk)
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 16)
            .frame(width: 300, height: 208, alignment: .topLeading)
            .offset(y: 222)
        }
        .frame(width: 300, height: 430, alignment: .topLeading)
    }
}

// MARK: - 06 大圏航路

/// 06 大圏航路: 写真の下に経緯線と、発と着を結ぶ弧。小さな光が弧をたどり続ける。
/// **実際の地図や座標は描かない**（発・着は地名の札だけ・弧は形として）。距離は今の区間の値
struct PassGreatCircleFace: View {
    let face: PassTicketFace
    let reduceMotion: Bool
    /// 見えていないとき（裏・上に全面の写真）は弧の光を止める
    var visible: Bool = true
    var onPhotoTap: (() -> Void)?

    private var brass: Color { WebTheme.accent }
    private var text2: Color { PassFaceColor.of(PassFacePalette.text2) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            PassRouteMaterial()
            // 経緯線と弧は写真の下（y 206〜）に置き、写真より下の層に描く
            map
                .frame(width: 300, height: 120)
                .offset(y: 206)
            PassFacePhoto(photo: face.photo, width: 300, height: 200, gone: face.photoGone, onTap: onPhotoTap)
            HStack(alignment: .firstTextBaseline) {
                Text(PassTicket.routeHeadline(face.kind))
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(11 * 0.12)
                    .foregroundStyle(brass)
                    .lineLimit(1)
                    .accessibilityLabel(face.style.spokenHeadline(PassTicket.routeHeadline(face.kind)))
                Spacer(minLength: JPSpace.xs)
                if let number = face.number {
                    Text(number)
                        .font(.system(size: PassCardStyle.numberSize, weight: .semibold).monospacedDigit())
                        .tracking(PassCardStyle.numberSize * PassCardStyle.numberTracking)
                        .foregroundStyle(brass)
                        .fixedSize()
                }
            }
            .frame(width: 264)
            .offset(x: 18, y: 211)
            bottom
                .frame(width: 264, height: 430 - 14, alignment: .bottomLeading)
                .offset(x: 18)
        }
        .frame(width: 300, height: 430, alignment: .topLeading)
    }

    /// 経緯線・弧・発と着の札・弧をたどる光
    private var map: some View {
        let start = PassGreatCircle.start, end = PassGreatCircle.end
        return ZStack(alignment: .topLeading) {
            PassGreatCircleGrid()
            PassGreatCircleArc()
            Circle().fill(brass).frame(width: 7, height: 7)
                .position(x: start.x, y: start.y)
                .accessibilityHidden(true)
            Circle().strokeBorder(brass, lineWidth: 1.4).frame(width: 8.4, height: 8.4)
                .position(x: end.x, y: end.y)
                .accessibilityHidden(true)
            mapLabel(face.origin, x: start.x, y: start.y + 20)
            mapLabel(face.destination, x: end.x, y: end.y + 20)
            // 弧をたどる光（4 秒で一周）。「視差効果を減らす」では弧の中ほどで止める
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: PassGreatCircle.paused(reduceMotion: reduceMotion, visible: visible))) { context in
                let t = PassGreatCircle.progress(at: context.date.timeIntervalSinceReferenceDate, reduceMotion: reduceMotion)
                let point = PassGreatCircle.point(t)
                Circle().fill(PassFaceColor.of(PassFacePalette.routeLight)).frame(width: 6, height: 6)
                    .position(x: point.x, y: point.y)
            }
            .accessibilityHidden(true)
        }
        .frame(width: 300, height: 120, alignment: .topLeading)
    }

    /// 地名の札（12・text-2）。札の幅に収め、カードの端からはみ出さない
    private func mapLabel(_ text: String, x: Double, y: Double) -> some View {
        Text(text)
            .font(.system(size: PassCardStyle.metaSize))
            .foregroundStyle(text2)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: 76)
            .position(x: min(300 - 50, max(50, x)), y: y)
            .accessibilityHidden(true)
    }

    /// 下: 区間（明朝 20）・日付と回数と「ずっと有効」・名前と大圏の距離
    private var bottom: some View {
        VStack(alignment: .leading, spacing: 6) {
            route
            HStack(alignment: .firstTextBaseline) {
                Text("\(face.fieldValue(0))\u{2002}\(face.fieldValue(2))")
                    .font(.system(size: PassCardStyle.metaSize).monospacedDigit())
                    .foregroundStyle(text2)
                    .lineLimit(1)
                    .accessibilityLabel("\(face.spokenField(0))、\(face.spokenField(2))")
                Spacer(minLength: JPSpace.xs)
                Text(PassTicket.shortValidity)
                    .font(.system(size: PassCardStyle.validitySize))
                    .tracking(PassCardStyle.validitySize * PassCardStyle.validityTracking)
                    .foregroundStyle(PassFaceColor.of(PassFacePalette.text3))
                    .fixedSize()
            }
            HStack(alignment: .firstTextBaseline) {
                Text(face.name)
                    .font(.system(size: PassCardStyle.metaSize))
                    .foregroundStyle(text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: JPSpace.xs)
                Text(L("大圏 \(face.fieldValue(1))", "Great circle \(face.fieldValue(1))"))
                    .font(.system(size: PassCardStyle.metaSize).monospacedDigit())
                    .foregroundStyle(text2)
                    .fixedSize()
                    .accessibilityLabel(face.spokenField(1))
            }
        }
    }

    /// 「東京 発 — フランス 着」（明朝 20・発と着は 12 の text-2）。長い地名は 13 まで縮める
    /// （発・着は同じ大きさ・`PassGreatCircle.routeSize`）
    private var route: some View {
        let size = CGFloat(PassGreatCircle.routeSize(origin: face.origin, destination: face.destination))
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            routePart(face.origin, mark: PassTicket.originMark, size: size)
            Text("—")
                .font(.system(size: PassCardStyle.metaSize))
                .foregroundStyle(text2)
                .padding(.horizontal, 3)
            routePart(face.destination, mark: PassTicket.destinationMark, size: size)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PassTicket.spokenRoute(origin: face.origin, destination: face.destination))
    }

    private func routePart(_ place: String, mark: String, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if PassTicket.marksLead { routeMark(mark) }
            Text(place)
                .font(.custom(JPFont.displayName, fixedSize: size))
                .foregroundStyle(WebTheme.text)
                .lineLimit(1)
                .truncationMode(.tail)
            if !PassTicket.marksLead { routeMark(mark) }
        }
    }

    private func routeMark(_ mark: String) -> some View {
        Text(mark)
            .font(.custom(JPFont.displayName, fixedSize: CGFloat(PassCardStyle.markSize)))
            .foregroundStyle(text2)
            .fixedSize()
    }
}

/// 06 の経緯線（動かない層）。裏（`PassGreatCircleBack`）は同じ線を札の高さ（430）に引き伸ばし、薄く（10%）敷く。
/// 伸ばすのは座標だけで、線の太さ（0.6）は変えない（`scaleEffect` で伸ばすと横の線だけ太る）
struct PassGreatCircleGrid: View {
    var height: Double = PassGreatCircle.size.height
    var opacity: Double = 0.18

    var body: some View {
        let scale = height / PassGreatCircle.size.height
        Path { p in
            for line in PassGreatCircle.parallels + PassGreatCircle.meridians {
                p.move(to: CGPoint(x: line.from.0, y: line.from.1 * scale))
                p.addQuadCurve(to: CGPoint(x: line.to.0, y: line.to.1 * scale),
                               control: CGPoint(x: line.control.0, y: line.control.1 * scale))
            }
        }
        .stroke(WebTheme.accent.opacity(opacity), lineWidth: 0.6)
        .frame(width: 300, height: CGFloat(height))
        .accessibilityHidden(true)
    }
}

/// 06 の弧（発 → 着・破線）
struct PassGreatCircleArc: View {
    var lineWidth: CGFloat = 1.4
    var dash: CGFloat = 3

    var body: some View {
        Path { p in
            let s = PassGreatCircle.start, c1 = PassGreatCircle.control1, c2 = PassGreatCircle.control2, e = PassGreatCircle.end
            p.move(to: CGPoint(x: s.x, y: s.y))
            p.addCurve(to: CGPoint(x: e.x, y: e.y), control1: CGPoint(x: c1.x, y: c1.y), control2: CGPoint(x: c2.x, y: c2.y))
        }
        .stroke(WebTheme.accent, style: StrokeStyle(lineWidth: lineWidth, dash: [dash, dash]))
        .frame(width: 300, height: 120)
        .accessibilityHidden(true)
    }
}

// MARK: - 10 箔押しの硬券

/// 10 箔押しの硬券: 墨の綿紙（細かな粒）。「乗車券」と区間の字そのものが真鍮の箔で、傾けると箔だけが光る。
/// 番号は色なしの空押しで大きく。写真の下端に真鍮の線
struct PassFoilHardFace: View {
    let face: PassTicketFace
    let light: PassFaceLight.Point
    var onPhotoTap: (() -> Void)?

    private var text2: Color { PassFaceColor.of(PassFacePalette.text2) }

    var body: some View {
        let foil = PassFaceColor.foil(light)
        ZStack(alignment: .topLeading) {
            PassPaperMaterial()
            // 写真の下端の真鍮の線（写真の下の黒い地に引く・写真には重ねない）
            LinearGradient(colors: [PassFaceColor.of(0x8E6F40), PassFaceColor.of(0xF3DCA6), PassFaceColor.of(0x8E6F40)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 300, height: 2)
                .offset(y: 200)
                .accessibilityHidden(true)
            if let embossed = PassTicket.embossedNumber(face.number) {
                PassEmbossedNumber(text: embossed, size: 76)
                    .frame(width: 286, alignment: .trailing)
                    .offset(y: 210)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(face.number ?? embossed)
            }
            // 写真は線と空押しより上・字より下（写真より上の層は字だけ）
            PassFacePhoto(photo: face.photo, width: 300, height: 200, gone: face.photoGone, onTap: onPhotoTap)
            VStack(alignment: .leading, spacing: 10) {
                Text(face.headline)
                    .font(.custom(JPFont.displayName, fixedSize: PassCardStyle.headSize))
                    .tracking(PassCardStyle.headSize * PassCardStyle.headTracking)
                    .foregroundStyle(foil)
                    .lineLimit(1)
                    .accessibilityLabel(face.style.spokenHeadline(face.headline))
                VStack(alignment: .leading, spacing: 4) {
                    routeLine(face.origin, mark: PassTicket.originMark, foil: foil)
                    routeLine(face.destination, mark: PassTicket.destinationMark, foil: foil)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PassTicket.spokenRoute(origin: face.origin, destination: face.destination))
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(PassTicket.countTitle) \(face.fieldValue(2))")
                        .font(.system(size: PassCardStyle.metaSize))
                        .foregroundStyle(text2)
                        .lineLimit(1)
                        .accessibilityLabel(face.spokenField(2))
                    Spacer(minLength: JPSpace.xs)
                    Text(PassTicket.shortValidity)
                        .font(.system(size: PassCardStyle.validitySize))
                        .tracking(PassCardStyle.validitySize * PassCardStyle.validityTracking)
                        .foregroundStyle(PassFaceColor.of(PassFacePalette.text3))
                        .fixedSize()
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(face.name)
                        .font(.system(size: PassCardStyle.metaSize))
                        .foregroundStyle(text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: JPSpace.xs)
                    Text("\(face.fieldValue(0))\u{2002}\(face.fieldValue(1))")
                        .font(.system(size: PassCardStyle.metaSize).monospacedDigit())
                        .foregroundStyle(text2)
                        .lineLimit(1)
                        .fixedSize()
                        .accessibilityLabel("\(face.spokenField(0))、\(face.spokenField(1))")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(width: 300, height: 430 - 220, alignment: .topLeading)
            .offset(y: 220)
        }
        .frame(width: 300, height: 430, alignment: .topLeading)
    }

    /// 区間の1行（明朝 26・字そのものが箔）。長い地名は 13 まで縮める
    private func routeLine(_ place: String, mark: String, foil: LinearGradient) -> some View {
        Text(PassTicket.marksLead ? "\(mark) \(place)" : "\(place) \(mark)")
            .font(.custom(JPFont.displayName, fixedSize: 26))
            .foregroundStyle(foil)
            .lineLimit(1)
            .minimumScaleFactor(PassCardStyle.routeMinSize / 26)
    }
}

// MARK: - 21 漆と蒔絵

/// 21 漆と蒔絵: 奥に朱の沈む黒漆の深い艶、裾に金粉の霞、写真の縁に金の覆輪。傾けると鏡面に細く鋭い光が走る
struct PassUrushiFace: View {
    let face: PassTicketFace
    let light: PassFaceLight.Point
    var onPhotoTap: (() -> Void)?

    var body: some View {
        let foil = PassFaceColor.foil(light)
        ZStack(alignment: .topLeading) {
            PassLacquerMaterial(light: light)
            // 金の覆輪（写真の窓の外の縁 16〜19・写真には重ねない）
            PassGoldRim(light: light, size: CGSize(width: 268, height: 184))
                .offset(x: 16, y: 16)
            PassFacePhoto(photo: face.photo, width: 262, height: 178, corner: 6, gone: face.photoGone, onTap: onPhotoTap)
                .offset(x: 19, y: 19)
            VStack(alignment: .leading, spacing: 9) {
                PassFaceHeadRow(face: face, headline: face.headline, head: AnyShapeStyle(foil), number: AnyShapeStyle(foil))
                PassFaceRoute(face: face, width: 260, names: AnyShapeStyle(Color.white),
                              marks: AnyShapeStyle(PassFaceColor.of(PassFacePalette.text2)), arrow: WebTheme.accent)
                PassFaceFields(fields: face.fields, label: PassFaceColor.of(PassFacePalette.text3),
                               value: Color.white.opacity(0.96),
                               topLine: WebTheme.accent.opacity(0.28), bottomLine: WebTheme.accent.opacity(0.28))
                PassFaceFooter(name: face.name, nameColor: PassFaceColor.of(PassFacePalette.text2),
                               validityColor: PassFaceColor.of(PassFacePalette.text3))
            }
            .frame(width: 260, alignment: .topLeading)
            .offset(x: 20, y: 214)
        }
        .frame(width: 300, height: 430, alignment: .topLeading)
    }
}

// MARK: - 26 型押しの革

/// 26 型押しの革: 光でしぼが立つ黒茶の革、真鍮の糸の破線ステッチ、写真は沈んだ窓。「乗車券」と区間は金の箔押し、
/// 小さな字は読める明るさ（モックの色）。**磨き込みすぎない**
struct PassLeatherFace: View {
    let face: PassTicketFace
    let light: PassFaceLight.Point
    var onPhotoTap: (() -> Void)?

    private var pressed: [PassFaceTextShadow] { [PassFaceTextShadow(color: Color.black.opacity(0.7), y: 1)] }

    var body: some View {
        let foil = PassFaceColor.foil(light)
        ZStack(alignment: .topLeading) {
            PassLeatherMaterial(light: light)
            // 沈んだ窓: 窓の外を黒い縁で囲み、下にかすかな明るい縁（写真の上には影を落とさない）
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(Color.black.opacity(0.7), lineWidth: 1)
                .frame(width: 258, height: 180)
                .offset(x: 21, y: 21)
                .accessibilityHidden(true)
            Rectangle().fill(PassFaceColor.of(0xFFE6C8, 0.10)).frame(width: 244, height: 1).offset(x: 28, y: 201)
                .accessibilityHidden(true)
            PassFacePhoto(photo: face.photo, width: 256, height: 178, corner: 6, gone: face.photoGone, onTap: onPhotoTap)
                .offset(x: 22, y: 22)
            VStack(alignment: .leading, spacing: 9) {
                PassFaceHeadRow(face: face, headline: face.headline, head: AnyShapeStyle(foil),
                                number: AnyShapeStyle(PassFaceColor.of(PassFacePalette.leatherNumber)),
                                numberWeight: .bold, shadows: pressed)
                PassFaceRoute(face: face, width: 252, names: AnyShapeStyle(foil), marks: AnyShapeStyle(foil),
                              arrow: WebTheme.accent, shadows: [PassFaceTextShadow(color: Color.black.opacity(0.6), y: 1)])
                PassFaceFields(fields: face.fields, label: PassFaceColor.of(PassFacePalette.leatherLabel),
                               value: PassFaceColor.of(PassFacePalette.leatherValue),
                               topLine: Color.black.opacity(0.55), bottomLine: PassFaceColor.of(0xFFE6C8, 0.07))
                PassFaceFooter(name: face.name, nameColor: PassFaceColor.of(PassFacePalette.leatherName),
                               validityColor: PassFaceColor.of(PassFacePalette.leatherLabel))
            }
            .frame(width: 252, alignment: .topLeading)
            .offset(x: 24, y: 214)
        }
        .frame(width: 300, height: 430, alignment: .topLeading)
    }
}
