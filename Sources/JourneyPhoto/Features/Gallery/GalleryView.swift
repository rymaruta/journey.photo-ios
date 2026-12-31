import SwiftUI

struct GalleryView: View {

    // 起動直後の停止の切り分け（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429）: 作られた時刻
    private let perfInit: Void = PerfRecorder.shared.event("GalleryView.init")

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    /// **「見せない」が変わったら読み直すため**に見ている。
    /// この画面はタブの根なので一度出たら生き続け、`.task` は二度と走らない
    /// ——ブロックしても、戻ってくるとその人の写真がまだ並んでいた
    @EnvironmentObject private var hidden: ModerationStore
    /// 電波があるか（電波が無いときは前に見た写真の上に帯・2026-11-12 第2章）
    @EnvironmentObject private var connectivity: Connectivity
    @StateObject private var model = GalleryViewModel()
    /// 自分とフォロー中の人の日常（`GET /feed/daily`・2026-12-31 owner）
    @StateObject private var daily = DailyPages()
    /// 日常を読んだ人
    @State private var dailyOwner: String?
    /// 出ていない間に、旅と日常が入れ替わった
    @State private var movedAway = false
    /// すれちがいの届いた束（板 PassHome・2026-10-16）
    @EnvironmentObject private var pass: PassStore
    /// 開いている束。**出す口はここに置く**（札は `LazyVStack` の中なので）
    @State private var passDeck: PassDeck?
    /// 頼まれて積んでいる画面の箱（すれちがい帳、行った県、旅行プラン、見頃のお知らせの観光スポット、サイトのリンクの先・
    /// 札 #519・#621・#618・#545）。**頼まれるたびに新しい箱にする**（`push`）
    @State private var opened: PageBox<AppPage>?
    /// リンクで開けなかったときの一言（消えた写真・使えない QR など）
    @ToastSender private var toasts
    /// 「新しくなったこと」から頼まれた画面を、シートが閉じきるまで待って積む
    @State private var homeScreenWait: Task<Void, Never>?
    /// すれちがいの「いま」。**時計で待たない**（ロック中に 18 時を越えると古いまま残る）——前面に来た・
    /// 知らせが届いた／押された・画面に戻ったときに入れ直す（2026-10-16 の読み直し）
    @State private var passNow = Date()
    /// 下の札の合図（「ホーム」をもう一度押した、シートを閉じたなど）。**画面ごとには見張らない**——合図は
    /// `.tabRouterHooks` の見えない部品で受ける（2026-12-14 軽量化・札 #899。前は `@ObservedObject` で、
    /// どの合図が増えてもホームの body を全部組み直していた）
    private var tabRouter: TabRouter { TabRouter.shared }
    /// 下のシート（投稿・メニュー）を閉じた回数の写し。輪・上の札・季節の段の読み直しの合図に渡す。
    /// 入れるのは `.tabRouterHooks` だけ（2026-12-14 軽量化・札 #899）
    @State private var closedSheets = HomeClosedSheets(TabRouter.shared)
    /// ストーリーの輪を読み直す合図（引き下げ・前面に戻った）
    /// 引き下げ・「もう一度試す」の読み直しの最中（重ねて走らせない）
    @State private var isRefreshing = false
    @State private var storiesRefresh = 0
    @Environment(\.scenePhase) private var scenePhase
    /// 背面へ行ったか（戻るときは background → inactive → active と段を踏むので、
    /// 直前の値だけでは「背面から戻った」と分からない）
    @State private var wentToBackground = false
    /// 離れていた長さ（3時間以上なら写真も読み直す・`HomeReturn`）
    @State private var away = HomeReturn()
    /// その読み直し。**画面を離れたら止める**（詳細を開いた後に並びを書き換えない・`GalleryViewModel.keepsShownFeed`）
    @State private var staleRefresh: Task<Void, Never>?
    /// 発見フィードを、見ている1枚の次から新しい順にする合図
    @State private var discoverRestarts = 0
    /// いまこの画面が出ているか。**詳細を上に積んでいる間は読み直さない**
    @State private var isOnScreen = false
    /// 出ていない間にブロック／通報があった。戻ってきたときに読み直す
    @State private var needsReload = false
    /// 出ていない間に電波が戻った。戻ってきたときに読み直す（`HomeReconnect`・2026-11-12）
    @State private var reloadAfterReconnect = false
    /// 一度でもこの画面が出たか。**戻ってきた回だけ自分の写真を読み直す**ための印
    /// （初回は `.task(id:)` が読む・`MyPageView` と同じ形）
    @State private var didAppear = false
    /// 描くときに落とす「見せない」の写し。**前面が確定したときだけ取り直す**。
    /// 戻った瞬間、読み直しが終わるまでブロックした人のカードが見えないように
    @State private var dropped = ModerationSnapshot()
    /// 戻るスワイプ途中の `onAppear` で絞り／読み直ししないための印
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    /// いま一覧を読んでいる人。**外側の nil は「まだ一度も決まっていない」**
    /// （内側の nil は未ログイン）。人が替わったのを見分けるのに使う
    @State private var shownViewer: String??
    /// 「いまの季節のスポット」の段の中身（決めるのは上の札 `HomeTopCardView`・#417 ④）
    @State private var seasonShelf: HomeSeasonShelfSlot?
    /// 上の札（`HomeTopCardView`）が見えている上端より上へ流れ切っているか
    @State private var topCardsAway = false
    /// 1本の並び（混ぜる・ブロックを落とす・投稿で束ねる・季節の段の前後に割る）の控え。
    /// 描き直しのたびに計算し直さない——材料か「見せない」が変わったときだけ（`HomeFeedPageMemo`）
    @State private var pageMemo = HomeFeedPageMemo()
    /// 札や段に渡す写真の並び（「見せない」を落とした全件・消した印を落とした自分の写真）の控え。
    /// 描き直すたびに新しい配列を作らない（受け取る札の `==` が同じ並びと分かるように・`HomeShownPhotosMemo`）
    @State private var shownMemo = HomeShownPhotosMemo()
    /// フォロー中の人の新しい写真を、どこまで上に出したか（`FollowingSeenStore`・札 #595）。
    /// **並べる基準は、人が決まったときと引き下げたときにだけ読み直す**（`FollowingBaseline`）——上に出した端から
    /// 覚えた値で並べ直すと、見ている間に上の段が消えて下の写真がずれる
    @State private var followingBaseline = FollowingBaseline()
    private let followingSeenStore = FollowingSeenStore()
    /// 「おすすめの人」でフォローしたあと、並びの頭へ送る合図（上にその人の写真が出る）
    @State private var scrollToTopRequests = 0
    /// ホームの見方（「一覧 | フィード」・頁31・2026-12-16）。最後に見た方で開く（初めてはフィード）。
    /// 人ごとに端末で覚える（`DiscoverFeedMemory`）。読むまでは `nil`（切り替えの前に中身を出さない）
    @State private var homeSide: DiscoverFeedMemory.Side?
    /// 発見フィードを一度でも開いたか（開くまでは作らない。開いた後は一覧と並べて残し、戻っても位置を失わない）
    @State private var discoverBuilt = false
    /// ログインの確認中に押して選んだ見方（確認が終わったら本人の分として覚える・`loadHomeSide`）
    @State private var pickedSideWhileResolving: DiscoverFeedMemory.Side?
    /// フィードを開いたまま「ホーム」をもう一度押した数（次の写真へ送る合図）
    @State private var discoverNextRequests = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// ヘッダーのベル用（タブから外したので、ここから開く）
    var unread: Int = 0
    var onOpenNotifications: () -> Void = {}
    /// 見出しの吹き出しの点（受信箱に未読の会話がある・2026-11-10 札 #505）
    var messagesUnread = false

    // **画面は段に分け、段の頭を型の境目（`viewTypeBoundary`）で切る**（札 #1068。写真の詳細と同じ形）。
    // 修飾子や部品を足すときは、近い段に入れて `ScreenTypeStackTests` の上限（24）を守る

