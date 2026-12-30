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

    /// この起動の間に取り消した1本（残した・削除した）。**一覧が古くても二度と予約しない**——ホームの一覧は
    /// 読み直すまで `keptAs` の無い古い姿のままのことがある。入れ替えの途中に来た取り消しもここで拾う
    private var forgotten: Set<String> = []

    /// 一覧から予約を決めて入れ替え、予約した時刻を覚える。
    /// - Parameter allowed: 受け取る設定がオンで、端末の許可があるか（無ければ前の予約も消す）
    func update(stories: [Story], viewerId: String?, allowed: Bool, now: Date = Date(),
                timeZone: TimeZone = .current) async {
        // 取り消した1本は候補から外してから選ぶ（外さないと、取り消した1本がいちばん早いときに毎回それが選ばれ、
        // ほかの残せる1本が一度も予約されない）
        let lastFire = lastFireAt
        func choose() -> StoryKeepReminder.Plan? {
            guard allowed else { return nil }
            return StoryKeepReminder.plan(stories: stories.filter { !forgotten.contains($0.id) }, viewerId: viewerId,
                                          now: now, lastFireAt: lastFire, timeZone: timeZone)
        }
        await reschedule(choose(), allowed: allowed)
        // 🔴 **入れ替えを待っている間に取り消された1本なら、残りの候補から選び直す**（2026-12-21 のレビュー）。
        // その間は覚えた id がまだ書かれておらず、`forget` が空振りしていた。選び直しは1回だけ——その間にまた
        // 取り消されたら予約を消す（繰り返さない。残りは次に一覧を読んだときに決め直す）
        if let placed = scheduled, forgotten.contains(placed.storyId) {
            await reschedule(choose(), allowed: allowed)
            if let again = scheduled, forgotten.contains(again.storyId) {
                await reschedule(nil, allowed: false)
            }
        }
        remember(scheduled: scheduled, now: now)
    }

    /// その1本の予約を、その場で取り消す（残した・削除した・投稿の画面を開いた。2026-12-21 のレビュー）。
    /// 一覧を読み直すのはホームの輪（`StoriesRow`）だけなので、ほかの入口から開いて残した1本の知らせが
    /// 残っていた。**予約しているのがその1本のときだけ**消す（ほかの1本の予約は次に一覧を読んだときに決め直す）
    func forget(storyId: String, now: Date = Date()) async {
        forgotten.insert(storyId)
        guard defaults.string(forKey: Self.storyIdKey) == storyId || scheduled?.storyId == storyId else { return }
        await reschedule(nil, allowed: false)
        remember(scheduled: nil, now: now)
    }

    /// 予約した時刻と1本を覚える（`StoryKeepReminder.nextRecord`）。予約が無ければ1本は忘れる
    private func remember(scheduled plan: StoryKeepReminder.Plan?, now: Date) {
        let record = StoryKeepReminder.nextRecord(previous: lastFireAt, scheduled: plan?.fireAt, now: now)
        if let record { defaults.set(record, forKey: Self.lastFireKey) } else { defaults.removeObject(forKey: Self.lastFireKey) }
        if let plan { defaults.set(plan.storyId, forKey: Self.storyIdKey) } else { defaults.removeObject(forKey: Self.storyIdKey) }
        // 同じ日に鳴るなら、旅から帰った知らせを1日遅らせる（`TripReminder.backDay`）
        LocalReminderCenter.shared.refresh()
    }

    /// 知らせの中身と鳴らす時刻。
    ///
    /// 🔴 **鳴らす時刻は「今から何秒後」で予約する**（2026-12-21 のレビュー）。消える時刻は世界で1つの瞬間なので、
    /// 暦の成分（壁時計の時刻）で予約すると、時刻帯をまたぐと遅れて（東京 → パリで8時間後、消えたあとに）鳴り、
    /// 時刻帯を付けた成分を通知の窓口が読むかは文書に無く、夏時間の重なる1時間で早く鳴りうる。秒で数えれば
    /// どちらも起きない。一覧を読むたびに決め直すので、端末の時計の小さなずれも溜まらない。
    /// 「同じ中身なら入れ直さない」は `Plan`（鳴らす瞬間 `fireAt` を持つ）で比べるので、秒の予約でも正しく働く。
    /// 見頃のお知らせ（その土地の朝9時でよい）は暦の成分のまま
    nonisolated static func content(_ wanted: StoryKeepReminder.Plan, now: Date = Date()) -> LocalReminderContent {
        // 通知の窓口は 0 以下の秒を受けない。決め方（`plan`）が1分以上先だけを選ぶので、ふつうはそのまま
        let seconds = max(1, wanted.fireAt.timeIntervalSince(now))
        return LocalReminderContent(title: wanted.title, body: wanted.body,
                                    userInfo: ["kind": StoryKeepReminder.kind], when: .after(seconds))
    }
}
