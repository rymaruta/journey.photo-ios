import Combine
import Foundation

/// 送れていない旅行プランの直し（`TripPlanUnsent`）の端末の置き場。人ごと、プランごとに1つ。
/// 読むたびに端末から読む（控えを持たない）——アプリの別の所が書いた分を、古い控えで上書きしないように
struct TripPlanUnsentStore {

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    static let prefix = "journey-photo-trip-unsent."
    static func key(_ userId: String) -> String { "\(prefix)\(userId)" }

    func load(for userId: String) -> [String: TripPlanUnsent] {
        guard !userId.isEmpty, let data = defaults.data(forKey: Self.key(userId)) else { return [:] }
        return (try? JSONDecoder().decode([String: TripPlanUnsent].self, from: data)) ?? [:]
    }

    func save(_ rows: [String: TripPlanUnsent], for userId: String) {
        guard !userId.isEmpty else { return }
        guard !rows.isEmpty, let data = try? JSONEncoder().encode(rows) else { return removeData(for: userId) }
        defaults.set(data, forKey: Self.key(userId))
    }

    /// 退会（`AccountLocalData.remove`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: Self.key(userId))
    }

    /// 本人が押したログアウト。`keeping` があれば、その人の分だけ残す（別の人が入った）
    func removeAll(keeping userId: String? = nil) {
        let kept = userId.map(Self.key)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.prefix) && key != kept {
            defaults.removeObject(forKey: key)
        }
    }
}

/// 圏外で直した旅行プランを端末に残し、つながったら送る（2026-12-22）。
///
/// - 日程の画面は、変えるたびにここへ残し（`keep`）、送れたら消す（`sent`）。開き直したら続きから出す
/// - 画面を開いていない間は、電波が戻った、アプリを開いた、前面に戻ったときに `sendWaiting` が送る
/// - 別の人や別の端末が先に直していたら、画面と同じ決め方（`TripPlanMerge.step`）。重ねられないものは送らずに残し、
///   知らせて、日程の画面で選んでもらう
/// - 人が替わるときの決まりは、送れなかったメッセージ（`DMOutbox.userChanged`）と同じ
@MainActor
final class TripPlanUnsentCenter: ObservableObject {

    /// UI テストの見本（`-JPTripPlanFixture`）は別の置き場で、起動のたびに空から（次の試験に直しを持ち越さない）
    static let shared: TripPlanUnsentCenter = {
        guard TripPlanFixture.isOn, let fixture = UserDefaults(suiteName: fixtureSuite) else { return TripPlanUnsentCenter() }
        fixture.removePersistentDomain(forName: fixtureSuite)
        return TripPlanUnsentCenter(store: TripPlanUnsentStore(defaults: fixture))
    }()
    nonisolated static let fixtureSuite = "JPTripUnsentFixture"

    /// 画面の外で送った結果（知らせに出す）
    enum Notice: Equatable {
        case sent
        /// 選んでもらう所がある・断られた（プランの題）
        case ask(String)
        case gone(String)

        var text: String {
            switch self {
            case .sent: return TripAutosave.sentLaterToast
            case .ask(let title): return TripAutosave.askToast(title)
            case .gone(let title): return TripAutosave.goneToast(title)
            }
        }
    }

    /// サーバーとのやりとり（`TripPlanService`）。試験で差し替える
    struct Remote {
        var list: @MainActor () async throws -> [TripPlan]
        var update: @MainActor (String, TripPlanService.Patch) async throws -> Void
    }

    /// 送れていない直しのあるプラン（一覧の札と、保存した旅の1行のため）
    @Published private(set) var waitingIds: Set<String> = []

    private let store: TripPlanUnsentStore
    private var owner: String?
    /// 日程の画面を開いている数（プランごと）。開いている間は画面が送る
    private var editing: [String: Int] = [:]
    private var isSending = false
    /// 最後に送れた直し（プランごと）。同じ直しをまだ持っている別の画面が、自分の送りを別の端末の変更と取り違えないため
    private var delivered: [String: TripPlanUnsent] = [:]

    init(store: TripPlanUnsentStore = TripPlanUnsentStore()) { self.store = store }

    private var rows: [String: TripPlanUnsent] { owner.map(store.load) ?? [:] }

    private func write(_ rows: [String: TripPlanUnsent]) {
        guard let owner else { return }
        store.save(rows, for: owner)
        LocalReminderCenter.shared.refresh()
        let ids = Set(rows.keys)
        if ids != waitingIds { waitingIds = ids }
    }

    // MARK: - 日程の画面から

    func unsent(_ planId: String) -> TripPlanUnsent? { rows[planId] }

