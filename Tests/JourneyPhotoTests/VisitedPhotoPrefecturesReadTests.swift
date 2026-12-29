import Combine
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 行った県の数が「—」のまま残らないこと（2026-12-28 owner の報告）。マイページの札は読み終えた自分の写真から県を出し、
/// スタンプ帳の読み込みは、取り消された回を待たずに読み直す
@MainActor
final class VisitedPhotoPrefecturesReadTests: XCTestCase {

    private var session = URLSession.shared

    private func photo(_ id: String, _ location: String) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"\#(id)","src":"/uploads/\#(id).jpg","location":"\#(location)"}"#.utf8))
    }

    override func setUp() async throws {
        try await super.setUp()
        StubProtocol.reset()
        StampBookModel.forget()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        AppConfig.testOverrides = ["JPEnvironmentName": "staging", "JPSiteBaseURL": "https://site.example.test",
                                   "JPUserApiBaseURL": "https://api.example.test", "JPCognitoUserPoolId": "pool",
                                   "JPCognitoClientId": "client", "JPCognitoRegion": "ap-northeast-1"]
    }

    override func tearDown() async throws {
        StampBookModel.forget()
        StubProtocol.reset()
        AppConfig.testOverrides = nil
        try await super.tearDown()
    }

    // MARK: - 札: 自分の写真から県を出す

    /// 🔴 索引が読めなくても、撮影地の文字だけで数が出る（「—」や骨組みのままにしない）
    func testCountsWithoutTheSpotIndex() async throws {
        let place = VisitedPhotoPrefectures()
        await place.read([try photo("a", "長野県"), try photo("b", "京都市")], for: "u", current: { "u" }, index: { nil })
        XCTAssertTrue(place.hasRead(for: "u"))
        XCTAssertEqual(place.prefectures(for: "u"), ["長野県", "京都府"])
    }

    /// 🔴 0県の人（海外だけ・写真0枚）も、読み終えたことが画面に伝わる。同じ中身の2回目は知らせない
    func testZeroPrefecturesAreAnnounced() async {
        let place = VisitedPhotoPrefectures()
        // Linux の模型は知らせを飛ばさないので、読み終えた人が「知らせる値」であることを型で見る。飛ぶ回数は iOS で
        XCTAssertTrue(Mirror(reflecting: place).children.contains { $0.label == "_userId" && $0.value is Published<String?> },
                      "読み終えた人が変わっても画面に伝わらない")
        #if os(iOS)
        var told = 0
        let watching = place.objectWillChange.sink { told += 1 }
        defer { watching.cancel() }
        #endif
        place.update([], for: "u")
        XCTAssertTrue(place.hasRead(for: "u"))
        #if os(iOS)
        XCTAssertEqual(told, 1, "0県の人の一行が骨組みのまま残る")
        #endif
        place.update([], for: "u")
        #if os(iOS)
        XCTAssertEqual(told, 1, "同じ中身で描き直す")
        #endif
    }

    /// 🔴 索引が遅いときは、撮影地の文字だけの数を先に出し、届いたら出し直す
    func testSlowIndexShowsTextOnlyCountFirst() async throws {
        let place = VisitedPhotoPrefectures()
        let gate = Gate(holds: 1)
        let safety = gate.opensByItself()
        defer { safety.cancel() }
        let spot = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"sp_1","slug":"s","name":"高屋神社","stage":"published","region":{"prefecture":"香川県"}}"#.utf8))
        let bySpot = try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"b","src":"/uploads/b.jpg","spotId":"sp_1"}"#.utf8))
        let photos = [try photo("a", "長野県"), bySpot]
        let index: @MainActor @Sendable () async -> [OfficialSpot]? = { await gate.wait(); return [spot] }
        let reading = Task { await place.read(photos, for: "u", patience: 0.05, current: { "u" }, index: index) }
        let deadline = Date().addingTimeInterval(3)
        while !place.hasRead(for: "u"), Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(place.prefectures(for: "u"), ["長野県"])
        await gate.open()
        await reading.value
        XCTAssertEqual(place.prefectures(for: "u"), ["長野県", "香川県"])
    }

    /// 🔴 索引が遅く、文字だけでは1県も分からないときは、「0 / 47」を先に出さずに待つ
    func testSlowIndexDoesNotShowZeroFirst() async throws {
        let place = VisitedPhotoPrefectures()
        let spot = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"sp_1","slug":"s","name":"高屋神社","stage":"published","region":{"prefecture":"香川県"}}"#.utf8))
        let bySpot = try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"b","src":"/uploads/b.jpg","spotId":"sp_1"}"#.utf8))
        var shownWhileWaiting = false
        await place.read([bySpot], for: "u", patience: 0.05, current: { "u" }, index: {
            // 先に出す計算（画面の処理の外）が終わるまで見張る
            for _ in 0..<50 where !shownWhileWaiting {
                try? await Task.sleep(nanoseconds: 10_000_000)
                shownWhileWaiting = place.hasRead(for: "u")
            }
            return [spot]
        })
        XCTAssertFalse(shownWhileWaiting, "0県と出てから増える")
        XCTAssertEqual(place.prefectures(for: "u"), ["香川県"])
    }

    /// 「AI に頼む」を続けて2回押しても、メニューが閉じるのを待っている間は開こうとしない
    func testAskWaitsForTheMenuToClose() {
        XCTAssertEqual(AskOpening.next(menuShown: true, pending: false, presenting: true), .closeMenuFirst)
        XCTAssertEqual(AskOpening.next(menuShown: false, pending: true, presenting: true), .waiting)
        XCTAssertEqual(AskOpening.next(menuShown: false, pending: false, presenting: false), .open)
        // メニューが出ていなかったのに待ちの印だけ残った回は、待ち続けない
        XCTAssertEqual(AskOpening.next(menuShown: false, pending: true, presenting: false), .open)
    }

    /// 写真が増えたら数も増える。読み直している間は今までの数のまま
    func testMorePhotosUpdateTheCount() async throws {
        let place = VisitedPhotoPrefectures()
        let first = try photo("a", "長野県")
        await place.read([first], for: "u", current: { "u" }, index: { [] })
        var during: [String]?
        await place.read([first, try photo("b", "沖縄県 那覇市")], for: "u", current: { "u" }, index: {
            during = place.prefectures(for: "u")
            return []
        })
        XCTAssertEqual(during, ["長野県"], "読み直している間に数が消えた")
        XCTAssertEqual(place.prefectures(for: "u"), ["長野県", "沖縄県"])
    }

    /// 🔴 索引を待っている間に人が替わったら書かない
    func testAnotherPersonIsNotOverwritten() async throws {
        let place = VisitedPhotoPrefectures()
        var now: String? = "u"
        await place.read([try photo("a", "長野県")], for: "u", current: { now }, index: {
            now = "v"
            return []
        })
        XCTAssertFalse(place.hasRead(for: "u"))
        XCTAssertFalse(place.hasRead(for: "v"))
    }

    /// 🔴 取り消された回は書かず、骨組みのまま（「—」にしない）。次に出たときに読める
    func testCancelledReadIsNotADash() async throws {
        let place = VisitedPhotoPrefectures()
        let photos = [try photo("a", "長野県")]
        let task = Task { await place.read(photos, for: "u", current: { "u" }, index: { [] }) }
        task.cancel()
        await task.value
        XCTAssertFalse(place.hasRead(for: "u"))
        XCTAssertEqual(TravelSummaryCardModel.prefectureFigure(isMine: true, count: 0, read: place.hasRead(for: "u"), failed: false),
                       .pending)
        await place.read(photos, for: "u", current: { "u" }, index: { [] })
        XCTAssertEqual(place.prefectures(for: "u"), ["長野県"])
    }

    /// 旅の記録の画面の「行った県」の札も同じ決まり: 読み終える前は少ない数を出さず、読めなければ「—」
    func testEntryCardFollowsTheSameRule() {
        XCTAssertNil(VisitedMapEntryCard.ratio(.pending))
        XCTAssertEqual(VisitedMapEntryCard.ratio(.unknown), "— / 47")
        XCTAssertEqual(VisitedMapEntryCard.ratio(.count(35)), "35 / 47")
        XCTAssertEqual(VisitedMapEntryCard.accessibilityLabel(.pending, stamps: 3), "行った県、読み込み中")
        XCTAssertEqual(VisitedMapEntryCard.accessibilityLabel(.unknown, stamps: 3), "行った県、不明")
        XCTAssertEqual(VisitedMapEntryCard.accessibilityLabel(.count(35), stamps: 23), "行った県、35 / 47、スタンプ 23")
    }

    // MARK: - スタンプ帳: 取り消された読み込みを待たない

    /// 自分の写真の1回目の要求だけを `gate` で止める環境
    private func environment(gate: Gate) -> AppEnvironment {
        StubProtocol.respond(path: "/user/photos", status: 200,
                             body: #"[{"id":"a","src":"/uploads/a.jpg","location":"長野県","userId":"u"}]"#)
        StubProtocol.respond(path: "/app/data/spots.json", status: 200, body: """
        [{"spotId":"sp_1","slug":"s1","name":"善光寺","stage":"published","region":{"prefecture":"長野県"},
          "category":"寺院","coords":{"lat":36.66,"lng":138.19}}]
        """)
        let site = URL(string: "https://site.example.test/app/data")!
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                            session: session, beforeRequest: { request in
            if request.url?.path == "/user/photos" { await gate.wait() }
        })
        return AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                              gallery: PublicGalleryService(url: site.appendingPathComponent("photos.json"), session: session,
                                                            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                              spots: OfficialSpotService(url: site.appendingPathComponent("spots.json"), session: session,
                                                         snapshot: SpotSnapshotStore(fileName: UUID().uuidString), splitFeed: false),
                              api: api)
    }

    /// `load` が待ち始めるところまで進める
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    /// 🔴 札が消えて取り消された直後にまた出た: 取り消された読み込みを待たずに読み直す
    func testLoadReadsAgainAfterACancelledRun() async {
        let gate = Gate(holds: 1)
        let safety = gate.opensByItself()
        defer { safety.cancel() }
        let env = environment(gate: gate)
        let model = StampBookModel.shared
        let first = Task { await model.load(userId: "u", environment: env) }
        await gate.untilWaiting()
        first.cancel()
        await settle()
        let second = Task { await model.load(userId: "u", environment: env) }
        await settle()
        await gate.open()
        await first.value
        await second.value
        XCTAssertNotNil(model.book, "取り消された読み込みを待って、何も読まずに終わった")
        XCTAssertEqual(VisitedPhotoPrefectures.shared.prefectures(for: "u"), ["長野県"])
    }

    /// 🔴 2つの画面が同じ読み込みを待っているとき、片方が消えても、残った方は読み終える
    func testAnotherWaiterSurvivesACancel() async {
        let gate = Gate(holds: 1)
        let safety = gate.opensByItself()
        defer { safety.cancel() }
        let env = environment(gate: gate)
        let model = StampBookModel.shared
        let first = Task { await model.load(userId: "u", environment: env) }
        await gate.untilWaiting()
        let second = Task { await model.load(userId: "u", environment: env) }
        await settle()
        first.cancel()
        await settle()
        await gate.open()
        await first.value
        await second.value
        XCTAssertNotNil(model.book, "ほかの画面の取り消しに巻き込まれた")
    }

    /// 🔴 ログアウトで止めた読み込みは、待っていた画面が読み直さない（前の人の帳面を作らない）
    func testSignOutDoesNotReadAgain() async {
        let gate = Gate(holds: 1)
        let safety = gate.opensByItself()
        defer { safety.cancel() }
        let env = environment(gate: gate)
        let model = StampBookModel.shared
        let waiting = Task { await model.load(userId: "u", environment: env) }
        await gate.untilWaiting()
        StampBookModel.forget()
        await gate.open()
        await waiting.value
        let arrived = await gate.arrived
        XCTAssertEqual(arrived, 1, "ログアウトのあとに前の人の写真を読み直した")
        XCTAssertNil(model.book)
        XCTAssertFalse(VisitedPhotoPrefectures.shared.hasRead(for: "u"))
    }
}
