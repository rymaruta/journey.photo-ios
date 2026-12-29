// 修飾子（模型）。
//
// **戻り値は `ModifiedContent<Self, …>`** で、本物と同じく**型が変わる**。
// `Self` を返す作りにしていた頃は、`some View` の同一性——「枝ごとに違う
// 修飾を付けると型が食い違う」という SwiftUI 特有の制約——を見逃していた。
// いまは ViewBuilder を通らない場所（計算プロパティの if/else など）で
// 食い違えば落ちる。
//
// なお修飾子の**順序**と実行時の挙動は、これでも見ていない。
import Foundation

/// `accessibilityElement(children:)` の指定（本物と同じ名前）
public struct AccessibilityChildBehavior {
    public static let ignore = AccessibilityChildBehavior()
    public static let combine = AccessibilityChildBehavior()
    public static let contain = AccessibilityChildBehavior()
}

public struct ToolbarItemPlacement {
    public static let topBarTrailing = ToolbarItemPlacement()
    public static let topBarLeading = ToolbarItemPlacement()
    public static let cancellationAction = ToolbarItemPlacement()
    public static let confirmationAction = ToolbarItemPlacement()
    /// 見出しの中央。自前のロゴを置くのに要る（本物にある）
    public static let principal = ToolbarItemPlacement()
}
/// **ツールバーの中身は `View` ではなく `ToolbarContent`。** 本物と同じ形に
/// しておかないと、置けないものを置いても模型では通ってしまう。
/// 本物と同じく**自分で組み立てる型**も作れる（`var body: some ToolbarContent`）。
/// 見出しを全画面で共有するのに要る（`AppHeaderItems`）
// 本物も `View` と同じく主アクタに縛られている（付けないと、
// 中で SwiftUI の部品を組む型が「nonisolated の要求を満たせない」と怒られる）
@MainActor
public protocol ToolbarContent {
    associatedtype Body: ToolbarContent
    // **`@ToolbarContentBuilder` を要求に付けない**（`View` の模型と同じ）。
    // 付けると `body: Never { fatalError(...) }` の中身まで組み立てに回され、
    // `Never` が `View` でもあるために曖昧になる。組み立てが要る側は
    // 自分で `@ToolbarContentBuilder` と書く
    var body: Body { get }
}
/// 置くだけの部品（`ToolbarItem` など）は本物と同じく `Never`
/// （`body` は `View` の側で既に生えている——本物も1つで両方を満たす）
extension Never: ToolbarContent {}

// 中身（`ToolbarContent`）が主アクタなので、組み立てる側も揃える
@MainActor
@resultBuilder
public struct ToolbarContentBuilder {
    public static func buildBlock() -> EmptyToolbarContent { EmptyToolbarContent() }
    public static func buildBlock<C: ToolbarContent>(_ c: C) -> C { c }
    public static func buildBlock<C1: ToolbarContent, C2: ToolbarContent>(_ c1: C1, _ c2: C2) -> EmptyToolbarContent { EmptyToolbarContent() }
    public static func buildBlock<C1: ToolbarContent, C2: ToolbarContent, C3: ToolbarContent>(_ c1: C1, _ c2: C2, _ c3: C3) -> EmptyToolbarContent { EmptyToolbarContent() }
    // 本物は10個まで受ける。見出し（ロゴ・探す・お知らせ・メニュー）で4つ要る
    public static func buildBlock<C1: ToolbarContent, C2: ToolbarContent, C3: ToolbarContent, C4: ToolbarContent>(_ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4) -> EmptyToolbarContent { EmptyToolbarContent() }
    public static func buildBlock<C1: ToolbarContent, C2: ToolbarContent, C3: ToolbarContent, C4: ToolbarContent, C5: ToolbarContent>(_ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5) -> EmptyToolbarContent { EmptyToolbarContent() }
    public static func buildIf<C: ToolbarContent>(_ c: C?) -> C? { c }
    public static func buildOptional<C: ToolbarContent>(_ c: C?) -> C? { c }
    public static func buildEither<T: ToolbarContent>(first: T) -> EmptyToolbarContent { EmptyToolbarContent() }
    public static func buildEither<F: ToolbarContent>(second: F) -> EmptyToolbarContent { EmptyToolbarContent() }
    public static func buildExpression<C: ToolbarContent>(_ c: C) -> C { c }
    /// 素の View を1つだけ置く書き方も本物は受ける
    public static func buildExpression<V: View>(_ v: V) -> EmptyToolbarContent { EmptyToolbarContent() }
}

public struct EmptyToolbarContent: ToolbarContent {
    public init() {}
    public var body: Never { fatalError("模型") }
}
extension Optional: ToolbarContent where Wrapped: ToolbarContent {
    public var body: Never { fatalError("模型") }
}

public struct ToolbarItem: ToolbarContent {
    public init<C: View>(placement: ToolbarItemPlacement = .topBarTrailing, @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError("模型") }
}

