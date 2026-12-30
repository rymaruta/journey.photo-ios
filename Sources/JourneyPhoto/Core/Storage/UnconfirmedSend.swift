import Foundation

/// 送れたか分からない書き込み（返事だけが届かなかったかもしれない回）の決まり。
///
/// サーバーは送り直しを見分けないので、同じ中身を送り直す前に、もう届いていないかを確かめる
/// （コメント `UnconfirmedComment`、旅行プランを作る `TripCreateOnce`、旅の会話 `UnconfirmedTripChat`、お金のメモ `TripMoneyAdder`）
enum UnconfirmedSend {
    /// 端末とサーバーの時計のずれの見込み
    private static let clockSlack: TimeInterval = 5 * 60

    /// サーバーの時刻 `t` の1件が、`sentAt` に送り始めた回の物でありえるか。時刻が読めなければ、ありえるとみなす
    static func mayBe(_ t: String?, sentAt: Date) -> Bool {
        t.flatMap(ServerDate.parse).map { $0 > sentAt.addingTimeInterval(-clockSlack) } ?? true
    }
}

// MARK: - 旅行プランを作る

/// 旅行プランを作る。返事が届かなかった回のあとに同じ中身でもう一度押したら、先に一覧を読み、
/// 前の回で作れていればそのプランを返す（同じプランを2つ作らない・2026-12-30）
@MainActor
final class TripCreateOnce {

    private struct Waiting {
        let title: String
        let days: [TripDay]
        let start: String?
        let end: String?
        /// 最初に送る前からあったプラン
        let known: Set<String>
        let sentAt: Date

        func isSame(title: String, days: [TripDay], start: String?, end: String?) -> Bool {
            self.title == title && self.days == days && self.start == start && self.end == end
        }

        func arrived(in plans: [TripPlan]) -> TripPlan? {
            plans.first {
                !known.contains($0.planId) && isSame(title: $0.title, days: $0.days, start: $0.startDate, end: $0.endDate)
                    && UnconfirmedSend.mayBe($0.createdAt, sentAt: sentAt)
            }
        }
    }

    private var waiting: [Waiting] = []

    /// 人が替わった
    func forget() { waiting = [] }

    /// - `known`: 送る前からあったプラン。nil なら送る前に一覧を読む
    /// - Returns: 書いたあとの一覧と、作れたプラン（一覧から選べなければ nil）
    func create(title: String, days: [TripDay]?, startDate: String?, endDate: String?, known: Set<String>? = nil,
                trips: TripPlanService, now: Date = Date()) async throws -> (list: TripPlanList, made: TripAISaved?) {
        func isThis(_ w: Waiting) -> Bool { w.isSame(title: title, days: days ?? [], start: startDate, end: endDate) }
        let resent = waiting.first(where: isThis)
        var before = known ?? []
        if resent != nil || known == nil {
            let plans = try await trips.list()
            if let resent, let made = resent.arrived(in: plans) {
                waiting.removeAll(where: isThis)
                let picked = TripAICreated.pick(in: plans, before: resent.known, title: title)
                return (TripPlanList(plans: plans),
                        TripAISaved(planId: made.planId, certain: picked == TripAISaved(planId: made.planId, certain: true)))
            }
            before.formUnion(plans.map(\.planId))
        }
        do {
            let list = try await trips.create(title: title, days: days, startDate: startDate, endDate: endDate)
            waiting.removeAll(where: isThis)
            return (list, TripAICreated.pick(in: list.plans, before: before, title: title))
        } catch {
            if resent == nil, TripPlanUnsentCenter.sendsAgain(after: error) {
                waiting.append(Waiting(title: title, days: days ?? [], start: startDate, end: endDate, known: before, sentAt: now))
            }
            throw error
        }
    }
}

// MARK: - 旅の会話

/// 送れたか分からない、旅の会話の1通。打ちかけの文と同じ所（`TypingDrafts`）に、プランと文ごとに持つ
/// （日程のタブへ替えると会話の画面は作り直されるので、画面には持たない）
struct UnconfirmedTripChat: Equatable {
    struct Key: Hashable {
        let planId: String
        let text: String
    }

    let key: Key
    /// 送る前に、もう会話にあった通（同じ文を前にも送っていた回と取り違えない）
    let known: Set<String>
    let sentAt: Date

