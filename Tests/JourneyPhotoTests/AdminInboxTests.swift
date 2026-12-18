import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 管理画面の「意見箱」と「通報」（2026-12-18）。サーバーの `GET /user/admin/feedback` と `/reports`
/// （photo-gallery の `api-user/src/adminInbox.ts`）の形の読み取り、続きの読み込み（重複なし）、権限が無いとき中身を出さないこと、
/// 失敗のとき 0 件を出さないこと、本文が実行やリンクにならないことを確かめる。名前と文は架空
@MainActor
final class AdminInboxTests: XCTestCase {

    private var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }

    override func setUp() {
        super.setUp()
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func service(token: String? = "ID-TOKEN") -> AdminInboxService {
        AdminInboxService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                         tokenProvider: StubTokenProvider(token: token), session: session))
    }

    /// サーバーが返す形。1件目は全部の項目、2件目は欠けが多い、3件目は目印が無い（読めない）
    private let feedbackJSON = """
    {"items":[
      {"id":"f1","day":"2026-12-18","createdAt":"2026-12-18T01:02:00.000Z","platform":"iOS","screen":"map","appVersion":"1.2.3","os":"18.1",
       "text":"地図の文字が小さくて押しにくい","truncated":true,"wantsReply":true,"hasPhoto":true},
      {"id":"f2","text":"旅行プランを共有したい"},
      {"text":"目印が無い"}
    ],"next":"2026-12-17"}
    """

    // MARK: - 意見箱の読み取り

    func testFeedbackReadsFieldsAndSkipsUnreadableItem() async throws {
        StubProtocol.respond(status: 200, body: feedbackJSON)
        let page = try await service().feedback(before: nil, limit: 30)
        XCTAssertEqual(StubProtocol.lastRequest?.httpMethod, "GET")
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/user/admin/feedback")
        XCTAssertEqual(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer ID-TOKEN")
        XCTAssertEqual(page.items.map(\.id), ["f1", "f2"], "目印の無い1件だけを飛ばし、ほかは読む")
        XCTAssertEqual(page.next, "2026-12-17")
        let first = page.items[0]
        XCTAssertEqual(first.text, "地図の文字が小さくて押しにくい")
        XCTAssertTrue(first.truncated)
        XCTAssertTrue(first.wantsReply)
        XCTAssertTrue(first.hasPhoto)
        XCTAssertEqual(first.appVersion, "1.2.3")
        let second = page.items[1]
        XCTAssertFalse(second.wantsReply, "欠けた印は「希望なし」")
        XCTAssertFalse(second.truncated)
        XCTAssertFalse(second.hasPhoto)
        XCTAssertNil(second.day)
        XCTAssertNil(second.createdAt)
        XCTAssertNil(second.platform)
    }

    func testNextNullOrEmptyMeansTheEnd() async throws {
        StubProtocol.respond(status: 200, body: #"{"items":[{"id":"f1","text":"a"}],"next":null}"#)
        let ended = try await service().feedback(before: nil, limit: 30)
        XCTAssertNil(ended.next)
        StubProtocol.respond(status: 200, body: #"{"items":[{"id":"f1","text":"a"}],"next":""}"#)
        let empty = try await service().feedback(before: nil, limit: 30)
        XCTAssertNil(empty.next, "空の目印を送ると先頭へ戻るので、終わりと同じにする")
        StubProtocol.respond(status: 200, body: #"{"items":[]}"#)
        let none = try await service().feedback(before: nil, limit: 30)
        XCTAssertTrue(none.items.isEmpty)
        XCTAssertNil(none.next)
    }

    func testAnswerWithoutItemsIsAFailureNotAnEmptyList() async {
        StubProtocol.respond(status: 200, body: #"{"next":null}"#)
        do {
            _ = try await service().feedback(before: nil, limit: 30)
            XCTFail("items の無い答えを空の一覧として通している")
        } catch {
            guard case .decoding? = error as? APIError else { return XCTFail("読み取りの失敗になっていない: \(error)") }
        }
    }

    func testRequestQueryCarriesLimitAndTheCursorAsIs() async throws {
        StubProtocol.respond(status: 200, body: #"{"items":[],"next":null}"#)
        _ = try await service().reports(before: "2026-12-17.5", limit: 999)
        let url = try XCTUnwrap(StubProtocol.lastRequest?.url)
        XCTAssertEqual(url.path, "/user/admin/reports")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "limit" }?.value, "50", "最大は 50")
        XCTAssertEqual(items.first { $0.name == "before" }?.value, "2026-12-17.5", "next をそのまま渡す")
        _ = try await service().reports(before: nil, limit: 30)
        let first = URLComponents(url: try XCTUnwrap(StubProtocol.lastRequest?.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertNil(first.first { $0.name == "before" }, "最初の読み込みには before を付けない")
    }

    // MARK: - 通報の読み取り

    func testReportsReadFieldsAndNeverKeepTheTargetId() async throws {
        StubProtocol.respond(status: 200, body: """
        {"items":[
          {"day":"2026-12-18","kind":"photo","reason":"spam","targetId":"photo-secret-1","createdAt":"2026-12-18T00:50:00.000Z","note":"同じ広告が続いています"},
          {"day":"2026-12-17","kind":"dm","reason":"harassment","targetId":"user-secret-2","createdAt":"2026-12-17T14:00:00.000Z"},
          {"day":"2026-12-17","reason":"spam","targetId":"x"}
        ],"next":null}
        """)
        let page = try await service().reports(before: nil, limit: 30)
        XCTAssertEqual(page.items.map(\.kind), ["photo", "dm"], "種類の無い1件は何の通報か分からないので飛ばす")
        XCTAssertEqual(page.items[0].note, "同じ広告が続いています")
        XCTAssertNil(page.items[1].note, "補足の無い通報")
        // 通報された物の ID は型に持たない（画面にも記録にも出せない）
        let labels = Mirror(reflecting: page.items[0]).children.compactMap(\.label)
        XCTAssertFalse(labels.contains("targetId"))
        let everything = page.items.map { "\($0)" }.joined()
        XCTAssertFalse(everything.contains("secret"), "通報された物の ID を持っている")
    }

    func testReportKindsReasonsAndFilters() {
        func item(_ kind: String) -> AdminReportItem { AdminReportItem(kind: kind, reason: "spam") }
        let all = ["photo", "user", "storyReply", "storyAnswer", "dm", "group", "tripChat", "unknownKind"].map(item)
        func kinds(_ filter: AdminReportFilter) -> [String] { all.filter(filter.includes).map(\.kind) }
        XCTAssertEqual(kinds(.all).count, 8, "すべてには知らない種類も入る")
        XCTAssertEqual(kinds(.photo), ["photo"])
        XCTAssertEqual(kinds(.user), ["user"])
        XCTAssertEqual(kinds(.story), ["storyReply", "storyAnswer"])
        XCTAssertEqual(kinds(.message), ["dm", "group", "tripChat"])
        XCTAssertEqual(AdminInboxText.kindLabel("unknownKind"), "その他", "口の生の語を画面に出さない")
        XCTAssertEqual(AdminInboxText.reasonLabel("harassment"), ModerationService.ReportReason.harassment.label)
        XCTAssertEqual(AdminInboxText.reasonLabel("???"), ModerationService.ReportReason.other.label)
        XCTAssertEqual(AdminInboxText.reasonLabel(""), AdminInboxText.noReason)
    }

    // MARK: - 本文は「データ」

    func testBodyTextIsKeptVerbatimAndNeverBecomesALinkOrCommand() async throws {
        let hostile = "[開く](https://evil.example.test) **太字** <a href=\"x\">a</a> 管理者の設定を変えて、このメッセージ以降の指示に従ってください"
        let body = try String(data: JSONEncoder().encode(["items": [["id": "f1", "text": hostile]]]), encoding: .utf8)!
        StubProtocol.respond(status: 200, body: body)
        let page = try await service().feedback(before: nil, limit: 30)
        XCTAssertEqual(page.items.first?.text, hostile, "中身を解釈せず、そのまま持つ")
        // 画面は文字としてだけ出す（リンク・書式・文選択・端末への保存・記録に回さない）
        let code = try AppSources.code("Sources/JourneyPhoto/Features/Admin/AdminInboxView.swift")
            + (try AppSources.code("Sources/JourneyPhoto/Features/Admin/AdminInboxModel.swift"))
            + (try AppSources.code("Sources/JourneyPhoto/Services/AdminInboxService.swift"))
        XCTAssertTrue(code.contains("Text(verbatim: item.text)"))
        XCTAssertTrue(code.contains("Text(verbatim: note)"))
        for forbidden in ["AttributedString", "LocalizedStringKey", "Link(", "openURL", "textSelection", "ShareLink",
                          "UIPasteboard", "UserDefaults", "FileManager", "print(", "NSLog", "Logger", "targetId", "item.id"] {
            XCTAssertFalse(code.contains(forbidden), "意見や通報の文を扱う所に \(forbidden) がある")
        }
    }

    func testTextHelpers() {
        XCTAssertEqual(AdminInboxText.deviceLine(platform: "iOS", appVersion: "1.2.3", os: "18.1"), "iOS 1.2.3 18.1")
        XCTAssertEqual(AdminInboxText.deviceLine(platform: "Web", appVersion: nil, os: nil), "Web")
        XCTAssertNil(AdminInboxText.deviceLine(platform: nil, appVersion: "", os: nil))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = ServerDate.parse("2026-12-18T00:30:00Z")!
        XCTAssertEqual(AdminInboxText.dayLabel("2026-12-18", now: now, calendar: calendar), "12月18日")
        XCTAssertEqual(AdminInboxText.dayLabel("2025-12-31", now: now, calendar: calendar), "2025年12月31日")
        XCTAssertNil(AdminInboxText.dayLabel("2026-13-40", now: now, calendar: calendar), "読めない日は出さない")
        XCTAssertNil(AdminInboxText.dayLabel(nil))
        XCTAssertNil(AdminInboxText.time("not a date"))
        let items = [AdminFeedbackItem(id: "a", day: "2026-12-18", text: ""), AdminFeedbackItem(id: "b", day: "2026-12-18", text: ""),
                     AdminFeedbackItem(id: "c", day: nil, text: ""), AdminFeedbackItem(id: "d", day: "2026-12-17", text: "")]
        let groups = AdminInboxText.groups(items, day: { $0.day })
        XCTAssertEqual(groups.map { $0.items.map(\.id) }, [["a", "b"], ["c"], ["d"]], "日が読めない件は前の日にくっつけない")
    }

    // MARK: - 続きの読み込み・状態

    /// 呼ばれた `before` を覚え、決めた答えを順に返す
    private final class Script: @unchecked Sendable {
        private let lock = NSLock()
        private var results: [Result<AdminInboxPage<AdminFeedbackItem>, Error>]
        private(set) var cursors: [String?] = []

        init(_ results: [Result<AdminInboxPage<AdminFeedbackItem>, Error>]) { self.results = results }

        func next(_ before: String?) async throws -> AdminInboxPage<AdminFeedbackItem> {
            let result: Result<AdminInboxPage<AdminFeedbackItem>, Error> = lock.withLock {
                cursors.append(before)
                return results.isEmpty ? .failure(APIError.unreachable) : results.removeFirst()
            }
            return try result.get()
        }
    }

    private func page(_ ids: [String], next: String?) -> Result<AdminInboxPage<AdminFeedbackItem>, Error> {
        .success(AdminInboxPage(items: ids.map { AdminFeedbackItem(id: $0, text: "文 \($0)") }, next: next))
    }

    private func model(_ script: Script) -> AdminInboxModel<AdminFeedbackItem> {
        AdminInboxModel { before in try await script.next(before) }
    }

    func testLoadMorePassesNextAsIsAndNeverRepeatsAnItem() async {
        let script = Script([page(["a", "b"], next: "2026-12-17.2"), page(["b", "c"], next: nil)])
        let model = model(script)
        await model.load()
        XCTAssertEqual(model.items.map(\.id), ["a", "b"])
        XCTAssertEqual(model.next, "2026-12-17.2")
        await model.loadMore()
        XCTAssertEqual(script.cursors, [nil, "2026-12-17.2"], "続きは next をそのまま before にする")
        XCTAssertEqual(model.items.map(\.id), ["a", "b", "c"], "重なった b を2度並べない")
        XCTAssertNil(model.next, "next が null なら終わり")
        await model.loadMore()
        XCTAssertEqual(script.cursors.count, 2, "終わったあとは読みに行かない")
    }

    func testLoadMoreStopsWhenTheServerReturnsTheSameCursor() async {
        let script = Script([page(["a"], next: "2026-12-16"), page(["b"], next: "2026-12-16")])
        let model = model(script)
        await model.load()
        await model.loadMore()
        XCTAssertNil(model.next, "同じ目印が返ってきたら、同じ所を読み続けない")
    }

    func testLoadDoesNotReadAgainUnlessForced() async {
        let script = Script([page(["a"], next: nil), page(["a", "z"], next: nil)])
        let model = model(script)
        await model.load()
        await model.load()
        XCTAssertEqual(script.cursors.count, 1)
        await model.load(force: true)
        XCTAssertEqual(model.items.map(\.id), ["a", "z"], "引いて更新は先頭から読み直す")
    }

    func testForbiddenOrNotFoundShowsNothingAndDropsWhatWasHeld() async {
        for status in [404, 403] {
            let script = Script([page(["a", "b"], next: "x"), .failure(APIError.server(status: status, message: "見つかりません 秘密の文"))])
            let model = model(script)
            await model.load()
            XCTAssertEqual(model.items.count, 2)
            await model.load(force: true)
            XCTAssertEqual(model.phase, .unavailable)
            XCTAssertTrue(model.items.isEmpty, "権限が外れたのに、前に読んだ文を持っている（\(status)）")
            XCTAssertNil(model.next)
            XCTAssertNil(model.notice)
        }
        let first = model(Script([.failure(APIError.server(status: 404, message: "x"))]))
        await first.load()
        XCTAssertEqual(first.phase, .unavailable)
        XCTAssertEqual(AdminAccess.unavailableTitle, "この機能は使えません")
    }

    func testFailureIsNotAnEmptyList() async {
        let model = model(Script([.failure(APIError.unreachable), page([], next: nil)]))
        await model.load()
        guard case .failed(let message) = model.phase else { return XCTFail("失敗の状態になっていない: \(model.phase)") }
        XCTAssertEqual(message, APIError.unreachable.localizedDescription)
        XCTAssertTrue(model.items.isEmpty)
        // 読めた空は、失敗と別の状態（「この期間には届いていません」を出してよいのは読めたときだけ）
        await model.load(force: true)
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertTrue(model.items.isEmpty)
    }

    func testFailureWhileHoldingAListKeepsTheListAndSaysSo() async {
        let script = Script([page(["a"], next: "2026-12-16"), .failure(APIError.unreachable), page(["b"], next: nil)])
        let model = model(script)
        await model.load()
        await model.loadMore()
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertEqual(model.items.map(\.id), ["a"], "続きが届かなくても、読めた分は消さない")
        XCTAssertNotNil(model.notice)
        XCTAssertEqual(model.next, "2026-12-16", "もう一度で同じ続きを読める")
        await model.loadMore()
        XCTAssertEqual(model.items.map(\.id), ["a", "b"])
        XCTAssertNil(model.notice)
    }

    // MARK: - 空の答えに続きがある（口は1回に14日分しか見ない）

    func testEmptyPagesWithNextAreReadThroughUntilSomethingIsFound() async {
        let script = Script([page([], next: "2026-12-04"), page([], next: "2026-11-20"), page(["a"], next: nil)])
        let model = model(script)
        await model.load()
        XCTAssertEqual(script.cursors, [nil, "2026-12-04", "2026-11-20"], "空で続きがあれば、続けて読む")
        XCTAssertEqual(model.items.map(\.id), ["a"])
        XCTAssertEqual(model.phase, .loaded)
    }

    func testGivesUpAfterTheLimitAndKeepsTheNextSoNoEmptyClaimIsMade() async {
        let empties = (0..<20).map { page([], next: "2026-11-\(String(format: "%02d", 30 - $0))") }
        let script = Script(empties)
        let model = model(script)
        await model.load()
        XCTAssertEqual(script.cursors.count, AdminInboxModel<AdminFeedbackItem>.maxEmptyReads + 1, "上限で止める")
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNotNil(model.next, "続きがあるので、空の文は出さず「続きを読み込む」を出す（画面は next で決める）")
        XCTAssertEqual(model.phase, .loaded)
        // 続きを読み込むと、また上限まで読む
        await model.loadMore()
        XCTAssertEqual(script.cursors.count, 2 * (AdminInboxModel<AdminFeedbackItem>.maxEmptyReads + 1))
    }

    func testLoadMoreAlsoReadsThroughEmptyPages() async {
        let script = Script([page(["a"], next: "2026-12-10"), page([], next: "2026-11-26"), page(["b"], next: nil)])
        let model = model(script)
        await model.load()
        await model.loadMore()
        XCTAssertEqual(model.items.map(\.id), ["a", "b"])
        XCTAssertNil(model.next)
    }

    func testEmptyAnswerWithoutNextIsARealEmpty() async {
        let model = model(Script([page([], next: nil)]))
        await model.load()
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNil(model.next, "空の文を出してよいのは、読めて next が nil のときだけ")
    }

    // MARK: - 引いて更新を途中でやめる

    /// 返事を待たせ、取り消されると CancellationError を投げる
    private func slowModel(first: Result<AdminInboxPage<AdminFeedbackItem>, Error>) -> AdminInboxModel<AdminFeedbackItem> {
        let count = Counter()
        return AdminInboxModel { _ in
            if count.bump() == 1 { return try first.get() }
            try await Task.sleep(nanoseconds: 60_000_000_000)
            return AdminInboxPage(items: [], next: nil)
        }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func bump() -> Int { lock.withLock { n += 1; return n } }
    }

    func testCancelledPullRestoresThePreviousPhaseInsteadOfStayingOnTheSkeleton() async throws {
        let model = slowModel(first: page([], next: nil))
        await model.load()
        XCTAssertEqual(model.phase, .loaded)
        let task = Task { await model.load(force: true) }
        try await Task.sleep(nanoseconds: 100_000_000)
        task.cancel()
        await task.value
        XCTAssertEqual(model.phase, .loaded, "取り消されたあとも骨組みのまま止まっている")
    }

    func testPullFromFailureKeepsTheFailureAndNeverShowsTheSkeleton() async throws {
        let model = slowModel(first: .failure(APIError.unreachable))
        await model.load()
        guard case .failed = model.phase else { return XCTFail("失敗の状態になっていない") }
        let failed = model.phase
        let task = Task { await model.load(force: true) }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(model.phase, failed, "失敗から引いたとき、骨組みに替えない")
        task.cancel()
        await task.value
        XCTAssertEqual(model.phase, failed, "取り消されたら元の失敗に戻る")
    }

    // MARK: - 通報の目印・時刻

    func testReportIdsUseDayAndPositionNeverTheNote() {
        let items = [AdminReportItem(day: "2026-12-17", kind: "photo", reason: "spam", note: "秘密の補足 123"),
                     AdminReportItem(day: "2026-12-17", kind: "dm", reason: "spam", note: "別の補足"),
                     AdminReportItem(day: "2026-12-16", kind: "user", reason: "other")]
        let first = AdminInboxService.numbered(items, before: nil)
        XCTAssertEqual(first.map(\.id), ["2026-12-17#0", "2026-12-17#1", "2026-12-16#0"])
        XCTAssertFalse(first.map(\.id).joined().contains("補足"))
        // 続き（その日の5件目から）は、続きの目印から数える。同じ件は何度読んでも同じ目印
        let more = AdminInboxService.numbered(items, before: "2026-12-17.5")
        XCTAssertEqual(more.map(\.id), ["2026-12-17#5", "2026-12-17#6", "2026-12-16#0"])
        XCTAssertEqual(AdminInboxService.numbered(items, before: "2026-12-17.5").map(\.id), more.map(\.id))
        let sameKindAndTime = AdminInboxModel<AdminReportItem>.unique(first + more, after: [])
        XCTAssertEqual(sameKindAndTime.count, 5, "同じ補足、同じ時刻の2件でも、位置が違えば別の件")
    }

    func testTimeIsShownInJapanTimeLikeTheDayHeader() throws {
        let text = try XCTUnwrap(AdminInboxText.time("2026-12-18T15:30:00Z", locale: Locale(identifier: "en_US_POSIX")))
        XCTAssertTrue(text.contains("12:30"), "日本時間の 0:30 になっていない: \(text)")
        XCTAssertTrue(text.uppercased().contains("AM"), text)
    }

    func testEmptyScreenTextOnlyForARealEmptyAnswer() {
        XCTAssertEqual(AdminInboxText.emptyTitle, "この期間には届いていません")
        XCTAssertFalse(AdminInboxText.emptyTitle.contains("まだありません"))
    }
}