public enum NavigationBarItem { public enum TitleDisplayMode { case inline, large, automatic } }
public struct AccessibilityTraits: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let isSelected = AccessibilityTraits(rawValue: 1)
    public static let isModal = AccessibilityTraits(rawValue: 1 << 5)
    public static let isButton = AccessibilityTraits(rawValue: 2)
    public static let isHeader = AccessibilityTraits(rawValue: 1 << 3)
    public static let isLink = AccessibilityTraits(rawValue: 1 << 4)
    public static let isImage = AccessibilityTraits(rawValue: 1 << 2)
    /// 本物は iOS 15 以降（頻繁に更新される値の読み上げ）
    public static let updatesFrequently = AccessibilityTraits(rawValue: 1 << 9)
}
public struct TextInputAutocapitalization {
    public static let never = TextInputAutocapitalization()
    public static let sentences = TextInputAutocapitalization()
}
public struct UIKeyboardTypeShim {
    public static let emailAddress = UIKeyboardTypeShim()
    public static let numberPad = UIKeyboardTypeShim()
    public static let URL = UIKeyboardTypeShim()
    public static let numbersAndPunctuation = UIKeyboardTypeShim()
}
public struct UITextContentTypeShim {
    public static let emailAddress = UITextContentTypeShim()
    public static let username = UITextContentTypeShim()
    public static let password = UITextContentTypeShim()
    public static let newPassword = UITextContentTypeShim()
    public static let oneTimeCode = UITextContentTypeShim()
    public static let name = UITextContentTypeShim()
}
/// 自前の押し方の模型（本物と同じ形）。`makeBody` に押している間かが来る
/// 本物は `@MainActor`（`makeBody` の中で修飾子を呼べるのはそのため）
@MainActor public protocol ButtonStyle {
    associatedtype Body: View
    typealias Configuration = ButtonStyleConfiguration
    /// 本物の SwiftUI と同じく `@MainActor`（`JPRowButtonStyle` が
    /// `.background` を呼べずに模型のビルドが止まっていた）
    @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
}
public struct ButtonStyleConfiguration {
    public struct Label: View { public var body: Never { fatalError("模型") } }
    public let label: Label
    public let isPressed: Bool
}
/// 押し方そのものを自前にする形（本物と同じ）。押したことは `trigger()` で伝える
@MainActor public protocol PrimitiveButtonStyle {
    associatedtype Body: View
    typealias Configuration = PrimitiveButtonStyleConfiguration
    @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
}
public struct PrimitiveButtonStyleConfiguration {
    public struct Label: View { public var body: Never { fatalError("模型") } }
    public let label: Label
    public func trigger() {}
}
public struct PrimitiveButtonStyleShim {
    public static let plain = PrimitiveButtonStyleShim()
    public static let bordered = PrimitiveButtonStyleShim()
    public static let borderedProminent = PrimitiveButtonStyleShim()
    public static let borderless = PrimitiveButtonStyleShim()
}
public struct PickerStyleShim {
    public static let inline = PickerStyleShim()
    public static let segmented = PickerStyleShim()
    public static let menu = PickerStyleShim()
}
/// 日付の部品の形（本物の `.datePickerStyle(.graphical)`）
public struct DatePickerStyleShim {
    public static let graphical = DatePickerStyleShim()
    public static let compact = DatePickerStyleShim()
}
public struct TextFieldStyleShim {
    public static let plain = TextFieldStyleShim()
    public static let roundedBorder = TextFieldStyleShim()
}
public struct ScrollDismissesKeyboardModeShim {
    public static let automatic = ScrollDismissesKeyboardModeShim()
    public static let immediately = ScrollDismissesKeyboardModeShim()
    public static let interactively = ScrollDismissesKeyboardModeShim()
    public static let never = ScrollDismissesKeyboardModeShim()
}
public struct ListStyleShim {
    public static let plain = ListStyleShim()
    public static let insetGrouped = ListStyleShim()
    public static let grouped = ListStyleShim()
}
/// シートの高さの段（本物と同じ形）
public struct PresentationDetent: Hashable {
    public static let medium = PresentationDetent()
    public static let large = PresentationDetent()
    public static func height(_ h: CGFloat) -> PresentationDetent { PresentationDetent() }
    public static func fraction(_ f: CGFloat) -> PresentationDetent { PresentationDetent() }
}
/// 下の高さのシートの後ろ（地図など）を触らせるか（本物と同じ形・iOS 16.4〜）
public struct PresentationBackgroundInteraction {
    public static let automatic = PresentationBackgroundInteraction()
    public static let disabled = PresentationBackgroundInteraction()
    public static let enabled = PresentationBackgroundInteraction()
    public static func enabled(upThrough detent: PresentationDetent) -> PresentationBackgroundInteraction { PresentationBackgroundInteraction() }
}
public struct VisibilityShim {
    public static let automatic = VisibilityShim()
    public static let visible = VisibilityShim()
    public static let hidden = VisibilityShim()
}

public struct ColorSchemeShim {
    public static let light = ColorSchemeShim()
    public static let dark = ColorSchemeShim()
}

public struct ToolbarPlacementShim {
    public static let navigationBar = ToolbarPlacementShim()
    public static let tabBar = ToolbarPlacementShim()
}

/// 読み上げの「増やす・減らす」の向き（本物の `AccessibilityAdjustmentDirection`）
public enum AccessibilityAdjustmentDirection { case increment, decrement }

/// 色の混ぜ方（本物の `BlendMode` の使うものだけ）
public enum BlendMode { case normal, multiply, screen, plusLighter }

public struct AnyTransitionShim {
    public static let scale = AnyTransitionShim()
    public static let opacity = AnyTransitionShim()
    public static func move(edge: Edge) -> AnyTransitionShim { AnyTransitionShim() }
    /// 本物の `AnyTransition.scale(scale:anchor:)`・`offset(x:y:)`（2026-10-18 旅のトランクの中身を持ち上げる）
    public static func scale(scale: Double, anchor: UnitPoint = .center) -> AnyTransitionShim { AnyTransitionShim() }
    public static func offset(x: Double = 0, y: Double = 0) -> AnyTransitionShim { AnyTransitionShim() }
    public func combined(with other: AnyTransitionShim) -> AnyTransitionShim { self }
    /// 本物の `AnyTransition.modifier(active:identity:)`・`asymmetric(insertion:removal:)`・`animation(_:)`
    /// （2026-12-22「旅のいま」の札がめくれるように替わる）
    @MainActor public static func modifier<E: ViewModifier>(active: E, identity: E) -> AnyTransitionShim { AnyTransitionShim() }
    public static func asymmetric(insertion: AnyTransitionShim, removal: AnyTransitionShim) -> AnyTransitionShim { AnyTransitionShim() }
    /// 出し入れに動きを付けない（本物の `AnyTransition.identity`）
    public static var identity: AnyTransitionShim { AnyTransitionShim() }
    public func animation(_ animation: Animation?) -> AnyTransitionShim { self }
}
public typealias AnyTransition = AnyTransitionShim

public struct ControlSizeShim {
    public static let large = ControlSizeShim()
    public static let regular = ControlSizeShim()
    public static let small = ControlSizeShim()
    public static let mini = ControlSizeShim()
}
public struct SearchFieldPlacementShim {
    public static let automatic = SearchFieldPlacementShim()
}
public struct SubmitTriggerShim {
    public static let search = SubmitTriggerShim()
}

/// 修飾を1枚かぶせた View。本物と同じく**かぶせるたびに型が変わる**。
public struct ModifiedContent<Content, Modifier>: View {
    nonisolated public init() {}
    public var body: Never { fatalError("模型") }
}

/// 修飾子の種類。型を分けるためだけの印。
public enum Mod {
    public enum Layout {}
    public enum Style {}
    public enum Input {}
    public enum Navigation {}
    public enum Lifecycle {}
    public enum Accessibility {}
}

