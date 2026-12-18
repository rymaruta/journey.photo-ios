import Foundation

/// 管理画面の写真の口（管理者だけ）。**管理 API（photo-gallery の `api/`・`JPApiBaseURL`）**を叩く。
///
/// 2026-12-18 判断: 写真の確認・非公開・おすすめ・削除は、ユーザー API（`api-user`）ではなく管理 API の口を使う。
/// - `GET /admin/photos`: 下書きも含む全部の写真（`api/src/photos.ts` の `getPhotosForAdmin`）。
///   **ページに分けず、1回で全件を返す**（DynamoDB を最後まで読んで新しい順）。件数の上限も無い
/// - `PUT /photos/{id}`: `published`（真偽）と `featured`（真偽・管理者だけが書ける）
///   （`api/src/photosMutate.ts` の `pickEditableFields`）。ユーザー API の同じ道は持ち主だけで、
///   `featured` も受け取らないので使わない
/// - `DELETE /photos/{id}`: 画像の実体も消える。元に戻せない
///
/// 権限の判断はサーバー（`isAdmin`・Cognito の `admin` の群）。アプリの `AuthStore.isAdmin` は行を出すかどうかだけ。
/// 管理者でないと 403（トップの大きな写真の口は 404）。画面は `AdminAccess.isUnavailable` で見分け、中身を出さない
protocol AdminPhotoServing: Sendable {
    func list() async throws -> AdminPhotoBook
    /// 書く口は、サイトの個別ページがどうなったか（`staticStale`・`staticOutdated`）を返す
    @discardableResult func setPublished(_ id: String, _ published: Bool) async throws -> AdminStaticPage
    @discardableResult func setFeatured(_ id: String, _ featured: Bool) async throws -> AdminStaticPage
    @discardableResult func delete(_ id: String) async throws -> AdminStaticPage
}

/// 非公開・削除のあと、検索から開ける個別ページ（静的な HTML）が残るか。**言葉は Web の管理画面と同じ**
/// （photo-gallery の `lib/utils/staticPage.ts`）。サーバーが作り直しを頼めなかったときだけ印が付く
enum AdminStaticPage: Equatable {
    case fresh
    /// 隠した・消したのに、ページがまだ取れる（`staticStale`）
    case pending
    /// 公開のままだが、消した項目がまだ出ている（`staticOutdated`）
    case outdated

    init(response data: Data) {
        struct Marks: Decodable { let staticStale: Bool?; let staticOutdated: Bool? }
        let marks = try? JSONDecoder().decode(Marks.self, from: data)
        self = marks?.staticStale == true ? .pending : (marks?.staticOutdated == true ? .outdated : .fresh)
    }

    /// 知らせの文。印が立っているときだけ一文を足す（「必ず残る」とは言わない）
    func notice(_ message: String) -> String {
        switch self {
        case .fresh: return message
        case .outdated:
            return L("\(message)。消した内容は、検索から開けるページに次のサイト更新まで残ることがあります",
                     "\(message). What you removed may still show on the photo's own page until the next site update.")
        case .pending:
            return L("\(message)。検索から開ける個別ページは、次のサイト更新まで残ることがあります",
                     "\(message). The photo's own page may stay reachable until the next site update.")
        }
    }
}

struct AdminPhotoService: AdminPhotoServing {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    /// 全部の写真（下書きを含む）。**1行ずつ緩く読む**（`LenientPhotoList`）。
    /// 1行も読めなかったら失敗にする（空の一覧を「写真がありません」と見せない）
    func list() async throws -> AdminPhotoBook {
        let list = try await api.authorized(.get, "/admin/photos", cachePolicy: .reloadIgnoringLocalCacheData,
                                            as: LenientPhotoList.self)
        if list.photos.isEmpty && list.dropped > 0 {
            throw APIError.decoding("/admin/photos: 写真の行を1件も読めませんでした")
        }
        return AdminPhotoBook(photos: list.photos, dropped: list.dropped)
    }

    func setPublished(_ id: String, _ published: Bool) async throws -> AdminStaticPage {
        AdminStaticPage(response: try await api.authorizedVoid(.put, "/photos/\(try PathID.segment(id))",
                                                               body: Patch(published: published, featured: nil)))
    }

    func setFeatured(_ id: String, _ featured: Bool) async throws -> AdminStaticPage {
        AdminStaticPage(response: try await api.authorizedVoid(.put, "/photos/\(try PathID.segment(id))",
                                                               body: Patch(published: nil, featured: featured)))
    }

    /// 消す。**404（もう無い）は消せたのと同じ**（ほかの端末や Web で先に消した回）
    func delete(_ id: String) async throws -> AdminStaticPage {
        do {
            return AdminStaticPage(response: try await api.authorizedVoid(.delete, "/photos/\(try PathID.segment(id))"))
        } catch where SocialService.isNotFound(error) {
            return .fresh
        }
    }

    /// 送る本文。**送る項目だけ載せる**（nil はキーごと落ちる＝サーバーは触らない）
    struct Patch: Encodable, Equatable {
        let published: Bool?
        let featured: Bool?
    }
}

