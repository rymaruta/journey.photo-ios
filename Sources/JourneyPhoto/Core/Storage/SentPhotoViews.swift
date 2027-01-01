import Foundation

/// 「見た」を送り終えた写真（`PhotoViewRecorder`）。同じ写真を送り直さないための控え。
///
/// 鍵は人ごと。**新しい順に `limit` 件だけ残す**。あふれた写真はもう一度送るが、サーバーは同じ人を1人と数える
struct SentPhotoViews {

    var defaults: UserDefaults = .standard

    private static let key = "journey-photo-sent-views"
    static let limit = 1000
    /// ログインしていない人の控えの鍵
    static let guest = "guest"

    private func key(for userId: String) -> String { "\(Self.key):\(userId)" }

    func contains(_ photoId: String, for userId: String) -> Bool {
        defaults.stringArray(forKey: key(for: userId))?.contains(photoId) ?? false
    }

    func mark(_ photoId: String, for userId: String) {
        guard !userId.isEmpty, !photoId.isEmpty else { return }
        var list = (defaults.stringArray(forKey: key(for: userId)) ?? []).filter { $0 != photoId }
        list.append(photoId)
        defaults.set(Array(list.suffix(Self.limit)), forKey: key(for: userId))
    }

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: key(for: userId))
    }
}
