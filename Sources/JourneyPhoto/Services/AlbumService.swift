import Foundation

/// アルバム（招待リンクで人を呼べる、写真のまとまり）。
struct AlbumService {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    /// パスに入れる ID。**英数字・`-`・`_` 以外は要求を出さずに失敗にする**（`PathID`）
    private func encoded(_ value: String) throws -> String {
        try PathID.segment(value)
    }

    private struct AlbumList: Decodable { let albums: [Album] }
    private struct CreatedAlbum: Decodable { let album: Album }

    func list() async throws -> [Album] {
        try await api.authorized(.get, "/albums", as: AlbumList.self).albums
    }

    func create(title: String) async throws -> Album {
        struct Body: Encodable { let title: String }
        return try await api.authorized(
            .post, "/albums", body: Body(title: title), as: CreatedAlbum.self
        ).album
    }

    private struct Renamed: Decodable { let title: String? }

    /// 名前を変える。**サーバーが直した名前を返す**——60字
    /// （`invite.ts` の `ALBUM_TITLE_MAX`）で切られ、制御文字も落ちるので、
    /// 送った文字をそのまま画面に出すと次の読み込みで戻って見える。
    @discardableResult
    func rename(id: String, title: String) async throws -> String {
        struct Body: Encodable { let title: String }
        let result = try await api.authorized(
            .patch, "/albums/\(encoded(id))", body: Body(title: title), as: Renamed.self
        )
        return result.title ?? title
    }

    func delete(id: String) async throws {
        try await api.authorizedVoid(.delete, "/albums/\(encoded(id))")
    }

    struct Invite: Decodable, Equatable {
        let token: String
        let expiresAt: String?
    }

    /// 招待リンクを作る（すでにあれば作り直す）。
    func createInvite(albumId: String) async throws -> Invite {
        try await api.authorized(.post, "/albums/\(encoded(albumId))/invite", as: Invite.self)
    }

    /// 招待リンクを取り消す。**押した瞬間に効く**（サーバーは no-store で返す）。
    func revokeInvite(albumId: String) async throws {
        try await api.authorizedVoid(.delete, "/albums/\(encoded(albumId))/invite")
    }

    /// 自分が作ったアルバムの中の1頁
    struct OwnPage: Decodable {
        let album: Album
        let photos: [Photo]
        /// 続きの頁の位置（写真の id・無ければ最後の頁）
        let next: String?
    }

    /// 自分が作ったアルバムの中を見る（持ち主だけ・招待リンクは要らない。2026-12-27・札 #1099）。
    /// 写真は、見る人に今見せてよいものだけ（サーバーが決める）。`before` は前の答えの `next`
    func own(id: String, before: String? = nil) async throws -> OwnPage {
        try await api.authorized(.get, "/albums/\(encoded(id))",
                                 query: before.map { ["before": $0] } ?? [:], as: OwnPage.self)
    }

    struct InvitePreview: Decodable {
        let album: Album
        let photos: [Photo]
    }

    /// 招待の中身を見る（未認証で読める）。
    func invite(token: String) async throws -> InvitePreview {
        try await api.anonymous(.get, "/invites/\(encoded(token))", as: InvitePreview.self)
    }

    struct JoinResult: Decodable {
        let albumId: String
        let joined: Bool
        let already: Bool?
    }

    func join(token: String) async throws -> JoinResult {
        try await api.authorized(.post, "/invites/\(encoded(token))/join", as: JoinResult.self)
    }
}

struct Album: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let createdAt: String?
    let memberCount: Int?
    let inviteToken: String?
    let inviteExpiresAt: String?

    /// **枚数は持たない。** サーバーが返さないため（`photoIds` は消された
    /// 写真の ID を持ち続けるので、数えると嘘になる）。
    var members: Int { memberCount ?? 1 }
}
