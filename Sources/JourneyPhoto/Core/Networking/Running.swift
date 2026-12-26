import Foundation

/// 裏で走っている読み込みと、始めた時刻。呼んだ画面が取り消されても止めない。
///
/// 電波が弱いとき、**始めてから決まった秒数までだけ**待つのに使う（`result(within:)`）。後から同じ読み込みに
/// 乗った呼び出しは、残りの分しか待たない（画面を開くたびに同じ秒数を待たせない）
struct Running<Value: Sendable>: Sendable {
    let task: Task<Value, Error>
    let startedAt: Date

    init(task: Task<Value, Error>, startedAt: Date = Date()) {
        self.task = task
        self.startedAt = startedAt
    }

    /// 始めてから `seconds` 秒までに終わった答え。過ぎた・待っている側が取り消されたら nil（読み込みは続く）
    func result(within seconds: TimeInterval) async -> Result<Value, Error>? {
        let task = task
        return await AsyncTimeout.firstWithin(seconds: seconds - Date().timeIntervalSince(startedAt)) {
            do { return Result<Value, Error>.success(try await task.valueReleasingOnCancel()) } catch { return .failure(error) }
        }
    }
}
