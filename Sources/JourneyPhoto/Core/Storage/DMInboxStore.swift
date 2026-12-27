import Foundation
import Combine

/// メッセージの受信箱の控え（札 #505・2026-11-10）。**ホームの吹き出しの点と、受信箱・リクエストの画面が同じ1つを見る**。
///
/// - 点は「受信箱に未読の会話がある」ときだけ（リクエストでは出さない・板の決まり）。数え方は `hasUnread`（1対1、グループ、旅行プランの会話）
/// - **最後に読めた一覧を残す**（圏外の帯の下に出す・板「圏外: 最後に読めた会話を残し、上に帯」）
/// - 人が替わったら捨てる（前の人の会話を次の人に見せない）。読み込みは世代で古い答えを捨てる（`RootView.refreshUnread` と同じ）
@MainActor
final class DMInboxStore: ObservableObject {

    enum Phase: Equatable {
        /// まだ1回も読めていない（読み込み中）
        case loading
        /// 読めた
        case loaded
        /// 1回も読めないまま失敗した（`message` は画面の文）
        case failed(String)
    }

    /// 旅行プランとグループの一覧が、**今の人で**読めているか（1対1は `phase`）。
    /// 一度読めたら、あとの読み直しが失敗しても `ready` のまま（最後に読めた一覧を出している）
    enum SideLoad: Equatable {
        case pending, ready, failed
    }

    /// 受信箱に出すもの（`inboxStage`）
    enum InboxStage: Equatable {
        /// 骨組み（1対1か、ほかの2つのどちらかがまだ）
        case loading
        case failed
        /// `partial` は、旅行プランかグループを1回も読めていない（一部が抜けている）
        case list(partial: Bool)
    }

    /// 1対1が読めてから、ほかの2つを待つ長さの上限。遅い1つのために、読めた会話を隠し続けない
    nonisolated static let sideWaitSeconds: Double = 3

    /// 2026-12-27 判断: 3種類がそろうまで骨組みを出す。前は1対1が読めた時点で一覧を出し、旅行プランとグループの行が
    /// あとから割り込んで並びが動いた。待つのは `sideWaitSeconds` まで（`waited`）。
    /// 出せる行がまだ1つも無い（`isEmpty`）なら、隠している会話も無いので、待ち切っても読み終えるまで骨組みを続ける
    /// （「まだメッセージはありません」と言ってから、グループの行に入れ替わらない）
    nonisolated static func inboxStage(phase: Phase, trips: SideLoad, groups: SideLoad, waited: Bool,
                                       isEmpty: @autoclosure () -> Bool) -> InboxStage {
        switch phase {
        case .loading: return .loading
        case .failed: return .failed
        case .loaded:
            if trips == .pending || groups == .pending, !waited || isEmpty() { return .loading }
            return .list(partial: trips == .failed || groups == .failed)
        }
    }

    /// 読めなかった答えを、次の状態にする。取り消しは失敗に数えない（画面を離れただけ）
    nonisolated static func sideLoad(after error: Error, now: SideLoad) -> SideLoad {
        if now == .ready || error is CancellationError || Task.isCancelled { return now }
        // 口が無いサーバー（404・403）は「そもそも無い」。読めなかったとは言わない
        // （グループの口の 4xx は `DMService.Refused` に包まれて来る）
        var status = (error as? DMService.Refused)?.status
        if case .server(let code, _)? = error as? APIError { status = code }
        if status == 404 || status == 403 { return .ready }
        return .failed
    }

    /// 一覧に、会話の行のほかに出すもの（`listNote`）
    enum ListNote: Equatable {
        case none
        /// 旅行プランかグループを読めなかった帯
        case partialBand
        /// 「まだメッセージはありません」
        case empty
    }

    /// 2026-12-27 判断: 空の案内は、3種類とも読めて0件のときだけ。一部を読めていなければ、圏外で帯を隠す間も出さない
    /// （画面の上の圏外の帯だけにする・`showsFailure` は `DMOfflineStrip.showsFailure`）
    nonisolated static func listNote(partial: Bool, isEmpty: Bool, showsFailure: Bool) -> ListNote {
        if partial { return showsFailure ? .partialBand : .none }
        return isEmpty ? .empty : .none
    }

