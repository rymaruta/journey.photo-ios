import Foundation

// Linux では URLSession が別モジュールに居る（`UploadService` と同じ理由）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 日常の写真を読む口（2026-12-31 owner）。日常は、旅の一覧（`photos.json`、`GET /photos`、`GET /feed`）のどれにも入らない。
///
/// 続きの有無は `nextCursor` だけで決める（`PublicFeedService` と同じ約束）
struct DailyService: Sendable {

    /// 1回に読む枚数（サーバーの上限）
    static let pageSize = 60

    private let api: APIClient
    private let session: URLSession
    /// 写真 API の `GET /photos`（認証なし。ログインしていない人が、ある人の日常を見る口）。使うときに引く（試験は Info.plist を持たない）
    private let publicPhotosURL: @Sendable () -> URL?

    init(api: APIClient, session: URLSession = PreviewBackend.session ?? .shared,
         publicPhotosURL: @escaping @autoclosure @Sendable () -> URL? = AppConfig.livePhotosURL) {
        self.api = api
        self.session = session
        self.publicPhotosURL = publicPhotosURL
    }

    /// 自分とフォロー中の人の日常（投稿の新しい順）。ログインが要る
    func home(cursor: String?) async throws -> FeedPage {
        try await page("/feed/daily", cursor: cursor)
    }

    /// ある人の日常（その人のプロフィールの順）。ログインしていなければ、全体に公開した分だけ
    func of(userId: String, cursor: String?, signedIn: Bool) async throws -> FeedPage {
        guard signedIn else { return FeedPage(items: try await publicPhotos(of: userId), nextCursor: nil) }
        return try await page("/user/daily/\(try PathID.segment(userId))", cursor: cursor)
    }

    /// 公開の写真を1枚引く（ログインしていない人が、日常のリンクを開いたとき）。無ければ nil
    func publicPhoto(id: String) async throws -> Photo? {
        guard let base = publicPhotosURL() else { return nil }
        let (data, status) = try await read(base.appendingPathComponent(try PathID.segment(id)))
        guard status != 404 else { return nil }
        guard (200..<300).contains(status) else { throw APIError.server(status: status, message: "") }
        return try? JSONDecoder().decode(Photo.self, from: data)
    }

    private func page(_ path: String, cursor: String?) async throws -> FeedPage {
        var query = ["limit": String(Self.pageSize)]
        if let cursor { query["cursor"] = cursor }
        return Self.dailyOnly(try await api.authorized(.get, path, query: query, as: FeedPage.self))
    }

    private func publicPhotos(of userId: String) async throws -> [Photo] {
        guard let base = publicPhotosURL(), var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return [] }
        parts.queryItems = [URLQueryItem(name: "userId", value: userId), URLQueryItem(name: "kind", value: Photo.dailyKind)]
        guard let url = parts.url else { return [] }
        let (data, status) = try await read(url)
        guard (200..<300).contains(status) else { throw APIError.server(status: status, message: "") }
        let list = try JSONDecoder().decode(LenientPhotoList.self, from: data)
        return Self.dailyOnly(FeedPage(items: list.photos, nextCursor: nil)).items.filter { $0.userId == userId }
    }

    private func read(_ url: URL) async throws -> (Data, Int) {
        var request = URLRequest(url: url)
        request.timeoutInterval = APIClient.requestTimeout
        let (data, response) = try await session.cancellableData(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// **日常の行だけを取る。** `kind` を知らないサーバーは旅を返すので、旅が日常の札に並ばないように
    private static func dailyOnly(_ page: FeedPage) -> FeedPage {
        FeedPage(items: page.items.filter(\.isDaily), nextCursor: page.nextCursor)
    }
}
