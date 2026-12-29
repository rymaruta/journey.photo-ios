import Foundation

/// 写真の編集で拡大している間だけ使う、大きめの絵の読み込みの順番（純・2026-12-29）。読むのは `PhotoEditPreview`。
///
/// - **読み込みは同時に1本だけ。** 原本と大きい絵を何枚も一度に持たない。広げたり戻したりを繰り返しても、
///   走っている1本が終わるまで次を始めない
/// - 写真を読み終える前に広げたら（`ready` が false）、読み終えた後に始める
/// - 等倍に戻したら捨てる。終わったときに等倍なら、その絵は使わない
struct PhotoEnlargeSteps: Equatable {

    enum Outcome: Equatable {
        /// 大きい絵で描く
        case use
        case discard
        /// 取り消した後でまた広げていた。読み直す
        case again
    }

    /// 拡大しているか（指を離した後の倍率で決める）
    private(set) var wanted = false
    private(set) var loading = false
    /// 大きい絵を持っているか
    private(set) var held = false
    /// 読んでも大きくならない写真（または読めない）。もう読まない
    private var useless = false

    mutating func want(_ on: Bool) {
        wanted = on
        if !on { held = false }
    }

    /// 今、読み込みを始めるか。`ready`: 画面用の写真を読み終えていて、大きい絵に替える意味がある
    mutating func begins(ready: Bool) -> Bool {
        guard ready, wanted, !loading, !held, !useless else { return false }
        loading = true
        return true
    }

    /// 読み込みが終わった。`larger`: 画面用より大きい絵が読めた、`cancelled`: 途中で取り消した
    mutating func finished(larger: Bool, cancelled: Bool) -> Outcome {
        loading = false
        if !larger, !cancelled { useless = true }
        guard wanted else { return .discard }
        if larger {
            held = true
            return .use
        }
        return cancelled ? .again : .discard
    }
}
