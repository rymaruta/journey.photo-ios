import SwiftUI
#if os(iOS)
import UIKit
#endif

/// 写真の編集のつまみ1行（2026-12-29・SPEC「くわしくの画面」）。名前 84pt、つまみ、値。
/// 強さ、かんたんの4つ、くわしくの行、色ごと、傾きのどれも、この1つで描く。
///
/// - 動かし方は `PhotoEditSliderDrag`: 行のどこからでも横に動かせ、ゆっくり動かすと1刻みで止められる。0 を通るとき軽く手ごたえを返す
/// - **縦に流す列の中に置ける。** 横に動いた指だけを受け、縦に動いた指は列の流しに渡す（`PhotoEditRowTouch`）
/// - 2回押すと 0 に戻す（`onReset` を渡したとき。読み上げには「0に戻す」の操作を付ける）
/// - 変えた項目は名前と値を真鍮に（黒地の上）
/// - 細かい所を持つ項目（`details`）は名前の横に印が付き、名前を押すと、すぐ下に行が開く（2026-12-29）
/// - 「くわしく」では、値を押すと数字で入れられる（`allowsPhotoEditNumberEntry`、`PhotoEditNumberEntry`）
struct PhotoEditSliderRow: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let valueText: String
    let isChanged: Bool
    /// 読み上げの名前（nil なら `title`）
    var spokenTitle: String?
    var identifier: String = ""
    /// 動かしている途中
    let onChange: (Double) -> Void
    /// 指を離した
    let onEnd: () -> Void
    var onReset: (() -> Void)?
    var details: Details?
    /// 親の項目の下に開いた行か（名前を少し下げて、親の続きだと分かるようにする）
    var isNested = false

    /// 細かい所の開け閉め
    struct Details {
        let isOpen: Bool
        /// 開いた先のどれかを変えてあるか（閉じていても分かるように、印を真鍮にする）
        let isChanged: Bool
        let toggle: () -> Void
    }

    static let titleWidth: CGFloat = 84
    static let thumbSize: CGFloat = 24
    private static let valueWidth: CGFloat = 38

    @ScaledMetric(relativeTo: .footnote) private var titleWidth: CGFloat = PhotoEditSliderRow.titleWidth
    /// 名前の字の大きさ（設定に付いて伸びる）。縮める下限の計算に使う
    @ScaledMetric(relativeTo: .footnote) private var titleSize: CGFloat = 13
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var drag: PhotoEditSliderDrag?
    /// 0 を通った回数（軽い手ごたえ）
    @State private var zeroTicks = 0
    @State private var trackWidth: CGFloat = 0
    @Environment(\.allowsPhotoEditNumberEntry) private var allowsNumbers
    /// 値を押して、数字を入れている間
    @State private var enteringNumber = false
    @State private var numberText = ""

    var body: some View {
        layout.viewTypeBoundary()
            .padding(.horizontal, JPSpace.gutter)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
            .overlay {
                PhotoEditRowTouch(zones: zones, onMove: moved, onEnd: ended, onDoubleTap: onReset,
                                  onZoneTap: { $0 == .title ? details?.toggle() : beginNumber() })
            }
            .modifier(PhotoEditNumberAlert(isShown: $enteringNumber, text: $numberText, title: spokenTitle ?? title,
                                           current: valueText, range: range, apply: enterNumber))
            // 動かしている途中で行が消えたら（札を替えたなど）、離したことにして1手にまとめる
            .onDisappear(perform: ended)
            .sensoryFeedback(.impact(weight: .light), trigger: zeroTicks)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenTitle ?? title)
            .accessibilityValue(valueText)
            .accessibilityAdjustableAction { direction in nudge(up: direction == .increment) }
            .accessibilityActions {
                if let onReset, isChanged { Button(L("0に戻す", "Reset to 0"), action: onReset) }
                if allowsNumbers { Button(L("数字で入れる", "Enter a number"), action: beginNumber) }
                if let details {
                    Button(details.isOpen ? L("細かい項目を閉じる", "Hide details") : L("細かい項目を開く", "Show details"),
                           action: details.toggle)
                }
            }
            .accessibilityIdentifier(identifier)
    }

    /// アクセシビリティの文字では、つまみの幅が無くなるので名前と値を上の段に置く。名前は2行まで（切らない）
    @ViewBuilder
    private var layout: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 0) {
                HStack(spacing: JPSpace.s) {
                    titleLabel(lines: 2)
                    Spacer(minLength: 0)
                    valueLabel
                }
                track.frame(height: WebTheme.minTapTarget)
            }
        } else {
            HStack(spacing: JPSpace.s) {
                titleLabel(lines: 1).frame(width: titleWidth, alignment: .leading)
                // 溝は与えただけ縦に伸びる（`GeometryReader`）。高さを決めないと道具の段が写真の欄と半分ずつになり、
                // 「かんたん」だけ写真が 528pt から 354pt に縮んだ（2026-12-29・Mac の画面の試験）
                track.frame(height: WebTheme.minTapTarget)
                valueLabel.frame(minWidth: Self.valueWidth, alignment: .trailing)
            }
        }
    }

    private func titleLabel(lines: Int) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .jpSystemFont(13, relativeTo: .footnote)
                .foregroundStyle(isChanged ? WebTheme.accent : PhotoEditView.idle)
                .lineLimit(lines)
                .minimumScaleFactor(WebTheme.minimumScale(forTextSize: titleSize))
                .fixedSize(horizontal: false, vertical: true)
            if let details {
                Image(systemName: details.isOpen ? "chevron.up" : "chevron.down")
                    .jpSystemFont(10, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(details.isChanged ? WebTheme.accent : PhotoEditView.idle)
            }
        }
        .padding(.leading, isNested ? 8 : 0)
    }

    /// 行のうち、押すと働く所
    private var zones: PhotoEditRowZones {
        let stacked = typeSize.isAccessibilitySize
        // 大きい文字の段では、数字の当たりを出ている字の幅まで（「0」のときに、名前の横の印まで取らない）
        let digits = stacked ? min(4, Double(valueText.count)) : 4
        return PhotoEditRowZones(titleWidth: details == nil ? 0 : Double(JPSpace.gutter + titleWidth),
                                 valueWidth: allowsNumbers ? Double(max(Self.valueWidth, titleSize * CGFloat(digits) * 0.725) + JPSpace.gutter + 8) : 0,
                                 height: stacked ? Double(titleSize * 1.6 + 12) : nil)
    }

    private var valueLabel: some View {
        Text(valueText)
            .font(JPFont.number(15, weight: .regular, relativeTo: .subheadline))
            .foregroundStyle(isChanged ? WebTheme.accent : WebTheme.foreground)
            .fixedSize()
    }

    /// 溝、0 の目盛り（両側に動く項目だけ）、つまみ
    private var track: some View {
        GeometryReader { proxy in
            let width = max(0, proxy.size.width - Self.thumbSize)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(PhotoEditView.track)
                    .frame(height: 4)
                if range.lowerBound < 0 {
                    Rectangle()
                        .fill(PhotoEditView.idle)
                        .frame(width: 2, height: 10)
                        .offset(x: Self.thumbSize / 2 + width * position(0) - 1)
                }
                Circle()
                    .fill(WebTheme.foreground)
                    .frame(width: Self.thumbSize, height: Self.thumbSize)
                    .offset(x: width * position(value))
            }
            .frame(maxHeight: .infinity)
            .onAppear { trackWidth = width }
            .onChange(of: width) { _, next in trackWidth = next }
        }
    }

    /// 溝の中の位置（0…1）
    private func position(_ value: Double) -> CGFloat {
        CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    // MARK: - 指

    private func moved(dx: Double, speed: Double) {
        var next = drag ?? PhotoEditSliderDrag(value: value, range: range, step: step)
        let before = next.value
        next.move(dx: dx, speed: speed, width: Double(trackWidth))
        drag = next
        guard next.value != before else { return }
        if PhotoEditSliderDrag.meetsZero(from: before, to: next.value) { zeroTicks += 1 }
        onChange(next.value)
    }

    private func ended() {
        guard drag != nil else { return }
        drag = nil
        onEnd()
    }

    private func beginNumber() {
        numberText = ""
        enteringNumber = true
    }

    /// 数字を入れて決めた。読めない字と空なら変えない
    private func enterNumber() {
        guard let next = PhotoEditNumberEntry.value(from: numberText, range: range, step: step), next != value else { return }
        onChange(next)
        onEnd()
    }

    private func nudge(up: Bool) {
        let amount = PhotoEditSliderDrag.accessibilityStep(range: range, step: step)
        onChange(PhotoRecipe.clamp(value + (up ? amount : -amount), range))
        onEnd()
    }
}

