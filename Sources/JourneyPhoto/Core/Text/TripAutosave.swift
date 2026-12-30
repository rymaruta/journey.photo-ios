import Foundation

/// 旅行プランの日程の**自動保存**（2026-11-10 判断・札 #521・板 TripPlanDays の F34「変更は自動で保存されます」）。
///
/// 右上の「保存」を外し、**手を止めてから少し待ってまとめて送る**（`delay`）。書き込みの回数を抑えるため、
/// 打つたび・運ぶたびには送らない（自動保存で書き込みが増えるのは owner が任せた・札 #521 の秘書室の決め）。
///
/// - 送るのは今と同じ口（`TripPlanService.update`・変えた項目だけ）。プランの形もサーバーも変えない
/// - **送る前に読み直し、別の端末で変わっていたら知らせて止める**（`conflicted`）。日程は丸ごと送るので、
///   黙って送ると別の端末の直しを消す
/// - **送れなかった直しは画面にも端末にも残す**（2026-12-22・`TripPlanUnsentCenter`）。圏外なら確かめずに戻れて、
///   画面を離れても、アプリを閉じても、つながったら送る。前は端末に控えが無く、旅先の圏外で直した分が消えた
/// - 断られた、別の端末で変わっていたときは、本人が決めるまで送らない。戻るときは「保存せずに戻る」の確かめを出す
/// - 送れる状態で戻るときは、確かめずに送ってから戻る（`Leave.sendThenLeave`）
enum TripAutosave {

    /// 手を止めてから送るまで（2秒・提案の「止まってから 2 秒」）
    static let standardDelayNanoseconds: UInt64 = 2_000_000_000

    /// 待つ長さ。**UI テストの見本のときだけ**（Debug・`-JPTripPlanFixture` と `-JPTripPlanAutosaveDelay <秒>`）長くできる。
    /// 2026-11-10 run 969 で、UI テストの押す間が 2.4〜4.9 秒あり（押すたびに画面の木を読む分）、2 秒の待ちでは
    /// 「続けて直す」を作れなかった。まとめて送る仕組みは同じで、待つ長さだけを替えて数える
    static var delayNanoseconds: UInt64 {
        #if DEBUG
        let seconds = UserDefaults.standard.double(forKey: "JPTripPlanAutosaveDelay")
        if TripPlanFixture.isOn, seconds > 0 { return UInt64(seconds * 1_000_000_000) }
        #endif
        return standardDelayNanoseconds
    }

    enum Problem: Equatable {
        /// 圏外で送れなかった
        case offline
        /// 圏外の判定ではないのに届かなかった（弱い電波）。端末に残してあるので、つながったら送る
        case unreachable
        /// 送ったが断られた（サーバーの言い分）
        case failed(String)
        /// 別の端末でプランが変わっていた（送らずに止めた）
        case conflict
    }

    /// 直したら止めを外して送ってよい断りか。**言葉の判定の断り（`content_rejected`・2026-11-26）だけ**——
    /// 同じ文は送り直さず（`flushNow` は断られたあと待つ）、文を直したら次の自動保存で送る。
    /// ほかの断りは今までどおり「もう一度試す」を待つ
    static func liftsOnEdit(_ problem: Problem?) -> Bool {
        if case .failed(let text)? = problem { return text == APIError.contentRejectedText() }
        return false
    }

    /// 送ってよいか。変えていて、送っている最中でなく、止めている事情（別の端末の変更）が無いとき
    static func shouldSend(dirty: Bool, busy: Bool, problem: Problem?) -> Bool {
        dirty && !busy && problem != .conflict
    }

    /// 送る前の読み直しで、別の端末の変更を見つけたか。**開いたとき（最後に合わせたとき）の版**と比べる。
    /// サーバーで消されていた（`server == nil`）ときも止める
    static func conflicted(base: TripPlan?, server: TripPlan?) -> Bool {
        guard let base else { return false }
        guard let server else { return true }
        return (base.updatedAt ?? "") != (server.updatedAt ?? "")
    }

    /// 共有したプランで、ほかの仲間の変更に重ね直して送り直す回数の上限（読み直しで見つけた回と 409 の回を合わせて数える）
    static let maxRebases = 3

    /// 送ったあとにすること
    enum AfterSave: Equatable {
        /// 送れた
        case done
        /// 読み直して重ね直し、もう一度送る（数えた後の回数）
        case retry(rebases: Int)
        /// 止めて「まだ送れていません」を出す
        case fail
    }

    /// 送ったあとの決め方。**409（ほかの仲間が先に書いた）は読み直して送り直すが、回数を必ず数える**
    /// （2026-11-12 確かめ役の指摘: 409 の道で数えておらず、読み直しが古い姿を返し続けると上限なしに送り直した）。
    /// 409 はサーバーが共有したプランにだけ返す（本人だけのプランでは返らない）ので、手元のプランが共有と
    /// 知らない古い姿でも送り直す（読み直すと共有した姿と版が届き、版を添えて送れる）
    static func afterSave(ok: Bool, conflict: Bool, rebases: Int) -> AfterSave {
        if ok { return .done }
        if conflict, rebases < maxRebases { return .retry(rebases: rebases + 1) }
        return .fail
    }

