import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// `APIClient` の振る舞いを**実際に走らせて**確かめる。
///
/// 通信は `URLProtocol` で差し替える。ここで見たいのは HTTP の組み立てと
/// エラーの振り分けで、ネットワークそのものではない。
final class APIClientTests: XCTestCase {

    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func client(token: String?) -> APIClient {
        APIClient(
            baseURL: URL(string: "https://api.example.test")!,
            tokenProvider: StubTokenProvider(token: token),
            session: session
        )
    }

    private struct Payload: Decodable, Equatable { let ok: Bool }

    /// **送るのは ID トークン。** `Bearer` を付けて `Authorization` に載せる。
    func testSendsBearerIdToken() async throws {
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        _ = try await client(token: "ID-TOKEN").authorized(.get, "/user/profile", as: Payload.self)
        XCTAssertEqual(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer ID-TOKEN")
    }

    /// 🔴 **退会だけは待ち時間を延ばす。** サーバーは写真の多い人で最長およそ23秒
    /// 掛かり、一律の20秒で切ると「失敗」と出たのにデータは消えていた。
    /// ほかの口は今までどおり延ばさない
    func testAccountDeletionWaitsLongerThanOtherCalls() async throws {
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        let api = client(token: "ID-TOKEN")
        try await AccountService(api: api).deleteAccount()
        XCTAssertEqual(StubProtocol.lastRequest?.httpMethod, "DELETE")
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/user/account")
        XCTAssertEqual(StubProtocol.lastRequest?.timeoutInterval ?? 0, 35, accuracy: 0.001)
        XCTAssertGreaterThan(AccountService.deleteTimeout, APIClient.requestTimeout)

        _ = try await api.authorizedVoid(.get, "/user/profile")
        XCTAssertNotEqual(StubProtocol.lastRequest?.timeoutInterval ?? 0, 35, "ほかの口まで延ばしている")
    }

    /// 認証が要る呼び出しで、トークンが無ければ**通信しない**。
    func testDoesNotCallServerWhenSignedOut() async {
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        do {
            _ = try await client(token: nil).authorized(.get, "/user/profile", as: Payload.self)
            XCTFail("投げるはず")
        } catch {
            XCTAssertEqual(error as? APIError, .notAuthenticated)
        }
        XCTAssertNil(StubProtocol.lastRequest, "未ログインなのに要求を投げている")
    }

    /// 認証不要の呼び出しには `Authorization` を付けない。
    func testAnonymousRequestHasNoAuthorization() async throws {
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        _ = try await client(token: "ID-TOKEN").anonymous(.get, "/users/search", as: Payload.self)
        XCTAssertNil(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"))
    }

    /// **エラー本文の日本語をそのまま画面に出せること。**
    /// api-user の `jsonError` は `{ "error": "..." }` を返す。
    func testServerErrorCarriesJapaneseMessage() async {
        StubProtocol.respond(status: 400, body: #"{"error":"理由を選んでください"}"#)
        do {
            _ = try await client(token: "t").authorized(.post, "/photos/1/report", as: Payload.self)
            XCTFail("投げるはず")
        } catch {
            XCTAssertEqual(error as? APIError, .server(status: 400, message: "理由を選んでください"))
            XCTAssertEqual((error as? APIError)?.errorDescription, "理由を選んでください")
        }
    }

    /// **「通信できなかった」と「ログインしていない」を混ぜない。**
    func testNetworkFailureIsUnreachableNotAuthError() async {
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        do {
            _ = try await client(token: "t").authorized(.get, "/user/profile", as: Payload.self)
            XCTFail("投げるはず")
        } catch {
            XCTAssertEqual(error as? APIError, .unreachable)
        }
    }

    /// クエリは並べ替えて付ける（同じ要求が毎回同じ URL になる）。
    func testQueryIsAppended() async throws {
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        _ = try await client(token: nil).anonymous(
            .get, "/users/search", query: ["q": "パリ"], as: Payload.self
        )
        let url = try XCTUnwrap(StubProtocol.lastRequest?.url)
        XCTAssertEqual(url.path, "/users/search")
        XCTAssertTrue(url.query?.contains("q=") == true, "クエリが付いていない: \(url)")
    }

    /// 本文のある呼び出しは JSON で送る。**nil の項目は載せない**
    /// （api-user は「未指定＝触らない」と読む）。
    func testEncodesBodyAndOmitsNil() async throws {
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        var patch = ProfilePatch()
        patch.displayName = "たろう"
        _ = try await client(token: "t").authorizedVoid(.put, "/user/profile", body: patch)

        let body = try XCTUnwrap(StubProtocol.lastBody)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["displayName"] as? String, "たろう")
        XCTAssertNil(json["bio"], "未指定の項目を送っている（サーバーが上書きしてしまう）")
        XCTAssertEqual(
            StubProtocol.lastRequest?.value(forHTTPHeaderField: "Content-Type"),
            "application/json"
        )
    }
}

// MARK: - 差し替え用

struct StubTokenProvider: TokenProviding {
    let token: String?
    func idToken() async throws -> String? { token }
}

/// 応答を決め打ちで返す `URLProtocol`。
final class StubProtocol: URLProtocol {

    nonisolated(unsafe) private static var status = 200
    nonisolated(unsafe) private static var body = Data()
    nonisolated(unsafe) private static var error: Error?
    nonisolated(unsafe) private static var _lastRequest: URLRequest?
    /// `URLProtocol` は `httpBody` を落とすことがあるので、
    /// `httpBodyStream` から読み直して覚えておく
    nonisolated(unsafe) private static var _lastBody: Data?
    /// 本文を届いた順に全部。**同じ口を何度も叩く流れ**（1件ずつ送る同期）で、どれを送ったかを見る
    nonisolated(unsafe) private static var _bodies: [Data] = []
    /// 何回叩かれたか。**二度押しを止められているか**を見るのに使う
    nonisolated(unsafe) private static var _requestCount = 0
    /// 叩かれた順の「メソッド パス」。**2手の流れの順番**を見るのに使う
    nonisolated(unsafe) private static var _requests: [String] = []
    /// 順番に返す応答。**使い切ったら最後のものを返し続ける**
    /// （「断られてから引き直す」のような2手の流れを書くのに要る）
    nonisolated(unsafe) private static var queue: [(Int, Data)] = []
    /// 道ごとの応答。**1つの試験で2つの口を叩き分ける**のに要る
    /// （公開プロフィールと公開一覧は別の入れ物から来る）。
    /// 空のときは今までどおり `status`/`body`/`queue` だけで返す
    nonisolated(unsafe) private static var routes: [(path: String, status: Int, body: Data, delay: TimeInterval)] = []
    /// 応答に付ける種別（`Content-Type`）。**既定は付けない**——本物の
    /// 応答を写しているのは「キャプティブポータルが 200 で HTML を返す」
    /// 経路だけで、そこを試すときにだけ指定する
    nonisolated(unsafe) private static var contentType: String?
    /// 応答に足す見出し（`ETag` など）。**既定は無し**。条件付きの取得
    /// （`ConditionalGetTests`）を試すときにだけ入れる
    nonisolated(unsafe) private static var _responseHeaders: [String: String] = [:]
    /// 届いた要求を全部（見出しを見るため）
    nonisolated(unsafe) private static var _allRequests: [URLRequest] = []

    /// 🔴 **決め打ちの中身は錠で守る**（2026-12-11・Mac run 2370 で `PhotoMapViewModelTests` が `reset` のあたりで止まった）。
    /// 要求は URLSession の糸で `startLoading` に来る。前の試験の裏の通信（地図の索引・結びの表など）が残っていると、
    /// 次の試験の `reset`／`respond`（試験の糸）と同時に配列を書き換え、壊れた中身で応答を返さない・落ちることがあった。
    /// 試験が読む値（`requests` など）も錠を通して読む・書くのは `setHeaders`／`clearRequests` から
    private static let lock = NSLock()

    /// 試験が読む値は錠を通して写しを返す（裏の通信が書いている最中に読まない・2026-12-11 見直しの指摘）
    private static func locked<T>(_ read: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return read()
    }
    static var lastRequest: URLRequest? { locked { _lastRequest } }
    static var lastBody: Data? { locked { _lastBody } }
    static var bodies: [Data] { locked { _bodies } }
    static var requestCount: Int { locked { _requestCount } }
    static var requests: [String] { locked { _requests } }
    static var responseHeaders: [String: String] { locked { _responseHeaders } }
    static var allRequests: [URLRequest] { locked { _allRequests } }

    /// 応答に足す見出しを決める（`ETag`・`Retry-After` など）。錠を通して書く
    static func setHeaders(_ headers: [String: String]) {
        lock.lock(); defer { lock.unlock() }
        _responseHeaders = headers
    }

    /// 叩かれた記録（順・数・本文）を空にする。決め打ちの答えは残す（下ごしらえの通信を数えないため）
    static func clearRequests() {
        lock.lock(); defer { lock.unlock() }
        _requests = []
        _requestCount = 0
        _allRequests = []
        _bodies = []
        _lastRequest = nil
        _lastBody = nil
    }

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        status = 200
        body = Data()
        error = nil
        _lastRequest = nil
        _lastBody = nil
        _bodies = []
        _requestCount = 0
        _requests = []
        queue = []
        routes = []
        contentType = nil
        _responseHeaders = [:]
        _allRequests = []
    }

    static func respond(status: Int, body: String, contentType: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        self.status = status
        self.body = Data(body.utf8)
        self.error = nil
        self.contentType = contentType
        // **順番返しの残りを捨てる。** 残すとこの指定が黙って無視され、
        // 「落ちるはずの経路」を通らないまま緑になる
        self.queue = []
    }

    /// 道（URL のパス）で選んで返す。**当てはまる道が1つも無い要求は
    /// 404 で返す**——「叩かないはずの口」を叩いたら緑にならないように。
    static func respond(path: String, status: Int, body: String) {
        lock.lock(); defer { lock.unlock() }
        routes.append((path, status, Data(body.utf8), 0))
    }

    /// 🔴 **使わない。** 応答を遅らせると別のスレッドから `client` を叩くことになり、
    /// Linux の Foundation でまれに（約1%）落ちる。遅い口は要求の手前に `Gate` を
    /// 掛けて作る（`TestGate.swift`）。**残しているのは、並行して進んでいる枝の
    /// 試験がまだ使っているため**（消すと、それらが main を取り込んだ時点で
    /// ビルドが止まる）。移し終えたら消す
    @available(*, deprecated, message: "応答の遅延は Linux で落ちる。要求の手前に Gate を掛ける（TestGate.swift）")
    static func respond(path: String, status: Int, body: String, delay: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        routes.append((path, status, Data(body.utf8), delay))
    }

    /// 1回目・2回目…と順番に返す。
    static func respondInOrder(_ pairs: [(status: Int, body: String)]) {
        lock.lock(); defer { lock.unlock() }
        queue = pairs.map { ($0.status, Data($0.body.utf8)) }
        error = nil
    }

    static func fail(with error: Error) {
        lock.lock(); defer { lock.unlock() }
        self.error = error
        self.queue = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // 決め打ちの中身を読む・書く所だけ錠の中（応答を返すのは錠の外——返した先が次の要求を出すことがある）
        StubProtocol.lock.lock()
        var holding = true
        defer { if holding { StubProtocol.lock.unlock() } }
        StubProtocol._requestCount += 1
        StubProtocol._requests.append("\(request.httpMethod ?? "GET") \(request.url?.path ?? "")")
        StubProtocol._lastRequest = request
        StubProtocol._allRequests.append(request)
        StubProtocol._lastBody = request.httpBody ?? StubProtocol.readStream(request.httpBodyStream)
        if let body = StubProtocol._lastBody { StubProtocol._bodies.append(body) }

        if let error = StubProtocol.error {
            StubProtocol.lock.unlock()
            holding = false
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        var status = StubProtocol.status
        var body = StubProtocol.body
        var delay: TimeInterval = 0
        if !StubProtocol.routes.isEmpty {
            let path = request.url?.path ?? ""
            // **`?` を含む鍵はクエリまで見る**（`/feed?cursor=c1` ——同じ道をページの札で
            // 叩き分ける）。先にそちらを探し、無ければ今までどおり道だけで探す
            let full = path + (request.url?.query.map { "?" + $0 } ?? "")
            let hit = StubProtocol.routes.first { $0.path.contains("?") && full.contains($0.path) }
                ?? StubProtocol.routes.first { !$0.path.contains("?") && path.contains($0.path) }
            status = hit?.status ?? 404
            body = hit?.body ?? Data("{\"error\":\"no route\"}".utf8)
            delay = hit?.delay ?? 0
        } else if !StubProtocol.queue.isEmpty {
            let next = StubProtocol.queue.count > 1
                ? StubProtocol.queue.removeFirst()
                : StubProtocol.queue[0]
            status = next.0
            body = next.1
        }
        var headers = StubProtocol._responseHeaders
        if let contentType = StubProtocol.contentType { headers["Content-Type"] = contentType }
        StubProtocol.lock.unlock()
        holding = false
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
        )!
        // 遅らせる回は別の糸から呼ぶので @Sendable（中身は決めた値の写し・2026-11-25 Swift 6）
        // URLProtocol は Sendable にできない（SDK が断っている）ので、この要求の係を `nonisolated(unsafe)` で渡す（2026-11-25 判断・試験だけ）
        let reply = body
        nonisolated(unsafe) let me = self
        let deliver: @Sendable () -> Void = {
            me.client?.urlProtocol(me, didReceive: response, cacheStoragePolicy: .notAllowed)
            me.client?.urlProtocol(me, didLoad: reply)
            me.client?.urlProtocolDidFinishLoading(me)
        }
        // 遅らせるのは、使わない方の `respond(path:status:body:delay:)` の回だけ
        if delay > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: deliver)
        } else {
            deliver()
        }
    }

    override func stopLoading() {}

    private static func readStream(_ stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let size = 4096
        var buffer = [UInt8](repeating: 0, count: size)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: size)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data.isEmpty ? nil : data
    }
}