extension View {
    // 並びと大きさ
    public func frame(width: Double? = nil, height: Double? = nil, alignment: Alignment = .center) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// ちょうどよい幅も決める形（本物は1つの `frame` にまとまっている。ここでは `idealWidth` を必須にして、下の形と紛れないようにする）
    public func frame(minWidth: Double?, idealWidth: Double, maxWidth: Double?) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func frame(minWidth: Double? = nil, maxWidth: Double? = nil, minHeight: Double? = nil,
                      maxHeight: Double? = nil, alignment: Alignment = .center) -> Self { self }
    /// 決まった提案が無いときの大きさ（本物は `frame(minWidth:idealWidth:maxWidth:minHeight:idealHeight:maxHeight:alignment:)`・時間帯の写真の札）
    public func frame(idealWidth: Double? = nil, idealHeight: Double? = nil, alignment: Alignment = .center) -> Self { self }
    public func padding(_ length: Double? = nil) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func padding(_ insets: EdgeInsets) -> some View { self }
    public func padding(_ edges: Edge.Set, _ length: Double? = nil) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 安全な領域の分だけ内側へ（本物は iOS 17〜・①現像と②「1年前」の上の丸・2026-11-12）
    public func safeAreaPadding(_ edges: Edge.Set, _ length: Double? = nil) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func aspectRatio(_ ratio: Double? = nil, contentMode: ContentMode) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func offset(x: Double = 0, y: Double = 0) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func position(x: Double, y: Double) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func clipped() -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 場所は取るが描かない（本物と同じ）
    public func hidden() -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 重なりの順（本物と同じ）
    public func zIndex(_ value: Double) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func clipShape<S: Shape>(_ shape: S) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func ignoresSafeArea() -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 揃えの位置を自分で決める（本物と同じ）
    public func alignmentGuide(_ g: VerticalAlignment, computeValue: @escaping (ViewDimensions) -> CGFloat) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func alignmentGuide(_ g: HorizontalAlignment, computeValue: @escaping (ViewDimensions) -> CGFloat) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 端を選んで安全領域を無視する（本物は `regions:` も取る）
    public func ignoresSafeArea(edges: Edge.Set) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 領域（キーボード・容れ物）と端を選んで無視する（本物と同じ形）
    public func ignoresSafeArea(_ regions: SafeAreaRegions, edges: Edge.Set = .all) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 画面の端に貼り付く帯（iOS 15+）。本物はスクロールの底の余白も足す。
    /// 模型は素通し——キーボードで持ち上がるかは Mac で見る
    public func safeAreaInset<V: View>(edge: VerticalEdge, alignment: HorizontalAlignment = .center,
                                       spacing: CGFloat? = nil,
                                       @ViewBuilder content: () -> V) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 見た目の薄さ。**押せなくはならない**（本物と同じ。押せなくするのは `disabled`）
    public func opacity(_ value: Double) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 折り返しを縦に伸ばす（本物と同じ）。長い説明文が1行に潰れないように
    public func fixedSize(horizontal: Bool, vertical: Bool) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func fixedSize() -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 包んでいる入れ物（横に流す欄など）の大きさから幅を決める（iOS 17）
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center,
                                       _ length: @escaping (CGFloat, Axis) -> CGFloat) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 流す欄で「1枚ずつ止まる」並びの印（iOS 17）
    public func scrollTargetLayout(isEnabled: Bool = true) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func scrollTargetBehavior(_ behavior: some ScrollTargetBehavior) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 流す欄の位置を、並びの id で読み書きする（iOS 17）。模型は素通し——送った先は Mac で見る
    public func scrollPosition<ID: Hashable>(id: Binding<ID?>, anchor: UnitPoint? = nil) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func defaultScrollAnchor(_ anchor: UnitPoint?) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 流す欄の中身の余白（端で止まる位置もこの内側になる・iOS 17）
    public func contentMargins(_ edges: Edge.Set = .all, _ length: CGFloat?,
                               for placement: ContentMarginPlacement = .automatic) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func scaledToFit() -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func scaledToFill() -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func lineLimit(_ n: Int) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func truncationMode(_ mode: Text.TruncationMode) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// **nil は「制限しない」**（本物と同じ）。折りたたみの展開で使う
    public func lineLimit(_ n: Int?) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func lineLimit(_ range: ClosedRange<Int>) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func lineLimit(_ range: PartialRangeFrom<Int>) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func multilineTextAlignment(_ a: TextAlignment) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 長く押して文をコピーできる（`.textSelection(.enabled)`）
    public func textSelection(_ s: TextSelectability) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func lineSpacing(_ v: Double) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func minimumScaleFactor(_ v: Double) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func layoutPriority(_ value: Double) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func tracking(_ v: Double) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func dynamicTypeSize(_ range: PartialRangeThrough<DynamicTypeSize>) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func dynamicTypeSize(_ size: DynamicTypeSize) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func textCase(_ c: Text.Case?) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func underline(_ on: Bool = true, color: Color? = nil) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 打ち消し線（本物と同じ形・旅行プランの外した場所）
    public func strikethrough(_ on: Bool = true, color: Color? = nil) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }

    // 見た目
    public func font(_ f: Font?) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func foregroundStyle<S: ShapeStyle>(_ s: S) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 記号の色を2つに塗り分ける版（本物にもある。`xmark.circle.fill` の
    /// ×と丸を別の色にするのに使う）
    public func foregroundStyle<S1: ShapeStyle, S2: ShapeStyle>(_ primary: S1, _ secondary: S2)
        -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func background<S: ShapeStyle>(_ s: S) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 安全域まで伸ばす辺を言う版（本物は既定が `.all`）
    public func background<S: ShapeStyle>(_ s: S, ignoresSafeAreaEdges edges: Edge.Set) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func background<S: ShapeStyle, T: Shape>(_ s: S, in shape: T) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 後ろに View を敷く版（本物にもある）。`alignment` で寄せる
    public func background<V: View>(alignment: Alignment = .center,
                                    @ViewBuilder _ content: () -> V) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 後ろに形を敷く版（本物は `background(_ content: some View, alignment:)`。
    /// `Color` は `ShapeStyle` 版と曖昧になるので、形（`Shape`）だけに絞る）
    public func background<T: Shape & View>(_ shape: T, alignment: Alignment = .center) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func tint(_ c: Color?) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func listRowBackground<V: View>(_ view: V) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 行の余白（本物と同じ）。`ProfileEditView` のカバーを端まで広げるのに使う
    public func listRowInsets(_ insets: EdgeInsets?) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 一覧の形（本物と同じ）
    public func listStyle(_ style: ListStyleShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 行の区切り線を出すか（本物と同じ。`.listRowBackground(.clear)` では線は消えない）
    public func listRowSeparator(_ visibility: VisibilityShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 行の区切り線の色（本物は `edges:` も取る）
    public func listRowSeparatorTint(_ color: Color?) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 節の上下の区切り線を出すか（本物と同じ）
    public func listSectionSeparator(_ visibility: VisibilityShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func mask<V: View>(@ViewBuilder _ content: () -> V) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func shadow(radius: Double) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func shadow(color: Color, radius: Double, x: Double = 0, y: Double = 0) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// ぼかし（本物の `blur(radius:opaque:)`・2026-10-18 旅のトランクの中身）
    public func blur(radius: Double, opaque: Bool = false) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func transition(_ t: AnyTransitionShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func allowsHitTesting(_ v: Bool) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func rotationEffect(_ a: Angle) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 色を抜く（バッジの棚のまだ持っていないメダル・本物と同じ）
    public func grayscale(_ amount: Double) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 下の色と混ぜる（道の駅のスタンプの写真を紙に重ねる・本物と同じ）
    public func blendMode(_ mode: BlendMode) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 彩度・明るさ・色を掛ける（①現像の色を抜いたコマ・本物と同じ・2026-11-12）
    public func saturation(_ amount: Double) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func brightness(_ amount: Double) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func colorMultiply(_ color: Color) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 重ねた層を一枚の絵にまとめて描く（乗車券の券面の動かない地紋・本物と同じ）
    public func drawingGroup() -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func presentationBackground<S: ShapeStyle>(_ s: S) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// シートの上の角（本物は iOS 16.4〜）
    public func presentationCornerRadius(_ r: Double?) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func presentationDragIndicator(_ v: VisibilityShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// シートの高さ（本物と同じ）
    public func presentationDetents(_ detents: Set<PresentationDetent>) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// シートの高さと、今の高さ（本物と同じ）
    public func presentationDetents(_ detents: Set<PresentationDetent>, selection: Binding<PresentationDetent>) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func presentationBackgroundInteraction(_ i: PresentationBackgroundInteraction) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func contentShape<T: Shape>(_ shape: T) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    // 黒地に揃えるために使う（`WebTheme`）。模型なので何も描かない
    public func scrollContentBackground(_ v: VisibilityShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func preferredColorScheme(_ s: ColorSchemeShim?) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func toolbarBackground<S: ShapeStyle>(_ s: S, for bars: ToolbarPlacementShim...) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    // 本物は `toolbarBackground(_ visibility: Visibility, for: ToolbarPlacement...)`（iOS 16+）
    public func toolbarBackground(_ v: VisibilityShim, for bars: ToolbarPlacementShim...) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func toolbarColorScheme(_ s: ColorSchemeShim?, for bars: ToolbarPlacementShim...) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func toolbar(_ v: VisibilityShim, for bars: ToolbarPlacementShim...) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func overlay<V: View>(_ content: V, alignment: Alignment = .center) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func buttonStyle(_ s: PrimitiveButtonStyleShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 自前の押し方（本物と同じ）
    public func buttonStyle<S: ButtonStyle>(_ s: S) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func buttonStyle<S: PrimitiveButtonStyle>(_ s: S) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func pickerStyle(_ s: PickerStyleShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func datePickerStyle(_ s: DatePickerStyleShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func textFieldStyle(_ s: TextFieldStyleShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func controlSize(_ s: ControlSizeShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func labelsHidden() -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 下へ払って閉じるのを止める（本物と同じ）
    public func interactiveDismissDisabled(_ isDisabled: Bool = true) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// スクロールでキーボードを下げる（本物と同じ）
    /// 中身が枠に収まるときは弾ませない（iOS 16.4〜・メダルの全画面）
    public func scrollBounceBehavior(_ behavior: ScrollBounceBehavior, axes: Axis.Set = [.vertical]) -> some View { self }
    public func scrollDismissesKeyboard(_ mode: ScrollDismissesKeyboardModeShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func focused(_ condition: Binding<Bool>) -> Self { self }
    /// どの欄に居るかを値で持つ（本物と同じ・`FocusState<V?>`）
    public func focused<V: Hashable>(_ binding: Binding<V?>, equals value: V) -> Self { self }
    public func disabled(_ v: Bool) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func tag<V: Hashable>(_ v: V) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func badge(_ count: Int) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func id<V: Hashable>(_ v: V) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }

    // 入力
    public func keyboardType(_ t: UIKeyboardTypeShim) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func textContentType(_ t: UITextContentTypeShim) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func textInputAutocapitalization(_ a: TextInputAutocapitalization) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func autocorrectionDisabled(_ disabled: Bool = true) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func searchable(text: Binding<String>, placement: SearchFieldPlacementShim = .automatic,
                           prompt: String? = nil) -> Self { self }
    public func onSubmit(of t: SubmitTriggerShim = .search, _ action: @escaping () -> Void) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    /// キーボードの確定キーの文言（iOS 15+）
    public func submitLabel(_ label: SubmitLabel) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }

    // 画面遷移と入れ物
    public func navigationTitle(_ title: String) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
    public func navigationBarTitleDisplayMode(_ m: NavigationBarItem.TitleDisplayMode) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
    /// 標準の戻るを隠す（本物は iOS 13 以降）。左端から払って戻るのも止まる
    public func navigationBarBackButtonHidden(_ hidesBackButton: Bool = true) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
    public func navigationDestination<D: Hashable, V: View>(
        for data: D.Type, @ViewBuilder destination: @escaping (D) -> V) -> Self { self }
    /// 値が立ったら開く（iOS 17+）
    public func navigationDestination<D: Hashable, V: View>(
        item: Binding<D?>, @ViewBuilder destination: @escaping (D) -> V) -> Self { self }
    /// 旗が立ったら押し込む版（iOS 16+）。作った直後にその画面を開くのに使う
    public func navigationDestination<V: View>(
        isPresented: Binding<Bool>, @ViewBuilder destination: () -> V) -> Self { self }
    public func toolbar<C: ToolbarContent>(@ToolbarContentBuilder content: () -> C) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
    public func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
    public func sheet<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                               @ViewBuilder content: @escaping () -> C) -> Self { self }
    public func sheet<Item: Identifiable, C: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                   @ViewBuilder content: @escaping (Item) -> C) -> Self { self }
    public func fullScreenCover<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                         @ViewBuilder content: @escaping () -> C) -> Self { self }
    public func fullScreenCover<Item: Identifiable, C: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                             @ViewBuilder content: @escaping (Item) -> C) -> Self { self }
    public func alert<A: View, M: View>(_ title: String, isPresented: Binding<Bool>,
                                        @ViewBuilder actions: () -> A,
                                        @ViewBuilder message: () -> M) -> Self { self }
    public func alert<A: View>(_ title: String, isPresented: Binding<Bool>,
                               @ViewBuilder actions: () -> A) -> Self { self }
    /// 出した時点の値を受け取る形（本物は iOS 15 以降）
    public func alert<A: View, M: View, T>(_ title: String, isPresented: Binding<Bool>,
                                           presenting data: T?,
                                           @ViewBuilder actions: (T) -> A,
                                           @ViewBuilder message: (T) -> M) -> Self { self }
    /// 下から出る選択肢（本物は iOS 15 以降）。`Menu` と違い `isPresented` を
    /// 持つので、開いている間に自動送りを止められる
    /// 出した時点の値を受け取る形（本物は iOS 15 以降）
    public func alert<A: View, T>(_ title: String, isPresented: Binding<Bool>, presenting data: T?,
                                  @ViewBuilder actions: (T) -> A) -> Self { self }
    public func confirmationDialog<A: View, M: View, T>(_ title: String, isPresented: Binding<Bool>,
                                                        titleVisibility: VisibilityShim = .automatic,
                                                        presenting data: T?,
                                                        @ViewBuilder actions: (T) -> A,
                                                        @ViewBuilder message: (T) -> M) -> Self { self }
    public func confirmationDialog<A: View>(_ title: String, isPresented: Binding<Bool>,
                                            titleVisibility: VisibilityShim = .automatic,
                                            @ViewBuilder actions: () -> A) -> Self { self }

    /// 本物にある `message:` 付きの形（iOS 15 以降）。確認の前に
    /// 「何が起きるか」を1行添える画面で使う
    public func confirmationDialog<A: View, M: View>(_ title: String, isPresented: Binding<Bool>,
                                                     titleVisibility: VisibilityShim = .automatic,
                                                     @ViewBuilder actions: () -> A,
                                                     @ViewBuilder message: () -> M) -> Self { self }

    // 仕掛け
    public func task(priority: TaskPriority = .userInitiated, _ action: @escaping () async -> Void) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    public func task<T: Equatable>(id value: T, priority: TaskPriority = .userInitiated,
                                   _ action: @escaping () async -> Void) -> Self { self }
    public func refreshable(action: @escaping () async -> Void) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    public func onAppear(perform action: (() -> Void)? = nil) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    public func onDisappear(perform action: (() -> Void)? = nil) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    /// 外から開かれた URL（本物は iOS 14〜。Google でログインの戻り・札 #715）
    public func onOpenURL(perform action: @escaping (URL) -> Void) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    /// ユニバーサルリンクで開かれたとき（本物は iOS 14〜。サイトのリンクからアプリへ・札 #545）
    public func onContinueUserActivity(_ activityType: String, perform action: @escaping (NSUserActivity) -> Void) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    public func onChange<V: Equatable>(of value: V, _ action: @escaping (V, V) -> Void) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    /// 最初の値でも一度呼ぶ形（本物は iOS 17〜 `onChange(of:initial:_:)`）
    public func onChange<V: Equatable>(of value: V, initial: Bool, _ action: @escaping (V, V) -> Void) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    public func environmentObject<T: ObservableObject>(_ object: T) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }
    /// 環境の値を下へ渡す（本物と同じ形）
    public func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> ModifiedContent<Self, Mod.Lifecycle> { ModifiedContent() }

    // 読み上げ
    public func accessibilityLabel(_ label: String) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 中身の読み上げをまとめる（本物と同じ）。ロゴのように
    /// 「記号＋2語」で1つの名前になるものに要る
    public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 読み上げと UI テストに、別の部品の形で見せる（本物は iOS 15 以降）
    public func accessibilityRepresentation<V: View>(@ViewBuilder representation: () -> V) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 起動スモーク（`UITests/`）から画面の部品を名札で指すためのもの。
    /// **模型にも置く**——置かないと Linux 側のビルドだけが落ちる
    public func accessibilityIdentifier(_ id: String) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    public func accessibilityAddTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    public func accessibilityHidden(_ hidden: Bool) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 長押しで字を大きく見せる系統の仕組み（Large Content Viewer・本物と同じ・2026-11-14）。
    /// 文字の大きさに上限を置いた写真の上の字・大きくできない帯に付ける
    public func accessibilityShowsLargeContentViewer() -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 読み上げの補足（本物と同じ）。`DailyThemeCard` が使う——**模型に無いと
    /// Linux 側のビルドだけが落ちる**（75f98e2 で main がそうなっていた）
    public func accessibilityHint(_ hint: String) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    public func accessibilityValue(_ value: String) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 読み上げの順（大きいほど先・本物と同じ。行った県マップの県を北から読む）
    public func accessibilitySortPriority(_ sortPriority: Double) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }

    // 一覧の操作
    public func contextMenu<C: View>(@ViewBuilder menuItems: () -> C) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
    /// 長押しで浮く絵つきの形（本物は iOS 16 以降・下書きの一覧）
    public func contextMenu<M: View, P: View>(@ViewBuilder menuItems: () -> M,
                                              @ViewBuilder preview: () -> P) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
    public func accessibilityAction(named name: String, _ handler: @escaping () -> Void) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 読み上げの操作をまとめて付ける（本物は iOS 16 以降・中身は `Button` の並び・旅行プランの持ち手）
    public func accessibilityActions<C: View>(@ViewBuilder _ content: () -> C) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 本物の `accessibilityAdjustableAction`（読み上げの「増やす・減らす」）
    public func accessibilityAdjustableAction(_ handler: @escaping (AccessibilityAdjustmentDirection) -> Void) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    /// 名前を付けた座標を置く（iOS 17。指の位置をこの枠の座標で読む）
    public func coordinateSpace(_ space: NamedCoordinateSpace) -> Self { self }
    /// 大きさ・位置の変化を値で受ける（本物と同じ・iOS 16 から使える）
    public func onGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
                                               action: @escaping (T) -> Void) -> Self { self }
    /// 字の入れ替わり方（iOS 16。数がくるっと回る `numericText`・2026-12-19 留守の札と県の列）
    public func contentTransition(_ transition: ContentTransition) -> Self { self }
    /// 値が変わったら端末を震わせる（iOS 17）
    public func sensoryFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> Self { self }
    /// 鳴らすかを古い値・新しい値で決める（本物と同じ・iOS 17）
    public func sensoryFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T,
                                              condition: @escaping (T, T) -> Bool) -> Self { self }
    /// 読み上げでの既定の操作（ダブルタップ）。本物と同じ形
    public func accessibilityAction(_ actionKind: AccessibilityActionKind = .default,
                                    _ handler: @escaping () -> Void) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    public func swipeActions<C: View>(edge: HorizontalEdge = .trailing, allowsFullSwipe: Bool = true, @ViewBuilder content: () -> C) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
}

// MARK: - 指の操作（模型）

public protocol Gesture {}

/// 2本指で回す（文字と札の回し）
public struct RotationGesture: Gesture {
    public init() {}
    public func onChanged(_ action: @escaping (Angle) -> Void) -> RotationGesture { self }
    public func onEnded(_ action: @escaping (Angle) -> Void) -> RotationGesture { self }
    /// 指で動かしている間の値を `@GestureState` に書く（本物と同じ）
    public func updating<S>(_ state: GestureState<S>,
                            body: @escaping (Angle, inout S, inout Transaction) -> Void) -> RotationGesture { self }
}

public struct MagnificationGesture: Gesture {
    public init(minimumScaleDelta: Double = 0.01) {}
    public func onChanged(_ action: @escaping (Double) -> Void) -> MagnificationGesture { self }
    public func onEnded(_ action: @escaping (Double) -> Void) -> MagnificationGesture { self }
    /// 指で動かしている間の値を `@GestureState` に書く（本物と同じ）
    public func updating<S>(_ state: GestureState<S>,
                            body: @escaping (Double, inout S, inout Transaction) -> Void) -> MagnificationGesture { self }
}

/// 2本指でつまむ（iOS 17）。**始めた位置（2本の指の真ん中）が読める**——指の下の札に効かせる
public struct MagnifyGesture: Gesture {
    public struct Value {
        public var magnification: CGFloat { 1 }
        public var startLocation: CGPoint { CGPoint(x: 0, y: 0) }
    }
    public init(minimumScaleDelta: CGFloat = 0.01) {}
    public func onChanged(_ action: @escaping (Value) -> Void) -> MagnifyGesture { self }
    public func onEnded(_ action: @escaping (Value) -> Void) -> MagnifyGesture { self }
    public func updating<S>(_ state: GestureState<S>,
                            body: @escaping (Value, inout S, inout Transaction) -> Void) -> MagnifyGesture { self }
}

/// 2本指で回す（iOS 17）。始めた位置が読める
public struct RotateGesture: Gesture {
    public struct Value {
        public var rotation: Angle { Angle.radians(0) }
        public var startLocation: CGPoint { CGPoint(x: 0, y: 0) }
    }
    public init(minimumAngleDelta: Angle = .degrees(1)) {}
    public func onChanged(_ action: @escaping (Value) -> Void) -> RotateGesture { self }
    public func onEnded(_ action: @escaping (Value) -> Void) -> RotateGesture { self }
    public func updating<S>(_ state: GestureState<S>,
                            body: @escaping (Value, inout S, inout Transaction) -> Void) -> RotateGesture { self }
}

/// 名前を付けた座標（iOS 17 の `.named(_:)`）
public struct NamedCoordinateSpace {
    public static func named(_ name: String) -> NamedCoordinateSpace { NamedCoordinateSpace() }
    /// いちばん近い ScrollView の座標（本物と同じ・iOS 17）
    public static var scrollView: NamedCoordinateSpace { NamedCoordinateSpace() }
    /// その向きでいちばん近い ScrollView の座標（本物と同じ・iOS 17。縦と横の入れ子で使い分ける）
    public static func scrollView(axis: Axis) -> NamedCoordinateSpace { NamedCoordinateSpace() }
    /// その部品自身の座標（本物と同じ）
    public static var local: NamedCoordinateSpace { NamedCoordinateSpace() }
    /// 画面の座標（本物と同じ・iOS 17。手に取って運ぶ・2026-11-12）
    public static var global: NamedCoordinateSpace { NamedCoordinateSpace() }
}

/// 字の入れ替わり方（本物と同じ形・iOS 16）
public struct ContentTransition {
    public static let identity = ContentTransition()
    public static let opacity = ContentTransition()
    public static func numericText(countsDown: Bool = false) -> ContentTransition { ContentTransition() }
    public static func numericText(value: Double) -> ContentTransition { ContentTransition() }
}

/// 端末の振動（iOS 17 の `sensoryFeedback`）
public struct SensoryFeedback {
    public enum Weight { case light, medium, heavy }
    public static func impact(weight: Weight = .medium, intensity: Double = 1) -> SensoryFeedback { SensoryFeedback() }
    /// 柔らかさで決める振動（本物と同じ・iOS 17。本を開き切ってはずむ瞬間）
    public enum Flexibility { case rigid, solid, soft }
    public static func impact(flexibility: Flexibility, intensity: Double = 1) -> SensoryFeedback { SensoryFeedback() }
    public static let selection = SensoryFeedback()
    public static let success = SensoryFeedback()
    public static let warning = SensoryFeedback()
    public static let error = SensoryFeedback()
}

public struct TapGesture: Gesture {
    public init(count: Int = 1) {}
    /// 本物に在る（押し終えたときの処理）
    public func onEnded(_ action: @escaping () -> Void) -> TapGesture { self }
}

/// 押した位置が読める押し（本物と同じ形・iOS 16）。地図の空いている所を押して札を閉じる（2026-11-16 A7）
public struct SpatialTapGesture: Gesture {
    public struct Value {
        public var location: CGPoint { CGPoint(x: 0, y: 0) }
    }
    public init(count: Int = 1, coordinateSpace: NamedCoordinateSpace = .local) {}
    public func onEnded(_ action: @escaping (Value) -> Void) -> SpatialTapGesture { self }
}

/// 長押し（本物と同じ形）。`sequenced(before:)` で「長押ししてから引く」にする（再生器・2026-10-28）
public struct LongPressGesture: Gesture {
    public init(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10) {}
    public func onEnded(_ action: @escaping (Bool) -> Void) -> LongPressGesture { self }
    public func sequenced(before other: DragGesture) -> SequenceGesture<LongPressGesture, DragGesture> {
        SequenceGesture()
    }
}

/// 2つの操作を続けて行う（本物と同じ形）。模型は「長押し → 引く」だけを持つ
public struct SequenceGesture<First: Gesture, Second: Gesture>: Gesture {}

extension SequenceGesture where First == LongPressGesture, Second == DragGesture {
    /// 本物と同じ: 1つ目の途中は `.first`、1つ目が済んだら `.second`（2つ目はまだ始まっていなければ nil）
    public enum Value {
        case first(Bool)
        case second(Bool, DragGesture.Value?)
    }
    public func onChanged(_ action: @escaping (Value) -> Void) -> Self { self }
    public func onEnded(_ action: @escaping (Value) -> Void) -> Self { self }
    public func updating<S>(_ state: GestureState<S>,
                            body: @escaping (Value, inout S, inout Transaction) -> Void) -> Self { self }
}

public struct TabViewStyleShim {
    public static let page = TabViewStyleShim()
    public static let automatic = TabViewStyleShim()
}

public struct IndexDisplayModeShim {
    public static let never = IndexDisplayModeShim()
    public static let always = IndexDisplayModeShim()
}

extension TabViewStyleShim {
    public static func page(indexDisplayMode: IndexDisplayModeShim) -> TabViewStyleShim { .page }
}

extension View {
    public func gesture<G: Gesture>(_ gesture: G) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    /// 本物の SwiftUI に在るので、模型にも置く。**無いと、実機で通る書き方が
    /// 手元だけで落ちる**（ストーリーのスワイプで実際にそうなった）
    public func simultaneousGesture<G: Gesture>(_ gesture: G) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func highPriorityGesture<G: Gesture>(_ gesture: G) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    /// どこで受けるか（本物と同じ）。`.none` なら受けない＝下の送り（TabView）に渡る
    public func highPriorityGesture<G: Gesture>(_ gesture: G, including mask: GestureMask) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    /// スクロール（ページ式の TabView の送りも）を止める（本物と同じ・iOS 16+）
    public func scrollDisabled(_ disabled: Bool) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func simultaneousGesture<G: Gesture>(_ gesture: G, including mask: GestureMask) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    /// 同じ id の部品を、選び替えたとき形ごと移す（本物と同じ・プロフィールの札の下線）
    public func matchedGeometryEffect<ID: Hashable>(id: ID, in namespace: Namespace.ID,
                                                    isSource: Bool = true) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 積む画面の移り変わりの元（本物と同じ・iOS 18。旅の記録の背表紙から一冊を広げる）
    public func matchedTransitionSource<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 元の形を決める版（本物と同じ・iOS 18。写真の格子のマスの角で縮む `PhotoZoomLink`）
    public func matchedTransitionSource<ID: Hashable, C: MatchedTransitionSourceConfiguration>(
        id: ID, in namespace: Namespace.ID,
        configuration: (EmptyMatchedTransitionSourceConfiguration) -> C) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// 積む画面の移り変わり（本物と同じ・iOS 18）
    public func navigationTransition<T: NavigationTransition>(_ style: T) -> ModifiedContent<Self, Mod.Navigation> { ModifiedContent() }
    public func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    /// 押した点を受け取る（本物と同じ・iOS 17。座標の既定は `.local`）
    public func onTapGesture(count: Int = 1, coordinateSpace: NamedCoordinateSpace = .local,
                             perform action: @escaping (CGPoint) -> Void) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    /// 長押し。`onPressingChanged` は指の着地で true・離れで false を返す
    /// （本物の SwiftUI と同じ形。押している間だけ止める、に使う）
    public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10,
                                   perform action: @escaping () -> Void,
                                   onPressingChanged: ((Bool) -> Void)? = nil) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func scaleEffect(_ scale: Double) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func scaleEffect(x: Double = 1, y: Double = 1, anchor: UnitPoint = .center) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func scaleEffect(_ scale: Double, anchor: UnitPoint) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    /// この部品の更新にかかる動きを書き換える（本物と同じ）
    public func transaction(_ transform: @escaping (inout Transaction) -> Void) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 奥行きのある回り（ストーリーの人から人への立方体）
    public func rotation3DEffect(_ angle: Angle, axis: (x: CGFloat, y: CGFloat, z: CGFloat),
                                 anchor: UnitPoint = .center, anchorZ: CGFloat = 0,
                                 perspective: CGFloat = 1) -> ModifiedContent<Self, Mod.Layout> { ModifiedContent() }
    public func animation<V: Equatable>(_ animation: Animation?, value: V) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    /// 動きを中の修飾だけに閉じ込める（iOS 17 の `animation(_:body:)`。本物は `PlaceholderContentView<Self>` を渡す）
    public func animation<V: View>(_ animation: Animation?, @ViewBuilder body: (Self) -> V) -> V { body(self) }
    public func tabViewStyle(_ style: TabViewStyleShim) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
    public func statusBarHidden(_ hidden: Bool = true) -> ModifiedContent<Self, Mod.Style> { ModifiedContent() }
}

