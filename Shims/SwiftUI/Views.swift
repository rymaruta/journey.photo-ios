// 画面の部品（模型）。**中身は持たない**。
import Foundation

public struct Text: View {
    public init(_ s: String) {}
    public init(_ s: Substring) {}
    public init<S: StringProtocol>(_ s: S) {}
    /// 訳さずにそのまま出す字（本物と同じ）
    public init(verbatim content: String) {}
    /// 字の並びの中に置く印（`Text(題) + Text(Image(systemName: "pencil"))`）。本物は iOS 14〜
    public init(_ image: Image) {}
    /// 部分にリンク（`.link`）を付けた文字。本物は iOS 15〜
    public init(_ attributed: AttributedString) {}
    public var body: Never { fatalError("模型") }
    public enum Case { case uppercase, lowercase }
    /// 一部だけ太くする（`Text(a).bold() + Text(b)`）。本物は Text を返す
    public func bold() -> Text { self }
    /// 一部だけ字の太さを替える（`Text(名前).fontWeight(.semibold) + Text(続き)`）。本物は Text を返す
    public func fontWeight(_ weight: Font.Weight?) -> Text { self }
    /// 字間（本物は Text を返す。外の `View.tracking` より優先）
    public func tracking(_ tracking: CGFloat) -> Text { self }
    /// 一部だけ色を変える（`Text(a).foregroundStyle(白) + Text(b).foregroundStyle(灰)`）。本物は iOS 17〜 で Text を返す
    public func foregroundStyle<S>(_ style: S) -> Text { self }
    /// 一部だけ字を替える（`Text(a) + Text(数).font(等幅の数字) + Text(b)`）。本物は Text を返す
    public func font(_ font: Font?) -> Text { self }
    public static func +(lhs: Text, rhs: Text) -> Text { lhs }
}

public struct Image: View {
    public init(systemName: String) {}
    /// 本物の `Image` は main actor に縛られない（どこからでも作れる）。模型の
    /// `View` は main actor なので、**ここだけ外す**——外さないと、画面の外で
    /// 絵を作る `StoryComposerView` の下書きが Linux 側だけで落ちる（013182d）
    nonisolated public init(uiImage: UIImageShim) {}
    /// アセットカタログの名前で引く（`BrandMark` など）
    public init(_ name: String) {}
    public func resizable() -> Image { self }
    /// 敷き詰め（布の織り目 `ClothWeave`・本物と同じ形）
    public func resizable(capInsets: EdgeInsets = EdgeInsets(), resizingMode: ResizingMode) -> Image { self }
    public enum ResizingMode { case stretch, tile }
    public func renderingMode(_ mode: TemplateRenderingMode?) -> Image { self }
    public func interpolation(_ interpolation: Interpolation) -> Image { self }
    /// 縮めた絵の縁をなめらかに（本物と同じ）
    public func antialiased(_ isAntialiased: Bool) -> Image { self }
    public enum TemplateRenderingMode { case template, original }
    public enum Interpolation { case none, low, medium, high }
    public func aspectRatio(_ ratio: Double? = nil, contentMode: ContentMode) -> Image { self }
    public var body: Never { fatalError("模型") }
}

public struct Label: View {
    /// 題と絵を別々に渡す版（数字と記号を組にするときに使う）
    public init<T: View, I: View>(@ViewBuilder _ title: () -> T, @ViewBuilder icon: () -> I) {}
    public init(_ title: String, systemImage: String) {}
    public init<S: StringProtocol>(_ title: S, systemImage: String) {}
    public var body: Never { fatalError("模型") }
}

public struct Button: View {
    public init<L: View>(action: @escaping () -> Void, @ViewBuilder label: () -> L) {}
    public init<S: StringProtocol>(_ title: S, action: @escaping () -> Void) {}
    public init<S: StringProtocol>(_ title: S, role: ButtonRole?, action: @escaping () -> Void) {}
    public init<L: View>(role: ButtonRole?, action: @escaping () -> Void, @ViewBuilder label: () -> L) {}
    public var body: Never { fatalError("模型") }
}
public struct ButtonRole {
    public static let destructive = ButtonRole(), cancel = ButtonRole()
}

