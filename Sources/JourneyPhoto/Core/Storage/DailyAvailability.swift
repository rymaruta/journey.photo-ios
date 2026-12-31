import Foundation
import Combine

/// 日常の口がサーバーに在るか（2026-12-31）。**在ると分かるまで、画面に日常の字を出さない**——
/// 口の無いサーバーは `kind` を読まないので、日常のつもりで送った写真が旅として公開される。
///
/// 決めるのは、ホームの日常（`GET /feed/daily`）を読んだ結果。読めたら在る。道の無い 404 なら無い。
/// 圏外などの一時の失敗では前の答えのまま（`TrunkAvailabilityRule` と同じ決まり）。サーバーのことなので人ごとに分けない
@MainActor
final class DailyAvailability: ObservableObject {

    static let shared = DailyAvailability()
    private static let key = "journey-photo-daily-available"

    @Published private(set) var isAvailable: Bool
    private let defaults: UserDefaults
    private let remembers: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 見本の入り方（UI テスト）では、前の試験の答えを使わない
        remembers = PreviewSession.userId == nil
        isAvailable = remembers && defaults.bool(forKey: Self.key)
    }

    /// 読んだ結果（nil は読めた）
    func note(_ failure: Error?) {
        guard let decided = TrunkAvailabilityRule.decide(failure), decided != isAvailable else { return }
        isAvailable = decided
        if remembers { defaults.set(decided, forKey: Self.key) }
    }
}
