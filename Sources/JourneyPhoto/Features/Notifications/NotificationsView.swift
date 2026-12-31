import SwiftUI
import UIKit

/// お知らせ。
struct NotificationsView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var push: PushCenter
    /// ブロックした人の行・プッシュの行き先を手元で落とすため（`shown`・`opensPushTarget`）
    @EnvironmentObject private var hidden: ModerationStore
    @ToastSender private var toasts
    /// 手元に無い写真を引き当てられなかったとき、圏外なら「消された」と言わない（`findPhoto`）
    @EnvironmentObject private var connectivity: Connectivity
    /// メッセージの未読会話（アイコンの数字に残す分・2026-11-10 札 #505）
    @EnvironmentObject private var messages: DMInboxStore
    /// **通知を押すたびに読み直すため**に見ている。
    ///
    /// お知らせタブを開いたまま通知を押した回は、`RootView` の
    /// `selection` が既に `.notifications` なので何も変わらない
    /// ——`.task` は一度きりなので、**押した当の通知が出ないまま**
    /// アイコンの数字も残っていた。
    @ObservedObject private var router = NotificationRouter.shared
    @StateObject private var model = NotificationsViewModel()
    @State private var filter: NotificationFilter = .all
    /// 写真の「一緒に行った人」の確認待ち（最高の案 21h・`CompanionRequestsSection`）
    @StateObject private var companions = CompanionRequestsModel()
    /// 押した先。**行を `NavigationLink` で包まない**——行の中にアイコンの
    /// ボタン（プロフィール）とフォローバックが並ぶので、包むと
    /// リンクの中にボタンが入れ子になり、押した所によって二重に遷移したり、
    /// VoiceOver が行を1つにまとめて中のボタンへ届かなかったりする。
    /// 行の本体・アイコンをそれぞれ横並びの別ボタンにして、押したら
    /// ここに行き先を立て、一覧の外（`navigationDestination`）から開く
    /// 開いている行き先の箱（`PageBox`）
    @State private var opened: PageBox<NotificationsViewModel.Route>?
    /// ストーリーへの返信の通知から開く返信の一覧（シート・2026-10-16）。`StoryRepliesSheet` は
    /// シートとして作られている（自分の見出しのバーを持つ）ので、積まずに下から出す
    @State private var repliesStory: StoryRepliesTarget?
    /// メンションの通知から開くストーリー（1本だけ・全画面。DM の札から開くのと同じ形）
    @State private var mentionedStory: Story?
    /// 「通知をオンにする」の帯（`ActivityPushBanner`・2026-10-11）から許可を尋ねている最中（二度押しで重ねない）
    @State private var isTurningOnPush = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if auth.isResolving {
                // v2（Components 06）: 回る印ではなく行の形の灰の骨格。
                // 2026-11-12 判断（第2章）: お知らせの行と同じ形（顔 44・2 行の字・右に小さな写真）
                ScrollView { JPLoadingState(kind: .personRows(trailing: .thumb)).padding(.horizontal, JPSpace.gutter) }
            } else if auth.userId == nil {
                SignInView(reason: L("お知らせを見るにはログインしてください", "Sign in to see your activity"),
                           signUpReason: SignInPrompt.notificationsSignUp)
            } else {
                list
            }
        }
        .webScreen()
        // 人が替わったら前の人の中身を捨て、開いていた行き先も閉じる
        .onChange(of: auth.userId) { _, _ in
            model.forget()
            opened = nil
            mentionedStory = nil
        }
        // 写真の「一緒に行った人」の確認待ち（最高の案 21h）。開いたとき、人が替わったとき、通知を押したときに読む
        // （引っぱったときは `reload`）。一覧の本体とは別に読み、どちらも相手を待たない
        .task(id: "\(auth.userId ?? "")#\(router.openActivityRequests)") { await loadCompanionRequests() }
        .navigationTitle(L("お知らせ", "Activity"))
        // 題は上のバーの真ん中に 17 の太字（板 Notifications の見出し・板 02 の Headline「ナビ、シートの題」）。
        // 2026-11-13 デザインの点検: 表示の形を決めておらず、シートの中で標準の大きい見出し（34 のゴシックの太字）が
        // 出ていた。同じくシートで開くメッセージの一覧（`DMInboxView`）と同じ形
        .navigationBarTitleDisplayMode(.inline)
        // **通知の設定**（板 15 の右上の歯車）。閉じる口は `RootView` が
        // 左に置いているので、右に置いてぶつからない。
        // 2026-11-18 判断（案 B7）: 行き先は設定のいちばん上ではなく、お知らせの入切だけの画面（`NotificationSettingsPage`）
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { NotificationSettingsPage() } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(L("通知の設定", "Notification settings"))
                .accessibilityIdentifier("notifications.settings")
            }
        }
    }

    private func loadCompanionRequests() async {
        // 「はじめてのいいね」の見本はサーバーに何も送らない
        guard !PreviewSession.opensFirstReaction else { return }
        await companions.load(viewerId: auth.userId) { try await environment.companions.requests() }
    }

    /// 引っぱったとき、一覧の「もう一度」を押したとき。お知らせの一覧と確認待ちを一緒に読み直す
    private func reload() async {
        async let requests: Void = loadCompanionRequests()
        if await model.load(environment: environment, viewerId: auth.userId, refreshing: true) {
            await push.clearBadge(keepingMessages: messagesUnread)
        }
        await requests
    }

    /// アイコンの数字に残すメッセージの未読会話（お知らせを読んでも 0 にしない）
    private var messagesUnread: Int { messages.inbox.unreadConversations(hiding: hidden.blockedUserIds) }

    /// 種類で絞る（提案の絵）。**数の多い順ではなく決まった並び**
    /// ——押すたびに位置が変わると、目で追えない
    ///
    /// **v2（2026-10-14・Notifications の板）: 共通のチップ（`PillChip`）に寄せた。**
    /// 見た目 34・当たり 44・選ぶと真鍮の字と縁＋チェック。以前はここだけ自前の札（40 前後・印なし）だった
    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.xs) {
                ForEach(NotificationFilter.allCases) { option in
                    // 種類ごとの未読の数（「すべて」と 0 件には出さない・最高の案「新しい案」5）
                    PillChip(title: option.label, count: chipUnread(option), selected: filter == option) {
                        filter = option
                    }
                }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
    }

    /// 出す行（ブロックで落とし、種類で絞る・`Self.shown`）。
    ///
    /// **描くたびに `hidden.blockedUserIds` で絞る**（2026-10-16 判断）——`hidden` が変わると描き直されるので、
    /// ブロックした瞬間にも、表示のときにも効く。ほかの一覧（`FollowListView`）は行が `NavigationLink` なので
    /// 写しを取るが、ここの行き先は `opened`・`repliesStory` に持っていて行とは切れている
    /// ——行が消えても開いている画面は閉じない
    private var shownRows: [AppNotification] {
        Self.shown(model.rows, blocked: hidden.blockedUserIds, filter: filter)
    }

    /// チップに添える未読の数（`Self.unreadCount`）。0 と「すべて」は nil
    private func chipUnread(_ option: NotificationFilter) -> Int? {
        guard option != .all else { return nil }
        let n = Self.unreadCount(model.rows, unreadIds: model.unreadIds, blocked: hidden.blockedUserIds, filter: option)
        return n > 0 ? n : nil
    }

    /// 1件ぶん。**押せるようにする**——行き止まりの一覧は「壊れている」に見える。
    /// 行き先が分からないものは押せないまま出す（空振りを作らない）
    private func rowLink(_ entry: NotificationText.Entry) -> some View {
        let target = model.route(for: entry.lead)
        return NotificationRow(entry: entry, following: model.following,
                               followBackSending: model.followBackSending,
                               followBackErrors: model.followBackErrors,
                               onFollowBack: { await model.followBack($0, environment: environment) },
                               // 押した行の未読の点は、その場で消す（最高の案「新しい案」5・2026-12-21。前は開き直すまで残った）
                               onOpen: target.map { target in { model.markRead(entry.memberIds); open(target) } },
                               onOpenProfile: { model.markRead(entry.memberIds); open(.user($0)) },
                               isOpening: target.map(model.isFinding) ?? false)
    }

    /// 行き先を開く。ストーリーの返信の一覧はシート、メンションのストーリーは全画面、
    /// 終わったストーリーは短い知らせで出す（ほかは積む）
    ///
    /// `fromPush`: プッシュ通知を押した。同じ行き先でも積み直す（`box`）
    private func open(_ target: NotificationsViewModel.Route, fromPush: Bool = false) {
        model.noteOpened()
        if case .findPhoto(let photoId, let commentId) = target {
            // 手元に無い写真は取り直して引き当てる（2026-11-30 判断）。読んでいる間は押した行に印を出し、二度押しは受けない。
            // 別の行やプッシュ通知を押したら、前の引き当てをやめて新しい方へ替える（`findPhoto`）。
            // 無ければ「削除されたか、見られなくなった」、読めなければ「もう一度」を添えて言う（どちらも開かない）
            Task {
                switch await model.findPhoto(photoId, commentId: commentId, environment: environment,
                                             offline: connectivity.isOffline) {
                case .found(let found)?:
                    open(found, fromPush: fromPush)
                case .gone?:
                    toasts.show(NotificationText.photoGoneMessage, kind: .failure)
                case .failed?:
                    toasts.show(NotificationText.photoOpenFailedMessage, kind: .failure,
                                actionTitle: PostUploadOutcome.retryAction) { open(target, fromPush: fromPush) }
                case nil:
                    break
                }
            }
            return
        }
        // 別の行き先を開いた: 引き当てている写真を、あとから上に積まない
        model.cancelFinding()
        if case .storyEnded = target {
            toasts.show(DMText.storyEnded, kind: .info)
            return
        }
        if case .story(let story) = target {
            repliesStory = nil
            mentionedStory = story
            return
        }
        if case .storyReplies(let storyId) = target {
            repliesStory = StoryRepliesTarget(storyId: storyId)
        } else {
            // 返信のシートが出ていたら閉じてから積む（シートの下で別の画面が開いて見えない）
            repliesStory = nil
            opened = Self.box(for: target, over: opened, fromPush: fromPush)
        }
    }

    /// 積む画面の箱。**プッシュ通知から来たら、いつも新しい箱**（ホームと受信箱と同じ・2026-12-30）——開いた写真から先の画面へ
    /// 進んだまま、同じ写真の通知をもう一度押したとき、前の箱のままでは画面が動かず、その写真へ戻らなかった。
    /// 一覧の行を押したときは、続けて2回押しても積み直さない
    static func box(for target: NotificationsViewModel.Route, over current: PageBox<NotificationsViewModel.Route>?,
                    fromPush: Bool) -> PageBox<NotificationsViewModel.Route> {
        fromPush ? PageBox(target: target, input: NoPageInput()) : .opening(target, over: current, with: NoPageInput())
    }

    /// 何も無いときの画面（モック10 の「まだ通知はありません」）。
    /// **「1件も無い」と「この種類が無い」を分ける**
    ///
    /// **v2（2026-10-14・Components 06）: 共通の `EmptyState`**（明朝 20 の見出し → 15 の text-2）。
    /// 2026-12-26 判断: 板の「写真を投稿する」を、1件も無いときだけ置く。シートは下の札を隠すので、同じ入口は見えていない。
    /// 押すとお知らせを閉じてから投稿の画面が開く。「この種類が無い」側は、すぐ上に「すべて」があるので置かない
    private var emptyState: some View {
        let total = Self.emptyIsTotal(rows: model.rows, blocked: hidden.blockedUserIds)
        return EmptyState(icon: "bell", title: total
                       ? L("まだお知らせはありません", "Nothing yet")
                       : L("この種類のお知らせはありません", "Nothing of this kind"),
                   message: total
                       ? L("写真を投稿すると、いいねやコメント、フォローがここに届きます。",
                           "Likes, comments and follows on your photos will show up here.")
                       : L("「すべて」に戻すと、ほかの種類のお知らせが見られます。",
                           "Switch back to All to see other activity."),
                   actionTitle: total ? MyPageEmpty.postTitle : nil, actionIdentifier: "notifications.emptyPost") {
            TabRouter.shared.openPost(.photo)
        }
        .padding(.top, JPSpace.xl)
    }

    private var list: some View {
        // 出す行は1回だけ絞る（空かどうかと並べる所の両方で使う・2026-12-13 軽量化・札 #899）
        let rows = shownRows
        let requests = companions.visible(blocked: hidden.blockedUserIds)
        // 一覧も読めなかった回は、一覧の「もう一度」が両方を読み直すので、失敗を2つ並べない
        let requestsFailed = Self.showsRequestsFailure(requests: companions.state, listFailed: model.errorMessage != nil,
                                                       listLoading: model.isLoading, hasRows: !model.rows.isEmpty)
        let area = Self.emptyArea(isTotal: Self.emptyIsTotal(rows: model.rows, blocked: hidden.blockedUserIds),
                                  hasRequests: !requests.isEmpty, requests: companions.state)
        return List {
            // 届かない端末では一覧のいちばん上で言う（決まりは `ActivityPushBanner`・2026-10-11）
            if let banner = ActivityPushBanner.state(permission: push.permission) {
                pushBanner(banner)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
            }
            filterChips
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            // 写真の「一緒に行った人」の確認待ち（最高の案 21h）。その場で認める、断るができる
            // お知らせを開いたまま、その人をブロックして戻ったときも外す（一覧の行と同じく描くたびに絞る）
            if !requests.isEmpty || requestsFailed {
                CompanionRequestsSection(model: companions, requests: requests, showsFailure: requestsFailed,
                                         onRetry: { Task { await loadCompanionRequests() } })
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }

            // v2（Components 06）: 読めなかった回は共通の `ErrorBanner`（灰の三角・「もう一度」）。
            // 以前は赤い字だけだった——読めないのは人の誤りではなく、危険の色は使わない
            if let message = model.errorMessage {
                ErrorBanner(message: message, isBusy: model.isLoading) {
                    Task { await reload() }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else if (model.rows.isEmpty && model.isLoading) || (rows.isEmpty && area == .skeleton) {
                // 一覧のあとに確認待ちを待つ間も同じ枝で描く（枝を分けると、骨格が一度消えてまた出る）
                // 中身と同じ形の灰の骨格（0.3 秒より早ければ出さない）。
                // 2026-11-12 判断（第2章）: 2本の線ではなくお知らせの行の形（顔 44・2 行の字・右に小さな写真）
                JPLoadingState(kind: .personRows(trailing: .thumb))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if rows.isEmpty && !model.isLoading && area == .message {
                emptyState
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            // **時間ごとにまとめる**（モック10）。並べ替えはしない
            // ——サーバーが返した新しい順のまま切るだけ
            ForEach(NotificationGroups.grouped(rows)) { group in
                Section {
                    // 同じ写真へのいいねは1行にまとめる（板の「ほか N人」）。
                    // まとめるのは見出しの中だけ——昨日のいいねを今日の行に
                    // 吸い込むと、見出しの「今日」が嘘になる
                    ForEach(NotificationText.collapse(group.rows, unreadIds: model.unreadIds,
                                                          firstReactions: model.firstReactions)) { entry in
                        rowLink(entry)
                            // v2: 行の間に線を引かない（板）。左の 20 は未読の真鍮の点の居場所
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: JPSpace.l, bottom: 0, trailing: JPSpace.m))
                    }
                } header: {
                    // v2（板）: 日付の区切りは眉（真鍮）＋右へ消える線。黒地の上なので真鍮
                    JPEyebrowLine(group.bucket.label)
                        .padding(.top, JPSpace.l)
                        .padding(.bottom, JPSpace.xxs)
                }
            }
            // 一覧の終わりの一言（下まで見た人に、続きがあるのか分からないままにしない）
            if !rows.isEmpty, !model.isLoading {
                Text(NotificationText.endOfList)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, JPSpace.l)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("notifications.end")
            }
        }
        // v2: 行を札で囲まない（板の行は黒地にそのまま並ぶ）
        .listStyle(.plain)
        // 開いている写真の上で別の通知を押したとき、前の写真の画面の状態は引き継がない（箱が別になる・`PageHost`）
        .boxedDestination(item: $opened, input: NoPageInput())
        // この一覧はログイン済みのときだけ描かれる（上の `body` の分岐）ので、
        // 読み込みの `viewerId` は必ずいまの人
        .task(id: router.openActivityRequests) {
            // 押した通知の行き先は**読み込みの前に**受け取る。打ち切られた回（読み込み中に
            // 行を押して進んだ・閉じた）はそのまま捨てる——残すと、戻ったときに走り直した
            // この task が、押したことを忘れた頃に勝手に積んでいた
            let target = router.takePendingTarget()
            let opened = model.beginPush(hasTarget: target != nil)
            // **読めたときだけ消す。** サーバーは未読数を載せるが、既読に
            // したことは端末のアイコンに伝わらない——誰も消さないと増える
            // 一方。ただし圏外で開いた回に消すと、タブは 3・アイコンは 0 に割れる
            if await model.load(environment: environment, viewerId: auth.userId) { await push.clearBadge(keepingMessages: messagesUnread) }
            // 押した通知の行き先を積む（読み終えてから——写真は読んだ一覧から引き当てる）。
            // 引けなければ一覧に留まる
            // **ブロックした人の通知は開かない**（ブロックの前に届いたプッシュを後で押した回・`opensPushTarget`）
            // 読んでいる間に人が行を押していたら、そちらを残す（`isLatest`）
            guard !Task.isCancelled, let target, model.isLatest(opened),
                  Self.opensPushTarget(target, blocked: hidden.blockedUserIds),
                  let destination = model.route(for: target) else { return }
            open(destination, fromPush: true)
        }
        .sheet(item: $repliesStory) { target in
            StoryRepliesLoader(storyId: target.storyId)
        }
        .fullScreenCover(item: $mentionedStory) { story in
            SingleStoryViewer(story: story)
        }
        // 離れた・閉じたあとに、引き当てた写真を積んだり「削除された」と言ったりしない
        .onDisappear { model.cancelFinding() }
        // 許可の段階をまだ読んでいなければ読む（帯を出すか決める。前面に戻ったときは `PushCenter.use` が読み直す）
        .task { if push.permission == .unknown { await push.refreshAuthorization() } }
        .refreshable { await reload() }
    }
}

