// 画面の部品（模型）。**中身は持たない**——型検査に必要な形だけ。
import Foundation
// 本物の SwiftUI と同じく Combine を再輸出する
@_exported import Combine

// MARK: - 値の入れ物

/// 値を箱に入れて持つ。**`nonmutating set` を成り立たせるため**
/// ——本物の `@State` は構造体のまま書き換えられる。
final class Box<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

@propertyWrapper
public struct State<Value>: DynamicProperty {
    private let box: Box<Value>
    public init(wrappedValue: Value) { box = Box(wrappedValue) }
    public init(initialValue: Value) { box = Box(initialValue) }
    public var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }
    public var projectedValue: Binding<Value> {
        Binding(get: { box.value }, set: { box.value = $0 })
    }
}

/// `@ScaledMetric` の模型。本物は字の大きさの設定（Dynamic Type）に合わせて値を伸ばす。
/// 模型は初期値のまま返す
@propertyWrapper
public struct ScaledMetric<Value: BinaryFloatingPoint>: DynamicProperty {
    private let base: Value
    public init(wrappedValue: Value) { base = wrappedValue }
    public init(wrappedValue: Value, relativeTo textStyle: Font.TextStyle) { base = wrappedValue }
    public var wrappedValue: Value { base }
}

/// 指で動かしている間だけの値。**指が離れる・打ち切られると初期値に戻る**（本物と同じ）
@propertyWrapper
public struct GestureState<Value>: DynamicProperty {
    private let initial: Value
    public init(wrappedValue: Value) { initial = wrappedValue }
    public var wrappedValue: Value { initial }
    public var projectedValue: GestureState<Value> { self }
}

/// **`ForEach($items) { $item in … }` のための適合**（本物も同じ）。
/// 書き換えられる並びを包んだ `Binding` は、それ自身が並びとして歩ける。
extension Binding: Sequence, Collection, BidirectionalCollection, RandomAccessCollection
where Value: MutableCollection & RandomAccessCollection {
    public typealias Element = Binding<Value.Element>
    public typealias Index = Value.Index
    public var startIndex: Value.Index { wrappedValue.startIndex }
    public var endIndex: Value.Index { wrappedValue.endIndex }
    public func index(after i: Value.Index) -> Value.Index { wrappedValue.index(after: i) }
    public func index(before i: Value.Index) -> Value.Index { wrappedValue.index(before: i) }
    public subscript(position: Value.Index) -> Binding<Value.Element> {
        Binding<Value.Element>(
            get: { wrappedValue[position] },
            set: { newValue in
                var copy = wrappedValue
                copy[position] = newValue
                wrappedValue = copy
            })
    }
}

extension Binding: Identifiable where Value: Identifiable {
    public var id: Value.ID { wrappedValue.id }
}

@propertyWrapper
@dynamicMemberLookup
public struct Binding<Value> {
    private let getter: () -> Value
    private let setter: (Value) -> Void
    public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {
        getter = get
        setter = set
    }
    public var wrappedValue: Value {
        get { getter() }
        nonmutating set { setter(newValue) }
    }
    public var projectedValue: Binding<Value> { self }
    /// クロージャの `$item` のために要る（本物も持っている）。
    public init(projectedValue: Binding<Value>) { self = projectedValue }
    public static func constant(_ value: Value) -> Binding<Value> {
        Binding(get: { value }, set: { _ in })
    }
    /// `$item.title` のための橋（本物も同じ形）。
    public subscript<T>(dynamicMember keyPath: WritableKeyPath<Value, T>) -> Binding<T> {
        Binding<T>(get: { wrappedValue[keyPath: keyPath] },
                   set: { newValue in
                       var copy = wrappedValue
                       copy[keyPath: keyPath] = newValue
                       wrappedValue = copy
                   })
    }
}