    enum Leave: Equatable {
        /// そのまま戻る（変えていない・端末に残して電波を待っている）
        case now
        /// 送っている最中で、端末に残せていない（戻らせない・途中の失敗が消えた画面に出る）
        case wait
        /// 送れる（確かめずに送ってから戻る）
        case sendThenLeave
        /// 送れていない（断られた・別の端末の変更）。今の「保存せずに戻る」の確かめを出す
        case confirm
    }

    /// 電波のせいで送れていないだけか（つながれば送れる。本人に決めてもらうことは無い）
    static func waitsForSignal(_ problem: Problem?) -> Bool { problem == .offline || problem == .unreachable }

    /// - `kept`: 直しを端末に残してある（`TripPlanUnsentCenter`）。電波を待つだけなら、確かめずに戻れる。
    ///   送っている最中も、少し待って先に戻れる（`waitToLeave`）
    static func leave(dirty: Bool, sending: Bool, problem: Problem?, offline: Bool, kept: Bool) -> Leave {
        if sending { return kept ? .sendThenLeave : .wait }
        guard dirty else { return .now }
        if kept, waitsForSignal(problem) || (offline && problem == nil) { return .now }
        if offline || problem != nil { return .confirm }
        return .sendThenLeave
    }

    /// 戻るを押してから、送り終わるのを待つ長さ（弱い電波では、読み直しと保存で最長 40 秒かかる・2026-12-30）
    static let leaveWaitNanoseconds: UInt64 = 2_000_000_000

    enum LeaveWait: Equatable { case sent, notSent, tooLong }

    /// 送り終わるか、`limit` が過ぎるかの早い方。待ち切れなくても送りは止めない
    @MainActor
    static func waitToLeave(_ sending: Task<Bool, Never>,
                            limit: @escaping @MainActor () async -> Void = {
                                try? await Task.sleep(nanoseconds: TripAutosave.leaveWaitNanoseconds)
                            }) async -> LeaveWait {
        let (answers, answer) = AsyncStream<LeaveWait>.makeStream()
        let clock = Task { @MainActor in
            await limit()
            answer.yield(.tooLong)
        }
        Task { @MainActor in answer.yield(await sending.value ? .sent : .notSent) }
        defer { clock.cancel() }
        for await first in answers { return first }
        return .tooLong
    }

    /// `UnsavedLeave`（戻るの見た目・確かめ）に読み替える。送ってから戻る回も自前の戻るを出す
    static func unsaved(_ leave: Leave) -> UnsavedLeave {
        switch leave {
        case .now: return .now
        case .wait: return .wait
        case .sendThenLeave, .confirm: return .confirm
        }
    }

    /// 画面の外（「旅行プランに入れる」のシート）でプランが書き換わったとき、日程の画面が読み直すか。
    /// **送っていない直しが無く、送っている最中でもないときだけ**（直しがあるときに読み直すと、その直しが消える。
    /// そのときは送る前の読み直しが別の変更を見つけて止める）
    static func reloadsAfterOutsideChange(dirty: Bool, sending: Bool) -> Bool {
        !dirty && !sending
    }

    /// 止まったとき（`.conflict`）の頭の一文。**共有したプランは「ほかの仲間」**（2026-11-12 確かめ役の見直し2:
    /// 仲間が変えたのに「別の端末で」と出ていた）。本人だけのプランは今までどおり
    static func conflictLead(shared: Bool) -> String {
        shared ? L("ほかの仲間がこのプランを変えました。", "Someone else in this trip changed it.")
            : L("別の端末でこのプランが変わりました。", "This trip changed on another device.")
    }

    /// 画面の上に残す1行。無ければ nil。`shared`: 共有したプラン（止まったときの言い方を変える）
    /// `canKeep`: 止まったときに「変えた分を残す」も選べる（消されたプランには重ねられない）
    static func banner(_ problem: Problem?, dirty: Bool, shared: Bool = false, canKeep: Bool = false) -> String? {
        switch problem {
        case .none: return nil
        case .offline?:
            return dirty ? L("圏外のため、まだ送れていません。変更はこの iPhone に残してあり、電波が戻ったら送ります",
                             "You're offline, so changes aren't sent yet. They're kept on this iPhone and will be sent when you're back online.") : nil
        case .unreachable?:
            return dirty ? L("通信できず、まだ送れていません。変更はこの iPhone に残してあり、つながったら送ります",
                             "Couldn't connect, so changes aren't sent yet. They're kept on this iPhone and will be sent when you're connected.") : nil
        case .failed(let message)?:
            return dirty ? L("まだ送れていません。\(message)", "Not sent yet. \(message)") : nil
        case .conflict? where canKeep:
            return conflictLead(shared: shared)
                + L("この画面で変えた分を残すか、読み直すかを選んでください。読み直すと、変えた分は残りません",
                    " Keep the changes made here, or reload. Reloading drops them.")
        case .conflict?:
            return conflictLead(shared: shared) + L("読み直すと、この画面で変えた分は残りません",
                                                    " Reloading drops the changes made here.")
        }
    }

