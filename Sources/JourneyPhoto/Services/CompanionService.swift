import Foundation

/// 写真の「一緒に行った人」（2026-12-21・最高の案 21h・`api-user/src/companions.ts`）。
///
/// 付けられるのは写真の持ち主だけで、相手はおたがいにフォローしている人だけ（5人まで・サーバーが門を持つ）。
/// 相手が認めるまで、名前は持ち主と相手の2人にだけ見える（`PhotoCompanions`）
struct CompanionService {
    private let api: APIClient

    init(api: APIClient) { self.api = api }

    private func encoded(_ value: String) throws -> String { try PathID.segment(value) }

    struct Companion: Decodable, Equatable, Identifiable {
        let uid: String
        let name: String
        let username: String?
        /// `pending`（確認待ち）か `accepted`（認めた）
        let status: String
        var id: String { uid }
        var isPending: Bool { status == "pending" }
    }

    struct Listing: Decodable, Equatable {
        let companions: [Companion]
        /// 持ち主か（付け直せる）
        let canEdit: Bool
        /// 自分が付けられていれば、その状態（`pending` / `accepted`）
        let mine: String?
        /// 付けようとして門を通らなかった人数（付ける回だけ）
        let notAdded: Int?
    }

    struct Request: Decodable, Equatable, Identifiable {
        struct Owner: Decodable, Equatable {
            let uid: String
            let name: String
            let username: String?
        }
        let photoId: String
        let owner: Owner
        let title: String?
        let thumbSrc: String?
        var id: String { photoId }
        var thumbURL: URL? { thumbSrc.flatMap(URL.init(string:)) }
    }

    private struct RequestList: Decodable { let requests: [Request] }
    struct Answer: Decodable { let status: String }

    func list(photoId: String) async throws -> Listing {
        try await api.authorized(.get, "/user/photos/\(encoded(photoId))/companions", as: Listing.self)
    }

    func set(photoId: String, uids: [String]) async throws -> Listing {
        struct Body: Encodable { let uids: [String] }
        return try await api.authorized(.put, "/user/photos/\(encoded(photoId))/companions",
                                        body: Body(uids: uids.filter(PathID.isSafe)), as: Listing.self)
    }

    func answer(photoId: String, accept: Bool) async throws -> Answer {
        struct Body: Encodable { let accept: Bool }
        return try await api.authorized(.post, "/user/photos/\(encoded(photoId))/companions/answer",
                                        body: Body(accept: accept), as: Answer.self)
    }

    func requests() async throws -> [Request] {
        try await api.authorized(.get, "/user/companions/requests", as: RequestList.self).requests
    }
}