@propertyWrapper
public struct StateObject<ObjectType: ObservableObject>: DynamicProperty {
    private let object: ObjectType
    /// **その場で作る。** 画面の型は `View`（`@MainActor`）に適合していて
    /// まとめてメインアクタに載るので、ここで作っても分離の誤りにならない。
    /// 本物は遅延して作るが、模型が見たいのは型だけ
    public init(wrappedValue: @autoclosure () -> ObjectType) { object = wrappedValue() }
    public var wrappedValue: ObjectType { object }
    public var projectedValue: ObservedObject<ObjectType>.Wrapper { .init(object: object) }
}

@propertyWrapper
public struct ObservedObject<ObjectType: ObservableObject>: DynamicProperty {
    public var wrappedValue: ObjectType
    public init(wrappedValue: ObjectType) { self.wrappedValue = wrappedValue }
    public init(initialValue: ObjectType) { self.wrappedValue = initialValue }
    public var projectedValue: Wrapper { Wrapper(object: wrappedValue) }

    @dynamicMemberLookup
    public struct Wrapper {
        let object: ObjectType
        public subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, T>) -> Binding<T> {
            Binding(get: { object[keyPath: keyPath] }, set: { object[keyPath: keyPath] = $0 })
        }
    }
}

@propertyWrapper
public struct EnvironmentObject<ObjectType: ObservableObject>: DynamicProperty {
    public init() {}
    public var wrappedValue: ObjectType { fatalError("模型") }
    public var projectedValue: ObservedObject<ObjectType>.Wrapper { fatalError("模型") }
}

@propertyWrapper
public struct Environment<Value>: DynamicProperty {
    public init(_ keyPath: KeyPath<EnvironmentValues, Value>) {}
    public var wrappedValue: Value { fatalError("模型") }
}

public protocol DynamicProperty {}

/// アプリが前面に居るか（本物は `@Environment(\.scenePhase)`）
public enum ScenePhase: Equatable { case active, inactive, background }

public struct EnvironmentValues {
    public var dismiss: DismissAction { DismissAction() }
    public var scenePhase: ScenePhase { .active }
    /// 本物と同じく書ける（`.environment(\.openURL, OpenURLAction { … })` で、リンクを押したときを受ける）
    public var openURL: OpenURLAction { get { OpenURLAction() } set {} }
    public var colorScheme: ColorScheme { .light }
    /// 「視差効果を減らす」（本物と同じ）
    public var accessibilityReduceMotion: Bool { false }
    /// 「透明度を下げる」（本物と同じ・ガラスの札を透けない地にする `jpGlass`）
    public var accessibilityReduceTransparency: Bool { false }
    /// 積まれた・出された画面か（本物と同じ。写真の詳細の下へ引いて戻る・札 #592）
    public var isPresented: Bool { true }
    /// 読み上げ（VoiceOver）が動いているか（本物と同じ）
    public var accessibilityVoiceOverEnabled: Bool { false }
    /// 画面の倍率（本物と同じ。写真の編集の見本を画面の画素で描くのに使う）
    public var displayScale: CGFloat { 2 }
    /// 文字サイズの段（本物と同じ）
    public var dynamicTypeSize: DynamicTypeSize { .large }
    /// 押せるか（本物と同じ。`.disabled` で false）
    public var isEnabled: Bool { true }
}

/// 自分で足す環境の値の鍵（本物と同じ形）
public protocol EnvironmentKey {
    associatedtype Value
    static var defaultValue: Value { get }
}

extension EnvironmentValues {
    /// 自分で足した値（模型は既定の値を返すだけ）
    public subscript<K: EnvironmentKey>(key: K.Type) -> K.Value {
        get { K.defaultValue }
        set {}
    }
}

public struct DismissAction {
    public func callAsFunction() {}
}

public struct OpenURLAction {
    /// 受けた結果（本物と同じ）
    public struct Result {
        public static let handled = Result()
        public static let discarded = Result()
        public static let systemAction = Result()
    }
    public init() {}
    /// リンクを押したときを自分で受ける形（本物は iOS 14〜）
    public init(handler: @escaping (URL) -> Result) {}
    public func callAsFunction(_ url: URL) {}
    /// 開けたかを受け取る形（本物と同じ）
    public func callAsFunction(_ url: URL, completion: @escaping (Bool) -> Void) {}
}

