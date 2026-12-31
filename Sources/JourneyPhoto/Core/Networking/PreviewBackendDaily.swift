import Foundation

#if DEBUG
/// 日常の見本の答え（`-JPPreviewMyDaily 5`・UI テストだけ・Debug のみ・2026-12-31）。付けない回は、日常の口の無いサーバーと同じ。
///
/// 自分の日常を決まった枚数と、ほかの人の日常を2枚。投稿した日常と、旅から移した写真も、アプリを終えるまで覚える
extension PreviewBackend {

    static func dailyId(_ n: Int) -> String { "preview-daily-\(n)" }

    /// 知らない口は nil（呼び手が今までの答えに回す）
    static func dailyReply(method: String, parts: [String], json: [String: Any], me: String, count: Int, now: Date,
                           feed: [[String: Any]], store: Store) -> Reply? {
        let kinds = store.with { $0.photoKinds }
        func isDaily(_ row: [String: Any]) -> Bool {
            (row["id"] as? String).flatMap { kinds[$0] } ?? (row["kind"] as? String == Photo.dailyKind)
        }
        // 自分の写真（見本の日常、投稿した写真、公開の一覧の自分の写真）のうち、いま日常の物
        let samples = (0..<count).compactMap { n -> [String: Any]? in
            guard !feed.isEmpty else { return nil }
            return dailyRow(feed[n % feed.count], id: dailyId(n + 1), owner: me, caption: n == 0 ? "朝の散歩" : nil,
                            created: now.addingTimeInterval(-Double(n + 1) * 7200))
        }
        let own = store.with { $0.savedPhotos } + samples + feed.filter { $0["userId"] as? String == me }
        let mine = own.filter(isDaily).map(asDaily)
        let friends = feed.filter { $0["userId"] as? String != me }.suffix(2).enumerated().map { n, row in
            dailyRow(row, id: "preview-daily-friend-\(n + 1)", owner: row["userId"] as? String ?? "", caption: nil,
                     created: now.addingTimeInterval(-Double(n + 1) * 5400))
        }
        func page(_ rows: [[String: Any]]) -> Reply { .json(["items": rows, "nextCursor": NSNull()]) }

        switch (method, parts.count) {
        case ("GET", 2) where parts == ["feed", "daily"]:
            return page(mine.filter { $0["published"] as? Bool != false } + friends)
        case ("GET", 3) where parts[0] == "user" && parts[1] == "daily":
            return page(parts[2] == me ? mine : friends.filter { $0["userId"] as? String == parts[2] })
        case ("GET", 3) where parts[0] == "user" && parts[1] == "photos":
            guard let hit = (mine + friends).first(where: { $0["id"] as? String == parts[2] }) else {
                return .json(["error": "写真が見つかりません"], status: 404)
            }
            return .json(hit)
        case ("PUT", 2) where parts[0] == "photos" && json["kind"] != nil:
            store.with { $0.setKind(parts[1], daily: json["kind"] as? String == Photo.dailyKind) }
            return .json(["success": true])
        default:
            return nil
        }
    }

    private static func dailyRow(_ row: [String: Any], id: String, owner: String, caption: String?, created: Date) -> [String: Any] {
        var out = asDaily(row)
        out["id"] = id
        out["userId"] = owner
        out["uploadedBy"] = owner
        out["groupId"] = nil
        out["description"] = caption
        out["createdAt"] = ServerDate.string(created)
        out["updatedAt"] = ServerDate.string(created)
        return out
    }

    /// 日常が持たない欄を落とす（サーバーと同じ）
    private static func asDaily(_ row: [String: Any]) -> [String: Any] {
        var out = row
        for key in ["title", "location", "coords", "geoApprox", "category", "tags", "spotId", "spotAuto", "inspiredBy"] { out[key] = nil }
        out["kind"] = Photo.dailyKind
        return out
    }
}
#endif
