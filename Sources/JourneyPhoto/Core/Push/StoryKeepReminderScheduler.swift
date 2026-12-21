import Foundation
import UserNotifications

/// ストーリーが消える前の知らせ（`StoryKeepReminder`）の予約を入れ替える。決まりは `LocalReminderScheduler`
/// （1件だけ・許可を新しく求めない・順に入れ替える）。
///
/// 前に予約した時刻（`StoryKeepReminder.nextRecord`）は端末に覚える——続けて鳴らさない決まり（`quietGap`）に使う。
/// 呼ぶのはストーリーの一覧を読めたとき（`StoriesRow`）とログアウト（`PushCenter`）
@MainActor
final class StoryKeepReminderScheduler: LocalReminderScheduler<StoryKeepReminder.Plan> {
    static let shared = StoryKeepReminderScheduler()

    private let defaults: UserDefaults
    static let lastFireKey = "storyKeepReminder.lastFireAt"
    /// 予約している1本の id（`forget` が、開き直したあとでも予約の相手を分かるように）
    static let storyIdKey = "storyKeepReminder.storyId"

    init(defaults: UserDefaults = .standard,
         add: @escaping (UNNotificationRequest) async throws -> Void = LocalReminderSystem.add,
         removePending: @escaping ([String]) async -> Void = LocalReminderSystem.removePending) {
        self.defaults = defaults
        super.init(identifier: StoryKeepReminder.identifier, content: { Self.content($0) }, add: add,
                   removePending: removePending)
    }

    /// 前に予約した知らせの時刻（無ければ nil）
    var lastFireAt: Date? { defaults.object(forKey: Self.lastFireKey) as? Date }

    /// 一覧から予約を決めて入れ替え、予約した時刻を覚える。
    /// - Parameter allowed: 受け取る設定がオンで、端末の許可があるか（無ければ前の予約も消す）
    func update(stories: [Story], viewerId: String?, allowed: Bool, now: Date = Date()) async {
        let plan = allowed ? StoryKeepReminder.plan(stories: stories, viewerId: viewerId, now: now,
                                                    lastFireAt: lastFireAt) : nil
        await reschedule(plan, allowed: allowed)
        remember(scheduled: scheduled, now: now)
    }

    /// その1本の予約を、その場で取り消す（残した・削除した・投稿の画面を開いた。2026-12-21 のレビュー）。
    /// 一覧を読み直すのはホームの輪（`StoriesRow`）だけなので、ほかの入口から開いて残した1本の知らせが
    /// 残っていた。**予約しているのがその1本のときだけ**消す（ほかの1本の予約は次に一覧を読んだときに決め直す）
    func forget(storyId: String, now: Date = Date()) async {
        guard defaults.string(forKey: Self.storyIdKey) == storyId else { return }
        await reschedule(nil, allowed: false)
        remember(scheduled: nil, now: now)
    }

    /// 予約した時刻と1本を覚える（`StoryKeepReminder.nextRecord`）。予約が無ければ1本は忘れる
    private func remember(scheduled plan: StoryKeepReminder.Plan?, now: Date) {
        let record = StoryKeepReminder.nextRecord(previous: lastFireAt, scheduled: plan?.fireAt, now: now)
        if let record { defaults.set(record, forKey: Self.lastFireKey) } else { defaults.removeObject(forKey: Self.lastFireKey) }
        if let plan { defaults.set(plan.storyId, forKey: Self.storyIdKey) } else { defaults.removeObject(forKey: Self.storyIdKey) }
    }

    /// 知らせの中身と鳴らす時刻。
    ///
    /// 🔴 **鳴らす時刻に時刻帯を付ける。** 付けない暦の成分は「どこでも同じ壁時計の時刻」になり、東京で予約したまま
    /// パリへ移ると、その土地の同じ時刻（8時間後）に鳴る＝ストーリーが消えたあとに鳴る（2026-12-21 のレビュー）。
    /// 消える時刻は世界で1つの瞬間なので、時刻帯つきで「その瞬間」を指す。見頃のお知らせ（朝9時・その土地の時刻で
    /// よい）は付けないまま
    nonisolated static func content(_ wanted: StoryKeepReminder.Plan,
                                    timeZone: TimeZone = .current) -> LocalReminderContent {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var fireAt = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: wanted.fireAt)
        fireAt.calendar = calendar
        fireAt.timeZone = timeZone
        return LocalReminderContent(title: wanted.title, body: wanted.body,
                                    userInfo: ["kind": StoryKeepReminder.kind], fireAt: fireAt)
    }
}
