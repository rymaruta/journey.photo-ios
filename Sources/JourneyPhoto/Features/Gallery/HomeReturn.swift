import Foundation

/// 長く離れてから前面に戻ったとき、ホームの写真を読み直すか。
///
/// ホームはタブの根で一度出たら生き続けるので、アプリを終了しない人には昨日の写真が並んだままだった
/// （前は、戻ったときに読み直すのはストーリーの輪だけ）。
///
/// - **3時間以上離れた回だけ。** 短い離席で1ページ目を替えないのは、見ている並びをずらさないための判断（#595）
/// - **ホームが一番上に出ていて、シートも出ていないときだけ。** 詳細を積んだまま並びを替えると、開いている詳細が閉じる。
///   そのとき読み直せなかった回は離れた時刻を持ち続け、次に前面へ戻ってホームが出ていれば読み直す
/// - 圏外なら読まない（電波が戻ったときの読み直し・`HomeReconnect` が拾う）
struct HomeReturn: Equatable {

    static let staleAfter: TimeInterval = 3 * 3600

    /// 離れた時刻（読み直しがまだなら、いちばん古い回のもの）
    private(set) var leftAt: Date?

    mutating func left(at now: Date = Date()) {
        if leftAt == nil { leftAt = now }
    }

    /// 前面に戻った。読み直すなら true（読み終えたら `refreshed`）
    mutating func returned(at now: Date = Date(), isOnTop: Bool, offline: Bool) -> Bool {
        guard let leftAt else { return false }
        guard now.timeIntervalSince(leftAt) >= Self.staleAfter else {
            self.leftAt = nil
            return false
        }
        return isOnTop && !offline
    }

    /// 写真を読み直した（引き下げ・「もう一度」も）
    mutating func refreshed() { leftAt = nil }
}