    @Published private(set) var inbox: DMInbox = .empty
    @Published private(set) var tripsLoad: SideLoad = .pending
    @Published private(set) var groupsLoad: SideLoad = .pending
    /// グループの一覧（2026-11-20 札 #582）。**`groupsAvailable` が偽の間は使わない**
    @Published private(set) var groups: GroupInbox = .empty
    /// グループの口がこのサーバーに在るか。**今の人で一覧が1回でも読めたときだけ真**（本番にまだ口が無い間・
    /// 古いサーバーの 404・403・圏外では入口を出さず、今の1対1のまま・2026-11-20 判断）
    @Published private(set) var groupsAvailable = false
    /// 旅行プランの会話（入っている共有プラン・2026-11-12）。読めなければ前の一覧のまま（1対1の一覧は止めない）。
    /// 2026-12-25: 受信箱の画面からここへ移した。前は受信箱を開くまで読まず、未読がホームの吹き出しの点に出なかった
    @Published private(set) var trips: [TripInboxItem] = []
    /// 相互フォローの控え（2026-11-20 owner 判断・1対1の「人を足す」を出すか）。読んでから 5 分は読み直さない
    @Published private(set) var mutual: MutualFollow = .unknownAll
    private var mutualAt: Date?
    @Published private(set) var phase: Phase = .loading
    /// 読み直している最中（「もう一度」を止める）
    @Published private(set) var isRefreshing = false

    /// いまの控えが誰のものか
    private(set) var owner: String?
    private var generation = 0
    private var groupGeneration = 0
    private var tripGeneration = 0
    /// まだ一覧を読めていない間に手元で置いた変化（既読・削除・承認）。**読めた答えの上に重ねる**
    private var pendingChanges: [(DMInbox) -> DMInbox] = []
    /// グループの一覧の読み直しの途中に手元で変えた分（読めた答えに重ねる・札 #694）
    private var pendingGroupChanges: [(GroupInbox) -> GroupInbox] = []
    /// グループの一覧を読み直している途中か
    private var groupsRefreshing = false

    init() {}

    /// 吹き出しの点を出すか（1対1の未読の会話か、未読のグループか、旅行プランの会話の未読）
    func hasUnread(hiding blocked: Set<String>) -> Bool {
        inbox.unreadConversations(hiding: blocked) > 0 || (groupsAvailable && groups.unreadGroups() > 0)
            || trips.contains { $0.unread > 0 }
    }

    /// 受信箱に出せる行が1つも無いか（会話・旅行プラン・グループ・リクエスト）
    func hasNoRows(hiding blocked: Set<String>) -> Bool {
        trips.isEmpty && !(groupsAvailable && !groups.groups.isEmpty)
            && inbox.conversations.allSatisfy { blocked.contains($0.peerId) } && requestTotal(hiding: blocked) == 0
    }

    /// 3種類（1対1・旅行プラン・グループ）を同時に読み直す。順に待つと、そろうまでの時間が3本分になる
    func refreshAll(dm: DMService, trips: TripShareService, groups: GroupService, owner: String?) async {
        use(owner: owner)
        async let direct: Void = refresh(service: dm, owner: owner)
        async let planned: Void = refreshTrips(service: trips, owner: owner)
        async let grouped: Void = refreshGroups(service: groups, owner: owner)
        _ = await (direct, planned, grouped)
    }

    /// 旅行プランの会話の一覧を読み直す。読めなければ前の一覧のまま。**アイコンの数字には足さない**（サーバーの数え方と同じ）
    func refreshTrips(service: TripShareService, owner: String?) async {
        use(owner: owner)
        guard owner != nil else { return }
        tripGeneration += 1
        let mine = tripGeneration
        do {
            let fetched = try await service.inbox()
            guard mine == tripGeneration, owner == self.owner else { return }
            // 仲間が1人だけ（自分だけ）のプランは会話の相手がいないので並べない
            let next = fetched.filter { $0.members.count > 1 }
            if next != trips { trips = next }
            settle(\.tripsLoad, .ready)
        } catch {
            guard mine == tripGeneration, owner == self.owner else { return }
            settle(\.tripsLoad, Self.sideLoad(after: error, now: tripsLoad))
        }
    }

