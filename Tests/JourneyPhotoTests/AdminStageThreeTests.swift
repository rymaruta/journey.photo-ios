import XCTest
import LocalAuthentication
@testable import JourneyPhoto

/// 管理画面の第1段階の積み残し（2026-12-18・案 `iOS 管理画面案`）。
/// 投稿の推移（直近14日・公開の写真だけ・端末の暦）、おすすめを付けた日（`featuredAt`）、
/// 入るときの端末の確認（Face ID かパスコード・5分は確かめ直さない・手段が無ければ確かめず入れる）の流れを確かめる。名前は架空
@MainActor
final class AdminStageThreeTests: XCTestCase {

    private static let now = ServerDate.parse("2026-12-18T00:30:00Z")!

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func context(zone: String = "UTC", deleting: Set<String> = []) -> AdminFilterContext {
        AdminFilterContext(now: Self.now, calendar: calendar(zone), review: .initial(now: Self.now), deleting: deleting)
    }

    /// サーバーが返す形の一覧を、本物と同じ緩い読み方で読む
    private func book(_ json: String) throws -> AdminPhotoBook {
        let list = try JSONDecoder().decode(LenientPhotoList.self, from: Data(json.utf8))
        return AdminPhotoBook(photos: list.photos, dropped: list.dropped)
    }

    private func row(_ id: String, at createdAt: String, extra: String = "") -> String {
        #"{"id":"\#(id)","src":"https://cdn.example.test/\#(id).jpg","createdAt":"\#(createdAt)"\#(extra)}"#
    }

    private func makeModel(_ book: AdminPhotoBook) -> AdminPhotosModel {
        let defaults = UserDefaults(suiteName: "admin.stage3.\(UUID().uuidString)")!
        return AdminPhotosModel(service: FakeAdminService(listResult: .success(book)),
                                store: AdminDeviceStore(defaults: defaults, userId: "t"),
                                now: { Self.now }, deleteWait: .milliseconds(5))
    }

    // MARK: - 投稿の推移

