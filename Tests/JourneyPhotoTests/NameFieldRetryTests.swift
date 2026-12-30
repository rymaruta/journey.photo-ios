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

    // MARK: - グループとハイライト（`CreateOnce`・2026-12-30）

    private let madeGroup = #"{"state":"member","isOwner":true,"group":{"groupId":"new","displayName":"けん、みお","memberCount":3},"members":[{"id":"me","name":"私","owner":true},{"id":"ken","name":"けん"}]}"#

    /// 答えだけ届かなかったグループは、押し直しで作り直さず、できていた物を開く。確かめられない間は送らない
    func testRetryAfterALostAnswerDoesNotMakeTwoGroups() async throws {
        let service = environment().groups
        let once = CreateOnce<Set<String>, GroupChange>()
        func press() async throws -> GroupChange {
            try await service.create(memberIds: ["ken", "mio"], before: ["old"], once: once)
        }
        StubProtocol.fail(with: URLError(.timedOut))
        for _ in 0..<2 {
            do {
                _ = try await press()
                XCTFail("圏外なのに作れたと言った")
            } catch {}
        }
        XCTAssertEqual(StubProtocol.requests.filter { $0 == "POST /groups" }.count, 1, "確かめずに送った")
        StubProtocol.clearRequests()
        StubProtocol.respondInOrder([
            (200, #"{"groups":[{"groupId":"old","displayName":"前"},{"groupId":"new","displayName":"けん、みお"}],"invites":[]}"#),
            (200, madeGroup),
        ])
        let made = try await press()
        XCTAssertEqual(made.detail.group.groupId, "new")
        XCTAssertEqual(made.notAdded, 1, "入れなかった人を知らせない")
        XCTAssertEqual(StubProtocol.requests, ["GET /groups", "GET /groups/new"])
    }

    /// 確かめて無ければ送る。はっきり断られた回と、選び直した回は確かめずに送る
    func testGroupIsSentWhenNothingWasMade() async throws {
        let service = environment().groups
        let once = CreateOnce<Set<String>, GroupChange>()
        func press(_ ids: [String]) async throws -> GroupChange {
            try await service.create(memberIds: ids, before: [], once: once)
        }
        StubProtocol.respond(status: 403, body: #"{"error":"上限です","code":"joinedFull"}"#)
        _ = try? await press(["ken", "mio"])
        XCTAssertEqual(StubProtocol.requests, ["POST /groups"], "断られただけの回を確かめに行った")
        StubProtocol.fail(with: URLError(.timedOut))
        _ = try? await press(["ken", "mio"])
        StubProtocol.clearRequests()
        StubProtocol.respondInOrder([(200, #"{"groups":[],"invites":[]}"#), (201, madeGroup)])
        _ = try await press(["mio", "ken"])
        XCTAssertEqual(StubProtocol.requests, ["GET /groups", "POST /groups"])

        StubProtocol.fail(with: URLError(.timedOut))
        _ = try? await press(["ken", "mio"])
        StubProtocol.clearRequests()
        StubProtocol.respond(status: 201, body: madeGroup)
        _ = try await press(["ken", "sora"])
        XCTAssertEqual(StubProtocol.requests, ["POST /groups"])
    }

    /// 他の人が作った物と、選んでいない人がいる物は、作れたとみなさない
    func testOnlyMyGroupOfThePickedPeopleCounts() {
        func detail(owner: Bool, _ ids: [String]) -> GroupDetail {
            let info = GroupInfo(groupId: "g", name: nil, displayName: "", faces: [], memberCount: ids.count + 1)
            return .member(GroupMembership(group: info, isOwner: owner, muted: false, membersMax: 30,
                                           members: [GroupMember(id: "me", name: "", owner: owner)]
                                               + ids.map { GroupMember(id: $0, name: "") }, invited: []))
        }
        XCTAssertNotNil(GroupPick.created(["ken", "mio"], in: detail(owner: true, ["ken", "mio"])))
        XCTAssertNil(GroupPick.created(["ken", "mio"], in: detail(owner: false, ["ken", "mio"])))
        XCTAssertNil(GroupPick.created(["ken", "mio"], in: detail(owner: true, ["ken", "sora"])))
        XCTAssertNil(GroupPick.created(["ken", "mio"], in: detail(owner: true, [])), "人を足す前の、自分だけのグループを開いた")
    }

    /// ハイライトも同じ。答えだけ届かなければ、同じ名前で同じ中身の輪があれば作れたとみなす
    func testRetryAfterALostAnswerDoesNotMakeTwoHighlights() async throws {
        let service = environment().highlights
        let once = CreateOnce<HighlightService.Draft, Bool>()
        let draft = HighlightService.Draft(title: "北欧", picked: ["s1", "s2"], coverId: "s1")
        func press() async throws { try await service.create(draft, userId: "me", once: once) }
        func story(_ id: String) -> String { #"{"id":"\#(id)","src":"https://x.test/a.jpg","createdAt":"2026-12-01T00:00:00.000Z"}"# }
        StubProtocol.fail(with: URLError(.timedOut))
        _ = try? await press()
        XCTAssertEqual(StubProtocol.requests, ["POST /highlights", "GET /highlights/me"])
        StubProtocol.clearRequests()
        // 名前と数だけ同じ輪（old）は別の物
        StubProtocol.respondInOrder([
            (200, #"{"highlights":[{"id":"old","title":"北欧","count":2},{"id":"new","title":"北欧","count":2}]}"#),
            (200, #"{"id":"old","title":"北欧","items":[\#(story("s1")),\#(story("s9"))]}"#),
            (200, #"{"id":"new","title":"北欧","items":[\#(story("s1")),\#(story("s2"))]}"#),
        ])
        try await press()
        XCTAssertEqual(StubProtocol.requests, ["GET /highlights/me", "GET /highlights/me/old", "GET /highlights/me/new"])
    }

    /// 前からある「北欧」を、作れなかった「北欧 2026」と取り違えない（保存されないまま画面が閉じる）
    func testAnOldHighlightWithAShorterNameIsNotTheNewOne() async {
        let service = environment().highlights
        let draft = HighlightService.Draft(title: "北欧 2026", picked: ["s1"], coverId: "s1")
        StubProtocol.respondInOrder([
            (504, "{}"),
            (200, #"{"highlights":[{"id":"old","title":"北欧","count":1}]}"#),
            (200, #"{"id":"old","title":"北欧","items":[{"id":"s1","src":"https://x.test/a.jpg","createdAt":"2026-12-01T00:00:00.000Z"}]}"#),
        ])
        do {
            try await service.create(draft, userId: "me", once: CreateOnce())
            XCTFail("別のハイライトを、作れたことにした")
        } catch {}
        let long = String(repeating: "旅", count: 40)
        XCTAssertTrue(HighlightService.isSameTitle(String(long.prefix(30)), as: long), "サーバーが切った名前を見落とした")
        XCTAssertFalse(HighlightService.isSameTitle("旅", as: long))
        XCTAssertFalse(HighlightService.isSameTitle(String(long.prefix(29)), as: String(long.prefix(30))), "切られない長さの名前")
    }
}
