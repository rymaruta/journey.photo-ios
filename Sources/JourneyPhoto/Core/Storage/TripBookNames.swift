import Foundation

/// 旅の一冊に付けた名前（「宮城の2泊3日」・2026-12-28）と、旅のひとこと。**端末の中だけ**に、束の印（`groupId`）ごとに覚える。
///
/// サーバーに旅の名前の欄は無い（写真の題に旅の名前を書くと、その写真の題が嘘になるので書かない）。ほかの端末やほかの人には、
/// 今までどおり撮影地の名前で見える。名前は `TripBook.groupTrips` が一冊を作るときに添えるので、棚、ホームの札、共有の絵で同じ。
/// 🔴 **添えるのは自分の一冊を作る側だけ**（`TripBook.groupTrips` の `labels` に `own` を渡す）。人のプロフィールの棚には渡さない
/// ——同じ端末でログインし直した人に、前の人の付けた名前が見えてしまう（2026-12-29）
///
/// ひとことは先頭の写真の説明として送ってあるので、ここに覚えるのは、残りの写真を足したあとも**どれが旅のひとことか**を
/// 見分けるため（`TripBook.word`）
struct TripBookNames {

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 一冊に添えるもの（束の印 → 名前、束の印 → ひとこと）
    struct Labels: Equatable, Sendable {
        var names: [String: String] = [:]
        var words: [String: String] = [:]
    }

    /// 自分の一冊に添える（写真の持ち主の id で引く）
    @Sendable static func own(_ userId: String?) -> Labels {
        let store = TripBookNames()
        return store.labels(for: userId)
    }

    func labels(for userId: String?) -> Labels { Labels(names: all(for: userId), words: words(for: userId)) }

    private static let key = "journey-photo-trip-book-names"
    private static let wordKey = "journey-photo-trip-book-words"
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

    /// 束の印 → 旅のひとこと
    func words(for userId: String?) -> [String: String] {
        guard let userId, !userId.isEmpty else { return [:] }
        return defaults.dictionary(forKey: "\(Self.wordKey):\(userId)") as? [String: String] ?? [:]
    }

    /// 旅のひとことを覚える。**もう覚えていれば替えない**——残りの写真を足したときに書いた文は、その写真の下に出る
    func keepWord(_ word: String, groupId: String, for userId: String?) {
        var words = words(for: userId)
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let userId, !userId.isEmpty, !groupId.isEmpty, !trimmed.isEmpty, words[groupId] == nil else { return }
        words[groupId] = trimmed
        defaults.set(words, forKey: "\(Self.wordKey):\(userId)")
    }

    /// 退会した人の名前とひとことを消す（`AccountLocalData`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: key(for: userId))
        defaults.removeObject(forKey: "\(Self.wordKey):\(userId)")
    }
}
