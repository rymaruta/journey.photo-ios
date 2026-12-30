import Foundation
import UserNotifications

/// 端末の中で予約する3つの知らせ（見頃のお知らせ、旅の前の晩、帰った次の日）を**まとめて決めて入れ替える**（2026-12-30）。
///
/// 同じ日に2つ鳴らさないよう、1か所で決める。旅の知らせが先で、見頃のお知らせは空いている次の日へずらす。
///
///  - **許可を新しく求めない。** 設定の「プッシュ通知を受け取る」がオンで、端末の許可もある人だけ。オフにしたら全部消す
///  - 旅行プランは `TripPlanService` の返事をいつも受ける（読んだ、作った、日付や中身を変えた、消した）。まだ読めていない間は、
///    前の予約に触らない（圏外で開いただけで消さない）
///  - 材料が変わるたびに `refresh` で決め直す: 載せた写真、出発の時刻、送れていない直し、消すのを待っているプラン、端末の写真
///  - ログアウトと人の切り替えで、材料も予約も消す（`forget`）
@MainActor
final class LocalReminderCenter {

    static let shared = LocalReminderCenter()

    /// ほかの置き場から読む材料。試験で差し替える
    struct Sources {
        /// 知らせに使うプラン（送れていない直しを重ね、消すのを待っている旅とホームに出さない旅を外す）
        var visible: @MainActor (_ plans: [TripPlan], _ userId: String) -> [TripPlan] = { plans, userId in
            let unsent = TripPlanUnsentStore().load(for: userId)
            let removing = Set(TripPlanRemovalQueue.shared.waiting(for: userId).map(\.planId))
            let hidden = HomeHiddenTrips().entries(for: userId)
            let kept = HomeHiddenTrips.visible(plans, hidden: hidden, excluding: removing)
            return kept.map { plan in unsent[plan.planId].map { LocalReminderCenter.edited(plan, $0.mine) } ?? plan }
        }
        /// その期間に撮った写真を載せたか（まだ読めていなければ nil）
        var posted: @MainActor (_ first: String, _ last: String, _ userId: String) -> Bool? = {
            TripDraftShelf.shared.hasPosted(from: $0, to: $1, for: $2)
        }
        /// 端末の写真を見ると、出かけていないか
        var stayedHome: @MainActor (_ first: String, _ last: String) -> Bool = {
            DeviceTripShelfStore.shared.stayedHome(from: $0, to: $1)
        }
        /// 本人が選んだ、旅の初日の出発の時刻（分）
        var start: @MainActor (_ planId: String, _ day: String) -> Int? = {
            TripStartStore.shared.chosen(planId: $0, ymd: $1, day: 0)
        }
        /// ストーリーが消える前の知らせが鳴る（鳴った）時刻
        var storyFireAt: @MainActor () -> Date? = { StoryKeepReminderScheduler.shared.lastFireAt }
        var now: () -> Date = Date.init
        var zone: () -> TimeZone = { .current }
    }

    private let season: SeasonReminderScheduler
    private let eve: LocalReminderScheduler<TripReminder.Plan>
    private let back: LocalReminderScheduler<TripReminder.Plan>
    private let sources: Sources
    private let defaults: UserDefaults
    private let isPending: (String) async -> Bool

    private var userId: String?
    /// 受け取るか。nil は、まだ分からない（起動してすぐ）
    private var allowed: Bool?
    private var plans: [TripPlan]?
    private var spots: [OfficialSpot] = []
    private var wishlist: Set<String> = []

    init(sources: Sources = Sources(), defaults: UserDefaults = .standard, season: SeasonReminderScheduler = .shared,
         add: @escaping (UNNotificationRequest) async throws -> Void = LocalReminderSystem.add,
         removePending: @escaping ([String]) async -> Void = LocalReminderSystem.removePending,
         isPending: @escaping (String) async -> Bool = LocalReminderSystem.isPending) {
        self.sources = sources
        self.isPending = isPending
        self.defaults = defaults
        self.season = season
        eve = LocalReminderScheduler(identifier: TripReminder.eveIdentifier,
                                     content: { Self.content($0, kind: TripReminder.eveKind) },
                                     add: add, removePending: removePending)
        back = LocalReminderScheduler(identifier: TripReminder.backIdentifier,
                                      content: { Self.content($0, kind: TripReminder.backKind) },
                                      add: add, removePending: removePending)
    }

    nonisolated private static func content(_ plan: TripReminder.Plan, kind: String) -> LocalReminderContent {
        LocalReminderContent(title: plan.title, body: plan.body,
                             userInfo: ["kind": kind, TripReminder.planKey: plan.planId], when: .dateMatching(plan.fireAt))
    }