    /// 見方の切り替えと、その下の中身（読み込み中、失敗、圏外、一覧、フィード）の段（いちばん内側）
    private var homeStates: some View {
        VStack(spacing: 0) {
            // 範囲の切り替え（自分／フォロー中／すべて）は整理案 01c（2026-09-26）で、
            // フィードの切り替え（おすすめ／フォロー中／新着）は札 #595（2026-11-13）で外し、1本の並びにした。
            // 2026-12-16（頁31）: その上に「一覧 | フィード」を置いた。一覧は今までのホームのまま。
            // フィードは全画面の縦写真をめくる発見フィード（`DiscoverFeedView`）。自分の写真はマイページが持ち場
            // 切り替えは、読み込み中、失敗、圏外でもいつも同じ所に置く（読み終えたときに画面が跳ねない・2026-12-28）
            if let side = homeSide {
                HomeSideSwitch(side: Binding(get: { side }, set: { chooseSide($0) }), showsDaily: !dailyGroups.isEmpty)
            }
            // 日常を見ている間も、一覧とフィードは下に残す（戻ったときに送った位置を失わない）
            ZStack(alignment: .top) {
                homeContent
                    .viewTypeBoundary()
                    .allowsHitTesting(homeSide != .daily)
                    .accessibilityHidden(homeSide == .daily)
                if homeSide == .daily {
                    dailyFeed
                        .viewTypeBoundary()
                        .background { WebTheme.background.ignoresSafeArea() }
                }
            }
        }
        // 切り替えを上に留める（どの状態の中身が低くても、縦の真ん中へ寄せない）
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// 一覧とフィード（読み込み中、失敗、圏外の形も）
    private var homeContent: some View {
        VStack(spacing: 0) {
            switch model.state {
            case .loading:
                homeLoading.viewTypeBoundary()
            case .failed(let message):
                if connectivity.isOffline {
                    // 2026-11-12 判断（第2章「画面の状態とそろえ」）: **控えが1枚も無いときだけ**中央の状態。
                    // 電波が無いことを先に言う（「読み込めませんでした」だと何が起きたか分からない）
                    // 端末に保存した旅があれば、その下に開く口（最高の案「新しい案」3）
                    ScrollView {
                        HomeOfflineState(isBusy: isRefreshing) { retryHome() }
                        HomeOfflineTrips()
                            .padding(.top, JPSpace.l)
                    }
                } else {
                    ErrorBanner(message: message, isBusy: isRefreshing) {
                        retryHome()
                    }
                    // 残りの高さいっぱいの真ん中に置く（中身の高さだけだと、上の切り替えごと画面の真ん中へ落ちる）
                    .frame(maxHeight: .infinity)
                }
            case .loaded(let photos):
                let _ = PerfRecorder.shared.mark("home.loaded.body")
                // 2026-11-12 判断（第2章・板 v2 Main の「電波なし」）: **電波が無くても一覧は消さない。**
                // 前に見た写真（端末の控え）をそのまま出し、上に帯で知らせる。写真を見るまで 0 回、読み直しは 1 回
                if connectivity.isOffline {
                    HomeOfflineBand(isBusy: isRefreshing) { retryHome() }
                    HomeOfflineTrips()
                }
                // 一覧とフィードは重ねて両方残す（切り替えても、一覧の送った位置とフィードのめくった所を失わない）。
                // フィードは一度開くまで作らない（一覧だけ見る人に並べ替えと読み込みをさせない）
                ZStack {
                    // 🔴 **0枚でも並びごと描く**（ストーリー・上の札・空の知らせの一手を残す）
                    feed(photos)
                        .viewTypeBoundary()
                        .onAppear { PerfRecorder.shared.mark("home.feed.appear") }   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07）
                        // 見方を読むまでは出さない（フィードで開く人に一覧を一瞬見せない）
                        .opacity(homeSide == .list ? 1 : 0)
                        .allowsHitTesting(homeSide == .list)
                        .accessibilityHidden(homeSide != .list)
                    if discoverBuilt {
                        DiscoverFeedView(photos: visibleAllPhotos,
                                         nextRequests: discoverNextRequests,
                                         restarts: discoverRestarts,
                                         onOpenList: { chooseSide(.list) })
                            .opacity(homeSide == .feed ? 1 : 0)
                            .allowsHitTesting(homeSide == .feed)
                            .accessibilityHidden(homeSide != .feed)
                    }
                }
            }
        }
    }

    /// 中身と見出しのバーの段
    private var homePage: some View {
        homeStates
        .viewTypeBoundary()
        .webScreen()
        // **Web のヘッダーと同じ名前を出す。** あちらは全ページ共通で
        // 「Journey Photo」を左上に出している（`app/layout.tsx` の
        // `<header>`・高さ64・`bg-black/60`・下辺 `border-white/10`）。
        // 大見出しで「ギャラリー」と出していたので、開いた瞬間に
        // 別のサイトに見えていた
        .navigationTitle("Journey Photo")
        .navigationBarTitleDisplayMode(.inline)
        // 見出しはどの画面も同じ（ロゴ・探す・お知らせ・メニュー・`AppHeaderItems`）。
        // **地図のアイコンは外した**——下の札に「マップ」があり、
        // 同じ場所への入口が2つあった
        .toolbar { AppHeaderItems(unread: unread, onOpenNotifications: onOpenNotifications, messagesUnread: messagesUnread) }
        // 上の札の「⋯」で旅行プランを消した・ホームに出さないにした知らせと「元に戻す」（2026-11-12・`TripPlanRemovalQueue`）
        .overlay(alignment: .bottom) { TripRemovalBar(queue: TripPlanRemovalQueue.shared) }
        .task {
            // **環境の1つに繋ぎ直してから読む。** 自前のを持ったままだと
            // `setHidden` が届かず、ブロックが一生効かない
            // 「新着」はページで読む（`GET /feed`・2026-10-03）。同じ理由で環境の1つを渡す
            model.use(gallery: environment.gallery, feed: environment.publicFeed)
            PerfRecorder.shared.event("home.load>")   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07 札 #435 / #429）
            await model.load()
            PerfRecorder.shared.event("home.load<")
        }
    }

    /// 読み込み中。読み終えたあとと同じ形の骨組みを出す（0.3 秒より早く読めたら見せない）。
    /// 見方を読むまでは出さない（一覧の骨組みからフィードへ替わらないように）
    @ViewBuilder
    private var homeLoading: some View {
        switch homeSide {
        case .list:
            ScrollView { HomeListBones(showsStories: auth.userId != nil || auth.isResolving, userId: auth.userId) }
                .scrollDisabled(true)
        case .feed:
            DiscoverFeedBones().revealsLate()
        case .daily, nil:
            Color.clear
        }
    }

    /// 読み込みと、タブからの合図の段
    private var homeLoads: some View {
        homePage
        .viewTypeBoundary()
        // **ログイン状態が決まってから範囲を決める**（範囲は選んでいるフィードが決める）。
        // フォロー中の一覧は、その範囲を選ぶ人にだけ要る
        // 「一覧 | フィード」のどちらで開くかは人ごとに覚える（人が替わったら、その人の最後の方で開き直す）
        .task(id: auth.state) { loadHomeSide() }
        .task(id: auth.userId) { await loadDaily() }
        // 日常が1枚も無くなったら、一覧へ戻す
        .onChange(of: dailyGroups.isEmpty) { _, empty in
            if empty, homeSide == .daily { homeSide = .list }
        }
        .background { DailyMoveWatcher { if isOnScreen { applyMoves() } else { movedAway = true } } }
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.homeTopRequests) { _, _ in
                // フィードを見ているときの「ホーム」は次の写真へ（一覧の頭へ戻すのは一覧のときだけ）
                if homeSide == .feed { discoverNextRequests += 1 }
            }
        }
        .task(id: auth.userId) {
            // **取りに行った人で反映する。** 待っている間に人が替わっても、
            // 再開した時点の `auth.userId` で前の人の集合を記録しない
            let userId = auth.userId
            model.expect(viewerId: userId)
            // 人が決まった・替わった → フォロー中の人の写真を上に出した所の基準を読み直す（札 #595）。
            // 2026-12-18 判断（札 #967）: **同じ人のままなら読み直さない。** 詳細から戻ると `.task` が走り直し、
            // ここで覚え（上に出した端から進んでいる）を読み直すと、3件出ていた帯が0件になった。読み直すのは引き下げだけ
            followingBaseline.captureIfViewerChanged(viewer: userId, store: followingSeenStore)
            // **人が替わったら一覧を読み直す**（前の人の限定公開を捨てる）。
            // 初回（`shownViewer` がまだ無い）は上の `.task` が読むので何もしない
            if let previous = shownViewer, previous != userId {
                shownViewer = .some(userId)
                await model.switchViewer(from: previous, to: userId)
            } else {
                shownViewer = .some(userId)
            }
            guard userId != nil else {
                model.use(viewerId: nil, following: [])
                await model.loadMyPhotos(environment.photos, viewerId: nil)
                return
            }
            // **取れなかった回を空の集合にしない**（`followingFailed`）。
            let ticket = model.beginFollowingFetch()
            let following = await fetchFollowing()
            // **待っている間に人が替わったら何も書かない。** 古い回の答えを次の人の
            // `auth.userId` で書くと、後から来る正しい答えを上書きしうる。
            guard auth.userId == userId else { return }
            // 画面を離れて取り消され、**取れなかった**回は何もしない（取り消しは
            // 「取れなかった」ではない——失敗の印を立てない）。取れていれば入れる
            // （取り消しで一律に飛ばすと、`.task` が走り直さなければ人が入らないまま残る）
            if following == nil && Task.isCancelled { return }
            model.use(viewerId: userId, following: following, ticket: ticket)
            // 今週のお題に参加したかの判定に要る（API から読む）
            await model.loadMyPhotos(environment.photos, viewerId: userId)
        }
        .refreshable { await refreshAll() }
        // 電波が戻ったら、押さなくても読み直す（帯の「もう一度」を待たない・2026-11-12 第2章）。
        // 上に詳細を積んでいる・別のタブにいる間は読み直さず**印だけ立て**、戻ってきたとき
        // （`landOnScreen`）に読み直す（`HomeReconnect`）
        .onChange(of: connectivity.isOffline) { _, offline in
            switch HomeReconnect.onConnectivityChange(offline: offline, isOnScreen: isOnScreen) {
            case .reloadNow: reloadAfterReconnect = false; retryHome()
            case .reloadWhenBack: reloadAfterReconnect = true
            case .nothing: break
            }
        }
        // **下の「投稿」を閉じたら自分の写真を読み直す。** 今週のお題の札から投稿しても、
        // シートは `RootView` にあるので `.task(id:)` は走らず、札が「参加する」のまま残った
        //
        // 🔴 **画面に出ている間だけ**（`MyPageView` と同じ）。旅の一冊などを上に積んだまま
        // 読み直すと、札が差し替わって開いている画面ごと閉じる。出ていない回は
        // 戻ってきたとき（`onAppear`）の読み直しが拾う
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.postSheetsClosed) { _, _ in
                guard auth.userId != nil else { return }
                // みんなの写真の並びにも足す（出ていない回は、戻ってきたとき・`showPostedInFeed`）
                model.showPostedInFeed(tabRouter.lastPosted)
                daily.insert(tabRouter.lastPosted)
                guard isOnScreen else { return }
                // 上げた写真は読み直しを待たずに先に足す（索引が遅れて返らないことがある・`PostedPhotos`）
                model.showPosted(tabRouter.lastPosted, viewerId: auth.userId)
                reloadMyPhotos()
            }
        }
        // 閉じた回数の写しを入れる（輪・上の札・季節の段の読み直しの合図。変わったときだけホームを描き直す）
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: HomeClosedSheets(tabRouter), initial: true) { _, closed in
                if closedSheets != closed { closedSheets = closed }
            }
        }
    }

    /// 前面に戻ったときと、写真の取り直しの段
    private var homeSignals: some View {
        homeLoads
        .viewTypeBoundary()
        // **前面に戻ったら輪を読み直す。** 日をまたいで戻っても昨日の輪のまま、
        // フォローしている人の新しいストーリーも出なかった
        // **背面から戻ったときだけ。** コントロールセンター・Face ID・許可の確認から
        // 戻るたび（inactive → active）に読み直すと、読み込み中の輪を取り消して取り直していた
        // 背面で起動された回（通知・位置など）は、最初の値に `onChange` が来ないので
        // ここで印を立てる（前面に来たとき輪を読み直す）
        .onAppear { if scenePhase == .background { wentToBackground = true } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                wentToBackground = true
                away.left()
            }
            if phase == .active { passNow = Date() }
            if phase == .active, wentToBackground {
                wentToBackground = false
                if away.returned(isOnTop: isOnScreen && !ModalProbe.isPresenting(), offline: connectivity.isOffline) {
                    refreshAfterLongAway()   // 輪もこの中で読み直す
                } else {
                    storiesRefresh &+= 1
                }
            }
        }
        // **限定公開の取り口が入れ替わった後にも読み直す。** `auth.userId` の変化と
        // 取り口の入れ替え（`JourneyPhotoApp.applyRestrictedFeed`）の順は決まっておらず、
        // 先に読むと前の人の口の控えを拾いうる。最初の1回（今の回数）は読まない
        .task {
            var isFirst = true
            for await _ in await environment.gallery.restrictedChanges() {
                if isFirst { isFirst = false; continue }
                await model.load()
            }
        }
        // **限定公開の写真の画像が期限切れで割れたら、限定公開だけ取り直して新しい URL をもらう**
        // （2026-10-18・札 #294。`SignedImageExpiry`）。**この画面の写真のときだけ**・15秒に1回まで。
        // `force` なしで読む＝ページ・位置・全件の控えはそのまま（「新着」を1ページ目へ戻さない）
        .task {
            var gate = SignedImageRefetchGate()
            for await url in SignedImageExpiry.signals() {
                if daily.photos?.containsImageURL(url) == true, gate.shouldRefetch(after: url, now: Date()) {
                    await loadDaily(.sameLength)
                    continue
                }
                guard model.showsImage(url), gate.shouldRefetch(after: url, now: Date()) else { continue }
                await environment.gallery.expireRestricted(containing: url)
                await model.load()
            }
        }
    }

    /// 開く画面の段
    private var homeDestinations: some View {
        homeSignals
        .viewTypeBoundary()
        // すれちがいの束（札を押した・夕方の知らせを押した）。「すれちがい帳を開く」は閉じてから帳を積む
        .fullScreenCover(item: $passDeck) { deck in
            PassViewerView(cards: deck.cards, mode: .bundle) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { push(.passBook) }
            }
        }
        .boxedDestination(item: $opened, input: pageInput)
        // 「新しくなったこと」の項目 → ホームに積む（札 #519）。ホームがまだ出ていなかった回は出たときに受け取る
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.homeScreenRequests) { _, _ in openRequestedScreen() }
        }
        .onAppear { openRequestedScreen() }
    }

    var body: some View {
        // UI テストのときだけ: body の評価を数える（`PerfRecorder`・札 #435 / #429。無効なら何もしない）
        let _ = PerfRecorder.shared.bodyHit(.home)
        let _ = PerfChangeLog.note(Self.self)   // なぜ評価し直したか（UI テストのときだけ・札 #594 の下調べ）
        homeDestinations
        .viewTypeBoundary()
        .onChange(of: pass.openRequests) { _, _ in
            passNow = Date()
            openPendingPass()
        }
        .onChange(of: pass.arrivals) { _, _ in passNow = Date() }
        // 知らせを押した回は、届いた券の写真を引けたところで開く（持ち主の名前を引き終えるのは待たない）
        .onChange(of: pass.checkedPhotoIds) { _, _ in openPendingPass() }
        // 届いた束の写真を引く（届いた数・ブロック／通報が変わった・知らせを押したら引き直す）。**引くのは「いま」で**
        .task(id: PassResolveKey(due: pass.deliveredCount(now: passNow),
                                 hidden: hidden.revision, opens: pass.openRequests)) {
            let now = Date()
            if pass.hasDelivered(now: now) {
                await pass.resolve(gallery: environment.gallery, profiles: environment.profiles, scope: .unopened, now: now)
            }
            // 引き終えた（読めなかった回も）。押した合図を残さない。取り消された回は、引き直す次の回が決める
            if !Task.isCancelled { openPendingPass(finished: true) }
        }
        // **ブロック／通報の直後に消す。** 手元に読み終えた配列が残るので、
        // 読み直さないと画面は変わらない。
        //
        // **集合を自分で渡してから読む。** 呼んだ側（`ReportSheet`）は
        // 通報とブロックを挟んでから `setHidden` を呼ぶので、その中断中に
        // 走るとこちらは**古い集合のまま**取ってしまう。
        // 1本にまとめてあるのは、2本だと全件取得が同時に2回走るため
        //
        // 🔴 **詳細を開いている間は読み直さない。** 読み直すと押した元のカードが
        // 一覧から消え、開いている詳細がその場で閉じる（「ブロックしました」も、
        // 通報シートのブロック失敗の文言も見えない）。戻ってきたとき（`onAppear`）に
        // 読み直す。カードの「…」や一覧に付けた通報シートからの回は画面に出ている
        .onChange(of: hidden.revision) { _, _ in
            if isOnScreen {
                dropped = hidden.snapshot
                reloadHidden()
            } else {
                needsReload = true
            }
        }
        .onAppear {
            switch front.appear() {
            case .first:
                landOnScreen(reloadMy: false)
                didAppear = true
            case .returning:
                // スワイプ途中で dropped／読み直しすると押した元が消えて詳細が閉じる
                frontSettle?.cancel()
                frontSettle = Task {
                    try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                    guard !Task.isCancelled, front.confirm() else { return }
                    landOnScreen(reloadMy: true)
                }
            }
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
            isOnScreen = false
            tabRouter.homeRootOnScreen = false
            staleRefresh?.cancel()
            model.leaveScreen()
        }
    }

    /// 積んだ画面に渡す公開写真
    private var pageInput: SpotPageInput {
        SpotPageInput(spots: [], photos: visibleAllPhotos, photosKnown: model.allPhotosKnown)
    }

    /// 頼まれた画面を積む。**いつも新しい箱にする**（2026-12-28）——同じリンクの頁から先の画面へ進んだまま、もう一度
    /// そのリンクを押したとき、前と同じ値を入れ直すだけでは画面が動かず、リンクの頁へ戻らなかった（受信箱と同じ）
    private func push(_ page: AppPage) {
        opened = PageBox(target: page, input: pageInput)
    }

    /// 頼まれた画面を積む。**シート（新しくなったこと・メニュー）が閉じきってから**——閉じる動きの最中に積むと
    /// 黙って無視されることがある（最長 3 秒待つ。過ぎたら積む）
    private func openRequestedScreen() {
        guard tabRouter.pendingHomeScreen != nil else { return }
        homeScreenWait?.cancel()
        homeScreenWait = Task { @MainActor in
            let started = Date()
            repeat {
                try? await Task.sleep(nanoseconds: 300_000_000)
            } while !Task.isCancelled && (ModalProbe.isPresenting() || ModalProbe.isTransitioning())
                && Date().timeIntervalSince(started) < 3
            guard !Task.isCancelled, let screen = tabRouter.takePendingHomeScreen() else { return }
            switch screen {
            case .passBook: push(.passBook)
            case .visitedMap: push(.visitedMap)
            case .tripPlans: push(.tripPlans)
            case .trip(let planId, let back):
                await waitForSignIn()
                guard !Task.isCancelled else { return }
                // ログインしていなければ、ログインを案内する一覧
                push(auth.userId == nil ? .tripPlans : .trip(TripPageTarget(planId: planId, back: back)))
            case .officialSpot(let slug):
                // 索引から引く（60秒の控えがあればそれ）。**引けなければ「行きたい場所」へ**
                // （圏外・消えたスポットで、押しても何も起きないに落とさない）
                let found = await environment.spots.lookUp { $0.slug == slug }
                guard !Task.isCancelled else { return }
                if case .found(let spot, let index) = found {
                    push(.spot(RequestedSpot(spot: spot, spots: index)))
                } else {
                    tabRouter.openMyPage(.saved(.places))
                }
            case .siteLink(let link):
                await openSiteLink(link)
            }
        }
    }

    /// サイトのリンクで開いた頁をアプリの画面で開く（札 #545 の第2段・2026-12-16）。**開けないときは一言を出す**
    /// （リンクを押したのに、ホームが出ただけで何も起きない、にしない）
    private func openSiteLink(_ link: SiteLink) async {
        await waitForSignIn()
        guard !Task.isCancelled else { return }
        let found = await SiteLinkFinder.find(link, environment: environment, me: auth.userId, hiding: hidden.snapshot,
                                              offline: connectivity.isOffline)
        guard !Task.isCancelled else { return }
        switch found {
        // 自分の頁ならマイページへ（人の頁の形で自分を出さない）
        case .target(.person(let userId)) where userId == auth.userId: tabRouter.openMyPage()
        case .target(let hit): push(AppPage(hit))
        case .gone(let text): toasts.show(text, kind: .failure)
        case .failed(let text): showRetry(text, link: link)
        }
    }

    /// 冷えた起動では、ログインの確認が終わってから開く（2026-12-22）。確認中は自分が誰か分からず、
    /// 自分の非公開の写真が「見つからない」になり、自分の頁が人の頁の形で開いていた。長くても10秒で進む
    private func waitForSignIn() async {
        let asked = Date()
        while !Task.isCancelled, auth.isResolving, Date().timeIntervalSince(asked) < 10 {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// 読めなかった（圏外など）。「もう一度」で同じリンクを開き直す
    private func showRetry(_ text: String, link: SiteLink) {
        toasts.show(text, kind: .failure, actionTitle: Labels.Common.retry,
                    action: { TabRouter.shared.openOnHome(.siteLink(link)) })
    }

    /// 知らせを押した分の束を開く。開くか、写真を引けるまで待つかは `PassOpenDecision`
    private func openPendingPass(finished: Bool = false) {
        // 冷えた起動で、まだ誰の帳か決まっていない間は待つ
        guard pass.hasPendingOpen, passDeck == nil, pass.userId != nil else { return }
        let now = Date()
        let cards = passCards(now: now)
        switch PassOpenDecision.decide(showable: cards.count, hasUnopened: pass.hasUnopened(now: now),
                                       hasUnchecked: pass.hasUnchecked(now: now), finished: finished) {
        case .wait: return
        case .open: passDeck = PassDeck(cards: cards)
        case .giveUp: break
        }
        _ = pass.takePendingOpen()
    }

    /// 届いた束のうち、まだ開いていない分（ブロック・通報を落とす）
    private func passCards(now: Date) -> [PassCardContent] {
        pass.contents(pass.unopened(hiding: hidden.snapshot, now: now), book: pass.book(hiding: hidden.snapshot, now: now))
    }

    /// 前面確定後: 写し・印・必要なら読み直し
    private func landOnScreen(reloadMy: Bool) {
        isOnScreen = true
        tabRouter.homeRootOnScreen = true
        passNow = Date()
        openPendingPass()
        // 印は同期で立て（`markOnScreen`）、詳細を開いていた間に届いた「新着」の続きだけ
        // 後から足す（`GalleryViewModel.pageWrite`）
        model.markOnScreen()
        Task { await model.applyPendingPages() }
        dropped = hidden.snapshot
        if movedAway { applyMoves() }
        // **戻ってきたら毎回自分の写真を読み直す**（`MyPageView` と同じ形）。
        // 合図が来ない変わり方がある——すでに「消した」印の付いた写真を消した・
        // 下書きを公開にした（`hidden.revision` が進まない）。
        // `reloadHidden` は自分の写真も読むので、その回は二重に取りに行かない
        // 長く離れて戻ったときに別のタブ・詳細を開いていた回は、ここで読み直す（`HomeReturn`・自分の写真もこの中で読む）
        let staleOnLanding = away.refreshesOnLanding(offline: connectivity.isOffline)
        if needsReload {
            reloadHidden()
        } else if reloadMy, !staleOnLanding {
            reloadMyPhotos()
        }
        if staleOnLanding {
            reloadAfterReconnect = false
            refreshAfterLongAway()
        }
        // 出ていない間に電波が戻った（2026-11-12 第2章・`HomeReconnect`）。前に見た写真の帯を残さない
        if HomeReconnect.reloadOnLanding(pending: reloadAfterReconnect, offline: connectivity.isOffline) {
            reloadAfterReconnect = false
            retryHome()
        }
    }

    /// 日常の読み方。`sameLength` は、並んでいる所まで読み直す（入れ替えた、写真の URL の期限が切れた）
    private enum DailyRead { case ifNeeded, sameLength, fromTop }

    /// 日常を読む。詳細から戻っただけでは読み直さない（送った所を失わない）
    private func loadDaily(_ how: DailyRead = .ifNeeded) async {
        guard let userId = auth.userId else {
            daily.clear()
            dailyOwner = nil
            return
        }
        guard how != .ifNeeded || dailyOwner != userId || daily.photos == nil else { return }
        if dailyOwner != userId { daily.clear() }
        dailyOwner = userId
        let service = environment.daily
        switch await daily.load(keepingPages: how == .sameLength, { try await service.home(cursor: $0) }) {
        case .read: DailyAvailability.shared.note(nil)
        case .failed(let error):
            DailyAvailability.shared.note(error)
            // 一時の失敗で1枚も読めていなければ、次にホームへ戻ったときに読み直す（口の無いサーバーには聞き直さない）
            if daily.photos?.isEmpty == true, TrunkAvailabilityRule.decide(error) == nil { dailyOwner = nil }
        case .dropped: break
        }
    }

    /// 旅と日常が入れ替わった。日常と一覧の両方を並べ直す
    private func applyMoves() {
        movedAway = false
        daily.dropMoved()
        reloadHidden()
        Task { await loadDaily(.sameLength) }
    }

    /// 日常の並び（投稿ごとに束ねる。頁の境をまたぐ投稿は、続きが届くまで出さない）
    private var dailyGroups: [PhotoGroups.Group] {
        PhotoGroups.group(PhotoGroups.holdingBackTrailingGroup(dropped.visible(daily.photos ?? []), hasMore: daily.hasMore))
    }

    /// 「日常」の中身。一覧と同じ並べ方で、日常だけ
    private var dailyFeed: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 0).id(Self.dailyTopID)
                HomeMosaic(groups: dailyGroups, footer: AnyView(DailyMoreRow(pages: daily, asksOnAppear: true)),
                           footerState: HomeFeedFooterState(hasMorePages: daily.hasMore, pageFailed: daily.moreFailed,
                                                            isLoadingPage: daily.isLoadingMore, loadedPageCount: daily.pageCount))
                    .equatable()
            }
            .padding(.top, JPSpace.xs)
            .padding(.bottom, 24)
        }
        .accessibilityIdentifier("home.daily")
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.homeTopRequests) { _, _ in
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(Self.dailyTopID, anchor: .top) }
            }
        }
        }
    }

    private func reloadMyPhotos() {
        guard let userId = auth.userId else { return }
        Task { await model.loadMyPhotos(environment.photos, viewerId: userId) }
    }

    private func reloadHidden() {
        needsReload = false
        Task {
            await environment.gallery.setHidden(hidden.snapshot)
            await model.load()
        }
        // 自分の写真も読み直す。消した・非公開にした写真の札（1年前・旅の一冊・今週のお題）が
        // 残り、押すと 404 だった（写真を消す・非公開にすると `revision` が進む）。
        // 書いた直後はサーバーの索引が古い答えを返しうるので、その回は次に読み直すまで
        // 札に残りうる（印で絞る形は回帰が出たのでやめた。2026-09-30 判断）
        reloadMyPhotos()
    }

    /// 選ばれた写真の横並び（カテゴリごと・Web の `FeaturedSections`）。1本の並びの 2. の頭に置く。
    /// 1.（フォロー中の人の新しい写真）に出した写真は落とす（同じ写真を2回出さない）
    private func featuredGroups(excluding shown: Set<String>) -> [FeaturedGroups.Group] {
        model.featured.compactMap { group in
            let photos = dropped.visible(group.photos).filter { !shown.contains($0.id) }
            return photos.isEmpty ? nil : FeaturedGroups.Group(id: group.id, label: group.label, photos: photos)
        }
    }

    @ViewBuilder
    private func featuredSections(_ groups: [FeaturedGroups.Group]) -> some View {
        ForEach(groups) { group in
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // v2（Search の板の節の見出しと同じ型）: 眉（真鍮＋消える線）→ 明朝 22 → 右に「すべて ›」
                JPSectionHeading(eyebrow: L("ピックアップ", "PICKS"), spoken: L("ピックアップ", "Picks"), title: group.label) {
                    NavigationLink {
                        TagPhotosView(kind: .category(group.id))
                    } label: {
                        MoreLink(text: Labels.Common.seeAll)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, JPSpace.gutter)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: WebTheme.gridSpacing) {
                        ForEach(group.photos) { photo in
                            PhotoZoomLink(photo: photo, corner: PhotoTile.corner) {
                                PhotoDetailView(photo: photo, context: group.photos)
                            } label: {
                                PhotoTile(photo: photo)
                                    .frame(width: PhotoStrip.width(photo.aspectRatio, height: PhotoStrip.homeHeight),
                                           height: PhotoStrip.homeHeight)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, JPSpace.gutter)
                    // 押した札から写真の詳細が広がる（`PhotoZoom`）
                    .photoZoomScope(group.photos)
                }
                .viewTypeBoundary()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.featured")
            .viewTypeBoundary()
        }
    }

    /// UI テストのときだけ、1本の並びの数を見えない要素（`home.feed.probe`）に出す（`PreviewSession.feedProbe`）。
    /// 読んだページの数・上の段の数・並びの数・続きの目印があるか・新着の最初の札が上から何枚目か（無ければ -1）・
    /// 新着でいちばん新しい「自分以外の人」の写真の札が上から何枚目か（`newestOther`・無ければ -1）・中身の上端（`top`）
    private func feedProbeText(_ rows: HomeFeedPageMemo.Rows, latest: [Photo], top: CGFloat) -> String {
        "pages=\(model.loadedPageCount) following=\(rows.following.count) main=\(rows.lead.count + rows.rest.count)"
            + " more=\(rows.truncated || model.hasMorePages) firstLatest=\(rows.firstLatestTile ?? -1)"
            + " newestOther=\(HomeFeedPageMemo.newestOtherTile(rows, latest: latest, viewerId: auth.userId) ?? -1)"
            + " newestOtherId=\(HomeFeedPageMemo.newestOtherPhotoId(rows, latest: latest, viewerId: auth.userId) ?? "-")"
            + " top=\(String(format: "%.2f", Double(top))) topCardsAway=\(topCardsAway)"
            + " " + HomeFeedPageMemo.freshProbe(rows, now: model.freshClock)
    }

    /// UI テストのときだけ: 中身の上端（`FeedTopProbe`）。
    ///
    /// 2026-11-24 判断（札 #594）: **ホームの `@State` に持たない。** 送るたびに書くので、Mac run 1779 の「ホームを速く送る」の段で
    /// ホームの body が 275 回（`chg.GalleryView.__feedProbeTop` 270 回）・マスが 5,521 回評価し直され、利用者の端末では起きない重さを
    /// 測っていた。入れ物は見張らない `@State`（`ObservableObject` でも `@StateObject` にしない＝ホームは描き直さない）に置き、
    /// 見えない要素（`FeedProbeLabel`）だけがそれを見張る
    @State private var feedProbeTop = FeedTopValue()

    /// ホームは**板 01c の写真の並び**（`HomeMosaic`・2026-09-26）。
    /// 集約ページ（タグ・色・機材）は `PhotoGrid`（端から端まで）。
    ///
    /// **2026-11-13（札 #595・owner 決定）: 「おすすめ・フォロー中・新着」の切り替えをやめ、タブの無い1本の並びにした。**
    /// 上から、フォロー中の人の新しい写真 → 選ばれた写真の横並び → 選ばれた写真・いいね順に新着を混ぜた並び
    /// （ひと回りの後ろに季節の撮影スポットの段）。並べ方は `HomeFeed.arrange`（純粋な関数）。
    /// 切り替えの札・留まる札の行・横に払う入れ物（`ProfileTabBar`・`ProfileTabPager`）はホームから外した
    /// （マイページ・人のページは今までどおり）
    private func feed(_ photos: [Photo]) -> some View {
        let fresh = followingFresh
        // 札に渡す並びは body で1回だけ取る（控えから同じ配列が返る・2026-12-14 軽量化・札 #899）
        let visibleAll = visibleAllPhotos
        let ownPhotos = ownPhotosShown
        let featured = featuredGroups(excluding: Set(fresh.map(\.id)))
        let rows = pageMemo.rows(HomeFeedPageMemo.Input(
            following: fresh, recommended: model.recommendedPhotos, latest: photos,
            latestHasMore: model.hasMorePages, excluding: Set(featured.flatMap { $0.photos.map(\.id) }),
            now: model.freshClock),
            hidden: dropped)
        return ScrollViewReader { proxy in
        ScrollView {
            // 「ホーム」をもう一度押したときに戻る先（高さ0の目印）は、**上の余白（8）の外**、中身のいちばん上に置く。
            // 2026-11-14 判断（Mac の回 1239・`testScrollsHomeSingleFeed`）: 目印を余白の内側に置いていたので、
            // `scrollTo(.top)` が余白の 8 を見えている上端より上へ送り、開いたときより写真が 8 上で止まっていた
            // （開いたとき 406.33 → 押した後 398.33。差は余白の 8 と同じ）
            VStack(spacing: 0) {
            Color.clear.frame(height: 0).id(Self.feedTopID)
            VStack(spacing: Self.feedSpacing) {
                // **ストーリーはホームの一番上**（モック1）。
                // 2026-09-20 に Web がトップから外してマイページへ移したが、
                // アプリの提案図では**ホームに戻っている**ので合わせる
                // ——「いま誰が旅に出ているか」は開いた瞬間に見たいもの
                // 投稿シートを閉じたとき・引き下げ更新・前面に戻ったときに読み直す
                // （どちらの数も増える一方なので、和は必ず変わる）
                // **すれちがいの届いた束**（板 PassHome: 見出しのすぐ下・「ここから下はいつものホーム」）。
                // 届いた束をまだ開いていないときだけ出る（`PassHomeSlot`）
                // 「新しくなったこと」の小さな印（札 #628・2026-11-22 判断: 起動のシートをやめ、押した人だけ読む）。
                // 読む版が無ければ何も描かない（段の間も足さない）
                WhatsNewHomeBadge()
                let passBundle = passCards(now: passNow)
                PassHomeSlot(cards: passBundle, now: passNow) { passDeck = PassDeck(cards: passBundle) }
                StoriesRow(reloadToken: closedSheets.posts &+ storiesRefresh, myPhotos: postedPhotosShown)
                // **今週のお題**（札 #537 案2・前は今日のテーマ）。通信はしない——日付から決まる。
                // 整理案 01c で1枚目の写真の後ろの細い帯にしたが、owner の
                // 「前の方が好きだった」で先頭の大きな札に戻した（2026-09-26）
                // 背景の写真もブロック／通報を落とした並びから（読み直しが終わるまで
                // ブロックした人の写真が札の背景に出ていた）
                // 2026-09-27: 上段は「開く場面ごとに1枚」（出発・旅の最中・一冊・1年前）
                // 2026-09-28: 当たる札と今日のテーマを**横にめくる並び**に（owner「両方欲しい」）
                // 自分の写真は**消した印だけ**落とす（`dropped.deleted`・2026-10-12 判断）。
                // 全部の `gone`（非公開含む）で絞ると、Web で公開に戻した写真がこの端末でだけ
                // 最大7日 札から消える（2026-09-30 の回帰）。消した id は使い回されないので安全。
                // 非公開にしただけ・サーバー索引が古い回は、読み直しが返るまで札に残りうる（従来どおり）
                // 行きたい場所の近くにいるときだけ、一番上に出る札（案7「着いたら開く」・板 15h）。
                // 位置は尋ねない（許可済みの人だけ）。出ないときは何も描かない
                HomeNearbyWishCard(photos: visibleAll)
                HomeTopCardView(themePhotos: visibleAll,
                                myPhotos: ownPhotos, postedPhotos: postedPhotosShown,
                                // 札の1枚目を人で替える（2026-11-12・`HomeTopCard.Audience`）。読めるまでは常連の並び
                                myPhotosKnown: auth.userId != nil && model.myPhotosOwner == auth.userId,
                                reloadToken: storiesRefresh &+ closedSheets.menus,
                                seasonShelf: $seasonShelf,
                                // 友達が行きたい場所で撮った札（札 #710 の案9）: 公開の一覧とフォローしている人
                                friendPhotos: visibleAll,
                                followingIds: model.followingIds,
                                // 写真の無い観光スポットへの誘いが数える一覧（ブロックで絞る前・読めたときだけ誘う・2026-11-29）
                                inviteCensus: .init(photos: model.allPhotosForTheme, known: model.allPhotosKnown),
                                scrolledAway: topCardsAway)
                    // ホームが描き直されただけでは、札を描き直さない（`HomeTopCardView` の `==`・2026-11-28 判断）
                    .equatable()
                    // 上の札が見えている上端より上へ流れ切ったか（`HomeTopCardView.scrolledAway`・#426）。
                    // 札の差し替え（今日の一問・旅行プラン・日替わり）を戻るまで後回しにし、深く送っている間に
                    // 札の高さが変わって下の写真がずれないようにする
                    .onGeometryChange(for: Bool.self) { proxy in
                        proxy.frame(in: .scrollView).maxY < 0
                    } action: { away in
                        topCardsAway = away
                    }
                feedSection(rows, featured: featured)
            }
            .padding(.top, 8)
            // 最後のカードがタブバーに掛からないようにする
            .padding(.bottom, 24)
            }
            .viewTypeBoundary()
            // UI テストのときだけ: 中身の上端（送りの枠での位置）を数に出す（開いたときと「ホーム」を押した後を比べる）
            .modifier(FeedTopProbe { [feedProbeTop] top in if top != feedProbeTop.top { feedProbeTop.top = top } })
        }
        // 送る人の列（読み上げの「送る」）が開いている間は縦の送りを止める（2026-11-12 札 #543・`PhotoLift`）
        .modifier(PhotoLiftScrollLock(center: PhotoLiftCenter.shared))
        // UI テストのときだけ: 1本の並びの数を見えない要素に出す（`PreviewSession.feedProbe`）
        .overlay(alignment: .bottomTrailing) {
            if PreviewSession.feedProbe {
                FeedProbeLabel(value: feedProbeTop) { top in feedProbeText(rows, latest: photos, top: top) }
            }
        }
        // **ホームを開いたまま「ホーム」をもう一度押したら一番上へ**
        // （`TabRouter.homeTopRequests`）。「おすすめの人」でフォローした後も頭へ（上にその人の写真が出る）
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.homeTopRequests) { _, _ in scrollToFeedTop(proxy) }
        }
        .onChange(of: scrollToTopRequests) { _, _ in scrollToFeedTop(proxy) }
        // 1. の候補が変わった・画面の頭へ戻った → 頭にいれば（またはまだ決めていなければ）上に出す分を決め直す。
        // 下へ送っている間は控えのまま（上に写真が現れても増えても、下の写真がずれない）
        .onChange(of: FollowingSettleKey(candidates: followingCandidates.map(\.id), atHead: !topCardsAway),
                  initial: true) { _, key in
            followingBaseline.settle(candidates: key.candidates, atHead: key.atHead)
        }
        // 1. を出した（頭で新しく足した分も）→ 上に出した所を覚える（次に並べ直すときは、それより新しい分だけを上に出す）
        .onChange(of: rows.following.map(\.id), initial: true) { _, shown in
            guard !shown.isEmpty else { return }
            markFollowingShown(fresh)
        }
        }
    }

    private static let feedTopID = "home-feed-top"
    private static let dailyTopID = "home-daily-top"

    /// 「一覧 | フィード」のどちらで開くかを読む（UI テストは既定で一覧。`PreviewSession.homeSide`）。
    /// ログインの確認中は、この端末で最後に見ていた方で開いておき、確認が終わったら本人の見方にする
    private func loadHomeSide() {
        // 詳細から戻ると走り直す。日常を見ていた人を、覚えている見方へ動かさない
        if homeSide == .daily, dailyOwner == auth.userId { return }
        let memory = DiscoverFeedMemory()
        let side: DiscoverFeedMemory.Side
        if let fixed = PreviewSession.homeSide {
            side = fixed
        } else if auth.isResolving {
            side = memory.lastSide
        } else {
            // 確認中に押して選んだ分は、本人の選んだこととして残す
            if let picked = pickedSideWhileResolving { memory.setSide(picked, for: auth.userId) }
            pickedSideWhileResolving = nil
            side = memory.side(for: auth.userId)
            memory.noteLastSide(side)
        }
        homeSide = side
        if side == .feed { discoverBuilt = true }
    }

    /// 「一覧 | フィード」を切り替える（すぐに覚える。次に開くときもこちら）
    private func chooseSide(_ side: DiscoverFeedMemory.Side) {
        guard side != homeSide else { return }
        if side == .feed { discoverBuilt = true }
        if reduceMotion {
            homeSide = side
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { homeSide = side }
        }
        // 日常は覚えない（次に開くと、ふだんの見方に戻る）
        guard PreviewSession.homeSide == nil, side != .daily else { return }
        DiscoverFeedMemory().noteLastSide(side)
        if auth.isResolving {
            pickedSideWhileResolving = side
        } else {
            DiscoverFeedMemory().setSide(side, for: auth.userId)
        }
    }

    /// 公開の全件から、ブロック・通報・消した写真を落とした並び（今週のお題・近くの札・季節の段・観光スポットの頁）。
    /// 材料と「見せない」の写しが同じなら、前と同じ配列を返す（`HomeShownPhotosMemo`）
    private var visibleAllPhotos: [Photo] {
        shownMemo.visible(model.allPhotosForTheme, hiding: dropped)
    }

    /// 自分の写真から**消した印だけ**を落とした並び（`dropped.deleted`・2026-10-12 判断）。
    /// 全部の `gone`（非公開を含む）で絞ると、Web で公開に戻した写真がこの端末でだけ最大7日 札から消える
    private var ownPhotosShown: [Photo] {
        shownMemo.own(model.myPhotos, droppingDeleted: dropped.deleted)
    }

    /// 載せた写真（旅と日常）。端末の写真の「投稿済み」の見分けに使う
    private var postedPhotosShown: [Photo] {
        shownMemo.posted(model.postedPhotos, droppingDeleted: dropped.deleted)
    }

    /// 並びの頭へ送る（「ホーム」をもう一度押した・「おすすめの人」でフォローした）
    private func scrollToFeedTop(_ proxy: ScrollViewProxy) {
        // フィードを見ている間は一覧を動かさない（「ホーム」はフィードの次の写真へ送る）
        guard homeSide == .list else { return }
        withAnimation(.easeOut(duration: 0.3)) {
            proxy.scrollTo(Self.feedTopID, anchor: .top)
        }
    }

    /// 1. の候補（`HomeFeed.followingFresh`）。基準（覚え・新しくフォローした人）は画面が持つ（`followingBaseline`）
    private var followingCandidates: [Photo] {
        guard let userId = auth.userId, followingBaseline.viewer == userId else { return [] }
        return model.followingFresh(viewerId: userId, seen: followingBaseline.seen,
                                    alwaysNew: followingBaseline.followees, hiding: dropped)
    }

    /// 1. の段に出す写真。**控え（上に出した id）にある分だけ**——見ている間に上に写真が現れたり増えたりして
    /// 下がずれないように（`FollowingBaseline.visible`）
    private var followingFresh: [Photo] {
        followingBaseline.visible(followingCandidates)
    }

    /// 上に出した写真の、いちばん新しい投稿日を覚える（並べる基準 `followingBaseline` は替えない）
    private func markFollowingShown(_ shown: [Photo]) {
        guard let userId = auth.userId, let newest = shown.compactMap(\.createdAt).max() else { return }
        followingSeenStore.mark(newest, for: userId)
    }

    /// 並びの段の間（以前の一覧の `LazyVStack` の間と同じ 24）
    nonisolated static let feedSpacing: CGFloat = 24

    /// 1本の並びの中身。
    ///
    /// - 1. フォロー中の人の新しい写真: 眉「FOLLOWING」（真鍮・黒地）＋明朝の題の節。無い日は節ごと出さない
    /// - 2. の頭に選ばれた写真の横並び（PICKS）
    /// - 2.・3. を混ぜた写真の並び（`HomeMosaic`）。**はじめの3段（大 → 2枚 → 大）の後ろに季節の撮影スポットの段**
    ///   （#417 ④・`HomeFeed.splitForSeasonShelf`）。段の有無で枝を替えない（段の中身は後から届くので、
    ///   替えると一覧が作り直され、ちらつき・開いた詳細の元の札が作り直される）
    /// - フォローが0人のログイン中の人には、ひと回りと季節の段の後ろに「おすすめの人」（1.1.83・資料④）
    /// - 読めた新着を使い切ったら並びを切り、最後の段に続きを読む目印（`pageFooter`）
    ///
    /// 2026-11-13 判断（#595）: フォロー一覧を読めなかった回（`followingFailed`）は、1. の段を出さないだけにする。
    /// 前は「フォロー中」の札の中で「フォロー中の人を読み込めませんでした」を出していたが、1本の並びでは 2.・3. は
    /// 読めているので、ホームの上に失敗の帯を出すと写真より先に読むものが増える。引き下げで読み直す。
    /// 「おすすめの人」も、読めなかった回には出さない（フォローしている人に「まず、写真の好きな人を」と言わない）
    @ViewBuilder
    private func feedSection(_ rows: HomeFeedPageMemo.Rows, featured: [FeaturedGroups.Group]) -> some View {
        // はじめての投稿の印（札 #537 案1・`HomeFreshMix.firstPostPhotoIds`）。元は公開の全件。
        // 印は並びの位置を変えないので、時が替わったら外す（控えは1時間ごとに数え直す）
        let firstPosts = model.firstPostIds()
        if !rows.following.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // 眉は真鍮（黒地の上の合図）・題は明朝（板の節の見出し・PICKS と同じ型）
                JPSectionHeading(eyebrow: L("フォロー中", "FOLLOWING"), spoken: L("フォロー中", "Following"),
                                 title: L("フォロー中の人の新しい写真", "New from people you follow"))
                    .padding(.horizontal, JPSpace.gutter)
                HomeMosaic(groups: rows.following, firstPostIds: firstPosts)
                    // ホームが描き直されただけでは、並びを描き直さない（`HomeMosaic` の `==`・2026-12-14 軽量化・札 #899）
                    .equatable()
                // 2026-11-25 判断（人間工学の確かめ 観点15・Artifact「人間工学アーティファクト」の B）: 新しい写真の終わりに1行。
                // 前は区切りなくほかの写真が続き、どこで見終わったか分からなかった。読むだけで、押す回数は増えない。
                // この段は新しい写真がある日だけ出て、読み込み中（`.loading` の骨格）には並びごと描かないので、そのときは出ない
                HomeFollowingEndNote()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.following")
            .viewTypeBoundary()
        }
        featuredSections(featured)
        let isEmpty = rows.lead.isEmpty && rows.rest.isEmpty
        // **続きがある間は「まだありません」と言わない**（読んだ範囲がブロックで全部落ちた・
        // 続きを読んでいる最中）。下の目印が次を読む
        if isEmpty && rows.following.isEmpty && featured.isEmpty && !model.hasMorePages {
            feedEmptyState
        }
        HomeMosaic(groups: rows.lead, footer: rows.rest.isEmpty ? footer(rows) : nil,
                   footerState: rows.rest.isEmpty ? footerState(rows) : nil, firstPostIds: firstPosts)
            .equatable()
        // 写真が0枚の日は段を出さない——空の知らせのすぐ下に作例の段が並ぶと、空なのか分からなくなる
        if !isEmpty, let seasonShelf {
            HomeSpotShelfView(shelf: seasonShelf.shelf, spots: seasonShelf.spots,
                              photos: visibleAllPhotos, photosKnown: model.allPhotosKnown,
                              reloadToken: storiesRefresh &+ closedSheets.menus)
                // 板: 段の上 12＋写真の隙間 4・下 8＋4（一覧の段の間 24 から詰める）
                .padding(.top, Self.seasonShelfTopTrim)
                .padding(.bottom, Self.seasonShelfBottomTrim)
        }
        if !isEmpty, let userId = auth.userId, model.following(for: userId).isEmpty,
           !model.followingFailed, !suggestedPeople(userId).isEmpty {
            // 資料「SNS をもっと SNS に」④（1.1.83）: 写真のある人をその場に並べる（フォローまで 1回）。
            // 2026-11-13（#595）: 「フォロー中」の札が無くなったので、誰もフォローしていない人の並びの中に置く。
            // 写真が主役なので、ひと回り（1画面目）と季節の段の後ろ
            HomeSuggestedPeopleView(people: suggestedPeople(userId)) { followed in
                Task { await showFollowingAfterSuggested(followed, userId: userId) }
            }
        }
        if SignUpBenefit.showsOnHome(userId: auth.userId, isResolving: auth.isResolving, feedIsEmpty: isEmpty) {
            // 札 #618 の案1（2026-11-15 判断・案C）: ログインしていない人に「登録するとできること」の札4枚を1回だけ。
            // ひと回り（1画面目）と季節の段の後ろ（写真が主役）。押した先は今のログイン画面（`SignInSheet`）のまま。
            // 絵の地は、この後ろに並ぶ写真から（同じ写真を上の段と続けて見せない）
            HomeSignUpBenefitsView(photos: Array((rows.rest.isEmpty ? rows.lead : rows.rest)
                .map(\.cover).prefix(HomeSignUpBenefitsLayout.photoCount)))
        }
        if !rows.rest.isEmpty {
            HomeMosaic(groups: rows.rest, footer: footer(rows),
                       footerState: footerState(rows), firstPostIds: firstPosts)
                .equatable()
        }
    }

    /// 続きを読む目印。並びの遅れて作る段（`HomeMosaic` の `LazyVStack`）の最後に置く——普通の並びに置くと、
    /// 画面の外でも `onAppear` がすぐ走り、送らなくても全部のページを読んでいた（#426 確かめ役）
    private func footer(_ rows: HomeFeedPageMemo.Rows) -> AnyView? {
        rows.truncated || model.hasMorePages ? AnyView(pageFooter) : nil
    }

    /// 続きを読む目印が描く値（`footer(rows)` を置く回だけ nil 以外）。`HomeMosaic` の `==` はこれを比べる
    /// （`AnyView` は比べられないので、目印の中身を決める値をここに全部入れる・2026-12-14 軽量化・札 #899）
    private func footerState(_ rows: HomeFeedPageMemo.Rows) -> HomeFeedFooterState? {
        guard rows.truncated || model.hasMorePages else { return nil }
        return HomeFeedFooterState(hasMorePages: model.hasMorePages, pageFailed: model.pageFailed,
                                   isLoadingPage: model.isLoadingPage, loadedPageCount: model.loadedPageCount)
    }

    /// 季節の段の上下を、一覧の段の間（24）から板の間（上 16・下 12）へ詰める量
    nonisolated static let seasonShelfTopTrim: CGFloat = -8
    nonisolated static let seasonShelfBottomTrim: CGFloat = -12

    /// 続き（`GET /feed`・2026-10-03）。**下まで送ったら次のページを読む**。
    ///
    /// `LazyVStack` の最後の子なので、ここが作られる＝下まで来た。読んだページの数で
    /// 作り直す（`id`）——短いページで目印が画面に残ったままでも次を頼むため。
    /// 重ねて頼まないのはモデル側（`isLoadingPage`）。読めなかったら「もう一度試す」
    @ViewBuilder
    private var pageFooter: some View {
        if model.hasMorePages {
            Group {
                if model.pageFailed {
                    RetryButton(isBusy: model.isLoadingPage) {
                        Task { await model.loadNextPage() }
                    }
                } else {
                    ProgressView()
                        .onAppear { Task { await model.loadNextPage() } }
                }
            }
            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
            .id(model.loadedPageCount)
        }
    }

    /// 0枚のとき。**v2（2026-10-14・Components 06）**: 共通の `EmptyState`（明朝 20 の見出し → 15 の text-2 → 一手）。
    /// 一手は `EmptyState` の主ボタン（写真の無い所＝真鍮の塗り＋墨・CLAUDE.md の owner の好み）
    private var feedEmptyState: some View {
        EmptyState(title: nil, message: Labels.Gallery.homeEmpty,
                   actionTitle: L("撮影地を地図で探す", "Explore shooting places"),
                   actionIdentifier: "home.emptyAction") {
            tabRouter.openMap()
        }
    }

    /// 「おすすめの人」に並べる人（`SuggestedPeople`）。ブロック・通報は画面の写し（`dropped`）で落とし、
    /// 描くたびに全件をなめない（`GalleryViewModel.suggestedPeople` が控える）
    private func suggestedPeople(_ userId: String) -> [SuggestedPeople.Person] {
        model.suggestedPeople(viewerId: userId, hiding: dropped)
    }

    /// 「おすすめの人」でフォローしたあとの「フォロー中の写真を見る」。フォロー一覧を引き直し、並びの頭へ送る
    /// （上の段にその人の新しい写真が出る）。引けなかったら、この場でフォローした人を足した手元の一覧で並べる
    /// （押して何も起きない、を作らない）
    private func showFollowingAfterSuggested(_ followed: Set<String>, userId: String) async {
        let ticket = model.beginFollowingFetch()
        let fetched = await fetchFollowing()
        guard auth.userId == userId else { return }
        model.refreshFollowing(fetched ?? model.followingIds.union(followed), viewerId: userId, ticket: ticket)
        // 新しくフォローした人の写真は、覚え（前に上に出した所）に関係なく上に出す。頭へ送るので、上に出す分も決め直す
        followingBaseline.addFollowees(followed)
        scrollToTopRequests &+= 1
    }

    /// 引き下げ・「もう一度試す」の読み直し。**重ねて走らせない**——続けて押すと、
    /// 遅れて返った古い回が新しい回の答えを上書きした（2026-10-02 のレビュー）
    /// 帯・中央の状態の「もう一度」（引き下げと同じ読み直し。重ねて走らせない）
    private func retryHome() {
        Task { await refreshAll() }
    }

    /// 長く離れて戻った（`HomeReturn`）。一覧は頭へ送ってから読み直す——3時間前に見ていた所は、新しい写真が
    /// 上に入ると別の写真の並びになる。フィードは見ていた1枚を残し、その次から新しい写真にする
    private func refreshAfterLongAway() {
        if topCardsAway { scrollToTopRequests &+= 1 }
        staleRefresh?.cancel()
        staleRefresh = Task { await refreshAll() }
    }

    private func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        // ストーリーの輪も読み直す（写真だけ読み直すと、輪は古いまま残った）
        storiesRefresh &+= 1
        // 上に出したフォロー中の人の写真は、引き下げたら上から外す（並べる基準を覚えた所まで進める）
        followingBaseline.capture(viewer: auth.userId, store: followingSeenStore)
        await model.load(force: true)
        // 取り消された（読んでいる間に写真を開いた）回は何も書いていない。離れた時刻を持ち続け、次にホームに着いたときに読み直す
        guard !Task.isCancelled else { return }
        // 🔴 並べ直しの合図は写真が入った直後に出す。後ろの通信を待つと、合図の無い並べ直しが先に走って2回動く
        if away.refreshed() { discoverRestarts &+= 1 }
        await loadDaily(.fromTop)
        // **フォロー一覧も取り直す**（取れなかった回の出口は引き下げ）
        if let userId = auth.userId {
            let ticket = model.beginFollowingFetch()
            let following = await fetchFollowing()
            // 待っている間に人が替わっていたら捨てる
            guard auth.userId == userId, !Task.isCancelled else { return }
            model.refreshFollowing(following, viewerId: userId, ticket: ticket)
            // 今週のお題の「参加済み」も取り直す（`.task(id:)` は人が替わらないと走らない）
            await model.loadMyPhotos(environment.photos, viewerId: userId)
        }
    }

    /// フォロー一覧。**取れなかったら nil**（空の集合と分ける）
    private func fetchFollowing() async -> Set<String>? {
        let ids = try? await environment.social.myFollowingIds()
        return ids.map { Set($0) }
    }
}

