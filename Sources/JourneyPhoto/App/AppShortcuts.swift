#if canImport(AppIntents)
import AppIntents

/// Siri とショートカットの2つの操作（案8・2026-12-11・板 P120Spotlight）。
///
/// - 「旅を開く」: マイページの「旅の記録」を開く
/// - 「場所の写真を見る」: 場所の名前を聞いて、地図でその場所を探す
///
/// どちらもアプリを開いて今ある画面へ渡すだけ（`AppShortcutRoutes`）。読むのは本人の端末の中だけで、
/// ほかの人の非公開の物には触れない。Linux の型の確かめでは AppIntents が無いので、丸ごと外す。
struct OpenTripsIntent: AppIntent {
    static let title: LocalizedStringResource = "旅を開く"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppShortcutRoutes.openTrips()
        return .result()
    }
}

struct ShowPlacePhotosIntent: AppIntent {
    static let title: LocalizedStringResource = "場所の写真を見る"
    static let openAppWhenRun = true

    @Parameter(title: "場所", requestValueDialog: "どの場所の写真を見ますか？")
    var place: String

    @MainActor
    func perform() async throws -> some IntentResult {
        AppShortcutRoutes.openPlace(place)
        return .result()
    }
}

struct JourneyPhotoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenTripsIntent(),
                    phrases: ["\(.applicationName)で旅を開く", "\(.applicationName)の旅を開いて"],
                    shortTitle: "旅を開く", systemImageName: "book.closed")
        AppShortcut(intent: ShowPlacePhotosIntent(),
                    phrases: ["\(.applicationName)で場所の写真を見る", "\(.applicationName)で写真を探す"],
                    shortTitle: "場所の写真を見る", systemImageName: "photo.on.rectangle")
    }
}
#endif