    /// 送れていない直しを重ねたプラン
    nonisolated static func edited(_ plan: TripPlan, _ mine: TripPlanUnsent.Draft) -> TripPlan {
        TripPlan(planId: plan.planId, title: mine.title, startDate: mine.start, endDate: mine.end, days: mine.days,
                 createdAt: plan.createdAt, updatedAt: plan.updatedAt, share: plan.share, addedBy: plan.addedBy)
    }

    // MARK: - 材料

    /// 受け取るか。ログインか許可をまだ確かめている間は nil（前の予約を消さない）
    static func allowed(userId: String?, isUncertain: Bool, push: PushCenter) -> Bool? {
        guard userId != nil else { return isUncertain ? nil : false }
        return push.permission == .unknown ? nil : push.isEnabled && push.permission == .allowed
    }

    func update(userId: String?, allowed: Bool?, spots: [OfficialSpot], wishlist: Set<String>) {
        if let old = self.userId, old != userId { drop() }
        if isClosed, userId != nil {
            // ログアウトのあとに前の人のまま始まった通信も、ここで入れなくする
            isClosed = false
            generation += 1
        }
        self.userId = userId
        self.allowed = allowed
        self.spots = spots
        self.wishlist = wishlist
        refresh()
    }

    /// 通信を始めるときの札。人が替わったあとに届いた前の人の一覧と、あとから始めた読み書きより遅れた古い一覧を入れない
    struct Ticket: Sendable {
        fileprivate let generation: Int
        fileprivate let number: Int
    }
    private var generation = 0
    /// 人が出ていって、次の人がまだ来ていない。この間に届いた一覧は前の人のものなので入れない（起動してすぐは false）
    private var isClosed = false
    private var issued = 0
    private var adopted = 0

    func ticket() -> Ticket {
        issued += 1
        return Ticket(generation: generation, number: issued)
    }

    /// サーバーから届いた一覧。共有したプランを読めなかった返事なら、前に見えていた分を残す
    func adopt(_ list: TripPlanList, ticket: Ticket) {
        guard !isClosed, ticket.generation == generation, ticket.number > adopted else { return }
        adopted = ticket.number
        plans = TripPlansModel.merged(previous: plans ?? [], response: list)
        refresh()
    }

    // MARK: - 消す

    /// 「受け取らない」にした
    func turnOff() async {
        allowed = false
        await apply()
    }

    /// ログアウト、人の切り替え。材料と、鳴った覚えと、予約を消す。
    /// 後始末が遅れて、もう次の人の材料が入っていたら、予約だけを消して次の人の分で決め直す
    func forget(leaving: String?) async {
        if let leaving, let userId, userId != leaving {
            await removeAll()
            return refresh()
        }
        drop()
        forgetRung()
        userId = nil
        allowed = nil
        await removeAll()
        if userId == nil {
            defaults.removeObject(forKey: Self.ownerKey)
        } else {
            // 消している間に次の人が入った。その人の分まで消したかもしれないので決め直す
            refresh()
        }
    }

    private func drop() {
        isClosed = true
        generation += 1
        runs += 1
        plans = nil
        wishlist = []
    }

    private func removeAll() async {
        await eve.reschedule(nil, allowed: false)
        await back.reschedule(nil, allowed: false)
        await season.reschedule(nil, allowed: false)
    }

    // MARK: - 入れ替える

    private var isQueued = false
    /// 決め直した回数。入れ替えの途中で次が始まったら、古い回は続けない
    private var runs = 0

    /// 材料が変わった。続けて呼ばれた分は1回にまとめる
    func refresh() {
        guard userId != nil || allowed != nil, !isQueued else { return }
        isQueued = true
        latest = Task {
            isQueued = false
            await apply()
        }
    }
    private var latest: Task<Void, Never>?

    /// 頼んだ入れ替えが終わるまで待つ（試験）
    func settled() async {
        var seen: Task<Void, Never>?
        while let task = latest, task != seen {
            await task.value
            seen = task
        }
    }

