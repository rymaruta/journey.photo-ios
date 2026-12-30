import Combine
import Foundation

/// UI テストで旅行プランの日程を動かすための**見本のプラン**（Debug のときだけ・2026-11-10 札 #521）。
///
/// 起動の指定 `-JPTripPlanFixture YES` で、旅行プランの口（`TripPlanService`）が**サーバーへ送らず**、
/// 端末の中の見本のプランを読み書きする。見本の利用者（`-JPPreviewUserId`）は鍵を持たず `/user/trips` が読めないので、
/// これが無いと日程の画面・区間のシート・「旅行プランに入れる」のシートを撮れない。
///
/// - 見本: 「金沢・福井の旅」（出発は今日の 30 日後・2 日・5 か所・時間帯の案内あり・金沢 → 千里浜の遠い区間あり）と
///   「函館の旅」（日付なし・1 日・1 か所）
/// - 書き込み（`update`）は端末の中の見本を書き換え、**送った回数**（`sends`）を数える。日程の画面は Debug のときだけ
///   この数を見える所に出す（自動保存が「手を止めてからまとめて送る」かを UI テストで数で確かめる）
/// - `-JPTripPlanFixtureOffline YES`: 日程の画面を圏外として扱う（送らない・移動の見込みを聞かない）
/// - `-JPTripPlanFixtureFail YES`: 書き込みを断る（「まだ送れていません」を撮る）
/// - `-JPTripPlanFixtureSoon YES`: 出発が2日後の見本「週末の鎌倉」を先頭に足す（ホームの上の札の「⋯」を撮る・2026-11-12）
///
/// - `-JPTripNowPhotosFixture YES`: 「旅のいま」で、今日の1か所目の近くで10分前に撮った写真があることにする
///
/// - `-JPTripReminderFixture eve|back`: 明日からの旅か、2日前に帰った旅を足し、その知らせ（`TripReminder`）を押した形で始める
///
/// 🔴 **Release では必ず効かない**（`isOn` などは `#if DEBUG` の外では false）
enum TripPlanFixture {

    static let key = "JPTripPlanFixture"
    static let offlineKey = "JPTripPlanFixtureOffline"
    static let failKey = "JPTripPlanFixtureFail"
    static let soonKey = "JPTripPlanFixtureSoon"
    static let noneKey = "JPTripPlanFixtureNone"

    /// 見本のプランを1つも持たない（`-JPTripPlanFixtureNone YES`・ホームの先頭の旅行プランの札の「旅行プランを作る」を撮る・2026-12-11 札 #875）
    static var none: Bool {
        #if DEBUG
        return isOn && UserDefaults.standard.bool(forKey: noneKey)
        #else
        return false
        #endif
    }

    /// 出発の近い見本を足す（ホームの上の札に「出発まで 2 日」を出す）
    static var soon: Bool {
        #if DEBUG
        return isOn && UserDefaults.standard.bool(forKey: soonKey)
        #else
        return false
        #endif
    }