extension NotificationsView {

    /// 1件の行の最小の高さ（v2 の板 Notifications の `.nr` 68）
    nonisolated static let rowHeight: CGFloat = 68
    /// フォローバックの見た目 36 の上下に足す押せる余白（36＋4＋4＝44）
    nonisolated static let followBackSlack: CGFloat = (WebTheme.minTapTarget - JPHeight.inlineButton) / 2

    /// 一覧に出す行（2026-10-16 判断）。**ブロックした人（行の送り手）を落としてから種類で絞る。**
    /// サーバー（`api-user/src/notifications.ts`）は読み直せば落とすが、返信の一覧のシートや人のページで
    /// ブロックして戻ると、読み直すまでその人の名前・顔・行が残っていた。
    /// 種類の分からないお知らせは「すべて」にだけ出す——捨てると届いたことが伝わらないし、
    /// 当て推量で仕分けると嘘になる
    /// その種類の未読の行の数（一覧に出す行と同じ絞り方で数える）
    nonisolated static func unreadCount(_ rows: [AppNotification], unreadIds: Set<String>, blocked: Set<String>,
                                        filter: NotificationFilter) -> Int {
        shown(rows, blocked: blocked, filter: filter).filter { unreadIds.contains($0.id) }.count
    }

    nonisolated static func shown(_ rows: [AppNotification], blocked: Set<String>,
                                  filter: NotificationFilter) -> [AppNotification] {
        BlockFilter.notifications(rows, blocked: blocked).filter { row in
            // メッセージの受信箱に入ったストーリーの返信はベルに出さない（受信箱と二重にしない・2026-11-10 札 #505）
            guard !row.isInMessages else { return false }
            guard let kind = row.kind else { return filter == .all }
            return filter.matches(kind)
        }
    }