extension PhotoEditSliderRow {
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [("SliderRow", Self.Body.self), ("SliderRow.layout", D.type { (v: Self) in v.layout }),
                ("SliderRow.track", D.type { (v: Self) in v.track })]
    }
}

/// 数字を入れる小さな窓。空の欄に今の値を薄く出し、打てばそのまま置き換わる
private struct PhotoEditNumberAlert: ViewModifier {
    @Binding var isShown: Bool
    @Binding var text: String
    let title: String
    let current: String
    let range: ClosedRange<Double>
    let apply: () -> Void

    func body(content: Content) -> some View {
        content.alert(title, isPresented: $isShown) {
            TextField(current, text: $text)
                .keyboardType(.numbersAndPunctuation)
            Button(Labels.Common.cancel, role: .cancel) { }
            Button(L("決める", "Done"), action: apply)
        } message: {
            Text(PhotoEditNumberEntry.hint(range: range))
        }
    }
}

private struct PhotoEditNumberEntryKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// つまみの数字を押して直接入れられるか（写真の編集の「くわしく」だけ）
    var allowsPhotoEditNumberEntry: Bool {
        get { self[PhotoEditNumberEntryKey.self] }
        set { self[PhotoEditNumberEntryKey.self] = newValue }
    }
}

/// つまみの行に重ねて指を受ける見えない部品。UIKit のパンで受けるのは、SwiftUI の `DragGesture` だと縦に流す列の中で
/// 列の流しと取り合いになるため（`ProfileSwipeCatcher` と同じ考え）
struct PhotoEditRowTouch: View {
    var zones = PhotoEditRowZones()
    /// 横に動いた量（前の回から・pt）と速さ（pt/秒）
    let onMove: (Double, Double) -> Void
    let onEnd: () -> Void
    let onDoubleTap: (() -> Void)?
    var onZoneTap: (PhotoEditRowZones.Zone) -> Void = { _ in }