/// ホームの1本の並びの控え（`GalleryView.feed`）。材料（同じ入れ物なら中身を見ずに一致）と
/// 「見せない」の写しが同じなら、前の答えを返す
final class HomeFeedPageMemo {

    /// 並べる材料（`HomeFeed.arrange` の入力）
    struct Input: Equatable {
        let following: [Photo]
        let recommended: [Photo]
        let latest: [Photo]
        let latestHasMore: Bool
        let excluding: Set<String>
        /// 新しい投稿（72 時間以内）を数える「今」（札 #537 案1・`HomeFreshMix.mix`）。**全件を読んだ時刻**
        /// （`GalleryViewModel.freshClock`）を渡す——描くたびの時刻にすると、見ている間に 72 時間を越えた投稿の分だけ
        /// 並びが動く。nil（既定）は混ぜない（並べ方だけを見る試験の入力）
        var now: Date? = nil
    }

    struct Rows: Equatable {
        /// 1. フォロー中の人の新しい写真（投稿で束ねた後）
        let following: [PhotoGroups.Group]
        /// 2.・3. を混ぜた並びの、季節の段の前（はじめの3段）と後ろ
        let lead: [PhotoGroups.Group]
        let rest: [PhotoGroups.Group]
        /// 読めた新着を使い切ったので、ここで切った（`HomeFeed.Arranged.truncated`）
        let truncated: Bool
        /// 新着から入れた最初の束が、写真の札（`feed.photo`）の上から何枚目か（0 から・1. の札も数える）。
        /// UI テストが新着の1枚目を開くため（`home.feed.probe` の `firstLatest`）
        var firstLatestTile: Int? = nil
    }

