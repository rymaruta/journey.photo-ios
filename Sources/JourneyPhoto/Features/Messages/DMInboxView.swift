import SwiftUI

/// 行き先（受信箱から積む画面）
enum DMRoute: Hashable {
    case conversation(String)
    case requests
    /// 会話を始める（「新しいメッセージ」で選んだ人・2026-11-10）。まだ会話が無くても開く
    case start(DMPeerSeed)
    /// 旅行プランの会話（2026-11-12・札 #553）。プランの詳細を「会話」で開く
    case trip(String)
    /// グループの会話（2026-11-20・札 #582）
    case group(GroupOpen)

    /// 知らせの会話 id から行き先を決める
    init(opening id: String) {
        // 旅行プランの会話の知らせ（`trip_<planId>`）はプランの会話へ
        if let planId = TripShareText.planId(fromConversation: id) {
            self = .trip(planId)
        } else if let groupId = GroupText.groupId(fromConversation: id) {
            // グループの会話の知らせ（`group_<groupId>`・2026-11-20 札 #582）
            self = .group(GroupOpen(groupId: groupId))
        } else {
            self = .conversation(id)
        }
    }

    /// この行き先の会話 id（知らせの id と同じ形・リクエストの一覧は nil）
    func conversationId(me: String?) -> String? {
        switch self {
        case .conversation(let id): return id
        case .requests: return nil
        case .start(let peer): return DMStart.conversationId(me: me, peer: peer.id)
        case .trip(let planId): return TripShareText.conversationId(planId: planId)
        case .group(let open): return GroupText.conversationId(groupId: open.groupId)
        }
    }
}

/// 受信箱と会話から積む1枚（`PageBox`）
struct DMRoutePage: BoxedPage {
    let route: DMRoute

    /// 開いた画面に渡す、積んだ画面の今の値
    struct Input: Equatable {
        /// 自分の uid
        let me: String?
        /// グループを抜けた・消した: 会話の画面を閉じる
        let onLeft: Uncompared<() -> Void>
    }

    func page(_ input: Input) -> some View {
        switch route {
        case .conversation(let id):
            DMConversationView(conversationId: id)
        case .requests:
            DMRequestsView()
        case .start(let peer):
            if let id = DMStart.conversationId(me: input.me, peer: peer.id) {
                DMConversationView(conversationId: id, startingWith: peer)
            }
        case .trip(let planId):
            TripPlanOpenView(planId: planId, startTab: .chat)
        case .group(let open):
            groupView(open, input)
        }
    }

    @MainActor
    func groupView(_ open: GroupOpen, _ input: Input) -> GroupConversationView {
        GroupConversationView(groupId: open.groupId, seed: open.seed, notice: open.notice, onLeft: input.onLeft.value)
    }
}

/// グループの会話を開く印（作った直後は、入れられなかった人の知らせを1回出す）
struct GroupOpen: Hashable {
    let groupId: String
    var notice: String?
    /// 読む前の見出し（作ったときの答えの名前・顔・人数）。
    /// 2026-11-21 判断（バグ調べ）: 作った直後の会話は、読み終えるまで見出しが「グループ」だった。作ったときの答えを渡して最初から名前を出す
    var seed: GroupInfo? = nil

    /// 作った・足したあとに開く会話（知らせと見出しを持たせる）
    static func created(_ ready: GroupReady) -> GroupOpen {
        GroupOpen(groupId: ready.groupId, notice: ready.notice, seed: ready.info)
    }
}