public enum ColorScheme { case light, dark }


// MARK: - 見た目の値

public struct Color: View, ShapeStyle, Hashable {
    // `ShapeStyle` の静的プロパティから作るので、アクタに属さない init が要る
    nonisolated public static let white = Color()
    nonisolated public static let black = Color()
    nonisolated public static let clear = Color()
    nonisolated public static let red = Color()
    nonisolated public static let pink = Color()
    nonisolated public static let yellow = Color()
    nonisolated public static let orange = Color()
    nonisolated public static let primary = Color()
    nonisolated public static let secondary = Color()
    nonisolated public static let accentColor = Color()
    nonisolated public init() {}
    nonisolated public init(_ name: String) {}
    nonisolated public init(_ ui: UIColorShim) {}
    nonisolated public init(red: Double, green: Double, blue: Double) {}
    /// 色相・鮮やかさ・明るさで作る（写真の編集の色ごとの丸 `PhotoEditToolPanel.swatch`・本物と同じ）
    nonisolated public init(hue: Double, saturation: Double, brightness: Double, opacity: Double = 1) {}
    nonisolated public static let gray = Color()
    nonisolated public func opacity(_ v: Double) -> Color { self }
    public var body: Never { fatalError("模型") }
}

public typealias UIColor = UIColorShim
public typealias UIImage = UIImageShim

public struct UIColorShim {
    public static let secondarySystemBackground = UIColorShim()
    public static let systemBackground = UIColorShim()
    public static let label = UIColorShim()
}

public protocol ShapeStyle {}
public struct AnyShapeStyle: ShapeStyle {
    public init<S: ShapeStyle>(_ style: S) {}
}
public struct HierarchicalShapeStyle: ShapeStyle {
    public static let primary = HierarchicalShapeStyle()
    public static let secondary = HierarchicalShapeStyle()
    public static let tertiary = HierarchicalShapeStyle()
}
public struct Material: ShapeStyle {
    public static let thin = Material()
    public static let ultraThin = Material()
    public static let bar = Material()
    public static let regular = Material()
}
extension ShapeStyle where Self == Color {
    public static var white: Color { Color() }
    public static var red: Color { Color() }
    public static var pink: Color { Color() }
    public static var orange: Color { Color() }
    public static var primary: Color { Color() }
    public static var secondary: Color { Color() }
    public static var tint: Color { Color() }
}
/// 今の字の色（本物は `ShapeStyle.foreground`）
public struct ForegroundStyle: ShapeStyle {}
extension ShapeStyle where Self == ForegroundStyle {
    public static var foreground: ForegroundStyle { ForegroundStyle() }
}
extension ShapeStyle where Self == HierarchicalShapeStyle {
    public static var tertiary: HierarchicalShapeStyle { HierarchicalShapeStyle() }
}
extension ShapeStyle where Self == Material {
    public static var thinMaterial: Material { Material() }
    public static var ultraThinMaterial: Material { Material() }
    public static var bar: Material { Material() }
}

