import Foundation
import Combine

/// 「AI に頼む」の手順（札 #652・案 A）。画面は持たない（答えの画面は `AskThreadView`）。
///
/// 1問の流れ（Artifact「AI に頼む」8版、2026-11-20 owner 承認）:
/// 1. **先に断る**（`AskGuard.declinesBeforeAsking`）。AI を呼ばず、回数も使わない
/// 2. 同じ日の同じ頼みは、端末の控え（`AskHistoryStore`）の答えを出す。回数を使わない
/// 3. 質問を読んで観光スポットを探し、材料を作る（`AskBrief`・続きの質問は前の条件に重ねる。画面の流れの外で動く）
/// 4. **サーバーで1回取る**（`AskService.reserve`）。端末の AI は答えを出す直前に取る（答えなかった回は数えない・2026-11-20 判断）。
///    サーバーの AI は呼ぶ前に取る。ログインしていない、圏外、取れない（429）ときは AI の答えを出さない
/// 5. 端末の AI が使える iPhone → 端末の AI（道具で台帳などを引く・`AskDevice`）。
///    使えない iPhone → `serverAllowed`（Pro で止めに達していない）ならサーバーの AI、それ以外は言葉の表
/// 6. 答えは見張り（`AskGuard.screened`）を通してから出す
///
/// どの道で失敗しても、言葉の表と台帳で答えを出す（行き止まりにしない）。
@MainActor
final class AskEngine: ObservableObject {

    /// 外の口（試験は差し替える）
    struct Backend {
        var signedIn: () -> Bool
        var offline: () -> Bool
        /// この iPhone で端末の AI が使えるか（`OnDeviceAI.isAvailable`）
        var deviceAI: () -> Bool
        /// 引いてよいものの棚を作る（`needsLocation` なら現在地も取る）
        var library: (_ needsLocation: Bool) async -> AskLibrary
        var reserve: (AskService.Kind, AskService.Via) async throws -> AskUsage
        var serverAsk: (String, [AskService.Turn], AskBrief) async throws -> AskService.ServerAnswer
        /// 端末の AI で答える（前のやりとりは `AskContext.turns` の形）。失敗、時間切れ、使えないときは nil
        var deviceAsk: (String, [AskService.Turn], AskLibrary) async -> AskDevice.Result?
        /// 札に出す観光スポットに、案内の文（詳細）を重ねる
        var details: ([OfficialSpot]) async -> [OfficialSpot]
        /// 探すのに要る行だけ、案内の文（詳細）を重ねる（`OfficialSpotService.withDetails(_:for:within:)`）。時間を過ぎたら届いた分だけ
        var enrich: AskBrief.Enrich = { all, _ in all }
        var userId: () -> String?
        /// サーバーの AI に送ってよいか（同意のシート・`AIServerConsent.request`。2026-11-22 判断・審査 5.1.2(i)）。
        /// 画面は `AIServerConsent.shared.request` を渡す。試験の既定は同意済み（送る口 `AskService.ask` も別に見張る）
        var serverConsent: () async -> Bool = { true }
        /// サーバーへ送りそうか（`AskServerNotice.shows` の見立て）。無料と分かっている人には、回数を取る前に聞かない
        /// （サーバーが Pro だけと答えて送らないのに、同意を聞くことになる）
        var serverLikely: () -> Bool = { true }
        /// いま同意済みか（聞かずに読む・`AIServerConsent.acceptedNow`）。会話の中で「やめる」のあと設定でオンにした人に送るため
        var consentAccepted: () -> Bool = { false }
    }

    @Published private(set) var thread: [AskExchange] = []
    /// 答えを用意している問い（読み込み中の骨格を出す）
    @Published private(set) var pending: String?
    /// 用意している答えの種類（字から分かるとき。押した瞬間から形の骨格を出す・2026-11-21 判断 札 #675）。分からなければ nil
    @Published private(set) var pendingKind: AskAnswerKind?
    /// いま届いた答え（少しずつ出す: 頭の文が先、札と一手はあと）。控えから出した答えは入れない
    @Published private(set) var freshId: String?
    @Published private(set) var usage: AskUsage?
    /// 札に出す観光スポット（`spotId` → 行。詳細を重ねたもの）
    @Published private(set) var spotsById: [String: OfficialSpot] = [:]
    /// みんなの写真（`Photo.id` → 写真）
    @Published private(set) var photosById: [String: Photo] = [:]

    private let history: AskHistoryStore
    /// いまの会話の控えの鍵（`AskHistoryStore.Conversation.id`）。最初の答えを出したときに作る（札 #678）
    private(set) var conversationId: String?
    /// 控えから戻した会話の札の中身（観光スポットと写真）を、索引を読んでから重ねる必要があるか（`refill`）
    private(set) var needsRefill = false
    /// 閉じたときに欄に残っていた字か、答えを待っている途中で取り消した頼み（開き直したら欄に戻す・札 #678）
    var carriedDraft: String?
    /// 利用者が打った頼みで、いま答えを用意しているもの（取り消したら欄に戻す。言い替え・控えから出す回は入れない）
    private var askingQuestion: String?
    /// 頼み始めたときの人と、そのときの控えを消した回の数（札 #678 の確かめ役の指摘）。答えが届いたとき、人が替わっていたり
    /// 待っている間にログアウト・退会で控えを消していたら、端末の控えに書かない（前の人の会話を別の鍵や消したあとに残さない）
    private var askOwner: String?
    private var ownerGeneration = 0
    /// 答えを出したあとに案内の文（詳細）を重ねる観光スポット（`fill` が積み、`loadPendingDetails` が読む）
    private var pendingDetails: [OfficialSpot] = []
    /// この会話でサーバーの AI への送信を「やめる」と答えた（2026-11-22 判断）。会話の間は聞き直さず、言葉の表で答える。
    /// 新しい会話（`clearThread`）と、人が替わったとき（`claimOwner`）に忘れる。同意は設定からもできる
    private(set) var consentDeclined = false