    func testTrendCountsOnlyPublicPhotosPerDayForFourteenDays() throws {
        let book = try book("[" + [
            row("a", at: "2026-12-18T00:10:00.000Z"),                                     // 今日
            row("b", at: "2026-12-18T00:20:00.000Z"),                                     // 今日
            row("c", at: "2026-12-17T08:00:00.000Z"),                                     // 昨日
            row("draft", at: "2026-12-18T00:05:00.000Z", extra: #","published":false"#),   // 下書きは数えない
            row("follow", at: "2026-12-18T00:06:00.000Z", extra: #","audience":"followers""#), // 公開範囲を絞った写真は数えない
            row("first", at: "2026-12-05T12:00:00.000Z"),                                 // 13日前＝窓の最初の日
            row("old", at: "2026-12-04T23:59:00.000Z"),                                   // 14日前＝窓の外
        ].joined(separator: ",") + "]")
        let trend = AdminPostTrend(book: book, context: context())
        XCTAssertEqual(trend.days.count, 14)
        XCTAssertEqual(trend.days.last?.count, 2, "今日は公開の2枚だけ")
        XCTAssertEqual(trend.days[12].count, 1, "昨日")
        XCTAssertEqual(trend.days.first?.count, 1, "窓の最初の日")
        XCTAssertEqual(trend.total, 4, "下書き、範囲を絞った写真、窓の外は数えない")
        XCTAssertEqual(trend.peak, 2)
        XCTAssertEqual(trend.days.map(\.start), trend.days.map(\.start).sorted(), "古い日から新しい日の順")
    }

    func testTrendUsesTheDeviceCalendarDay() throws {
        // 2026-12-17T16:00Z は、東京では12/18 01:00（今日）、UTC では12/17（昨日）
        let book = try book("[" + row("x", at: "2026-12-17T16:00:00.000Z") + "]")
        XCTAssertEqual(AdminPostTrend(book: book, context: context(zone: "Asia/Tokyo")).days.last?.count, 1)
        XCTAssertEqual(AdminPostTrend(book: book, context: context(zone: "UTC")).days.last?.count, 0)
    }

    func testTrendLeavesOutPhotosBeingDeletedAndRemembersDroppedRows() throws {
        let book = try book("[" + row("a", at: "2026-12-18T00:10:00.000Z") + #",{"id":"bad","src":12}"#  + "]")
        XCTAssertEqual(book.dropped, 1)
        let trend = AdminPostTrend(book: book, context: context(deleting: ["a"]))
        XCTAssertEqual(trend.total, 0, "消す予定の写真は数えない")
        XCTAssertEqual(trend.unreadable, 1, "読めなかった行は、少なく出ることを画面で言うために持つ")
    }

    func testTrendCountsPublicPhotosWithoutAReadableTimeAsUnreadable() throws {
        let book = try book("[" + [
            row("a", at: "2026-12-18T00:10:00.000Z"),
            row("nodate", at: "not-a-date"),
            row("draftNodate", at: "not-a-date", extra: #","published":false"#),
        ].joined(separator: ",") + "]")
        let trend = AdminPostTrend(book: book, context: context())
        XCTAssertEqual(trend.total, 1)
        XCTAssertEqual(trend.unreadable, 1, "時刻が読めない公開の写真は、数に入らないので言う（下書きは数えない）")
    }

    func testTrendAgreesWithTheLatestFilterForEveryRow() throws {
        let book = try book("[" + [
            row("a", at: "2026-12-18T00:10:00.000Z"),
            row("b", at: "2026-12-17T00:10:00.000Z", extra: #","published":false"#),
            row("c", at: "2026-12-16T00:10:00.000Z", extra: #","audience":"closeFriends""#),
            row("d", at: "2026-12-15T00:10:00.000Z"),
        ].joined(separator: ",") + "]")
        let c = context()
        XCTAssertEqual(AdminPostTrend(book: book, context: c).total, book.count(for: .latest, c), "新着の札と同じ決まり")
    }

    func testUnreadableSentenceIsTheSameOnTopAndList() {
        XCTAssertFalse(AdminText.unreadablePhotos(2).contains("形"))
        XCTAssertTrue(AdminText.unreadablePhotos(2).contains(L("読み込めなかった写真", "couldn't be loaded")))
    }

    func testSignOutForgetsTheEntranceConfirmation() async {
        let d = UserDefaults(suiteName: "admin.stage3.auth.\(UUID().uuidString)")!
        let auth = AuthStore(gateway: AuthStoreGateway(
            isSignedIn: { true }, currentUserId: { "u1" }, currentUsername: { "name-u1" },
            isSessionExpired: { false }, signOut: { .signedOut }, deleteUser: {}, prepare: {}, latch: .forTesting()))
        auth.trailDefaults = d
        auth.consentDefaults = d
        auth.externalSignInMemory = ExternalSignInMemory(defaults: d)
        await auth.restore()
        DeviceOwnerAuthMemory.shared.record(Date())
        XCTAssertTrue(DeviceOwnerAuthMemory.shared.isFresh(now: Date(), within: 300), "下ごしらえ")
        await auth.signOut()
        XCTAssertFalse(DeviceOwnerAuthMemory.shared.isFresh(now: Date(), within: 300), "ログアウトしても5分の猶予が残った")
    }

    func testAgoFromDateMatchesAgoFromText() {
        let iso = "2026-12-16T03:00:00.000Z"
        let c = calendar("UTC")
        XCTAssertEqual(RelativeTime.ago(ServerDate.parse(iso)!, now: Self.now, calendar: c),
                       RelativeTime.ago(iso, now: Self.now, calendar: c))
    }

    func testModelHasNoTrendUntilLoadedAndKeepsNoneWhenFailed() async throws {
        let loading = makeModel(try book("[]"))
        XCTAssertNil(loading.trend, "読み込む前に 0 の棒を見せない")
        let failed = AdminPhotosModel(service: FakeAdminService(listResult: .failure(APIError.unreachable)),
                                      store: AdminDeviceStore(defaults: UserDefaults(suiteName: "admin.stage3.\(UUID().uuidString)")!, userId: "t"),
                                      now: { Self.now })
        await failed.load()
        XCTAssertNil(failed.trend, "読めなかったときは数を出さない")
        await loading.load()
        XCTAssertEqual(loading.trend?.total, 0)
    }

    func testFocusingADayListsThatDaysPublicPhotosAndSelectingAFilterReleasesIt() async throws {
        let model = makeModel(try book("[" + [
            row("a", at: "2026-12-18T00:10:00.000Z"),
            row("b", at: "2026-12-17T08:00:00.000Z"),
            row("c", at: "2026-12-17T09:00:00.000Z"),
            row("d", at: "2026-12-17T10:00:00.000Z", extra: #","published":false"#),
        ].joined(separator: ",") + "]"))
        await model.load()
        let yesterday = try XCTUnwrap(model.trend?.days[12].start)
        model.select(.drafts)
        model.focus(day: yesterday)
        XCTAssertEqual(model.filter, .latest, "その日の公開の写真（新着）の一覧になる")
        XCTAssertEqual(Set(model.allRows().map(\.id)), ["b", "c"], "その日の公開の写真だけ（下書きと別の日は出さない）")
        model.clearDay()
        XCTAssertEqual(Set(model.allRows().map(\.id)), ["a", "b", "c"])
        model.focus(day: yesterday)
        model.select(.latest)
        XCTAssertNil(model.day, "札を選んだら日の絞りは外れる（同じ札でも）")
        XCTAssertEqual(model.allRows().count, 3)
    }

    // MARK: - おすすめを付けた日

    func testFeaturedDateComesFromTheAdminListOnlyForFeaturedPhotos() throws {
        let book = try book("[" + [
            row("f", at: "2026-12-10T00:00:00.000Z", extra: #","featured":true,"featuredAt":"2026-12-16T03:00:00.000Z""#),
            row("old", at: "2026-10-10T00:00:00.000Z", extra: #","featured":true"#),
            row("plain", at: "2026-12-11T00:00:00.000Z", extra: #","featured":false,"featuredAt":"2026-12-01T00:00:00.000Z""#),
        ].joined(separator: ",") + "]")
        XCTAssertEqual(book.rows.first { $0.id == "f" }?.featuredDate, ServerDate.parse("2026-12-16T03:00:00.000Z"))
        XCTAssertNil(book.rows.first { $0.id == "old" }?.featuredDate, "2026-12-16 より前に付けた印には日が無い")
        XCTAssertNil(book.rows.first { $0.id == "plain" }?.featuredDate, "外した写真に日は出さない")
    }

    func testFeaturedLineSaysWhenItWasFeaturedOrThatThereIsNoRecord() throws {
        let book = try book("[" + [
            row("f", at: "2026-12-10T00:00:00.000Z", extra: #","featured":true,"featuredAt":"2026-12-16T03:00:00.000Z""#),
            row("old", at: "2026-10-10T00:00:00.000Z", extra: #","featured":true"#),
            row("plain", at: "2026-12-11T00:00:00.000Z"),
        ].joined(separator: ",") + "]")
        let utc = calendar("UTC")
        let f = try XCTUnwrap(AdminPhotoText.featuredLine(try XCTUnwrap(book.rows.first { $0.id == "f" }), now: Self.now, calendar: utc))
        XCTAssertTrue(f.hasPrefix(L("おすすめにした日 ", "Featured on ")), f)
        XCTAssertTrue(f.contains(AdminTrendText.dayText(ServerDate.parse("2026-12-16T03:00:00Z")!, calendar: utc)), f)
        XCTAssertTrue(f.contains(L("2日前", "2d ago")), "2日前を添える: \(f)")
        let old = AdminPhotoText.featuredLine(try XCTUnwrap(book.rows.first { $0.id == "old" }), now: Self.now, calendar: utc)
        XCTAssertEqual(old, L("おすすめにした日は記録がありません", "No record of when it was featured"))
        XCTAssertNil(AdminPhotoText.featuredLine(try XCTUnwrap(book.rows.first { $0.id == "plain" }), now: Self.now, calendar: utc),
                     "おすすめでない写真には出さない")
        XCTAssertFalse(f.contains("・") || f.contains("·"), "中黒で区切らない")
    }

    func testFeaturingStampsTheDateAtOnceAndUnfeaturingClearsIt() async throws {
        let model = makeModel(try book("[" + row("p", at: "2026-12-17T08:00:00.000Z") + "]"))
        await model.load()
        XCTAssertNil(model.row("p")?.featuredDate)
        await model.setFeatured("p", true)
        XCTAssertEqual(model.row("p")?.featuredDate, Self.now, "付けた直後に「記録がありません」と見せない")
        await model.setFeatured("p", false)
        XCTAssertNil(model.row("p")?.featuredDate)
    }

    // MARK: - 入るときの端末の確認

    /// 決めた順に答える確認の口（窓は出さない）
    private final class ScriptedAuthenticator: DeviceOwnerAuthenticating, @unchecked Sendable {
        var available: Bool
        var results: [DeviceOwnerAuthResult]
        private(set) var asked = 0
        init(available: Bool = true, results: [DeviceOwnerAuthResult]) {
            self.available = available
            self.results = results
        }
        func isAvailable() -> Bool { available }
        func authenticate(reason: String) async -> DeviceOwnerAuthResult {
            asked += 1
            return results.isEmpty ? .failed : results.removeFirst()
        }
    }

    private final class Clock: @unchecked Sendable {
        var date = ServerDate.parse("2026-12-18T00:30:00Z")!
    }

    private func gate(_ auth: ScriptedAuthenticator, memory: DeviceOwnerAuthMemory = DeviceOwnerAuthMemory(),
                      clock: Clock = Clock()) -> AdminEntryGate {
        AdminEntryGate(authenticator: auth, memory: memory, now: { clock.date })
    }

    func testGateOpensWithoutAskingWhenTheDeviceHasNoWayToConfirm() async {
        let auth = ScriptedAuthenticator(available: false, results: [])
        let gate = gate(auth)
        XCTAssertEqual(gate.state, .open, "確認の手段が無い端末は、初めから開いている（運営が締め出されない）")
        await gate.check()
        XCTAssertEqual(auth.asked, 0)
    }

    func testGateAsksOnceAndOpensOnSuccess() async {
        let auth = ScriptedAuthenticator(results: [.success])
        let gate = gate(auth)
        XCTAssertEqual(gate.state, .checking, "確認が済むまで中身は作らない")
        await gate.check()
        XCTAssertEqual(gate.state, .open)
        await gate.check()
        XCTAssertEqual(auth.asked, 1, "開いたあとは確かめ直さない")
    }

    func testGateDoesNotAskAgainForFiveMinutesInTheSameLaunch() async {
        let memory = DeviceOwnerAuthMemory()
        let clock = Clock()
        let auth = ScriptedAuthenticator(results: [.success, .success])
        await gate(auth, memory: memory, clock: clock).check()
        XCTAssertEqual(auth.asked, 1)

        clock.date = Self.now.addingTimeInterval(AdminEntryGate.graceSeconds - 1)
        let within = gate(auth, memory: memory, clock: clock)
        XCTAssertEqual(within.state, .open, "5分たたないうちに入り直しても、確かめ直さない")

        clock.date = Self.now.addingTimeInterval(AdminEntryGate.graceSeconds)
        let after = gate(auth, memory: memory, clock: clock)
        XCTAssertEqual(after.state, .checking, "5分たったら確かめ直す")
        await after.check()
        XCTAssertEqual(auth.asked, 2)
        XCTAssertEqual(AdminEntryGate.graceSeconds, 300)
    }

    func testClockMovedBackDoesNotKeepTheGateOpen() async {
        let memory = DeviceOwnerAuthMemory()
        memory.record(Self.now)
        XCTAssertFalse(memory.isFresh(now: Self.now.addingTimeInterval(-60), within: 300), "時計を戻されたら新しいとみなさない")
        memory.forget()
        XCTAssertFalse(memory.isFresh(now: Self.now, within: 300))
    }

    func testCancelledOrFailedGoesBackToTheEntranceAndTryAgainCanOpen() async {
        let auth = ScriptedAuthenticator(results: [.cancelled, .failed, .success])
        let gate = gate(auth)
        await gate.check()
        XCTAssertEqual(gate.state, .locked(.cancelled), "取りやめは入口に戻す")
        await gate.check()
        XCTAssertEqual(gate.state, .locked(.failed))
        await gate.check()
        XCTAssertEqual(gate.state, .open, "「もう一度」で確認できたら入れる")
        XCTAssertEqual(auth.asked, 3)
    }

    func testFailureIsNotRememberedAsSuccess() async {
        let memory = DeviceOwnerAuthMemory()
        let auth = ScriptedAuthenticator(results: [.cancelled])
        await gate(auth, memory: memory).check()
        XCTAssertFalse(memory.isFresh(now: Self.now, within: 300), "失敗や取りやめは、5分の猶予に数えない")
    }

    func testUnavailableAtConfirmTimeOpensWithoutRemembering() async {
        let memory = DeviceOwnerAuthMemory()
        let auth = ScriptedAuthenticator(results: [.unavailable])
        let gate = gate(auth, memory: memory)
        await gate.check()
        XCTAssertEqual(gate.state, .open)
        XCTAssertFalse(memory.isFresh(now: Self.now, within: 300))
    }

    func testSystemAuthenticatorMapsErrorsToResults() {
        XCTAssertEqual(SystemDeviceOwnerAuthenticator.result(for: LAError(.userCancel)), .cancelled)
        XCTAssertEqual(SystemDeviceOwnerAuthenticator.result(for: LAError(.systemCancel)), .cancelled)
        XCTAssertEqual(SystemDeviceOwnerAuthenticator.result(for: LAError(.appCancel)), .cancelled)
        XCTAssertEqual(SystemDeviceOwnerAuthenticator.result(for: LAError(.passcodeNotSet)), .unavailable)
        XCTAssertEqual(SystemDeviceOwnerAuthenticator.result(for: LAError(.biometryNotEnrolled)), .unavailable)
        XCTAssertEqual(SystemDeviceOwnerAuthenticator.result(for: LAError(.authenticationFailed)), .failed)
        XCTAssertEqual(SystemDeviceOwnerAuthenticator.result(for: LAError(.biometryLockout)), .failed)
        XCTAssertEqual(SystemDeviceOwnerAuthenticator.result(for: APIError.unreachable), .failed)
    }

    func testEntryTextsAreSetAndPlain() {
        for text in [AdminEntryText.reason, AdminEntryText.checking, AdminEntryText.lockedTitle,
                     AdminEntryText.lockedMessage(.cancelled), AdminEntryText.lockedMessage(.failed),
                     AdminTrendText.title, AdminTrendText.subtitle, AdminTrendText.open, AdminTrendText.noPosts, AdminText.unreadablePhotos(2),
                     AdminTrendText.chip(Self.now, calendar: calendar("UTC"))] {
            XCTAssertFalse(text.isEmpty)
            XCTAssertFalse(text.contains("・") || text.contains("·"), "中黒で区切らない: \(text)")
        }
    }
}