    /// 直しを残す。誰か分からない間は残せない（false）
    @discardableResult
    func keep(base: TripPlan, mine: TripPlanUnsent.Draft) -> Bool {
        guard owner != nil else { return false }
        let start = TripPlanUnsent.Base(base)
        // 別の口がもう送った直し。残すと二重に送る
        if let done = delivered[base.planId], done.base == start, done.mine == mine { forget(base.planId); return true }
        var all = rows
        let next = TripPlanUnsent(base: start, mine: mine, tried: tried(from: base))
        guard all[base.planId] != next else { return true }
        all[base.planId] = next
        write(all)
        return true
    }

    /// `base` から直している画面にとっての、自分の前の送り。**別の姿から送った中身は返さない**——仲間の変更に重ねて送った
    /// 中身を自分の前の送りとみなすと、重ねる前の姿から直している画面が、仲間の変更を黙って消す
    func tried(from base: TripPlan) -> TripPlanUnsent.Draft? {
        let start = TripPlanUnsent.Base(base)
        if let row = rows[base.planId], row.base == start, let tried = row.tried { return tried }
        return delivered[base.planId].flatMap { $0.base == start ? $0.mine : nil }
    }

    /// 残してある直しが、この中身のままか。画面が離れたあとに違っていたら、別の画面が続きを直した、または送った
    func isKept(_ planId: String, as mine: TripPlanUnsent.Draft) -> Bool { rows[planId]?.mine == mine }

    /// `base` からのこの直しは、別の口がもう送ったか（残っている直しは無い）
    func isDelivered(base: TripPlan, mine: TripPlanUnsent.Draft) -> Bool {
        guard rows[base.planId] == nil, let done = delivered[base.planId] else { return false }
        return done.mine == mine && done.base == .init(base)
    }

    /// これから送る中身を覚える（返事だけ届かなかった回のため）
    func willSend(_ planId: String, _ draft: TripPlanUnsent.Draft) {
        change(planId) { $0.tried = draft }
    }

    /// 止めた（断られた・選んでもらう所がある）。画面で直す、選ぶ、開き直すまで、画面の外からは送らない
    func stop(_ planId: String) {
        change(planId) { $0.stopped = true }
    }

    /// `base` から直した `draft` を送れた。その間に直した分があれば、比べる相手を新しい姿にして残す。
    /// 送れた中身（`tried`）も覚えておく——開き直した画面は古い姿と比べ続けるので、無いと自分の送りを別の端末の変更と取り違える。
    /// 仲間の変更に重ねる前の姿から直した分は、比べる相手を替えない（替えると、次の送りが仲間の変更を消す）
    func sent(_ planId: String, _ draft: TripPlanUnsent.Draft, from base: TripPlan, now plan: TripPlan?) {
        guard owner != nil else { return }
        let from = TripPlanUnsent.Base(base)
        delivered[planId] = TripPlanUnsent(base: from, mine: draft)
        guard let row = rows[planId] else { return }
        guard row.mine != draft, let plan else { return forget(planId) }
        guard row.base == from else { return }
        change(planId) {
            $0.base = .init(plan)
            $0.tried = draft
        }
    }

    /// 忘れる（送れた・本人が残さないと決めた・プランを消した）
    func forget(_ planId: String) {
        var all = rows
        guard all.removeValue(forKey: planId) != nil else { return }
        write(all)
    }

    private func change(_ planId: String, _ edit: (inout TripPlanUnsent) -> Void) {
        var all = rows
        guard var row = all[planId] else { return }
        edit(&row)
        guard all[planId] != row else { return }
        all[planId] = row
        write(all)
    }

    func beginEditing(_ planId: String) { editing[planId, default: 0] += 1 }

    func endEditing(_ planId: String) {
        let left = (editing[planId] ?? 0) - 1
        editing[planId] = left > 0 ? left : nil
    }

    // MARK: - 人が替わる

    /// 今の人を知らせる（`AuthStore.state`）。本人が押したログアウトと退会、別の人のログインで消す。
    /// 期限切れと、圏外の起動で誰か分からなかった回（`mayReturn`）は残す
    func userChanged(to next: String?, mayReturn: Bool = false) {
        if next == nil, mayReturn { return }
        if next != owner { delivered = [:] }
        owner = next
        store.removeAll(keeping: next)
        waitingIds = Set(rows.keys)
    }

    // MARK: - つながったら送る

    /// 残っている直しを送る。日程の画面を開いているプランは、その画面に任せる
    func sendWaiting(_ remote: Remote) async -> [Notice] {
        guard !isSending, let me = owner else { return [] }
        let ids = rows.filter { !$0.value.stopped && editing[$0.key] == nil }.keys.sorted()
        guard !ids.isEmpty else { return [] }
        isSending = true
        defer { isSending = false }
        var notices: [Notice] = []
        for id in ids {
            guard let notice = await send(id, me: me, remote: remote) else { continue }
            if !notices.contains(notice) { notices.append(notice) }
        }
        return notices
    }

