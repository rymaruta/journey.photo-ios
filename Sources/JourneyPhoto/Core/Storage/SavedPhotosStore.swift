import Foundation

/// 保存した写真の控え（端末）。
///
/// 🔴 **いいね（`FavoritesStore`）と同じ入れ物、同じ鍵にしない。** 混ぜると、保存を押すとハートが灯り、
/// 「いいねした写真」に保存しただけの写真が並ぶ
@MainActor
final class SavedPhotosStore: OwnedPhotoIDs {

    init(defaults: UserDefaults = .standard) {
        super.init(sharedKey: "journey-photo-saved-photos", defaults: defaults)
    }

    /// 押した後の状態を返す（画面の知らせに使う）
    @discardableResult
    func toggle(_ photoId: String) -> Bool {
        let saved = !contains(photoId)
        set(photoId, saved: saved)
        return saved
    }

    /// 答えを待った後に書く。**待っている間に人が替わっていたら書かない**（`FavoritesStore.set(_:favorite:for:)` と同じ理由）
    func set(_ photoId: String, saved: Bool, for owner: String?) {
        guard owner == self.owner else { return }
        set(photoId, saved: saved)
    }

    func set(_ photoId: String, saved: Bool) {
        guard !photoId.isEmpty else { return }
        mark(photoId, on: saved)
    }
}
