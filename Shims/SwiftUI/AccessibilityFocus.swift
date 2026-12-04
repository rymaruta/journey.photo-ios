import Foundation

// 本物の SwiftUI（iOS 15）にある読み上げの焦点の API の模型。Linux のビルドを通すためだけのもの。
// 既存の shim ファイルは別の枝が触ることがあるので、別ファイルに置く（2026-12-04・探すの段へ飛ぶチップ）。

/// `@AccessibilityFocusState` の模型。本物は、読み上げの焦点がどの要素にあるかを持つ。
/// `@FocusState` の模型と同じく `@State` と同じ箱で持つ（画面の struct の中から書き換えられる）
@propertyWrapper
public struct AccessibilityFocusState<Value>: DynamicProperty {
    private let box: Box<Value>
    public init(wrappedValue: Value) { box = Box(wrappedValue) }
    public init() where Value == Bool { box = Box(false) }
    public init<T>() where Value == T? { box = Box(nil) }
    public var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }
    public var projectedValue: Binding { _FocusBinding(get: { box.value }, set: { box.value = $0 }) }
    /// 本物の `AccessibilityFocusState<Value>.Binding`。模型は `Binding<Value>` と同じ
    public typealias Binding = _FocusBinding<Value>
}

extension View {
    /// 読み上げの焦点を当てる（本物と同じ）
    public func accessibilityFocused(_ condition: Binding<Bool>) -> ModifiedContent<Self, Mod.Accessibility> { ModifiedContent() }
    public func accessibilityFocused<V: Hashable>(_ binding: Binding<V?>, equals value: V) -> ModifiedContent<Self, Mod.Accessibility> {
        ModifiedContent()
    }
}
