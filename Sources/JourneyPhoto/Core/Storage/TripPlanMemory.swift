import Combine
import Foundation

/// 旅の本棚の白い本のための、旅行プランの**メモリだけの控え**（2026-12-23）。
///
/// 旅行プランの一覧は端末に書き残さない（`TripPlanService` の決まり）。マイページの棚を開くたびに読み直しを待つと白い本が毎回あとから
/// 出るので、アプリが動いている間だけ覚えておく。旅行プランの画面が読んだ・書いた一覧もここへ入る（`TripPlansModel`）ので、
/// 日付を変えて戻った棚は読み直さずに新しくなる。**ログアウトで空にする**（`AuthStore.settleSignedOut`）
@MainActor
final class TripPlanMemory: ObservableObject {
    static let shared = TripPlanMemory()

    /// 最後に読めた一覧。nil は一度も読めていない
    @Published private(set) var plans: [TripPlan]?
    /// 最後に棚に出したもの（棚を開き直したとき、すぐ同じ背を出す）
    @Published var shown = TripPlanShelf.Shown()

    private var owner: String?
    private var readAt: Date?
    /// 覚えている一覧を読み始めたときの、ほかの画面での書き換えの回数（`TripPlanChanges.revision`）
    private var readRevision: Int?
    private var generation = 0
    private var issued = 0
    private var adopted = 0

    /// この間に読めた一覧があれば、棚を開いただけでは読み直さない
    static let freshSeconds: TimeInterval = 60

    init() {}

    /// 棚を開いた人。替わっていたら前の人の分を空にする
    func use(_ userId: String?) {
        guard owner != userId else { return }
        clear()
        owner = userId
    }

    /// 読み書きを始めるときに受け取る札。人が替わったあとに届いた答えと、あとから始めた読み書きより遅れて届いた古い答えを入れない
    struct Ticket {
        fileprivate let generation: Int
        fileprivate let number: Int
        fileprivate let revision: Int
    }

    func ticket(revision: Int) -> Ticket {
        issued += 1
        return Ticket(generation: generation, number: issued, revision: revision)
    }

    /// 読めた（書いたあとの）一覧を入れる。棚を一度も開いていなければ何も覚えない
    func adopt(_ list: [TripPlan], ticket: Ticket, now: Date = Date()) {
        guard owner != nil, ticket.generation == generation, ticket.number > adopted else { return }
        adopted = ticket.number
        if plans != list { plans = list }
        readAt = now
        readRevision = ticket.revision
    }

    /// 読み直さなくてよいか。ほかの画面で旅行プランを書き換えていたら（`revision` が進んでいたら）読み直す
    func isFresh(revision: Int, within seconds: TimeInterval = TripPlanMemory.freshSeconds, now: Date = Date()) -> Bool {
        guard plans != nil, let readAt, readRevision == revision else { return false }
        return now.timeIntervalSince(readAt) < seconds
    }

    /// この間に「1つも無い」と読めていれば、マップを開いても旅行プランを聞き直さない（`MapTripPlanCountLoader`）
    static let noneSeconds: TimeInterval = 600

    /// 旅行プランが1つも無いと、少し前に読めているか。このアプリで作れば控えが替わるので、すぐ false になる
    func knowsNone(revision: Int, now: Date = Date()) -> Bool {
        plans?.isEmpty == true && isFresh(revision: revision, within: Self.noneSeconds, now: now)
    }

    func clear() {
        generation += 1
        owner = nil
        readAt = nil
        readRevision = nil
        plans = nil
        shown = TripPlanShelf.Shown()
    }
}