/// 行の余白（本物と同じ形）
public struct EdgeInsets {
    /// 本物と同じく4辺を読める（`GeometryProxy.safeAreaInsets.top` など）
    public var top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0
    public init() {}
    public init(top: Double, leading: Double, bottom: Double, trailing: Double) {
        self.top = CGFloat(top); self.leading = CGFloat(leading)
        self.bottom = CGFloat(bottom); self.trailing = CGFloat(trailing)
    }
}

/// `submitLabel(_:)` が受ける確定キーの文言。本物は struct
public struct SubmitLabel {
    public static let done = SubmitLabel(), go = SubmitLabel(), send = SubmitLabel(),
                      search = SubmitLabel(), next = SubmitLabel(), `return` = SubmitLabel()
}

extension Text {
    public enum TruncationMode: Sendable { case head, tail, middle }
    /// 数字を等幅に（本物は `Text` を返す・iOS 15。マップのシートの札 #1010）
    public func monospacedDigit() -> Text { self }
}

/// `scrollTargetBehavior` に渡すもの（本物と同じ名前）
public struct ScrollTarget {
    public var rect: CGRect
    public var anchor: UnitPoint?
    public init(rect: CGRect, anchor: UnitPoint? = nil) { self.rect = rect; self.anchor = anchor }
}
public struct ScrollTargetBehaviorContext {
    public var originalTarget: ScrollTarget
    public var contentSize: CGSize
    public var containerSize: CGSize
}
public protocol ScrollTargetBehavior {
    typealias TargetContext = ScrollTargetBehaviorContext
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext)
}
extension ViewAlignedScrollTargetBehavior {
    public func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {}
}
public struct ViewAlignedScrollTargetBehavior: ScrollTargetBehavior { public init() {} }
extension ScrollTargetBehavior where Self == ViewAlignedScrollTargetBehavior {
    public static var viewAligned: ViewAlignedScrollTargetBehavior { ViewAlignedScrollTargetBehavior() }
}
/// 枠の幅ずつ止まる（本物と同じ・iOS 17。マイページの曲のカルーセル）
public struct PagingScrollTargetBehavior: ScrollTargetBehavior {
    public init() {}
    public func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {}
}
extension ScrollTargetBehavior where Self == PagingScrollTargetBehavior {
    public static var paging: PagingScrollTargetBehavior { PagingScrollTargetBehavior() }
}
public struct ContentMarginPlacement {
    public static let automatic = ContentMarginPlacement()
    public static let scrollContent = ContentMarginPlacement()
}

