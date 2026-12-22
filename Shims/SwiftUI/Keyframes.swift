// キーフレームの模型（iOS 17・地図のカメラを回す `mapCameraKeyframeAnimator`・「下見」・2026-12-22）。
// 使う口（1本の `KeyframeTrack` と `LinearKeyframe`）だけを写している。型の引数の名前は本物と違う
import Foundation

#if canImport(FoundationNetworking)
extension ProcessInfo {
    /// 省電力の設定（Linux の Foundation には無い）
    public var isLowPowerModeEnabled: Bool { false }
    /// 本体の熱さ（同じく無い。並びは本物と同じ）
    public enum ThermalState: Int, Sendable { case nominal, fair, serious, critical }
    public var thermalState: ThermalState { .nominal }
}
#endif

public protocol Keyframes<Root> {
    associatedtype Root
}

public protocol KeyframeTrackContent<Value> {
    associatedtype Value
}

/// 決めた時間をかけて、まっすぐ値を変える
public struct LinearKeyframe<Value>: KeyframeTrackContent {
    public init(_ to: Value, duration: TimeInterval) {}
}

/// 1つの値（`keyPath`）を動かす列
public struct KeyframeTrack<Root, Value, Content: KeyframeTrackContent>: Keyframes where Content.Value == Value {
    public init(_ keyPath: WritableKeyPath<Root, Value>,
                @KeyframeTrackContentBuilder<Value> content: () -> Content) {}
}

@resultBuilder
public struct KeyframesBuilder<Root> {
    public static func buildBlock<K: Keyframes>(_ k: K) -> K where K.Root == Root { k }
}

@resultBuilder
public struct KeyframeTrackContentBuilder<Value> {
    public static func buildBlock<K: KeyframeTrackContent>(_ k: K) -> K where K.Value == Value { k }
}