    static var isOn: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: key)
        #else
        return false
        #endif
    }

    static var offline: Bool {
        #if DEBUG
        return isOn && UserDefaults.standard.bool(forKey: offlineKey)
        #else
        return false
        #endif
    }

    static var failing: Bool {
        #if DEBUG
        return isOn && UserDefaults.standard.bool(forKey: failKey)
        #else
        return false
        #endif
    }

    /// 見本のプラン。台帳に在る撮影スポットの鍵（`content/spots.json` の石川県・福井県）
    /// 金沢のプランを仲間と共有している見本（`-JPTripShareFixture YES`・2026-11-12・`TripShareFixtureStore`）
    static var shared: Bool {
        #if DEBUG
        return isOn && UserDefaults.standard.bool(forKey: "JPTripShareFixture")
        #else
        return false
        #endif
    }

    /// 共有の見本に、お金の記録も入れておくか（`-JPTripMoneyFixture YES`・2026-12-23。1人あたりと精算が出る姿を撮る）
    static var money: Bool {
        #if DEBUG
        return shared && UserDefaults.standard.bool(forKey: "JPTripMoneyFixture")
        #else
        return false
        #endif
    }

    static func initialPlans(today: Date, soon: Bool = TripPlanFixture.soon) -> [TripPlan] {
        if none { return [] }
        let start = TripPlanText.calendar.date(byAdding: .day, value: 30, to: today) ?? today
        let end = TripPlanText.calendar.date(byAdding: .day, value: 1, to: start) ?? start
        #if DEBUG
        // App Store の見本（`StoreDemo`・札 #604）: 金沢のプランは本物の台帳のスポットを指していて、見本の索引では名前を引けない。
        // 見本の観光スポット4か所で組んだプランだけにする
        if StoreDemo.isOn {
            return [StoreDemo.tripPlan(start: TripPlanText.ymd(start), end: TripPlanText.ymd(end), shared: shared,
                                       me: TripShareFixtureStore.me, friend: TripShareFixtureStore.friend)]
        }
        #endif
        let kanazawa = TripPlan(
            planId: "fixture-kanazawa", title: "金沢・福井の旅",
            startDate: TripPlanText.ymd(start), endDate: TripPlanText.ymd(end),
            days: [
                TripDay(items: [
                    .spot(spotId: "sp_64ff5284da9e", note: nil),   // ひがし茶屋街（夜明け・朝）
                    .spot(spotId: "sp_346663d421dc", note: nil),   // 金沢城公園（朝・夕方の斜光・夜）
                    .spot(spotId: "sp_4e69d634a874", note: nil),   // 千里浜なぎさドライブウェイ（遠い区間・夕方の斜光）
                ]),
                TripDay(items: [
                    .spot(spotId: "sp_55aafc4eff86", note: nil),   // 越前海岸 呼鳥門（夕方の斜光）
                    .spot(spotId: "sp_6cfe84e90826", note: nil),   // 越前岬（夕方の斜光・重なり）
                ]),
            ],
            createdAt: "2026-11-10T00:00:00Z", updatedAt: "2026-11-10T00:00:00Z",
            share: shared ? TripShare(ownerId: TripShareFixtureStore.me,
                                      memberIds: [TripShareFixtureStore.me, TripShareFixtureStore.friend], rev: 3) : nil,
            addedBy: shared ? ["s:sp_64ff5284da9e": TripShareFixtureStore.friend] : [:])
        let hakodate = TripPlan(planId: "fixture-hakodate", title: "函館の旅",
                                days: [TripDay(items: [.location(slug: "函館", note: nil)])],
                                createdAt: "2026-11-01T00:00:00Z", updatedAt: "2026-11-01T00:00:00Z")
        // 2026-11-11 owner の実機の形（1 日 1 か所・空の日）に、海を越える日を足したもの。
        // 日をまたぐ区間・長い移動（日本 → ブラジル）・空の日の追加の行を撮る（`testCapturesTripPlanLongLegs`）
        let longEnd = TripPlanText.calendar.date(byAdding: .day, value: 3, to: start) ?? start
        let brazil = TripPlan(
            planId: "fixture-kyoto-brazil", title: "京都とブラジルの旅",
            startDate: TripPlanText.ymd(start), endDate: TripPlanText.ymd(longEnd),
            days: [
                TripDay(items: [.spot(spotId: "sp_d41c6b8e7025", note: nil)]),   // 伏見稲荷大社
                TripDay(items: [.spot(spotId: "sp_4e08cfbfd65d", note: nil)]),   // 一乗寺 圓光寺
                TripDay(),                                                        // 空の日
                TripDay(items: [.spot(spotId: "sp_2f29aa9f9a28", note: nil)]),   // サンパウロ美術館
            ],
            createdAt: "2026-10-01T00:00:00Z", updatedAt: "2026-10-01T00:00:00Z")
        var base = [kanazawa, hakodate, brazil]
        if onTrip { base.insert(onTripPlan(), at: 0) }
        if let reminder = reminderPlan() { base.insert(reminder, at: 0) }
        guard soon else { return base }
        // 出発が2日後（ホームの上の札は出発の7日前から出る・`HomeTopCard.departureWindowDays`）
        let soonStart = TripPlanText.calendar.date(byAdding: .day, value: 2, to: today) ?? today
        let soonEnd = TripPlanText.calendar.date(byAdding: .day, value: 1, to: soonStart) ?? soonStart
        let kamakura = TripPlan(planId: "fixture-kamakura", title: "週末の鎌倉",
                                startDate: TripPlanText.ymd(soonStart), endDate: TripPlanText.ymd(soonEnd),
                                days: [TripDay(items: [.location(slug: "鎌倉", note: nil)]), TripDay()],
                                createdAt: "2026-11-12T00:00:00Z", updatedAt: "2026-11-12T00:00:00Z")
        return [kamakura] + base
    }

    /// 写真から付く「着いた」の見本（鍵は `TripNow.arrivedKeys`）。端末の写真は読まない
    static func photoArrivals(_ stops: [TripNow.Stop], now: Date) -> [String: Date] {
        #if DEBUG
        guard isOn, UserDefaults.standard.bool(forKey: "JPTripNowPhotosFixture"),
              let first = TripNow.arrivedKeys(stops).first else { return [:] }
        return [first: now.addingTimeInterval(-600)]
        #else
        return [:]
        #endif
    }

    /// 押したことにする知らせの種類（`TripReminder.eveKind`・`backKind`）
    static var reminderKind: String? {
        #if DEBUG
        guard isOn else { return nil }
        switch UserDefaults.standard.string(forKey: "JPTripReminderFixture") {
        case "eve": return TripReminder.eveKind
        case "back": return TripReminder.backKind
        default: return nil
        }
        #else
        return nil
        #endif
    }

    /// 知らせを押してから見直しを自分から開くまでに待つ長さ（秒）。過ぎたら開かない（読んでいる途中に割り込まない）。
    /// 見本では長くする（遅い Mac は索引を読むのに10秒を超える）
    static var reviewWait: TimeInterval { reminderKind == nil ? 10 : 60 }

    /// 知らせの見本の旅。帰った旅の日は、端末の写真の見本（`DevelopPreview`・4日前から2日前）と同じ
    private static func reminderPlan(now: Date = Date()) -> TripPlan? {
        guard let kind = reminderKind else { return nil }
        let today = TripPlanText.ymd(pickedIn: .current, now)
        let first = kind == TripReminder.eveKind ? 1 : -4
        return TripPlan(
            planId: "fixture-reminder", title: "金沢の旅",
            startDate: TripReminder.shift(today, by: first), endDate: TripReminder.shift(today, by: first + 2),
            days: [
                TripDay(items: [.spot(spotId: "sp_64ff5284da9e", note: nil), .spot(spotId: "sp_346663d421dc", note: nil)]),
                TripDay(items: [.spot(spotId: "sp_4e69d634a874", note: nil)]),
                TripDay(),
            ],
            createdAt: "2026-12-30T00:00:00Z", updatedAt: "2026-12-30T00:00:00Z")
    }

    /// 起動して1回だけ、見本の知らせを押したことにする
    @MainActor
    static func tapReminderOnce() {
        guard !tapped, let reminderKind,
              let destination = TripReminder.destination(["kind": reminderKind, TripReminder.planKey: "fixture-reminder"]) else { return }
        tapped = true
        TabRouter.shared.openTripReminder(destination)
    }
    @MainActor private static var tapped = false

    static let onTripKey = "JPTripPlanFixtureOnTrip"

    /// 旅の途中の見本を先頭に足す（`-JPTripPlanFixtureOnTrip YES`・2026-11-16 使い勝手の見直し A2）。
    /// 昨日出発・明日帰着の3日の旅で、**今日は2日目**（ホームの札「旅の最中 2日目」→ 押すと今日の日まで送った日程）
    static var onTrip: Bool {
        #if DEBUG
        return isOn && UserDefaults.standard.bool(forKey: onTripKey)
        #else
        return false
        #endif
    }

    /// 旅の途中の見本。今日は**端末の時刻帯の今日**（`HomeTopCard.today` と同じ・日本の朝に1日ずれない）
    static func onTripPlan(now: Date = Date(), zone: TimeZone = .current) -> TripPlan {
        let today = TripPlanText.date(fromYMD: TripPlanText.ymd(pickedIn: zone, now)) ?? now
        let start = TripPlanText.calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let end = TripPlanText.calendar.date(byAdding: .day, value: 1, to: today) ?? today
        return TripPlan(
            planId: "fixture-ontrip", title: "金沢、福井の旅",
            startDate: TripPlanText.ymd(start), endDate: TripPlanText.ymd(end),
            days: [
                TripDay(items: [
                    .spot(spotId: "sp_64ff5284da9e", note: nil),   // ひがし茶屋街
                    .spot(spotId: "sp_346663d421dc", note: nil),   // 金沢城公園
                ]),
                TripDay(items: [
                    // 大本山永平寺（公式サイトで読んだ時間がある）
                    .spot(spotId: "sp_b53a06e14f8d", note: L("開門に合わせて、人の少ないうちに撮る", "Shoot early, before the crowds")),
                    .spot(spotId: "sp_6cfe84e90826", note: nil),   // 越前岬
                ]),
                TripDay(items: [.spot(spotId: "sp_4e69d634a874", note: nil)]),   // 千里浜なぎさドライブウェイ
            ],
            createdAt: "2026-11-16T00:00:00Z", updatedAt: "2026-11-16T00:00:00Z")
    }
}