/// 身振りを受ける範囲（本物の SwiftUI と同じ形）
public struct GestureMask: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let none = GestureMask([])
    public static let gesture = GestureMask(rawValue: 1)
    public static let subviews = GestureMask(rawValue: 2)
    public static let all: GestureMask = [.gesture, .subviews]
}

/// 読み上げの操作の種類（本物は `.default`・`.escape`・`.magicTap` など）
public struct AccessibilityActionKind {
    public static let `default` = AccessibilityActionKind()
    public static let escape = AccessibilityActionKind()
    public static let magicTap = AccessibilityActionKind()
}

/// 自前の修飾子（本物の `ViewModifier`・2026-10-10「構図を重ねて撮る」の入口 `ComposeGuidePresenter`）
@MainActor
public protocol ViewModifier {
    associatedtype Body: View
    typealias Content = _ViewModifier_Content<Self>
    @ViewBuilder @MainActor func body(content: Self.Content) -> Self.Body
}

/// 修飾子の中身（本物は `_ViewModifier_Content`）
public struct _ViewModifier_Content<Modifier: ViewModifier>: View {
    nonisolated public init() {}
    public var body: Never { fatalError("模型") }
}

extension View {
    public func modifier<M: ViewModifier>(_ m: M) -> ModifiedContent<Self, M> { ModifiedContent() }
}