    struct Key: Equatable {
        let input: Input
        let hidden: ModerationSnapshot
    }

    private let memo = DerivedMemo<Key, Rows>()

    init() {}

    func rows(_ input: Input, hidden: ModerationSnapshot) -> Rows {
        memo.value(for: Key(input: input, hidden: hidden)) { Self.make(input, hidden: hidden) }
    }

    /// 計算した回数（試験用）
    var computeCount: Int { memo.computeCount }

    /// 新着（`latest`・新しい順）で、いちばん新しい**自分以外の人**の写真の作者の札が、写真の札（`feed.photo`）の
    /// 上から何枚目か（0 から・1. の札も数える）。UI テストが「新着の作者」の写真を開くため（`home.feed.probe` の `newestOther`）。
    ///
    /// 2026-11-14 判断（Mac の回 1239・`testCapturesSharedPhotoStory`）: 新着の1枚目が見本の利用者自身の写真（67d49a68…）
    /// だった。見本のストーリーは**自分以外の**新着の作者に付く（`PreviewBackend.previewStories` は `user != me`）ので、
    /// 自分の写真から作者の輪を開くと自分のストーリー（1本）で、紹介の写真の付いた2本目に届かなかった
    static func newestOtherTile(_ rows: Rows, latest: [Photo], viewerId: String?) -> Int? {
        func owner(_ photo: Photo) -> String? { photo.userId ?? photo.uploadedBy }
        guard let author = latest.lazy.compactMap(owner).first(where: { $0 != viewerId }) else { return nil }
        return (rows.following + rows.lead + rows.rest).firstIndex { owner($0.cover) == author }
    }