/// 見本のプランの置き場（端末の中・アプリを閉じれば消える）
actor TripPlanFixtureStore {
    static let shared = TripPlanFixtureStore()

    private var plans: [TripPlan]?
    private var version = 0
    /// 書き込み（`update`）を受けた回数
    private var sends = 0

    private func current() -> [TripPlan] {
        if let plans { return plans }
        let made = TripPlanFixture.initialPlans(today: Date())
        plans = made
        return made
    }

    /// 本番と同じく取り消しを見る（本番は `RequestLimiter.acquire` が `Task.checkCancellation`・確かめ役の指摘）
    func list() throws -> [TripPlan] {
        try Task.checkCancellation()
        // 保存した旅の見本（札 #1055）は、一覧が読めなかった形で撮る
        if PreviewSession.savedTrips { throw URLError(.notConnectedToInternet) }
        return current()
    }

    func create(title: String, days: [TripDay]?, startDate: String?, endDate: String?) -> [TripPlan] {
        version += 1
        let plan = TripPlan(planId: "fixture-new-\(version)", title: title, startDate: startDate, endDate: endDate,
                            days: days ?? [], createdAt: Self.stamp(version), updatedAt: Self.stamp(version))
        plans = [plan] + current()
        return current()
    }

    func update(planId: String, _ patch: TripPlanService.Patch) throws -> [TripPlan] {
        try Task.checkCancellation()
        if TripPlanFixture.failing {
            throw TripPlanService.Refused(message: L("見本: 書き込みを断りました。", "Sample: the write was refused."))
        }
        version += 1
        var list = current()
        guard let i = list.firstIndex(where: { $0.planId == planId }) else { return list }
        let old = list[i]
        func date(_ new: String?, _ was: String?) -> String? {
            guard let new else { return was }
            return new.isEmpty ? nil : new
        }
        list[i] = TripPlan(planId: old.planId, title: patch.title ?? old.title,
                           startDate: date(patch.startDate, old.startDate), endDate: date(patch.endDate, old.endDate),
                           days: patch.days ?? old.days, createdAt: old.createdAt, updatedAt: Self.stamp(version),
                           share: old.share.map { TripShare(ownerId: $0.ownerId, memberIds: $0.memberIds, rev: $0.rev + 1) },
                           addedBy: old.addedBy)
        plans = list
        sends += 1
        let count = sends
        Task { @MainActor in TripPlanFixtureCounter.shared.sends = count }
        return list
    }

    func delete(planId: String) -> [TripPlan] {
        plans = current().filter { $0.planId != planId }
        return current()
    }

    private static func stamp(_ n: Int) -> String {
        String(format: "2026-11-10T00:00:%02dZ", min(n, 59))
    }
}

