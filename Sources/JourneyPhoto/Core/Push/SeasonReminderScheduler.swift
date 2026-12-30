import Foundation
import UserNotifications

/// 端末の中だけの知らせを**1件だけ**予約して入れ替える（見頃のお知らせ・旅の前の晩と帰った次の日・ストーリーが消える前の知らせ）。
/// サーバーには何も送らない。中身の作り方だけを知らせごとに渡す（`SeasonReminderScheduler`・`StoryKeepReminderScheduler`）。
///
///  - **許可を新しく求めない。** 呼ぶ側が「受け取る設定がオンで、端末の許可もある」かを渡す（`allowed`）。
///    無ければ、前の予約も消す（設定で切った人に鳴らさない）
///  - 予約は識別子1つ。入れ替えるたびに前の予約を消してから入れる
///  - 同じ中身なら入れ直さない（画面に戻るたびに予約の出し入れをしない）
///
/// 2026-12-21: 見頃のお知らせの入れ替え（`SeasonReminderScheduler`）をここへ分けた。ストーリーの知らせも
/// 同じ決まり（1件だけ・許可を求めない・順に入れ替える）なので、写しを作らずに使い回す
@MainActor
class LocalReminderScheduler<Plan: Equatable> {

    /// 予約の識別子（1つだけ）
    let identifier: String
    /// 中身と鳴らす時刻
    private let content: (Plan) -> LocalReminderContent
    private let add: (UNNotificationRequest) async throws -> Void
    private let removePending: ([String]) async -> Void
    /// 最後に入れた中身（同じなら入れ直さない）。nil は「入れていない」
    private(set) var scheduled: Plan?
    /// 最後に積んだ入れ替え。**入れ替えは1本ずつ順に**——重なると、古い回の後始末が新しい回の予約を消し、
    /// 消えたのに「入れてある」と覚えて二度と入れ直さなかった（5c79dfd のレビュー）
    private var tail: Task<Void, Never>?

    init(identifier: String,
         content: @escaping (Plan) -> LocalReminderContent,
         add: @escaping (UNNotificationRequest) async throws -> Void = LocalReminderSystem.add,
         removePending: @escaping ([String]) async -> Void = LocalReminderSystem.removePending) {
        self.identifier = identifier
        self.content = content
        self.add = add
        self.removePending = removePending
    }

    /// - Parameter allowed: 受け取る設定がオンで、端末の許可があるか
    func reschedule(_ plan: Plan?, allowed: Bool) async {
        let previous = tail
        let task = Task { @MainActor in
            await previous?.value
            await self.apply(plan, allowed: allowed)
        }
        tail = task
        await task.value
    }

    private func apply(_ plan: Plan?, allowed: Bool) async {
        guard allowed, let wanted = plan else {
            // **入れない回は毎回消す**（安い）。覚えている中身はメモリだけなので、起動し直したあと
            // 「前に入れていない」と思い込んで、ログアウト・通知オフの前に入れた予約を残していた
            await removePending([identifier])
            scheduled = nil
            return
        }
        guard wanted != scheduled else { return }
        await removePending([identifier])
        scheduled = nil
        let made = content(wanted)
        // 通知の中身はここで作る（窓口へ渡す値を、この関数の中だけのものにする・Swift 6 の分離）
        let body = UNMutableNotificationContent()
        body.title = made.title
        body.body = made.body
        body.sound = .default
        body.userInfo = made.userInfo
        let trigger: UNNotificationTrigger
        switch made.when {
        case .dateMatching(let parts): trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        case .after(let seconds): trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        }
        do {
            try await add(UNNotificationRequest(identifier: identifier, content: body, trigger: trigger))
            scheduled = wanted
        } catch {
            // 入れられなかった回は「入れていない」のまま（次に呼ばれたときにやり直す）
            DevLog.print("[local-reminder] 予約できませんでした（\(identifier)）: \(error)")
        }
    }
}

/// 予約する知らせの中身（題・本文・押した先の印・鳴らす時刻）
struct LocalReminderContent: Sendable {
    let title: String
    let body: String
    let userInfo: [String: any Sendable]
    /// いつ鳴らすか
    let when: When

    enum When: Sendable, Equatable {
        /// 暦の成分（時刻帯を付けない＝鳴る時点のその土地の時刻。見頃のお知らせの「朝9時」）
        case dateMatching(DateComponents)
        /// 今から何秒後（世界で1つの瞬間。ストーリーが消える3時間前）
        case after(TimeInterval)
    }
}

/// 本物の通知の窓口（試験では差し替える）
enum LocalReminderSystem {
    static func add(_ request: UNNotificationRequest) async throws {
        guard !PendingNotificationRemoval.disabled else { return }
        try await UNUserNotificationCenter.current().add(request)
    }

    static func removePending(_ ids: [String]) async {
        // 🔴 **主スレッドで消さない**（2026-11-19・#647）。iOS 27.2 のシミュレーターで、起動の直後のここが
        // 主スレッドを 44316.8ms 止めていた（run 1592）。列で消し、消し終わるのを待ってから `add` に進む
        PendingNotificationRemoval.remove(ids)
        await PendingNotificationRemoval.drained()
    }

    /// その予約がまだ端末に残っているか（鳴ったら消える）
    static func isPending(_ id: String) async -> Bool {
        guard !PendingNotificationRemoval.disabled else { return false }
        return await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
                done.resume(returning: requests.contains { $0.identifier == id })
            }
        }
    }
}

/// 見頃のお知らせの予約を入れ替える（`SeasonReminder`）。決まりは `LocalReminderScheduler`。
/// 予約を入れるのは、受け取る設定（`PushCenter.isEnabled`）がオンで端末の許可もあるときだけ
@MainActor
final class SeasonReminderScheduler: LocalReminderScheduler<SeasonReminder.Plan> {
    static let shared = SeasonReminderScheduler()

    init(add: @escaping (UNNotificationRequest) async throws -> Void = LocalReminderSystem.add,
         removePending: @escaping ([String]) async -> Void = LocalReminderSystem.removePending) {
        super.init(identifier: SeasonReminder.identifier, content: Self.content, add: add, removePending: removePending)
    }

    nonisolated private static func content(_ wanted: SeasonReminder.Plan) -> LocalReminderContent {
        // 押した先の綴り（`SeasonReminder.destination`・2026-11-15 札 #618）
        LocalReminderContent(title: wanted.title, body: wanted.body,
                             userInfo: ["kind": SeasonReminder.kind, "season": wanted.season,
                                        SeasonReminder.slugsKey: wanted.slugs],
                             when: .dateMatching(wanted.fireAt))
    }
}
