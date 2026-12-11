import SwiftUI
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif

/// マイページで自分の写真が読めたら、端末の検索に自分の旅と写真を載せ直す（案8・2026-12-11）。
///
/// 載せ直すのは写真の並びが変わったときだけ（`task(id:)`）。旅のまとめは画面の外（メインの外）で数える。
struct OwnSpotlightSync: ViewModifier {
    let photos: [Photo]
    let ownerId: String?

    func body(content: Content) -> some View {
        content.task(id: OwnSpotlightSync.key(photos: photos, ownerId: ownerId)) {
            guard let ownerId, !photos.isEmpty else { return }
            let photos = photos
            let entries = await Task.detached(priority: .utility) {
                OwnSpotlight.entries(photos: photos, trips: TripBook.shelfTrips(from: photos), ownerId: ownerId)
            }.value
            guard !Task.isCancelled else { return }
            await OwnSpotlightIndexer.replace(with: entries)
        }
    }

    /// 写真の数と先頭・末尾で見分ける（毎回全部を比べない）
    nonisolated static func key(photos: [Photo], ownerId: String?) -> String {
        "\(ownerId ?? "")|\(photos.count)|\(photos.first?.id ?? "")|\(photos.last?.id ?? "")"
    }
}

/// 端末の検索で押された自分の旅・写真を開く。ログアウトしたら載せた物を消す
struct OwnSpotlightOpener: ViewModifier {
    let userId: String?

    func body(content: Content) -> some View {
        content
            #if canImport(CoreSpotlight)
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
                AppShortcutRoutes.openSpotlight(identifier: id)
            }
            #endif
            .onChange(of: userId) { old, new in
                guard old != nil, new == nil else { return }
                Task { await OwnSpotlightIndexer.clear() }
            }
    }
}