/// 管理画面の写真の一覧。サーバーの並び（新しい順）のまま持つ
struct AdminPhotoBook: Equatable {
    var rows: [AdminPhotoRow]
    /// 形が読めず落とした行の数（黙って捨てない）
    let dropped: Int

    init(photos: [Photo], dropped: Int = 0) {
        // サーバーは新しい順で返すが、決まりごとにしない。ISO 8601 は文字の順が時刻の順
        self.rows = photos.map(AdminPhotoRow.init).sorted { ($0.photo.createdAt ?? "") > ($1.photo.createdAt ?? "") }
        self.dropped = dropped
    }

    func rows(for filter: AdminPhotoFilter) -> [AdminPhotoRow] { rows.filter { filter.matches($0) } }
    func count(for filter: AdminPhotoFilter) -> Int { rows.reduce(0) { $0 + (filter.matches($1) ? 1 : 0) } }

    /// 管理トップの4つの数。**今日**は端末の暦の日（`calendar`）で数える
    func summary(now: Date = Date(), calendar: Calendar = .current) -> AdminSummary {
        let today = rows.filter { row in
            guard row.isPublic, let iso = row.photo.createdAt, let date = ServerDate.parse(iso) else { return false }
            return calendar.isDate(date, inSameDayAs: now)
        }
        return AdminSummary(published: count(for: .latest), today: today.count,
                            drafts: count(for: .drafts), featured: count(for: .featured))
    }

    mutating func update(_ id: String, _ change: (inout AdminPhotoRow) -> Void) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        change(&rows[index])
    }

    mutating func remove(_ id: String) { rows.removeAll { $0.id == id } }
}

/// 一覧の1行。**公開の状態とおすすめは、操作のあとにその場で書き換える**（`Photo` は読むだけの型）。
/// 全件の読み直しは、テーブルを最後まで読むので重い
struct AdminPhotoRow: Identifiable, Equatable {
    let photo: Photo
    var published: Bool
    var featured: Bool

    init(_ photo: Photo) {
        self.photo = photo
        self.published = photo.published != false
        self.featured = photo.featured == true
    }

    var id: String { photo.id }

    /// 公開範囲を絞った写真（フォロワーだけ・親しい友達だけ）。**管理画面の一覧には出さない**
    var isRestricted: Bool { !(photo.audience ?? "").isEmpty }
    /// みんなに公開されている写真（下書きでも、範囲を絞った写真でもない）
    var isPublic: Bool { published && !isRestricted }
}

/// 一覧の絞り込み（写真の確認の3つの札）
enum AdminPhotoFilter: CaseIterable, Equatable {
    case latest, drafts, featured

    var title: String {
        switch self {
        case .latest: return L("新着", "Latest")
        case .drafts: return L("下書き", "Drafts")
        case .featured: return L("おすすめ", "Featured")
        }
    }

    /// 札ごとの「空」の文
    var emptyText: String {
        switch self {
        case .latest: return L("公開の写真はまだありません", "No public photos yet")
        case .drafts: return L("下書きはありません", "No drafts")
        case .featured: return L("おすすめに出している写真はありません", "No featured photos")
        }
    }

    /// 新着は公開の写真、下書きは持ち主が非公開にしている写真、おすすめは公開で印のある写真。
    /// **公開範囲を絞った写真はどこにも出さない**（フォロワーや親しい友達にだけ見せている写真を、運営の一覧に並べない）
    func matches(_ row: AdminPhotoRow) -> Bool {
        switch self {
        case .latest: return row.isPublic
        case .drafts: return !row.published && !row.isRestricted
        case .featured: return row.isPublic && row.featured
        }
    }
}

/// 管理トップの4つの数
struct AdminSummary: Equatable {
    let published: Int
    let today: Int
    let drafts: Int
    let featured: Int
}

/// 管理画面を使えない答え（権限が無い）の見分け。**サーバーが決める**——アプリは出し分けをしない
enum AdminAccess {

    /// 管理者でないときの答え: 写真の口は 403、トップの大きな写真の口は 404（口があることも見せない）
    static func isUnavailable(_ error: Error) -> Bool {
        guard case .server(let status, _)? = error as? APIError else { return false }
        return status == 403 || status == 404
    }

    /// 失敗の文。**サーバーの本文は出さない**（固定の文だけ）。圏外とログイン切れは、直し方が違うのでそれぞれの文
    static func failureMessage(_ error: Error) -> String {
        if let api = error as? APIError {
            switch api {
            case .unreachable, .notAuthenticated: return api.localizedDescription
            case .server(401, _): return api.localizedDescription
            default: break
            }
        }
        return L("うまくいきませんでした。もう一度お試しください", "That didn't work. Please try again.")
    }

    /// 権限が無いときに画面へ出す文。**サーバーの文は出さない**（中身のヒントを出さない）
    static var unavailableTitle: String { L("この機能は使えません", "This feature isn't available") }
    static var unavailableMessage: String {
        L("この機能を使える権限がありません。", "You don't have permission to use this feature.")
    }
}