    /// いまの段（UI テストのときだけ見える要素 `search.ask.stage` に出す・2026-11-20 run 1612 の帯の試験の調べ）。
    /// 段の名前と、頼んでからの経過（ms）を並べる
    @Published private(set) var stageLog: [String] = []
    /// 札に出す観光スポットの案内の文（詳細）を読んでいる最中か（札の並びは、読み終えてから1枚目の位置をそろえる・回 1641 の調べ）
    @Published private(set) var detailsLoading = false
    private var stageStarted = Date()

    func mark(_ stage: String) {
        if stage == "start" { stageStarted = Date(); stageLog = [] }
        let ms = Int(Date().timeIntervalSince(stageStarted) * 1000)
        stageLog.append("\(stage)@\(ms)")
        if stageLog.count > 24 { stageLog.removeFirst(stageLog.count - 24) }
    }

    init(history: AskHistoryStore = AskHistoryStore()) {
        self.history = history
    }

    var isActive: Bool { !thread.isEmpty || pending != nil }

    /// 会話を閉じる。**残りの回数と札の中身も手放す**（人が替わったときに前の人の物を残さない）
    func reset() {
        clearThread()
        usage = nil
        pendingDetails = []
        spotsById = [:]
        photosById = [:]
        carriedDraft = nil
    }

    /// 会話を画面から外す（残りの回数は持ったまま）
    private func clearThread() {
        thread = []
        pending = nil
        pendingKind = nil
        freshId = nil
        conversationId = nil
        needsRefill = false
        askingQuestion = nil
        askOwner = nil
        consentDeclined = false
    }

    // MARK: - 会話を残す（札 #678・2026-11-21 判断）

    /// この人の頼みとして控えに書いてよいかを覚える（頼み始めたとき）
    private func claimOwner(_ userId: String?) {
        // 人が替わったら、前の人の「やめる」を持ち越さない（札 #826。次の人には送る前に聞く）
        if userId != askOwner { consentDeclined = false }
        askOwner = userId
        ownerGeneration = AskHistoryStore.generation(userId)
    }

    /// 端末の控えに書いてよいか: ログインしていて、頼み始めたときと同じ人で、その間に控えを消していない
    private func mayPersist(_ userId: String?) -> Bool {
        guard let userId, !userId.isEmpty, userId == askOwner else { return false }
        return AskHistoryStore.generation(userId) == ownerGeneration
    }

    /// AI に渡す直前のやりとり: **今日のものだけ**（数日前の会話の続きを AI に渡さない。画面には残す）
    var contextThread: [AskExchange] {
        let today = AskHistoryStore.day(Date())
        return thread.filter { $0.askedAt.map { AskHistoryStore.day($0) == today } ?? false }
    }

    /// AI に渡す往復（断った往復を外し、答えに挙げた所の名前を足す・`AskContext`）
    func contextTurns(library: AskLibrary) -> [AskService.Turn] {
        let ledger = Dictionary(library.spots.map { ($0.spotId, $0.name) }, uniquingKeysWith: { a, _ in a })
        return AskContext.turns(contextThread) { spotsById[$0]?.name ?? ledger[$0] }
    }

    /// 画面を開いた: 端末の控えとそろえる。**AI は呼ばない、回数も使わない。**
    /// - 持っている会話が控えから消えていたら（「前の会話」の一覧で消した、ログアウト・退会）、画面からも外す
    /// - 何も出していなければ、控えの今の会話を戻す（アプリを落として開き直したとき）
    /// - ログインしていない間は控えに何も無い（画面の中だけで持つ）
    func resume(userId: String?) {
        guard userId?.isEmpty == false else { return }
        let list = history.conversations(userId: userId)
        if let id = conversationId, pending == nil, !list.items.contains(where: { $0.id == id }) {
            clearThread()
        }
        guard !isActive, let current = list.current else { return }
        restore(current, userId: userId)
    }

    /// 控えの会話を出す（札の中身は `refill` で重ねる）
    func restore(_ conversation: AskHistoryStore.Conversation, userId: String?) {
        clearThread()
        thread = conversation.thread
        conversationId = conversation.id
        needsRefill = true
        claimOwner(userId)
    }

    /// 戻した会話の札の中身（観光スポットと写真）を、索引と公開の写真から重ねる（通信は `backend.library` の控えだけ）
    func refill(backend: Backend) async {
        guard needsRefill else { return }
        let library = await backend.library(false)
        DetailPullProbe.stamp("refillLibrary")
        guard !Task.isCancelled else { return }
        remember(library: library, thread: thread)
        DetailPullProbe.stamp("refillRemember")
        needsRefill = false
    }

    /// 前の会話を開いて、続きから話せるようにする（Pro・`AskConversationRule`）
    func open(_ conversation: AskHistoryStore.Conversation, backend: Backend) async {
        restore(conversation, userId: backend.userId())
        history.setCurrentConversation(conversation.id, userId: backend.userId())
        await refill(backend: backend)
    }

    /// 「新しく頼む」: 何も頼んでいない画面に戻す。`keep` が false（無料）なら今の会話を控えから消す
    func startNew(keep: Bool, userId: String?) {
        if let id = conversationId {
            if keep { history.setCurrentConversation(nil, userId: userId) } else { history.removeConversation(id, userId: userId) }
        } else {
            history.setCurrentConversation(nil, userId: userId)
        }
        clearThread()
    }

