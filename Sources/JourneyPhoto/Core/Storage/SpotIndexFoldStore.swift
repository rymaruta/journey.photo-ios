import Foundation

/// 一覧の開け閉めと見ていた位置を、範囲（全国・地方）ごとに端末に覚える。
/// 人の好みで、アカウントの中身ではない（`StoryAudioPreference` と同じく端末ごと・ログアウトで消さない）
struct SpotIndexFoldStore {

    static let key = "journey-photo-spot-index-folds"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 範囲ごとの鍵。県の一覧は見出しを出さないので覚えない（nil）。
    /// 探すの「すべて見る」とスタンプ帳の「すべて」は同じ `.all` の一覧なので、開け閉めと位置を分け合う
    /// （2026-11-30 判断・意図どおり。どちらから開いても、同じ全国の一覧の続きから見られる）
    static func key(for scope: SpotIndexScope) -> String? {
        switch scope {
        case .all: return "\(key):all"
        case .region(let name): return "\(key):region:\(name)"
        // 国の一覧も県と同じく見出しを出さないので覚えない（#785 と #787 が同時に入って抜けていた・2026-12-01）
        case .prefecture, .country: return nil
        }
    }

    func load(_ scope: SpotIndexScope) -> SpotIndexFolds {
        guard let key = Self.key(for: scope), let data = defaults.data(forKey: key),
              let folds = try? JSONDecoder().decode(SpotIndexFolds.self, from: data) else { return SpotIndexFolds() }
        return folds
    }

    func save(_ folds: SpotIndexFolds, for scope: SpotIndexScope) {
        guard let key = Self.key(for: scope), let data = try? JSONEncoder().encode(folds) else { return }
        defaults.set(data, forKey: key)
    }
}