    /// 同じ札の写真の id（`home.feed.probe` の `newestOtherId`。札の側は `feedProbe` のときだけ値に id を持つ）。
    ///
    /// 2026-12-27 判断: 何枚目かだけでは選べない。遅れて作る並び（`LazyVStack`）は、送って上へ消えた札を片づけるので、
    /// 札が下にある日は番号がずれ、別の人の写真を開いて `testCapturesProfileColorRingOnUserPage` が落ちた（Mac run 52049250081）
    static func newestOtherPhotoId(_ rows: Rows, latest: [Photo], viewerId: String?) -> String? {
        newestOtherTile(rows, latest: latest, viewerId: viewerId).map { (rows.following + rows.lead + rows.rest)[$0].cover.id }
    }

    /// UI テストのときだけ（`home.feed.probe`）: 2.・3. の並び（1. を除く）で、72 時間以内の投稿の札が上から何枚目か
    /// （0 から・`freshTiles=1,4,7`）と、その数（`freshMain`）。新しい投稿が 2・5・8 番目に来たかを数で見る（札 #537 案1）
    static func freshProbe(_ rows: Rows, now: Date) -> String {
        let main = rows.lead + rows.rest
        let tiles = main.indices.filter { index in main[index].photos.contains { HomeFreshMix.isFresh($0, now: now) } }
        return "freshMain=\(tiles.count) freshTiles=\(tiles.prefix(HomeFreshMix.span).map(String.init).joined(separator: ","))"
    }