    /// 変わったときだけ書く（同じ値でも知らせると、ホームまで描き直す）
    private func settle(_ key: ReferenceWritableKeyPath<DMInboxStore, SideLoad>, _ next: SideLoad) {
        if self[keyPath: key] != next { self[keyPath: key] = next }
    }

    /// 旅行プランの会話を読んだ（サーバーは読んだ人の側を既読にする）。旅行プランの頁から直に読んだ回も、点をすぐ消す。
    /// 読む前に始まっていた一覧の読み直しの答えは使わない（点が戻る）
    func markTripRead(_ planId: String) {
        guard let index = trips.firstIndex(where: { $0.planId == planId && $0.unread > 0 }) else { return }
        tripGeneration += 1
        trips[index].unread = 0
    }

    /// リクエストの棚の数（1対1のリクエストと、グループの招待）
    func requestTotal(hiding blocked: Set<String>) -> Int {
        inbox.requestTotal(hiding: blocked) + (groupsAvailable ? groups.invites.filter { !blocked.contains($0.invitedBy.id) }.count : 0)
    }

    /// グループの一覧を読み直す。**読めたらグループの入口を出す**。読めなければ前の一覧と入口をそのまま（圏外で消さない）
    func refreshGroups(service: GroupService, owner: String?) async {
        use(owner: owner)
        guard owner != nil else { return }
        // 2026-11-22 判断（札 #694）: 始めるときに世代を進める（1対1の `refresh` と同じ）。前は進めず、2本重なると
        // あとから返った古い答え（作った直後のグループが無い）が新しい答えを上書きした
        groupGeneration += 1
        let mine = groupGeneration
        groupsRefreshing = true
        do {
            let fetched = try await service.inbox()
            guard mine == groupGeneration, owner == self.owner else { return }
            // 読み直しの途中に置いた変化（読んだ・抜けた・招待を断った）を、読めた答えに重ねる
            groups = pendingGroupChanges.reduce(fetched) { $1($0) }
            pendingGroupChanges = []
            groupsRefreshing = false
            groupsAvailable = true
            settle(\.groupsLoad, .ready)
        } catch {
            // 口が無い（404・403）・圏外・混み合い: 入口は出さないまま（一度読めていれば残す）
            guard mine == groupGeneration, owner == self.owner else { return }
            pendingGroupChanges = []
            groupsRefreshing = false
            settle(\.groupsLoad, Self.sideLoad(after: error, now: groupsLoad))
        }
    }

    /// 相互フォローを読む（自分のフォロー中の全員の ID とフォロワーの一覧・2本）。新しい控えがあれば読まない
    func refreshMutual(social: SocialService, owner: String?, maxAge: TimeInterval = 300, now: Date = Date()) async {
        use(owner: owner)
        guard let owner else { return }
        if let at = mutualAt, now.timeIntervalSince(at) < maxAge { return }
        async let ids = try? social.myFollowingIds()
        async let followers = try? social.followers(userId: owner)
        let (all, list) = await (ids, followers)
        guard owner == self.owner, let all, let list else { return }
        setMutual(MutualFollow(following: Set(all), followerList: list.users, followerTotal: list.total), owner: owner, now: now)
    }

    func setMutual(_ value: MutualFollow, owner: String?, now: Date = Date()) {
        guard owner == self.owner else { return }
        mutual = value
        mutualAt = now
    }

    /// 手元で変えたグループの一覧（読んだ・抜けた・参加した）
    ///
    /// 2026-11-21 判断（グループの DM のバグ調べ）: **何も変わらなかったときは、進んでいる読み込みを捨てない。**
    /// 開いている会話は 15 秒ごとの読み直しのたびに「読んだ」を置く（`GroupConversationView.load`）。既に読んだグループ、
    /// まだ一覧に無いグループ（作った直後・通知から開いた直後）でも世代を進めていたので、その間に走っていた一覧の読み直し
    /// （作った直後の `refreshGroups` など）が捨てられ、作ったグループが受信箱に出なかった
    ///
    /// 2026-11-22 判断（札 #694 の確かめ役）: 読み直しの途中なら、変化を覚えておき読めた答えに重ねる（1対1の `apply` と同じ）。
    /// 前は世代を進めて答えを捨て、新しいグループの行が次の読み直しまで出なかった
    func applyGroups(_ change: @escaping (GroupInbox) -> GroupInbox) {
        let next = change(groups)
        guard next != groups else { return }
        groups = next
        if groupsRefreshing { pendingGroupChanges.append(change) }
    }