    // MARK: - 端末に残した直しの言葉（2026-12-22）

    /// 送れないまま戻ったときの知らせ
    static var keptToast: String {
        L("変更はこの iPhone に残しました。つながったら送ります", "Changes are kept on this iPhone and will be sent when you're connected.")
    }
    /// 一覧の札と、保存した旅（圏外の画面）に添える1行
    static var waitingLine: String { L("まだ送れていない変更があります", "Some changes aren't sent yet") }
    static var waitingOfflineNote: String {
        L("この旅には、まだ送れていない変更があります。電波が戻ったら送ります。下は変える前の日程です",
          "This trip has changes that aren't sent yet. They'll be sent when you're back online. The plan below is from before those changes.")
    }
    /// 画面の外から送れた・選んでもらう所がある・プランが無くなっていた
    static var sentLaterToast: String { L("送れていなかった日程の変更を送りました", "Your unsent plan changes were sent.") }
    static func askToast(_ title: String) -> String {
        L("「\(title)」に、まだ送れていない変更があります。旅行プランを開いて確かめてください",
          "\(title) has changes that aren't sent yet. Open the trip plan to review them.")
    }
    static func goneToast(_ title: String) -> String {
        L("「\(title)」が見つからないため、送れていなかった変更は残せませんでした",
          "\(title) no longer exists, so your unsent changes couldn't be kept.")
    }

    /// 見出しの下の一言（板 TripPlanDays: 「変更は自動で保存されます」）
    static func status(sending: Bool, problem: Problem?) -> String {
        if sending { return L("保存しています…", "Saving…") }
        if problem != nil { return waitingLine }
        return L("変更は自動で保存されます", "Changes are saved automatically")
    }
}

/// 手を止めてから待って送る（`TripAutosave.delayNanoseconds`）。**直すたびに前の待ちを取り消して待ち直す**ので、
/// 待ちより短い間で続けて直すと送るのは最後の1回だけになる。
///
/// 待ち方（`sleep`）を差し替えられる形にした（2026-11-10 札 #521）: UI テストは押す間が 2.4〜4.9 秒あり、
/// 実際の 2 秒の待ちでは「続けて直す」を作れない。単体テストで時計を差し替えて、0.5 秒おき・2.5 秒おきを数で見る
@MainActor
final class TripAutosaveDebouncer {

    typealias Sleep = @MainActor (UInt64) async throws -> Void
    typealias Action = @MainActor () async -> Void

    private let delay: UInt64
    private let sleep: Sleep
    /// 待っている仕事。**待つ間だけ**持つ（待ち終えたら外してから送る）
    private var waiting: Task<Void, Never>?
    /// 送っている最中
    private var sending = false
    /// 送っている間に直された（送り終えたら、この仕事で待ち直す）
    private var pendingAfterSend: Action?

    init(delay: UInt64 = TripAutosave.delayNanoseconds,
         sleep: @escaping Sleep = { try await Task.sleep(nanoseconds: $0) }) {
        self.delay = delay
        self.sleep = sleep
    }

    /// 待ち直す。待ち終えたら `action`（送る）。
    ///
    /// 🔴 **取り消すのは待っている間だけ**（2026-11-10 確かめ役の指摘・札 #521）。以前は送っている仕事まで
    /// 取り消していた——送る仕事の中の `flush()` が `cancel()` を呼ぶと自分を取り消し、続く読み直し
    /// （`RequestLimiter.acquire` の取り消しの確かめ）が投げて**一度も送れなかった**。送っている間に直したときは、
    /// 送っている仕事を止めず、送り終えてから待ち直す
    func schedule(_ action: @escaping Action) {
        if sending {
            pendingAfterSend = action
            return
        }
        waiting?.cancel()
        let delay = delay
        let sleep = sleep
        waiting = Task { @MainActor [weak self] in
            do { try await sleep(delay) } catch { return }
            guard let self, !Task.isCancelled else { return }
            // 待ち終えた。ここからは取り消さない（`cancel()` が届かないよう外してから送る）
            self.waiting = nil
            self.sending = true
            await action()
            self.sending = false
            if let next = self.pendingAfterSend {
                self.pendingAfterSend = nil
                self.schedule(next)
            }
        }
    }

    /// 待っている間の仕事を取り消す（すぐ送るとき・保存せずに戻るとき）。**送っている仕事は止めない**
    func cancel() {
        waiting?.cancel()
        waiting = nil
        pendingAfterSend = nil
    }
}