/// 認証切れの扱い。**「サーバーエラー」と混ぜない**——直し方が違う。
final class AuthExpiryTests: XCTestCase {

    func testExpiredSessionHasItsOwnMessage() {
        let expired = APIError.server(status: 401, message: "Unauthorized")
        XCTAssertTrue(expired.isAuthExpired)
        XCTAssertNotEqual(expired.errorDescription, "Unauthorized",
                          "サーバーの英文をそのまま出している")
    }

    /// **403 は「期限切れ」ではない（2026-09-21 に改めた）。**
    ///
    /// 以前は 401 とまとめて「ログインし直してください」と出していたが、
    /// 403 は**ログインできているのに権限が無い**状態で、ログインし直しても
    /// 直らない（登録直後に権限を配る処理が落ちたとき）。Web は同じ
    /// 取り違えで、ログイン画面と元の画面を**無限に往復**させていた
    /// （`lib/hooks/useMemberGate.ts` の経緯）。言い分けは
    /// `AuthStatusMessageTests` が見張る。
    func testForbiddenIsNotExpiry() {
        XCTAssertFalse(APIError.server(status: 403, message: "").isAuthExpired)
        XCTAssertTrue(APIError.server(status: 403, message: "").isForbidden)
    }

    /// ほかの失敗は巻き込まない（400 は打ち直せば直る）。
    func testOtherStatusesKeepTheServerMessage() {
        let bad = APIError.server(status: 400, message: "理由を選んでください")
        XCTAssertFalse(bad.isAuthExpired)
        XCTAssertEqual(bad.errorDescription, "理由を選んでください")
    }
}

