import Foundation

/// 画面を開いている間に1回だけ読むもの（共有のカードの顔の写真、雑誌の Vol. の番号）。
///
/// **取り消された回は「もう読んだ」にしない**（2026-12-30）。型や比率を替えると、前の `.task` は取り消されて読み込みが
/// 途中で終わる。それを読み終えた回と同じに扱うと、シートを閉じるまで読み直さず、顔も番号も出ないままになった
enum LoadOnce {

    /// 読み終えた回の答え（読めなかった nil も含む）
    struct Finished<Value> { let value: Value }

    /// 最後まで読んだら答えを返す。途中で取り消された回は nil（次の回が読み直す）
    static func finished<Value>(isolation: isolated (any Actor)? = #isolation, _ load: () async -> Value) async -> Finished<Value>? {
        let value = await load()
        return Task.isCancelled ? nil : Finished(value: value)
    }
}