    static func make(_ input: Input, hidden: ModerationSnapshot) -> Rows {
        let arranged = HomeFeed.arrange(following: hidden.visible(input.following),
                                        recommended: hidden.visible(input.recommended),
                                        latest: hidden.visible(input.latest),
                                        latestHasMore: input.latestHasMore, excluding: input.excluding)
        // 2026-11-15 判断（札 #537 案1）: 新しい投稿（72 時間以内）を、並びの先頭 10 枠の 2・5・8 番目に混ぜる。
        // 混ぜるのは**ブロック・通報を落として並べた後**（落とした写真の分だけ枠がずれないように・Web の `useGallery` と同じ順）。
        // 新着の「4つめごとに1つ」（`HomeFeed.latestEvery`）は載った時期を問わないので、載せる人が少ない今は
        // 新着の枠にも数週間前の写真が来る。72 時間以内の投稿だけは1画面目に必ず届くようにする。
        // 1.（フォロー中の人の新しい写真）は並びの上に別に出るので混ぜない。数と中身は変えない（並びだけ）
        let mixed = input.now.map { HomeFreshMix.mix(arranged.main, now: $0) } ?? arranged.main
        let main = PhotoGroups.group(mixed)
        let whole = HomeFeed.splitForSeasonShelf(main)
        let split = HomeFeed.holdingBackWaitingTile(lead: whole.lead, rest: whole.rest,
                                                    hasMore: arranged.truncated || input.latestHasMore)
        let following = PhotoGroups.group(arranged.following)
        let firstLatest = (split.lead + split.rest).firstIndex { arranged.fromLatest.contains($0.cover.id) }.map { following.count + $0 }
        return Rows(following: following, lead: split.lead, rest: split.rest,
                    truncated: arranged.truncated, firstLatestTile: firstLatest)
    }
}

