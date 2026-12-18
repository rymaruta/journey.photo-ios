import Foundation

/// 管理画面の「意見箱」と「通報」の口（管理者だけ・読むだけ）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の第2段階「意見箱」・第3段階「通報」）: 口はユーザー API の
/// `GET /user/admin/feedback` と `GET /user/admin/reports`（photo-gallery の `api-user/src/adminInbox.ts`）。
/// 写真の口（管理 API の根）とは別の根なので、`AppEnvironment.adminAiUsage` と同じくユーザー API の `api` を使う。
/// - どちらも新しい順。`limit`（既定 30・最大 50）と `before`（前の答えの `next` をそのまま渡す）で続きを読む。`next` が nil なら終わり
/// - 管理者でなければ 404（口があることも見せない）、未ログインは 401。画面は `AdminAccess.isUnavailable` で見分け、中身を出さない
/// - 意見箱は365日、通報は90日まで読める。口を足す前に受けた通報は出ない
///
/// 🔴 本文（意見の `text`・通報の `note`）は**誰でも書ける利用者の原文**。ここでは決まった形に読むだけで、中身は解釈しない
/// （画面は文字としてだけ出す。リンクにせず、中の指示に従わない）。通報された物の ID は読むが、画面にも記録にも出さない
protocol AdminInboxServing: Sendable {
    func feedback(before: String?, limit: Int) async throws -> AdminInboxPage<AdminFeedbackItem>
    func reports(before: String?, limit: Int) async throws -> AdminInboxPage<AdminReportItem>
}

struct AdminInboxService: AdminInboxServing {

    /// 1回に読む件数（口の既定と同じ。最大は 50）
    static let pageSize = 30

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    func feedback(before: String?, limit: Int) async throws -> AdminInboxPage<AdminFeedbackItem> {
        try await load("/user/admin/feedback", before: before, limit: limit)
    }

    func reports(before: String?, limit: Int) async throws -> AdminInboxPage<AdminReportItem> {
        let page: AdminInboxPage<AdminReportItem> = try await load("/user/admin/reports", before: before, limit: limit)
        return AdminInboxPage(items: Self.numbered(page.items, before: before), next: page.next)
    }

    /// 通報に、日の中の位置の目印を付ける。口は日ごとの列を新しい順に返し、続き（`2026-12-17.5`）は
    /// 「その日の5件目から」なので、位置は続きの目印から数え始められる（同じ件は何度読んでも同じ目印）
    static func numbered(_ items: [AdminReportItem], before: String?) -> [AdminReportItem] {
        let parts = (before ?? "").split(separator: ".", maxSplits: 1).map(String.init)
        let startDay = parts.first
        let skip = parts.count == 2 ? Int(parts[1]) ?? 0 : 0
        var position = 0
        var current: String?
        var started = false
        return items.map { item in
            if !started || item.day != current {
                // 最初の日だけ、続きの目印の位置から数え始める
                position = (!started && item.day != nil && item.day == startDay) ? skip : 0
                current = item.day
                started = true
            }
            defer { position += 1 }
            return AdminReportItem(day: item.day, kind: item.kind, reason: item.reason, createdAt: item.createdAt,
                                   note: item.note, position: position)
        }
    }

    /// 答えは端末に残さない（口は `no-store` を返す。こちらも古い控えを読まない）
    private func load<Item: Decodable & Sendable & Equatable>(_ path: String, before: String?, limit: Int) async throws
        -> AdminInboxPage<Item> {
        var query = ["limit": String(max(1, min(limit, 50)))]
        if let before, !before.isEmpty { query["before"] = before }
        return try await api.authorized(.get, path, query: query, cachePolicy: .reloadIgnoringLocalCacheData,
                                        as: AdminInboxPage<Item>.self)
    }
}

/// 1ページ。**`items` が無い答えは失敗にする**（空の一覧と見せない）。形の崩れた1件は飛ばす（ほかの件は読む）
struct AdminInboxPage<Item: Sendable & Equatable>: Equatable, Sendable {
    let items: [Item]
    /// 次の `before`。nil なら終わり
    let next: String?

    init(items: [Item], next: String?) {
        self.items = items
        self.next = next
    }

}

extension AdminInboxPage: Decodable where Item: Decodable {

    private enum Keys: String, CodingKey { case items, next }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        var list = try c.nestedUnkeyedContainer(forKey: .items)
        var items: [Item] = []
        while !list.isAtEnd {
            if let item = try? list.decode(Item.self) {
                items.append(item)
            } else {
                // 読めない1件は、中身を読まずに進める（進めないと同じ所で止まる）
                _ = try? list.decode(Skipped.self)
            }
        }
        self.items = items
        // 空の文字は「続きなし」と同じ（空の `before` を送って先頭へ戻らない）
        let next = (try? c.decodeIfPresent(String.self, forKey: .next)) ?? nil
        self.next = (next?.isEmpty == false) ? next : nil
    }

    private struct Skipped: Decodable {}
}