    /// 空の画面が「1件も無い」側か（「この種類が無い」側でなく）。**ブロックで落とした後で数える**
    /// ——全部ブロックした人の行だったのに「『すべて』に戻すと…」と言わない
    nonisolated static func emptyIsTotal(rows: [AppNotification], blocked: Set<String>) -> Bool {
        BlockFilter.notifications(rows, blocked: blocked).filter { !$0.isInMessages }.isEmpty
    }

    /// 確認待ちの「読み込めませんでした」の1行を出すか。**読み直している間も消さない**（消すと、下の行が詰まってまた下がる）。
    /// 一覧をまだ読めていない間は、先にこの1行だけを出さない（一覧も失敗したら、一覧の側の1つに替わるため）
    nonisolated static func showsRequestsFailure(requests: CompanionRequestsModel.State, listFailed: Bool,
                                                 listLoading: Bool, hasRows: Bool) -> Bool {
        requests == .failed && !listFailed && !(listLoading && !hasRows)
    }

    /// お知らせの行が無いときに、一覧の場所へ出す物
    enum EmptyArea: Equatable { case message, skeleton, nothing }

    /// 「まだお知らせはありません」は、確認待ちも無いと分かってから出す。確認待ちがある間と、読めていない間は言わない。
    /// 種類で絞って0件の「この種類のお知らせはありません」は、確認待ちに関わらず出す
    nonisolated static func emptyArea(isTotal: Bool, hasRequests: Bool,
                                      requests: CompanionRequestsModel.State) -> EmptyArea {
        guard isTotal else { return .message }
        if hasRequests { return .nothing }
        switch requests {
        case .unread: return .skeleton
        case .loaded: return .message
        case .failed: return .nothing
        }
    }

    /// 押したプッシュの行き先を開くか（2026-10-16 判断）。**送り手をブロックしていたら開かない**——
    /// ブロックの前に届いたプッシュを後で押すと、その人の写真・人のページへ進んでいた。お知らせの一覧に留まる
    nonisolated static func opensPushTarget(_ target: AppNotification, blocked: Set<String>) -> Bool {
        !BlockFilter.notifications([target], blocked: blocked).isEmpty
    }

    /// 「通知をオンにする」の帯の地（灰）
    nonisolated static let pushBannerFill = BrandPalette.surface4

    /// 「通知をオンにする」の帯。灰の地と細い縁、合図のアイコンと押す所の字は真鍮、文字は白。押せる所は 44pt。
    ///
    /// 2026-12-23 判断（札 #1055 の行11・板 NotificationsTop）: 前は真鍮の地に真鍮の塗りのボタンだった
    fileprivate func pushBanner(_ banner: ActivityPushBanner) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "bell.badge")
                .font(.system(size: 18))
                .foregroundStyle(WebTheme.accent)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(banner.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                Text(banner.detail)
                    .font(.caption)
                    .foregroundStyle(WebTheme.muted2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { Task { await fixPush(banner) } } label: {
                Text(banner.action)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .padding(.horizontal, 10)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isTurningOnPush)
            // 読み上げは押す所の文字（「オンにする」「設定を開く」）。帯の題は隣の文字で読まれる
            .accessibilityLabel(banner.action)
            .accessibilityHint(banner.hint)
            .accessibilityIdentifier("notifications.pushBanner.action")
        }
        .padding(.leading, JPSpace.s)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .background(WebTheme.rgb(Self.pushBannerFill), in: RoundedRectangle(cornerRadius: JPRadius.field))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.field)
            .strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notifications.pushBanner")
    }

    /// 帯の押す所。まだ聞いていない → 設定の「プッシュ通知を受け取る」と同じ道（`PushCenter.enable`・
    /// 必要なら OS が尋ねる）。断られた → OS はもう聞かないので、設定アプリの通知の所を開く
    /// （戻ったら `PushCenter.use` が読み直し、許可されていれば帯が消える）
    fileprivate func fixPush(_ banner: ActivityPushBanner) async {
        switch banner {
        case .openSettings:
            push.willOpenSystemSettings()
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        case .turnOn:
            guard !isTurningOnPush else { return }
            isTurningOnPush = true
            defer { isTurningOnPush = false }
            // 断られたら `push.permission` が `.denied` になり、帯は設定アプリへの案内に替わる
            await push.enable()
        }
    }
}

private struct NotificationRow: View {

    let entry: NotificationText.Entry
    /// いまフォローしている人。**フォロー通知の「フォローバック」を
    /// 出すかどうかの判断に使う**——既にフォローしている相手に出さない
    /// nil は「まだ分からない」＝フォローバックを出さない
    var following: Set<String>?
    /// いまフォローバックを送っている相手。**ボタンの側で印を下ろさない**
    /// ——先に終わった2回目が印を下ろすと、1回目の送信中にまた押せる
    var followBackSending: Set<String> = []
    /// フォローバックできなかった相手と、その文（押したボタンの行のすぐ下に出す）
    var followBackErrors: [String: String] = [:]
    var onFollowBack: ((String) async -> Void)?
    /// 行の本体を押したとき。nil なら押せない（行き先が無い）
    var onOpen: (() -> Void)?
    /// 左のアイコンを押したとき（相手のプロフィールを開く）
    var onOpenProfile: ((String) -> Void)?
    /// 押した行き先を読んでいる最中（手元に無い写真を引き当てている間・2026-11-30）。小窓に回る印を出し、もう押させない
    var isOpening = false

    private var notification: AppNotification { entry.lead }

