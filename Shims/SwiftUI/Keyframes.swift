// キーフレームの模型（iOS 17・地図のカメラを回す `mapCameraKeyframeAnimator`・「下見」・2026-12-22）。
// 使う口（1本の `KeyframeTrack` と `LinearKeyframe`）だけを写している。型の引数の名前は本物と違う
import Foundation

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
public struct KeyframeTrack<Root, Content: KeyframeTrackContent>: Keyframes {
    public init(_ keyPath: WritableKeyPath<Root, Content.Value>,
                @KeyframeTrackContentBuilder<Content.Value> content: () -> Content) {}
}

@resultBuilder
public struct KeyframesBuilder<Root> {
    public static func buildBlock<K: Keyframes>(_ k: K) -> K where K.Root == Root { k }
}

@resultBuilder
public struct KeyframeTrackContentBuilder<Value> {
    public static func buildBlock<K: KeyframeTrackContent>(_ k: K) -> K where K.Value == Value { k }
}