/// ホームの札や段に渡す写真の並びの控え（2026-12-14 軽量化・札 #899）。
///
/// 前はホームの body のたびに `dropped.visible(model.allPhotosForTheme)` を4回、自分の写真の絞り込みを2回作っていた。
/// 毎回新しい配列なので、受け取る札（`HomeTopCardView` の `==` など）は中身を1枚ずつ比べ、全件をなめ直していた。
/// 材料（同じ入れ物なら中身を見ずに一致）と絞る印が同じなら、前と同じ配列を返す。中身は前と同じ
final class HomeShownPhotosMemo {

    struct VisibleKey: Equatable {
        let photos: [Photo]
        let hidden: ModerationSnapshot
    }

    struct OwnKey: Equatable {
        let photos: [Photo]
        let deleted: Set<String>
    }

    private let visibleMemo = DerivedMemo<VisibleKey, [Photo]>()
    private let ownMemo = DerivedMemo<OwnKey, [Photo]>()
    private let postedMemo = DerivedMemo<OwnKey, [Photo]>()

    init() {}

    /// ブロック・通報・消した写真を落とした並び（`ModerationSnapshot.visible` と同じ中身）
    func visible(_ photos: [Photo], hiding hidden: ModerationSnapshot) -> [Photo] {
        visibleMemo.value(for: VisibleKey(photos: photos, hidden: hidden)) { hidden.visible(photos) }
    }

    /// 消した印の付いた写真だけを落とした並び（自分の写真）
    func own(_ photos: [Photo], droppingDeleted deleted: Set<String>) -> [Photo] {
        ownMemo.value(for: OwnKey(photos: photos, deleted: deleted)) {
            photos.filter { !deleted.contains($0.id) }
        }
    }