public struct Font {
    public static let largeTitle = Font(), title = Font(), title2 = Font(), title3 = Font()
    public static let headline = Font(), subheadline = Font(), body = Font()
    public static let callout = Font(), footnote = Font(), caption = Font(), caption2 = Font()
    public static func system(size: Double) -> Font { Font() }
    public static func system(size: Double, weight: Weight) -> Font { Font() }
    /// 書体の系統（`serif` は iPhone で New York）。本物は `weight` も `design` も
    /// 省略できるが、模型で両方に既定値を付けると上の2つと曖昧になるので `design` は必須
    public static func system(size: Double, weight: Weight = .regular, design: Design) -> Font { Font() }
    public enum Design { case `default`, serif, rounded, monospaced }
    /// 文字の種類から（iOS 16〜）。Dynamic Type に追従する
    public static func system(_ style: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Font { Font() }
    public static func custom(_ name: String, size: Double, relativeTo textStyle: TextStyle) -> Font { Font() }
    public static func custom(_ name: String, fixedSize: Double) -> Font { Font() }
    public func weight(_ w: Weight) -> Font { self }
    public func monospacedDigit() -> Font { self }
    public var bold: Font { self }
    public enum TextStyle { case largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2 }
    public struct Weight { public static let bold = Weight(), semibold = Weight(), medium = Weight(), regular = Weight(), heavy = Weight(), light = Weight(), thin = Weight(), ultraLight = Weight() }
}
extension Font {
    public var weight: (Weight) -> Font { { _ in self } }
}

public enum ContentMode { case fit, fill }
public enum Axis { case horizontal, vertical }
extension Axis {
    /// `ViewThatFits(in:)` が受ける軸の組
    public struct Set: ExpressibleByArrayLiteral {
        public static let horizontal = Set(), vertical = Set()
        public init() {}
        public init(arrayLiteral elements: Set...) {}
    }
}
public enum TextAlignment { case leading, center, trailing }

public struct Alignment {
    /// 左端と、1行目の文字の下端（表の行をそろえる）
    public static let leadingFirstTextBaseline = Alignment()
    public static let center = Alignment(), leading = Alignment(), trailing = Alignment()
    public static let top = Alignment(), topTrailing = Alignment(), topLeading = Alignment()
    public static let bottom = Alignment(), bottomLeading = Alignment(), bottomTrailing = Alignment()
}
public struct HorizontalAlignment { public static let leading = HorizontalAlignment(), center = HorizontalAlignment(), trailing = HorizontalAlignment() }
/// 揃えの計算に渡る寸法（本物と同じ形）
public struct ViewDimensions {
    public var width: CGFloat { 0 }
    public var height: CGFloat { 0 }
    public subscript(guide: VerticalAlignment) -> CGFloat { 0 }
    public subscript(guide: HorizontalAlignment) -> CGFloat { 0 }
}
public struct VerticalAlignment { public static let center = VerticalAlignment(), top = VerticalAlignment(), bottom = VerticalAlignment(), firstTextBaseline = VerticalAlignment(), lastTextBaseline = VerticalAlignment() }
/// 安全領域の種類（本物と同じ名前）
public struct SafeAreaRegions: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let container = SafeAreaRegions(rawValue: 1)
    public static let keyboard = SafeAreaRegions(rawValue: 2)
    public static let all: SafeAreaRegions = [.container, .keyboard]
}

public struct Edge {
    public static let top = Edge(), bottom = Edge(), leading = Edge(), trailing = Edge()
    /// 本物は `OptionSet`（`[]` で「どの端も無し」を書ける）
    public struct Set: ExpressibleByArrayLiteral {
        public static let all = Set(), horizontal = Set(), vertical = Set()
        public static let top = Set(), bottom = Set(), leading = Set(), trailing = Set()
        public init() {}
        public init(arrayLiteral elements: Set...) {}
    }
}
/// `safeAreaInset(edge:)` が受ける上下。本物は `CaseIterable` の enum
public enum VerticalEdge { case top, bottom }
/// `swipeActions(edge:)` が受ける左右（本物は `CaseIterable` の enum）
public enum HorizontalEdge { case leading, trailing }

