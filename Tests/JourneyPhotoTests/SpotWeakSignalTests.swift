import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 電波が弱い所・圏外の観光スポット（2026-12-26）。
///
/// - 索引と写真の結びの表: 端末に前回の分があれば、決まった秒数で先に返す。通信は続け、次に読む時は新しい
/// - 本文: 一度読めた本文を端末に残し、圏外と電波が弱い時だけ「前に読み込んだ内容」として返す。404 なら消す
///
/// 遅い通信は、要求の手前の門（`Gate`）で作る（`TestGate.swift` の注記）
final class SpotWeakSignalTests: XCTestCase {

    private var session: URLSession!
    private let url = URL(string: "https://site.example.test/app/data/spots.json")!
    private let indexPath = "/app/data/spot-feed/index.json"
    private let linksPath = "/app/data/spot-photo-links.json"
    private let bodyPath = "/app/data/spots/kinkakuji.json"
    private var prefix = ""
    private var bodies: URL!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        prefix = UUID().uuidString
        bodies = FileManager.default.temporaryDirectory.appendingPathComponent("spot-bodies-\(prefix)")
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        try? FileManager.default.removeItem(at: bodies)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        for item in (try? FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)) ?? []
        where item.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: item)
        }
        super.tearDown()
    }

    /// 同じ端末でアプリを開き直した形（置き場は同じ・メモリは空）
    private func service(_ gate: Gate? = nil, slowWait: TimeInterval = 0.05, bodyLifetime: TimeInterval = 60) -> OfficialSpotService {
        OfficialSpotService(url: url, session: session, snapshot: SpotSnapshotStore(fileName: "\(prefix)-legacy"),
                            beforeRequest: gate.map { gate in { @Sendable () async in await gate.wait() } }, bodyLifetime: bodyLifetime,
                            bodyStore: SpotBodyStore(directory: bodies), slowWait: slowWait, feedSnapshotPrefix: prefix)
    }

    /// 遅い通信の門。開け忘れても10秒で開く（先に返す仕組みが壊れた回に、試験ごと止まらない）
    private func slowGate() -> Gate {
        let gate = Gate()
        Task {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            await gate.open()
        }
        return gate
    }

    /// 名前の変わった索引
    private static let renamed = SpotFeedShardsTests.index().replacingOccurrences(of: "\"東京駅\"", with: "\"東京駅（新）\"")
    private func serve(index: String = SpotFeedShardsTests.index()) {
        StubProtocol.reset()
        StubProtocol.respond(path: indexPath, status: 200, body: index)
        StubProtocol.respond(path: "/app/data/spot-feed/jp-kanto.json", status: 200, body: SpotFeedShardsTests.kanto)
        StubProtocol.respond(path: "/app/data/spot-feed/fr.json", status: 200, body: SpotFeedShardsTests.france)
    }

    /// 前に開いた回（端末に索引と区分の控えができる）。`force` は読み終えるまで戻らない（途中で前の分に倒れない）
    private func openedBefore(index: String = SpotFeedShardsTests.index()) async throws {
        serve(index: index)
        try await Self.readToTheEnd(service())
    }

    private static func readToTheEnd(_ spots: OfficialSpotService) async throws {
        _ = try await spots.fetchIndex(force: true)
    }

    /// 東京駅がまだ公開されていないころの索引
    private static var beforeTokyo: String {
        get throws {
            var file = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(SpotFeedShardsTests.index().utf8)) as? [String: Any])
            file["shards"] = try XCTUnwrap(file["shards"] as? [[String: Any]]).filter { $0["key"] as? String == "fr" }
            return String(decoding: try JSONSerialization.data(withJSONObject: file), as: UTF8.self)
        }
    }

    /// 裏の通信が終わるまで待つ（上限つき）
    private func eventually(_ message: String, file: StaticString = #filePath, line: UInt = #line,
                            _ check: () async -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if await check() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail(message, file: file, line: line)
    }

    private func count(_ path: String) -> Int { StubProtocol.requests.filter { $0 == "GET \(path)" }.count }

    // MARK: - 索引

    /// 🔴 通信が終わらなくても前回の索引（詳細つき）を返す。通信は続き、次に読む時は新しい
    func testSlowIndexGivesThePreviousRowsThenTheNewOnes() async throws {
        try await openedBefore()
        // 今回は全部下げた索引（前回の行と見分ける）
        let gone = #"{"v":1,"shards":[]}"#
        serve(index: gone)
        let gate = slowGate()
        let spots = service(gate)
        let early = try await spots.fetchIndex()
        XCTAssertEqual(Set(early.map(\.slug)), ["tokyo-station", "versailles"], "前回の索引を返していない")
        XCTAssertEqual(early.first { $0.slug == "tokyo-station" }?.photo?.author, "撮った人", "端末にある詳細を重ねていない")
        XCTAssertEqual(count(indexPath), 0, "門で止めた通信が出ている（遅い回になっていない）")

        await gate.open()
        await eventually("裏で続けた通信の索引が、次の読み出しに出てこない（前回の行を60秒の控えに入れている）") {
            (try? await spots.fetchIndex())?.isEmpty == true
        }
        XCTAssertEqual(count(indexPath), 1, "同じ索引を取り直している")
        // 端末の控えも新しくなっている
        StubProtocol.reset()
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        let reopened = try await service().fetchIndex()
        XCTAssertTrue(reopened.isEmpty, "端末の控えが前回の索引のまま")
    }

    /// 控えが無い初回と、引き下げ更新は待つ
    func testFirstLoadAndForcedReloadWait() async throws {
        serve()
        let gate = slowGate()
        let first = service(gate)
        let load = Task { try await first.fetchIndex() }
        await gate.untilWaiting(1)
        try? await Task.sleep(nanoseconds: 150_000_000)
        await gate.open()
        let rows = try await load.value
        XCTAssertEqual(rows.count, 2, "控えの無い初回に、読み終える前に返している")

        serve(index: Self.renamed)
        let second = slowGate()
        let spots = service(second)
        let forced = Task { try await spots.fetchIndex(force: true) }
        await second.untilWaiting(1)
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(count(indexPath), 0)
        await second.open()
        let reloaded = try await forced.value
        XCTAssertEqual(reloaded.count, 2)
        XCTAssertEqual(count(indexPath), 1, "引き下げ更新が、取り直しを待たずに前回の索引を返している")
    }

    /// 同時の呼び出し（`fetchIndex` と `fetchIndexRows`）は1本
    func testConcurrentCallsShareOneRequest() async throws {
        try await openedBefore()
        StubProtocol.clearRequests()
        let gate = slowGate()
        let spots = service(gate)
        async let a = spots.fetchIndex()
        async let b = spots.fetchIndex()
        async let c = spots.fetchIndexRows()
        let counts = try await [a.count, b.count, c?.count ?? 0]
        XCTAssertEqual(counts, [2, 2, 2])
        let arrived = await gate.arrived
        XCTAssertEqual(arrived, 1, "同じ索引の通信を何本も始めている")
        await gate.open()
        await eventually("裏の通信が終わらない") { self.count(self.indexPath) == 1 }
        _ = try await spots.fetchIndex(force: true)
    }

    /// 後から乗った呼び出しは、始めてからの残りしか待たない
    func testLateJoinerWaitsOnlyTheRest() async {
        let gate = slowGate()
        let running = Running<Int>(task: Task { await gate.wait(); return 1 }, startedAt: Date().addingTimeInterval(-60))
        let result = await running.result(within: 30)
        XCTAssertNil(result, "始めて60秒たった読み込みを、また30秒待っている")
        await gate.open()
    }

    // MARK: - 前回の索引に無いだけで「無い」と決めない

    /// 🔴 控えのあとに公開された所を引くと、続けている通信の終わりまで待って見つける
    func testLookUpWaitsForTheLatestIndexBeforeSayingGone() async throws {
        try await openedBefore(index: try Self.beforeTokyo)
        serve()
        let gate = slowGate()
        let spots = service(gate)
        let early = try await spots.readIndex()
        XCTAssertEqual(early.rows.map(\.slug), ["versailles"])
        XCTAssertTrue(early.isPrevious)
        // 前からある所は待たない
        guard case .found = await spots.lookUp({ $0.slug == "versailles" }) else { return XCTFail("前回の索引にある所を返していない") }
        XCTAssertEqual(count(indexPath), 0)
        async let tokyo = spots.lookUp { $0.slug == "tokyo-station" }
        async let never = spots.lookUp { $0.slug == "nowhere" }
        try? await Task.sleep(nanoseconds: 100_000_000)
        await gate.open()
        guard case .found(let spot, let index) = await tokyo else { return XCTFail("公開中の所を「無い」と決めている") }
        XCTAssertEqual(spot.name, "東京駅")
        XCTAssertEqual(index.count, 2)
        guard case .absent = await never else { return XCTFail("いまの索引に無い所を「無い」と言えていない") }
        XCTAssertEqual(count(indexPath), 1, "引き直すたびに通信している")
    }

    /// 圏外で前回の索引にしか当たれない回は「分からない」。電波が戻れば、読んだばかりでも引き直す
    func testLookUpIsUnknownOffline() async throws {
        try await openedBefore(index: try Self.beforeTokyo)
        goOffline()
        let spots = service()
        guard case .unknown = await spots.lookUp({ $0.slug == "tokyo-station" }) else {
            return XCTFail("圏外なのに「無い」と決めている")
        }
        serve()
        guard case .found = await spots.lookUp({ $0.slug == "tokyo-station" }) else {
            return XCTFail("電波が戻っても前回の索引のまま")
        }
    }

    /// サイトのリンク: 前回の索引に無いだけで「見つかりませんでした」と言わない
    @MainActor
    func testSiteLinkOpensASpotPublishedAfterTheSnapshot() async throws {
        serve(index: try Self.beforeTokyo)
        try await Self.readToTheEnd(service())
        serve()
        let gate = slowGate()
        let spots = service(gate)
        _ = try await spots.fetchIndex()
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging", "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test", "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client", "JPCognitoRegion": "ap-northeast-1",
        ]
        defer { AppConfig.testOverrides = nil }
        let environment = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), spots: spots)
        let opening = Task { @MainActor in
            await SiteLinkFinder.find(.spot("tokyo-station"), environment: environment, me: nil,
                                      hiding: ModerationSnapshot(), offline: false)
        }
        try? await Task.sleep(nanoseconds: 100_000_000)
        await gate.open()
        guard case .target(.spot(let opened)) = await opening.value else { return XCTFail("公開中の観光スポットを開けていない") }
        XCTAssertEqual(opened.spot.slug, "tokyo-station")
    }

    /// 前回の索引を受け取った画面が、戻った時に受け取る分。読み終えるまでは nil で、通信も待ちもしない
    func testFinishedIndexIsOnlyTheOneReadFromTheNetwork() async throws {
        try await openedBefore(index: try Self.beforeTokyo)
        goOffline()
        let spots = service()
        let early = try await spots.readIndex()
        XCTAssertTrue(early.isPrevious, "圏外で出した前回の索引を、新しいものとして返している")
        let none = await spots.finishedIndex()
        XCTAssertNil(none)
        serve()
        let latest = try await spots.readIndex(waitsForLatest: true)
        XCTAssertFalse(latest.isPrevious)
        let finished = await spots.finishedIndex()
        XCTAssertEqual(finished?.rows.count, 2)
        XCTAssertNotEqual(finished?.version, early.version)
        let again = try await spots.readIndex(waitsForLatest: true)
        XCTAssertEqual(again.version, latest.version)
        XCTAssertEqual(count(indexPath), 1, "読んだばかりなのに取り直している")
    }

    /// 🔴 前回の索引を受け取ったホームは、戻った時に新しい行へ替わる。読み終えるまでは動かさず、替えるのは1度だけ
    func testHeldIndexIsReplacedOnReturn() async throws {
        try await openedBefore(index: try Self.beforeTokyo)
        serve()
        let gate = slowGate()
        let spots = service(gate)
        var held = HeldSpotIndex(try await spots.readIndex())
        let early = await held.onReturn(spots)
        XCTAssertNil(early, "読み終える前に行を動かしている")
        XCTAssertEqual(count(indexPath), 0)
        await gate.open()
        await eventually("裏の索引が読み終わらない") { await spots.finishedIndex() != nil }
        let onReturn = await held.onReturn(spots)
        let latest = try XCTUnwrap(onReturn, "戻っても前回の索引のまま")
        XCTAssertEqual(latest.rows.count, 2)
        XCTAssertTrue(held.replace(with: latest))
        let again = await held.onReturn(spots)
        XCTAssertNil(again, "新しくなったあとも、戻るたびに入れ替えている")
        XCTAssertFalse(held.replace(with: latest), "中身が同じなのに行を入れ替えている")
        XCTAssertEqual(count(indexPath), 1)
    }

    /// 「探す」の引き下げ: 通信の終わりまで待って新しい行に替える。圏外で前回の分しか無ければ、手元の行のまま
    func testPullReplacesTheHeldIndex() async throws {
        try await openedBefore(index: try Self.beforeTokyo)
        goOffline()
        let spots = service()
        var held = HeldSpotIndex(try await spots.readIndex())
        let offline = try await spots.readIndex(waitsForLatest: true)
        XCTAssertFalse(held.replace(with: offline))
        XCTAssertTrue(held.isPrevious, "前回の分を、新しくなったと覚えている")
        serve()
        let pulled = try await spots.readIndex(waitsForLatest: true)
        XCTAssertTrue(held.replace(with: pulled), "引き下げても前回の索引のまま")
        XCTAssertEqual(pulled.rows.count, 2)
    }

    /// 行きたい場所が全部載っているか（撮影地の鍵は数えない）
    func testCoversWishlist() async throws {
        try await openedBefore(index: try Self.beforeTokyo)
        let read = try await service().readIndex(waitsForLatest: true)
        XCTAssertTrue(read.covers(wishlist: [SavedSpotKey.official("versailles"), "kagawa"]))
        XCTAssertFalse(read.covers(wishlist: [SavedSpotKey.official("tokyo-station")]))
    }

    /// 🔴 裏の答えが 404（下げた）なら、前回の索引を出し続けない
    func testIndexTakenDownInTheBackgroundIsNotServedAgain() async throws {
        try await openedBefore()
        StubProtocol.reset()
        StubProtocol.respond(path: indexPath, status: 404, body: "")
        let gate = slowGate()
        let spots = service(gate)
        let early = try await spots.fetchIndex()
        XCTAssertEqual(early.count, 2)
        await gate.open()
        await eventually("下げた索引を控えから出し続けている") { (try? await spots.fetchIndex())?.isEmpty == true }
        StubProtocol.reset()
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        let reopened = try? await service().fetchIndex()
        XCTAssertNil(reopened, "下げた索引が端末に残っている")
    }

    /// 裏の通信が途中で切れても、前回の索引のまま。壊れた控えは使わずに通信を待つ
    func testBrokenConnectionAndBrokenSnapshot() async throws {
        try await openedBefore()
        StubProtocol.reset()
        StubProtocol.fail(with: URLError(.networkConnectionLost))
        let gate = slowGate()
        let spots = service(gate)
        let early = try await spots.fetchIndex()
        await gate.open()
        // 切れた通信が出終わってから次へ（後の `serve` の答えを受け取らせない）
        await eventually("裏の通信が出ていない") { self.count(self.indexPath) == 1 }
        let after = try await spots.fetchIndex(force: true)
        XCTAssertEqual([early.count, after.count], [2, 2])

        SpotSnapshotStore(fileName: "\(prefix)-index.json").save(Data("{\"v\":1,".utf8))
        serve()
        let second = slowGate()
        let reopened = service(second)
        let load = Task { try await reopened.fetchIndex() }
        await second.untilWaiting(1)
        try? await Task.sleep(nanoseconds: 150_000_000)
        await second.open()
        let rows = try await load.value
        XCTAssertEqual(rows.count, 2, "壊れた控えを索引として返している")
        XCTAssertEqual(count(indexPath), 1)
    }

    /// 待っている画面が離れても、通信は続いて控えに入る
    func testLeavingTheScreenKeepsTheRequest() async throws {
        serve()
        let gate = slowGate()
        let spots = service(gate, slowWait: 60)
        let load = Task { try await spots.fetchIndex() }
        await gate.untilWaiting(1)
        load.cancel()
        _ = try? await load.value
        await gate.open()
        await eventually("取り消した画面と一緒に通信も止まっている") {
            SpotSnapshotStore(fileName: "\(self.prefix)-index.json").loadData() != nil
        }
        _ = try await spots.fetchIndex()
        XCTAssertEqual(count(indexPath), 1)
    }

    /// 写真の結びの表も同じ（地図のピンは、索引とこの表がそろってから出る）
    func testSlowPhotoLinksGiveThePreviousTable() async {
        StubProtocol.respond(path: linksPath, status: 200, body: #"{"v":1,"links":{"p1":"sp_1"}}"#)
        let first = await service().fetchPhotoLinks()
        XCTAssertNotEqual(first, .empty, "試験の表が読めていない")
        StubProtocol.reset()
        StubProtocol.respond(path: linksPath, status: 404, body: "")
        let gate = slowGate()
        let spots = service(gate)
        let early = await spots.fetchPhotoLinks()
        XCTAssertEqual(early, first)
        await gate.open()
        await eventually("下げた表を控えから出し続けている") { await spots.fetchPhotoLinks() == .empty }
        XCTAssertEqual(count(linksPath), 1)
    }

    // MARK: - 本文

    private func body(_ text: String, slug: String = "kinkakuji") -> String {
        #"{"slug":"\#(slug)","highlights":["\#(text)"],"check":{"kind":"human","verifiedAt":"2026-09-25"}}"#
    }

    private func serveBody(_ json: String, status: Int = 200) {
        StubProtocol.reset()
        StubProtocol.respond(path: bodyPath, status: status, body: json)
    }

    private func goOffline() {
        StubProtocol.reset()
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
    }

    /// 🔴 一度読めた本文は、アプリを閉じたあとも圏外で読める。前に読み込んだ内容だと分かる
    func testReadBodyIsReadableOfflineAfterRelaunch() async {
        serveBody(body("池"))
        let online = await service().fetchBody(slug: "kinkakuji")
        XCTAssertFalse(online.showsPreviousNote, "いま取れた本文に断りを付けている")
        goOffline()
        let reopened = service()
        let offline = await reopened.fetchBody(slug: "kinkakuji")
        XCTAssertEqual(offline.body?.highlights, ["池"])
        XCTAssertTrue(offline.showsPreviousNote)
        XCTAssertFalse(online.body == nil || offline == online, "前の本文を、いま取れたものとして返している")
        let never = await reopened.fetchBody(slug: "ginkakuji")
        XCTAssertEqual(never, .failed)
    }

    /// 出す節の無い本文には、断りの1行も出さない
    func testNoteNeedsSomethingToShow() async throws {
        let empty = try JSONDecoder.api.decode(SpotBody.self, from: Data(
            #"{"slug":"kinkakuji","check":{"kind":"human","verifiedAt":"2026-09-25"}}"#.utf8))
        XCTAssertFalse(SpotBodyFetch.previous(empty).showsPreviousNote)
        XCTAssertFalse(SpotBodyFetch.failed.showsPreviousNote)
    }

    /// 電波が弱い時は前の本文を先に、次に開いた時は裏で取れた新しい本文を出す。すぐ返る時は新しい本文だけ
    func testSlowBodyGivesThePreviousOneThenTheNewOne() async {
        serveBody(body("前"))
        _ = await service().fetchBody(slug: "kinkakuji")
        serveBody(body("今"))
        let quick = await service(slowWait: 60).fetchBody(slug: "kinkakuji")
        XCTAssertEqual(quick.body?.highlights, ["今"], "すぐ返るのに前の本文を出している")
        XCTAssertFalse(quick.showsPreviousNote)

        serveBody(body("次"))
        let gate = slowGate()
        let spots = service(gate)
        async let a = spots.fetchBody(slug: "kinkakuji")
        async let b = spots.fetchBody(slug: "kinkakuji")
        for early in await [a, b] {
            XCTAssertEqual(early.body?.highlights, ["今"])
            XCTAssertTrue(early.showsPreviousNote)
        }
        await gate.open()
        await eventually("次に開いても前の本文のまま") {
            let next = await spots.fetchBody(slug: "kinkakuji")
            return next.body?.highlights == ["次"] && !next.showsPreviousNote
        }
        XCTAssertEqual(count(bodyPath), 1, "同時に開いた分だけ通信している")
        XCTAssertEqual(SpotBodyStore(directory: bodies).load("kinkakuji")?.highlights, ["次"], "端末の控えが前の本文のまま")
    }

    /// 🔴 下げた頁（404）は、端末の控えも消す。裏の答えで分かった回も同じ
    func testTakenDownBodyIsForgotten() async {
        serveBody(body("池"))
        _ = await service().fetchBody(slug: "kinkakuji")
        serveBody("", status: 404)
        let gate = slowGate()
        let spots = service(gate)
        let early = await spots.fetchBody(slug: "kinkakuji")
        XCTAssertNotNil(early.body)
        await gate.open()
        await eventually("下げた頁の本文を出し続けている") { await spots.fetchBody(slug: "kinkakuji") == .missing }
        goOffline()
        let reopened = await service().fetchBody(slug: "kinkakuji")
        XCTAssertNil(reopened.body, "下げた頁の本文が端末に残っている")
    }

    /// 🔴 前の本文を先に出した頁は、届いた答えに替わる。下げた頁なら前の本文も下がる。読めなかった回と圏外はそのまま
    func testOpenPageReceivesTheFinishedBody() async {
        serveBody(body("前"))
        _ = await service().fetchBody(slug: "kinkakuji")
        for (json, status) in [(body("今"), 200), ("", 404), ("", 503)] {
            SpotBodyStore(directory: bodies).save(Data(body("前").utf8), slug: "kinkakuji")
            serveBody(json, status: status)
            let gate = slowGate()
            let spots = service(gate)
            let shown = await spots.fetchBody(slug: "kinkakuji")
            XCTAssertTrue(shown.showsPreviousNote)
            async let next = spots.finishedBody(slug: "kinkakuji")
            await gate.open()
            let latest = await next
            switch status {
            case 200:
                XCTAssertEqual(latest?.body?.highlights, ["今"], "開いている頁が前の本文のまま")
                XCTAssertEqual(latest?.showsPreviousNote, false)
            case 404: XCTAssertEqual(latest, .missing, "下げた頁の前の本文が、開いている間残る")
            default: XCTAssertNil(latest, "読めなかった回に、前の本文を下げている")
            }
        }
        goOffline()
        let offline = service()
        _ = await offline.fetchBody(slug: "kinkakuji")
        StubProtocol.clearRequests()
        let nothing = await offline.finishedBody(slug: "kinkakuji")
        XCTAssertNil(nothing)
        XCTAssertEqual(count(bodyPath), 0, "圏外で、要らない通信をしている")
    }

    /// 容量が足りずに書けなかった回は、直す前の本文も残さない
    func testFailedWriteForgetsTheOldBody() {
        SpotBodyStore(directory: bodies).save(Data(body("前").utf8), slug: "kinkakuji")
        SpotBodyStore(directory: bodies, write: { _, _ in throw CocoaError(.fileWriteOutOfSpace) })
            .save(Data(body("今").utf8), slug: "kinkakuji")
        XCTAssertNil(SpotBodyStore(directory: bodies).load("kinkakuji"), "直す前の本文が端末に残っている")
    }

    /// 控えの無い初回と「もう一度」は、答えが出るまで待つ。画面が離れても、読めた本文は控えに入る
    func testFirstReadAndRetryWait() async {
        serveBody(body("池"))
        let gate = slowGate()
        let spots = service(gate)
        let first = Task { await spots.fetchBody(slug: "kinkakuji") }
        await gate.untilWaiting(1)
        try? await Task.sleep(nanoseconds: 150_000_000)
        first.cancel()
        _ = await first.value
        await gate.open()
        await eventually("離れた画面と一緒に通信も止まっている") {
            SpotBodyStore(directory: self.bodies).load("kinkakuji") != nil
        }

        serveBody(body("今"))
        let second = slowGate()
        let again = service(second)
        let retry = Task { await again.fetchBody(slug: "kinkakuji", refresh: true) }
        await second.untilWaiting(1)
        try? await Task.sleep(nanoseconds: 150_000_000)
        await second.open()
        let retried = await retry.value
        XCTAssertEqual(retried.body?.highlights, ["今"], "「もう一度」が前の本文で済ませている")
    }

    /// 壊れた控え・別の場所の控えは出さずに消す。ログイン画面（200 の読めない中身）では控えを失わない
    func testBrokenBodySnapshots() async throws {
        let store = SpotBodyStore(directory: bodies)
        for broken in ["{\"slug\":", body("別", slug: "ginkakuji")] {
            store.save(Data(broken.utf8), slug: "kinkakuji")
            goOffline()
            let result = await service().fetchBody(slug: "kinkakuji")
            XCTAssertEqual(result, .failed)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: bodies.path), [], "壊れた控えが残っている")
        }
        store.save(Data(body("池").utf8), slug: "kinkakuji")
        serveBody("login")
        // `refresh` は答えが出るまで待つ（途中で前の本文に倒れない）
        let portal = await service().fetchBody(slug: "kinkakuji", refresh: true)
        XCTAssertEqual(portal, .failed)
        XCTAssertNotNil(store.load("kinkakuji"), "ログイン画面を掴んだだけで控えを消している")
    }

    /// 上限を超えたら古いものから消す。いま書いた1件は、時計が戻っていても残す。大きすぎる本文は残さない
    func testBodyStoreKeepsTheRecentOnes() throws {
        let store = SpotBodyStore(directory: bodies, limit: 3)
        func age(_ slug: String, _ seconds: TimeInterval) throws {
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(seconds)],
                                                  ofItemAtPath: bodies.appendingPathComponent("\(slug).json").path)
        }
        for (i, slug) in ["a", "b", "c"].enumerated() {
            store.save(Data(body("x", slug: slug).utf8), slug: slug)
            try age(slug, Double(i) * 10 + 100)
        }
        // b を読み直すと、いちばん古いのは a と c
        store.save(Data(body("y", slug: "b").utf8), slug: "b")
        try age("b", 500)
        store.save(Data(body("x", slug: "d").utf8), slug: "d")
        XCTAssertEqual(["a", "b", "c", "d"].filter { store.load($0) != nil }, ["b", "c", "d"])

        store.save(Data(count: SpotBodyStore.maxBytes + 1), slug: "b")
        XCTAssertNil(store.load("b"), "大きすぎて書けない回に、前の本文を残している")
        store.removeAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: bodies.path))
    }

    /// 退会で消す
    @MainActor
    func testAccountRemovalForgetsReadBodies() {
        let store = SpotBodyStore(directory: bodies)
        store.save(Data(body("池").utf8), slug: "kinkakuji")
        let temp = bodies.appendingPathComponent("rest")
        AccountLocalData.remove(userId: "gone", username: nil, defaults: UserDefaults(suiteName: prefix)!, draftDirectory: temp,
                                offlineTripsRoot: temp, passRoot: temp, feedbackRoot: temp, dmOutboxRoot: temp,
                                michiStampsRoot: temp, bodyStore: store)
        XCTAssertNil(store.load("kinkakuji"))
    }
}