    /// `own` と同じ落とし方（控えだけ別。旅だけの並びと、日常も入った並びを交互に作り直さない）
    func posted(_ photos: [Photo], droppingDeleted deleted: Set<String>) -> [Photo] {
        postedMemo.value(for: OwnKey(photos: photos, deleted: deleted)) {
            photos.filter { !deleted.contains($0.id) }
        }
    }

    /// 計算した回数（試験用）
    var computeCount: Int { visibleMemo.computeCount + ownMemo.computeCount }
}

/// ホームの続きを読む目印（`GalleryView.pageFooter`）の中身を決める値。`HomeMosaic` の `==` が比べる（2026-12-14 軽量化・札 #899）
struct HomeFeedFooterState: Equatable {
    let hasMorePages: Bool
    let pageFailed: Bool
    let isLoadingPage: Bool
    let loadedPageCount: Int
}

/// 下のシートを閉じた回数（`TabRouter.postSheetsClosed`・`menuSheetsClosed`）の写し（2026-12-14 軽量化・札 #899）。
/// ホームはこの2つだけを描くのに使う（輪・上の札・季節の段の読み直しの合図）。ほかの合図ではホームを描き直さない
struct HomeClosedSheets: Equatable {
    /// 下の「投稿」のシートを閉じた回数
    let posts: Int
    /// メニューのシートを閉じた回数
    let menus: Int

    init(posts: Int, menus: Int) {
        self.posts = posts
        self.menus = menus
    }

    @MainActor init(_ router: TabRouter) {
        self.init(posts: router.postSheetsClosed, menus: router.menuSheetsClosed)
    }
}

/// 届いた束の写真を引き直す合図（`GalleryView`）
private struct PassResolveKey: Equatable {
    let due: Int
    let hidden: Int
    /// 知らせを押した回数。入れないと、枚数が変わらない回に引き直さず、開くのを待ったままになる
    let opens: Int
}

/// フォロー中の人の新しい写真を並べる基準（札 #595）。
///
/// - `seen`: `FollowingSeenStore` の値を、人が決まったとき・引き下げたときにだけ写す（見ている間に上の段が消えない）
/// - `shown`: 上に出した写真の id の控え。**次に引き下げるまで、控えに無い写真は上に足さない**——ただし画面の頭に
///   いるときは足す（`settle`）。見ている間に上の段が現れたり増えたりして、下の写真がずれないように（確かめ役の指摘）
/// - `followees`: 「おすすめの人」でこの場で新しくフォローした人。その人の写真は覚えに関係なく上に出す
struct FollowingBaseline: Equatable {
    /// 誰の基準か（nil なら未ログイン・まだ読んでいない）
    private(set) var viewer: String?
    /// 上に出した所（nil なら1度も出していない＝全部が新しい）
    private(set) var seen: String?
    /// 上に出した写真の id（nil ならまだ決めていない＝次の候補をそのまま出す）
    private(set) var shown: Set<String>?
    /// この場で新しくフォローした人
    private(set) var followees: Set<String> = []

    /// 人が決まった・引き下げた: 覚えを読み直し、控えを捨てる（次の候補をそのまま上に出す）
    mutating func capture(viewer: String?, store: FollowingSeenStore) {
        self.viewer = viewer
        seen = store.seen(for: viewer)
        shown = nil
        followees = []
    }

    /// 人が決まった・替わったときだけ `capture` する。同じ人のまま呼ばれたら（詳細から戻って `.task` が走り直した回）何もしない——
    /// 上に出した端から進んだ覚えで読み直すと、いま出している帯が空になる（札 #967）
    mutating func captureIfViewerChanged(viewer: String?, store: FollowingSeenStore) {
        guard self.viewer != viewer else { return }
        capture(viewer: viewer, store: store)
    }

    /// 「おすすめの人」で新しくフォローした（頭へ送るので、上に出す分も決め直す）
    mutating func addFollowees(_ ids: Set<String>) {
        followees.formUnion(ids)
        shown = nil
    }

    /// 候補が変わった・頭へ戻った。**頭にいるか、まだ決めていなければ**控えを候補にする。下へ送っている間は替えない
    mutating func settle(candidates: [String], atHead: Bool) {
        guard shown == nil || atHead else { return }
        let next = Set(candidates)
        if shown != next { shown = next }
    }

    /// 上の段に出す写真（控えにある分だけ・まだ決めていなければ候補のまま）
    func visible(_ candidates: [Photo]) -> [Photo] {
        guard let shown else { return candidates }
        return candidates.filter { shown.contains($0.id) }
    }
}

/// UI テストのときだけ（`PreviewSession.feedProbe`）、中身の上端を送りの枠（`.scrollView`）で測って渡す。ふだんは何も足さない
/// UI テストのときだけ: 中身の上端の入れ物（2026-11-24・札 #594）。ホームは見張らず、`FeedProbeLabel` だけが見張る
final class FeedTopValue: ObservableObject {
    @Published var top: CGFloat = 0
}

/// UI テストのときだけ: 1本の並びの数を出す見えない要素（`home.feed.probe`）。上端が動いたときはここだけ描き直す
private struct FeedProbeLabel: View {
    @ObservedObject var value: FeedTopValue
    let text: (CGFloat) -> String

    var body: some View {
        Text(".")
            .font(.caption2)
            .foregroundStyle(Color.clear)
            .accessibilityIdentifier("home.feed.probe")
            .accessibilityValue(text(value.top))
    }
}

private struct FeedTopProbe: ViewModifier {
    let record: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if PreviewSession.feedProbe {
            content.onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .scrollView).minY
            } action: { top in
                record(top)
            }
        } else {
            content
        }
    }
}

/// 1. の控えを決め直す合図（候補の id と、画面の頭にいるか）
private struct FollowingSettleKey: Equatable {
    let candidates: [String]
    let atHead: Bool
}

/// ホームの「フォロー中の人の新しい写真」の終わりの1行（2026-11-25 判断・人間工学の確かめ 観点15「続く並びに『ここまで』の印」）。
///
/// 板どおり: 黒地の上なので印は真鍮（合図）、字は text-3（#9A9A9A・黒の上 7.46:1）の footnote（13pt・大きな字の設定で大きくなる）。
/// 中黒で区切らない。読むだけの1行（押せない）
struct HomeFollowingEndNote: View {
    /// 画面に出す文（英語は「You're all caught up」）
    static var text: String { L("新しい写真は、ここまでです", "You're all caught up") }

    var body: some View {
        HStack(spacing: JPSpace.xs) {
            Image(systemName: "checkmark.circle")
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.accent)
                .accessibilityHidden(true)
            Text(Self.text)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.followingEnd")
    }
}

extension GalleryView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = GalleryView
        typealias D = ViewTypeDepth
        return [
            ("homeContent", D.type { (v: V) in v.homeContent }),
            ("dailyFeed", D.type { (v: V) in v.dailyFeed }),
            ("body", V.Body.self),
            ("homeStates", D.type { (v: V) in v.homeStates }),
            ("homePage", D.type { (v: V) in v.homePage }),
            ("homeLoading", D.type { (v: V) in v.homeLoading }),
            ("homeLoads", D.type { (v: V) in v.homeLoads }),
            ("homeSignals", D.type { (v: V) in v.homeSignals }),
            ("homeDestinations", D.type { (v: V) in v.homeDestinations }),
            ("AppPage", AppPage.Page.self),
            ("featuredSections", D.type { (v: V, a: [FeaturedGroups.Group]) in v.featuredSections(a) }),
            ("feed", D.type { (v: V, a: [Photo]) in v.feed(a) }),
            ("feedSection", D.type { (v: V, a: HomeFeedPageMemo.Rows, b: [FeaturedGroups.Group]) in v.feedSection(a, featured: b) }),
            ("pageFooter", D.type { (v: V) in v.pageFooter }),
            ("feedEmptyState", D.type { (v: V) in v.feedEmptyState }),
        ] + homePartSegments()
    }

    /// ホームに直に並ぶ部品と、読み込み中・空の知らせの型（札 #1074）。部品は自分の `body` で型を組み立てるので、
    /// ホームの段が浅くても部品の中が深ければ落ちる。境目で切った部品は、その部品の `typeSegments` に並べる
    static func homePartSegments() -> [(name: String, type: Any.Type)] {
        let own: [(name: String, type: Any.Type)] = [
            ("HomeOfflineState", HomeOfflineState.Body.self),
            ("DiscoverFeedBones", DiscoverFeedBones.Body.self),
            ("HomeOfflineBand", HomeOfflineBand.Body.self),
            ("HomeOfflineTrips", HomeOfflineTrips.Body.self),
            ("PassHomeSlot", PassHomeSlot.Body.self),
            ("HomeMosaic", HomeMosaic.Body.self),
            ("HomeFollowingEndNote", HomeFollowingEndNote.Body.self),
            ("StoryThumb", StoryThumb.Body.self),
            ("PassHomeCard", PassHomeCard.Body.self),
            ("PassMiniTicket", PassMiniTicket.Body.self),
            ("WhatsNewHomeBadge", WhatsNewHomeBadge.Body.self),
            ("JPUndoBar", JPUndoBar.Body.self),
            ("DownsampledRemoteImage", DownsampledRemoteImage.Body.self),
            ("EmptyState", EmptyState.Body.self),
            ("SmallPhotoLayer", SmallPhotoLayer.Body.self),
        ]
        let parts = [
            JPStateBand.typeSegments(), HomeSideSwitch.typeSegments(), DiscoverFeedView.typeSegments(), StoriesRow.typeSegments(),
            HomeNearbyWishCard.typeSegments(), HomeTopCardView.typeSegments(), TopCardFace.typeSegments(),
            HomePlanEntryCard.typeSegments(), TopCardSideRow<AnyView, AnyView>.typeSegments(), WeeklyThemeCard.typeSegments(), HomeTripDraftCard.typeSegments(),
            HomeTodayStoryButton.typeSegments(), HomeFeedTile.typeSegments(), HomeTileLikeButton.typeSegments(),
            HomeSpotShelfView.typeSegments(), HomeSuggestedPeopleView.typeSegments(), HomeSignUpBenefitsView.typeSegments(),
            HomeListBones.typeSegments(), PhotoTile.typeSegments(), RemoteImage.typeSegments(), ImageRetryButton.typeSegments(), JPLoadingState.typeSegments(),
        ]
        return own + parts.flatMap { $0 }
    }
}