    var body: some View {
        // 知らない種類は描かない（既定の文言で嘘を出さない）
        if let line = NotificationText.line(for: entry) {
            HStack(spacing: 12) {
                avatar
                main(line)
                followBackButton
            }
            .followFailure(followBackTarget.flatMap { followBackErrors[$0] }, identifier: "notifications.followError")
            .frame(minHeight: NotificationsView.rowHeight)
            // **未読の印は行の頭の真鍮の点**（板 15）。真鍮＝合図
            .overlay(alignment: .leading) {
                if entry.unread {
                    // 未読の点は 8（ヘッダーの鈴の点と同じ）（デザインシステム「黒塗りの真鍮」）
                    Circle()
                        .fill(WebTheme.accent)
                        .frame(width: 8, height: 8)
                        .offset(x: -12)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// 文言と写真の小窓。**押せる行はここ全体が1つのボタン**
    /// （アイコン・フォローバックとは横に並ぶ別のボタン＝入れ子にしない）
    @ViewBuilder
    private func main(_ line: NotificationText.Line) -> some View {
        let label = NotificationText.spokenLabel(line.plain, unread: entry.unread, first: entry.firstReaction)
        if let onOpen {
            Button(action: onOpen) { mainContent(line) }
                .buttonStyle(.plain)
                .disabled(isOpening)
                .accessibilityLabel(label)
                .accessibilityValue(isOpening ? L("開いています", "Opening") : "")
        } else {
            mainContent(line)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(label)
        }
    }

    private func mainContent(_ line: NotificationText.Line) -> some View {
            HStack(spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    // 初めてのいいね・コメントは、その人に一度だけ真鍮の小さな印と眉ラベルを添える（2026-11-08・案 A）。
                    // 印だけに頼らず字でも言う。黒地の上なので真鍮
                    if let first = entry.firstReaction {
                        HStack(spacing: JPSpace.xxs) {
                            Image(systemName: "sparkle")
                                .font(.system(size: 11, weight: .semibold))
                                .accessibilityHidden(true)
                            Text(eyebrow: first.eyebrow).jpEyebrow()
                        }
                        .foregroundStyle(WebTheme.accent)
                        .accessibilityIdentifier("notifications.firstReaction")
                    }
                    // 新しいメダルは眉ラベル（黒地の上なので真鍮・板 15）
                    if notification.kind == .badge {
                        Text(eyebrow: L("新しいメダル", "NEW MEDAL"))
                            .jpEyebrow()
                            .foregroundStyle(WebTheme.accent)
                            .accessibilityLabel(L("新しいメダル", "New medal"))
                    }
                    // v2（板）: 誰が＝白の 600、何をした＝text-2。字の太さだけに頼らず明るさでも分ける
                    (Text(line.who).bold().foregroundStyle(WebTheme.text)
                        + Text(line.rest).foregroundStyle(WebTheme.text2))
                        .font(JPFont.body)
                    if let quote = line.quote {
                        Text(quote)
                            .font(JPFont.body)
                            .foregroundStyle(WebTheme.muted)
                            .lineLimit(NotificationText.quoteLineLimit)
                    }
                    if let first = entry.firstReaction {
                        Text(first.note)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text2)
                    }
                    if let ago = RelativeTime.ago(notification.t) {
                        Text(ago)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                Spacer(minLength: 0)
                // 写真の小窓は右（板 15）。フォローは写真を伴わない・ストーリー返信は出さない
                if let url = NotificationText.thumbnailURL(notification) {
                    DownsampledRemoteImage(url: url, contentMode: .fill,
                                           assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                        .frame(width: 44, height: 44)
                        .background(WebTheme.surface)
                        // v2: 小さい写真の角（radius-xs 6）
                        .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                        .overlay { if isOpening { openingMark } }
                        .accessibilityHidden(true)
                } else if isOpening {
                    openingMark.frame(width: 44, height: 44)
                }
                // メダルは押すと棚へ進む（板 15 の右の矢印）
                if notification.kind == .badge {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text3)
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: NotificationsView.rowHeight, alignment: .leading)
            .contentShape(Rectangle())
    }

    /// 読んでいる間の印（写真の小窓の上に暗い幕と白の回る印。写真の上なので白）
    private var openingMark: some View {
        ZStack {
            RoundedRectangle(cornerRadius: JPRadius.xs).fill(Color.black.opacity(0.5))
            ProgressView().tint(WebTheme.text)
        }
        .accessibilityHidden(true)
        .accessibilityIdentifier("notifications.row.opening")
    }

    /// 相手のアイコン（左・丸）。**押すとプロフィール。**
    ///
    /// 退会した人は顔も導線も出さない（サーバーが `deleted` を付けて
    /// 名前を伏せているのと揃える）。id の無い古い通知も押せないまま
    @ViewBuilder
    private var avatar: some View {
        if notification.kind == .badge, let key = notification.key {
            // 新しいメダル: 顔の代わりにメダルの絵（44pt・板 15）。押す先は行の本体と同じ棚なので
            // ここは押せないまま（同じ行き先のボタンを2つ並べない）
            // 大きい絵を表示の画素ちょうどに縮める（名前の横と同じ・2026-10-09 判断。`-s` の引き伸ばしはぼやけた）
            RasterBadgeArt(image: BadgeCatalog.largeImage(key, tier: notification.tier ?? 1), side: 44)
                .shadow(color: Color.black.opacity(0.7), radius: 1.5, x: 0, y: 1)
                .accessibilityHidden(true)
        } else {
            personAvatar
        }
    }

    @ViewBuilder
    private var personAvatar: some View {
        let userId = Self.personId(notification)
        if let userId, notification.deleted != true, let onOpenProfile {
            // 顔は 42pt、押せるのは 44pt 四方（見た目は変えない）
            Button { onOpenProfile(userId) } label: {
                faces.contentShape(Rectangle())
            }
                .buttonStyle(.plain)
                .accessibilityLabel(NotificationText.openProfileLabel(notification))
        } else {
            // 押せない顔も同じ 44pt の枠に入れる（押せる顔と左端・字の位置をそろえる）
            faces.accessibilityHidden(true)
        }
    }

    /// 顔の 44pt の枠。まとめた行は、2人の顔を左上と右下に重ねる（2026-12-28 判断・板 Notifications: 32 を2つ、黒 2 の輪）。
    /// 押した先は今までどおり先頭の人
    @ViewBuilder
    private var faces: some View {
        if let second = entry.second {
            ZStack {
                ringedFace(notification)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                ringedFace(second)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            .frame(width: 44, height: 44)
        } else {
            face(notification, size: 42).frame(width: 44, height: 44)
        }
    }

    private func ringedFace(_ row: AppNotification) -> some View {
        face(row, size: 32)
            .padding(2)
            .background(WebTheme.background, in: Circle())
            .padding(-2)
    }

    /// 1人の顔。退会した人と id の無い古い通知は影だけ
    private func face(_ row: AppNotification, size: CGFloat) -> some View {
        let userId = row.deleted == true ? nil : Self.personId(row)
        return FaceImage(url: userId.flatMap { UserProfile.profileAssetURL(userId: $0, suffix: nil, cacheBust: nil) },
                         name: userId == nil ? nil : row.byName)
            .frame(width: size, height: size)
            .background(WebTheme.surface)
            .clipShape(Circle())
    }

    private static func personId(_ row: AppNotification) -> String? {
        row.byId.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// フォローバックを出す相手。出さない行は nil。退会した人には出さない（押してもサーバーが 404 を返し、何も起きない）
    private var followBackTarget: String? {
        guard notification.kind == .follow, notification.deleted != true, onFollowBack != nil,
              let userId = notification.byId ?? notification.targetUserId,
              NotificationsViewModel.showsFollowBack(to: userId, following: following) else { return nil }
        return userId
    }

    /// フォローバック（モック10）。
    ///
    /// **出すのはフォロー通知で、まだフォローしていない相手のときだけ。**
    /// 既にフォローしている相手に出すと、押しても何も変わらないボタンになる。
    @ViewBuilder
    private var followBackButton: some View {
        if let userId = followBackTarget, let onFollowBack {
            Button {
                // 印は `followBack` が持つ。ここで下ろすと、無視した2回目が1回目の送信中にボタンを戻す
                Task { await onFollowBack(userId) }
            } label: {
                // v2（板・Components 01 の行の中の小ボタン）: 白 94% の塗りに墨・13 semibold・見た目 36
                Text(L("フォローバック", "Follow back"))
                    .font(JPFont.footnote.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(height: JPHeight.inlineButton)
                    .background(WebTheme.accentBackground, in: Capsule())
                    .foregroundStyle(WebTheme.accentText)
                    // 見た目は 36pt、押せる高さは 44pt
                    .padding(.vertical, NotificationsView.followBackSlack)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(followBackSending.contains(userId))
            .opacity(followBackSending.contains(userId) ? 0.5 : 1)
        }
    }
}

@MainActor
final class NotificationsViewModel: ObservableObject {

    /// お知らせを押したときの行き先。
    enum Destination {
        /// - Parameter fromPublicFeed: 公開一覧から引き当てたか。
        ///   自分の一覧から拾った写真は、まだ個別ページが無いことがある
        ///   （投稿直後・下書き）ので、共有の口を出さない
        case photo(Photo, fromPublicFeed: Bool)
        case user(String)
        /// 自分のバッジの棚（新しいメダル）
        case shelf
        /// 行きたい場所の光（光と天気の知らせ・プッシュだけ）
        case light
        /// 自分のストーリーの返信の一覧（ストーリーへの返信・まだ消えていない自分のストーリーだけ）
        case storyReplies(String)
        /// 写真を開いて、そのコメントの位置へ（コメントへの返信・札 #541）
        case comment(Photo, fromPublicFeed: Bool, commentId: String)
        /// 手元の一覧に無い写真（範囲を絞った写真・一覧の控えが古い・消えた写真）。押したら取り直して引き当て、
        /// 無ければ「削除されたか、見られなくなった」と言う（札 #541・全部の種類で 2026-12-28）
        case findPhoto(photoId: String, commentId: String?)
        /// まだ出ているストーリーを1本だけ開く（メンションされたストーリー・2026-11-30）
        case story(Story)
        /// メッセージの会話（終わったストーリーへの文字の返信が受信箱に入っていた回・2026-11-30）
        case conversation(String)
        /// 終わったストーリーへの返信。押すと「ストーリーは終了しました」と言う（押して何も起きない行にしない）
        case storyEnded
        case none
    }

    /// 押した先（`navigationDestination(item:)` に渡すので Hashable）。
    ///
    /// **写真は押した時点の値で持つ**（同じかどうかは id で見る）。id だけ持って
    /// 開くときに手元の一覧から引き直すと、遷移で一覧の `.task` が取り消されたり
    /// 読み直しが失敗したりして一覧が空になった回に、詳細が白紙になる
    enum Route: Hashable {
        case photo(Photo, fromPublicFeed: Bool)
        case user(String)
        case shelf
        case light
        case storyReplies(String)
        case comment(Photo, fromPublicFeed: Bool, commentId: String)
        case findPhoto(photoId: String, commentId: String?)
        case story(Story)
        case conversation(String)
        case storyEnded

        static func == (lhs: Route, rhs: Route) -> Bool {
            switch (lhs, rhs) {
            case let (.photo(a, fa), .photo(b, fb)): return a.id == b.id && fa == fb
            case let (.comment(a, fa, ca), .comment(b, fb, cb)): return a.id == b.id && fa == fb && ca == cb
            case let (.findPhoto(a, ca), .findPhoto(b, cb)): return a == b && ca == cb
            case let (.user(a), .user(b)): return a == b
            case (.shelf, .shelf): return true
            case (.light, .light): return true
            case let (.storyReplies(a), .storyReplies(b)): return a == b
            case let (.story(a), .story(b)): return a.id == b.id
            case let (.conversation(a), .conversation(b)): return a == b
            case (.storyEnded, .storyEnded): return true
            default: return false
            }
        }

        func hash(into hasher: inout Hasher) {
            switch self {
            case .photo(let photo, let fromPublicFeed):
                hasher.combine(0); hasher.combine(photo.id); hasher.combine(fromPublicFeed)
            case .user(let id):
                hasher.combine(1); hasher.combine(id)
            case .shelf:
                hasher.combine(2)
            case .light:
                hasher.combine(3)
            case .storyReplies(let id):
                hasher.combine(4); hasher.combine(id)
            case .comment(let photo, let fromPublicFeed, let commentId):
                hasher.combine(5); hasher.combine(photo.id); hasher.combine(fromPublicFeed); hasher.combine(commentId)
            case .findPhoto(let photoId, let commentId):
                hasher.combine(6); hasher.combine(photoId); hasher.combine(commentId)
            case .story(let story):
                hasher.combine(7); hasher.combine(story.id)
            case .conversation(let id):
                hasher.combine(8); hasher.combine(id)
            case .storyEnded:
                hasher.combine(9)
            }
        }
    }

    @Published private(set) var rows: [AppNotification] = []
    /// 写真を引き当てるための手元の一覧（公開のぶん）
    private var feed: [Photo] = []
    /// 手元の一覧を読めたか。**お知らせの行はこれを待たずに出す**（2026-12-27）ので、いいねとコメントの行の行き先は
    /// 一覧が届くと変わる。届いたら描き直すように `@Published`
    enum PoolState { case idle, loading, loaded, failed }
    @Published private(set) var feedState = PoolState.idle
    @Published private(set) var mineState = PoolState.idle
    /// 手元の一覧が届くのを待っている `findPhoto`（届く・読めない・人が替わる、のどれでも起こす）
    private var poolWaiters: [CheckedContinuation<Void, Never>] = []
    /// 自分の写真。**いいね・コメントの相手は必ず自分の写真**なので、
    /// 公開一覧に無い回はこちらから引き当てる。
    ///
    /// 公開一覧はビルド時に固まる静的 JSON で、投稿直後の写真はまだ
    /// 載っていない（CLAUDE.md: 反映は再ビルド待ち）。下書きに至っては
    /// 一生載らない。引き当てられないと**押しても何も起きない行**になる。
    private var mine: [Photo] = []
    @Published private(set) var unread = 0
    /// 未読の行（真鍮の点）。**既読にする前の数から決める**——開いたときに
    /// 既読化するので、`unread` はすぐ 0 になる。読み直すまでは点を残す
    @Published private(set) var unreadIds: Set<String> = []
    /// その人にとって初めてのいいね・コメントの行（行の id → 種類・2026-11-08・`FirstReaction`）。
    /// 端末の控えで決まる＝一度だけ。読めた一覧のたびに決め直すが、控えが在れば同じ行のまま
    @Published private(set) var firstReactions: [String: FirstReaction.Kind] = [:]
    /// いまフォローしている人。**フォローバックを出すかの判断だけに使う**
    ///
    /// **nil は「まだ分からない」**（読めていない・読めなかった）。空集合と
    /// 分けないと、取れなかった回に全員へフォローバックが出る
    @Published private(set) var following: Set<String>?
    /// **まだ出ている自分のストーリー**の id（`GET /stories` のうち自分の行）。ストーリーへの返信の
    /// 行き先を決めるのに使う（2026-10-16）。nil は「まだ分からない」——押せないまま出す
    @Published private(set) var liveStoryIds: Set<String>?
    /// **まだ出ているほかの人のストーリー**（同じ `GET /stories` の自分以外の行・id → 1本）。メンションの行き先を
    /// 決めるのに使う（2026-11-30）。nil は「まだ分からない」——メンションは今までどおり投稿者のプロフィールへ
    @Published private(set) var othersLiveStories: [String: Story]?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    /// フォローバックできなかった相手と、その文。**読み込みの失敗（`errorMessage`）と分ける**——同じ所に出すと
    /// 一覧の上端（下の行で押すと画面の外）に出て、「読み込めていない」とも読める。押した人の行のすぐ下に出す
    @Published private(set) var followBackErrors: [String: String] = [:]
    /// いまフォローバックを送っている相手。**送りの頭で止める**
    ///
    /// 🔴 **ボタンの `disabled` だけでは2本走る**（2026-10-17）。描き直しの前にもう一度押すと、
    /// 両方の `Task` が `followBack` に入る。ボタン側で印を下ろすと、先に終わった方（送らなかった方）が
    /// 印を消して、まだ送っている間にまた押せる。プロフィールのフォローと同じ形で、ここで止める
    @Published private(set) var followBackSending: Set<String> = []
    /// 読み込みの世代。**あとから始まった読み込みがあれば、古い方の結果は捨てる。**
    ///
    /// `.task` と引っぱって読み直しは同時に走りうる。遅れて返った `.task`
    /// （既読化の前に読んだ `unread` を持つ）が、読み直しで消した未読の点を
    /// 和で戻したり、取り消しのエラーを出したりしないため
    private var generation = 0
    /// **画面に移した中でいちばん新しい回。** 古い回を捨てる基準は「もっと新しい回が
    /// 始まった」ではなく「もっと新しい回が**移し終えた**」——新しい回が圏外で
    /// 失敗したとき、先に成功していた古い回まで捨てると、行も既読化も飛ぶ
    private var appliedGeneration = 0
    /// 手元の一覧（`feed` / `mine`）を書いた中でいちばん新しい回（同じ理由）
    private var poolsGeneration = 0
    /// 人が替わった回数（`forget`）。**読み込みの続き（フォロー中・既読化）は、
    /// 読み込みの新旧ではなく人の替わりで止める**——新旧で止めると、新しい回が
    /// 既読化の前に取り消されたとき、古い回も既読化を飛ばしてバッジが残った
    private var userEra = 0

    /// 押した行を既読にする（端末の中だけ。サーバーは一覧を読めた時点で全部を既読にしている）
    func markRead(_ ids: [String]) {
        guard !ids.isEmpty, !unreadIds.isDisjoint(with: ids) else { return }
        unreadIds.subtract(ids)
    }

    /// 人が替わった。**前の人のお知らせ・写真の手元の一覧・フォロー中を捨てる。**
    /// シートは人が替わっても閉じないので、捨てないと次の人のログイン直後に
    /// 前の人の行が描かれ、押すと前の人の写真（下書きを含む）が開いていた。
    /// 走っている前の人の読み込みの答えも、世代を進めて書かせない
    func forget() {
        userEra += 1
        generation += 1
        appliedGeneration = generation
        poolsGeneration = generation
        rows = []
        feed = []
        mine = []
        feedState = .idle
        mineState = .idle
        cancelFinding()
        unread = 0
        unreadIds = []
        firstReactions = [:]
        following = nil
        liveStoryIds = nil
        othersLiveStories = nil
        isLoading = false
        errorMessage = nil
        followBackErrors = [:]
    }

    /// テストから手元の一覧を差し替える口。
    func setFeedForTesting(_ photos: [Photo]) { feed = photos }
    func setMineForTesting(_ photos: [Photo]) { mine = photos }
    func setLiveStoryIdsForTesting(_ ids: Set<String>?) { liveStoryIds = ids }
    func setOthersLiveStoriesForTesting(_ stories: [Story]?, viewerId: String = "me") {
        othersLiveStories = stories.map { Self.othersLiveStories($0, viewerId: viewerId) }
    }

    /// 自分のストーリーのうち、まだ出ているものの id（一覧の自分の行だけ）
    nonisolated static func liveStoryIds(_ stories: [Story], viewerId: String) -> Set<String> {
        Set(stories.filter { $0.userId == viewerId }.map(\.id))
    }

    /// まだ出ているほかの人のストーリー（id → 1本）。同じ id が2度来たら先の方
    nonisolated static func othersLiveStories(_ stories: [Story], viewerId: String) -> [String: Story] {
        Dictionary(stories.filter { $0.userId != viewerId }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 行き先を決める。
    ///
    /// - フォローは相手のプロフィール
    /// - いいね・コメントはその写真。公開一覧に無ければ**自分の一覧**から
    ///   引き当てる（投稿直後・下書きは公開一覧に載っていない）。
    ///   **どちらにも無ければ `.findPhoto`**（押したら取り直して引き当て、消えた写真ならそう言う・2026-12-28）
    /// - この写真を見て撮影（`inspired`）は**付けた人の新しい写真**（`photoId`）。引き当て方は
    ///   いいね・コメントと同じ（公開でしか届かないので、ふつうは公開一覧に居る）
    /// - ストーリーへの返信は、**そのストーリーがまだ出ている間だけ**自分の返信の一覧（2026-10-16）。
    ///   サーバーは `photoId` にストーリーの id を入れて送る（`api-user/src/storyReplies.ts`）。
    ///   終わった（24時間・削除）と分かったら、受信箱に入った会話（`dmConvId`）があればそこ、無ければ押すと
    ///   「ストーリーは終了しました」と言う（2026-11-30・押して何も起きない行にしない）。
    ///   出ているか分からない間は、会話があればそこ、無ければ押せないまま（終わったと嘘を言わない）
    /// - メンションは、そのストーリーがまだ出ていればその1本を直接開く（押す回数 2→1・2026-11-30）。
    ///   終わった・分からない間は投稿者のプロフィール。**並びを読んだあとに期限が過ぎた1本も開かない**
    ///   （`StoryPlayback.remaining` が nil＝過ぎた・読めない。開くと何も映らず閉じるだけになる・確かめ役の指摘）
    /// - 新しいメダルは自分のバッジの棚（知らない鍵は行が描かれないので押せない）
    /// - 光と天気の知らせ（プッシュだけ）は行きたい場所の光。Pro でなくなっていたら、その画面が
    ///   「Pro の機能です」と言う（ここでは Pro かを見ない——見るのはサーバー）
    func destination(for notification: AppNotification) -> Destination {
        switch notification.kind {
        case .follow, .storymention:
            guard notification.deleted != true else { return .none }
            // メンションされたストーリーがまだ出ていれば、その1本へ（投稿者が違う行は開かない）
            if notification.kind == .storymention, let storyId = notification.photoId,
               let story = othersLiveStories?[storyId], story.userId == notification.byId,
               StoryPlayback.remaining(until: story.expiresAt) != nil {
                return .story(story)
            }
            // フォローは相手、メンションは投稿者（`byId`）のプロフィールへ（2026-11-09）
            if let id = notification.targetUserId ?? notification.byId { return .user(id) }
            return .none
        // 紹介（`storyshare`）は紹介された自分の写真、返信（`commentreply`）はコメントの付いた写真（札 #541）
        // 呼ばれた（`commentmention`）も、返信と同じくそのコメントの位置へ（#901）
        case .like, .comment, .inspired, .storyshare, .commentreply, .commentmention:
            guard let id = notification.photoId else { return .none }
            // 返信・コメントは**そのコメントの位置へ**送り、返信の欄を開く（`commentId`・札 #541、コメントは
            // 2026-11-18 の案 B4 から）。`commentId` の無い古いコメントの知らせは今までどおり写真の頭
            let commentId = [.commentreply, .commentmention, .comment].contains(notification.kind) ? notification.commentId : nil
            if let photo = feed.first(where: { $0.id == id }) {
                return commentId.map { .comment(photo, fromPublicFeed: true, commentId: $0) } ?? .photo(photo, fromPublicFeed: true)
            }
            // 公開の一覧が一度も届いていない間は、公開の写真か分からない（共有の口が消える）ので、押したときに引き当てる
            if !(feedState == .loading && feed.isEmpty), let photo = mine.first(where: { $0.id == id }) {
                return commentId.map { .comment(photo, fromPublicFeed: false, commentId: $0) } ?? .photo(photo, fromPublicFeed: false)
            }
            // 手元に無い写真は、押したときに取り直して引き当てる（`findPhoto`）。範囲を絞った人の写真は手元の一覧に載らない。
            // 2026-12-28 判断: いいねやコメントの行も同じにした。見つからなければ「削除されたか、見られなくなった」と言う
            // （前は、消えた写真の行だけが、ほかの行と同じ見た目なのに押しても何も起きなかった）
            return PathID.isSafe(id) ? .findPhoto(photoId: id, commentId: commentId) : .none
        case .badge:
            guard let key = notification.key, BadgeCatalog.isKnown(key) else { return .none }
            return .shelf
        case .light:
            return .light
        case .storyreply:
            if let id = notification.photoId, liveStoryIds?.contains(id) == true { return .storyReplies(id) }
            if let conversation = notification.dmConvId { return .conversation(conversation) }
            // 終わったと分かったときだけ言う（分からない間・どのストーリーか分からない行は押せないまま）
            if notification.photoId != nil, liveStoryIds != nil { return .storyEnded }
            return .none
        case .none:
            return .none
        }
    }

    /// 手元に無い写真を引き当てた答え（2026-11-30 判断: 「消えた」と「読めなかった」で言うことを分ける）
    enum PhotoLookup: Equatable {
        /// 見つかった（開く）
        case found(Route)
        /// 一覧に無い（消された・見られなくなった）
        case gone
        /// 読めなかった（通信の失敗・圏外）。「もう一度」を添える
        case failed
    }

    /// いま引き当てている写真（押した行に印を出し、二度押しを止める）。1度に1枚だけ
    @Published private(set) var findingPhotoId: String?
    /// 引き当ての回。やめた回（`cancelFinding`）の答えは捨てる
    private var findingTurn = 0

    /// その行き先を読んでいる最中か（行の印）。**引き当てている間に手元の一覧が届いて、行の行き先が写真に変わっても
    /// 印を外さない**——外すと、もう一度押せて同じ写真を2回積む
    func isFinding(_ route: Route) -> Bool {
        guard let findingPhotoId else { return false }
        switch route {
        case .findPhoto(let photoId, _): return photoId == findingPhotoId
        case .photo(let photo, _), .comment(let photo, _, _): return photo.id == findingPhotoId
        default: return false
        }
    }

    /// 引き当てるのをやめる（別の行き先を開いた・画面を離れた・人が替わった）。遅れて届いた答えは `findPhoto` が nil にする
    func cancelFinding() {
        findingTurn += 1
        if findingPhotoId != nil { findingPhotoId = nil }
        // 一覧を待っている回も、届くのを待たずにすぐ終わらせる
        wakePoolWaiters()
    }

    /// 行き先を開いた回数。**引き当ての回（`findingTurn`）では見分けない**——人の替わりや画面を離れたときにも進む
    private var openCount = 0

    /// 行き先を開いた（行を押した・引き当てた写真を開いた・プッシュ通知の行き先を開いた）
    func noteOpened() { openCount += 1 }

    /// 押したプッシュ通知の行き先を受け取った（一覧を読む前）。**先に押した行の引き当てはここでやめる**——読んでいる間に
    /// 見つかると、あとから押した通知ではなく先の行の写真が開く。行き先の無い読み込みでは何もやめない
    /// - Returns: このときの印。読み終えたら `isLatest` に渡す
    func beginPush(hasTarget: Bool) -> Int {
        if hasTarget { cancelFinding() }
        return openCount
    }

    /// 印を取ってから何も開いていないか。開いていれば、人があとから選んだ方が新しいので、通知の行き先は開かない
    func isLatest(_ opened: Int) -> Bool { opened == openCount }

    /// 手元で見つからなかった写真を引き当てる（`findPhoto`）。順に、読み込み中の公開の一覧 → **取り直した一覧**
    /// （公開・範囲を絞った写真）→ 自分の写真（読み込み中なら待ち、読めていなければ読み直す）。
    ///
    /// - 引き当てている間に**同じ写真**を押されたら nil（二度押しで2本読まない）。**別の写真なら前の引き当てをやめて
    ///   新しい方へ替える**（2026-12-27。前は新しい方を捨て、先に押した写真が開いた）。人が替わった回、やめた回も nil
    /// - **圏外では「消えた」と言わない**: 一覧は圏外だと端末の控えを返すので、控えに無いだけかもしれない（`offline`）
    /// - **どちらかの一覧を読めなかった回も「消えた」と言わない**（2026-12-27）。もう一度押すと、読めなかった方も読み直す
    func findPhoto(_ photoId: String, commentId: String?, environment: AppEnvironment,
                   offline: Bool = false) async -> PhotoLookup? {
        guard findingPhotoId != photoId else { return nil }
        cancelFinding()
        let turn = findingTurn
        findingPhotoId = photoId
        defer { if turn == findingTurn { findingPhotoId = nil } }

        func found(_ photo: Photo, fromPublicFeed: Bool) -> PhotoLookup {
            .found(commentId.map { .comment(photo, fromPublicFeed: fromPublicFeed, commentId: $0) }
                ?? .photo(photo, fromPublicFeed: fromPublicFeed))
        }

        // お知らせの読み込みと一緒に走っている公開の一覧。読み込みが無い回（前からそろっていた）は取り直すところから
        if feedState == .loading {
            while feedState == .loading, turn == findingTurn { await nextPoolAnswer() }
            guard turn == findingTurn else { return nil }
            if let photo = feed.first(where: { $0.id == photoId }) { return found(photo, fromPublicFeed: true) }
            if let photo = mine.first(where: { $0.id == photoId }) { return found(photo, fromPublicFeed: false) }
        }
        let fetched = await Self.withinLimit { try await environment.gallery.fetchPhotos(force: true) }
        guard turn == findingTurn else { return nil }
        if let photo = fetched?.first(where: { $0.id == photoId }) { return found(photo, fromPublicFeed: true) }

        while mineState == .loading, turn == findingTurn { await nextPoolAnswer() }
        guard turn == findingTurn else { return nil }
        if mineState == .failed {
            let generation = self.generation
            let reread = await Self.withinLimit { try await environment.photos.allMyPhotos() }
            guard turn == findingTurn else { return nil }
            settleMine(reread, generation: generation)
        }
        if let photo = mine.first(where: { $0.id == photoId }) { return found(photo, fromPublicFeed: false) }
        // ほかの人の日常は、どの一覧にも無い。1枚だけ引く
        if let answer = await Self.withinLimit({ try await environment.photos.photo(id: photoId).map { [$0] } ?? [] }) {
            guard turn == findingTurn else { return nil }
            if let photo = answer.first { return found(photo, fromPublicFeed: false) }
        }
        guard turn == findingTurn else { return nil }
        return fetched == nil || offline || mineState == .failed || mineState == .loading ? .failed : .gone
    }

    // MARK: - 手元の一覧

    /// 公開の一覧と自分の写真を読み始める。**お知らせはどちらも待たない**（2026-12-27 判断）。前は順に待っていたので、
    /// 自分の写真の口が遅いと、もう読めるお知らせまで最長20秒出なかった。
    ///
    /// 画面の `task` には乗せない（乗せると、行を押して進んだときに取り消され、引き当てを待つ `findPhoto` まで
    /// 読めなかったことになる）。遅れて届いた答えは `claimPools` と世代で止める
    private func startPools(environment: AppEnvironment, generation: Int) {
        feedState = .loading
        mineState = .loading
        Task { settleFeed(await Self.withinLimit { try await environment.gallery.fetchPhotos() }, generation: generation) }
        Task { settleMine(await Self.withinLimit { try await environment.photos.allMyPhotos() }, generation: generation) }
    }

    /// 写真の一覧を待つ上限（秒）。通信の時間切れ（20秒）より少し長く。**通信の手前（ログインの鍵など）で返らない回も
    /// 必ず「読めなかった」で終わらせる**——終わらないと、押した行が「開いています」のまま残る
    nonisolated static let photosLimit: TimeInterval = 30

    private static func withinLimit(_ read: @escaping () async throws -> [Photo]) async -> [Photo]? {
        await AsyncTimeout.firstWithin(seconds: photosLimit) { () async -> [Photo]? in try? await read() }
    }

    /// 読めた一覧を入れる（nil は読めなかった）。**より新しい回が書いたあとの一覧を、古い回で上書きしない。**
    /// 読めなかった回は前の一覧を残す（空にすると、読み直しに失敗しただけで行が押せなくなる）
    private func settleFeed(_ fetched: [Photo]?, generation: Int) {
        if let fetched, claimPools(generation) {
            feed = fetched
            feedState = .loaded
        } else if generation == self.generation, feedState == .loading {
            feedState = .failed
        }
        wakePoolWaiters()
    }

    private func settleMine(_ fetched: [Photo]?, generation: Int) {
        if let fetched, claimPools(generation) {
            mine = fetched
            mineState = .loaded
        } else if generation == self.generation, mineState == .loading {
            mineState = .failed
        }
        wakePoolWaiters()
    }

    /// 手元の一覧のどちらかに答えが出るまで待つ
    private func nextPoolAnswer() async {
        await withCheckedContinuation { poolWaiters.append($0) }
    }

    private func wakePoolWaiters() {
        let waiters = poolWaiters
        poolWaiters = []
        waiters.forEach { $0.resume() }
    }

    func route(for notification: AppNotification) -> Route? {
        switch destination(for: notification) {
        case .photo(let photo, let fromPublicFeed): return .photo(photo, fromPublicFeed: fromPublicFeed)
        case .user(let id): return .user(id)
        case .shelf: return .shelf
        case .light: return .light
        case .storyReplies(let id): return .storyReplies(id)
        case .comment(let photo, let fromPublicFeed, let commentId):
            return .comment(photo, fromPublicFeed: fromPublicFeed, commentId: commentId)
        case .findPhoto(let photoId, let commentId): return .findPhoto(photoId: photoId, commentId: commentId)
        case .story(let story): return .story(story)
        case .conversation(let id): return .conversation(id)
        case .storyEnded: return .storyEnded
        case .none: return nil
        }
    }

    /// - Returns: 読めたか。**バッジを消してよいかの拠り所**——
    ///   取得に失敗した回にアイコンだけ 0 にすると、タブのバッジは 3 のまま
    ///   アイコンは 0、という食い違いが残る。
    @discardableResult
    /// いまフォローしている人を読む。
    ///
    /// **ID の一覧（`GET /user/following`・最大2000人）で決める。** 以前は名前つきの
    /// 一覧（`/users/{id}/following`）を使っていたが、あちらは**新しい順に50人で切る**
    /// （`follow.ts` の `FOLLOWING_PAGE`）ので、古くからフォローしている相手からの
    /// フォロー通知に「フォローバック」が出ていた
    private func loadFollowing(environment: AppEnvironment, viewerId: String?, era: Int) async {
        guard let me = viewerId, !me.isEmpty else { return }
        guard let ids = try? await environment.social.myFollowingIds() else { return }
        // 人が替わった（`forget`）後に返った前の人の答えは書かない
        guard era == userEra else { return }
        following = Set(ids)
    }

    /// まだ出ているストーリーを読む（返信の行き先・2026-10-16、メンションの行き先・2026-11-30）。
    /// 返信・メンションの行が無ければ読みに行かない。人が替わった後に返った答えは書かない
    private func loadLiveStories(_ items: [AppNotification], environment: AppEnvironment,
                                 viewerId: String?, era: Int) async {
        guard let me = viewerId, !me.isEmpty,
              items.contains(where: { $0.kind == .storyreply || $0.kind == .storymention }) else { return }
        guard let stories = try? await environment.stories.list(), era == userEra else { return }
        liveStoryIds = Self.liveStoryIds(stories, viewerId: me)
        othersLiveStories = Self.othersLiveStories(stories, viewerId: me)
    }

    /// フォローバックを出すか。**フォロー中が分からない間（nil）は出さない**
    nonisolated static func showsFollowBack(to userId: String, following: Set<String>?) -> Bool {
        guard let following else { return false }
        return !following.contains(userId)
    }

    /// フォローバック。**成功したときだけ**印を更新する
    /// （失敗したのにボタンが消えると、フォローできたように見える）。
    /// **失敗は黙らない**——圏外で押して何も起きないと、押せていないのか分からない
    func followBack(_ userId: String, environment: AppEnvironment) async {
        // 送っている間の同じ相手は送らない。別の相手は止めない（行が並んでいる）
        guard followBackSending.insert(userId).inserted else { return }
        defer { followBackSending.remove(userId) }
        followBackErrors[userId] = nil
        // 送っている間に人が替わった（`forget`）ら、答えも失敗も次の人の画面に書かない
        let era = userEra
        do {
            let result = try await environment.social.follow(userId: userId)
            guard era == userEra else { return }
            // 返ってきた状態を使う（自分で決めない）
            if result.following { following?.insert(userId) }
        } catch {
            guard era == userEra else { return }
            followBackErrors[userId] = FollowFailure.message(error, wanted: true)
        }
    }

    /// 読めた1ページを画面の状態に移す。
    ///
    /// - Parameter refreshing: 引っぱって読み直した回か。
    ///
    /// **未読の点は、同じ画面にいる間は前のぶんを保つ（和をとる）。**
    /// 開いた回の最後に既読にするので、行・歯車・アイコンを押して戻った
    /// だけで `.task` が走り直すと、サーバーは `unread=0` を返す。
    /// 入れ替えると、読んでもいないのに点が消える。
    /// 入れ替えるのは**引っぱって読み直したときだけ**（「読んだ」の合図）。
    /// 一覧から消えた行の id は落とす
    /// - Parameter generation: `beginLoad()` の返り値。より新しい読み込みが
    ///   **既に画面に移していたら**何もしない（nil なら世代を見ない）
    /// - Returns: 画面に移したか
    @discardableResult
    func apply(_ page: NotificationService.Page, refreshing: Bool, generation: Int? = nil) -> Bool {
        if let generation {
            guard generation >= appliedGeneration else { return false }
            appliedGeneration = generation
        }
        rows = page.items
        let fresh = NotificationText.unreadIds(page.items, unread: page.unread)
        if refreshing {
            unreadIds = fresh
        } else {
            let present = Set(page.items.map(\.id))
            unreadIds = fresh.union(unreadIds.intersection(present))
        }
        unread = page.unread
        return true
    }

    /// 初めてのいいね・コメントの印を決める（`FirstReaction.resolve`）。見本の入り方（`-JPPreviewFirstReaction`）では
    /// 控えに書かず、見本の行に印を付ける
    func noteFirstReactions(_ items: [AppNotification], viewerId: String?, now: Date = Date(),
                            defaults: UserDefaults = .standard) {
        #if DEBUG
        if PreviewSession.opensFirstReaction {
            if let like = items.first(where: { $0.kind == .like }) {
                firstReactions = [like.id: .like]
            } else {
                firstReactions = [:]
            }
            return
        }
        #endif
        firstReactions = FirstReaction.resolve(rows: items, userId: viewerId, now: now, defaults: defaults)
    }

    /// 手元の一覧を書いてよい回か（より新しい回が書いていたら false）
    func claimPools(_ generation: Int) -> Bool {
        guard generation >= poolsGeneration else { return false }
        poolsGeneration = generation
        return true
    }

    /// 読み込みを1本始める（世代を進める）
    func beginLoad() -> Int {
        generation += 1
        return generation
    }

    /// - Parameter refreshing: 引っぱって読み直した回。**このときだけ**未読の点を
    ///   サーバーの数で入れ替える（`apply` を参照）
    /// - Returns: 読めて、未読を既読にできた（または未読が無かった）か。
    ///   呼び側はこれが true のときだけアイコンの数を消す
    func load(environment: AppEnvironment, viewerId: String?, refreshing: Bool = false) async -> Bool {
        let generation = beginLoad()
        let era = userEra
        let followErrorsBefore = followBackErrors
        isLoading = true
        errorMessage = nil
        defer { if generation == self.generation { isLoading = false } }
        #if DEBUG
        // 画面写真の見本（`-JPPreviewFirstReaction YES`）: サーバーには何も送らず、見本の 3 行を出す
        if PreviewSession.opensFirstReaction {
            let page = Self.previewFirstReactionPage()
            if apply(page, refreshing: refreshing, generation: generation) { noteFirstReactions(page.items, viewerId: viewerId) }
            return false
        }
        #endif
        do {
            // 押し先の引き当てに使う写真の一覧は、お知らせと同時に読み始めるだけ（待たない）
            startPools(environment: environment, generation: generation)
            let page = try await environment.notifications.fetch()
            // 古い読み込みは画面に移さない（既読化も新しい方に任せる）
            guard apply(page, refreshing: refreshing, generation: generation) else { return false }
            followBackErrors = FollowFailure.afterReload(followBackErrors, before: followErrorsBefore,
                                                         sending: followBackSending)
            noteFirstReactions(page.items, viewerId: viewerId)
            // **フォローバックを出すかの判断に要る。** 取れなくても
            // お知らせ自体は出す（ボタンが出ないだけ）
            await loadFollowing(environment: environment, viewerId: viewerId, era: era)
            // ストーリーへの返信の行があるときだけ、自分のストーリーがまだ出ているかを読む（取れなければ押せないまま）
            await loadLiveStories(page.items, environment: environment, viewerId: viewerId, era: era)
            // ⚠️ **取得と既読化のすきまに届いた通知は、一度も未読に見えない。**
            // サーバーの既読化（`api-user/src/notifications.ts` の
            // `readNotifications`）は無条件の `SET unread = :z` なので、
            // fetch のあとに積まれたぶんも既読に数えてしまう。直すにはサーバーが
            // 「読んだ件数」か「最後に見た時刻」を受け取り、その差だけ減らす
            // 必要がある（端末側だけでは直せない）。
            // **開いたときに1回だけ既読にする。** 読めたあとに呼ぶので、
            // 取得に失敗した回でバッジだけ消える事故が起きない
            // 🔴 **人が替わっていたら既読にしない。** 既読化は今のトークンで送るので、
            // 前の人の読み込みの続きが送ると、**次の人のお知らせ**が黙って既読になる
            if page.unread > 0, era == userEra {
                let marked = (try? await environment.notifications.markRead()) != nil
                if marked {
                    NotificationRouter.shared.noteRead(owner: viewerId)
                }
                // 既読化を待つ間に人が替わっていたら、次の人の未読の数を消さない
                if era == userEra { unread = 0 }
                // **既読にできなかった回はアイコンの数を消させない**（呼び側の `clearBadge`）。
                // サーバーとベルは未読のままなので、アイコンだけ 0 に割れる
                // 待つ間に人が替わっていたら、次の人のアイコンの数も消させない
                return marked && era == userEra
            }
            // サーバーの未読がもう 0 だった回も、既読にできた回と同じ合図でベルを 0 にする
            // （閉じたときの数え直しが落ちると、ベルだけ古い数が残った）
            if era == userEra { NotificationRouter.shared.noteRead(owner: viewerId) }
            // 人が替わって既読化を送らなかった回も、次の人のアイコンの数を消させない
            return era == userEra
        } catch {
            // 取り消し・古い読み込みの失敗は出さない（戻ったときに読み直す／新しい方が出す）
            guard generation == self.generation, !Task.isCancelled else { return false }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? Labels.Common.loadFailed
            return false
        }
    }

    #if DEBUG
    /// 画面写真の見本の 3 行（初めてのいいね・コメント・フォロー）。時刻は今から数える
    static func previewFirstReactionPage(now: Date = Date()) -> NotificationService.Page {
        func row(_ type: String, _ name: String, _ id: String, hoursAgo: Double, photo: Bool = true) -> AppNotification {
            let t = ServerDate.string(now.addingTimeInterval(-hoursAgo * 3600))
            let photoField = photo ? ",\"photoId\":\"p1\"" : ""
            let json = "{\"type\":\"\(type)\",\"t\":\"\(t)\",\"byId\":\"\(id)\",\"byName\":\"\(name)\"\(photoField)}"
            return (try? JSONDecoder.api.decode(AppNotification.self, from: Data(json.utf8)))!
        }
        return NotificationService.Page(items: [row("like", "Aki", "u1", hoursAgo: 1),
                                                row("comment", "Mika", "u2", hoursAgo: 3),
                                                row("follow", "Ren", "u3", hoursAgo: 30, photo: false)],
                                        unread: 2)
    }
    #endif
}

extension NotificationsViewModel.Route: BoxedPage {
    /// 行き先の画面。写真は**押した時点の値**で開く
    func page(_ input: NoPageInput) -> some View {
        switch self {
        case .photo(let photo, let fromPublicFeed):
            PhotoDetailView(photo: photo, fromPublicFeed: fromPublicFeed)
        case .comment(let photo, let fromPublicFeed, let commentId):
            PhotoDetailView(photo: photo, fromPublicFeed: fromPublicFeed, focusCommentId: commentId)
        case .findPhoto:
            // **ここへは来ない**: `open` が引き当ててから `.photo` / `.comment` で積む
            EmptyView()
        case .user(let userId):
            UserProfileView(userId: userId)
        case .shelf:
            // 新しいメダル → 自分のバッジの棚（板 15 → Shelf）
            BadgeShelfView(mode: .mine)
        case .light:
            // 光と天気の知らせ（プッシュだけ）→ 行きたい場所の光（板 LightAlert）
            LightForecastView()
        case .storyReplies, .story, .storyEnded:
            // **ここへは来ない**: 返信の一覧はシート、ストーリーは全画面、終わった知らせは短い知らせで出す
            // （`open` が箱に入れない）。`StoryRepliesSheet` は自分の `NavigationStack` を持つので、積むと入れ子になる
            EmptyView()
        case .conversation(let id):
            DMConversationView(conversationId: id)
        }
    }
}
