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
                            beforeRequest: gate.map { gate in { await gate.wait() } }, bodyLifetime: bodyLifetime,
                            bodyStore: SpotBodyStore(directory: bodies), slowWait: slowWait, feedSnapshotPrefix: prefix)
    }

    /// 遅い通信の門。開け忘れても2秒で開く（先に返す仕組みが壊れた回に、試験ごと止まらない）
    private func slowGate() -> Gate {
        let gate = Gate()
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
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

    /// 前に開いた回（端末に索引と区分の控えができる）
    private func openedBefore() async throws {
        serve()
        _ = try await service().fetchIndex()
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

    /// 同時の呼び出し（`fetchIndex` と `fetchIndexRows`）は1本。後から来た呼び出しは、始めてからの残りしか待たない
    func testConcurrentCallsShareOneRequestAndOneWait() async throws {
        try await openedBefore()
        StubProtocol.clearRequests()
        let gate = slowGate()
        let spots = service(gate, slowWait: 0.8)
        async let a = spots.fetchIndex()
        async let b = spots.fetchIndex()
        async let c = spots.fetchIndexRows()
        let counts = try await [a.count, b.count, c?.count ?? 0]
        XCTAssertEqual(counts, [2, 2, 2])
        let arrived = await gate.arrived
        XCTAssertEqual(arrived, 1, "同じ索引の通信を何本も始めている")
        let started = Date()
        _ = try await spots.fetchIndex()
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.5, "後から来た呼び出しが、また最初から待っている")
        await gate.open()
        await eventually("裏の通信が終わらない") { self.count(self.indexPath) == 1 }
        _ = try await spots.fetchIndex(force: true)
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
        let after = try await spots.fetchIndex()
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
        let spots = service(gate, slowWait: 3)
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
        let quick = await service(slowWait: 3).fetchBody(slug: "kinkakuji")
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
        let portal = await service().fetchBody(slug: "kinkakuji")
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