    /// 答えを待っている途中で閉じた: 待つのをやめる。利用者が打った頼みなら返す（開き直したら欄に戻す）。
    /// 2026-11-21 判断: 閉じたら取り消す（今までどおり）。端末の AI は答えを出す直前に数えるので、取り消した回は数えない
    func interrupt() -> String? {
        guard let question = pending else { return nil }
        let typed = question == askingQuestion ? question : nil
        pending = nil
        pendingKind = nil
        askingQuestion = nil
        return typed
    }

    /// 欄に戻す字を受け取る（受け取ったら消す）
    func takeCarriedDraft() -> String? {
        defer { carriedDraft = nil }
        return carriedDraft
    }

    private func keepConversation(userId: String?) {
        guard !thread.isEmpty, mayPersist(userId) else { return }
        let id = conversationId ?? UUID().uuidString
        conversationId = id
        history.saveConversation(id: id, thread: thread, userId: userId)
    }

    /// 新しく頼む前に、**すぐに**答えの形（読み込み中）にする。前の会話は閉じる。返すのは頼んだ文（空なら nil）。
    /// 画面は欄の字をこの文にそろえてから `start` を呼ぶ（字が替わったら答えを閉じる決まりと食い違わない）
    @discardableResult
    func prepare(_ raw: String) -> String? {
        let question = AskQuery.clipped(raw)
        guard !question.isEmpty else { return nil }
        thread = []
        conversationId = nil
        needsRefill = false
        pending = question
        askingQuestion = question
        pendingKind = AskAnswerKind.byWords(question)
        return question
    }

    /// 新しく頼む（前の会話は閉じる）。同じ日の同じ頼みは控えから出す（回数を使わない）
    func start(_ raw: String, backend: Backend) async {
        guard let question = prepare(raw) else { return }
        claimOwner(backend.userId())
        if let cached = history.today(question, userId: backend.userId()) {
            // 控えの札の中身（観光スポットと写真）を読み直して出す
            let library = await backend.library(false)
            guard !Task.isCancelled else { return }
            // 2026-11-22 判断（札 #684）: 今日同じ頼みで始めた会話が残っていれば（Pro が「新しく頼む」のあと同じ頼みをした）、
            // 新しい会話を作らずにそれを開く。前は毎回新しい id の会話を作り、「前の会話」に同じ会話が2つ並んだ
            let existing = Self.todaysConversation(startingWith: question,
                                                   in: history.conversations(userId: backend.userId()).items)
            let shown = existing?.thread ?? cached.map { var e = $0; e.askedAt = Date(); return e }
            remember(library: library, thread: shown)
            freshId = nil
            thread = shown
            if let existing { conversationId = existing.id }
            pending = nil
            askingQuestion = nil
            keepConversation(userId: backend.userId())
            return
        }
        await ask(question, backend: backend)
    }

    /// 答えの下の欄で続けて聞く（続きも1回と数える）
    func followUp(_ raw: String, backend: Backend) async {
        let question = AskQuery.clipped(raw)
        guard !question.isEmpty, !thread.isEmpty, pending == nil else { return }
        // 2026-11-21 判断（札 #678 の確かめ役の指摘）: 戻した会話から続けて聞くときも、同じ日の同じ頼みは控えの答えを出す
        // （回数を使わない。閉じて開き直すと会話の続きになるので、新しく頼む道を通らなくなった）
        if let cached = history.today(question, userId: backend.userId())?.first,
           RecentSearchesStore.normalized(cached.question) == RecentSearchesStore.normalized(question) {
            pending = question
            claimOwner(backend.userId())
            let library = await backend.library(false)
            guard !Task.isCancelled else { return }
            append(AskExchange(question: question, answer: cached.answer), library: library, backend: backend)
            freshId = nil
            return
        }
        await ask(question, backend: backend)
    }

    /// 空の答えの言い替え（条件を1つ外す）。**アプリが選び直すだけで AI は呼ばない・回数を使わない**
    func relax(_ exchange: AskExchange, backend: Backend) async {
        guard let phrase = exchange.answer.relaxedQuery, pending == nil else { return }
        pending = phrase
        pendingKind = .cards
        claimOwner(backend.userId())
        let library = await searched(phrase, alone: true, backend: backend)
        let answer = await tableAnswer(phrase, library: library, backend: backend, note: nil, state: .answered)
        guard !Task.isCancelled else { return }
        append(AskExchange(question: phrase, answer: answer), library: library, backend: backend)
        await loadPendingDetails(backend: backend)
    }

    // MARK: - 旅行プランの流れ（札 #675 の答えの形・版3「流れ（今の旅行プランの AI の答えをこの形に）」）

    /// 旅行プランを作る頼みを、答えの流れとして待つ（流れの骨格を出す）。作るのは旅行プランの AI（`TripAIJobs`）で、
    /// **回数は旅行プランの AI の枠**（`TripAIRunner` が取る。ここでは数えない）。返すのは頼んだ文（待てないときは nil）
    @discardableResult
    func beginPlan(_ raw: String, userId: String? = nil) -> String? {
        let question = AskQuery.clipped(raw)
        guard !question.isEmpty, pending == nil else { return nil }
        claimOwner(userId)
        pending = question
        pendingKind = .plan
        mark("start")
        return question
    }

