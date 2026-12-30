import XCTest
@testable import JourneyPhoto

/// 管理トップの「今日やること」（2026-12-30）。新しい通報とご意見の数え方（前に見た時刻から）、札が消えるとき、
/// 読めないときに「無い」と言わないこと、AI の費用、自分の写真を確認待ちに入れないことを確かめる。名前と文は架空
@MainActor
final class AdminTodoTests: XCTestCase {

    private static let now = ServerDate.parse("2026-12-18T03:00:00Z")!
    private let failure = APIError.unreachable

    private func freshStore() -> AdminDeviceStore {
        AdminDeviceStore(defaults: UserDefaults(suiteName: "admin.todo.\(UUID().uuidString)")!, userId: "me")
    }

    private func todo(_ inbox: FakeInbox, usage: FakeUsage = FakeUsage(), store: AdminDeviceStore? = nil) -> AdminTodoModel {
        AdminTodoModel(inbox: inbox, usage: usage, store: store ?? freshStore(), now: Self.now)
    }

    private func report(_ createdAt: String, position: Int = 0) -> AdminReportItem {
        AdminReportItem(day: String(createdAt.prefix(10)), kind: "photo", reason: "spam", createdAt: createdAt, position: position)
    }

    private func opinion(_ id: String, _ createdAt: String, reply: Bool = false) -> AdminFeedbackItem {
        AdminFeedbackItem(id: id, day: String(createdAt.prefix(10)), createdAt: createdAt, text: "文", wantsReply: reply)
    }

    private func usage(ratio: Double?) -> AdminAiUsage {
        AdminAiUsage(thisMonth: .init(month: "2026-12", usedRatio: ratio))
    }

    private func summary(pending: Int = 0, stale: Int = 0) -> AdminSummary {
        AdminSummary(published: 9, today: 0, drafts: 0, featured: 0, pending: pending, staleDrafts: stale)
    }

    private func board(_ todo: AdminTodoModel, _ summary: AdminSummary?) -> AdminTodoItem.Board? {
        let phase: AdminPhotosModel.Phase = summary == nil ? .failed("x") : .loaded(AdminPhotoBook(photos: []))
        return AdminTodoItem.board(phase: phase, summary: summary, todo: todo)
    }

    // MARK: - 数

    func testCountsOnlyWhatArrivedAfterTheLastLook() async {
        let store = freshStore()
        store.save(AdminInboxSeen(at: ServerDate.parse("2026-12-17T00:00:00Z")!), .reports)
        store.save(AdminInboxSeen(at: ServerDate.parse("2026-12-17T00:00:00Z")!), .feedback)
        let inbox = FakeInbox()
        inbox.reports = [.success(.init(items: [report("2026-12-18T01:00:00Z"), report("2026-12-17T02:00:00Z"),
                                                report("2026-12-16T02:00:00Z")], next: "2026-12-04"))]
        inbox.feedback = [.success(.init(items: [opinion("a", "2026-12-18T01:00:00Z", reply: true), opinion("b", "2026-12-17T05:00:00Z"),
                                                 opinion("c", "2026-12-15T05:00:00Z", reply: true)], next: "2026-12-04"))]
        let model = todo(inbox, store: store)
        XCTAssertNil(board(model, summary()), "読む前に札や「ありません」を出している")
        await model.load()
        XCTAssertEqual(model.reports.value, .init(count: 2))
        XCTAssertEqual(model.feedback.value, .init(count: 2, wantsReply: 1), "前に見た意見の返信の希望まで数えている")
        XCTAssertEqual(inbox.cursors, [nil, nil], "前に見た所まで届いたら、続きは読まない")
        XCTAssertEqual(inbox.limits, [50, 50])
    }

    func testFirstTimeOnThisDeviceStartsSevenDaysBackAndStaysThere() async {
        let store = freshStore()
        let inbox = FakeInbox()
        inbox.reports = [.success(.init(items: [report("2026-12-12T00:00:00Z"), report("2026-12-10T00:00:00Z")], next: "2026-12-04"))]
        let model = todo(inbox, store: store)
        await model.load()
        XCTAssertEqual(model.reports.value?.count, 1, "昔の通報を全部「新しい」にしている")
        // 次の日に開いても、見ていないなら位置は動かない
        XCTAssertEqual(store.inboxSeen(.reports, now: Self.now.addingTimeInterval(86_400)), .initial(now: Self.now))
    }

