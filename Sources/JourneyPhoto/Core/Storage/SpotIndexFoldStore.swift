import Foundation

/// 全国の一覧の開け閉めと見ていた位置を、端末に覚える。
/// 人の好みで、アカウントの中身ではない（`StoryAudioPreference` と同じく端末ごと・ログアウトで消さない）
struct SpotIndexFoldStore {

    static let key = "journey-photo-spot-index-folds"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 「全国の一覧」とスタンプ帳の「すべて」は同じ一覧なので、開け閉めと位置を分け合う
    /// （2026-11-30 判断・意図どおり。どちらから開いても、同じ全国の一覧の続きから見られる）。
    /// 末尾の「all」は、海外だけの一覧（2026-12-23 に国の札 `CountryGridView` へ替えた）と分けていたころの名残。覚えた形を失わないように残す
    private static let nationalKey = "\(key):all"

    func load() -> SpotIndexFolds {
        // 海外だけの一覧の覚え（1.6.3 まで）。もう読む画面が無いので、端末に残さない
        defaults.removeObject(forKey: "\(Self.key):abroad")
        guard let data = defaults.data(forKey: Self.nationalKey),
              let folds = try? JSONDecoder().decode(SpotIndexFolds.self, from: data) else { return SpotIndexFolds() }
        return folds
    }

    func save(_ folds: SpotIndexFolds) {
        guard let data = try? JSONEncoder().encode(folds) else { return }
        defaults.set(data, forKey: Self.nationalKey)
    }
}