public struct Animation: Equatable {
    /// 試験で見分けるための名前（本物も `Equatable`。模型は初速を持つばねだけ値で見分ける）
    var key = ""
    public static func easeOut(duration: Double) -> Animation { Animation() }
    /// 初速を持つばね（本物は iOS 17。指を離した速さを引き継ぐ）
    public static func interpolatingSpring(duration: Double = 0.5, bounce: Double = 0,
                                           initialVelocity: Double = 0) -> Animation {
        Animation(key: "interpolatingSpring(\(duration),\(bounce),\(initialVelocity))")
    }
    /// ゆっくり始まる（本物と同じ。日のページがめくれて出ていく）
    public static func easeIn(duration: Double) -> Animation { Animation() }
    public static func linear(duration: Double) -> Animation { Animation() }
    public static func easeInOut(duration: Double) -> Animation { Animation() }
    public static func spring(response: Double = 0.5, dampingFraction: Double = 0.825) -> Animation { Animation() }
    public static let `default` = Animation()
    /// 繰り返す（骨格の脈打ち・本物の `repeatForever(autoreverses:)`）
    public func repeatForever(autoreverses: Bool = true) -> Animation { self }
    /// 遅らせて始める（本物と同じ。荷札を押して少し遅れて傾く）
    public func delay(_ delay: Double) -> Animation { self }
    /// 3次の曲線（旅の記録の線を引く動き）
    public static func timingCurve(_ c0x: Double, _ c0y: Double, _ c1x: Double, _ c1y: Double,
                                   duration: Double) -> Animation { Animation() }
}
/// 値の途中を毎コマ描き直す部品（本物は `animatableData` を補間する）
public protocol Animatable {
    associatedtype AnimatableData
    var animatableData: AnimatableData { get set }
}
/// 本物は `Result` を返す。模型は中身を1回呼ぶだけ
@discardableResult
public func withAnimation<Result>(_ animation: Animation? = .default, _ body: () throws -> Result) rethrows -> Result {
    try body()
}
/// 動きが終わったとみなす決め方（本物の `AnimationCompletionCriteria`・iOS 17）
public struct AnimationCompletionCriteria {
    public static let logicallyComplete = AnimationCompletionCriteria()
    public static let removed = AnimationCompletionCriteria()
}
/// 本物の `withAnimation(_:completionCriteria:_:completion:)`（iOS 17）。模型は中身と終わりを続けて呼ぶ
@discardableResult
public func withAnimation<Result>(_ animation: Animation? = .default,
                                  completionCriteria: AnimationCompletionCriteria = .logicallyComplete,
                                  _ body: () throws -> Result, completion: @escaping () -> Void) rethrows -> Result {
    let result = try body()
    completion()
    return result
}
public struct Transaction {
    public var animation: Animation?
    /// 動きを付けない（本物と同じ）
    public var disablesAnimations = false
    public init() {}
    public init(animation: Animation?) { self.animation = animation }
}

/// 決めた移り変わりで変える（本物と同じ。日めくりで動きを付けずに見出しへ移る）
public func withTransaction<Result>(_ transaction: Transaction, _ body: () throws -> Result) rethrows -> Result {
    try body()
}

// **Foundation の同じ型をそのまま使う。**
//
// 以前はここで独自に定義していたが、Linux の Foundation も
// `CGPoint` / `CGSize` / `CGRect` を持っているので、両方を読む
// ファイル（UIKit の模型を使う側）で **`CGSize` が曖昧**になり
// コンパイルできなかった。本物の iOS では CoreGraphics の1つだけなので、
// 模型も1つに寄せる。
public typealias CGPoint = Foundation.CGPoint
public typealias CGSize = Foundation.CGSize
public typealias CGRect = Foundation.CGRect
public typealias CGFloat = Foundation.CGFloat


public struct UIImageShim {
    public init?(data: Data) { return nil }
    public init() {}
    public func jpegData(compressionQuality: Double) -> Data? { nil }
}


/// `@FocusState` の模型。本物は入力欄に焦点が当たっているかを持つ。
@propertyWrapper
/// **本物は画面（`View` の struct）の中から書き換えられる**（`nonmutating set`）。
/// 模型も `@State` と同じ箱で持つ——値型のまま持つと `captionFocused = false` が
/// 「self は変えられない」で落ち、模型のビルドが止まっていた（2026-09-26）。
public struct FocusState<Value>: DynamicProperty {
    private let box: Box<Value>
    public init(wrappedValue: Value) { box = Box(wrappedValue) }
    public init() where Value == Bool { box = Box(false) }
    public init<T>() where Value == T? { box = Box(nil) }
    public var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }
    public var projectedValue: Binding { _FocusBinding(get: { box.value }, set: { box.value = $0 }) }
    /// 本物の `FocusState<Value>.Binding`（欄の焦点を子の画面へ渡す型）。模型は `Binding<Value>` と同じ
    public typealias Binding = _FocusBinding<Value>
}

