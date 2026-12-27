import Foundation

/// **会話の箱（`DMOutbox`）の、端末のファイル**（2026-12-22）。アプリが終了しても、送れなかった1通を開き直したときに戻す。
///
/// - 置き場は Application Support の `dm-outbox/<利用者の ID の16進>.json`。人ごとに分け、**今の人のファイルしか読まない**。
///   意見箱の控え（`FeedbackOutbox`）・送信待ちのストーリー（`StoryUploadCenter`）と同じ場所で、バックアップの扱いも同じ
/// - 残すのは30日まで・会話ごとに20件まで（`FeedbackOutbox` と同じ数）。あふれたら古い順に消す
/// - 写真は投稿の番号と札だけ（会話で送るのは写真の引用で、画像そのものは無い）
/// - 送っている途中で終了した1通は「送れませんでした」で戻す。届いていたかは分からないが、鍵（`clientId`）が同じなので
///   送り直しても二重に届かない（`dm.ts` の `stored`・`groups.ts` の `prior`）
@MainActor
struct DMOutboxStore {
    typealias Boxes = [TypingDrafts.Place: [DMOutgoing]]

    nonisolated static let maxAge = FeedbackOutbox.maxAge
    nonisolated static let maxPerPlace = FeedbackOutbox.maxCount

    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? Self.defaultRoot
    }

    static var defaultRoot: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("dm-outbox", isDirectory: true)
    }

    private func fileURL(for userId: String) -> URL {
        root.appendingPathComponent(OfflineTripStore.hex(userId) + ".json")
    }

    /// その人の箱を読む。**在るのに読めなかったら投げる**（端末のロックを一度も解いていないとき。空と取り違えて上書きしない）。
    /// 壊れていて中身を読めないファイルは空として始める
    func load(for userId: String, now: Date = Date()) throws -> Boxes {
        let url = fileURL(for: userId)
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [:] }
        var boxes: Boxes = [:]
        for row in rows {
            guard let place = row.place else { continue }
            boxes[place, default: []].append(row.outgoing)
        }
        return Self.trimmed(boxes, now: now)
    }

    /// その人の箱を書く。残す物が無ければファイルを消す
    func save(_ boxes: Boxes, for userId: String) {
        let rows = boxes.flatMap { place, items in items.compactMap { Row(place: place, item: $0) } }
        let url = fileURL(for: userId)
        guard !rows.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(rows)
            // 画面を閉じたまま、通知から書いた返信も残す（`PassStore.save` と同じ守り方）
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: .atomic)
            #endif
        } catch {
            // 書けなくても送信は続ける（開いている間の箱は生きている）
            DevLog.print("[dm-outbox] 書けませんでした: \((error as NSError).domain) \((error as NSError).code)")
        }
    }

    /// その人の分を消す（退会・`AccountLocalData.remove`）
    func removeData(for userId: String) {
        try? FileManager.default.removeItem(at: fileURL(for: userId))
    }

    /// 全部を消す（本人が押したログアウト）。`keeping` があれば、その人の分だけ残す（別の人が入った）
    func removeAll(keeping userId: String? = nil) {
        let kept = userId.map { fileURL(for: $0).lastPathComponent }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] where name != kept {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(name))
        }
    }

    /// 古すぎる・多すぎる通を外す。**送っている途中の1通は外さない**
    static func trimmed(_ boxes: Boxes, now: Date = Date()) -> Boxes {
        boxes.compactMapValues { items in
            var kept = items.filter { $0.phase == .sending || now.timeIntervalSince($0.createdAt) <= maxAge }
            var over = kept.count - maxPerPlace
            kept.removeAll { item in
                guard over > 0, item.phase != .sending else { return false }
                over -= 1
                return true
            }
            return kept.isEmpty ? nil : kept
        }
    }

    /// ファイルの1行（1通）
    private struct Row: Codable {
        /// 会話の種類（1対1 `dm`・グループ `group`）と、その ID
        let kind: String
        let id: String
        let clientId: String
        let text: String
        let createdAt: Date
        /// 送れなかった訳。nil は送っている途中だった
        let reason: String?
        let attached: Bool
        let photo: DMPhotoQuote?
        /// 旅行プランの札（2026-12-25 札 #877）。前の版が書いた行には無い（nil）
        let plan: DMTripPlanQuote?

        init?(place: TypingDrafts.Place, item: DMOutgoing) {
            switch place {
            case .dm(let id): (kind, self.id) = ("dm", id)
            case .group(let id): (kind, self.id) = ("group", id)
            case .story, .comment, .commentReply, .trip, .photoTalk: return nil
            }
            clientId = item.clientId
            text = item.text
            createdAt = item.createdAt
            if case .failed(let why) = item.phase { reason = why } else { reason = nil }
            attached = item.attached
            photo = item.photo
            plan = item.plan
        }

        var place: TypingDrafts.Place? {
            switch kind {
            case "dm": return .dm(id)
            case "group": return .group(id)
            default: return nil
            }
        }

        var outgoing: DMOutgoing {
            DMOutgoing(clientId: clientId, text: text, createdAt: createdAt,
                       phase: .failed(reason ?? DMText.sendFailed), attached: attached, photo: photo, plan: plan)
        }
    }
}
