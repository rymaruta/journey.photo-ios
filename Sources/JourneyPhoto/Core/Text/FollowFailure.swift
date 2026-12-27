import Foundation

/// フォローする、外すを送れなかったときに、押したボタンの近くに出す文。画面ごとに言い方を割らない
enum FollowFailure {

    /// - Parameter wanted: 送った向き（フォローする＝true、外す＝false）
    /// - Returns: 画面を離れて取り消された回は nil（失敗と言わない）
    static func message(_ error: Error, wanted: Bool) -> String? {
        if error is CancellationError { return nil }
        return (error as? LocalizedError)?.errorDescription ?? Labels.Common.followFailed(wanted: wanted)
    }
}