/// 送った回数（日程の画面が Debug のときだけ出す）
@MainActor
final class TripPlanFixtureCounter: ObservableObject {
    static let shared = TripPlanFixtureCounter()
    @Published var sends = 0
    /// 運ぶ操作の数（見本のときだけ・2026-11-11 運ぶの回帰を数で分ける）:
    /// 持ち上がった（preview が出た）・落とす先に入った（isTargeted が真）・落とした（drop が呼ばれた）・断った
    @Published var lifted = 0
    @Published var targeted = 0
    @Published var dropped = 0
    @Published var rejected = 0

    var dragLine: String { "lift=\(lifted) target=\(targeted) drop=\(dropped) reject=\(rejected)" }

    /// 運ぶ操作の出来事の並び（見本のときだけ・(b)「持ち上がったが落ちない」をどの部品で止まったかで分ける）。
    /// `L` 持ち上がった（preview が出た）・`E` preview が消えた・`T+日.行` 落とす先に入った・`T-日.行` 出た・
    /// `D日.行` drop が呼ばれた・`R` 断った・`S` 落とした先の日程に入れた。`@` の後は持ち上がってからのミリ秒。最後の 24 個
    @Published var trail: [String] = []
    private var liftedAt: Date?

    func mark(_ event: String) {
        let now = Date()
        if event == "L" { liftedAt = now }
        let ms = liftedAt.map { Int(now.timeIntervalSince($0) * 1000) } ?? -1
        trail.append("\(event)@\(ms)")
        if trail.count > 24 { trail.removeFirst(trail.count - 24) }
        clockTrail.append("\(event)@\(Self.clock(now))")
        if clockTrail.count > 24 { clockTrail.removeFirst(clockTrail.count - 24) }
        publishPerf()
    }