    /// 旅行プランの AI ができた（保存まで終わった）。頭の文、日ごとの観光スポット、保存したプランを答えにする。
    /// 理由の文は見張り（`AskGuard.screened`）を通し、台帳に無い場所らしい名前があれば決まり文に替える
    /// 見張りは裏の流れで当てる（メインの流れで規則を当てない・2026-12-02 判断）。待つ間に取り消したら何もしない
    func finishPlan(_ question: String, result: TripAIResult, planId: String?, onDevice: Bool, userId: String?) async {
        guard pending == question else { return }
        let refusal = AskAnswer.refused(care: false)
        if result.refused {
            appendPlain(AskExchange(question: question, answer: refusal), userId: userId)
            return
        }
        let screened = await AskGuard.screenedOffMain(result.reason)
        guard pending == question else { return }
        if screened.refused {
            appendPlain(AskExchange(question: question, answer: refusal), userId: userId)
            return
        }
        let usedAI = result.mode == .ai
        let days = result.days.filter { !$0.isEmpty }
        let spots = days.flatMap { $0 }
        for s in spots where spotsById[s.spotId] == nil { spotsById[s.spotId] = s }
        var answer = AskAnswer(engine: usedAI ? (onDevice ? .device : .server) : .table)
        answer.kind = .plan
        let lead = AskPlanFlowText.lead(reason: screened.text, usedAI: usedAI, days: days.count)
        answer.text = AskLeadCheck.hasUnknownPlace(lead, shown: spots, ledger: spots)
            ? AskPlanFlowText.lead(reason: "", usedAI: false, days: days.count) : lead
        answer.spotIds = spots.map(\.spotId)
        answer.plan = AskPlanAnswer(title: result.title, planId: planId, days: days.map { $0.map(\.spotId) })
        answer.note = AskPlanFlowText.modeNote(result.mode)
        appendPlain(AskExchange(question: question, answer: answer), userId: userId)
    }

    /// 旅行プランを作れなかった（圏外、候補が無い、保存できない）。やり直しは答えの「もう一度」から
    func failPlan(_ question: String, line: String, userId: String?) {
        guard pending == question else { return }
        var answer = AskAnswer(engine: .table, state: .failed, text: line)
        answer.kind = .plan
        appendPlain(AskExchange(question: question, answer: answer), userId: userId)
    }

    /// 旅行プランを待つのをやめる（画面を閉じた・人が替わった。作る仕事は旅行プランの AI が続け、できたら帯で知らせる）
    func cancelPlan() {
        guard pendingKind == .plan else { return }
        pending = nil
        pendingKind = nil
    }

    private func appendPlain(_ exchange: AskExchange, userId: String?) {
        push(exchange)
        pending = nil
        pendingKind = nil
        persist(userId: userId)
    }

    /// 会話に1往復足す（頼んだ時刻を付ける。残すのは新しい `AskHistoryStore.turnLimit` 往復まで）
    private func push(_ exchange: AskExchange) {
        var e = exchange
        if e.askedAt == nil { e.askedAt = Date() }
        thread.append(e)
        if thread.count > AskHistoryStore.turnLimit { thread.removeFirst(thread.count - AskHistoryStore.turnLimit) }
        freshId = e.id
    }

    /// 端末の控えに書く（同じ日の同じ頼みの控えと、会話）。ログインしていない、人が替わった、控えを消した間の答えは書かない
    private func persist(userId: String?) {
        guard mayPersist(userId) else { return }
        let kept = Self.keepable(Self.todaysHead(thread))
        if !kept.isEmpty { history.remember(kept, userId: userId) }
        keepConversation(userId: userId)
    }

    private func ask(_ question: String, backend: Backend) async {
        pending = question
        askingQuestion = question
        claimOwner(backend.userId())
        pendingKind = AskAnswerKind.byWords(question)
        mark("start")
        let answer = await answer(question, backend: backend)
        // 欄を打ち替えて閉じた回（取り消し）は出さない
        guard !Task.isCancelled else { return }
        // 札の中身は `answer` の中で覚えた
        append(AskExchange(question: question, answer: answer), library: nil, backend: backend)
        mark(answer.limit != nil ? "band" : "answered")
        await loadPendingDetails(backend: backend)
    }

    /// 2026-11-20 判断（run 1612 の帯の試験）: **答えと「使い切った」帯は、観光スポットの案内の文（詳細・通信）を待たずに先に出す。**
    /// 案内の文はあとから札に差し込む（利用者を通信待ちで待たせない）。前は答えを作る中で詳細を待っていて、遅い回線や
    /// 遅い模擬機では答えも帯も出るまで 30 秒を超えた
    private func loadPendingDetails(backend: Backend) async {
        let needed = pendingDetails
        pendingDetails = []
        guard !needed.isEmpty else { return }
        mark("detailsLoading")
        detailsLoading = true
        defer { detailsLoading = false }
        let detailed = await backend.details(needed)
        guard !Task.isCancelled else { return }
        // 索引だけの行にだけ差し込む（写真つきの行を索引の行で上書きしない・2026-11-22 確かめ役の指摘）
        overlayDetails(detailed)
        mark("detailsDone")
    }

    /// 画面が読み足した観光スポットの詳細を札に重ねる（`AskThreadView` の `.task(id:)`・`SpotDetailNeeds.asked`）。
    /// まだ索引だけの行にだけ差し込む（`SpotDetailNeeds.overlay`）。控えから戻した会話・旅行プランの流れの札もこれで写真が出る
    func overlayDetails(_ merged: [OfficialSpot]) {
        var next = spotsById
        for row in SpotDetailNeeds.overlay(Array(spotsById.values), with: merged) { next[row.spotId] = row }
        guard next != spotsById else { return }
        spotsById = next
    }

