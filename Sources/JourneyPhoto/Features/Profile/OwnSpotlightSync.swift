import SwiftUI
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif

/// マイページで自分の写真が読めたら、端末の検索に自分の旅と写真を載せ直す（案8・2026-12-11）。
///
/// 載せ直すのは写真の並びが変わったときだけ（`task(id:)`）。旅のまとめは画面の外（メインの外）で数える。
struct OwnSpotlightSync: ViewModifier {
    let photos: [Photo]
    /// 自分の写真を一度でも読めたか（まだ読めていない0枚と、読んで0枚を分ける）
    let loaded: Bool
    let ownerId: String?

    /// 索引をどうするか
    enum Step: Equatable { case wait, clear, replace }

    /// 2026-12-25 判断: 読み終えて0枚なら消す。前は0枚の回に何もしなかったので、1枚だけの人がその写真を消しても
    /// 端末の検索に残っていた。まだ読めていない間（開いた直後、圏外）は触らない
    nonisolated static func step(photoCount: Int, loaded: Bool, signedIn: Bool) -> Step {
        guard signedIn else { return .wait }
        if photoCount > 0 { return .replace }
        return loaded ? .clear : .wait
    }

    func body(content: Content) -> some View {
        content.task(id: OwnSpotlightSync.key(photos: photos, loaded: loaded, ownerId: ownerId)) {
            switch OwnSpotlightSync.step(photoCount: photos.count, loaded: loaded, signedIn: ownerId != nil) {
            case .wait: return
            case .clear: return await OwnSpotlightIndexer.clear()
            case .replace: break
            }
            guard let ownerId else { return }
            let photos = photos
            let entries = await Task.detached(priority: .utility) {
                OwnSpotlight.entries(photos: photos, trips: TripBook.shelfTrips(from: photos, labels: TripBookNames.own), ownerId: ownerId)
            }.value
            guard !Task.isCancelled else { return }
            await OwnSpotlightIndexer.replace(with: entries)
        }
    }

    /// 写真の数と先頭・末尾で見分ける（毎回全部を比べない）。読み終えたかは0枚のときだけ見る
    nonisolated static func key(photos: [Photo], loaded: Bool, ownerId: String?) -> String {
        "\(ownerId ?? "")|\(photos.count)|\(photos.first?.id ?? "")|\(photos.last?.id ?? "")|\(photos.isEmpty && loaded)"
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
