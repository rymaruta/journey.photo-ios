import Foundation

/// ホームの「一覧 | フィード」の、どちらを最後に見たかと、発見フィードで見た写真・出さない写真（頁31・2026-12-16）。
///
/// **端末の中だけで覚える**（サーバーに欄を足さない＝データの形を変えない）。人ごとに分ける
/// （同じ端末で人が替わったとき、前の人の「見た」で並びを変えない）。ログインしていない人は `guest` で覚える。
struct DiscoverFeedMemory {

    /// ホームの見方
    enum Side: String, Equatable, CaseIterable {
        case feed
        case list
        /// 日常（2026-12-31）。写真がある間だけの見方なので、覚えない（次に開くと、ふだんの見方に戻る）
        case daily
    }

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 覚える「見た」の数（新しい順にこの数だけ残す）
    static let seenLimit = 1_500
    /// 覚える「表示しない」の数
    static let hiddenLimit = 500

    private static let sideKey = "journey-photo-home-side"
    private static let lastSideKey = "journey-photo-home-last-side"
    private static let seenKey = "journey-photo-discover-seen"
    private static let hiddenKey = "journey-photo-discover-hidden"

    nonisolated static func keys(for userId: String) -> [String] {
        ["\(sideKey):\(userId)", "\(seenKey):\(userId)", "\(hiddenKey):\(userId)"]
    }

    private func key(_ base: String, _ userId: String?) -> String {
        let owner = userId.flatMap { $0.isEmpty ? nil : $0 } ?? "guest"
        return "\(base):\(owner)"
    }

    // MARK: - どちらで開くか

    /// 最後に見た方。初めてはフィード（頁31 m）
    func side(for userId: String?) -> Side {
        defaults.string(forKey: key(Self.sideKey, userId)).flatMap(Side.init(rawValue:)) ?? .feed
    }

    func setSide(_ side: Side, for userId: String?) {
        guard side != .daily else { return }
        defaults.set(side.rawValue, forKey: key(Self.sideKey, userId))
    }

    /// この端末で最後に見ていた方（人を問わない）。冷えた起動でログインを確かめている間は、誰の見方か分からないので
    /// これで開く（2026-12-22。前はログインしていない人の見方を読み、「一覧」の人にもフィードが先に出てから替わっていた）
    var lastSide: Side { defaults.string(forKey: Self.lastSideKey).flatMap(Side.init(rawValue:)) ?? .feed }

    func noteLastSide(_ side: Side) {
        guard side != .daily else { return }
        defaults.set(side.rawValue, forKey: Self.lastSideKey)
    }

    // MARK: - 見た写真

    func seen(for userId: String?) -> [String] {
        defaults.stringArray(forKey: key(Self.seenKey, userId)) ?? []
    }

    /// 見た印を付ける（後ろが新しい。同じ写真は後ろへ移す）
    func markSeen(_ photoIds: [String], for userId: String?) {
        let adding = photoIds.filter { !$0.isEmpty }
        guard !adding.isEmpty else { return }
        let drop = Set(adding)
        var list = seen(for: userId).filter { !drop.contains($0) }
        list.append(contentsOf: adding)
        defaults.set(Array(list.suffix(Self.seenLimit)), forKey: key(Self.seenKey, userId))
    }

    // MARK: - 出さない写真

    func hidden(for userId: String?) -> [String] {
        defaults.stringArray(forKey: key(Self.hiddenKey, userId)) ?? []
    }

    func hide(_ photoId: String, for userId: String?) {
        guard !photoId.isEmpty else { return }
        var list = hidden(for: userId).filter { $0 != photoId }
        list.append(photoId)
        defaults.set(Array(list.suffix(Self.hiddenLimit)), forKey: key(Self.hiddenKey, userId))
    }

    func unhide(_ photoId: String, for userId: String?) {
        defaults.set(hidden(for: userId).filter { $0 != photoId }, forKey: key(Self.hiddenKey, userId))
    }

    /// 退会のとき
    func removeAll(for userId: String) {
        for key in Self.keys(for: userId) { defaults.removeObject(forKey: key) }
    }
}