// 運ぶ（`Transferable`・iOS 16〜）。旅行プランの日程で、運ぶ印を押さえて別の日・別の位置へ運ぶ（2026-11-10・札 #521）。
// 本物の `Transferable` は CoreTransferable の約束で、`String` は本物でも従っている
public protocol Transferable {}
extension String: Transferable {}

extension View {
    public func draggable<T: Transferable>(_ payload: @autoclosure @escaping () -> T) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func draggable<T: Transferable, P: View>(_ payload: @autoclosure @escaping () -> T,
                                                    @ViewBuilder preview: () -> P) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
    public func dropDestination<T: Transferable>(for payloadType: T.Type = T.self,
                                                 action: @escaping ([T], CGPoint) -> Bool,
                                                 isTargeted: @escaping (Bool) -> Void = { _ in }) -> ModifiedContent<Self, Mod.Input> { ModifiedContent() }
}

// 値を上へ渡す（本物の `PreferenceKey`・iOS 13〜）。ホームの上の札の出典の寸法を、UI テストのときだけ札の外へ渡す
// （2026-11-14・`TopCardProbe`）
public protocol PreferenceKey {
    associatedtype Value
    static var defaultValue: Value { get }
    static func reduce(value: inout Value, nextValue: () -> Value)
}

extension View {
    public func preference<K: PreferenceKey>(key: K.Type = K.self, value: K.Value) -> Self { self }
    public func transformPreference<K: PreferenceKey>(_ key: K.Type = K.self,
                                                      _ callback: @escaping (inout K.Value) -> Void) -> Self { self }
    public func overlayPreferenceValue<K: PreferenceKey, V: View>(
        _ key: K.Type, alignment: Alignment = .center,
        @ViewBuilder _ transform: @escaping (K.Value) -> V) -> Self { self }
}

