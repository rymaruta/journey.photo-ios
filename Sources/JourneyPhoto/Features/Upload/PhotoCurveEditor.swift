import SwiftUI

/// トーンカーブの板（2026-12-14）。5つの点（影・暗め・中間・明るめ・光）を上下に引いて、明るさの線を曲げる。
/// 「明るさ」は全体、「赤」「緑」「青」はその色だけ。横の位置は動かさない（点を足す・消す操作を覚えなくてよい）。
///
/// 描く線は書き出しと同じ式（`PhotoColorLUT.evaluate`・なめらかで行き過ぎない曲線）。
/// 読み上げでは点ごとに上下で動かせる（調整できる要素）
struct PhotoCurveEditor: View {
    @Binding var screen: PhotoEditScreen

    /// 曲線の箱の高さ（pt）。横は画面の幅いっぱい
    static let boxHeight: CGFloat = 112
    /// 点の見た目の大きさと、当たりの大きさ
    private static let dotSize: CGFloat = 12
    private static let hitSize: CGFloat = 44
    /// 読み上げで1回に動かす量
    private static let accessibilityStep = 0.05

    /// 引き始めた点（引いている間は、指の位置から高さを決める）
    @State private var dragging: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(PhotoCurves.Channel.allCases) { channel in
                    channelChip(channel)
                }
                Spacer(minLength: 0)
                PhotoEditResetButton(enabled: !screen.curve.isIdentity, title: L("直線に戻す", "Reset"),
                                     accessibilityLabel: L("\(screen.curveChannel.label)の線を直線に戻す",
                                                           "Reset the \(screen.curveChannel.label) curve")) {
                    screen.resetCurve()
                }
            }
            .padding(.horizontal, 16)
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            GeometryReader { proxy in
                let size = proxy.size
                ZStack(alignment: .topLeading) {
                    grid(size)
                    curvePath(size)
                        .stroke(Self.lineColor(screen.curveChannel), lineWidth: 2)
                    ForEach(PhotoToneCurve.xs.indices, id: \.self) { index in
                        handle(index, size: size)
                    }
                }
                .coordinateSpace(.named(Self.space))
            }
            .frame(height: Self.boxHeight)
            .padding(.horizontal, 22)
        }
    }

    private static let space = "photoCurve"

    // MARK: - 線の札

    private func channelChip(_ channel: PhotoCurves.Channel) -> some View {
        let selected = screen.curveChannel == channel
        let changed = !screen.current.sanitized.curves[channel].isIdentity
        return Button {
            screen.curveChannel = channel
        } label: {
            HStack(spacing: 4) {
                if channel != .master {
                    Circle().fill(Self.lineColor(channel)).frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                Text(channel.label)
                    .jpSystemFont(12, weight: selected ? .semibold : .regular, relativeTo: .caption)
                    .foregroundStyle(selected ? WebTheme.accent : PhotoEditView.idle)
                    .fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .background(selected ? PhotoEditView.selectedFill : Color.clear, in: Capsule())
            .overlay(alignment: .topTrailing) {
                if changed {
                    Circle().fill(WebTheme.accent)
                        .frame(width: StoryTool.dotSize, height: StoryTool.dotSize)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(changed ? L("\(channel.label)の線、変えてあります", "\(channel.label) curve, adjusted")
                                    : L("\(channel.label)の線", "\(channel.label) curve"))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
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

    private func handle(_ index: Int, size: CGSize) -> some View {
        let x = PhotoToneCurve.xs[index]
        let y = screen.curve.ys[index]
        let point = CGPoint(x: size.width * CGFloat(x), y: size.height * CGFloat(1 - y))
        return Circle()
            .fill(dragging == index ? WebTheme.accent : WebTheme.foreground)
            .frame(width: Self.dotSize, height: Self.dotSize)
            .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
            .frame(width: Self.hitSize, height: Self.hitSize)
            .contentShape(Rectangle())
            .position(x: point.x, y: point.y)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        dragging = index
                        guard size.height > 0 else { return }
                        screen.dragCurve(point: index, y: 1 - Double(value.location.y / size.height))
                    }
                    .onEnded { _ in
                        dragging = nil
                        screen.endDrag()
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(Self.pointLabel(index))
            .accessibilityValue("\(Int((y * 100).rounded()))")
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? Self.accessibilityStep : -Self.accessibilityStep
                screen.dragCurve(point: index, y: y + step)
                screen.endDrag()
            }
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