    func testReadsOnUntilTheLastLookWhenItWasLongAgo() async {
        let store = freshStore()
        store.save(AdminInboxSeen(at: ServerDate.parse("2026-11-10T00:00:00Z")!), .reports)
        let inbox = FakeInbox()
        inbox.reports = [.success(.init(items: [], next: "2026-12-04")),
                         .success(.init(items: [report("2026-11-25T00:00:00Z")], next: "2026-11-20")),
                         .success(.init(items: [report("2026-11-09T00:00:00Z")], next: "2026-11-06"))]
        let model = todo(inbox, store: store)
        await model.load()
        XCTAssertEqual(model.reports.value, .init(count: 1), "14日より前に届いた通報を見落としている")
    }

    func testStopsAtFiftyAndSaysOrMore() async {
        let inbox = FakeInbox()
        let items = (0..<50).map { report("2026-12-18T01:00:00Z", position: $0) }
        inbox.reports = [.success(.init(items: items, next: "2026-12-18.50"))]
        let model = todo(inbox)
        await model.load()
        XCTAssertEqual(model.reports.value, .init(count: 50, hasMore: true))
        let item = AdminTodoItem.reports(model.reports.value!)
        XCTAssertEqual(item.number, "50+")
        XCTAssertEqual(item.spokenNumber, "50件以上")
    }

    // MARK: - 見たら消える

    func testListReadToTheLastLookClearsTheCardAndIsRemembered() async {
        let store = freshStore()
        let inbox = FakeInbox()
        inbox.reports = [.success(.init(items: [report("2026-12-18T01:00:00Z"), report("2026-12-17T01:00:00Z")], next: "2026-12-04"))]
        let model = todo(inbox, store: store)
        await model.load()
        // 一覧は読み終えたときに、持っている件と続きの目印を渡す
        let items = [report("2026-12-18T02:00:00Z"), report("2026-12-18T01:00:00Z", position: 1)]
        let list = AdminInboxModel<AdminReportItem>(fetch: { _ in .init(items: items, next: "2026-12-04") }, onRead: { items, next in model.markRead(.reports, items.map(\.arrival), next: next) })
        await list.load()
        XCTAssertEqual(model.reports.value, .init(), "一覧を読んだのに札が残っている")
        XCTAssertEqual(store.inboxSeen(.reports).at, ServerDate.parse("2026-12-18T02:00:00Z"), "見た時刻を覚えていない")
        // 番号でなく時刻で覚えるので、あとから届いた1件だけが「新しい」
        inbox.reports = [.success(.init(items: [report("2026-12-18T02:30:00Z"), report("2026-12-18T02:00:00Z"),
                                                report("2026-12-18T01:00:00Z")], next: "2026-12-04"))]
        let again = todo(inbox, store: store)
        await again.load()
        XCTAssertEqual(again.reports.value?.count, 1)
    }

    /// 端末に書いて読み戻すと、時刻の端数がごくわずかに小さくなることがある。読んだ件を「新しい」に戻さない
    func testSeenReportDoesNotComeBackAfterTheMarkIsReadBack() throws {
        let store = freshStore()
        let base = Self.now.timeIntervalSinceReferenceDate
        let drifted = (1..<1000).lazy.map { Date(timeIntervalSinceReferenceDate: base + Double($0) / 1000) }
            .first { Date(timeIntervalSince1970: $0.timeIntervalSince1970) < $0 }
        let at = try XCTUnwrap(drifted, "下ごしらえ: 読み戻すと小さくなる時刻が見つからない")
        store.save(AdminInboxSeen(at: at), .reports)
        let mark = store.inboxSeen(.reports)
        XCTAssertTrue(mark.isSeen(at), "読んだ件が、開き直すと「新しい」に戻る")
        XCTAssertTrue(mark.isReached(last: at, next: "2026-12-04"))
        XCTAssertFalse(mark.isSeen(at.addingTimeInterval(0.001)), "1ミリ秒あとの件を見落としている")
    }

    func testCardStaysWhileTheListIsNotReadToTheEnd() async {
        let store = freshStore()
        let inbox = FakeInbox()
        inbox.feedback = [.success(.init(items: [opinion("a", "2026-12-18T01:00:00Z")], next: "2026-12-04"))]
        let model = todo(inbox, store: store)
        await model.load()
        model.markRead(.feedback, [AdminArrival(at: ServerDate.parse("2026-12-18T01:00:00Z"))], next: "2026-12-18.30")
        XCTAssertEqual(model.feedback.value?.count, 1, "続きが残っているのに札を消している")
        XCTAssertEqual(store.inboxSeen(.feedback), .initial(now: Self.now))
        model.markRead(.feedback, [AdminArrival(at: ServerDate.parse("2026-12-18T01:00:00Z"))], next: nil)
        XCTAssertEqual(model.feedback.value?.count, 0)
    }

