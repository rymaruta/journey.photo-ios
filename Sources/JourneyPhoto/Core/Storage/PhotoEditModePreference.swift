import Foundation

/// 写真の編集で最後に使った形（「かんたん」「くわしく」・2026-12-29）。次に開いたとき同じ形で始める。
/// 覚えが無ければ「かんたん」。**端末ごと**に覚える（人の好みで、アカウントの中身ではない・`StoryAudioPreference` と同じ）
struct PhotoEditModePreference {

    static let key = "journey-photo-edit-mode"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var mode: PhotoEditMode {
        get { defaults.string(forKey: Self.key).flatMap(PhotoEditMode.init(rawValue:)) ?? .simple }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.key) }
    }
}
