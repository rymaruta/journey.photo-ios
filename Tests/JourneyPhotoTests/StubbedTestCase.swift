import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import JourneyPhoto

extension StubProtocol {
    /// 要求を外へ出さず、`respond` で決めた答えを返す通信
    static func session() -> URLSession { .stubbed(by: StubProtocol.self) }
}

extension ScriptedProtocol {
    /// 要求を外へ出さず、`script` の答えを返す通信
    static func session() -> URLSession { .stubbed(by: ScriptedProtocol.self) }
}

extension URLSession {
    static func stubbed(by proto: URLProtocol.Type) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [proto]
        return URLSession(configuration: config)
    }
}

extension APIClient {
    /// 見本の場所とトークンの口
    static func stub(_ session: URLSession, token: String? = "t") -> APIClient {
        APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: token),
                  session: session)
    }

    /// やり直しの待ちを差し替える版
    static func stub(_ session: URLSession, retryPause: @escaping @Sendable (TimeInterval) async -> Void) -> APIClient {
        APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                  session: session, retryPause: retryPause)
    }
}

extension UploadViewModel {
    /// 送りも読みも `session` を通る投稿の画面
    convenience init(stub session: URLSession, api: APIClient? = nil) {
        let api = api ?? .stub(session)
        self.init(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                  photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
    }
}

/// `StubProtocol` で通信を差し替える試験の基。前の試験の裏の通信と記録を持ち越さないよう、前と後の両方で空にする
class StubbedTestCase: XCTestCase {
    var session: URLSession!

    override func setUp() {
        super.setUp()
        session = StubProtocol.session()
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }
}

/// `StubbedTestCase` の `ScriptedProtocol` 版
class ScriptedTestCase: XCTestCase {
    var session: URLSession!

    override func setUp() {
        super.setUp()
        session = ScriptedProtocol.session()
        ScriptedProtocol.reset()
    }

    override func tearDown() {
        ScriptedProtocol.reset()
        super.tearDown()
    }
}

/// 環境の設定（Info.plist）の代わり。使い終わったら `AppConfig.testOverrides` を nil に戻す
enum TestConfig {
    static let staging = [
        "JPEnvironmentName": "staging",
        "JPSiteBaseURL": "https://site.example.test",
        "JPUserApiBaseURL": "https://api.example.test",
        "JPCognitoUserPoolId": "pool",
        "JPCognitoClientId": "client",
        "JPCognitoRegion": "ap-northeast-1",
    ]
}
