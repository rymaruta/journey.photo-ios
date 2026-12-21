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

/// 非公開・削除のあと、検索から開ける個別ページ（静的な HTML）が残るか。**言葉は前の Web の管理画面と同じ**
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
