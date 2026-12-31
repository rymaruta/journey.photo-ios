import Foundation

/// 作っている人のための1行の記録。
///
/// **出すのは DEBUG のビルド（手元・シミュレータ・Mac の試験）だけ。** 配る版では文字列も作らない（`@autoclosure`）。
/// 配る版で残したい記録は `os.Logger`（`MetricKitReceiver`）に出す
enum DevLog {
    static func print(_ message: @autoclosure () -> String) {
        #if DEBUG
        Swift.print(message())
        #endif
    }
}