    private func append(_ exchange: AskExchange, library: AskLibrary?, backend: Backend) {
        if let library { remember(library: library, thread: [exchange]) }
        push(exchange)
        pending = nil
        pendingKind = nil
        askingQuestion = nil
        persist(userId: backend.userId())
    }

    /// 控えに残す往復（2026-11-20 判断）: **AI で答えた回だけ**。圏外、ログインしていない、上限、AI が答えない回の
    /// 言葉の表の答えは残さない（同じ日に開き直したとき、AI で答え直せるように）。頭から続く分だけ。
    /// 2026-12-01 判断: 断った回も残さない（断りは回数を使わないので残す得が無く、断りの決まりを直したあとも同じ日は
    /// 断りの答えを出し続けていた）。案内の文を読み切れなかった回も残さない（もう一度聞いてもらうため・2026-12-23 判断）
    static func keepable(_ thread: [AskExchange]) -> [AskExchange] {
        Array(thread.prefix { $0.answer.usedAI && $0.answer.incomplete != true })
    }

    /// 会話の頭から、今日（日本時間）頼んだ往復が続く分だけ。
    /// 2026-11-22 判断（札 #684）: 前の日の会話を開いて今日続けて聞くと、その会話を丸ごと今日の答えとして控えに書き直し、
    /// 翌日からも同じ頼みに古い答え（見頃など）を回数を使わずに出していた。前の日の頼みで始まる会話は控えに書かない
    static func todaysHead(_ thread: [AskExchange], now: Date = Date()) -> [AskExchange] {
        let today = AskHistoryStore.day(now)
        return Array(thread.prefix { $0.askedAt.map { AskHistoryStore.day($0) == today } ?? false })
    }

    /// 今日、同じ頼みで始めた会話（控えから答えを出すとき、新しい会話を作らずにそれを開く・札 #684）
    static func todaysConversation(startingWith question: String, in items: [AskHistoryStore.Conversation],
                                   now: Date = Date()) -> AskHistoryStore.Conversation? {
        let key = RecentSearchesStore.normalized(question)
        let today = AskHistoryStore.day(now)
        return items.first { item in
            guard let first = item.thread.first, RecentSearchesStore.normalized(first.question) == key,
                  let at = first.askedAt else { return false }
            return AskHistoryStore.day(at) == today
        }
    }

    // MARK: - 1問に答える

    func answer(_ question: String, backend: Backend) async -> AskAnswer {
        // 1. 先に断る（AI を呼ばない・回数も使わない・何も引かない）。
        // 2026-12-02 判断: 判定は裏の流れで行う（メインの流れで規則を組んで当てると、画面が止まった・回 2051）
        let check = await AskGuard.checkOffMain(question)
        if check.declines { return .refused(care: check.care) }
        guard !Task.isCancelled else { return AskAnswer(engine: .table) }
        let library = await searched(question, backend: backend)
        guard !Task.isCancelled else { return AskAnswer(engine: .table) }
        guard let fix = library.brief.conditions.fix else {
            var out = await answer(question, library: library, backend: backend)
            out.searchedFor = library.brief.headLine(for: out)
            return out
        }
        // 打ち間違いを直したことで、断る質問になっていないか。元の文は上で見た
        let fixed = await AskGuard.checkOffMain(fix.question)
        if fixed.declines { return .refused(care: fixed.care) }
        guard !Task.isCancelled else { return AskAnswer(engine: .table) }
        var out = await answer(question, library: library, backend: backend)
        out.searchedFor = library.brief.headLine(for: out)
        return out
    }

