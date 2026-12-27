import Foundation

/// フォローする、外すを送れなかったときに、押したボタンの近くに出す文。画面ごとに言い方を割らない
enum FollowFailure {

    /// - Parameter wanted: 送った向き（フォローする＝true、外す＝false）
    /// - Returns: 画面を離れて取り消された回は nil（失敗と言わない）
    static func message(_ error: Error, wanted: Bool) -> String? {
        if error is CancellationError { return nil }
        return (error as? LocalizedError)?.errorDescription ?? Labels.Common.followFailed(wanted: wanted)
    }

    /// 一覧の読み直しが成功したあとに残す失敗（人の id → 文）。電波が戻って読み直せたのに、前の失敗を残さない。
    /// - Parameters:
    ///   - before: 読み直しを始めたときの失敗。待っている間に新しく出た失敗は、まだ読まれていないので残す
    ///   - sending: いま送っている人。その人の失敗は、送った結果が決める
    static func afterReload(_ errors: [String: String], before: [String: String], sending: Set<String>) -> [String: String] {
        errors.filter { sending.contains($0.key) || before[$0.key] != $0.value }
    }
}