    var body: some View {
        #if os(iOS)
        PhotoEditRowTouchHost(handlers: self)
        #else
        Color.clear
        #endif
    }
}

#if os(iOS)
struct PhotoEditRowTouchHost: UIViewRepresentable {
    let handlers: PhotoEditRowTouch

    func makeCoordinator() -> Coordinator { Coordinator(handlers) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.addGestureRecognizer(context.coordinator.pan)
        view.addGestureRecognizer(context.coordinator.doubleTap)
        view.addGestureRecognizer(context.coordinator.zoneTap)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.handlers = handlers
        context.coordinator.doubleTap.isEnabled = handlers.onDoubleTap != nil
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var handlers: PhotoEditRowTouch

        init(_ handlers: PhotoEditRowTouch) { self.handlers = handlers }

        lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            return pan
        }()

        lazy var doubleTap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
            tap.numberOfTapsRequired = 2
            tap.delegate = self
            return tap
        }()

        /// 名前か数字を押した
        lazy var zoneTap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tappedZone(_:)))
            tap.delegate = self
            return tap
        }()

        private func hitZone(at touch: CGPoint, in view: UIView?) -> PhotoEditRowZones.Zone? {
            guard let view else { return nil }
            return handlers.zones.zone(x: Double(touch.x), y: Double(touch.y), rowWidth: Double(view.bounds.width))
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began, .changed:
                let dx = Double(pan.translation(in: pan.view).x)
                pan.setTranslation(.zero, in: pan.view)
                // 動き出しと認めるまでにたまった分は捨てる（触れて少し動いただけで値が跳ばない）
                guard pan.state == .changed else { return }
                handlers.onMove(dx, Double(pan.velocity(in: pan.view).x))
            case .ended, .cancelled, .failed:
                handlers.onEnd()
            default:
                break
            }
        }

        @objc private func tappedTwice() { handlers.onDoubleTap?() }

        @objc private func tappedZone(_ tap: UITapGestureRecognizer) {
            if let zone = hitZone(at: tap.location(in: tap.view), in: tap.view) { handlers.onZoneTap(zone) }
        }

        /// 名前と数字を押したのは、待たずにそこの働きにする（2回押しの「0に戻す」は、ほかの所だけ）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            let inZone = hitZone(at: touch.location(in: gestureRecognizer.view), in: gestureRecognizer.view) != nil
            if gestureRecognizer === zoneTap { return inZone }
            if gestureRecognizer === doubleTap { return !inZone }
            return true
        }

        /// 横に動いた指だけ始める。縦に動いた指は列の流しへ
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === pan else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }
    }
}
#endif
