import SwiftUI

/// 影と光の色の板（2026-12-29・くわしくの「色」）。影、中間、明るい所の3つの色の輪と、釣り合いのつまみ1本。
/// 計算は `PhotoColorGrading` と `PhotoColorWheel`（純）。
///
/// 行の列の代わりに同じ高さ（`PhotoEditView.panelHeight`）の中で開く: 上の段 44 ＋ 輪 68 ＋ 名前 16 ＋ つまみ 44 ＝ 172
struct PhotoGradingBoard: View {
    @Binding var screen: PhotoEditScreen

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                topRow.viewTypeBoundary()
                // 幅 320 で大きい文字のとき（名前は長押しで大きく見せる）
                topRow.viewTypeBoundary().dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .padding(.horizontal, 12)
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            HStack(spacing: 0) {
                ForEach(PhotoColorGrading.Tone.allCases) { tone in
                    PhotoColorWheelView(screen: $screen, tone: tone)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 8)
            balanceRow
        }
    }

    fileprivate var topRow: some View {
        HStack(spacing: 4) {
            PhotoEditBoardBack(title: PhotoEditScreen.Board.grading.label, compact: false) {
                screen.closeBoard()
            }
            Spacer(minLength: 0)
            PhotoEditResetButton(enabled: screen.canResetGrading, title: L("元に戻す", "Reset"),
                                 accessibilityLabel: L("影と光の色を元に戻す", "Reset color grading")) {
                screen.resetGrading()
            }
        }
    }

    private var balanceRow: some View {
        let value = screen.gradingBalanceSlider
        return PhotoEditSliderRow(title: L("釣り合い", "Balance"), value: value, range: PhotoEditScreen.adjustmentSliderRange,
                                  valueText: PhotoEditScreen.valueText(value), isChanged: value != 0,
                                  spokenTitle: L("影と明るい所の釣り合い", "Shadow and highlight balance"),
                                  identifier: "photoEdit.grading.balance",
                                  onChange: { screen.dragGradingBalance($0) }, onEnd: { screen.endDrag() },
                                  onReset: { screen.dragGradingBalance(0); screen.endDrag() })
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [("GradingBoard", Self.Body.self), ("GradingBoard.topRow", D.type { (v: Self) in v.topRow }),
                ("ColorWheel", PhotoColorWheelView.Body.self), ("ColorWheel.wheel", D.type { (v: PhotoColorWheelView) in v.wheel })]
    }
}

/// 色の輪1つ。点は指の所へ跳ばず動いた分だけ動き、軽く押すとそこの色になる（`PhotoColorWheel`）
struct PhotoColorWheelView: View {
    @Binding var screen: PhotoEditScreen
    let tone: PhotoColorGrading.Tone

    /// 輪の大きさと、点の大きさ
    private static let size: CGFloat = 68
    private static let dotSize: CGFloat = 12
    /// 点の動ける半径（点が輪からはみ出さない）
    private static let radius: CGFloat = (size - dotSize) / 2

    /// 触れたときの色（触れていなければ nil）と、もう動かしたか
    @State private var start: PhotoColorGrading.Tint?
    @State private var moves = false
    /// 着信などで取り消されると `onEnded` が届かないので、触れているかを別に持つ（`PhotoEditMiddleRow` と同じ）
    @GestureState private var touching = false

    private var tint: PhotoColorGrading.Tint { screen.grading[tone] }

    var body: some View {
        VStack(spacing: 0) {
            wheel.viewTypeBoundary()
            Text(tone.label)
                .jpSystemFont(12, relativeTo: .caption)
                .foregroundStyle(tint.isZero ? PhotoEditView.idle : WebTheme.accent)
                .lineLimit(1)
        }
        .dynamicTypeSize(...PhotoEditView.typeLimit)
        .onChange(of: touching) { _, now in if !now { finish() } }
        // 動かしている途中で板が閉じたら（ほかの指で「‹」や札を押した）、離したことにして1手にまとめる
        .onDisappear(perform: finish)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("\(tone.label)の色", "\(tone.label) color"))
        .accessibilityValue(PhotoColorWheel.spoken(tint))
        .accessibilityAdjustableAction { direction in
            set(PhotoColorWheel.nudged(tint, up: direction == .increment))
        }
        .accessibilityActions {
            ForEach(PhotoColorBand.allCases) { band in
                Button(L("\(band.label)にする", "Set to \(band.label)")) { set(PhotoColorWheel.named(band, from: tint)) }
            }
        }
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.grading.\(tone.rawValue)")
    }

    fileprivate var wheel: some View {
        ZStack {
            Circle().fill(Self.hues)
            Circle().fill(Self.center)
            Circle()
                .fill(WebTheme.foreground)
                .frame(width: Self.dotSize, height: Self.dotSize)
                .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
                .offset(x: Self.radius * CGFloat(tint.x), y: Self.radius * CGFloat(tint.y))
        }
        .frame(width: Self.size, height: Self.size)
        .contentShape(Rectangle())
        .gesture(drag)
    }

    /// 色相は右が 0 度で時計回り（`PhotoColorGrading.Tint` と同じ向き）
    private static let hues = AngularGradient(colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 0.72, brightness: 0.92) },
                                              center: .center, startAngle: .degrees(0), endAngle: .degrees(360))
    /// 真ん中ほど色が無い
    private static let gray = Color(red: 0.47, green: 0.47, blue: 0.47)
    private static let center = RadialGradient(colors: [gray, gray.opacity(0)],
                                               center: .center, startRadius: 0, endRadius: size / 2)

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                let from = start ?? tint
                start = from
                let dx = Double(value.translation.width), dy = Double(value.translation.height)
                // 少しのずれは押しただけと見る
                guard moves || dx * dx + dy * dy > 16 else { return }
                moves = true
                screen.dragGrading(tone, to: PhotoColorWheel.dragged(from: from, dx: dx, dy: dy, radius: Double(Self.radius)))
            }
            .onEnded { value in
                if start != nil, !moves {
                    let middle = Self.size / 2
                    screen.dragGrading(tone, to: PhotoColorWheel.tapped(x: Double(value.location.x - middle),
                                                                        y: Double(value.location.y - middle),
                                                                        radius: Double(Self.radius)))
                }
                finish()
            }
    }

    private func finish() {
        guard start != nil else { return }
        start = nil
        moves = false
        screen.endDrag()
    }

    private func set(_ next: PhotoColorGrading.Tint) {
        screen.dragGrading(tone, to: next)
        screen.endDrag()
    }
}