/// メッセージの受信箱（画面案「受信箱」・札 #505・2026-11-10）。ホームの見出しの吹き出しから、シートで開く。
///
/// - 先頭に「リクエスト」の行（件数の真鍮のバッジ。0 件の日は行ごと出さない）
/// - 未読は「点＋太字＋明るい本文」。既読の表示は出さない
/// - 状態: 読み込み中（顔の行の骨格）・空（新しいメッセージ）・失敗（もう一度）・圏外（最後の一覧の上に帯）
/// - 見出しの右に鉛筆（「新しいメッセージ」・2026-11-10 owner「普通にDMできる機能がいい」）。フォロー中の人から選ぶ
///
/// **2026-11-11 作り直し（札 #541・案C）**: 顔は 52 で、未見のストーリーがある人は真鍮の輪（押すとストーリー・
/// `DMStoryFace`）。時刻は名前の横・未読の点は行の右の真ん中・行の間の線をやめて 72 の余白で区切る（リクエストの下だけ線）。
/// 一覧の下の説明文はやめた（右上の鉛筆で分かる・説明は空の受信箱だけ・「見れば分かる」）。
/// 空の受信箱には「フォロー中」の顔の列（押すとその人との会話・最初の1通が 4 → 3 押し）
///
/// **2026-11-30 判断（会話を行から消す）**: 1対1の行を左へ払うと「削除」、長押しで「会話を削除」（会話の「…」と同じ文）。
/// 消すと戻せないので確かめを1回（`deleteConfirmation`）。既読は送らない（`DMInboxStore.remove`）。払うために一覧を `List` にした
/// （`swipeActions` は `List` の中だけで効く）。行の形・余白は前の `LazyVStack` と同じ（線なし・左右 gutter）
struct DMInboxView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var store: DMInboxStore
    /// 会話を消せなかった一言（受信箱はシートなので、知らせはこの画面に重ねて出す）
    @ToastSender private var toasts

    /// 通知から開く会話（`RootView` が置く。受け取ったら空にする）
    @Binding var openConversation: String?

    /// 積んでいる画面の箱
    @State private var opened: PageBox<DMRoutePage>?
    /// 「新しいメッセージ」のシート。選んだ人は閉じてから積む（シートが閉じる途中で積むと、積んだ画面が出ないことがある）
    @State private var showNewMessage = false
    @State private var picked: DMPeerSeed?
    /// 「新しいメッセージ」で作ったグループ（シートが閉じてから積む）
    @State private var pickedGroup: GroupReady?
    /// 「新しいメッセージ」の空の「写真を見に行く」を押した（シートが閉じてからホームへ移る）
    @State private var browsesHome = false
    /// 空の受信箱の顔の列（フォロー中の人・読めなければ列を出さない）
    @State private var faces: [FollowUser] = []
    /// 消す確かめを出している会話（払う・長押しの「削除」）。確かめを閉じても、消し終えるまで持つ
    @State private var deleting: DMThread?
    @State private var showDeleteConfirm = false
    /// 消している途中の会話（行を薄くして押せなくする・二度押しで2回送らない）
    @State private var removing: Set<String> = []
    /// 1対1が読めてから、旅行プランとグループを待ち切った（`DMInboxStore.sideWaitSeconds`）
    @State private var waitedForSides = false
    /// 一部が読めなかった帯の「もう一度」で読み直している
    @State private var retryingSides = false

    var body: some View {
        // UI テストのときだけ: body の評価を数える（`PerfTimeline`・札 #594 の下調べ。無効なら何もしない）
        let _ = PerfTimeline.shared.count("body.dmInbox")
        page
        .viewTypeBoundary()
        .sheet(isPresented: $showNewMessage, onDismiss: {
            if browsesHome {
                browsesHome = false
                TabRouter.shared.openHome()
                return
            }
            if let ready = pickedGroup {
                pickedGroup = nil
                open(.group(GroupOpen.created(ready)))
                Task { await store.refreshGroups(service: environment.groups, owner: auth.userId) }
                return
            }
            guard let peer = picked else { return }
            picked = nil
            open(.start(peer))
        }) {
            NavigationStack {
                // 2026-11-20 判断（札 #582）: グループの口があれば何人でも選べる（1人なら今の1対1・2人以上ならグループ）
                DMNewMessageView(mode: GroupPick.startMode(groupsAvailable: store.groupsAvailable), onPick: { peer in
                    picked = peer
                    showNewMessage = false
                }, onGroup: { ready in
                    pickedGroup = ready
                    showNewMessage = false
                }, onBrowse: {
                    browsesHome = true
                    showNewMessage = false
                })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                }
            }
        }
        .deleteConfirmation(.conversation, isPresented: $showDeleteConfirm) {
            if let thread = deleting { Task { await remove(thread) } }
        }
        .task(id: auth.userId) { await reload() }
        // つながったら読み直す（画面案「圏外: つながったら自動で更新する」）
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline { Task { await reload() } }
        }
        .onChange(of: auth.userId) { _, _ in opened = nil; waitedForSides = false }
        .task(id: waitsForSides) {
            guard waitsForSides else { return }
            try? await Task.sleep(for: .seconds(DMInboxStore.sideWaitSeconds))
            if !Task.isCancelled { waitedForSides = true }
        }
        .onAppear { takeOpenRequest() }
        .onChange(of: openConversation) { _, _ in takeOpenRequest() }
    }

    /// ログインの前後の中身と、題、先の画面、右上の鉛筆
    private var page: some View {
        Group {
            if auth.isResolving {
                ScrollView { JPLoadingState(kind: .people).padding(.horizontal, JPSpace.gutter) }
            } else if auth.userId == nil {
                SignInView(reason: L("メッセージを見るにはログインしてください", "Sign in to see your messages"),
                           signUpReason: SignUpBenefit.message.signUpReason)
            } else {
                content.viewTypeBoundary()
            }
        }
        .webScreen()
        .navigationTitle(DMText.title)
        .navigationBarTitleDisplayMode(.inline)
        // 会話を開いたまま別の会話の知らせを押したとき、前の会話の画面の状態（読んだ通、打ちかけの文、名前）は
        // 引き継がない（箱が別になる・`PageHost`）
        .boxedDestination(item: $opened, input: pageInput)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if auth.userId != nil { newMessageButton }
            }
        }
    }

    /// 積んでいる行き先（戻ったら nil）
    private var route: DMRoute? { opened?.target.route }

    private var pageInput: DMRoutePage.Input {
        DMRoutePage.Input(me: auth.userId, onLeft: Uncompared { opened = nil })
    }

    /// 行を押した。同じ行き先を続けて押しても積み直さない
    private func open(_ route: DMRoute) {
        opened = .opening(DMRoutePage(route: route), over: opened, with: pageInput)
    }

    /// 通知から開く会話を積む（1回だけ）。
    ///
    /// 2026-12-25: その会話から人の頁や写真へ進んでいる間に同じ会話の知らせを押すと、同じ行き先を入れ直すだけで
    /// 何も起きなかった。新しい箱にして、会話の画面から開き直す（打ちかけの文は `TypingDrafts` が欄に戻す）。
    /// その会話がもう目の前に出ていれば何もしない
    private func takeOpenRequest() {
        guard let id = openConversation else { return }
        openConversation = nil
        guard !DMOpenRules.isAlreadyShowing(id, routeConversation: route?.conversationId(me: auth.userId),
                                            showing: NotificationRouter.shared.openConversationId) else { return }
        opened = PageBox(target: DMRoutePage(route: DMRoute(opening: id)), input: pageInput)
    }

    private func reload() async {
        await store.refreshAll(dm: environment.dm, trips: environment.tripShare, groups: environment.groups, owner: auth.userId)
    }

    private var stage: DMInboxStore.InboxStage {
        DMInboxStore.inboxStage(phase: store.phase, trips: store.tripsLoad, groups: store.groupsLoad, waited: waitedForSides,
                                isEmpty: store.hasNoRows(hiding: hidden.blockedUserIds))
    }

    /// 1対1は読めて、ほかの2つを待っている
    private var waitsForSides: Bool { store.phase == .loaded && stage == .loading }

    /// 帯の「もう一度」
    private func retrySides() async {
        guard !retryingSides else { return }
        retryingSides = true
        defer { retryingSides = false }
        await reload()
    }

    /// 払う・長押しの「削除」→ 確かめ
    private func askDelete(_ thread: DMThread) {
        guard !removing.contains(thread.id) else { return }
        deleting = thread
        showDeleteConfirm = true
    }

    /// 会話を消す。消せたら行が消える（サーバーが消せたときだけ）。消せなければ一言と「もう一度」（確かめは済んでいるので
    /// もう一度は確かめずに消す）。行は残る
    private func remove(_ thread: DMThread) async {
        deleting = nil
        guard removing.insert(thread.id).inserted else { return }
        defer { removing.remove(thread.id) }
        do {
            try await store.remove(thread.id, service: environment.dm)
        } catch {
            toasts.show((error as? LocalizedError)?.errorDescription ?? DMText.deleteFailed, kind: .failure,
                        actionTitle: PostUploadOutcome.retryAction) {
                Task { await remove(thread) }
            }
        }
    }

    /// 空の受信箱の顔の列（フォロー中の名前つき一覧・`DMNewMessageView` と同じ口と同じふるい）。
    /// 受信箱に会話がある間は読まない。読めなければ列を出さない（空の状態の一手は残る）
    private func loadFaces() async {
        guard let me = auth.userId, threads.isEmpty, requestCount == 0, store.phase == .loaded else { return }
        guard let fetched = try? await environment.social.following(userId: me), !Task.isCancelled,
              auth.userId == me else { return }
        faces = Array(DMStart.candidates(fetched.users, me: me, blocked: hidden.blockedUserIds).prefix(12))
    }

    private var threads: [DMThread] {
        store.inbox.conversations.filter { !hidden.blockedUserIds.contains($0.peerId) }
    }

    /// リクエストの棚の数（1対1のリクエストと、グループの招待）
    private var requestCount: Int {
        store.requestTotal(hiding: hidden.blockedUserIds)
    }

    /// グループの招待の数（リクエストの行の2行目に「招待 1件」）
    private var inviteCount: Int {
        requestCount - store.inbox.requestTotal(hiding: hidden.blockedUserIds)
    }

    /// 旅行プランの会話（入っている共有プラン・2026-11-12）。読めなければ出さない（DM の一覧は止めない）
    private var trips: [TripInboxItem] { store.trips }

    /// 入っているグループ（口が無いサーバーでは空）
    private var groups: [GroupThread] {
        store.groupsAvailable ? store.groups.groups : []
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            if connectivity.isOffline {
                DMOfflineStrip(text: L("圏外です。つながると新しいメッセージが届きます",
                                       "You're offline. New messages will arrive when you reconnect."))
            }
            switch stage {
            case .loading:
                ScrollView { JPLoadingState(kind: .people).padding(.horizontal, JPSpace.gutter) }
            case .failed:
                ScrollView {
                    // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・つながったら読み直す・`DMOfflineStrip.showsFailure`）
                    if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                        ErrorBanner(title: Labels.Common.loadFailed, message: DMText.loadFailedMessage,
                                    isBusy: store.isRefreshing) {
                            Task { await reload() }
                        }
                        .padding(.top, JPSpace.emptyTop)
                    }
                }
            case .list(let partial):
                list(partial: partial).viewTypeBoundary()
            }
        }
    }

    /// 旅行プランかグループを読めなかった知らせ。読めた会話はそのまま出す
    private var partialBand: some View {
        JPStateBand(kind: .partial, title: L("一部の会話を読み込めませんでした", "Couldn't load some chats"),
                    message: L("旅行プランやグループの会話が、抜けていることがあります", "Trip plan or group chats may be missing"),
                    isBusy: retryingSides, actionIdentifier: "dm.partial.retry") {
            Task { await retrySides() }
        }
    }

    private func list(partial: Bool) -> some View {
        // 2026-12-14 軽量化・札 #899: ブロックした人の会話を除く、一覧を混ぜる、リクエストを数えるのは、
        // 描き直し1回につき1回だけ。前は空の判定、行の並び、読み直しの鍵で、それぞれ何度も作り直していた
        let threads = self.threads
        // 1対1・旅行プラン・グループを時刻の順に混ぜた一覧（2026-11-20 判断・案の画面 4。前は旅行プランを上にまとめていた）
        let items = MessagesInboxItem.merged(dms: threads, trips: trips, groups: groups)
        let requestCount = self.requestCount
        return rows(items, requestCount: requestCount, partial: partial)
        .viewTypeBoundary()
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, JPSpace.screenEnd, for: .scrollContent)
        .task(id: "\(auth.userId ?? "-")#\(store.phase == .loaded && threads.isEmpty && requestCount == 0)") {
            await loadFaces()
        }
        .refreshable { await reload() }
        .accessibilityIdentifier("dm.inbox")
    }

    /// 一覧の行（リクエスト → 空の案内か、会話・旅行プラン・グループ）
    private func rows(_ items: [MessagesInboxItem], requestCount: Int, partial: Bool) -> some View {
        // 圏外の間は、上の圏外の帯だけ（帯を2本重ねない）
        let note = DMInboxStore.listNote(partial: partial, isEmpty: items.isEmpty && requestCount == 0,
                                         showsFailure: DMOfflineStrip.showsFailure(offline: connectivity.isOffline))
        return List {
            if note == .partialBand {
                partialBand.viewTypeBoundary()
                    .padding(.vertical, JPSpace.xs)
                    .inboxRow()
            }
            if requestCount > 0 {
                requestEntry.inboxRow()
            }
            if note == .empty {
                // 2026-11-10 判断: 一手は「新しいメッセージ」（フォロー中の人から選ぶ）。ストーリーへの返信も残るが、
                // 始め方の主はこちら
                EmptyState(icon: "bubble.left.and.bubble.right", title: L("まだメッセージはありません", "No messages yet"),
                           message: DMText.startHint,
                           actionTitle: DMText.newMessageTitle,
                           actionIdentifier: "dm.empty.new") {
                    showNewMessage = true
                }
                .padding(.top, JPSpace.emptyTop)
                .inboxRow()
                if !faces.isEmpty {
                    VStack(alignment: .leading, spacing: JPSpace.xs) {
                        JPEyebrowLine(L("フォロー中", "Following"))
                            .padding(.horizontal, JPSpace.gutter)
                        DMPeopleFacesRow(people: faces) { user in
                            open(.start(DMStart.seed(user)))
                        }
                    }
                    .padding(.top, JPSpace.xl)
                    // 顔の列は端まで流す（左右の余白は列の中で取る）
                    .inboxRow(gutter: 0)
                }
            } else {
                ForEach(items) { item in
                    itemRow(item).inboxRow()
                }
            }
        }
    }

    /// 受信箱の1行（1対1・旅行プランの会話・グループ。どれも同じ高さ・未読は真鍮の点と太字）
    @ViewBuilder
    private func itemRow(_ item: MessagesInboxItem) -> some View {
        switch item {
        case .dm(let thread):
            let isRemoving = removing.contains(thread.id)
            HStack(spacing: JPSpace.s) {
                DMStoryFace(userId: thread.peerId, deleted: thread.isDeleted,
                            name: DMText.name(thread.name, deleted: thread.isDeleted),
                            faceName: thread.name, username: thread.username,
                            size: DMLook.rowAvatar) {
                    open(.conversation(thread.id))
                }
                Button {
                    open(.conversation(thread.id))
                } label: {
                    DMThreadRow(thread: thread)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dm.thread")
            }
            // 消している間は薄くして押せなくする（消せたら行ごと消える）
            .opacity(isRemoving ? 0.4 : 1)
            .disabled(isRemoving)
            // 左へ払うと「削除」。**払い切りでは消さない**（戻せないので、押してから確かめを1回・`AlbumsView` と同じ）。
            // 役割を `.destructive` にすると、確かめる前に行が流れて消える動きが出るので、色だけ危険の色にする
            .swipeActions(allowsFullSwipe: false) {
                Button { askDelete(thread) } label: {
                    Label(Labels.Common.delete, systemImage: "trash")
                }
                .tint(WebTheme.danger)
                .accessibilityIdentifier("dm.thread.swipeDelete")
            }
            // 長押しでも同じ（会話の「…」と同じ文）
            .contextMenu {
                Button(role: .destructive) { askDelete(thread) } label: {
                    Label(DMText.deleteConversation, systemImage: "trash")
                }
            }
        case .trip(let trip):
            Button { open(.trip(trip.planId)) } label: { TripInboxRow(item: trip, me: auth.userId) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dm.trip")
        case .group(let group):
            Button { open(.group(GroupOpen(groupId: group.id))) } label: { GroupThreadRow(thread: group) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dm.group")
        }
    }

    /// 見出しの右の鉛筆（「新しいメッセージ」）。印は上のバーの印と同じ大きさ・当たり 44（`appHeaderHitArea`）
    private var newMessageButton: some View {
        Button { showNewMessage = true } label: {
            Image(systemName: "square.and.pencil").webToolbarIcon().appHeaderHitArea()
        }
        .accessibilityLabel(DMText.newMessageTitle)
        .accessibilityIdentifier("dm.new.open")
    }

    /// 「リクエスト」の行（画面案: 人の印の丸 48・件数の真鍮のバッジ・矢印）
    private var requestEntry: some View {
        Button {
            open(.requests)
        } label: {
            HStack(spacing: JPSpace.s) {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 20))
                    .foregroundStyle(WebTheme.foreground)
                    .frame(width: DMLook.rowAvatar, height: DMLook.rowAvatar)
                    .background(WebTheme.surface3, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(DMText.requestsTitle)
                        .font(JPFont.body.weight(.semibold))
                        .foregroundStyle(WebTheme.text)
                    Text(inviteCount > 0 && inviteCount == requestCount
                         ? L("招待\(inviteCount)件", inviteCount == 1 ? "1 invite" : "\(inviteCount) invites")
                         : L("承認すると受信箱に移ります", "Accept to move them to your inbox"))
                        .jpSystemFont(14)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                CountBadge(count: requestCount, maximum: 99)
                Image(systemName: "chevron.right")
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: DMLook.requestEntryHeight)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            .viewTypeBoundary()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("リクエスト\(requestCount)件", "Requests, \(requestCount)"))
        .accessibilityIdentifier("dm.requests.entry")
    }
}

extension View {
    /// 受信箱の1行（線なし・地は黒・左右は gutter。払ったときに下の「削除」が透けないよう地を塗る）
    fileprivate func inboxRow(gutter: CGFloat = JPSpace.gutter) -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: gutter, bottom: 0, trailing: gutter))
            .listRowSeparator(.hidden)
            .listRowBackground(WebTheme.background)
    }
}

extension DMInboxView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = DMInboxView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("destinationView", DMRoutePage.Page.self),
            ("page", D.type { (v: V) in v.page }),
            ("content", D.type { (v: V) in v.content }),
            ("list", D.type { (v: V) in v.list(partial: true) }),
            ("partialBand", D.type { (v: V) in v.partialBand }),
            ("rows", D.type { (v: V, a: [MessagesInboxItem], b: Int) in v.rows(a, requestCount: b, partial: true) }),
            ("itemRow", D.type { (v: V, a: MessagesInboxItem) in v.itemRow(a) }),
            ("newMessageButton", D.type { (v: V) in v.newMessageButton }),
            ("requestEntry", D.type { (v: V) in v.requestEntry }),
        ]
    }
}
