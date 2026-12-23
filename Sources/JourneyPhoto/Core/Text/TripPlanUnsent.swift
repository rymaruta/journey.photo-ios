import Foundation

/// 旅行プランの、まだサーバーに送れていない直し1つ（2026-12-22）。
///
/// 前は日程の画面のメモリだけにあり、圏外で直してから画面を離れる、アプリを閉じると消えた。
/// 端末に残し（`TripPlanUnsentCenter`）、つながったら送る。
struct TripPlanUnsent: Codable, Equatable {

    /// 直した中身（日程の画面の下書き）
    struct Draft: Codable, Equatable {
        var days: [TripDay]
        var start: String?
        var end: String?
        var title: String
    }

    /// 直し始めたときのサーバーの姿。**別の人や別の端末が先に直したか**と、自分が変えた分を、これと比べて決める
    struct Base: Codable, Equatable {
        var planId: String
        var title: String
        var startDate: String?
        var endDate: String?
        var days: [TripDay]
        var createdAt: String?
        var updatedAt: String?
        var ownerId: String?
        var memberIds: [String]?
        var rev: Int?
        var addedBy: [String: String]

        init(_ plan: TripPlan) {
            planId = plan.planId
            title = plan.title
            startDate = plan.startDate
            endDate = plan.endDate
            days = plan.days
            createdAt = plan.createdAt
            updatedAt = plan.updatedAt
            ownerId = plan.share?.ownerId
            memberIds = plan.share?.memberIds
            rev = plan.share?.rev
            addedBy = plan.addedBy
        }

        var plan: TripPlan {
            var share: TripShare?
            if let ownerId, let rev { share = TripShare(ownerId: ownerId, memberIds: memberIds ?? [ownerId], rev: rev) }
            return TripPlan(planId: planId, title: title, startDate: startDate, endDate: endDate, days: days,
                            createdAt: createdAt, updatedAt: updatedAt, share: share, addedBy: addedBy)
        }
    }

    var base: Base
    var mine: Draft
    /// 最後に送ろうとした中身。届いたのに返事だけ受け取れなかった回を、別の端末の変更と取り違えないため
    var tried: Draft?
    /// 選んでもらう所がある、断られた。画面で開き直すまで自動では送らない
    var stopped = false
}

/// 送る直前に決めること。日程の画面と、画面の外から送る口（`TripPlanUnsentCenter`）が同じ決め方を通る
enum TripPlanMerge {

    enum Step: Equatable {
        /// サーバーはもう同じ中身（前の送信が届いていた、重ねたら変わる所が無い）
        case settled
        /// この中身を送る（ほかの仲間の変更があれば、その上に自分が変えた分を重ねたもの）
        case send(TripPlanUnsent.Draft)
        /// 両方で変えた所があって選べない。**黙って上書きも、黙って捨てることもせず、本人に選んでもらう**
        case ask
        /// サーバーに無い（消された、仲間から外れた）
        case gone
    }

    /// - `keepsMine`: 本人が「変えた分を残す」を選んだ。両方で変えた所は自分の中身にする
    static func step(base: TripPlan, mine: TripPlanUnsent.Draft, tried: TripPlanUnsent.Draft? = nil,
                     server: TripPlan?, keepsMine: Bool = false) -> Step {
        guard let server else { return .gone }
        guard differs(mine, from: server) else { return .settled }
        // 変わっていない、または変えたのは自分の前の送信（返事だけ届かなかった）
        guard TripAutosave.conflicted(base: base, server: server),
              tried.map({ differs($0, from: server) }) ?? true else { return .send(mine) }
        if !keepsMine, server.share == nil || clashes(base: base, mine: mine, server: server) { return .ask }
        let merged = rebased(base: base, mine: mine, server: server, keepsMine: keepsMine)
        return differs(merged, from: server) ? .send(merged) : .settled
    }

    static func differs(_ draft: TripPlanUnsent.Draft, from plan: TripPlan) -> Bool {
        TripPlanText.isDirty(plan: plan, days: draft.days, start: draft.start, end: draft.end, title: draft.title)
    }

    /// サーバーの姿の上に、自分が変えた分だけを重ねる（`TripShareText.rebase`）
    static func rebased(base: TripPlan, mine: TripPlanUnsent.Draft, server: TripPlan, keepsMine: Bool) -> TripPlanUnsent.Draft {
        var baseDays = base.days
        if keepsMine {
            // 向こうが外した場所に自分がメモを書いていた: 自分が足した場所として戻す（書いた字を失わない）
            let was = places(base.days), now = places(mine.days), theirs = places(server.days)
            let written = Set(was.keys.filter { key in
                guard let mine = now[key], theirs[key] == nil else { return false }
                return mine.note != was[key]?.note
            })
            let keys = TripShareText.keyed(base.days)
            baseDays = base.days.enumerated().map { d, day in
                TripDay(date: day.date, items: day.items.enumerated().filter { !written.contains(keys[d][$0.offset]) }.map(\.element))
            }
        }
        return TripPlanUnsent.Draft(
            days: TripShareText.rebase(base: baseDays, mine: mine.days, server: server.days),
            start: TripShareText.rebaseDate(base: base.startDate, mine: mine.start, server: server.startDate),
            end: TripShareText.rebaseDate(base: base.endDate, mine: mine.end, server: server.endDate),
            title: TripShareText.rebaseTitle(base: base.title, mine: mine.title, server: server.title))
    }

    /// 同じ所を両方が別の中身に変えたか。題、日付、場所のメモ、場所を置いた日を見る。
    /// 片方が外した場所は、もう片方がメモを書いていたときだけ数える（並びの順だけの違いは重ねて直せる）
    static func clashes(base: TripPlan, mine: TripPlanUnsent.Draft, server: TripPlan) -> Bool {
        func both(_ was: String?, _ a: String?, _ b: String?) -> Bool {
            let was = was ?? "", a = a ?? "", b = b ?? ""
            return a != was && b != was && a != b
        }
        if both(base.title, mine.title, server.title) || both(base.startDate, mine.start, server.startDate)
            || both(base.endDate, mine.end, server.endDate) { return true }
        let was = places(base.days), now = places(mine.days), theirs = places(server.days)
        return was.contains { key, before in
            switch (now[key], theirs[key]) {
            case let (a?, b?):
                return both(before.note, a.note, b.note) || (a.day != before.day && b.day != before.day && a.day != b.day)
            case let (a?, nil): return (a.note ?? "") != (before.note ?? "")
            case let (nil, b?): return (b.note ?? "") != (before.note ?? "")
            case (nil, nil): return false
            }
        }
    }

    private static func places(_ days: [TripDay]) -> [String: (day: Int, note: String?)] {
        var out: [String: (day: Int, note: String?)] = [:]
        for (d, keys) in TripShareText.keyed(days).enumerated() {
            for (i, key) in keys.enumerated() {
                switch days[d].items[i] {
                case .spot(_, let note), .location(_, let note): out[key] = (d, note)
                }
            }
        }
        return out
    }
}
