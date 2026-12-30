import Foundation

/// すれちがいの束の「ありがとう」の送りかけと失敗。**写真ごとに持つ**（`PassViewerView`）。
///
/// 前は画面に1つだけで、送っている間はほかの券のボタンも押せず、失敗の文は、めくった先の別の券の下に出ていた
/// （2026-12-30）
struct PassThanks: Equatable {
    private var sending: Set<String> = []
    private var failed: Set<String> = []

    func isSending(_ photoId: String) -> Bool { sending.contains(photoId) }
    func hasFailed(_ photoId: String) -> Bool { failed.contains(photoId) }

    /// 送り始める。もう送っている途中なら false（二重に送らない）
    mutating func begin(_ photoId: String) -> Bool {
        guard sending.insert(photoId).inserted else { return false }
        failed.remove(photoId)
        return true
    }

    mutating func end(_ photoId: String) { sending.remove(photoId) }

    mutating func fail(_ photoId: String) { failed.insert(photoId) }

    /// ほかの券へ移った: 読み終えた失敗の文を消す
    mutating func dismissFailure(_ photoId: String) { failed.remove(photoId) }
}
