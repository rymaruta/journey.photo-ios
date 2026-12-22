import Foundation

/// すれちがいの持ち主のプロフィールを、どの人の分だけ引くか（`PassStore.resolve`）。
///
/// プロフィールをまとめて引く口は無いので、1人1要求になる。
enum PassOwnerFetch {

    enum Scope {
        /// ホームの札: まだ開いていないカードの持ち主だけ
        case unopened
        /// すれちがい帳: 全員（並べ方と都道府県の数に全員が要る）
        case book
        /// 旅のトランク: 写真だけ（持ち主は出さない）
        case photosOnly
    }

    /// 覚えた分をそのまま使う間。名前や居住地を変えた人に追いつくよう、過ぎたら引き直す
    static let lifetime: TimeInterval = 3 * 24 * 3600
    /// 1回に引き直す人数（まだ1度も引いていない人は数えない）
    static let refreshLimit = 20

    /// 引く人（まだ引いていない人が先、そのあと引いた時刻の古い順）
    static func ids(for cards: [PassEncounter], scope: Scope, fetchedAt: [String: Date], now: Date) -> [String] {
        let wanted: [PassEncounter]
        switch scope {
        case .unopened: wanted = cards.filter { !$0.opened }
        case .book: wanted = cards
        case .photosOnly: return []
        }
        let owners = Set(wanted.compactMap(\.ownerId))
        let missing = owners.filter { fetchedAt[$0] == nil }.sorted()
        let stale = fetchedAt.filter { owners.contains($0.key) && now.timeIntervalSince($0.value) >= lifetime }
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }
            .map(\.key)
        return missing + stale.prefix(refreshLimit)
    }
}

/// 端末に覚える、カードの持ち主の分（券面に出すものだけ。バッジや自己紹介は持たない）
struct PassOwnerNote: Codable, Equatable {
    let displayName: String?
    let username: String?
    let homeLocation: String?
    let passFace: Bool
    let at: Date

    init(_ profile: UserProfile, at: Date) {
        displayName = profile.displayName
        username = profile.username
        homeLocation = profile.homeLocation
        passFace = profile.showsPassFace
        self.at = at
    }

    /// 描く側が読む形に戻す（`UserProfile` はサーバーの応答の形でしか作れない）
    func profile(userId: String) -> UserProfile? {
        var fields: [String: Any] = ["userId": userId, "passFace": passFace]
        fields["displayName"] = displayName
        fields["username"] = username
        fields["homeLocation"] = homeLocation
        guard let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        return try? JSONDecoder.api.decode(UserProfile.self, from: data)
    }
}