/// `FocusState.Binding` の中身（入れ子の名前 `Binding` が外の `Binding` を隠すので、外で名前を付ける）
public typealias _FocusBinding<V> = Binding<V>


/// `@UIApplicationDelegateAdaptor` の模型。
/// 本物は UIKit の delegate を SwiftUI の `App` に繋ぐ。
@propertyWrapper
public struct UIApplicationDelegateAdaptor<DelegateType: AnyObject>: DynamicProperty {
    public var wrappedValue: DelegateType
    public init(_ type: DelegateType.Type) where DelegateType: NSObjectProtocolShim {
        wrappedValue = DelegateType.init()
    }
}

/// `NSObject` の代わり（Linux には Foundation の NSObject はあるが、
/// `init()` が要ることだけを写した軽い約束）。
public protocol NSObjectProtocolShim: AnyObject {
    init()
}

/// 線形グラデーション。写真の下に敷く帯（Web の `linear-gradient`）で使う。
/// 模型なので何も描かない。
public struct UnitPoint: Hashable, Sendable {
    public static let top = UnitPoint()
    public static let bottom = UnitPoint()
    public static let leading = UnitPoint()
    public static let trailing = UnitPoint()
    public static let center = UnitPoint()
    public static let topLeading = UnitPoint(), topTrailing = UnitPoint()
    public static let bottomLeading = UnitPoint(), bottomTrailing = UnitPoint()
    public init() {}
    /// 位置を数で（Pro マークの斜めのグラデーション・本物と同じ）
    public init(x: Double, y: Double) {}
}

/// 色の位置（本物は `Gradient.Stop`）
public struct Gradient {
    public struct Stop {
        public init(color: Color, location: Double) {}
    }
}
public struct LinearGradient: View, ShapeStyle {
    nonisolated public init(gradient: Gradient, startPoint: UnitPoint, endPoint: UnitPoint) {}
    nonisolated public init(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) {}
    nonisolated public init(stops: [Gradient.Stop], startPoint: UnitPoint, endPoint: UnitPoint) {}
    public var body: Never { fatalError() }
}

/// 円周に沿うグラデーション（ストーリーの未見の輪の金属の光・本物と同じ）
public struct AngularGradient: View, ShapeStyle {
    public init(colors: [Color], center: UnitPoint, startAngle: Angle, endAngle: Angle) {}
    public var body: Never { fatalError() }
}

/// 丸いグラデーション（メダルを手に取る画面の地と後光・本物と同じ）
public struct RadialGradient: View, ShapeStyle {
    nonisolated public init(gradient: Gradient, center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {}
    nonisolated public init(colors: [Color], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {}
    nonisolated public init(stops: [Gradient.Stop], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {}
    public var body: Never { fatalError() }
}

/// `@Namespace`。地図の操作部品を地図の外に置く（`mapScope` / `MapCompass(scope:)`）のに使う
@propertyWrapper
public struct Namespace {
    public struct ID: Hashable, Sendable { public init() {} }
    public init() {}
    public var wrappedValue: ID { ID() }
}

/// 文字サイズの段（本物と同じ並び）。上限を置く `dynamicTypeSize(...)` で使う
public enum DynamicTypeSize: Comparable {
    case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge
    case accessibility1, accessibility2, accessibility3, accessibility4, accessibility5
    /// アクセシビリティの大きさか（本物と同じ）
    public var isAccessibilitySize: Bool { self >= .accessibility1 }
}

// MARK: - NSUserActivity（Linux の Foundation に無い。本物は Foundation・サイトのリンクからアプリへ・札 #545）

/// 本物の `NSUserActivity` のうち、ユニバーサルリンクで使う所だけ
open class NSUserActivity {
    public let activityType: String
    open var webpageURL: URL?
    public init(activityType: String) { self.activityType = activityType }
}
public let NSUserActivityTypeBrowsingWeb = "NSUserActivityTypeBrowsingWeb"