    /// 人が替わった。前の人の控えを捨てる
    func use(owner: String?) {
        guard owner != self.owner else { return }
        self.owner = owner
        generation += 1
        inbox = .empty
        phase = .loading
        isRefreshing = false
        pendingChanges = []
        groups = .empty
        groupsAvailable = false
        groupGeneration += 1
        pendingGroupChanges = []
        groupsRefreshing = false
        trips = []
        tripGeneration += 1
        tripsLoad = .pending
        groupsLoad = .pending
        mutual = .unknownAll
        mutualAt = nil
    }

    /// 読み直す。**失敗しても読めていた一覧は残す**（圏外で戻っただけで点・行が消えない）
    func refresh(service: DMService, owner: String?) async {
        use(owner: owner)
        guard owner != nil else { return }
        generation += 1
        let mine = generation
        isRefreshing = true
        do {
            let fetched = try await service.inbox()
            guard mine == generation, owner == self.owner else { return }
            // 読み込み中に置いた変化（通知から先に開いた会話の既読など）を、読めた答えに重ねる
            inbox = pendingChanges.reduce(fetched) { $1($0) }
            pendingChanges = []
            phase = .loaded
            isRefreshing = false
        } catch {
            guard mine == generation, owner == self.owner else { return }
            isRefreshing = false
            // 読めている一覧には変化をもう映してあるので、重ねる控えは捨てる（読めていなければ次の答えに重ねる）
            if phase == .loaded { pendingChanges = [] }
            if phase != .loaded {
                phase = .failed((error as? LocalizedError)?.errorDescription ?? Labels.Common.loadFailed)
            }
        }
    }

    /// 手元で変えた姿を置く（既読・削除・承認の直後。サーバーの答えを待たずに点・行を合わせる）。
    ///
    /// - **読み込みの途中なら、変化を覚えておき、読めた答えに重ねる**（変える前の一覧で上書きしない・答えも捨てない）
    /// - 2026-11-10 レビュー指摘3（run 939）: 最初の読み込みの途中に既読を置くと、読めた一覧を捨てて空の一覧を「読めた」にしていた
    /// - 2026-11-22 判断（札 #694）: 読めたあとの読み直しの途中も同じにした。前は世代を進めて答えを捨てていた。1対1の会話は開くたび・
    ///   新しい1通が届くたびに既読を置く（何も変わらなくても）ので、通知から開いた会話の行やほかの新しい行が、受信箱を閉じるまで出なかった
    func apply(_ change: @escaping (DMInbox) -> DMInbox) {
        inbox = change(inbox)
        guard phase == .loaded, !isRefreshing else {
            pendingChanges.append(change)
            return
        }
    }

    /// 会話を自分の側から消す（会話の「…」・受信箱の行を払う・長押し）。**サーバーが消せたときだけ行を外す**。
    /// 既読は送らない（消すだけ・2026-11-30 判断）。消せなければ投げ直す（呼ぶ側が一言を出す）
    func remove(_ conversationId: String, service: DMService) async throws {
        try await service.remove(conversationId)
        apply { $0.removing(conversationId) }
        // 消した会話の送れなかった通は、次に同じ人と話し始めたときに出さない
        DMOutbox.shared.removeAll(on: .dm(conversationId))
    }

    /// 試験・見本のため（画面を持たない試験で、控えを置いた状態から始める）
    func setForTesting(_ inbox: DMInbox, owner: String?, groups: GroupInbox? = nil) {
        self.owner = owner
        self.inbox = inbox
        phase = .loaded
        tripsLoad = .ready
        groupsLoad = .ready
        if let groups {
            self.groups = groups
            groupsAvailable = true
        }
    }
}