    func testFailedListDoesNotClearTheCard() async {
        let inbox = FakeInbox()
        inbox.reports = [.success(.init(items: [report("2026-12-18T01:00:00Z")], next: "2026-12-04"))]
        let model = todo(inbox)
        await model.load()
        let list = AdminInboxModel<AdminReportItem>(fetch: { _ in throw APIError.unreachable },
                                                    onRead: { items, next in model.markRead(.reports, items.map(\.arrival), next: next) })
        await list.load()
        XCTAssertEqual(model.reports.value?.count, 1, "一覧を読めなかったのに札を消している")
    }

    func testMarksAreKeptPerPersonAndForgottenOnRemoval() {
        let defaults = UserDefaults(suiteName: "admin.todo.\(UUID().uuidString)")!
        let mark = AdminInboxSeen(at: Self.now)
        AdminDeviceStore(defaults: defaults, userId: "u1").save(mark, .reports)
        XCTAssertNotEqual(AdminDeviceStore(defaults: defaults, userId: "u2").inboxSeen(.reports, now: Self.now), mark)
        AdminDeviceStore.removeData(for: "u1", defaults: defaults)
        XCTAssertTrue(defaults.dictionaryRepresentation().keys.filter { $0.contains("u1") }.isEmpty, "退会したのに残っている")
    }

    func testReachedLooksAtTheJapaneseDay() {
        // 日本時間 12月5日 0時ちょうどに見た。続きが12月4日から始まるなら、その日は全部見ている
        let seen = AdminInboxSeen(at: ServerDate.parse("2026-12-04T15:00:00Z")!)
        XCTAssertTrue(seen.isReached(last: nil, next: "2026-12-04"))
        XCTAssertFalse(seen.isReached(last: nil, next: "2026-12-05"))
        XCTAssertFalse(seen.isReached(last: nil, next: "2026-12-05.3"))
        XCTAssertFalse(seen.isReached(last: nil, next: "よめない"))
        XCTAssertTrue(seen.isReached(last: nil, next: nil))
    }

    // MARK: - 札の並び

    func testNothingToDoIsSaidOnlyWhenEverythingWasRead() async {
        let inbox = FakeInbox()
        let model = todo(inbox)
        await model.load()
        XCTAssertEqual(board(model, summary())?.isAllClear, true)
        XCTAssertEqual(board(model, summary(pending: 2))?.items, [.pending(2)], "無い物の札まで出している")

        let broken = FakeInbox()
        broken.reports = [.failure(failure)]
        let partial = todo(broken, usage: FakeUsage(result: .failure(failure)))
        await partial.load()
        let shown = board(partial, summary())
        XCTAssertEqual(shown?.isAllClear, false, "読めていないのに「ありません」と言っている")
        XCTAssertEqual(shown?.failed, ["通報", "AI の費用"])
        XCTAssertEqual(AdminTodoText.failed(shown?.failed ?? []), "通報、AI の費用を読み込めませんでした")
        // もう一度: 読めなかったものだけを読む
        broken.reports = [.success(.init(items: [], next: nil))]
        let feedbackReads = broken.feedbackCount
        await partial.retry()
        XCTAssertEqual(broken.feedbackCount, feedbackReads, "読めている物まで読み直している")
        XCTAssertEqual(board(partial, summary())?.failed, ["AI の費用"])
    }

    func testUnreadablePhotoRowsAreNotNothingToDo() async {
        let model = todo(FakeInbox())
        await model.load()
        let shown = AdminTodoItem.board(phase: .loaded(AdminPhotoBook(photos: [], dropped: 1)), summary: summary(), todo: model)
        XCTAssertEqual(shown?.isAllClear, false, "読めない写真があるのに「ありません」と言っている")
        XCTAssertEqual(shown?.unreadable, 1)
    }

    func testPhotosThatCouldNotBeReadAreShownAsUnknown() async {
        let model = todo(FakeInbox())
        await model.load()
        let shown = board(model, nil)
        XCTAssertEqual(shown?.items, [.pending(nil)])
        XCTAssertEqual(shown?.isAllClear, false)
        XCTAssertEqual(AdminTodoItem.pending(nil).number, "—")
    }