public struct VStack: View {
    public init<C: View>(alignment: HorizontalAlignment = .center, spacing: Double? = nil,
                         @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
public struct LazyVStack: View {
    public init<C: View>(alignment: HorizontalAlignment = .center, spacing: Double? = nil,
                         pinnedViews: PinnedScrollableViews = [], @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
public struct LazyHStack: View {
    public init<C: View>(alignment: VerticalAlignment = .center, spacing: Double? = nil,
                         pinnedViews: PinnedScrollableViews = [], @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
public struct PinnedScrollableViews: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let sectionHeaders = PinnedScrollableViews(rawValue: 1)
}
public struct HStack: View {
    public init<C: View>(alignment: VerticalAlignment = .center, spacing: Double? = nil,
                         @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
public struct ZStack: View {
    public init<C: View>(alignment: Alignment = .center, @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
/// 線の引き方（破線など）。本物と同じ引数名で持つ
public enum LineCapShim { case butt, round, square }
/// 線の角の引き方（本物は `CGLineJoin`）
public enum LineJoinShim { case miter, round, bevel }
public struct StrokeStyle {
    public var lineWidth: Double
    public var lineCap: LineCapShim
    public var lineJoin: LineJoinShim
    /// 本物と同じ `[CGFloat]`（`[Double]` の変数をそのまま渡すと Mac でだけ落ちる・2026-10-17 run 480）
    public var dash: [CGFloat]
    public init(lineWidth: Double = 1, lineCap: LineCapShim = .butt, lineJoin: LineJoinShim = .miter, dash: [CGFloat] = []) {
        self.lineWidth = lineWidth
        self.lineCap = lineCap
        self.lineJoin = lineJoin
        self.dash = dash
    }
}
/// 角度（`rotationEffect(.degrees(-90))`）
public struct Angle {
    public static func degrees(_ v: Double) -> Angle { Angle() }
    public static func radians(_ v: Double) -> Angle { Angle() }
    public var radians: Double { 0 }
    /// 本物と同じく度でも読める（2026-10-16・2本指でひねった角度）
    public var degrees: Double { 0 }
}

public struct ViewThatFits: View {
    public init<C: View>(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
/// 表（行ごとに列の幅がそろう）
public struct Grid: View {
    public init<C: View>(alignment: Alignment = .center, horizontalSpacing: Double? = nil, verticalSpacing: Double? = nil,
                         @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
public struct GridRow: View {
    public init<C: View>(alignment: VerticalAlignment? = nil, @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
public struct Group: View {
    public init<C: View>(@ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
public struct Spacer: View {
    public init(minLength: Double) {}
    public init() {}
    public var body: Never { fatalError("模型") }
}
public struct Divider: View {
    public init() {}
    public var body: Never { fatalError("模型") }
}
public struct ProgressView: View {
    public init() {}
    public var body: Never { fatalError("模型") }
}

/// `ScrollViewReader` が中に渡す操作。本物と同じく `scrollTo(_:anchor:)`
public struct ScrollViewProxy {
    public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {}
}

public struct ScrollViewReader<Content: View>: View {
    public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) {}
    public var body: Never { fatalError("模型") }
}

public struct ScrollView: View {
    /// 本物と同じく `Axis.Set` を受ける
    public init<C: View>(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true,
                         @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}

public struct GridItem {
    public enum Size {
        case flexible(minimum: Double = 10, maximum: Double = .infinity)
        case fixed(Double)
        case adaptive(minimum: Double, maximum: Double = .infinity)
    }
    public init(_ size: Size = .flexible(), spacing: Double? = nil, alignment: Alignment? = nil) {}
}
public struct LazyVGrid: View {
    public init<C: View>(columns: [GridItem], spacing: Double? = nil, @ViewBuilder content: () -> C) {}
    /// 本物と同じく揃えを受ける
    public init<C: View>(columns: [GridItem], alignment: HorizontalAlignment, spacing: Double? = nil,
                         @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}

public struct ForEach: View {
    public init<D: RandomAccessCollection, C: View>(
        _ data: D, @ViewBuilder content: @escaping (D.Element) -> C) where D.Element: Identifiable {}
    public init<D: RandomAccessCollection, ID: Hashable, C: View>(
        _ data: D, id: KeyPath<D.Element, ID>, @ViewBuilder content: @escaping (D.Element) -> C) {}
    public var body: Never { fatalError("模型") }
    /// 行を長押しして動かす（本物と同じ・List と Form の中）
    public func onMove(perform action: ((IndexSet, Int) -> Void)?) -> ForEach { self }
    /// 行を左へスワイプして外す（本物と同じ・List と Form の中）
    public func onDelete(perform action: ((IndexSet) -> Void)?) -> ForEach { self }
}

public struct List: View {
    public init<C: View>(@ViewBuilder content: () -> C) {}
    public init<D: RandomAccessCollection, C: View>(
        _ data: D, @ViewBuilder rowContent: @escaping (D.Element) -> C) where D.Element: Identifiable {}
    public var body: Never { fatalError("模型") }
}
public struct Section: View {
    public init<C: View>(@ViewBuilder content: () -> C) {}
    public init<C: View>(_ title: String, @ViewBuilder content: () -> C) {}
    public init<C: View, F: View>(@ViewBuilder content: () -> C, @ViewBuilder footer: () -> F) {}
    public init<C: View, H: View, F: View>(@ViewBuilder content: () -> C,
                                           @ViewBuilder header: () -> H,
                                           @ViewBuilder footer: () -> F) {}
    public init<C: View, H: View>(@ViewBuilder content: () -> C, @ViewBuilder header: () -> H) {}
    public var body: Never { fatalError("模型") }
}
public struct Form: View {
    public init<C: View>(@ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}

public struct TextField: View {
    public init(_ title: String, text: Binding<String>) {}
    public init(_ title: String, text: Binding<String>, axis: Axis) {}
    /// 案内の字を自分で組む版（本物にもある・iOS 16）。写真の上の案内を白で出すのに使う
    public init(_ title: String, text: Binding<String>, prompt: Text?, axis: Axis) {}
    public var body: Never { fatalError("模型") }
}
public struct SecureField: View {
    public init(_ title: String, text: Binding<String>) {}
    /// 案内の字を自分で組む版（本物にもある・iOS 15）。見本の字の色を `WebTheme.placeholder` にする（`JPSecureField`）
    public init(_ title: String, text: Binding<String>, prompt: Text?) {}
    public var body: Never { fatalError("模型") }
}
/// 日付を選ぶ部品。本物は押すと暦が開く（`.compact`）
public struct DatePicker: View {
    public struct Components { public static let date = Components(), hourAndMinute = Components() }
    public init(_ title: String, selection: Binding<Date>, displayedComponents: Components) {}
    public init(_ title: String, selection: Binding<Date>, in range: PartialRangeFrom<Date>, displayedComponents: Components) {}
    /// 上下の両方で区切る版（本物にもある）。写真の撮影日（1990年〜今日）に使う
    public init(_ title: String, selection: Binding<Date>, in range: ClosedRange<Date>, displayedComponents: Components) {}
    public var body: Never { fatalError("模型") }
}
public struct Toggle: View {
    public init(_ title: String, isOn: Binding<Bool>) {}
    /// 札を自分で組む版（本物にもある。説明を2行にするのに使う）
    public init<L: View>(isOn: Binding<Bool>, @ViewBuilder label: () -> L) {}
    public var body: Never { fatalError("模型") }
}
public struct Picker: View {
    public init<S, C: View>(_ title: String, selection: Binding<S>, @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}
public struct Menu: View {
    public init<C: View, L: View>(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L) {}
    public var body: Never { fatalError("模型") }
}
public struct Link: View {
    public init(_ title: String, destination: URL) {}
    public init<L: View>(destination: URL, @ViewBuilder label: () -> L) {}
    public var body: Never { fatalError("模型") }
}
/// 共有シートの見出し（本物と同じ・題だけの版）
public struct SharePreview {
    public init(_ title: String) {}
}

public struct ShareLink: View {
    public init(item: URL) {}
    public init<L: View>(item: URL, preview: SharePreview, @ViewBuilder label: () -> L) {}
    public init<L: View>(item: URL, @ViewBuilder label: () -> L) {}
    /// 文字を配る版（本物にもある）。URL を持たないもの——地点の名前など——を配る
    public init(item: String) {}
    public init<L: View>(item: String, @ViewBuilder label: () -> L) {}
    public var body: Never { fatalError("模型") }
}

/// 貼り付けのボタン（本物と同じ形・iOS 16〜）。押した人がそのまま貼るので「ペーストを許可」の確かめが出ない
public struct PasteButton: View {
    public init<T>(payloadType: T.Type, onPaste: @escaping ([T]) -> Void) {}
    public var body: Never { fatalError("模型") }
}

public struct NavigationStack: View {
    public init<R: View>(@ViewBuilder root: () -> R) {}
    /// 積む値の並びを渡す版（iOS 16+）
    public init<D: MutableCollection & RandomAccessCollection & RangeReplaceableCollection, R: View>(
        path: Binding<D>, @ViewBuilder root: () -> R) where D.Element: Hashable {}
    public var body: Never { fatalError("模型") }
}
public struct NavigationLink: View {
    public init<D: View, L: View>(@ViewBuilder destination: () -> D, @ViewBuilder label: () -> L) {}
    public init<D: View>(_ title: String, @ViewBuilder destination: () -> D) {}
    public init<V: Hashable, L: View>(value: V, @ViewBuilder label: () -> L) {}
    public var body: Never { fatalError("模型") }
}
public struct TabView: View {
    public init<S, C: View>(selection: Binding<S>, @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}

public struct Circle: View, Shape {
    public init() {}
    public func strokeBorder<S: ShapeStyle>(_ style: S, lineWidth: Double) -> Circle { self }
    public func strokeBorder<S: ShapeStyle>(_ style: S, style strokeStyle: StrokeStyle) -> Circle { self }
    public func fill<S: ShapeStyle>(_ style: S) -> Circle { self }
    /// 輪の一部だけ（ストーリーの輪を本数で区切る）
    public func trim(from: Double, to: Double) -> Circle { self }
    public var body: Never { fatalError("模型") }
}
public struct Stepper: View {
    public init<L: View>(value: Binding<Int>, in range: ClosedRange<Int>, @ViewBuilder label: () -> L) {}
    public var body: Never { fatalError("模型") }
}
public struct Capsule: View, Shape {
    public func strokeBorder<S: ShapeStyle>(_ style: S, lineWidth: Double) -> Capsule { self }
    public func strokeBorder<S: ShapeStyle>(_ style: S, style strokeStyle: StrokeStyle) -> Capsule { self }
    public func fill<S: ShapeStyle>(_ style: S) -> Capsule { self }
    public init() {}
    public var body: Never { fatalError("模型") }
}
public enum RoundedCornerStyle { case circular, continuous }
public struct RoundedRectangle: View, Shape {
    public init(cornerRadius: Double) {}
    public init(cornerRadius: Double, style: RoundedCornerStyle) {}
    public func strokeBorder<S: ShapeStyle>(_ style: S, lineWidth: Double) -> RoundedRectangle { self }
    /// 破線の縁（本物は `StrokeStyle` の `dash` を使う）
    public func strokeBorder<S: ShapeStyle>(_ style: S, style strokeStyle: StrokeStyle) -> RoundedRectangle { self }
    public func fill<S: ShapeStyle>(_ style: S) -> RoundedRectangle { self }
    public var body: Never { fatalError("模型") }
}
public protocol Shape {}
extension Shape {
    /// 縁を引く（本物は `some View` を返す）。
    /// `Rectangle()` の初期化は MainActor に隔離されているので、呼ぶ側も合わせる
    /// （本物の `View` の修飾子も MainActor の上で呼ばれる）
    @MainActor public func stroke<S: ShapeStyle>(_ style: S, lineWidth: Double) -> Rectangle { Rectangle() }
    @MainActor public func stroke<S: ShapeStyle>(_ style: S, style strokeStyle: StrokeStyle) -> Rectangle { Rectangle() }
    /// 一部だけ描く（マイページの BGM のジャケットの縁を回る進み・`JacketEdge`）。本物は `Shape` の修飾子
    @MainActor public func trim(from: Double, to: Double) -> Rectangle { Rectangle() }
    /// 塗り方を決めて塗る（本物は `Shape.fill(_:style:)`。道の駅のスタンプのインクが外から内へ出る形）
    @MainActor public func fill<S: ShapeStyle>(_ style: S, style fillStyle: FillStyle) -> Rectangle { Rectangle() }
}
/// 自由な線（旅の一冊のルート図）。本物と同じく、閉包の中で点を足していく
public struct Path: View, Shape {
    nonisolated public init() {}
    nonisolated public init(_ callback: (inout Path) -> Void) {}
    nonisolated public mutating func move(to point: CGPoint) {}
    nonisolated public mutating func addLine(to point: CGPoint) {}
    nonisolated public mutating func addCurve(to point: CGPoint, control1: CGPoint, control2: CGPoint) {}
    /// 二次の曲線・丸・角丸の四角・弧（Pro の案内の線の絵）
    nonisolated public mutating func addQuadCurve(to point: CGPoint, control: CGPoint) {}
    nonisolated public mutating func addEllipse(in rect: CGRect) {}
    /// 四角（構図の切り出し枠の外の暗がり）
    nonisolated public mutating func addRect(_ rect: CGRect) {}
    nonisolated public mutating func addRoundedRect(in rect: CGRect, cornerSize: CGSize) {}
    nonisolated public mutating func addArc(center: CGPoint, radius: CGFloat, startAngle: Angle, endAngle: Angle, clockwise: Bool) {}
    /// 線を閉じる（Pro マークの六角形・本物と同じ）
    nonisolated public mutating func closeSubpath() {}
    /// 塗る（本物は `Shape` の修飾子）
    public func fill<S: ShapeStyle>(_ style: S) -> Path { self }
    /// 一部だけ描く（旅の記録の線を古い順に引く）。本物は `Shape` の修飾子
    public func trim(from: Double, to: Double) -> Path { self }
    public var body: Never { fatalError("模型") }
}
/// 角ごとに丸みを変える四角（iOS 16+）。ストーリーの写真は下の角だけ丸める
public struct UnevenRoundedRectangle: View, Shape {
    nonisolated public init(topLeadingRadius: Double = 0, bottomLeadingRadius: Double = 0,
                bottomTrailingRadius: Double = 0, topTrailingRadius: Double = 0) {}
    /// 縁を描く（本物は `Shape.stroke`）
    @MainActor public func stroke<S: ShapeStyle>(_ style: S, lineWidth: Double) -> UnevenRoundedRectangle { self }
    @MainActor public func stroke<S: ShapeStyle>(_ style: S, style strokeStyle: StrokeStyle) -> UnevenRoundedRectangle { self }
    public var body: Never { fatalError("模型") }
}

public struct AsyncImage: View {
    public init<C: View>(url: URL?, transaction: Transaction = Transaction(),
                         @ViewBuilder content: @escaping (AsyncImagePhase) -> C) {}
    public var body: Never { fatalError("模型") }
}
public enum AsyncImagePhase {
    case empty
    case success(Image)
    case failure(Error)
}

// MARK: - App

@MainActor
public protocol App {
    associatedtype Body: Scene
    @SceneBuilder var body: Self.Body { get }
    init()
}
extension App {
    public static func main() {}
}
public protocol Scene {}
@resultBuilder
public struct SceneBuilder {
    public static func buildBlock<S: Scene>(_ s: S) -> S { s }
}
public struct WindowGroup: Scene {
    public init<C: View>(@ViewBuilder content: () -> C) {}
}

// MARK: - Layout

public protocol Layout {
    associatedtype Cache = Void
    typealias Subviews = LayoutSubviews
    func sizeThatFits(proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout Cache) -> CGSize
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout Cache)
}
extension Layout {
    @MainActor public func callAsFunction<C>(@ViewBuilder _ content: () -> C) -> AnyView { AnyView() }
}
public struct ProposedViewSize {
    public var width: Double?
    public var height: Double?
    public init() {}
    public init(_ size: CGSize) {}
    public init(width: Double?, height: Double?) { self.width = width; self.height = height }
    public static let unspecified = ProposedViewSize()
}
public struct LayoutSubviews: RandomAccessCollection {
    public var startIndex: Int { 0 }
    public var endIndex: Int { 0 }
    public subscript(position: Int) -> LayoutSubview { LayoutSubview() }
}
public struct LayoutSubview {
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { CGSize(width: 0, height: 0) }
    public func place(at: CGPoint, proposal: ProposedViewSize) {}
}

/// 四角。`contentShape` に渡して「押せる範囲」を決めるのに使う。
public struct Rectangle: View, Shape {
    public init() {}
    public func fill<S: ShapeStyle>(_ style: S) -> Rectangle { self }
    public func strokeBorder<S: ShapeStyle>(_ style: S, lineWidth: Double) -> Rectangle { self }
    /// 内側へ縮める（負の値で外へ広げる・押せる範囲を見た目より広げるのに使う。本物は `InsettableShape`）
    public func inset(by amount: CGFloat) -> Rectangle { self }
    public var body: Never { fatalError() }
}

/// 置き場所の大きさを測る入れ物（写真の上に文字を置くのに要る）。
public struct GeometryProxy {
    public var size: CGSize { CGSize(width: 0, height: 0) }
    /// 本物と同じ（安全域の幅）
    public var safeAreaInsets: EdgeInsets { EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0) }
    /// 名前の付いた座標での枠（本物と同じ・`.scrollView` は iOS 17）
    public func frame(in space: NamedCoordinateSpace) -> CGRect { .zero }
    /// 名前の付いた座標の枠（`.scrollView` なら見えている枠）を、この入れ物の座標で（本物と同じ・iOS 17）
    public func bounds(of space: NamedCoordinateSpace) -> CGRect? { nil }
}

public struct GeometryReader<Content: View>: View {
    public init(@ViewBuilder content: @escaping (GeometryProxy) -> Content) {}
    public var body: Never { fatalError("模型") }
}

/// 指でつまんで動かす。
public struct DragGesture: Gesture {
    public struct Value {
        public var translation: CGSize { CGSize(width: 0, height: 0) }
        public var location: CGPoint { CGPoint(x: 0, y: 0) }
        /// 指が触れた位置（本物と同じ）
        public var startLocation: CGPoint { CGPoint(x: 0, y: 0) }
        /// 勢いを足した行き着く先（本物と同じ）
        public var predictedEndTranslation: CGSize { CGSize(width: 0, height: 0) }
        /// 指の速さ（pt/秒・iOS 17・本物と同じ）
        public var velocity: CGSize { CGSize(width: 0, height: 0) }
    }
    public init(minimumDistance: Double = 10) {}
    /// 指の位置を名前を付けた座標で読む（iOS 17）
    public init(minimumDistance: Double = 10, coordinateSpace: NamedCoordinateSpace) {}
    public func onChanged(_ action: @escaping (Value) -> Void) -> DragGesture { self }
    public func onEnded(_ action: @escaping (Value) -> Void) -> DragGesture { self }
    /// 指で動かしている間の値を `@GestureState` に書く（本物と同じ）
    public func updating<S>(_ state: GestureState<S>,
                            body: @escaping (Value, inout S, inout Transaction) -> Void) -> DragGesture { self }
}

/// 端末の色選び（ストーリーの文字の「好きな色」）
public struct ColorPicker: View {
    public init(_ title: String, selection: Binding<Color>, supportsOpacity: Bool = true) {}
    public var body: Never { fatalError("模型") }
}

/// つまみ（文字の大きさを決めるのに使う）。
public struct Slider: View {
    public init(value: Binding<Double>, in range: ClosedRange<Double>) {}
    /// 指を離したことを知る版（写真の編集: 離したら履歴に1手）
    public init(value: Binding<Double>, in range: ClosedRange<Double>,
                onEditingChanged: @escaping (Bool) -> Void) {}
    public init(value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
                onEditingChanged: @escaping (Bool) -> Void = { _ in }) {}
    public var body: Never { fatalError("模型") }
}

/// 描画ごとに中身を描き直す入れ物（ストーリーの進行バー）。模型は日付を返すだけ。
public struct TimelineViewDefaultContext {
    public var date: Date { Date() }
}

public protocol TimelineSchedule {}

public struct AnimationTimelineSchedule: TimelineSchedule {
    public init(minimumInterval: Double? = nil, paused: Bool = false) {}
}

extension TimelineSchedule where Self == AnimationTimelineSchedule {
    public static var animation: AnimationTimelineSchedule { AnimationTimelineSchedule() }
    public static func animation(minimumInterval: Double? = nil, paused: Bool = false) -> AnimationTimelineSchedule {
        AnimationTimelineSchedule(minimumInterval: minimumInterval, paused: paused)
    }
}

public struct EveryMinuteTimelineSchedule: TimelineSchedule {
    public init() {}
}

extension TimelineSchedule where Self == EveryMinuteTimelineSchedule {
    public static var everyMinute: EveryMinuteTimelineSchedule { EveryMinuteTimelineSchedule() }
}

public struct TimelineView<Schedule: TimelineSchedule, Content: View>: View {
    public init(_ schedule: Schedule, @ViewBuilder content: @escaping (TimelineViewDefaultContext) -> Content) {}
    public var body: Never { fatalError("模型") }
}