    /// 探し終えたあと（`answer(_:backend:)` の続き）
    private func answer(_ question: String, library: AskLibrary, backend: Backend) async -> AskAnswer {
        // 4. 回数を取る
        guard backend.signedIn() else {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.signedOutLine, state: .answered)
        }
        guard !backend.offline() else {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.offlineLine, state: .offline)
        }
        // 案内の文を読み切れず、出せる札も無い回は、AI に聞かず回数も使わない（「もう一度聞いてください」のとおり聞き直すたびに
        // 回数が減っていた・2026-12-23 判断）
        if library.brief.wantsSpots, library.brief.incomplete, library.brief.picks.isEmpty {
            return await tableAnswer(question, library: library, backend: backend, note: nil, state: .answered)
        }
        let onDevice = backend.deviceAI()

        // 5a. 端末の AI（0円）。2026-11-20 判断: **答えを画面に出す直前に1回取る**（reserve via device）。
        // AI が答えなかった、時間切れ、欄を打ち替えて取り消した回は数えない（Artifact「数えない回」）。取れなければ答えを出さない
        if onDevice {
            mark("deviceAsking")
            let result = await backend.deviceAsk(question, contextTurns(library: library), library)
            if Task.isCancelled { return AskAnswer(engine: .table) }
            // 2026-12-01 判断: 頭の文が空の答え（理由の行だけ、空白だけ）も、答えなかった回と同じにする（数えない）
            guard let result, !Self.emptyLead(result.text) else {
                return await tableAnswer(question, library: library, backend: backend, note: AskText.silentLine,
                                         state: .answered, aiFailed: true)
            }
            if let fallback = await reserveOrFallback(.device, question: question, library: library, backend: backend) {
                return fallback
            }
            return await aiAnswer(question, text: result.text, general: result.general, picks: result.picks,
                                  photoIds: result.photoIds, sources: result.sources, engine: .device,
                                  aiKind: result.kind, library: library, backend: backend)
        }

        // 5b. サーバーの AI（費用がかかる）。先に1回取る（取った回は次の ask が使う・二重に数えない）
        // 2026-11-22 判断（審査 5.1.2(i)）: 送る前に同意を取る。送りそうな人（Pro、管理者、まだ分からない）には回数を取る前に聞く
        // （「やめる」で回数を無駄にしない）。無料と分かっている人には聞かず、回数を取ってサーバーが許したときだけ、送る直前に聞く
        if backend.serverLikely(), self.usage?.serverAllowed != false, !(await serverConsented(backend)) {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.consentDeclinedLine, state: .answered)
        }
        if let fallback = await reserveOrFallback(.server, question: question, library: library, backend: backend) {
            return fallback
        }
        guard let usage = self.usage else {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.silentLine, state: .answered)
        }
        guard usage.serverAllowed else {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.noDeviceAILine, state: .answered)
        }
        // 2026-11-22 判断（確かめ役の指摘）: ここで「やめる」と答えると、上で取った1回は戻らない（回数を戻す口がサーバーに無い。
        // 作らない）。ここで聞くのは、無料と見立てたのにサーバーが送ってよいと答えた稀な回だけ（ふつうは回数を取る前に聞く）
        guard await serverConsented(backend) else {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.consentDeclinedLine, state: .answered)
        }
        // AI が見る所と札をそろえる
        var sent = library
        sent.brief = AskService.trimmed(library.brief, text: question)
        let brief = sent.brief
        let picks = brief.picks
        do {
            mark("serverAsking")
            let reply = try await backend.serverAsk(question, contextTurns(library: library), brief)
            if Task.isCancelled { return AskAnswer(engine: .table) }
            if let quota = reply.quota { self.usage = quota }
            // サーバーが断った（呼ぶ前の断り・AI の断り・答えの前の見張り）。アプリの断りの1行にそろえ、札も出さない
            if reply.refused { return .refused(care: AskGuard.needsCare(question)) }
            // 2026-12-01 判断: サーバーの AI が答えられなかった（`unreadable`、古い版は「いまは答えられませんでした」の文）。
            // AI の答えとして控えに残さず、端末の AI が答えなかった回と同じ失敗の帯と「もう一度」にする
            if reply.isFailure {
                return await tableAnswer(question, library: library, backend: backend, note: AskText.silentLine,
                                         state: .answered, aiFailed: true)
            }
            let sources: [AskAnswer.Source] = picks.isEmpty ? [] : [.init(kind: .spots, label: AskText.spotsSource)]
            // 2026-11-21 判断: サーバーが種類と頭の文を返したら使う（今のサーバーは返さない。返す形はサーバーの担当に頼む）
            let text = reply.lead.map { $0.isEmpty ? reply.answer : $0 + "\n" + reply.answer } ?? reply.answer
            return await aiAnswer(question, text: text, general: reply.general, picks: picks, photoIds: [],
                                  sources: sources, engine: .server, aiKind: reply.kind, library: sent, backend: backend)
        } catch AskService.Failure.limit(let reason, let quota) {
            if let quota, !Task.isCancelled { self.usage = quota }
            var a = await tableAnswer(question, library: library, backend: backend, note: nil, state: .answered)
            a.limit = reason
            return a
        } catch AskService.Failure.proOnly {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.noDeviceAILine, state: .answered)
        } catch {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.silentLine,
                                     state: .answered, aiFailed: true)
        }
    }

    /// AI の答えの頭の文が空か（理由の行「- 名前: 理由」だけ、空白だけ）
    static func emptyLead(_ text: String) -> Bool {
        AskAnswerShape.shape(text, spots: []).lead.isEmpty
    }

    /// サーバーの AI に送ってよいか。この会話で「やめる」と答えていたら聞かずに false（同意済みなら聞かずに true）
    private func serverConsented(_ backend: Backend) async -> Bool {
        // 同意済みを先に見る（2026-11-22 確かめ役の指摘: 「やめる」のあと設定でオンにしても、この会話では送らなかった）
        if backend.consentAccepted() {
            consentDeclined = false
            return true
        }
        if consentDeclined { return false }
        let ok = await backend.serverConsent()
        if !ok { consentDeclined = true }
        return ok
    }

    /// 回数を1回取る。取れたら nil（`usage` を更新）。取れなければ、言葉の表の答え（上限なら帯）
    private func reserveOrFallback(_ via: AskService.Via, question: String, library: AskLibrary,
                                   backend: Backend) async -> AskAnswer? {
        mark("reserving")
        do {
            let reserved = try await backend.reserve(.ask, via)
            // 2026-11-21 判断（バグ調べ）: 待っている間に取り消された（ログアウトして `reset` した・画面を閉じた）回は、
            // 前の人の残りの回数を置き直さない（上の1行に前の人の回数が残っていた）。答えも出さない
            guard !Task.isCancelled else { return AskAnswer(engine: .table) }
            usage = reserved
            return nil
        } catch AskService.Failure.limit(let reason, let quota) {
            if let quota, !Task.isCancelled { usage = quota }
            var a = await tableAnswer(question, library: library, backend: backend, note: nil, state: .answered)
            a.limit = reason
            return a
        } catch AskService.Failure.signedOut {
            return await tableAnswer(question, library: library, backend: backend, note: AskText.signedOutLine, state: .answered)
        } catch AskService.Failure.proOnly {
            // 端末の AI が無い iPhone の無料の人（サーバーの 403 `proOnly`）。回数は使っていない
            return await tableAnswer(question, library: library, backend: backend, note: AskText.noDeviceAILine, state: .answered)
        } catch {
            let offline = backend.offline()
            return await tableAnswer(question, library: library, backend: backend,
                                     note: offline ? AskText.offlineLine : AskText.silentLine, state: offline ? .offline : .answered)
        }
    }

    /// AI の答えを部品にする。**文は見張りを通す**（漏れの形が混じれば断りの1行に替え、札も出さない）
    private func aiAnswer(_ question: String, text: String, general: Bool, picks: [AskLibrary.Pick], photoIds: [String],
                          sources: [AskAnswer.Source], engine: AskAnswer.Engine, aiKind: String? = nil,
                          library: AskLibrary, backend: Backend) async -> AskAnswer {
        // 見張りも裏の流れで（2026-12-02 判断）
        let screened = await AskGuard.screenedOffMain(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if screened.refused { return .refused(care: false) }
        let brief = library.brief
        // 「もっと詳しく教えて」は文だけの答え。前に出した所の行を材料に渡すが、札はもう一度出さない
        let explains = brief.conditions.explains
        let declared = explains ? .text : AskAnswerKind.parse(aiKind)
        // AI が台帳を引かなかったときも、観光スポットを探す頼みなら、アプリが選んだ札を出す。
        // 2026-12-01 判断: AI が文だけの答え（text、steps）と言ったら、札を足さない（「所要時間は？」に関係ない札が並んでいた）
        // 2026-11-23 判断: 端末の AI が道具を何度か呼んで多く引いても、札は頼んだ数まで（見出しの数と札の数をそろえる）
        let addsCards = brief.wantsSpots && declared != .text && declared != .steps
        let shown = explains ? [] : !picks.isEmpty ? Array(picks.prefix(AskSearch.limit(brief.conditions))) : (addsCards ? brief.picks : [])
        var answer = AskAnswer(engine: engine)
        // 種類は AI が返したもの → 字から分かるもの → 札の有無。AI が札と言ったのに札が無ければ「形が読めなかった」（頭の文だけ）
        let kind = AskFormCheck.kind(ai: declared, words: AskAnswerKind.byWords(question), spotCount: shown.count)
        answer.kind = kind
        if AskFormCheck.unreadable(ai: declared, spotCount: shown.count) { answer.unreadable = true }
        // 2026-11-20 判断（札 #663）: 「- 名前: 説明」の行は札の理由に振り分け、札に無い名前の行は出さない。
        // 2026-12-01 判断: 札の無い文だけの答え（text、steps）は、箇条も文として残す。
        // 2026-12-15 判断（札 #938）: 文は字数で切らず、全部出す（`AskAnswerShape`）
        let textOnly = shown.isEmpty && (kind == .text || kind == .steps)
        let shaped = AskAnswerShape.shape(screened.text, spots: shown.map(\.spot), textOnly: textOnly)
        // 2026-12-01 判断: 台帳に無い場所らしい名前で替えるのは、札のある答えの頭の文と札の理由だけ
        // （文だけの答えは替えない・`AskLeadCheck`）
        answer.text = AskLeadCheck.cardLead(shaped.lead, shown: shown.map(\.spot), ledger: library.spots, season: brief.season?.label)
        let reasons = AskLeadCheck.knownReasons(shaped.reasons, shown: shown.map(\.spot), ledger: library.spots)
        answer.reasons = reasons.isEmpty ? nil : reasons
        answer.general = general && shown.isEmpty && photoIds.isEmpty
        answer.sources = sources
        await fill(&answer, picks: shown, question: question,
                   extraPhotoIds: photoIds, library: library, backend: backend)
        return answer
    }

    /// AI を使わない答え（言葉の表と台帳。使い方の質問は使い方の頁の3行）。
    /// `aiFailed`: AI に聞いたが答えられなかった回。札も使い方の頁も出せなければ、「いまは AI が答えられませんでした」と
    /// その場の「もう一度」（失敗の帯）にする（2026-12-01 判断。前は「AI でないと答えられません」と出していた）
    func tableAnswer(_ question: String, library: AskLibrary, backend: Backend, note: String?,
                     state: AskAnswer.State, aiFailed: Bool = false) async -> AskAnswer {
        let brief = library.brief
        var answer = AskAnswer(engine: .table, state: state)
        answer.note = note
        answer.kind = brief.wantsSpots ? .cards : .text
        if !brief.wantsSpots {
            let pages = AskHelpPages.matching(question)
            if let explanation = brief.explanation {
                answer.text = explanation
                answer.sources = [.init(kind: .spots, label: AskText.spotsSource)]
            } else if let page = pages.first {
                answer.text = page.lines.joined(separator: "\n")
                answer.sources = pages.map { .init(kind: .help, label: L("使い方のページ「\($0.title)」", "Help: \($0.title)")) }
            } else if aiFailed {
                answer.state = .failed
                answer.text = AskText.aiFailedLine
                answer.note = nil
            } else {
                answer.text = AskText.unansweredLine
            }
            answer.note = answer.note ?? brief.userNote
            return answer
        }
        let picks = brief.picks
        if picks.isEmpty, brief.incomplete || brief.allShown {
            // 「合う観光スポットがありません」の形（言い替えつき）にしない。読み込めてから聞き直せばよいか、前の答えで全部出した
            answer.kind = .text
            answer.chips = chips(library: library)
            answer.text = brief.emptyReason
            return answer
        }
        if picks.isEmpty {
            if state != .offline { answer.state = .empty }
            answer.relaxedQuery = brief.conditions.relaxedPhrase
            answer.chips = chips(library: library)
            answer.text = brief.emptyReason
            return answer
        }
        await fill(&answer, picks: picks, question: question,
                   extraPhotoIds: [], library: library, backend: backend)
        // AI を使わなかった理由に、情報に無いことと外した条件を足す（AI の文が無いので、ここでしか伝わらない）
        if let note, let more = brief.userNote, answer.note == note { answer.note = note + "\n" + more }
        return answer
    }

    /// 札（観光スポット、地図のピン、みんなの写真、旅行プランにする）と、読み取りの札と見出しを入れる
    private func fill(_ answer: inout AskAnswer, picks: [AskLibrary.Pick], question: String, extraPhotoIds: [String],
                      library: AskLibrary, backend: Backend) async {
        let brief = library.brief
        answer.chips = chips(library: library)
        if brief.incomplete { answer.incomplete = true }
        // 答えのもと（時期と光の数字・2026-12-15 判断）。1つの所について「いつ」「何時」と聞いたときだけ
        answer.facts = AskFacts.sheet(question: question, picks: picks.map(\.spot), library: library)
        // 先に入る1行があっても、読み切れなかったことは隠さない
        func first(_ line: String) -> String { brief.incomplete ? line + "\n" + brief.incompleteLine : line }
        if brief.noLocation { answer.note = answer.note ?? first(AskText.noLocationLine) }
        // 週ごとの見頃は台帳に無い。答えのもとにみんなの写真の月の数があれば、そちらが答えになるので添え書きは出さない
        let hasSeasonFact = answer.facts?.rows.contains { $0.kind == .season } ?? false
        if brief.season != nil, Self.asksWeekly(question), !hasSeasonFact { answer.note = answer.note ?? first(AskText.weeklyLine) }
        // 外した条件と、情報に無いことは、AI の文が触れなくても必ず見せる
        answer.note = answer.note ?? brief.userNote
        guard !picks.isEmpty else {
            answer.photoIds = extraPhotoIds
            rememberPhotos(library: library, ids: extraPhotoIds)
            return
        }
        // 札は索引の行で先に出し、案内の文（詳細）は答えを出したあとに重ねる（`loadPendingDetails`・2026-11-20 判断）
        for p in picks where spotsById[p.spot.spotId] == nil { spotsById[p.spot.spotId] = p.spot }
        pendingDetails += picks.map(\.spot)
        answer.spotIds = picks.map(\.spot.spotId)
        for p in picks { if let km = p.distanceKm, brief.conditions.near { answer.distances[p.spot.spotId] = km } }
        answer.heading = brief.filter.spotsHeading(count: picks.count)
        let photos = library.pickPhotos(near: picks, keyword: brief.photoWord)
        let ids = extraPhotoIds + photos.map(\.id).filter { !extraPhotoIds.contains($0) }
        answer.photoIds = Array(ids.prefix(AskLibrary.maxPhotos))
        rememberPhotos(library: library, ids: answer.photoIds)
        answer.offersPlan = true
    }

    /// 読み取りの札（「現在地から 30km」「香川」「夕方」）
    private func chips(library: AskLibrary) -> [String] {
        let c = library.brief.conditions
        var out: [String] = []
        if c.near, library.here != nil { out.append(AskText.nearChip(km: Int(c.radiusKm ?? Double(AskLibrary.nearKm)))) }
        if c.named == .around, let name = c.spotName { out.append(L("\(name)の近く", "Near \(name)")) }
        if let place = c.place { out.append(place.label) }
        return out + library.brief.chipLabels
    }

    /// 棚を用意し、質問を読んで観光スポットを探しておく（`AskBrief`・画面の流れの外で）。AI に渡す材料も札もここから出す。
    /// `alone`: 前の質問を引き継がない（言い替えの文は条件を全部書いてある）
    private func searched(_ question: String, alone: Bool = false, backend: Backend) async -> AskLibrary {
        let past = alone ? [] : contextThread.filter { $0.answer.engine != .refused }
            .map { AskConditions.Past(question: $0.question, spotIds: $0.answer.spotIds) }
        // 「この中で朝に向く所は？」は、前の答えの札の中から選ぶ（2026-12-01 判断）
        let shown = !alone && AskQuery.narrowsToShown(question) ? thread.last?.answer.spotIds ?? [] : []
        var library = await backend.library(await AskBrief.needsLocation(question, past: past))
        mark("searching")
        library.brief = await AskBrief.make(question, past: past, narrowed: shown.isEmpty ? nil : shown,
                                            spots: library.spots, here: library.here, enrich: backend.enrich)
        library.brief.offline = backend.offline()
        mark("searched")
        return library
    }

    /// 「今週末」「来週」「見頃」（台帳に週ごとの見頃は無い）
    static func asksWeekly(_ text: String) -> Bool {
        ["今週", "週末", "来週", "見頃", "今が", "this weekend", "next week"].contains { text.contains($0) }
    }

    private func remember(library: AskLibrary, thread: [AskExchange]) {
        let spots = Dictionary(library.spots.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a })
        for e in thread {
            // 古い形の旅行プランの答え（`spotIds` が空で日ごとの場所だけ）も、開き直したときに場所を出す（2026-11-22 確かめ役の指摘）
            let ids = e.answer.spotIds + (e.answer.plan?.days.flatMap { $0 } ?? [])
            for id in ids where spotsById[id] == nil { spotsById[id] = spots[id] }
            rememberPhotos(library: library, ids: e.answer.photoIds)
        }
    }

    private func rememberPhotos(library: AskLibrary, ids: [String]) {
        guard !ids.isEmpty else { return }
        let set = Set(ids)
        for p in library.photos where set.contains(p.id) { photosById[p.id] = p }
    }

}
