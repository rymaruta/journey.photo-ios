import Foundation

/// 作っている人のための1行の記録（2026-12-10 判断）。
///
/// **出すのは DEBUG のビルド（手元・シミュレータ・Mac の試験）だけ。** 配る版では文字列も作らない（`@autoclosure`）。
/// 前は `print` を `#if DEBUG` の外に30か所置いていて、配る版でも失敗の中身（通信の答え・ファイル名）を書き出していた。
/// 配る版で残したい記録は `os.Logger`（`MetricKitReceiver`）に出す
enum DevLog {
    static func print(_ message: @autoclosure () -> String) {
        #if DEBUG
        Swift.print(message())
        #endif
    }
}
