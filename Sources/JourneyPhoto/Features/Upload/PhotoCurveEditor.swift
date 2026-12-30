import SwiftUI

/// トーンカーブの板（2026-12-14）。5つの点（影・暗め・中間・明るめ・光）を上下に引いて、明るさの線を曲げる。
/// 「明るさ」は全体、「赤」「緑」「青」はその色だけ。横の位置は動かさない（点を足す・消す操作を覚えなくてよい）。
///
/// 描く線は書き出しと同じ式（`PhotoColorLUT.evaluate`・なめらかで行き過ぎない曲線）。
/// 読み上げでは点ごとに上下で動かせる（調整できる要素）
///
/// 2026-12-16（デザインの頁28 案1）: 行の列の代わりに道具の段の中で開く。左上の「‹ トーンカーブ」で列に戻る。
/// 段の高さ（`PhotoEditView.panelHeight`）に収めるため、箱を 112 から 108 にした
struct PhotoCurveEditor: View {
    @Binding var screen: PhotoEditScreen

    /// 曲線の箱の高さ（pt）。横は画面の幅いっぱい
    static let boxHeight: CGFloat = 108
    /// 点の見た目の大きさと、当たりの大きさ
    private static let dotSize: CGFloat = 12
    private static let hitSize: CGFloat = 44
    /// 読み上げで1回に動かす量
    private static let accessibilityStep = 0.05

    /// 引いている点と、触れたときの高さ
    @State private var grab = PhotoEditGrab<Int, Double>()
    /// もう動かしたか
    @State private var moves = false
    /// これだけ動いたら引いたと見る。触れただけでは変えない
    private static let moveSlop: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                topRow(compact: false).viewTypeBoundary()
                topRow(compact: true).viewTypeBoundary()
                // 幅 320 で大きい文字のとき（名前は長押しで大きく見せる）
                topRow(compact: true).viewTypeBoundary().dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .padding(.horizontal, 12)
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            GeometryReader { proxy in
                let size = proxy.size
                ZStack(alignment: .topLeading) {
                    grid(size)
                    curvePath(size)
                        .stroke(Self.lineColor(screen.curveChannel), lineWidth: 2)
                    ForEach(PhotoToneCurve.xs.indices, id: \.self) { index in
                        handle(index, size: size).viewTypeBoundary()
                    }
                }
            }
            .frame(height: Self.boxHeight)
            .padding(.horizontal, 22)
        }
    }

    // MARK: - 線の札

    /// 「‹ トーンカーブ」、線の札（明るさ・赤・緑・青）、「直線に戻す」。狭い画面では「‹」と「戻す」
    func topRow(compact: Bool) -> some View {
        HStack(spacing: compact ? 2 : 4) {
            PhotoEditBoardBack(title: PhotoEditScreen.Board.curve.label, compact: compact) {
                screen.closeBoard()
            }
            ForEach(PhotoCurves.Channel.allCases) { channel in
                PhotoEditBoardChip(label: channel.label,
                                   leading: channel == .master ? nil : Self.lineColor(channel),
                                   selected: screen.curveChannel == channel,
                                   changed: !screen.current.sanitized.curves[channel].isIdentity,
                                   accessibilityLabel: L("\(channel.label)の線", "\(channel.label) curve")) {
                    screen.curveChannel = channel
                }
            }
            Spacer(minLength: 0)
            PhotoEditResetButton(enabled: !screen.curve.isIdentity, title: compact ? L("戻す", "Reset") : L("直線に戻す", "Reset"),
                                 accessibilityLabel: L("\(screen.curveChannel.label)の線を直線に戻す",
                                                       "Reset the \(screen.curveChannel.label) curve")) {
                screen.resetCurve()
            }
        }
    }

    /// 線の色。明るさは白、色の線はその色（黒地の上で見える明るさ）
    static func lineColor(_ channel: PhotoCurves.Channel) -> Color {
        switch channel {
        case .master: return WebTheme.foreground
        case .red: return Color(red: 1, green: 0.42, blue: 0.42)
        case .green: return Color(red: 0.42, green: 0.86, blue: 0.5)
        case .blue: return Color(red: 0.45, green: 0.62, blue: 1)
        }
    }

    // MARK: - 箱

    private func grid(_ size: CGSize) -> some View {
        Path { path in
            for i in 0...4 {
                let x = size.width * CGFloat(i) / 4
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                let y = size.height * CGFloat(i) / 4
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        .stroke(WebTheme.outline.opacity(0.6), lineWidth: 0.5)
        .overlay(
            // 変えていない線（斜めの直線）を薄く残す。どれだけ曲げたかが見える
            Path { path in
                path.move(to: CGPoint(x: 0, y: size.height))
                path.addLine(to: CGPoint(x: size.width, y: 0))
            }
            .stroke(WebTheme.outline, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        )
        .accessibilityHidden(true)
    }

    private func curvePath(_ size: CGSize) -> Path {
        let curve = screen.curve
        return Path { path in
            let steps = 64
            for i in 0...steps {
                let x = Double(i) / Double(steps)
                let y = PhotoColorLUT.evaluate(curve, at: x)
                let point = CGPoint(x: size.width * CGFloat(x), y: size.height * CGFloat(1 - y))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }

    // MARK: - 点

    func handle(_ index: Int, size: CGSize) -> some View {
        let x = PhotoToneCurve.xs[index]
        let y = screen.curve.ys[index]
        let point = CGPoint(x: size.width * CGFloat(x), y: size.height * CGFloat(1 - y))
        return Circle()
            .fill(grab.handle == index ? WebTheme.accent : WebTheme.foreground)
            .frame(width: Self.dotSize, height: Self.dotSize)
            .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
            .frame(width: Self.hitSize, height: Self.hitSize)
            .contentShape(Rectangle())
            .position(x: point.x, y: point.y)
            .modifier(PhotoEditDrag(changed: { moved in
                guard let from = grab.start(index, at: y),
                      let next = Self.height(from: from, moved: moved.height, box: size.height, moves: moves) else { return }
                moves = true
                screen.dragCurve(point: index, y: next)
            }, finished: {
                guard grab.end(index) else { return }
                moves = false
                screen.endDrag()
            }))
            .accessibilityElement()
            .accessibilityLabel(Self.pointLabel(index))
            .accessibilityValue("\(Int((y * 100).rounded()))")
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? Self.accessibilityStep : -Self.accessibilityStep
                screen.dragCurve(point: index, y: y + step)
                screen.endDrag()
            }
    }

    /// 引いた後の点の高さ（0…1）。**指の所へ跳ばず、動いた分だけ動く**（前は触れただけで指の高さになり、写真の明るさが
    /// 変わった・2026-12-30）。まだ引いたと見ない間は nil
    static func height(from start: Double, moved: CGFloat, box: CGFloat, moves: Bool) -> Double? {
        guard box > 0, moves || abs(moved) > moveSlop else { return nil }
        return start - Double(moved / box)
    }

    /// 点の読み上げ（影から光へ）
    static func pointLabel(_ index: Int) -> String {
        switch index {
        case 0: return L("影", "Shadows point")
        case 1: return L("暗め", "Darks point")
        case 2: return L("中間", "Midtones point")
        case 3: return L("明るめ", "Lights point")
        default: return L("光", "Highlights point")
        }
    }
}
