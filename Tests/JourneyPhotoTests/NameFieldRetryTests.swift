import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// アルバムとグループの名前が、通信の失敗で消えない（1.6.30・2026-12-28）
@MainActor
final class NameFieldRetryTests: XCTestCase {

    private var session: URLSession!

    private func environment() -> AppEnvironment {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
        return AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                              gallery: PublicGalleryService(url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                                            session: session,
                                                            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                              api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                             tokenProvider: StubTokenProvider(token: "t"), session: session))
    }

    private func loaded(_ env: AppEnvironment, _ body: String) async -> AlbumsViewModel {
        let model = AlbumsViewModel()
        StubProtocol.respond(status: 200, body: body)
        await model.load(environment: env)
        StubProtocol.clearRequests()
        return model
    }

    func testCreateSaysWhyWhenOffline() async {
        let env = environment()
        let model = await loaded(env, #"{"albums":[]}"#)
        StubProtocol.fail(with: URLError(.timedOut))
        let problem = await model.create(title: "冬の旅", environment: env)
        XCTAssertEqual(problem, APIError.unreachable.errorDescription, "理由が返らず、打った名前が消える")
        XCTAssertNil(model.notice, "欄の理由と二重に知らせている")
        XCTAssertFalse(model.isCreating)
    }

    /// 答えだけ落ちて実は出来ていた: 読み直しで見つけて成功にする。前からある同じ名前とは取り違えない
    func testCreateFindsTheAlbumThatWasMade() async {
        let env = environment()
        let model = await loaded(env, #"{"albums":[{"id":"old","title":"冬の旅"}]}"#)
        StubProtocol.respondInOrder([(504, "{}"), (200, #"{"albums":[{"id":"old","title":"冬の旅"},{"id":"new","title":"冬の旅"}]}"#)])
        let problem = await model.create(title: " 冬の旅 ", environment: env)
        XCTAssertNil(problem, "出来ているのに、もう一度作らせようとした")
        XCTAssertEqual(model.albums.map(\.id), ["new", "old"])
        XCTAssertEqual(StubProtocol.requests, ["POST /albums", "GET /albums"])
    }

    func testCreateDoesNotMistakeAnOldAlbumOfTheSameName() async {
        let env = environment()
        let model = await loaded(env, #"{"albums":[{"id":"old","title":"冬の旅"}]}"#)
        StubProtocol.respondInOrder([(504, "{}"), (200, #"{"albums":[{"id":"old","title":"冬の旅"}]}"#)])
        let problem = await model.create(title: "冬の旅", environment: env)
        XCTAssertNotNil(problem, "前からあるアルバムを、作れたことにした")
        XCTAssertEqual(model.albums.map(\.id), ["old"])
    }

    /// 一覧をまだ読めていないときは、前からあるかを見分けられないので、作れたことにしない
    func testCreateWithoutAListDoesNotGuess() async {
        let env = environment()
        let model = AlbumsViewModel()
        StubProtocol.respondInOrder([(504, "{}"), (200, #"{"albums":[{"id":"old","title":"冬の旅"}]}"#)])
        let problem = await model.create(title: "冬の旅", environment: env)
        XCTAssertNotNil(problem)
    }

    /// はっきり断られた回は、読み直さずにすぐ理由を返す
    func testRefusalDoesNotReadTheListAgain() async {
        let env = environment()
        let model = await loaded(env, #"{"albums":[]}"#)
        StubProtocol.respond(status: 400, body: #"{"error":"アルバムは20個までです"}"#)
        let problem = await model.create(title: "冬の旅", environment: env)
        XCTAssertNotNil(problem)
        XCTAssertEqual(StubProtocol.requests, ["POST /albums"])
    }

    func testAlbumRenameSaysWhyWhenOffline() async {
        let env = environment()
        let model = await loaded(env, #"{"albums":[{"id":"a1","title":"冬"}]}"#)
        StubProtocol.fail(with: URLError(.timedOut))
        let problem = await model.rename("a1", title: "冬の旅", environment: env)
        XCTAssertEqual(problem, APIError.unreachable.errorDescription)
        XCTAssertEqual(model.albums.map(\.title), ["冬"])
        XCTAssertNil(model.notice)
    }

    func testGroupRenameSaysWhy() async {
        let env = environment()
        StubProtocol.fail(with: URLError(.timedOut))
        let offline = await GroupDetailView.sendName("山の会", groupId: "g-1", service: env.groups)
        guard case .failed(let reason) = offline else { return XCTFail("失敗を成功と言った") }
        XCTAssertFalse(reason.isEmpty)
        StubProtocol.respond(status: 500, body: "{}")
        let broken = await GroupDetailView.sendName("山の会", groupId: "g-1", service: env.groups)
        guard case .failed = broken else { return XCTFail("失敗を成功と言った") }
    }

    /// 欄が閉じる動きの途中には開き直さない。待つのは長くても 0.5 秒
    func testWaitsForTheFieldToClose() {
        let now = Date()
        XCTAssertEqual(NameFieldRetry.wait(since: now, now: now), 0.5, accuracy: 0.001)
        XCTAssertEqual(NameFieldRetry.wait(since: now.addingTimeInterval(-3), now: now), 0)
        XCTAssertEqual(NameFieldRetry.wait(since: now.addingTimeInterval(60), now: now), 0.5, accuracy: 0.001, "時計が戻っても待ち続けない")
    }

    func testLongNamesAreCutByTheServer() {
        let long = String(repeating: "旅", count: 70)
        let cut = Album(id: "n", title: String(long.prefix(60)), createdAt: nil, memberCount: nil, inviteToken: nil, inviteExpiresAt: nil)
        XCTAssertEqual(NameFieldRetry.created(title: long, before: [], in: [cut])?.id, "n")
        XCTAssertNil(NameFieldRetry.created(title: long, before: ["n"], in: [cut]))
    }

    /// 作る方も読み直しも届かなかった回は覚えておき、押し直しでは送る前に一覧で確かめる（2つ作らない）
    func testRetryAfterAnUnsureCreateDoesNotMakeTwo() async {
        let env = environment()
        let model = await loaded(env, #"{"albums":[{"id":"old","title":"冬の旅"}]}"#)
        StubProtocol.fail(with: URLError(.timedOut))
        let first = await model.create(title: "冬の旅", environment: env)
        XCTAssertNotNil(first)
        // まだ圏外: 確かめられないので送らない
        let second = await model.create(title: "冬の旅", environment: env)
        XCTAssertEqual(second, APIError.unreachable.errorDescription)
        StubProtocol.respond(status: 200, body: #"{"albums":[{"id":"old","title":"冬の旅"},{"id":"new","title":"冬の旅"}]}"#)
        let third = await model.create(title: "冬の旅", environment: env)
        XCTAssertNil(third)
        XCTAssertEqual(model.albums.map(\.id), ["new", "old"])
        XCTAssertEqual(StubProtocol.requests.filter { $0.hasPrefix("POST") }.count, 1, "同じアルバムを2つ作る")
    }

    /// 確かめて無ければ送る。別の名前・人が替わった後は、確かめずに送る
    func testUnsureCreateIsSettledOnlyByTheSameName() async {
        let env = environment()
        let model = await loaded(env, #"{"albums":[]}"#)
        StubProtocol.fail(with: URLError(.timedOut))
        _ = await model.create(title: "冬の旅", environment: env)
        StubProtocol.clearRequests()
        StubProtocol.respondInOrder([(200, #"{"albums":[]}"#), (200, #"{"album":{"id":"a1","title":"冬の旅"}}"#)])
        let made = await model.create(title: "冬の旅", environment: env)
        XCTAssertNil(made)
        XCTAssertEqual(StubProtocol.requests, ["GET /albums", "POST /albums"])

        for forgets in [false, true] {
            StubProtocol.fail(with: URLError(.timedOut))
            _ = await model.create(title: "春の旅", environment: env)
            if forgets { model.forget() }
            StubProtocol.clearRequests()
            StubProtocol.respond(status: 200, body: #"{"album":{"id":"a2","title":"夏の旅"}}"#)
            _ = await model.create(title: forgets ? "春の旅" : "夏の旅", environment: env)
            XCTAssertEqual(StubProtocol.requests, ["POST /albums"])
        }
    }

    /// 共有の画面などが上に出ている・見えていないときは、欄を開かない。メニューのシートの中（ふだんから1つ重なる）でも開き直せる
    func testReopensOnlyWhenNothingIsOnTop() {
        XCTAssertEqual(NameFieldRetry.step(visible: true, ownWindowOpen: false), .open)
        XCTAssertEqual(NameFieldRetry.step(visible: true, ownWindowOpen: false, depth: 1, base: 1), .open, "メニューの中で二度と開かない")
        XCTAssertEqual(NameFieldRetry.step(visible: true, ownWindowOpen: false, depth: 1, base: 0), .tell)
        XCTAssertEqual(NameFieldRetry.step(visible: true, ownWindowOpen: false, depth: 2, base: 1), .tell)
        XCTAssertEqual(NameFieldRetry.step(visible: true, ownWindowOpen: true), .tell)
        XCTAssertEqual(NameFieldRetry.step(visible: false, ownWindowOpen: false), .tellOnReturn)
    }
}