    // MARK: - 速さの数（札 #677・回 1672/1682。見本のときだけ。UI テストが値で読み、ログにも出す）
    //
    // 数えるだけの値は `@Published` にしない（描くたびに数えるので、知らせると描き直しが続く）。
    // 見える値（`perfLine`）は、出来事の印と、主の糸が止まったのを見つけたときだけ更新する

    /// 旅行プランの頁の body が呼ばれた回数・日の区切りを組んだ回数
    var bodyCount = 0
    var daySectionCount = 0
    /// 着く時刻の計算（`dayTimes`）の回数と合計の時間（ナノ秒）
    var timesCalls = 0
    var timesNanos: UInt64 = 0
    /// 主の糸が 120ms 以上止まった回（長さ ms と、止まりが終わった壁時計）。最後の 16 個
    private(set) var stalls: [String] = []
    private(set) var maxStallMs = 0
    /// 出来事の印を壁時計（秒の下3桁.ms）で。UI テストの時計と並べて読む
    private(set) var clockTrail: [String] = []
    @Published private(set) var perfLine = ""
    private var watchdog: Timer?
    private var lastBeat = Date()

    /// 壁時計を「秒の下3桁.ミリ秒」に（UI テストの側も同じ形で出す）
    nonisolated static func clock(_ date: Date) -> String {
        let t = date.timeIntervalSince1970
        return String(format: "%07.3f", t.truncatingRemainder(dividingBy: 1000))
    }

    /// 主の糸の見張り（50ms ごとに打つ。打つ間が 120ms を超えたら、その間は主の糸が止まっていた）
    func startWatchdog() {
        guard watchdog == nil else { return }
        lastBeat = Date()
        let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated { TripPlanFixtureCounter.shared.beat() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    private func beat() {
        let now = Date()
        let gap = Int(now.timeIntervalSince(lastBeat) * 1000) - 50
        lastBeat = now
        guard gap >= 120 else { return }
        maxStallMs = max(maxStallMs, gap)
        stalls.append("\(gap)ms@\(Self.clock(now))")
        if stalls.count > 16 { stalls.removeFirst(stalls.count - 16) }
        publishPerf()
    }

    func countTimes(_ began: DispatchTime) {
        timesCalls += 1
        timesNanos += DispatchTime.now().uptimeNanoseconds - began.uptimeNanoseconds
    }

    private func publishPerf() {
        let line = "body=\(bodyCount) day=\(daySectionCount) times=\(timesCalls)/\(timesNanos / 1_000_000)ms "
            + "stallMax=\(maxStallMs)ms stalls[\(stalls.joined(separator: " "))] clock[\(clockTrail.joined(separator: " "))]"
        perfLine = line
        NSLog("TRIPPERF \(line.replacingOccurrences(of: "%", with: "pct"))")
    }

    var trailLine: String { trail.joined(separator: " ") }
}