    /// 別の画面から同じプランに足す前に、残した直しを先に送る（追い越すと、自分の書き込みどうしがぶつかる・2026-12-30）。
    /// 送れずに残ったら、そのわけを返す（足さずに出す）。残した直しが無ければ何もしない。
    /// 日程の画面が送っている間（先に戻ったあとも送り終わるまで続く）は、終わるのを `patience` 秒まで待つ
    func sendBeforeAdding(to planId: String, remote: Remote, patience: TimeInterval = 20) async -> String? {
        let me = owner
        let limit = Date(timeIntervalSinceNow: patience)
        while isSending || (editing[planId] != nil && rows[planId]?.stopped == false) {
            guard isSending || Date() < limit else { return Labels.Common.checkConnection }
            do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return Labels.Common.checkConnection }
        }
        guard me == owner else { return Labels.Common.checkConnection }
        guard let me, let row = rows[planId] else { return nil }
        let ask = TripAutosave.askToast(TripPlan.displayTitle(row.mine.title))
        guard !row.stopped else { return ask }
        isSending = true
        defer { isSending = false }
        let notice = await send(planId, me: me, remote: remote)
        if case .gone? = notice { return notice?.text }
        guard let left = rows[planId] else { return nil }
        return left.stopped ? ask : Labels.Common.checkConnection
    }

    /// 1つのプランを送る。知らせることが無ければ nil（まだつながらない・もう届いていた）
    private func send(_ planId: String, me: String, remote: Remote) async -> Notice? {
        // 仲間の変更に重ねると残した直しが書き換わるので、画面が持っている姿を先に控える
        var asked: TripPlanUnsent?
        for _ in 0...TripAutosave.maxRebases {
            let list: [TripPlan]
            do { list = try await remote.list() } catch { return nil }
            // 読んでいる間に、人が替わった・画面を開いた・送れた
            guard owner == me, editing[planId] == nil, let row = rows[planId] else { return nil }
            asked = asked ?? row
            let title = TripPlan.displayTitle(row.mine.title)
            let server = list.first { $0.planId == planId }
            let step = TripPlanMerge.step(base: row.base.plan, mine: row.mine, tried: row.tried, server: server)
            guard case .send(let draft) = step, let server else {
                switch step {
                case .settled, .send:
                    delivered[planId] = asked
                    forget(planId)
                    return nil
                case .gone: forget(planId); return .gone(title)
                case .ask: stop(planId); return .ask(title)
                }
            }
            var patch = TripPlanText.patch(plan: server, days: draft.days, start: draft.start, end: draft.end, title: draft.title)
            patch.rev = server.share?.rev
            // 重ねた姿を先に残す（送ったあとで返事が届かなくても、重ねる前の姿で仲間の変更を消さない）
            change(planId) { $0 = TripPlanUnsent(base: .init(server), mine: draft, tried: draft) }
            do {
                try await remote.update(planId, patch)
                guard owner == me else { return nil }
                delivered[planId] = asked
                // 送っている間に画面を開いて直していたら、その分は残す（画面が送る）
                if rows[planId]?.mine == draft { forget(planId) }
                TripPlanChanges.shared.changed(planId)
                return .sent
            } catch is TripPlanService.Conflict {
                guard owner == me else { return nil }
                continue
            } catch {
                guard owner == me else { return nil }
                if Self.sendsAgain(after: error) { return nil }
                // 断られた（言葉の判定・上限など）。同じ中身は送り直さず、画面で見てもらう
                stop(planId)
                return .ask(title)
            }
        }
        return nil
    }

    /// あとでそのまま送り直してよい失敗か（届かなかった・混み合っている・サーバーの不調・ログインの期限）
    nonisolated static func sendsAgain(after error: Error) -> Bool {
        if TripPlansModel.isUnreachable(error) { return true }
        switch error as? APIError {
        case .notAuthenticated?, .decoding?: return true
        case .server(let status, _)?: return status == 401 || status == 429 || status >= 500
        default: return false
        }
    }

    /// 送って、結果を知らせる（起動・ログイン・前面に戻る・電波が戻る）
    func sendWaiting(trips: TripPlanService, toasts: ToastCenter) {
        Task {
            let notices = await sendWaiting(Remote(list: { try await trips.list() },
                                                   update: { _ = try await trips.update(planId: $0, $1) }))
            // 知らせは1つしか出ない（`ToastCenter` は積まない）ので、選んでもらう・残せなかったを先に、1つの文にまとめる
            let told = notices.filter { $0 != .sent }.map(\.text)
            guard !notices.isEmpty else { return }
            toasts.show(told.isEmpty ? TripAutosave.sentLaterToast : told.joined(separator: "\n"),
                        kind: told.isEmpty ? .success : .info)
        }
    }
}
