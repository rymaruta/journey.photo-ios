import Foundation

/// お知らせ（いいね・コメント・フォロー・ストーリー返信・新しいメダル・この写真を見て撮影）。
struct NotificationService {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    struct Page: Decodable {
        let items: [AppNotification]
        let unread: Int
        /// サーバーが数えた「`unread` のうち、メッセージの受信箱に入ったストーリーの返信（`dmConvId`）を除いた数」
        /// （2026-11-10 から）。**アプリで数え直さない**（数え方をサーバーと割らない）。欄が無い（口が古い）ときは nil
        let unreadExcludingDm: Int?

        /// ベルの未読（2026-11-10・札 #505）。受信箱に入った返信はベルに出さないので数えない。欄が無ければ `unread`
        var bellUnread: Int { max(0, unreadExcludingDm ?? unread) }

        init(items: [AppNotification], unread: Int, unreadExcludingDm: Int? = nil) {
            self.items = items
            self.unread = unread
            self.unreadExcludingDm = unreadExcludingDm
        }

        private enum CodingKeys: String, CodingKey { case items, unread, unreadExcludingDm }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = try c.decode([AppNotification].self, forKey: .items)
            unread = try c.decode(Int.self, forKey: .unread)
            unreadExcludingDm = try? c.decodeIfPresent(Int.self, forKey: .unreadExcludingDm)
        }
    }

    func fetch() async throws -> Page {
        try await api.authorized(.get, "/user/notifications", as: Page.self)
    }

    /// 既読にする。**開いたときに1回だけ**呼ぶ。
    func markRead() async throws {
        try await api.authorizedVoid(.put, "/user/notifications")
    }
}

/// 1件のお知らせ。`api-user/src/notify.ts` の型に対応する。
///
/// **知らない種類は何も出さない**——サーバーが種類を足したときに、
/// 既定の文言で嘘を出すより、出さない方がまし（Web 側の
/// `NotificationsBell` と同じ判断）。
struct AppNotification: Decodable, Identifiable, Equatable {

    enum Kind: String, Decodable {
        case like, comment, follow, storyreply, badge, inspired, storymention, storyshare, commentreply, commentmention
        // `commentmention`＝コメントで呼ばれた（@名前・2026-12-14・#901・`comments.ts`）。`photoId` はコメントの付いた写真、
        // `commentId` は呼んだコメント（押すとそのコメントへ）。写真の持ち主と返信の相手には届かない（今までの知らせ1つだけ）。
        // `storyshare`＝自分の写真をストーリーで紹介された（2026-11-11・札 #541 の ①・`stories.ts`）。`photoId`・`photoSrc` は
        // **紹介された自分の写真**（押すとそこへ）、`byId` / `byName` は紹介した人。
        // `commentreply`＝自分のコメントに返信が付いた（同 ②・`comments.ts`）。`photoId` はコメントの付いた写真（押すとそこへ）。
        // `storymention`＝ストーリーでメンションされた（2026-11-09・`notify.ts`・札 #505）。`photoId` はそのストーリーの id、
        // `byId` / `byName` は投稿者。押したら投稿者のプロフィール（ストーリーは24時間で消えるので、写真としては開かない）
        // `inspired`＝「この写真を見て撮影」（2026-10-14・`api-user/src/inspired.ts`）。だれかが**自分の写真を元に**
        // 撮った写真を公開した。`photoId`・`photoSrc` は**付けた人の新しい写真**（押すとそこへ）、
        // `sourcePhotoId` は元になった自分の写真。1枚につき1回だけ届く。
        // 🔴 **サーバーの種別（`notify.ts` の union）は `{` の直後の1行目の `case` に並べる**——Web 版との
        // 突き合わせ（`check-api-parity.py`）はそこだけを読む。別の行に置くと「アプリが知りません」と NG になる
        /// 光と天気の知らせ（Pro・前の晩 20:00 のプッシュ・2026-10-09）。**プッシュにだけ来る**——
        /// サーバーはお知らせの一覧に積まない（`lightForecast.ts` の `alertOne`）。押したら一覧
        /// 「行きたい場所の光」を開く。一覧に紛れ込んでも行の文言を持たないので描かれない
        /// （`NotificationText.line`）
        case light
    }

