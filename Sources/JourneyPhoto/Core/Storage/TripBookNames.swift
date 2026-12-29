import Foundation

/// 旅の一冊に付けた名前（「宮城の2泊3日」・2026-12-28）。**端末の中だけ**に、束の印（`groupId`）ごとに覚える。
///
/// サーバーに旅の名前の欄は無い（写真の題に旅の名前を書くと、その写真の題が嘘になるので書かない）。ほかの端末やほかの人には、
/// 今までどおり撮影地の名前で見える。名前は `TripBook.groupTrips` が一冊を作るときに添えるので、棚、ホームの札、共有の絵で同じ
struct TripBookNames {

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private static let key = "journey-photo-trip-book-names"
    /// 名前の長さ（旅行プランの題と同じ）
    static let maxLength = 40

    private func key(for userId: String) -> String { "\(Self.key):\(userId)" }

    /// 束の印 → 名前
    func all(for userId: String?) -> [String: String] {
        guard let userId, !userId.isEmpty else { return [:] }
        return defaults.dictionary(forKey: key(for: userId)) as? [String: String] ?? [:]
    }

    /// 名前を覚える。空なら消す（撮影地の名前に戻る）
    func set(_ name: String, groupId: String, for userId: String?) {
        guard let userId, !userId.isEmpty, !groupId.isEmpty else { return }
        var names = all(for: userId)
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxLength))
        names[groupId] = trimmed.isEmpty ? nil : trimmed
        defaults.set(names, forKey: key(for: userId))
    }

    /// 退会した人の名前を消す（`AccountLocalData`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: key(for: userId))
    }
}
