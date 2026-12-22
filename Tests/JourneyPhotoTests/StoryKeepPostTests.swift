import XCTest
import UserNotifications
@testable import JourneyPhoto

/// 「投稿として残す」（2026-12-21 owner 承認・最高の案 43b）。投稿の画面の開き方（`EditPhotoChanges` の `posting`）と、
/// 消える前の知らせ（`StoryKeepReminder`・`StoryKeepReminderScheduler`）
@MainActor
final class StoryKeepPostTests: XCTestCase {

    private static let me = "u-me"
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let hour: TimeInterval = 3600
    /// `now` が 15 時になる時刻帯（7、17、20 時間後のどれも夜に当たらない。端末の時刻帯で結果を変えない）
    private static let zone = TimeZone(identifier: "Asia/Bangkok")!

    private func story(_ id: String, user: String = me, expiresIn: TimeInterval, extra: String = "") throws -> Story {
        let expires = ISO8601DateFormatter().string(from: Self.now.addingTimeInterval(expiresIn))
        return try JSONDecoder.api.decode(Story.self, from: Data("""
        {"id":"\(id)","src":"https://example.com/\(id).jpg","userId":"\(user)","expiresAt":"\(expires)"\(extra)}
        """.utf8))
    }

    private func photo(_ json: String) -> Photo {
        try! JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
    }

    // MARK: - 投稿の画面