    /// 種類。未知の文字列は nil にする
    let kind: Kind?
    let photoId: String?
    let photoSrc: String?
    let byName: String?
    let byId: String?
    let atLocation: String?
    /// follow 通知は写真を伴わないため、リンク先のユーザーID を持つ
    let targetUserId: String?
    /// 作られた時刻（ISO8601）
    let t: String?
    let deleted: Bool?
    /// 新しいメダル（`badge`）の鍵と段。**自分の出来事**なので相手（`byId`）は持たない
    let key: String?
    let tier: Int?
    /// 「この写真を見て撮影」（`inspired`）だけ: 元になった（自分の）写真の id。
    /// 行き先には使わない（押した先は `photoId`＝付けた人の写真）
    let sourcePhotoId: String?
    /// `storyreply` だけ（2026-11-10 から）: 文字の返信（`text`）か、絵文字だけの反応（`reaction`）か
    let replyKind: String?
    /// `storyreply` だけ: 文字の返信がメッセージの**ふつうの受信箱**に入った会話。**この行はベルに出さない**
    /// （受信箱と二重になる・`NotificationsView.shown`）。リクエストの棚に入った回は付かない（ベルが唯一の知らせ）
    let dmConvId: String?
    /// `commentreply`: 返信のコメントの id（札 #541）。`comment`（2026-11-18 から・案 B4）: 付いたコメントの id。
    /// どちらも押すとそのコメントの位置で返信の欄を開く。形の崩れた値は捨てる
    let commentId: String?
    /// `comment` だけ（2026-11-18 から・案 B4）: コメントの本文の抜粋（サーバーが 80 字で切る・`commentExcerpt.ts`）。
    /// 行に「：「…」」で出す。空・空白だけは nil（古い行・消されたコメントは持たない）
    let commentText: String?

    /// メッセージの受信箱に出すので、ベルには出さない行か
    var isInMessages: Bool { kind == .storyreply && dmConvId != nil }

    /// サーバーは id を持たない。並びは安定しているので、
    /// 時刻と相手と写真の組で区別する
    var id: String {
        var parts = [t ?? "", byId ?? "", photoId ?? "", kind?.rawValue ?? ""]
        // メダルは同じ時刻に2つ届きうる（段が2つ上がった・2種類同時）ので鍵と段でも分ける
        if let key { parts += [key, tier.map(String.init) ?? ""] }
        return parts.joined(separator: "|")
    }

    private enum CodingKeys: String, CodingKey {
        case type, photoId, photoSrc, byName, byId, atLocation, targetUserId, t, deleted, key, tier, sourcePhotoId
        case replyKind, dmConvId, commentId
        case commentText = "text"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawType = try container.decodeIfPresent(String.self, forKey: .type)
        self.kind = rawType.flatMap(Kind.init(rawValue:))
        self.photoId = try container.decodeIfPresent(String.self, forKey: .photoId)
        self.photoSrc = try container.decodeIfPresent(String.self, forKey: .photoSrc)
        self.byName = try container.decodeIfPresent(String.self, forKey: .byName)
        self.byId = try container.decodeIfPresent(String.self, forKey: .byId)
        self.atLocation = try container.decodeIfPresent(String.self, forKey: .atLocation)
        self.targetUserId = try container.decodeIfPresent(String.self, forKey: .targetUserId)
        self.t = try container.decodeIfPresent(String.self, forKey: .t)
        self.deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted)
        // 段は数でも数の文字列でも読む（プッシュの中身は文字にして通す・`fromPush`）。
        // 壊れていても行は落とさない
        let rawKey: String? = try? container.decodeIfPresent(String.self, forKey: .key)
        self.key = (rawKey?.isEmpty ?? true) ? nil : rawKey
        self.tier = LenientInt.read(container, .tier)
        self.sourcePhotoId = try? container.decodeIfPresent(String.self, forKey: .sourcePhotoId)
        self.replyKind = try? container.decodeIfPresent(String.self, forKey: .replyKind)
        let conv = try? container.decodeIfPresent(String.self, forKey: .dmConvId)
        self.dmConvId = conv.flatMap { PathID.isSafe($0) ? $0 : nil }
        let comment = try? container.decodeIfPresent(String.self, forKey: .commentId)
        self.commentId = comment.flatMap { PathID.isSafe($0) ? $0 : nil }
        let text = (try? container.decodeIfPresent(String.self, forKey: .commentText))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.commentText = (text?.isEmpty ?? true) ? nil : text
    }

    // 画面の文言は `NotificationText.line(for:)`（まとめ表示と一緒に決めるため）

    /// 押されたプッシュ通知の中身から、行き先を決めるための1件を作る。
    ///
    /// サーバーは中身の最上位に `type`・`photoId`・`byId`・`targetUserId`（メダルは `key`・`tier`、
    /// この写真を見て撮影は `sourcePhotoId`）を入れて送る
    /// （`api-user/src/notify.ts` の `deliverPush`・`apns.ts` の `pushPayload`）。
    /// **お知らせの一覧と同じ復号を通す**——知らない種類は nil のまま（行き先なし）。
    /// 文字列でない値・`aps` は読まない。種類が無ければ nil（押しても一覧を開くだけ）
    static func fromPush(_ userInfo: [AnyHashable: Any]) -> AppNotification? {
        var fields: [String: String] = [:]
        for key in ["type", "photoId", "byId", "targetUserId", "key", "sourcePhotoId", "commentId"] {
            if let value = userInfo[key] as? String, !value.isEmpty { fields[key] = value }
        }
        // 段は数で届くことがある（APNs の中身の JSON）。文字にして同じ復号に通す
        if let tier = userInfo["tier"] as? Int {
            fields["tier"] = String(tier)
        } else if let tier = userInfo["tier"] as? String, !tier.isEmpty {
            fields["tier"] = tier
        }
        guard fields["type"] != nil,
              let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        return try? JSONDecoder().decode(AppNotification.self, from: data)
    }
}
