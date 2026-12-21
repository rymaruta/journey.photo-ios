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

    init(defaults: UserDefaults = .standard,
         add: @escaping (UNNotificationRequest) async throws -> Void = LocalReminderSystem.add,
         removePending: @escaping ([String]) async -> Void = LocalReminderSystem.removePending) {
        self.defaults = defaults
        super.init(identifier: StoryKeepReminder.identifier, content: Self.content, add: add, removePending: removePending)
    }

    /// 前に予約した知らせの時刻（無ければ nil）
    var lastFireAt: Date? { defaults.object(forKey: Self.lastFireKey) as? Date }

    /// 一覧から予約を決めて入れ替え、予約した時刻を覚える。
    /// - Parameter allowed: 受け取る設定がオンで、端末の許可があるか（無ければ前の予約も消す）
    func update(stories: [Story], viewerId: String?, allowed: Bool, now: Date = Date()) async {
        let plan = allowed ? StoryKeepReminder.plan(stories: stories, viewerId: viewerId, now: now,
                                                    lastFireAt: lastFireAt) : nil
        await reschedule(plan, allowed: allowed)
        let record = StoryKeepReminder.nextRecord(previous: lastFireAt, scheduled: scheduled?.fireAt, now: now)
        if let record { defaults.set(record, forKey: Self.lastFireKey) } else { defaults.removeObject(forKey: Self.lastFireKey) }
    }

    nonisolated private static func content(_ wanted: StoryKeepReminder.Plan) -> LocalReminderContent {
        // 鳴らす時刻は端末の時刻帯の暦で（秒まで）。消える時刻から逆に数えた瞬間そのもの
        let fireAt = Calendar(identifier: .gregorian).dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: wanted.fireAt)
        return LocalReminderContent(title: wanted.title, body: wanted.body,
                                    userInfo: ["kind": StoryKeepReminder.kind], fireAt: fireAt)
    }
}
