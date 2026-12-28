import Foundation

/// ホームのストーリーの列に、前回読めたとき**だれかいたか**（人ごと・2026-12-29）。
///
/// 読み込み中に、輪の高さを先に取るか（いた人）、低い「ストーリーに載せる」の行のままにするか（いなかった人）を決める。
/// 覚えが無ければ「いない」（最初の写真を下げない）。外れた回だけ、読み終えたときに1度動く
struct StoryRowMemory {
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ userId: String) -> String { "stories.row.hadRings:\(userId)" }

    func hadRings(for userId: String?) -> Bool {
        guard let userId, !userId.isEmpty else { return false }
        return defaults.bool(forKey: key(userId))
    }

    func remember(_ hasRings: Bool, for userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        defaults.set(hasRings, forKey: key(userId))
        defaults.set(hasRings, forKey: Self.lastKey)
    }

    /// この端末で最後に読めた列に、だれかいたか。ログインを確かめている間（まだ `userId` が無い）だけ使う
    var lastHadRings: Bool { defaults.bool(forKey: Self.lastKey) }

    private static let lastKey = "stories.row.lastHadRings"

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: key(userId))
        defaults.removeObject(forKey: Self.lastKey)
    }
}