/// 積む画面の移り変わり（本物と同じ・iOS 18。`.zoom(sourceID:in:)` と `.automatic`）
public protocol NavigationTransition {}
public struct ZoomNavigationTransition: NavigationTransition {}
public struct AutomaticNavigationTransition: NavigationTransition {}
extension NavigationTransition where Self == ZoomNavigationTransition {
    public static func zoom<ID: Hashable>(sourceID: ID, in namespace: Namespace.ID) -> ZoomNavigationTransition { ZoomNavigationTransition() }
}
/// 移り変わりの元の形（本物と同じ・iOS 18。角の丸み・地・影）
public protocol MatchedTransitionSourceConfiguration {}
public struct EmptyMatchedTransitionSourceConfiguration: MatchedTransitionSourceConfiguration {}
public struct ShapedMatchedTransitionSourceConfiguration: MatchedTransitionSourceConfiguration {}
extension MatchedTransitionSourceConfiguration {
    public func clipShape(_ shape: RoundedRectangle) -> ShapedMatchedTransitionSourceConfiguration { ShapedMatchedTransitionSourceConfiguration() }
}
extension NavigationTransition where Self == AutomaticNavigationTransition {
    public static var automatic: AutomaticNavigationTransition { AutomaticNavigationTransition() }
}

/// `.textSelection(_:)` の値（模型）
public struct TextSelectability: Sendable {
    public static let enabled = TextSelectability()
    public static let disabled = TextSelectability()
}

public struct ScrollBounceBehavior: Sendable {
    public static let automatic = ScrollBounceBehavior(), always = ScrollBounceBehavior(), basedOnSize = ScrollBounceBehavior()
}