    func arrived(in messages: [TripChatMessage]) -> TripChatMessage? {
        messages.first {
            $0.mine && $0.text == key.text && !known.contains($0.id) && UnconfirmedSend.mayBe($0.t, sentAt: sentAt)
        }
    }

    /// 送る。前に同じ文の返事が届かなかった回は、先に会話を読み、届いていればその1通を返す。
    /// 読めなかった回は送らず、覚えも残す（2通届くよりも、もう一度押してもらう）
    @MainActor
    static func send(_ text: String, planId: String, known: Set<String>, service: TripShareService,
                     store: Locked<TypingDrafts> = TypingDrafts.session, now: Date = Date()) async throws -> TripChatMessage {
        let key = Key(planId: planId, text: text)
        let resent = store.value.unconfirmedTripChats[key]
        if let resent, let arrived = resent.arrived(in: try await service.chat(planId: planId).messages) {
            store.withLock { $0.unconfirmedTripChats[key] = nil }
            return arrived
        }
        do {
            let sent = try await service.send(planId: planId, text: text)
            store.withLock { $0.unconfirmedTripChats[key] = nil }
            return sent
        } catch {
            if resent == nil, TripPlanUnsentCenter.sendsAgain(after: error) {
                store.withLock { $0.unconfirmedTripChats[key] = UnconfirmedTripChat(key: key, known: known, sentAt: now) }
            }
            throw error
        }
    }
}

/// 旅の会話に出ている通。**同じ id は1つにする**（グループの会話の `DMThreadLog` と同じ決まり）
struct TripChatLog: Equatable {
    private(set) var messages: [TripChatMessage] = []

    /// 送れた1通を足す。送っている間の読み直しでもう入っていれば足さない
    mutating func add(_ message: TripChatMessage) {
        guard !messages.contains(where: { $0.id == message.id }) else { return }
        messages.append(message)
    }

    /// 読み直した。`known` は読み始めたときの id。読み始めたあとに足した通は、答えに無くても残す
    mutating func replace(with all: [TripChatMessage], keepingAddedSince known: Set<String>) {
        let added = messages.filter { !known.contains($0.id) }
        messages = all
        for message in added { add(message) }
    }
}

// MARK: - お金のメモ

/// お金のメモを足す。返事が届かなかった回のあとに同じ中身でもう一度押したら、先に読み直し、
/// 前の回で足せていればその一覧を返す（同じ支払いが2件になると、合計と精算の額が狂う・2026-12-30）
@MainActor
final class TripMoneyAdder {

    struct Waiting: Equatable {
        let title: String
        let amount: Int
        let paidBy: String
        let sentAt: Date

        /// 届いていた行。`known` はいま画面に出ている行（見えている行は、押した人が知っているので数えない）
        func arrived(in book: TripMoney.Book, known: Set<String>, me: String?) -> TripMoney.Expense? {
            book.items.first {
                !known.contains($0.id) && $0.title == title && $0.amount == amount && $0.paidBy == paidBy
                    && $0.createdBy == me && UnconfirmedSend.mayBe($0.createdAt, sentAt: sentAt)
            }
        }
    }

    private var waiting: [Waiting] = []

    func add(planId: String, title: String, amount: Int, paidBy: String, me: String?, known: Set<String>,
             service: TripShareService, now: Date = Date()) async throws -> TripMoney.Book {
        func isThis(_ w: Waiting) -> Bool { w.title == title && w.amount == amount && w.paidBy == paidBy }
        let resent = waiting.first(where: isThis)
        if let resent {
            let book = try await service.expenses(planId: planId)
            if resent.arrived(in: book, known: known, me: me) != nil {
                waiting.removeAll(where: isThis)
                return book
            }
        }
        do {
            let book = try await service.addExpense(planId: planId, title: title, amount: amount,
                                                    paidBy: paidBy == me ? nil : paidBy)
            waiting.removeAll(where: isThis)
            return book
        } catch {
            if resent == nil, TripPlanUnsentCenter.sendsAgain(after: error) {
                waiting.append(Waiting(title: title, amount: amount, paidBy: paidBy, sentAt: now))
            }
            throw error
        }
    }
}