    /// ストーリーから作った非公開の写真を、**「公開する」を入れて**開く。そのまま押せば公開を送る
    func testPostingOpensWithPublishOn() {
        let draft = photo(#"{"id":"p1","src":"https://x/p1.jpg","title":"天の川の夜","location":"乗鞍高原","published":false}"#)
        let posting = EditPhotoChanges.Fields(opening: draft, posting: true)
        XCTAssertTrue(posting.published, "投稿の形なのに公開が切れている")
        XCTAssertEqual(posting.title, "天の川の夜", "ひとこと（題）を引き継いでいない")
        XCTAssertEqual(posting.location, "乗鞍高原", "撮影地を引き継いでいない")
        let opened = EditPhotoChanges.openedAudience(draft)
        let patch = EditPhotoChanges.patch(photo: draft, openedAudience: opened, fields: posting)
        XCTAssertEqual(patch.published, true, "「投稿する」で公開を送らない")
        XCTAssertNil(patch.title, "触っていない題を送っている")
        XCTAssertNil(patch.location, "触っていない撮影地を送っている")
        // ふだんの編集は今までどおり（非公開の写真は非公開のまま開く）
        XCTAssertFalse(EditPhotoChanges.Fields(opening: draft).published)
    }

    /// 公開を入れたまま閉じるときは投稿の言葉で聞く。公開を切れば今までどおり
    func testPostingCloseWording() {
        let posting = EditPhotoChanges.closeWording(posting: true, published: true)
        XCTAssertEqual(posting.title, "投稿しますか？")
        XCTAssertEqual(posting.save, "投稿する")
        XCTAssertEqual(posting.discard, "投稿せずに閉じる")
        XCTAssertTrue(posting.message.contains("非公開"), "閉じても写真が残ることを言っていない")
        XCTAssertEqual(EditPhotoChanges.closeWording(posting: true, published: false),
                       EditPhotoChanges.closeWording(posting: false, published: true))
        XCTAssertEqual(EditPhotoChanges.closeWording(posting: false, published: true).title, "変更を保存しますか？")
    }

    // MARK: - 消える前の知らせ（決め方）

    private func plan(_ stories: [Story], viewer: String? = me, last: Date? = nil) -> StoryKeepReminder.Plan? {
        StoryKeepReminder.plan(stories: stories, viewerId: viewer, now: Self.now, lastFireAt: last, timeZone: Self.zone)
    }

    /// 消える3時間前に1件。撮影地があれば題に入れる
    func testRemindsThreeHoursBeforeItDisappears() throws {
        let s = try story("s1", expiresIn: 20 * Self.hour, extra: #","location":"京都市, 京都府""#)
        let p = try XCTUnwrap(plan([s]))
        XCTAssertEqual(p.storyId, "s1")
        XCTAssertEqual(p.fireAt, Self.now.addingTimeInterval(17 * Self.hour))
        XCTAssertTrue(p.title.hasSuffix("のストーリーはあと3時間で消えます"), p.title)
        XCTAssertEqual(p.body, "投稿として残せます")
        XCTAssertEqual(StoryKeepReminder.title(place: nil, hours: 3), "ストーリーはあと3時間で消えます")
    }

    /// 知らせるのは「投稿として残す」が出る自分の1本だけ
    func testOnlyOwnKeepablePhotoStories() throws {
        XCTAssertNil(plan([try story("s1", user: "u-other", expiresIn: 20 * Self.hour)]), "人のストーリーで鳴らしている")
        XCTAssertNil(plan([try story("s1", expiresIn: 20 * Self.hour, extra: #","mediaType":"video""#)]), "動画で鳴らしている")
        XCTAssertNil(plan([try story("s1", expiresIn: 20 * Self.hour, extra: #","keptAs":"p1""#)]),
                     "残した1本で鳴らしている（取り消せていない）")
        XCTAssertNil(plan([try story("s1", expiresIn: 20 * Self.hour, extra: #","audience":"closeFriends""#)]),
                     "残せない親しい友達だけの1本で鳴らしている")
        XCTAssertNil(plan([try story("s1", expiresIn: 20 * Self.hour)], viewer: nil), "ログインしていないのに鳴らしている")
        XCTAssertNil(plan([]), "消した（一覧に無い）のに予約を残している")
    }

    /// もう3時間を切った1本は知らせない（開いた瞬間に鳴らさない）。いちばん早く鳴る1本を選ぶ
    func testPicksEarliestAndSkipsTooLate() throws {
        let late = try story("late", expiresIn: 2 * Self.hour)
        let a = try story("a", expiresIn: 23 * Self.hour)
        let b = try story("b", expiresIn: 10 * Self.hour)
        XCTAssertNil(plan([late]))
        XCTAssertEqual(plan([late, a, b])?.storyId, "b")
    }

    /// 前の知らせが鳴ってから12時間は、次を鳴らさない。まだ鳴っていない予約（未来の時刻）は邪魔しない
    func testQuietGapAfterAReminderFired() throws {
        let soon = try story("soon", expiresIn: 10 * Self.hour)       // 7時間後に鳴る
        let later = try story("later", expiresIn: 23 * Self.hour)     // 20時間後に鳴る
        let firedAnHourAgo = Self.now.addingTimeInterval(-Self.hour)
        XCTAssertEqual(plan([soon, later], last: firedAnHourAgo)?.storyId, "later", "続けて鳴らしている")
        XCTAssertNil(plan([soon], last: firedAnHourAgo))
        XCTAssertEqual(plan([soon], last: Self.now.addingTimeInterval(5 * Self.hour))?.storyId, "soon",
                       "まだ鳴っていない予約を「鳴った」と数えている")
    }

    // MARK: - 夜に鳴らさない（2026-12-22）

    /// 東京の時刻で、その時刻に消える1本の知らせ
    private func tokyoPlan(expires: String, now: String) throws -> StoryKeepReminder.Plan? {
        let at = try XCTUnwrap(ISO8601DateFormatter().date(from: now))
        let s = try JSONDecoder.api.decode(Story.self, from: Data("""
        {"id":"s1","src":"https://example.com/s1.jpg","userId":"\(Self.me)","expiresAt":"\(expires)"}
        """.utf8))
        return StoryKeepReminder.plan(stories: [s], viewerId: Self.me, now: at, lastFireAt: nil,
                                      timeZone: TimeZone(identifier: "Asia/Tokyo")!)
    }

    /// 🔴 朝日の1本（5:30 に上げた）を、翌 2:30 に鳴らさない。前の晩の 22 時に、本当の残り時間で知らせる
    func testNightReminderMovesToTheEveningBefore() throws {
        let iso = ISO8601DateFormatter()
        let p = try XCTUnwrap(try tokyoPlan(expires: "2026-12-23T05:30:00+09:00", now: "2026-12-22T05:30:00+09:00"))
        XCTAssertEqual(p.fireAt, iso.date(from: "2026-12-22T22:00:00+09:00"), "夜中に鳴らしている")
        XCTAssertEqual(p.title, "ストーリーはあと7時間で消えます", "残り時間が本当の時間と違う")
        // 23 時台はその日の 22 時
        let late = try XCTUnwrap(try tokyoPlan(expires: "2026-12-23T02:30:00+09:00", now: "2026-12-22T02:30:00+09:00"))
        XCTAssertEqual(late.fireAt, iso.date(from: "2026-12-22T22:00:00+09:00"))
        XCTAssertEqual(late.title, "ストーリーはあと4時間で消えます")
        // もう 22 時を過ぎていれば知らせない（夜中にも、開いた瞬間にも鳴らさない）
        XCTAssertNil(try tokyoPlan(expires: "2026-12-23T05:30:00+09:00", now: "2026-12-22T22:10:00+09:00"))
    }

    /// 夜の端: 7 時ちょうどと 22 時台はそのまま鳴らす
    func testNightEdges() throws {
        let iso = ISO8601DateFormatter()
        let seven = try XCTUnwrap(try tokyoPlan(expires: "2026-12-23T10:00:00+09:00", now: "2026-12-22T10:00:00+09:00"))
        XCTAssertEqual(seven.fireAt, iso.date(from: "2026-12-23T07:00:00+09:00"))
        XCTAssertEqual(seven.title, "ストーリーはあと3時間で消えます")
        let ten = try XCTUnwrap(try tokyoPlan(expires: "2026-12-23T01:59:00+09:00", now: "2026-12-22T01:59:00+09:00"))
        XCTAssertEqual(ten.fireAt, iso.date(from: "2026-12-22T22:59:00+09:00"))
        let before = try XCTUnwrap(try tokyoPlan(expires: "2026-12-23T09:59:00+09:00", now: "2026-12-22T09:59:00+09:00"))
        XCTAssertEqual(before.fireAt, iso.date(from: "2026-12-22T22:00:00+09:00"))
    }

    /// 夜を避けて同じ 22 時になった2本は、並びの順ではなく先に消える方
    func testSameEveningPicksTheOneThatDisappearsFirst() throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!   // `now` は 17 時
        let early = try story("early", expiresIn: 12 * Self.hour)
        let late = try story("late", expiresIn: 15 * Self.hour)
        for stories in [[early, late], [late, early]] {
            XCTAssertEqual(StoryKeepReminder.plan(stories: stories, viewerId: Self.me, now: Self.now, lastFireAt: nil,
                                                  timeZone: tokyo)?.storyId, "early")
        }
    }

    /// 覚える時刻: 予約したらその時刻。予約しなかった回は、まだ来ていない時刻（鳴る前に取り消した）を忘れる
    func testNextRecord() {
        let past = Self.now.addingTimeInterval(-Self.hour)
        let future = Self.now.addingTimeInterval(Self.hour)
        XCTAssertEqual(StoryKeepReminder.nextRecord(previous: past, scheduled: future, now: Self.now), future)
        XCTAssertEqual(StoryKeepReminder.nextRecord(previous: past, scheduled: nil, now: Self.now), past)
        XCTAssertNil(StoryKeepReminder.nextRecord(previous: future, scheduled: nil, now: Self.now),
                     "取り消した予約を「鳴った」と覚えている")
        XCTAssertNil(StoryKeepReminder.nextRecord(previous: nil, scheduled: nil, now: Self.now))
    }

    // MARK: - 消える前の知らせ（予約の入れ替え）

    private func defaults() -> UserDefaults {
        let name = "StoryKeepPostTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// 許可があれば1件入れ、残したら（`keptAs` が立った一覧）消す。許可が無ければ入れない
    func testSchedulerAddsAndCancels() async throws {
        var added: [UNNotificationRequest] = []
        var removed: [[String]] = []
        let store = defaults()
        let scheduler = StoryKeepReminderScheduler(defaults: store, add: { added.append($0) },
                                                   removePending: { removed.append($0) })
        let s = try story("s1", expiresIn: 20 * Self.hour)
        await scheduler.update(stories: [s], viewerId: Self.me, allowed: true, now: Self.now, timeZone: Self.zone)
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(added.first?.identifier, StoryKeepReminder.identifier)
        XCTAssertEqual(added.first?.content.userInfo["kind"] as? String, StoryKeepReminder.kind)
        XCTAssertEqual(scheduler.lastFireAt, Self.now.addingTimeInterval(17 * Self.hour))

        // 残した: 候補から外れて予約を消す。まだ鳴っていないので覚えた時刻も忘れる
        removed = []
        let kept = try story("s1", expiresIn: 20 * Self.hour, extra: #","keptAs":"p1""#)
        await scheduler.update(stories: [kept], viewerId: Self.me, allowed: true, now: Self.now, timeZone: Self.zone)
        XCTAssertEqual(removed, [[StoryKeepReminder.identifier]], "残したのに予約を消していない")
        XCTAssertNil(scheduler.scheduled)
        XCTAssertNil(scheduler.lastFireAt)

        // 許可が無い人には入れない（新しく許可も求めない）
        added = []
        await scheduler.update(stories: [s], viewerId: Self.me, allowed: false, now: Self.now, timeZone: Self.zone)
        XCTAssertTrue(added.isEmpty, "通知を受け取らない人に予約している")
    }

    /// 🔴 **時刻帯をまたいでも、消える3時間前に鳴る**（2026-12-21 のレビュー）。壁時計の時刻（暦の成分）で予約すると、
    /// 東京で予約してパリへ移ると8時間遅れて（消えたあとに）鳴り、時刻帯つきの成分は夏時間の重なりで早く鳴りうる。
    /// 「今から何秒後」で予約する（時刻帯に依らない）
    func testReminderIsScheduledAsSecondsFromNow() throws {
        let plan = StoryKeepReminder.Plan(storyId: "s1", fireAt: Self.now.addingTimeInterval(17 * Self.hour),
                                          title: "t", body: "b")
        let made = StoryKeepReminderScheduler.content(plan, now: Self.now)
        XCTAssertEqual(made.when, .after(17 * Self.hour), "壁時計の時刻で予約している（時刻帯をまたぐとずれる）")
        // 窓口は 0 以下の秒を受けない
        XCTAssertEqual(StoryKeepReminderScheduler.content(plan, now: plan.fireAt.addingTimeInterval(5)).when, .after(1))
    }

    /// 予約の要求も秒の予約で出る（見頃のお知らせは暦の成分のまま）
    func testRequestUsesTimeIntervalTrigger() async throws {
        var added: [UNNotificationRequest] = []
        let scheduler = StoryKeepReminderScheduler(defaults: defaults(), add: { added.append($0) }, removePending: { _ in })
        await scheduler.update(stories: [try story("s1", expiresIn: 20 * Self.hour)], viewerId: Self.me,
                               allowed: true, now: Self.now, timeZone: Self.zone)
        let trigger = try XCTUnwrap(added.first?.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        XCTAssertGreaterThan(trigger.timeInterval, 0)
    }

    /// 取り消した1本がいちばん早い候補でも、ほかの残せる1本を予約する（取り消した1本を毎回選んでは外さない）
    func testForgottenStoryDoesNotBlockOthers() async throws {
        let scheduler = StoryKeepReminderScheduler(defaults: defaults(), add: { _ in }, removePending: { _ in })
        await scheduler.forget(storyId: "s1", now: Self.now)
        let s1 = try story("s1", expiresIn: 10 * Self.hour)   // いちばん早い
        let s2 = try story("s2", expiresIn: 20 * Self.hour)
        await scheduler.update(stories: [s1, s2], viewerId: Self.me, allowed: true, now: Self.now, timeZone: Self.zone)
        XCTAssertEqual(scheduler.scheduled?.storyId, "s2", "取り消した1本に塞がれて、ほかの1本が予約されない")
    }

    /// 入れ替えの途中で取り消されたら、残りの候補から選び直す
    func testForgetDuringAnUpdatePicksTheNextOne() async throws {
        let gate = KeepReminderGate()
        let scheduler = StoryKeepReminderScheduler(defaults: defaults(), add: { _ in await gate.wait() },
                                                   removePending: { _ in })
        let s1 = try story("s1", expiresIn: 10 * Self.hour)
        let s2 = try story("s2", expiresIn: 20 * Self.hour)
        let updating = Task { @MainActor in
            await scheduler.update(stories: [s1, s2], viewerId: Self.me, allowed: true, now: Self.now, timeZone: Self.zone)
        }
        await gate.untilWaiting()
        await scheduler.forget(storyId: "s1", now: Self.now)
        await gate.open()
        await updating.value
        XCTAssertEqual(scheduler.scheduled?.storyId, "s2", "途中で取り消したあと、ほかの1本を選び直していない")
    }

    /// 入れ替えを待っている間に来た取り消しも効く（覚えた id がまだ書かれていない間の空振りをしない）
    func testForgetDuringAnUpdateStillCancels() async throws {
        let gate = KeepReminderGate()
        var removed: [[String]] = []
        let scheduler = StoryKeepReminderScheduler(defaults: defaults(), add: { _ in await gate.wait() },
                                                   removePending: { removed.append($0) })
        let s = try story("s1", expiresIn: 20 * Self.hour)
        let updating = Task { @MainActor in
            await scheduler.update(stories: [s], viewerId: Self.me, allowed: true, now: Self.now, timeZone: Self.zone)
        }
        await gate.untilWaiting()
        await scheduler.forget(storyId: "s1", now: Self.now)   // 入れ替えの途中（予約を入れている最中）
        await gate.open()
        await updating.value
        XCTAssertNil(scheduler.scheduled, "入れ替えの途中に残した1本の知らせが残っている")
        XCTAssertEqual(removed.last, [StoryKeepReminder.identifier])
        // 古い一覧（`keptAs` の無い姿）で読み直しても、取り消した1本は二度と予約しない
        await scheduler.update(stories: [s], viewerId: Self.me, allowed: true, now: Self.now, timeZone: Self.zone)
        XCTAssertNil(scheduler.scheduled)
    }

    /// 残した・消した1本の予約は、その場で取り消す（ホームの一覧を読み直すまで待たない）。ほかの1本の予約は消さない
    func testForgetCancelsOnlyThatStory() async throws {
        var removed: [[String]] = []
        let store = defaults()
        let scheduler = StoryKeepReminderScheduler(defaults: store, add: { _ in }, removePending: { removed.append($0) })
        await scheduler.update(stories: [try story("s1", expiresIn: 20 * Self.hour)], viewerId: Self.me,
                               allowed: true, now: Self.now, timeZone: Self.zone)
        removed = []
        await scheduler.forget(storyId: "s2", now: Self.now)
        XCTAssertTrue(removed.isEmpty, "予約していない1本で、ほかの1本の予約を消している")
        XCTAssertNotNil(scheduler.scheduled)

        // 開き直したあと（覚えている中身が空）でも、端末に覚えた1本で取り消せる
        let reopened = StoryKeepReminderScheduler(defaults: store, add: { _ in }, removePending: { removed.append($0) })
        await reopened.forget(storyId: "s1", now: Self.now)
        XCTAssertEqual(removed, [[StoryKeepReminder.identifier]], "残した1本の知らせが残っている")
        XCTAssertNil(reopened.lastFireAt, "鳴る前に取り消した予約を「鳴った」と覚えている")
        XCTAssertNil(store.string(forKey: StoryKeepReminderScheduler.storyIdKey))
    }

    /// 残せなかったとき、サーバーの「ギャラリー」の文を出さない（アプリに無い言葉）
    func testKeepFailureMessageAvoidsServerWording() {
        let shared = StoryPhotoLink.keepFailureMessage(APIError.server(status: 409, message: "写真を紹介したストーリーはギャラリーに残せません"))
        XCTAssertEqual(shared, "この写真は紹介したストーリーなので、投稿として残せません")
        let video = StoryPhotoLink.keepFailureMessage(APIError.server(status: 400, message: "動画はギャラリーに残せません（写真だけ）"))
        XCTAssertFalse(video.contains("ギャラリー"), video)
        let limit = APIError.server(status: 403, message: "アップロード上限（100枚）に達しています")
        XCTAssertEqual(StoryPhotoLink.keepFailureMessage(limit), limit.errorDescription, "上限の文まで替えている")
    }

    /// 前面で届いた端末の中の知らせは、お知らせの未読に数えない
    func testLocalRemindersAreNotCountedAsActivity() {
        XCTAssertFalse(NotificationTap.countsAsActivity(kind: StoryKeepReminder.kind), "消える前の知らせをベルの数に入れている")
        XCTAssertFalse(NotificationTap.countsAsActivity(kind: SeasonReminder.kind))
        XCTAssertFalse(NotificationTap.countsAsActivity(kind: UploadDoneNotifier.kind))
        XCTAssertFalse(NotificationTap.countsAsActivity(kind: PassBundleNotifier.kind))
        XCTAssertTrue(NotificationTap.countsAsActivity(kind: nil), "サーバーからの知らせを数えていない")
        XCTAssertTrue(NotificationTap.countsAsActivity(kind: "like"))
    }
}

/// 予約を入れている最中で止めておく門（`testForgetDuringAnUpdateStillCancels`）
private actor KeepReminderGate {
    private var waiter: CheckedContinuation<Void, Never>?
    private var watchers: [CheckedContinuation<Void, Never>] = []
    private var opened = false

    func wait() async {
        guard !opened else { return }
        await withCheckedContinuation { waiter = $0; watchers.forEach { $0.resume() }; watchers = [] }
    }

    func untilWaiting() async {
        guard waiter == nil else { return }
        await withCheckedContinuation { watchers.append($0) }
    }

    func open() {
        opened = true
        waiter?.resume()
        waiter = nil
    }
}
