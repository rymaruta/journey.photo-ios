import Foundation

/// お知らせの「コメントに続けて返す」で**もう数えないコメント**（2026-12-22）。
///
/// 入るのは、自分が返したコメント（どの画面から返しても・`SocialService.postComment`）と、「この人には返さない」で
/// 飛ばしたコメント、返す相手に数えないと分かったコメント（ほかの人への返信など）。端末だけに人ごとに置く。
/// 覚えておけば、お知らせを開くたびに同じ写真のコメントを読みに行かなくて済む
///
/// 新しい方から `limit` 件だけ残す（お知らせの一覧はサーバーが 50 件で切るので、それより古い印は要らない）
enum SettledComments {

    static let limit = 300

    static func key(_ userId: String) -> String { "comments.settled.\(userId)" }

    static func ids(for userId: String?, defaults: UserDefaults = .standard) -> Set<String> {
        Set(list(userId, defaults))
    }

    static func add(_ ids: [String], for userId: String?, defaults: UserDefaults = .standard) {
        guard let userId, !userId.isEmpty, !ids.isEmpty else { return }
        let added = Set(ids)
        let next = list(userId, defaults).filter { !added.contains($0) } + ids
        defaults.set(Array(next.suffix(limit)), forKey: key(userId))
    }

    /// 飛ばしたのを取り消した（ひとつ前のコメントに戻った）
    static func remove(_ ids: [String], for userId: String?, defaults: UserDefaults = .standard) {
        guard let userId, !userId.isEmpty else { return }
        defaults.set(list(userId, defaults).filter { !ids.contains($0) }, forKey: key(userId))
    }

    /// 退会のとき（`AccountLocalData.remove`）
    static func removeData(for userId: String, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(userId))
    }

    private static func list(_ userId: String?, _ defaults: UserDefaults) -> [String] {
        guard let userId, !userId.isEmpty else { return [] }
        return defaults.stringArray(forKey: key(userId)) ?? []
    }
}