/// 401 と 403 の言い分け。
///
/// **403 は「ログインし直して」ではない。** ログインできているのに権限が
/// 無い状態で、ログインし直しても直らない（登録直後に権限を配る処理が
/// 落ちたときに起きる）。Web は同じ取り違えで、ログイン画面と元の画面を
/// **無限に往復**させていた（`lib/hooks/useMemberGate.ts` の経緯）。
final class AuthStatusMessageTests: XCTestCase {

    func testExpiredSessionFor401() {
        let error = APIError.server(status: 401, message: "")
        XCTAssertTrue(error.isAuthExpired)
        XCTAssertFalse(error.isForbidden)
        XCTAssertTrue(error.errorDescription?.contains("ログインし直して") == true)
    }

    func testForbiddenIsNotASessionProblem() {
        let error = APIError.server(status: 403, message: "")
        XCTAssertFalse(error.isAuthExpired, "403 で再ログインを促してはいけない")
        XCTAssertTrue(error.isForbidden)
        XCTAssertTrue(error.errorDescription?.contains("権限がありません") == true)
    }
}

/// 取り消された処理から通信を始めない（`RequestCancellation`）。
///
/// 🔴 Linux の URLSession は、取り消された処理から呼ぶとまれに落ちる（試験の約2%が
/// これだった）。**呼ぶ前に気づいて、URLSession が返すのと同じ取り消しを投げる**
@MainActor
final class RequestCancellationTests: XCTestCase {

    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        StubProtocol.reset()
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        return URLSession(configuration: config)
    }

    private struct Payload: Decodable { let ok: Bool }

    /// API: 要求を出さず、取り消しとして返す（`APIClient` は取り消しを失敗の文にしない）
    func testCancelledCallDoesNotReachTheNetwork() async {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: session())
        // メインアクターの上で作るので、下の cancel() より先には走らない
        // （Task.detached や別の actor で作ると、この順は保証されない）
        let task = Task { try await api.authorized(.get, "/user/profile", as: Payload.self) }
        task.cancel()
        let result = await task.result
        XCTAssertEqual(StubProtocol.requestCount, 0, "取り消された処理から要求を出している")
        guard case .failure(let error) = result else { return XCTFail("取り消したのに答えが返った") }
        XCTAssertTrue(error is CancellationError, "取り消しの扱いが URLSession の取り消しと違う: \(error)")
    }

    /// 公開一覧: 要求を出さず、圏外と同じ経路（控えが無ければ unreachable）で返す
    func testCancelledGalleryFetchDoesNotReachTheNetwork() async {
        let gallery = PublicGalleryService(
            url: URL(string: "https://site.example.test/app/data/photos.json")!,
            session: session(),
            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString))
        let task = Task { try await gallery.fetchPhotos() }
        task.cancel()
        let result = await task.result
        XCTAssertEqual(StubProtocol.requestCount, 0, "取り消された処理から要求を出している")
        // 控えは無いので、圏外と同じく「通信できません」
        guard case .failure(let error) = result else { return XCTFail("取り消したのに答えが返った") }
        XCTAssertEqual(error as? APIError, .unreachable)
    }
}