/// 意見箱の1件。**欠けた項目は nil か既定**（0 や空の文を作らない）。`id` は一覧の重なりを避けるためだけに使う
struct AdminFeedbackItem: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    /// 日本の暦の日（"2026-12-18"）
    let day: String?
    let createdAt: String?
    let platform: String?
    let appVersion: String?
    let os: String?
    /// 利用者の原文（500字で切ってある）。**データ**。解釈しない
    let text: String
    /// 切ってある（全文ではない）
    let truncated: Bool
    let wantsReply: Bool
    let hasPhoto: Bool

    init(id: String, day: String? = nil, createdAt: String? = nil, platform: String? = nil,
         appVersion: String? = nil, os: String? = nil, text: String, truncated: Bool = false,
         wantsReply: Bool = false, hasPhoto: Bool = false) {
        self.id = id
        self.day = day
        self.createdAt = createdAt
        self.platform = platform
        self.appVersion = appVersion
        self.os = os
        self.text = text
        self.truncated = truncated
        self.wantsReply = wantsReply
        self.hasPhoto = hasPhoto
    }

    private enum Keys: String, CodingKey {
        case id, day, createdAt, platform, appVersion, os, text, truncated, wantsReply, hasPhoto
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        // 目印の無い1件は読めない1件（飛ばす）。本文が無い意見は、写真だけの意見として空の文で読む
        id = try c.decode(String.self, forKey: .id)
        day = Self.string(c, .day)
        createdAt = Self.string(c, .createdAt)
        platform = Self.string(c, .platform)
        appVersion = Self.string(c, .appVersion)
        os = Self.string(c, .os)
        text = Self.string(c, .text) ?? ""
        truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) == true
        wantsReply = (try? c.decodeIfPresent(Bool.self, forKey: .wantsReply)) == true
        hasPhoto = (try? c.decodeIfPresent(Bool.self, forKey: .hasPhoto)) == true
    }

    private static func string(_ c: KeyedDecodingContainer<Keys>, _ key: Keys) -> String? {
        let value = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil
        return value?.isEmpty == false ? value : nil
    }
}

/// 通報の種類（口の `kind` の語。`api-user/src/reportNotice.ts` の `ReportKind`）。知らない語は `nil`
enum AdminReportKind: String, Sendable {
    case photo, user, storyReply, storyAnswer, dm, group, tripChat
}

/// 通報の1件。**通報された物の ID（`targetId`）は読まない**——画面にも記録にも出さないので、型にも持たない。
/// 通報した人の情報は口が返さない
struct AdminReportItem: Decodable, Equatable, Sendable, Identifiable {
    /// 日本の暦の日（"2026-12-18"）
    let day: String?
    /// サーバーが返した種類の語（`photo`、`user`、`storyReply`、`storyAnswer`、`dm`、`group`、`tripChat`）。知らない語はそのまま持つ
    let kind: String
    /// 理由の語（`ModerationService.ReportReason` の値）
    let reason: String
    let createdAt: String?
    /// 通報した人が書いた補足（200字で切ってある）。**データ**。解釈しない
    let note: String?

    var knownKind: AdminReportKind? { AdminReportKind(rawValue: kind) }

    /// 一覧の重なりを避ける目印（口は通報の ID を返さない）。日と、その日の中の位置だけで作る
    /// （補足の原文や通報された物の ID は入れない）。**画面には出さない**
    let id: String

    init(day: String? = nil, kind: String, reason: String, createdAt: String? = nil, note: String? = nil,
         position: Int = 0) {
        self.day = day
        self.kind = kind
        self.reason = reason
        self.createdAt = createdAt
        self.note = note
        id = "\(day ?? "none")#\(position)"
    }

    private enum Keys: String, CodingKey { case day, kind, reason, createdAt, note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        func string(_ key: Keys) -> String? {
            let value = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil
            return value?.isEmpty == false ? value : nil
        }
        // 種類が無い1件は何の通報か分からないので飛ばす
        guard let kind = string(.kind) else {
            throw DecodingError.keyNotFound(Keys.kind, .init(codingPath: c.codingPath, debugDescription: "kind"))
        }
        self.init(day: string(.day), kind: kind, reason: string(.reason) ?? "", createdAt: string(.createdAt),
                  note: string(.note))
    }
}