    func testOrderAndWordsOfTheCards() async {
        let inbox = FakeInbox()
        inbox.reports = [.success(.init(items: [report("2026-12-18T01:00:00Z")], next: nil))]
        inbox.feedback = [.success(.init(items: [opinion("a", "2026-12-18T01:00:00Z", reply: true)], next: nil))]
        let model = todo(inbox, usage: FakeUsage(result: .success(usage(ratio: 0.83))))
        await model.load()
        let items = board(model, summary(pending: 1, stale: 2))?.items ?? []
        XCTAssertEqual(items.map(\.identifier), ["admin.todo.pending", "admin.todo.reports", "admin.todo.feedback",
                                                 "admin.todo.ai", "admin.todo.stale"])
        guard items.count == 5 else { return }
        XCTAssertEqual(items[2].detail, "1件は返信を希望")
        XCTAssertEqual(items[3].number, "83%")
        XCTAssertEqual(items[3].detail, "月の枠が近づいています（80%を超えました）")
        for item in items { XCTAssertFalse((item.title + item.detail).contains("・")) }
    }

    func testAiAlertOnlyWhenCloseAndUnknownIsNotSilence() {
        func alert(_ ratio: Double?) -> AdminTodoModel.Read<AdminTodoModel.AiAlert?> { AdminTodoModel.alert(.init(usedRatio: ratio)) }
        XCTAssertEqual(alert(0.79), .loaded(nil))
        XCTAssertEqual(alert(0.8), .loaded(.init(ratio: 0.8, level: .near)))
        XCTAssertEqual(alert(1), .loaded(.init(ratio: 1, level: .reached)))
        XCTAssertEqual(alert(nil), .failed, "割合が読めないのに、何も無いことにしている")
        XCTAssertEqual(AdminTodoModel.alert(nil), .loaded(nil), "まだ使っていない月")
    }

    // MARK: - 自分の写真

    func testMyOwnPhotosAreNotInTheReviewList() async throws {
        let json = """
        [{"id":"mine","src":"https://cdn.example.test/m.jpg","userId":"me","createdAt":"2026-12-18T01:00:00Z"},
         {"id":"mine-old","src":"https://cdn.example.test/n.jpg","uploadedBy":"me","createdAt":"2026-12-17T01:00:00Z"},
         {"id":"other","src":"https://cdn.example.test/o.jpg","userId":"u2","createdAt":"2026-12-16T01:00:00Z"},
         {"id":"nobody","src":"https://cdn.example.test/p.jpg","createdAt":"2026-12-16T00:00:00Z"}]
        """
        let list = try JSONDecoder().decode(LenientPhotoList.self, from: Data(json.utf8))
        let model = AdminPhotosModel(service: FakeAdminService(listResult: .success(AdminPhotoBook(photos: list.photos))),
                                     store: freshStore(), me: "me", now: { Self.now })
        await model.load()
        XCTAssertEqual(model.allRows().map(\.id), ["other", "nobody"], "自分の写真が確認待ちに入っている")
        XCTAssertEqual(model.summary?.pending, 2)
        XCTAssertEqual(model.summary?.published, 4, "公開の写真の数からは外さない")
        await model.setFeatured("mine", true)
        XCTAssertEqual(model.summary?.pending, 2, "操作のあとで自分の写真が確認待ちに戻っている")
        await model.load(force: true)
        XCTAssertEqual(model.summary?.pending, 2)
    }
}

/// 試験用の意見箱と通報の口。決めた答えを順に返す（無くなったら空）
private final class FakeInbox: AdminInboxServing, @unchecked Sendable {
    private let lock = NSLock()
    var reports: [Result<AdminInboxPage<AdminReportItem>, Error>] = []
    var feedback: [Result<AdminInboxPage<AdminFeedbackItem>, Error>] = []
    private(set) var cursors: [String?] = []
    private(set) var limits: [Int] = []
    private(set) var feedbackCount = 0

    func feedback(before: String?, limit: Int) async throws -> AdminInboxPage<AdminFeedbackItem> {
        try lock.withLock {
            cursors.append(before); limits.append(limit); feedbackCount += 1
            return feedback.isEmpty ? .success(.init(items: [], next: nil)) : feedback.removeFirst()
        }.get()
    }

    func reports(before: String?, limit: Int) async throws -> AdminInboxPage<AdminReportItem> {
        try lock.withLock {
            cursors.append(before); limits.append(limit)
            return reports.isEmpty ? .success(.init(items: [], next: nil)) : reports.removeFirst()
        }.get()
    }
}

private struct FakeUsage: AdminAiUsageServing {
    var result: Result<AdminAiUsage, APIError> = .success(AdminAiUsage())
    func load(people: Bool) async throws -> AdminAiUsage { try result.get() }
}