    private func apply() async {
        runs += 1
        let run = runs
        guard let allowed else { return }
        guard allowed, let userId else { return await removeAll() }
        // 前の人の予約と覚えが残っていたら（アプリを閉じている間にログインが切れたあと、別の人が入った）、プランを読めなくても先に消す
        if defaults.string(forKey: Self.ownerKey) != userId {
            if defaults.string(forKey: Self.ownerKey) != nil {
                forgetRung()
                await removeAll()
                guard run == runs else { return }
            }
            defaults.set(userId, forKey: Self.ownerKey)
        }
        guard let plans else { return }

        let now = sources.now()
        let zone = sources.zone()
        for (key, id) in [(Self.eveKey, eve.identifier), (Self.backKey, back.identifier), (Self.seasonKey, season.identifier)] {
            await settleZone(key, id: id, now: now, zone: zone)
            guard run == runs else { return }
        }
        let storyDay = sources.storyFireAt().map { TripPlanText.ymd(pickedIn: zone, $0) }
        let trips = TripReminder.trips(sources.visible(plans, userId))
        let nextEve = TripReminder.eve(trips, now: now, zone: zone, rung: rung(Self.eveKey, now: now),
                                       start: { sources.start($0.plan.planId, $0.start) }, name: placeName)
        let nextBack = TripReminder.back(trips, now: now, zone: zone, storyDay: storyDay, rung: rung(Self.backKey, now: now),
                                         posted: { sources.posted($0, $1, userId) },
                                         stayedHome: { trip in trip.end.map { sources.stayedHome(trip.start, $0) } ?? false })

        await eve.reschedule(nextEve, allowed: true)
        guard run == runs else { return }
        remember(Self.eveKey, eve.scheduled.map { ($0.tripKey, $0.day, TripReminder.hour) }, now: now, zone: zone)
        if case .set(let plan) = nextBack {
            await back.reschedule(plan, allowed: true)
            guard run == runs else { return }
            remember(Self.backKey, back.scheduled.map { ($0.tripKey, $0.day, TripReminder.hour) }, now: now, zone: zone)
        }
        // 索引が取れていない間は触らない（空の索引で前の予約を消さない）
        guard !spots.isEmpty else { return }
        var calendar = SeasonReminder.calendar
        calendar.timeZone = zone
        let nextSeason = SeasonReminder.plan(now: now, spots: spots, wishlist: wishlist, calendar: calendar,
                                             busy: TripReminder.busyDays(trips, storyDay: storyDay),
                                             rung: rung(Self.seasonKey, now: now))
        await season.reschedule(nextSeason, allowed: true)
        guard run == runs else { return }
        remember(Self.seasonKey, season.scheduled.map { (String($0.day.prefix(7)), $0.day, SeasonReminder.hour) }, now: now, zone: zone)
    }

    /// 1か所目の名前。撮影地は鍵しか持っていないので、鍵がそのまま名前として読めるものだけ
    private func placeName(_ item: TripItem) -> String? {
        switch item {
        case .spot(let spotId, _):
            return spots.first { $0.spotId == spotId }?.name
        case .location(let slug, _):
            let name = slug.removingPercentEncoding ?? slug
            return name.contains("-") || name.allSatisfy(\.isASCII) ? nil : name
        }
    }

    // MARK: - 鳴った覚え

    private static let ownerKey = "localReminder.owner"
    private static let eveKey = "localReminder.eve"
    private static let backKey = "localReminder.back"
    private static let seasonKey = "localReminder.season"

    private func forgetRung() {
        for key in [Self.eveKey, Self.backKey, Self.seasonKey] { defaults.removeObject(forKey: key) }
    }

    /// 予約した印と、鳴る時刻を覚える。日をずらす決まりがあるので、覚えないと、鳴ったあとに別の日が選ばれて2度鳴る。
    /// 次の予約を入れても、最後に鳴った印は残す（鳴ったあとに開くと、すぐ次の予約に替わる）
    private func remember(_ key: String, _ placed: (mark: String, day: String, hour: Int)?, now: Date, zone: TimeZone) {
        var kept: [String: Any] = [:]
        if let rung = rung(key, now: now) { kept["rung"] = rung }
        if let placed, let at = LocalReminderTime.date(day: placed.day, hour: placed.hour, zone: zone) {
            kept["mark"] = placed.mark
            kept["at"] = at
            kept["day"] = placed.day
            kept["hour"] = placed.hour
        }
        if kept.isEmpty { defaults.removeObject(forKey: key) } else { defaults.set(kept, forKey: key) }
    }

    /// 予約は、鳴る時点のその土地の時刻で鳴る。別の時刻帯の土地へ移っていたら、覚えた瞬間（`at`）をいまの土地の時刻に直す。
    /// 直すと「もう鳴った」が「まだ」に変わるときだけ、予約が端末に残っているかを確かめる（移る前に鳴っていたら、そのまま）
    private func settleZone(_ key: String, id: String, now: Date, zone: TimeZone) async {
        guard var kept = defaults.dictionary(forKey: key), let at = kept["at"] as? Date, let day = kept["day"] as? String,
              let hour = kept["hour"] as? Int, let local = LocalReminderTime.date(day: day, hour: hour, zone: zone), local != at else { return }
        if at <= now, local > now {
            let run = runs, stays = await isPending(id)
            guard stays, run == runs else { return }
        }
        kept["at"] = local
        defaults.set(kept, forKey: key)
    }

    /// 最後に鳴った印（1つも鳴っていなければ nil）
    private func rung(_ key: String, now: Date) -> String? {
        guard let kept = defaults.dictionary(forKey: key) else { return nil }
        if let at = kept["at"] as? Date, at <= now, let mark = kept["mark"] as? String { return mark }
        return kept["rung"] as? String
    }
}
