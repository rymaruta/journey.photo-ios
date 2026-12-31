import Foundation

#if DEBUG
/// 管理画面の見本の答え（`-JPPreviewAdmin`・UI テストだけ・Debug のみ・2026-12-30）。**読む口だけ**で、
/// 非公開や削除などの書く口には答えない。写真は公開の新着の写真、通報と意見は作った文
extension PreviewBackend {

    /// 知らない口は nil（呼び手が今までの答えに回す）
    static func adminReply(parts: [String], feed: [[String: Any]], me: String, now: Date) -> Reply? {
        // 管理 API の根はユーザー API と違うので、道の終わりで見分ける
        if parts.suffix(2) == ["admin", "photos"] { return .json(adminPhotos(feed, me: me, now: now)) }
        if parts == ["user", "photos"] { return .json(ownPhotos(feed, me: me, now: now)) }
        guard parts.count == 3, parts[0] == "user", parts[1] == "admin" else { return nil }
        func at(_ hours: Double) -> [String: Any] {
            let date = now.addingTimeInterval(-hours * 3600)
            // 口の日は日本の暦
            return ["createdAt": ServerDate.string(date), "day": String(ServerDate.string(date.addingTimeInterval(9 * 3600)).prefix(10))]
        }
        switch parts[2] {
        case "reports":
            return .json(["items": [
                at(2).merging(["kind": "photo", "reason": "spam", "targetId": "preview", "note": "同じ広告が続いています"]) { $1 },
                at(30).merging(["kind": "user", "reason": "other", "targetId": "preview"]) { $1 },
            ], "next": NSNull()])
        case "feedback":
            return .json(["items": [
                at(1).merging(["id": "f1", "text": "地図の文字がもう少し大きいとうれしいです", "wantsReply": true, "platform": "iOS"]) { $1 },
                at(20).merging(["id": "f2", "text": "旅行プランが便利です", "platform": "iOS"]) { $1 },
                at(40).merging(["id": "f3", "text": "桜の季節の一覧が好きです", "platform": "iOS"]) { $1 },
            ], "next": NSNull()])
        case "ai-usage":
            let month = String(ServerDate.string(now).prefix(7))
            return .json(["generatedAt": ServerDate.string(now), "limits": ["globalMonthCapYen": 400, "userMonthCapYen": 90],
                          "thisMonth": ["month": month, "costYen": 332, "capYen": 400, "usedRatio": 0.83, "calls": 120, "days": [Any]()],
                          "lastMonth": NSNull()])
        default:
            return nil
        }
    }

    /// 自分の写真。いちばん新しい1枚は、運営が非公開にした写真（編集の画面の理由の1行を見る）
    private static func ownPhotos(_ feed: [[String: Any]], me: String, now: Date) -> [[String: Any]] {
        var mine = feed.filter { $0["userId"] as? String == me }
        guard !mine.isEmpty else { return [] }
        mine[0].merge(["published": false, "hiddenByAdmin": true, "createdAt": ServerDate.string(now)]) { $1 }
        mine[0]["groupId"] = nil
        return mine
    }

    /// 確認待ちになる写真を3枚と、自分の写真を1枚（確認待ちに入らない）、非公開の写真を2枚（運営の印あり、なし）。1枚目は長い説明とタグのある、その人の初めての投稿
    private static func adminPhotos(_ feed: [[String: Any]], me: String, now: Date) -> [[String: Any]] {
        var photos = Array(feed.filter { $0["id"] is String && $0["src"] is String }.prefix(20))
        // 1枚目は、名前からプロフィールを開けるように本物の人（自分ではない人）の写真にする
        if let other = photos.firstIndex(where: { ($0["userId"] as? String).map { $0 != me } ?? false }) { photos.swapAt(0, other) }
        return photos.prefix(6).enumerated().map { index, source in
            var row = source
            row["createdAt"] = ServerDate.string(now.addingTimeInterval(-Double(index + 1) * 3600))
            row["published"] = true
            for key in ["featured", "groupId", "audience", "uploadedBy"] { row[key] = nil }
            switch index {
            case 0:
                let owner = row["userId"] as? String
                if owner == nil || owner == me { row["userId"] = dmPeers[1].id }
                row["description"] = ["ja": Array(repeating: "朝の光が差し込むまで、橋のたもとで一時間ほど待ちました。", count: 8)]
                row["tags"] = ["朝の光", "橋", "散歩"]
            case 3:
                row["userId"] = me
            default:
                row["userId"] = dmPeers[0].id
                row["displayName"] = dmPeers[0].name
                if index > 3 { row["published"] = false }
                if index == 4 { row["hiddenByAdmin"] = true }
            }
            return row
        }
    }
}
#endif
