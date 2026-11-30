import Foundation

/// 複数枚のストーリー（モック4-5 のメディアストリップ）の並びの計算。
///
/// **画面から出しておく。** `Shims/` の模型では `View` の中を動かせないので、
/// ここに置いたぶんだけが Linux の `swift test` で確かめられる。
enum StoryQueue {

    /// 一度に出せる枚数。**サーバーの1日の上限（20本・`STORY_DAILY_LIMIT`）を
    /// 1回で使い切らせない。**
    static let maxShots = 10

    /// 1枚外したあと、どれを編集するか。
    ///
    /// 🔴 **ずらさないと、外した瞬間に別の写真の文字を触ることになる。**
    /// 3枚のうち1番目（添字0）を外すと、それまで2番目だったものが
    /// 添字0に降りてくる——`current` が1のままだと、画面に出ている絵と
    /// 触っている文字が1つずれる。
    ///
    /// - Parameters:
    ///   - removed: 外した位置
    ///   - current: いま編集していた位置
    ///   - count: **外したあとの**枚数
    static func currentAfterRemoving(_ removed: Int, current: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        if removed < current { return current - 1 }
        if current >= count { return count - 1 }
        return current
    }

    /// 1枚を `from` から `to` へ移したあと、どれを編集するか（owner の「自由度が低い」・
    /// 2026-09-29 で並べ替えを足した）。**編集していた写真を追いかける**——添字のままだと、
    /// 移した瞬間に画面の絵と触っている文字がずれる（外すときと同じ理由）
    static func currentAfterMoving(from: Int, to: Int, current: Int) -> Int {
        if current == from { return to }
        if from < current && to >= current { return current - 1 }
        if from > current && to <= current { return current + 1 }
        return current
    }

    /// 途中で失敗したあと、出せたぶんを並びから外す。**id で外す**——
    /// 送っている間に並びが変わると、数で先頭から外す形は範囲外で落ちる
    static func dropPosted<Item: Identifiable>(_ items: [Item], posted: Set<Item.ID>) -> [Item] {
        items.filter { !posted.contains($0.id) }
    }

    /// 同じ撮影地として座標を送ってよい、基準の写真からの距離（km）
    static let sameSpotKm = 10.0

    /// まとめて出すときに**写真ごとに送る座標**（並びは `coords` と同じ）。
    ///
    /// 撮影地の名前は全部の写真で1つなので、**`sameSpotKm` 以内の仲間がいちばん多い写真**
    /// （多数派・同数なら前の写真）を基準にし、**基準から遠い写真だけ送らない**——同じ地名で
    /// 別の街に札が立つのを防ぐ。最初の写真を基準にすると、1枚目だけ別の街で撮った並びでは
    /// 残りの全部が消えた。近い写真は自分の座標のまま（1つにそろえると、約1kmの丸めの境目を
    /// またいだだけで全部消えた）。
    ///
    /// **GPS の無い写真には付けない**——その写真の本当の位置ではない。ストーリーはこの座標を
    /// （撮影地の名前があるときだけ）保存し、残す操作（`storyKeep`）はそれを写真の `coords`（地図のピン）へ写す。
    /// 撮影時の GPS 由来として扱うので `geoApprox`（地名から引いたおおよその位置）も立たない
    static func coordsToSend(_ coords: [Photo.Coords?]) -> [Photo.Coords?] {
        guard let base = baseCoords(coords) else { return coords.map { _ in nil } }
        return coords.map { c in
            guard let c, isNear(base, c) else { return nil }
            return c
        }
    }

    /// 基準の写真の座標（`sameSpotKm` 以内の仲間がいちばん多い写真・同数なら前の写真）。
    /// GPS の写真が1枚も無ければ nil。撮影地の候補（`StorySpotSuggestion`）も同じ基準から探す
    static func baseCoords(_ coords: [Photo.Coords?]) -> Photo.Coords? {
        let known = coords.compactMap { $0 }
        // 仲間の数が同じなら前の写真（多いときだけ替える）
        var base: Photo.Coords?
        var baseCount = 0
        for c in known {
            let count = known.filter { isNear(c, $0) }.count
            if count > baseCount { base = c; baseCount = count }
        }
        return base
    }

    private static func isNear(_ a: Photo.Coords, _ b: Photo.Coords) -> Bool {
        TravelDistance.kilometers(from: a, to: b) <= sameSpotKm
    }

    /// あと何枚足せるか。**上限に達していたら 0**
    static func remaining(_ count: Int) -> Int { max(0, maxShots - count) }

    /// 途中で失敗したときの知らせ。
    ///
    /// **「何本出て、何本残ったか」を言う。** 「投稿できませんでした」だけだと、
    /// 出たぶんが在ることが伝わらず、押し直して二重に出すことになる。
    /// 数え方はストーリーの「本」（`stoppedMessage`・`discardNote` と同じ・2026-11-30）
    static func partialFailure(posted: Int, total: Int, reason: String) -> String {
        if posted == 0 { return reason }
        return L("\(posted)本は出せましたが、残り\(total - posted)本は出せませんでした（\(reason)）",
                 "Posted \(posted), but \(total - posted) failed (\(reason))")
    }

    // MARK: - 輪から送信をやめる・送れなかった残りを消す（2026-11-30）

    /// 送っている間に自分の輪を押したときの確かめ（写真の投稿の「送信をやめる」と同じ形・`StoriesRow`）
    static var sendingTitle: String { L("ストーリーを送っています", "Sending your story") }
    static var stopSendingTitle: String { L("送信をやめる", "Stop sending") }
    static var stopSendingMessage: String {
        L("いま送っている1本のあと、残りは送りません。送れていない分は残ります",
          "The story being sent now will finish. The rest won't be sent and will be kept.")
    }

    /// 本人が送信をやめたときの知らせ（輪の確かめに出す）
    static func stoppedMessage(posted: Int, total: Int) -> String {
        let reason = L("送信をやめました", "Stopped sending")
        if posted == 0 { return reason }
        return L("\(posted)本は出しました。残り\(total - posted)本は送っていません（\(reason)）",
                 "Posted \(posted). The other \(total - posted) weren't sent (\(reason))")
    }

    /// 送れなかった残りを消すボタン。**何が消えるかを言う**（前は「やめる」「送るのをやめる」で、残りを残す
    /// 「送信をやめる」と見分けにくかった・2026-11-30 確かめ役の指摘）
    static var discardTitle: String { L("送れていない分を削除", "Delete unsent") }

    /// 送れなかった確かめの説明に足す一文。**押すと何本消えるかを言う**
    static func discardNote(remaining: Int) -> String {
        let n = max(1, remaining)
        return L("削除すると、送れていない\(n)本は消えます",
                 n == 1 ? "Deleting removes the 1 unsent story"
                        : "Deleting removes the \(n) unsent stories")
    }
}
