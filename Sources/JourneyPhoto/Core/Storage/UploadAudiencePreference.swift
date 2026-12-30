import Foundation

/// 前の投稿で選んだ公開範囲を端末に覚え、次の投稿をそこから始める（2026-12-30）。
///
/// 前は投稿のたびに「全体に公開」に戻り、フォロワーだけに見せたい人は毎回選び直していた。
///
/// - **覚えるのは、本人が画面で選んで「投稿する」を押した範囲だけ**（`UploadViewModel.rememberAudience`）。選ばずに
///   送ったもの、押し間違えて選び直したものは覚えない。「非公開」は覚えない
/// - 覚えが無い、読めない（知らない値、別の形）ときは「全体に公開」（今までの始まり方）
/// - **人ごとに覚える**（同じ端末の次の人に渡さない・`PerUserFlag.key`）。持ち主が分からなければ読まない、書かない
/// - 退会したら消す（`AccountLocalData`）
struct UploadAudiencePreference {

    private static let baseKey = "journey-photo-upload-audience"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func key(for userId: String?) -> String? {
        PerUserFlag.key(base: baseKey, userId: userId)
    }

    func audience(userId: String?) -> Audience {
        guard let key = Self.key(for: userId), let raw = defaults.object(forKey: key) as? String else { return .everyone }
        return Audience(rawValue: raw) ?? .everyone
    }

    func set(_ audience: Audience, userId: String?) {
        guard let key = Self.key(for: userId) else { return }
        defaults.set(audience.rawValue, forKey: key)
    }

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) {
        guard let key = Self.key(for: userId) else { return }
        defaults.removeObject(forKey: key)
    }
}
