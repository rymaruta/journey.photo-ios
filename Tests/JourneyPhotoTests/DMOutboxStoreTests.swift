import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 送れなかったメッセージが、アプリが終了しても残ること（2026-12-22・`DMOutboxStore`）。
/// 「アプリを終了して開き直した」は、同じ置き場で箱を作り直して表す
@MainActor
final class DMOutboxStoreTests: XCTestCase {

    private let place = DMOutbox.Place.dm("a_b")
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("dm-outbox-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// アプリを開き直した箱。`user` が nil ならまだ誰か分からない
    private func launch(as user: String?) -> DMOutbox {
        let box = DMOutbox(store: DMOutboxStore(root: root))
        if let user { box.userChanged(to: user) }
        return box
    }

    private func item(_ id: String, _ text: String = "やあ", at date: Date = Date(), photo: DMPhotoQuote? = nil,
                      phase: DMOutgoing.Phase = .sending) -> DMOutgoing {
        DMOutgoing(clientId: id, text: text, createdAt: date, phase: phase, attached: photo != nil, photo: photo)
    }

    private var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).sorted() }

    // MARK: - 残る

    /// 旅行プランの札（2026-12-25 札 #877）も、終了して開き直しても戻り、同じプランで送り直せる
    func testTripPlanQuoteSurvivesRelaunch() {
        let quote = DMTripPlanQuote(id: "plan-1", state: "live", title: "冬の金沢", start: "2026-12-24", end: "2026-12-26", places: 3)
        let box = launch(as: "a")
        box.put(DMOutgoing(clientId: "k-plan", text: "旅行プラン「冬の金沢」を共有しました", createdAt: Date(), phase: .sending,
                           attached: true, plan: quote), on: place)
        box.failed("k-plan", on: place, reason: "圏外です")
        XCTAssertEqual(launch(as: "a").items(on: place).first?.plan, quote, "開き直したらプランの札が消えた")
    }

    /// 🔴 終了して開き直しても、文・写真・訳・鍵がそのまま戻り、送り直せる
    func testFailedMessagesSurviveRelaunch() throws {
        let photo = DMPhotoQuote(id: "p-1", state: "live", src: "https://example.test/p.jpg", title: "雲海")
        let box = launch(as: "a")
        box.put(item("key-0001", "集合は9時"), on: place)
        box.failed("key-0001", on: place, reason: "圏外です")
        box.put(item("key-0002", "", photo: photo), on: .group("g1"))
        box.failed("key-0002", on: .group("g1"), reason: "混み合っています")

        let again = launch(as: "a")
        let message = try XCTUnwrap(again.items(on: place).first, "終了したら、送れなかった文が消えた")
        XCTAssertEqual(message.text, "集合は9時")
        XCTAssertEqual(message.phase, .failed("圏外です"))
        let quoted = try XCTUnwrap(again.items(on: .group("g1")).first)
        XCTAssertEqual(quoted.photo, photo)
        XCTAssertTrue(quoted.attached)
        // 会話の控えに戻すと、同じ鍵のまま送り直せる（サーバーは同じ鍵の1通を二度入れない）
        var log = DMThreadLog()
        log.adopt(again.items(on: place))
        XCTAssertEqual(log.retryItem("key-0001")?.clientId, "key-0001", "鍵が替わると二重に届く")
    }

    /// 送っている途中で終了した1通は「送れませんでした」で戻る（送信中のままだと、送り直せず次も送れない）
    func testMessageInFlightAtTerminationComesBackAsFailed() {
        launch(as: "a").put(item("key-0001"), on: place)
        XCTAssertEqual(launch(as: "a").items(on: place).map(\.phase), [.failed(DMText.sendFailed)])
    }

    /// 届いた・消した・会話を消した通は、開き直しても戻らない。何も残らなければファイルも無い
    func testSettledMessagesDoNotComeBack() {
        let box = launch(as: "a")
        for id in ["key-0001", "key-0002", "key-0003"] { box.put(item(id), on: place) }
        box.put(item("key-0004"), on: .group("g1"))
        box.delivered("key-0001", on: place,
                      message: DMMessage(id: "key-0001", from: "a", mine: true, text: "やあ", t: "2026-12-22T00:00:00.000Z"))
        box.remove(["key-0002"], on: place)
        XCTAssertEqual(launch(as: "a").items(on: place).map(\.clientId), ["key-0003"])
        box.withdrawn("key-0003", on: place)
        box.removeAll(on: .group("g1"))
        XCTAssertEqual(launch(as: "a").items(on: .group("g1")), [])
        XCTAssertEqual(files, [])
    }

    /// 旅行プランの共有を待つ間に終了したら、知らせの1通は戻さない（共有していないのに「共有しました」を送らせない）
    func testPlanNoticeIsNotSavedBeforeSharing() {
        let box = launch(as: "a")
        box.put(item("key-0001"), on: place, savesNow: false)
        box.put(item("key-0002"), on: place)
        XCTAssertEqual(box.items(on: place).count, 2)
        XCTAssertEqual(launch(as: "a").items(on: place).map(\.clientId), ["key-0002"])
        box.save("key-0001")
        XCTAssertEqual(launch(as: "a").items(on: place).map(\.clientId), ["key-0001", "key-0002"])
    }

    // MARK: - 人が替わる

    /// 🔴 別の人が入ったら見えず、端末からも消える。a と b の会話は同じ ID なので、残すと b の文として出てしまう
    func testAnotherPersonNeverSeesThem() {
        let box = launch(as: "a")
        box.put(item("key-0001"), on: place)
        // 期限切れで外れたあと、別の人が入る
        box.userChanged(to: nil, mayReturn: true)
        box.userChanged(to: "b")
        XCTAssertEqual(box.items(on: place), [], "前の人の文を次の人に見せた")
        box.put(item("key-0009"), on: place)
        XCTAssertEqual(launch(as: "b").items(on: place).map(\.clientId), ["key-0009"])
        XCTAssertEqual(launch(as: "a").items(on: place), [], "a が入り直したとき、b の文を見せた")
    }

    /// 終了をはさんで別の人が入った（開き直した箱は、前の人が誰かを知らない）
    func testAnotherPersonAfterRelaunch() {
        launch(as: "a").put(item("key-0001"), on: place)
        XCTAssertEqual(launch(as: "b").items(on: place), [])
        XCTAssertEqual(files, [], "前の人の文が端末に残っている")
    }

    /// 本人が押したログアウトでは消す。期限切れと、圏外の起動で誰か分からなかった回は残す（同じ人が入り直せば続きから）
    func testSignOutForgetsButExpiryKeeps() {
        let box = launch(as: "a")
        box.put(item("key-0001"), on: place)
        box.userChanged(to: nil, mayReturn: true)
        box.userChanged(to: "a")
        XCTAssertEqual(box.items(on: place).count, 1)
        // 期限切れのまま終了して開き直し、同じ人が入る
        let expired = launch(as: nil)
        expired.userChanged(to: nil, mayReturn: true)
        XCTAssertEqual(expired.items(on: place), [], "ログインしていないのに出した")
        expired.userChanged(to: "a")
        XCTAssertEqual(expired.items(on: place).count, 1, "期限切れで消えた")

        expired.userChanged(to: nil)
        XCTAssertEqual(expired.items(on: place), [])
        XCTAssertEqual(files, [], "ログアウトしたのに端末に残っている")
        // ログアウトのあとで片づいた通信が、書き戻さない
        expired.failed("key-0001", on: place, reason: "x")
        XCTAssertEqual(launch(as: "a").items(on: place), [])
    }

    /// ログインの状態（`AuthStore`）が箱に人を知らせている: 期限切れは残し、押したログアウトは消す
    func testAuthStoreTellsTheOutbox() async {
        let shared = DMOutbox.shared
        shared.userChanged(to: nil)
        let auth = AuthStore(gateway: AuthStoreGateway(
            isSignedIn: { true }, currentUserId: { "outbox-user" }, currentUsername: { "name" },
            isSessionExpired: { false }, signOut: { .signedOut }, deleteUser: {}, prepare: {}, latch: .forTesting()))
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        auth.trailDefaults = defaults
        auth.consentDefaults = defaults
        auth.externalSignInMemory = ExternalSignInMemory(defaults: defaults)
        await auth.restore()
        let spot = DMOutbox.Place.dm("outbox-user_x")
        shared.put(item("key-0001"), on: spot)
        await auth.expireSession()
        XCTAssertNil(auth.userId)
        await auth.restore()
        XCTAssertEqual(shared.items(on: spot).count, 1, "期限切れで消えた")
        await auth.signOut()
        XCTAssertEqual(shared.items(on: spot), [], "ログアウトしたのに残っている")
        shared.userChanged(to: "outbox-user")
        XCTAssertEqual(shared.items(on: spot), [], "ログアウトしたのに端末に残っている")
        shared.userChanged(to: nil)
    }

    /// 退会した人の分だけを端末から消す
    func testAccountDeletionRemovesOnlyThatPerson() throws {
        let store = DMOutboxStore(root: root)
        store.save([place: [item("key-0001", phase: .failed("x"))]], for: "gone")
        store.save([place: [item("key-0002", phase: .failed("x"))]], for: "stays")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        AccountLocalData.remove(userId: "gone", username: nil, defaults: defaults, dmOutboxRoot: root)
        XCTAssertEqual(try store.load(for: "gone"), [:])
        XCTAssertEqual(try store.load(for: "stays")[place]?.map(\.clientId), ["key-0002"])
    }

    // MARK: - 上限

    /// 30日を過ぎた通は戻さない。会話ごとに20件まで（古い順に外す）。送っている途中の1通は外さない
    func testKeepsUpToThirtyDaysAndTwentyPerConversation() throws {
        XCTAssertEqual(DMOutboxStore.maxAge, 30 * 24 * 3600)
        XCTAssertEqual(DMOutboxStore.maxPerPlace, 20)
        let now = Date()
        let box = launch(as: "a")
        box.put(item("old-0001", at: now.addingTimeInterval(-31 * 24 * 3600), phase: .failed("x")), on: .group("g1"))
        box.put(item("key-0000", at: now.addingTimeInterval(-29 * 24 * 3600)), on: place)
        for n in 1...22 {
            box.put(item(String(format: "key-%04d", n), at: now, phase: .failed("x")), on: place)
        }
        let left = launch(as: "a").items(on: place).map(\.clientId)
        XCTAssertEqual(left.count, 20)
        XCTAssertEqual(left.first, "key-0000", "送っている途中の1通を外した")
        XCTAssertEqual(left.last, "key-0022")
        XCTAssertFalse(left.contains("key-0003"))
        XCTAssertEqual(launch(as: "a").items(on: .group("g1")), [], "古すぎる通が戻った")
    }

    /// 壊れたファイルは空として始め、次の1通から残せる
    func testStartsFreshWhenTheFileIsBroken() throws {
        launch(as: "a").put(item("key-0001"), on: place)
        let file = try XCTUnwrap(files.first)
        try Data("{".utf8).write(to: root.appendingPathComponent(file))
        let box = launch(as: "a")
        XCTAssertEqual(box.items(on: place), [])
        box.put(item("key-0002"), on: place)
        XCTAssertEqual(launch(as: "a").items(on: place).map(\.clientId), ["key-0002"])
    }

    /// アプリの画面が無いまま、通知から書いた返信が送れなかった: 開き直したら会話に残っている
    func testUnsentNotificationReplySurvivesWithoutTheScreen() async throws {
        launch(as: "a").put(item("key-0001"), on: place)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let api = APIClient(baseURL: try XCTUnwrap(URL(string: "https://api.example.test")),
                            tokenProvider: StubTokenProvider(token: "t"), session: URLSession(configuration: config))
        StubProtocol.reset()
        StubProtocol.respond(status: 500, body: "{}")
        let sent = await NotificationActionPerformer.perform(.replyDM(conversationId: "a_b", text: "今から行く"), api: api,
                                                             outbox: launch(as: nil), currentUserId: { "a" })
        XCTAssertFalse(sent)
        XCTAssertEqual(launch(as: "a").items(on: place).map(\.text), ["やあ", "今から行く"])
    }
}
