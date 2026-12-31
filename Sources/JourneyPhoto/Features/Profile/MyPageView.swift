import SwiftUI

/// 自分のページ。ログインしていなければログイン画面を出す。
struct MyPageView: View {

    // 起動直後の停止の切り分け（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429）: 作られた時刻
    private let perfInitStart: Void = PerfRecorder.shared.event("MyPageView.init>")

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var savedPhotos: SavedPhotosStore
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts
    @StateObject private var model = MyPageViewModel()
    /// 引き下げ・「もう一度試す」の読み直しの最中（重ねて走らせない）
    @State private var isReloading = false
    /// 「行きたい」の観光スポットの名前を引く索引と、その読み具合（札 #1108）
    @State private var spotIndex = WishSpotIndex()
    /// 引き下げ、「もう一度試す」の回数（索引を読み直す合図）
    @State private var spotAttempt = 0
    private var officialSpots: [OfficialSpot] { spotIndex.spots }
    /// 保存した写真を引き当てる先のうち**公開一覧**。もう一方の自分の写真は
    /// `model.photos`（`myPhotos()`・`PhotoPools` と同じ口）。公開一覧が無いと
    /// **他人の写真の保存が一度も出ない**
    @State private var feed: [Photo] = []
    /// 公開一覧を読み終えたか（「まだ」と「0件」を混ぜない）
    @State private var feedLoaded = false
    /// 最後の公開一覧の読み込みが失敗したか（「読み込めませんでした」はこの回だけ）
    @State private var feedFailed = false
    /// 「お気に入り」タブに出す保存の ID。**描画のたびに `savedPhotos.ids` を
    /// 読まない**——詳細でしおりを外した瞬間に `ForEach` から元の
    /// `NavigationLink` が消え、**見ている詳細が閉じる**
    /// （`FavoritesView` と同じ理由）。取り直すのは戻ってきたとき・タブを開いたとき・
    /// 引き当て先を読み終えたとき（`refreshSavedIds`）。
    /// 写真の束ではなく ID を控えるのは、投稿を閉じた合図などで `model.photos`
    /// が読み直されても、控えた ID のぶんは引き当て直せるように
    @State private var savedIds: Set<String> = []
    @State private var tab: ProfileTab = .posts
    /// 札の中身の計算の控え（保持した札の分まで描き直しのたびに計算しない・2026-10-24）
    @State private var tabMemo = MyPageTabMemo()
    /// 札の行の上端（スクロールの見えている枠から）と高さ。替えたとき頭から見せるか・最低の高さに使う
    /// 札の行の上端の控え（見張らない箱。送るたびに画面全体を作り直さない・`ProfileTabRowSpot`）
    @State private var tabRow = ProfileTabRowSpot()
    @State private var tabRowHeight: CGFloat = WebTheme.minTapTarget
    /// 区分の札の行が見えている上端を越えたか（越えている間だけ上に留まった札を重ねる・#418）。
    /// 越えた・戻ったときだけ変わる
    @State private var tabRowPinned = false
    /// 中身の横の量の箱を、縦の送りの外に重ねた札（`pinnedTabRow`）と分け合う（ホームと同じ・#426）
    @State private var tabPager = ProfileTabPagerControl<ProfileTab>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 文字の大きさの設定（旅の道具の荷札を、アクセシビリティの大きさでは折り返して並べる・`TripTool.wrapsTags`）
    @Environment(\.dynamicTypeSize) private var typeSize
    /// 一度でもこの画面が出たか。**戻ってきた回だけ読み直す**ための印
    @State private var didAppear = false
    /// いまこの画面が出ているか（`onAppear`〜`onDisappear`）。詳細を上に
    /// 積んでいる間もこの画面は `savedPhotos.ids` を購読し続けるので、
    /// **出ていない間は保存の ID を取り込まない**——取り込むと格子の段の ID
    /// （`EditorialLayout.Row.id` は段の先頭の写真）が変わり、開いている詳細が閉じる
    @State private var isOnScreen = false
    /// お気に入りのタブから落とす「見せない」の写し。**前面が確定したときだけ取る**
    @State private var dropped = ModerationSnapshot()
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    /// 「行きたい場所」の行を作る鍵の写し（`wishlist.spotIds`）。**画面に出ている間だけ
    /// 取り直す**——描くたびに今の集合から作ると、開いたスポットで♥を外した瞬間に
    /// 元の行が消え、そのスポットの画面が閉じる（`savedIds` と同じ形）
    @State private var wishIds: Set<String> = []
    @EnvironmentObject private var hidden: ModerationStore
    /// カバー写真が出せたか（板 05c／出せなければ 05d）。見出しを重ねるかを決める
    @State private var hasCover = false
    /// カバーが**無いと確かめられた**（HEAD が「無い」と答えた）。真鍮の額縁を出す（#304・板 52）。読み込み中・分からないときは false。
    /// 2026-10-18 見直し: 絵を読めなかっただけ（圏外など）では出さない——カバーがある人に「ここにあなたの1枚」を見せない
    @State private var coverMissing = false
    /// 額縁を出しているか（見本の `-JPPreviewNoCover` では、カバーがあっても額縁で撮る）
    /// `-JPPreviewBareHeader` はカバーも額縁も無い姿（顔 72・設定の丸と数が同じ高さ）を撮る
    private var showsCoverFrame: Bool {
        !PreviewSession.forcesBareHeader && (PreviewSession.forcesNoCover || (coverMissing && !hasCover))
    }
    /// 帯（カバーか額縁）の下端にアイコンを重ねる並びにするか
    private var bandShown: Bool { hasCover || showsCoverFrame }
    /// 下の「投稿」の画面を閉じた合図（`TabRouter.postSheetsClosed`）
    private var tabRouter: TabRouter { TabRouter.shared }
    /// 端末の下書きの件数（写真の格子の先頭の「下書き」の札・2026-10-29・#400）。0 なら札ごと出さない
    @State private var draftCount = 0
    /// 枠の長押しに出す下書き（一覧と同じ並びの先頭5件・`DraftLibrary.shown`・下書きが変わったときだけ読む）
    @State private var draftRecent: [DraftLibrary.Entry] = []
    /// 枠の長押しで消した下書きの「元に戻す」（下書きの一覧と同じもの・2026-10-30・#408）。枠が消えても（0件）
    /// 戻せるよう、枠ではなくマイページが持つ
    @StateObject private var draftDeleter = DraftDeleteUndo()
    /// 枠から下書きの一覧を積む（押す・長押しのメニューの「下書きの一覧を開く」）
    @State private var showDraftsList = false
    /// 行きたい場所の「この中から旅行プランを作る」（2026-12-11 札 #875・ホームの先頭の旅行プランの札と同じ行き先）
    @State private var showWishlistCreate = false
    /// 投稿か保存の格子で押した写真
    @State private var openedPhoto: PageBox<ZoomedPhotoPage>?
    /// 旅のトランクの口が在るか（無い間は入口を出さない・2026-10-17）
    @ObservedObject private var trunkAvailability = TrunkAvailability.shared
    @State private var trunkForeground = TrunkForegroundGate()
    @Environment(\.scenePhase) private var scenePhase
    /// 端末の写真の一冊（旅の記録のタブ・2026-10-16）。**ここでは見張らない**（2026-10-28 判断）——
    /// 見張るのは旅の記録の札の中の部品（`MyPageTripsShelf`）だけ。マイページ全体で見張ると、
    /// 端末の写真を読み取っている間に画面ごと（投稿の格子まで）描き直していた
    private var deviceTrips: DeviceTripShelfStore { .shared }
    /// 名前の横の画面（名前の行を押すと開く・板 BadgePicker）
    @State private var showNameSide = false
    /// プロフィールの QR（名前の横の印・札 #545・2026-11-12）
    @State private var showQR = false
    /// 並び順を変える画面（写真の長押しのメニューから）
    @State private var arranging: PhotoArrange?
    /// 画面写真の試験だけの Pro の案内（`PreviewSession.opensPaywall`）。出したか・出ているか
    @State private var previewPaywallShown = false
    @State private var showPreviewPaywall = false
    /// 明朝 26 の名前の行の高さの見込み（文字サイズの設定で伸びる）
    @ScaledMetric(relativeTo: .title) private var nameLineHeight: CGFloat = 36
    /// 中身が時計の下に入ったか（`ScrolledUnderClock`）
    @State private var scrolledUnderClock = false

    /// 板 v2 MyPage: 3列・隙間 2pt・縦長 4:5・角なし（`ProfileV2`）
    private let columns = ProfileV2.gridItems
    private let perfInitEnd: Void = PerfRecorder.shared.event("MyPageView.init<")

    /// 中身とバー（いちばん内側の段。段の頭は型の境目で切る・`ScreenTypeStackTests`）
    private var pageBase: some View {
        Group {
            if auth.isResolving {
                // 確認が終わるまでログイン画面を出さない（ちらつきを作らない）
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if auth.userId == nil {
                SignInView(reason: SignInPrompt.myPage, signUpReason: SignInPrompt.myPageSignUp)
            } else {
                content.viewTypeBoundary()
            }
        }
        .webScreen()
        // 枠の長押しで消した下書きの「元に戻す」（マイページの下・#408）
        .overlay(alignment: .bottom) { DraftUndoBar(deleter: draftDeleter, identifier: "mypage.drafts.undo") }
        // 下書きが変わったら（保存・削除・元に戻す）件数と枠をすぐ描き直す（#408）
        .background { DraftRevisionWatcher { refreshDraftCount() } }
        // 行きたい場所から旅行プランを作る流れも格子の外から積む（作ったプランの日程の画面を積む・`wishlistTripCreate`）
        .wishlistTripCreate(isPresented: $showWishlistCreate)
        .boxedDestination(item: $openedPhoto, input: NoPageInput())
        // 下書きの一覧は格子の外から積む（遅延の格子の中の `navigationDestination` は効かないことがある）
        .navigationDestination(isPresented: $showDraftsList) {
            DraftsView(presentation: .pushed,
                       onOpen: { entry in tabRouter.openDraft(entry) },
                       onChoosePhotos: { tabRouter.openPost(.photo) })
        }
        .navigationTitle(Labels.Navigation.mypage)
        .navigationBarTitleDisplayMode(.inline)
        // **ログイン中は上のバーを出さない**（板 05c・05d）。カバーが画面の上端から
        // 敷かれ、設定は右上のガラスの丸（`settingsButton`）。未ログインでは
        // ログイン画面なので、これまでどおりバーに設定だけ置く
        .toolbar(auth.userId == nil ? .automatic : .hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if auth.userId == nil {
                    NavigationLink { SettingsView() } label: {
                        Image(systemName: "gearshape")
                            .webToolbarIcon()
                            .accessibilityLabel(L("設定", "Settings"))
                    }
                }
            }
        }
    }

    /// 読み込みの段
    private var pageLoads: some View {
        pageBase
        .viewTypeBoundary()
        .task(id: auth.userId) {
            guard auth.userId != nil else { return }
            PerfRecorder.shared.event("mypage.load>")   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07）
            await model.load(for: auth.userId)
            PerfRecorder.shared.event("mypage.load<")
            // 旅の記録の棚の一冊を、主の糸の外で先に作っておく（棚を開いたときに県を引かない・札 #857）
            await MyPageTripsShelf.prewarm(photos: model.photos, deviceTrips: deviceTrips)
        }
        // 端末の検索に、自分の旅と公開の写真だけを載せ直す（案8・`OwnSpotlightSync`）
        .modifier(OwnSpotlightSync(photos: model.photos, loaded: model.hasLoadedPhotos, ownerId: auth.userId))
        // 自分の一覧の絞った写真は期限つきの URL（`/user/photos` が署名する）。期限切れで
        // 割れたら読み直して新しい URL をもらう（2026-10-18・札 #294・`SignedImageExpiry`）
        .task(id: auth.userId) {
            guard auth.userId != nil else { return }
            var gate = SignedImageRefetchGate()
            for await url in SignedImageExpiry.signals() {
                // **この画面の写真のときだけ**・15秒に1回まで（ホームの1枚でマイページを読み直さない）
                guard model.photos.containsImageURL(url), gate.shouldRefetch(after: url, now: Date()) else { continue }
                await model.load(for: auth.userId)
            }
        }
        // **外で書き換えたプロフィールを取り直す。** `load()` は走っている間の
        // 2本目を捨てるので、ここはプロフィールだけを読み直す
        .onChange(of: auth.profileRevision) { _, _ in
            let expected = auth.userId
            Task { await model.reloadProfile(expecting: expected) }
        }
        // 保存した写真の引き当て先（公開一覧）
        .task(id: auth.userId) {
            PerfRecorder.shared.event("mypage.feed>")
            await loadFeed()
            PerfRecorder.shared.event("mypage.feed<")
        }
        .task(id: auth.userId) {
            PerfRecorder.shared.event("mypage.availability>")
            await trunkAvailability.refresh(userId: auth.userId, service: environment.trunk)
            PerfRecorder.shared.event("mypage.availability<")
        }
        // 前面に戻ったときは間を空けずに確かめ直す（`TrunkAvailabilityRule.recheckInterval` の注記）。
        // 2026-10-18: **裏から戻ったときだけ**（通知センター・Face ID からの戻りでは読まない・`TrunkForegroundGate`）。
        // 読めた中身は入口の札の数にも入る（`TrunkEntryStore.read`・1回で両方）
        .onChange(of: scenePhase) { _, phase in
            if trunkForeground.shouldRecheck(isBackground: phase == .background, isActive: phase == .active) {
                Task { await trunkAvailability.refresh(userId: auth.userId, service: environment.trunk, force: true) }
            }
        }
        // 「行きたい」のスポットの名前を引く索引（足りていれば読まない・`WishSpotIndex.load`）
        .task(id: SpotReadKey(userId: auth.userId, keys: wishIds, attempt: spotAttempt)) {
            guard auth.userId != nil else { return }
            PerfRecorder.shared.event("mypage.spotIndex>")
            let service = environment.spots
            await WishSpotIndex.load(keys: wishIds, from: spotIndex,
                                     read: { try await service.readIndex(waitsForLatest: $0) },
                                     apply: { spotIndex.apply($0) })
            PerfRecorder.shared.event("mypage.spotIndex<")
        }
        // 「行きたい」のスポットの詳細（行の写真・地図の札）。分けた置き場の索引だけの行のときだけ読む
        // （`SpotDetailNeeds`・2026-10-07）
        // 索引が替わったら読み直す（前の索引に重ねた行で、新しい索引を上書きしない）
        .task(id: SpotDetailKey(needs: SpotDetailNeeds.key(SpotDetailNeeds.wished(wishIds, spots: officialSpots)), phase: spotIndex.phase)) {
            let needs = SpotDetailNeeds.wished(wishIds, spots: officialSpots)
            guard !needs.isEmpty else { return }
            let merged = await environment.spots.withDetails(officialSpots, for: needs)
            guard !Task.isCancelled else { return }
            spotIndex.spots = merged
        }
    }

    private struct SpotDetailKey: Equatable {
        let needs: String
        let phase: WishSpotIndex.Phase
    }

    private struct SpotReadKey: Equatable {
        let userId: String?
        let keys: Set<String>
        let attempt: Int
    }

    /// 出入りの段
    private var pageLifecycle: some View {
        pageLoads
        .viewTypeBoundary()
        // **戻ってきたら読み直す。** この画面から押して出る先
        // （プロフィール編集・写真の詳細）はどれも `NavigationLink` で、
        // 閉じる合図を受け取る口が無い。保存しても削除しても、
        // マイページは古いままだった。
        // 初回は `.task` が読むので、2度目以降だけ走らせる
        // **下の「投稿」から投稿して閉じたら読み直す。** シートは `RootView` に
        // あるので、閉じても `onAppear` は来ない
        //
        // 🔴 **画面に出ている間だけ。** 旅の一冊などを上に積んだまま投稿すると、
        // 読み直しで元の行（`Trip.id` は写真の id をつないだもの）が変わるか、
        // 失敗の帯がタブごと差し替えて、開いている画面が閉じる。出ていない回は
        // 戻ってきたとき（`onAppear`）の読み直しが拾う
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.postSheetsClosed) { _, _ in
                // 下書きの件数は画面に出ていなくても読み直す（端末の記録だけ・一覧を積んだ画面は閉じない）
                refreshDraftCount()
                guard auth.userId != nil, isOnScreen else { return }
                // 上げた写真は読み直しを待たずに先に並べる（索引が遅れて返らないことがある・`PostedPhotos`）
                model.showPosted(tabRouter.lastPosted, for: auth.userId)
                Task { await model.load(for: auth.userId) }
            }
        }
        // 外から札を指して開かれた（見頃のお知らせ →「行きたい場所」・2026-11-15 札 #618）
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.myPageRequests) { _, _ in takeRequestedTab() }
        }
        .onAppear {
            takeRequestedTab()
            refreshDraftCount()
            switch front.appear() {
            case .first:
                landOnScreen(reload: false)
                didAppear = true
            case .returning:
                // スワイプ途中で絞り／読み直しすると押した元が消えて詳細が閉じる
                frontSettle?.cancel()
                frontSettle = Task {
                    try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                    guard !Task.isCancelled, front.confirm() else { return }
                    landOnScreen(reload: true)
                }
            }
        }
        .onChange(of: tab) { _, next in
            if next == .favorites { refreshSavedIds() }
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
            isOnScreen = false
            tabRouter.myPageRootOnScreen = false
        }
    }

    /// シートの段
    private var pageSheets: some View {
        pageLifecycle
        .viewTypeBoundary()
        // 名前の横の画面。決めたら `auth.noteProfileChanged()` が上の読み直しを起こす
        .sheet(isPresented: $showNameSide) {
            if let profile = model.profile {
                NameSideBadgeView(profile: profile)
            }
        }
        // プロフィールの QR（見せる／読み取るを1枚で切り替える・`ProfileQRView`）
        .sheet(isPresented: $showQR) {
            if let profile = model.profile {
                ProfileQRSheet(profile: profile, isPresented: $showQR)
            }
        }
        .sheet(item: $arranging) { target in
            NavigationStack { PhotoArrangeView(arrange: target, onSaved: { model.applyOrder($0) }) }
        }
        // 画面写真の試験だけの Pro の案内（`PreviewSession.opensPaywall`・Debug のみ・1度だけ）
        .fullScreenCover(isPresented: $showPreviewPaywall) { PaywallView() }
        .task {
            guard PreviewSession.opensPaywall, !previewPaywallShown else { return }
            previewPaywallShown = true
            showPreviewPaywall = true
        }
    }

    var body: some View {
        // UI テストのときだけ: body の評価を数える（`PerfRecorder`・札 #435 / #429。無効なら何もしない）
        let _ = PerfRecorder.shared.bodyHit(.myPage)
        let _ = PerfChangeLog.note(Self.self)   // なぜ評価し直したか（UI テストのときだけ・札 #594 の下調べ）
        pageSheets
        .viewTypeBoundary()
        // 「見せない」が変わったら、**画面に出ている間だけ**写しを取り直す
        // （詳細を開いている間に取り直すと押した元が消えて閉じる）。人が替わった回も
        // `hidden.use` が数を進めるのでここで拾う——`auth.userId` の変化の時点では
        // まだ前の人の控えのまま
        .onChange(of: hidden.revision) { _, _ in
            if isOnScreen { dropped = hidden.snapshot }
        }
        // 自分の一覧が「公開中」と答えた写真は、消した・非公開にした印を外す
        // （Web や別の端末で公開に戻した写真が、この端末でだけ出なかった）
        .onChange(of: model.serverRead) { _, read in
            guard let read else { return }
            let before = hidden.revision
            hidden.confirmPublished(read.publishedIds, for: read.owner, readStartedAt: read.startedAt)
            // 実際に外したときだけ一覧へ渡す
            if hidden.revision != before {
                Task { await environment.gallery.setHidden(hidden.snapshot) }
            }
        }
        // 「行きたい」も同じ。人が替わった回（`wishlist.use`）もここで拾う
        .onChange(of: wishlist.spotIds) { _, next in
            if isOnScreen { wishIds = next }
        }
        // 起動時・裏から戻ったときの同期（`AccountListSync`）が後から届いたぶんは拾う。**増えたときだけ**
        // ——減ったときに取り直すと、詳細でしおりを外した瞬間に詳細が閉じる。
        // **画面に出ている間だけ**（`isOnScreen`）。詳細の上で保存しても
        // 増えるので、そこで取り込むと詳細が閉じる。戻れば `onAppear` が拾う
        .onChange(of: savedPhotos.ids) { _, next in
            guard isOnScreen else { return }
            if next.isSuperset(of: savedIds) { savedIds = next }
        }
        // **人が替わったら前の人のぶんを持ち越さない。** 控えた保存の ID が
        // 前の人のままだと、次の人の ID は上位集合にならず取り込まれない
        // （公開一覧を読み終えるまで前の人の保存が見える）。空にしておけば
        // 次は必ず取り込まれる。自分の写真・公開一覧（フォロワー限定を含む）も
        // 前の人のもので、次の人の読み込みが落ちると引き当て先に残る
        .onChange(of: auth.userId) { _, _ in
            // 枠の長押しで消した下書きの「元に戻す」を次の人に残さない（前の人のぶんとして済ませる・見直し #408）
            draftDeleter.finish()
            refreshDraftCount()
            // 並べる画面にも前の人の写真（非公開を含む）が並んでいる
            arranging = nil
            savedIds = []
            feed = []
            feedLoaded = false
            feedFailed = false
            model.forgetPhotos(for: auth.userId)
        }
    }

    /// 前面確定後: 写し・保存 ID・必要なら読み直し
    private func landOnScreen(reload: Bool) {
        isOnScreen = true
        tabRouter.myPageRootOnScreen = true
        // 詳細でしおりを外したぶん・ブロック／通報したぶんは、戻ってきたこの時点で落とす
        refreshSavedIds()
        dropped = hidden.snapshot
        wishIds = wishlist.spotIds
        guard reload, auth.userId != nil else { return }
        Task { await model.load(for: auth.userId) }
    }

    private func refreshSavedIds() {
        savedIds = savedPhotos.ids
    }

    /// **段ごとに割ってある**（`UploadView` と同じ理由——長い ViewBuilder は
    /// 型検査が終わらなくなることがある。落ちたときに場所も分かりやすい）。
    /// 表示名がまだ無い人へ。**Web の `ProfileSetupBanner` と同じ。**
    /// 名前を決めない限り、検索に出てこず「（IDの頭）」で呼ばれる。
    /// 本人には気づきようがないので、こちらから伝える。
    @ViewBuilder
    private func profileSetupNotice(_ profile: UserProfile) -> some View {
        if ProfileSetup.needsName(displayName: profile.displayName, username: profile.username) {
            NavigationLink {
                ProfileEditView()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "person.text.rectangle")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("名前を決めましょう", "Choose a display name"))
                            .font(.subheadline.weight(.semibold))
                        Text(L("名前が無いと、ほかの人の検索に出てきません",
                               "Without a name you won't appear in search"))
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .foregroundStyle(WebTheme.foreground)
                .padding(JPSpace.s)
                // v2 の札（#0E0E0F・白 8% の縁・角 14）。白 7% の札から寄せた
                .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
                .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, ProfileV2.gutter)
        }
    }

    /// 旅の一冊へ。**撮った本人の記録なので、持ち場はここ**
    /// （タブは指示書の並び——ホーム／探す／投稿／マップ／マイページ）。

    /// **カバーは画面の上端から**（時計の裏まで）。無い人は安全域の下から。
    /// 安全域の高さは GeometryReader で測り（こちらは安全域を無視させない）、
    /// 上端まで伸ばすのは中のスクロールだけ。設定の丸はこの高さぶん下げて、
    /// 時計の裏に入れない
    private var content: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                scroll(topInset: geo.safeAreaInsets.top, viewport: geo.size.height)
                    .viewTypeBoundary()
                    .ignoresSafeArea(edges: hasCover ? .top : [])
                // **時計の裏に黒のぼかし**（`TopBarScrim`）。上のバーを出さないので、
                // 流した写真が時計・電池の字の真下を通って字が読めなくなっていた
                TopBarScrim(topInset: geo.safeAreaInsets.top, covered: scrolledUnderClock)
                    .animation(.easeOut(duration: 0.2), value: scrolledUnderClock)
                // 送ると上に留まる区分の札（2026-10-30 owner 採用 #418・案A）。この ZStack は安全域の内側なので、
                // カバーの有無にかかわらず時計の帯のすぐ下に置ける
                if tabRowPinned { pinnedTabRow.viewTypeBoundary() }
            }
            // UI テストのときだけ: 横の払いをどの指の操作が受けたか（`ProfileTabSwipeLog`・Debug のみ）
            .overlay(alignment: .bottomTrailing) {
                ProfileTabSwipeProbeView(selection: tab.rawValue)
            }
        }
    }

    private func scroll(topInset: CGFloat, viewport: CGFloat) -> some View {
        // 見えている上端（カバーを時計の裏まで伸ばしたときは時計の下）と、スクロールの見えている高さ
        let visibleTop = hasCover ? topInset : 0
        let scrollHeight = viewport + visibleTop
        return ScrollViewReader { reader in
        ScrollView {
            // 中身は `VStack` のまま（`LazyVStack` にすると上の段が画面外で作り直され、ハイライト・カバーの
            // 読み直しが走ってちらつく・2026-10-30 確かめ役の見直し）。区分の札を上に留めるのは、重ねて描く
            // 札（`pinnedTabRow`）——流れている元の行が上端を越えている間だけ出す
            VStack(alignment: .leading, spacing: 14) {
                // **設定の丸は中身と一緒に流す。** 画面に留めると、送ったときに
                // 格子の右上の写真に被さり、そこを押すと設定が開いた
                // 板: 見出しと旅の記録の間は 12pt（曲が2曲以上のとき、点がこの間に入る・`ProfileBgmCarousel`）、その下の段は 14pt
                VStack(alignment: .leading, spacing: 12) {
                    ZStack(alignment: .topTrailing) {
                        // **丸を先に置く**（読み上げで見出しの途中に「設定」が挟まらない）。
                        // 見た目は前に出す
                        settingsButton
                            .viewTypeBoundary()
                            .padding(.top, hasCover ? topInset : 0)
                            .zIndex(1)
                        if let profile = model.profile {
                            // カバーと見出しは間を空けずに重ねる（板 05c）。カバーが無ければ
                            // 右上の設定の丸の下から始める（板 05d）
                            VStack(alignment: .leading, spacing: 0) {
                                ProfileCover(url: PreviewSession.forcesNoCover || PreviewSession.forcesBareHeader ? nil
                                                : profile.coverURL(cacheBust: ProfileImageVersions.shared.token(for: profile.userId)),
                                             reserve: hasCover) { loaded in
                                    hasCover = loaded
                                    coverMissing = false
                                    guard !loaded else { return }
                                    let uid = profile.userId
                                    Task {
                                        let exists = await ProfileImageFromPhoto.exists(userId: uid, kind: .cover)
                                        // 待つ間に人が替わった・絵が出た回は使わない
                                        guard model.profile?.userId == uid, !hasCover else { return }
                                        coverMissing = CoverFrameRule.shows(exists: exists)
                                    }
                                }
                                // カバーが無ければ、帯の場所に真鍮の額縁（自分のページだけ・板 52）
                                if showsCoverFrame { CoverFrameBand() }
                                header(profile).viewTypeBoundary()
                            }
                        } else if model.isLoading {
                            // 読み込み中: 頭の形の骨組み（顔 88・名前・数・人のページと同じ）。上は設定の丸の高さだけ空ける
                            JPLoadingState(kind: .profile(mainAction: false))
                                .padding(.top, WebTheme.minTapTarget)
                        } else {
                            // 失敗: 丸の高さだけ空けて、下の中身に被せない（知らせは下の札の中身が出す）
                            Color.clear.frame(height: 44)
                        }
                    }
                    // 数は見出しの中（顔の右）へ移した（`header`・2026-10-30 owner #415）
                    if model.profile != nil {
                        // 旅の記録と行った県は一行（2026-12-28・`TravelSummaryCard`）。記録が0でも出す。
                        // 高さ 44 の行は字の上下にもう空きがあるので、下の段との間を 8 に詰める（外の間 14 から 6 を引く）
                        travelSummary.padding(.bottom, -6)
                    }
                }
                .viewTypeBoundary()
                if let profile = model.profile {
                    // BGM は見出しの中の1行へ移した（`header`・2026-10-21 判断）
                    profileSetupNotice(profile)
                }
                // **「投稿する」とストーリーの行は置かない**（整理案 05c）。
                // 下の札の「投稿」とホームのストーリーの行と入口が重なっていた。
                // 旅の記録は下のタブへ移した。**編集・アルバム・お気に入りの
                // ボタンの列も置かない**——編集は見出しの右、お気に入りは下のタブ、
                // アルバムと旅行プランは下の「旅の記録」のタブの札（`tripToolsCard`）
                // ハイライトは0件の間は列ごと出さない（2026-12-02 案 A）。出ないときに上下の間が二重に残らないよう、
                // 札の行と同じ入れ物（間 0）に入れ、出ているときだけ下に 14 を空ける
                VStack(alignment: .leading, spacing: 0) {
                    highlightsRow
                    // **札と中身は横に払っても切り替わる**（札を押すのと同じ）。
                    // 払いを受けるのは札から下だけ——上のハイライトの列は横に流れる
                    VStack(alignment: .leading, spacing: 14) {
                        // 上に留まっている間（`tabRowPinned`）は、元の行を見せず・押させず・読ませない
                        // （重ねた札と二重にしない。場所は取り続けるので、位置の控えと「替えたら頭から」の目印はそのまま）
                        // 札の行の払いも中身と線を指に付ける（横の量の箱 `tabPager` を分け合う・2026-11-13 #187 案 B）
                        tabPicker(stuck: false)
                            .modifier(ProfileTabSwipe(tabs: ProfileTab.tabs(isMe: true), selection: $tab,
                                                      follow: tabPager.drag,
                                                      willShow: { next in tabPager.willShow?(next) },
                                                      probeTag: "row", yieldsToHorizontalScrollers: false))
                            .opacity(tabRowPinned ? 0 : 1)
                            .allowsHitTesting(!tabRowPinned)
                            .accessibilityHidden(tabRowPinned)
                            .id(ProfileTabScroll.rowID)
                            .onGeometryChange(for: CGRect.self) { proxy in
                                proxy.frame(in: .scrollView)
                            } action: { frame in
                                if let height = tabRow.record(frame, height: tabRowHeight) { tabRowHeight = height }
                            }
                            // 上端を越えたかは、越えた・戻ったときだけ値が変わる（送るたびに描き直さない）
                            .onGeometryChange(for: Bool.self) { proxy in
                                ProfileTabScroll.pinsRow(rowMinY: proxy.frame(in: .scrollView).minY, visibleTop: visibleTop)
                            } action: { tabRowPinned = $0 }
                        photoBanners
                        // 一度開いた札の中身は持ち続ける（`ProfileTabPager`・2026-10-24 判断）。最低の高さは
                        // 「見えている高さ − 札の行と間」——いちばん下まで送っても札の行が上端に残る
                        ProfileTabPager(tabs: ProfileTab.tabs(isMe: true), selection: $tab,
                                        minHeight: ProfileTabScroll.minPageHeight(viewport: scrollHeight, visibleTop: visibleTop,
                                                                                  rowHeight: tabRowHeight, spacing: 14),
                                        rowOverflow: { ProfileTabScroll.rowOverflow(rowMinY: tabRow.minY, visibleTop: visibleTop) },
                                        control: tabPager) { page in
                            VStack(alignment: .leading, spacing: 14) {
                                tabContent(page)
                            }
                            .viewTypeBoundary()
                        }
                    }
                    .viewTypeBoundary()
                }
            }
            // 中身が時計の下に入ったかを見る（入ったときだけ時計の下を黒で塗る・`TopBarScrim.covered`）
            .onGeometryChange(for: Bool.self) { proxy in
                ScrolledUnderClock.covered(contentMinY: proxy.frame(in: .scrollView).minY)
            } action: { scrolledUnderClock = $0 }
        }
        .refreshable { await reloadAll() }
        // 深く送ってから札を替えたら、新しい札は頭から（札の行を上端へ）。まだ送っていなければそのまま
        .onChange(of: tab) { _, _ in
            guard ProfileTabScroll.scrollsToRow(rowMinY: tabRow.minY, visibleTop: visibleTop) else { return }
            let anchor = UnitPoint(x: 0.5, y: ProfileTabScroll.anchorY(visibleTop: visibleTop, viewport: scrollHeight,
                                                                       rowHeight: tabRowHeight))
            withAnimation(ProfileTabMotion.animation(reduceMotion: reduceMotion)) {
                reader.scrollTo(ProfileTabScroll.rowID, anchor: anchor)
            }
        }
        }
    }

    /// 引き下げ・「もう一度試す」の読み直し。**重ねて走らせない**（続けて押すと古い回が
    /// 新しい回を上書きした・2026-10-02 のレビュー）
    private func reloadAll() async {
        guard !isReloading else { return }
        isReloading = true
        defer { isReloading = false }
        spotAttempt += 1
        await model.load(for: auth.userId)
        // 保存した写真の引き当て先（公開一覧）も読み直す。保存の ID は
        // **端末の控えを写すだけ**で、サーバーには聞き直さない——保存の一覧の
        // 読み取りも強い整合でなく（`userList.ts` の `readUserRows`）、外した
        // 直後に入れ替えると外した保存が控えに戻る（いいねで踏んだのと同じ形）。
        // サーバーに合わせるのは`AccountListSync`（起動・ログイン・裏から戻ったとき）だけ
        await loadFeed(force: true)
        refreshSavedIds()
    }

    /// 右上の設定（板: 44pt のガラスの丸）。**上のバーを出さないので、ここが入口**
    private var settingsButton: some View {
        // 読んであるプロフィールを渡す（設定の頭のアカウントの札が、開いたときからそろう・2026-12-10）
        NavigationLink { SettingsView(profile: model.profile) } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color.white)
                .frame(width: 44, height: 44)
                .jpGlass(in: Circle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, JPSpace.s)
        .accessibilityLabel(L("設定", "Settings"))
    }

    /// 見出し（板 v2 MyPage・MyPageNoCover。顔の段と名前の段は 2026-10-30 owner #415 の案 ①②）。
    ///
    /// **カバーの有る人も無い人も同じ並び**（以前は有無で編集の置き場が割れていた）:
    /// 1. 顔の段: 顔の右に数（投稿・フォロワー・フォロー中）。数は顔の下端にそろえる
    ///    ＝カバーがある人は、帯の下端に 44pt 重ねた 88pt の顔の下半分の横（黒い地の上）に乗る
    /// 2. 名前の段: 明朝 26 の名前、右端に「編集」（読み上げは「プロフィールを編集」）
    /// 3. 「@ユーザー名 · (線のピン)居住地」・ひとこと・BGM
    ///
    /// 顔の大きさは今までどおり、カバーがある人（額縁の人も）88pt・無い人 72pt
    private func header(_ profile: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            ProfileFaceRow {
                avatar(profile, side: bandShown ? ProfileCover.avatarSize : ProfileCover.compactAvatarSize)
                    .viewTypeBoundary()
                    // **板どおり黒の縁**（写真の上でも丸が割れない）。本人の色の輪は顔の中（`avatar` の `plain`）
                    .coverCutout(bandShown)
            } stats: {
                stats
                    .viewTypeBoundary()
                    // カバーが無い人は顔の段が右上の設定の丸と同じ高さに来る。丸の幅だけ右を空けて、
                    // 「フォロー中」を丸の下に潜らせない
                    .padding(.trailing, MyPageHeaderLayout.statsTrailingReserve(coverBand: bandShown || MyPageHeaderLayout.statsBelowFace(typeSize)))
            }
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                HStack(alignment: .center, spacing: MyPageHeaderLayout.nameEditGap) {
                    nameLine(profile)
                        .viewTypeBoundary()
                        .layoutPriority(1)
                    // 2026-11-12 owner 案 A（「メダル案 A だな」）: メダルを持っていて飾っていない人だけ、
                    // 名前の横に点線の丸。1.1.84 の「マイページは QR だけ変える」の例外（同じ行なので一度に決める）
                    if MyPageNameSlot.shows(profile) {
                        nameSlot().viewTypeBoundary()
                    }
                    // 2026-11-12（owner の決定・札 #545）: **名前の横に QR の印**
                    qrLink().viewTypeBoundary()
                    Spacer(minLength: 0)
                    editLink().viewTypeBoundary()
                }
                handleLine(profile)
                aboutLines(profile)
            }
            // UI テストのときだけ: 名前の行の当たりの張り出し（上下それぞれ）と、その元の1行の高さを値で出す
            // （2026-11-13 確かめ役: 名前が折り返すと張り出しが下の「@ユーザー名」の行に重なるかを、frame と合わせて見る）
            .overlay(alignment: .topLeading) {
                LayoutProbe(identifier: "mypage.name.probe",
                            value: String(format: "slack=%.1f lineHeight=%.1f", nameTapSlack, nameLineHeight))
            }
            // BGM はひとことの下の、見出しの中の曲の行（高さ 44、曲名と歌手名の2段・2026-12-10）。
            // 2026-10-21 までは数の下の札で、旅の記録の線と合わせて写真の格子を最初の画面の一番下まで押し下げていた
            bgmLine(profile)
        }
        .padding(.horizontal, ProfileV2.gutter)
        // カバーがあればアイコンを下端に重ねる（`ProfileCover.height` の帯に 88pt の丸を 44pt）。
        // 無ければ右上の設定の丸の高さから（板 MyPageNoCover・丸と並ぶ）
        .padding(.top, bandShown ? -ProfileCover.avatarOverlap : 0)
    }

    /// 自分の顔。**ストーリーがあれば輪を描き、押すと自分のストーリーから**（2026-10-22・`StoryAvatar`）。
    /// ストーリーが無いときだけ、選んだプロフィールの色の細い輪（2026-11-29 判断・`ProfileColorRing`。人のページと同じ。
    /// 黒い地で見えにくい色は出さない）
    private func avatar(_ profile: UserProfile, side: CGFloat) -> some View {
        StoryAvatar(userId: profile.userId, name: L("あなた", "You"), diameter: side) {
            FaceImage(profile: profile, url: profile.avatarURL(cacheBust: ProfileImageVersions.shared.token(for: profile.userId)))
                .background(WebTheme.card)
        } plain: {
            FaceImage(profile: profile, url: profile.avatarURL(cacheBust: ProfileImageVersions.shared.token(for: profile.userId)))
                .frame(width: side, height: side)
                .background(WebTheme.card)
                .clipShape(Circle())
                .profileColorRing(ProfileColorRing.shownColor(profile.themeColor, userId: profile.userId), probe: "mypage.colorRing")
        }
        .frame(width: side, height: side)
    }

    @ViewBuilder
    private func handleLine(_ profile: UserProfile) -> some View {
        if let line = ProfileLine.handleAndHome(username: profile.username,
                                                home: profile.homeLocation) {
            ProfileHandleLine(line: line, showsPin: true)
                .accessibilityIdentifier("mypage.handleLine")
        }
    }

    /// ひとこと。**持っているのに一度も出していなかった**。v2: 本文 15・text-2・行間 1.7
    private func aboutLines(_ profile: UserProfile) -> some View {
        ForEach(ProfileLine.about(status: profile.statusText, bio: profile.bio), id: \.self) { text in
            Text(text)
                .font(JPFont.body)
                .lineSpacing(6)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, JPSpace.xxs)
        }
    }

    /// 名前の段の右端の「編集」（2026-10-30 owner #415）。カバーの有無で置き場を割らない。
    /// 読み上げは「プロフィールを編集」のまま。目印は1つ（画面写真の試験が「読み込みが済んだ」の印に待つ）
    private func editLink() -> some View {
        NavigationLink { ProfileEditView() } label: {
            // v2: 線の副ボタン（真鍮の字と縁・見た目 36・当たり 44・`ProfileOutlinePill`）
            ProfileOutlinePill(title: MyPageHeaderLayout.editTitle)
        }
        .buttonStyle(.plain)
        // 名前が長くても「編集」は縮めない（名前の方を「…」で切る）
        .fixedSize()
        // 板（`margin: -7px 0`）どおり、当たりの 44 は名前の段の上下へ張り出し、段の高さは見た目の 36 で取る
        // （名前の行の `nameTapSlack` と同じ。段が 44 に伸びて下の行が押し下がらない）
        .padding(.vertical, -JPOutlineSize.inline.tapSlack)
        .accessibilityLabel(L("プロフィールを編集", "Edit profile"))
        // 実機の絵の道しるべ（見出しが描けた＝読み込みが済んだ目印）
        .accessibilityIdentifier("mypage.edit")
    }

    /// 名前の横の QR の印（2026-11-12・owner の決定・札 #545）。押すとプロフィールの QR（見せる／読み取る）。
    /// 黒地の上の手がかりなので真鍮（CLAUDE.md の owner の好み）。見た目は 17pt の印、当たりは 44。
    /// 段の高さは名前の行のまま（上下へ張り出す・`editLink` と同じ）
    private func qrLink() -> some View {
        Button { showQR = true } label: {
            Image(systemName: "qrcode")
                .font(.system(size: WebTheme.toolbarIconSize, weight: .regular))
                .foregroundStyle(WebTheme.accent)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -nameTapSlack)
        // 名前のすぐ右に寄せる（当たりの 44 の左の余白で、名前から離れすぎない）
        .padding(.leading, -JPSpace.s)
        .fixedSize()
        .accessibilityLabel(ProfileQRText.entryLabel)
        .accessibilityIdentifier("mypage.qr")
    }

    /// 名前の横にバッジを飾る入口（2026-11-12 owner 案 A・資料「名前の横のバッジの入口」）。
    /// **メダルを持っていて、名前の横に何も飾っていない人だけ**（`MyPageNameSlot.shows`）。押すと名前の行と同じ
    /// 選ぶ画面（`NameSideBadgeView`）。形はハイライトの「新規」・選ぶ画面の「なし」と同じ「ここに足せる」の点線の丸。
    /// 2026-11-12 判断: **真鍮にしない**（白 35% の点線と白 85% の＋）——隣に真鍮の QR の印があり、真鍮が2つ並ぶと
    /// 合図が割れる。見た目 22pt、当たり 44pt。段の高さは名前の行のまま（上下へ張り出す・`qrLink` と同じ）
    private func nameSlot() -> some View {
        Button { showNameSide = true } label: {
            ZStack {
                Circle()
                    .strokeBorder(Color.white.opacity(MyPageNameSlot.ringOpacity),
                                  style: StrokeStyle(lineWidth: MyPageNameSlot.ringLineWidth, dash: MyPageNameSlot.dash))
                Image(systemName: "plus")
                    .font(.system(size: MyPageNameSlot.plusSize, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(MyPageNameSlot.plusOpacity))
            }
            .frame(width: MyPageNameSlot.side, height: MyPageNameSlot.side)
            // 丸は当たりの右端に置き、当たりの余りは左（名前の行の上）へ張り出す。名前の行も同じ画面を開くので
            // 重なっても押し違いにならない。右は QR の当たり（44）と重ねない
            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -nameTapSlack)
        // 印と丸の間は資料の模型どおり 6pt（段の間 12 を打ち消し、当たりの余りの分だけ左へ）
        .padding(.leading, -(JPSpace.s + MyPageNameSlot.leadingPull))
        .fixedSize()
        .accessibilityLabel(MyPageNameSlot.label)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("mypage.nameSlot")
    }

    /// 名前の行（板 05c・BadgePicker）: 明朝 26 の名前 → 公式の封印 → Pro マーク → 選んだバッジ。
    /// **行ごと押すと名前の横の画面**（バッジを選ぶ・Pro マークの形を選ぶ）。押せる高さは 44pt、
    /// 並びの上では今までの行の高さのまま（上下に張り出す）
    private func nameLine(_ profile: UserProfile) -> some View {
        Button { showNameSide = true } label: {
            HStack(spacing: 4) {
                // 名前は3行まで折り返す（板 06「名前は3行まで折り返す、切らない」）。
                // 2026-11-13 デザインの点検: 1行に限っていたので、大きい文字では右の QR・編集に押されて「とて…」と2字で切れた
                Text(profile.name)
                    .font(JPFont.screenTitle)
                    .foregroundStyle(Color.white)
                    .lineLimit(MyPageNameLine.maxLines)
                NameMarks(profile: profile, nameSize: 26, relativeTo: .title, fit: .mincho, showsBadge: true)
            }
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
            .padding(.vertical, -nameTapSlack)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MyPageNameLine.label(profile))
        .accessibilityHint(L("名前の横のバッジを選ぶ", "Choose the badge next to your name"))
        // 画面の見出しは名前（人のページと同じ）
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("mypage.nameLine")
    }

    /// 名前の行の、見た目より外へ押せる範囲を張り出す量（上下それぞれ）。
    /// **44pt に足りない分だけ**張り出し、並びの高さは変えない。明朝 26 の行は既定の文字の
    /// 大きさで約 36pt（実機で測っていない）。文字を大きくして行が 44pt を超えたら張り出さない
    /// ——超えても張り出すと、下の「@ユーザー名」の行に重なる
    private var nameTapSlack: CGFloat { max(0, (WebTheme.minTapTarget - nameLineHeight) / 2) }

    /// 数の並び（板 05c: 投稿・フォロワー・フォロー中の3列・数字（`JPFont.statNumber`）と名前）。
    /// **顔の右**（`header` の顔の段・2026-10-30 owner #415。字を大きくしている人では顔の下）。列は残りの幅を三等分（間 8）し、押せる高さは 44pt
    private var stats: some View {
        ProfileStatColumns {
            ProfileStatCell(value: ProfileLine.statValue(model.photoCount), label: L("投稿", "Posts"), unit: ProfileLine.postUnit)
            NavigationLink {
                FollowListView(userId: model.profile?.userId ?? auth.userId ?? "", kind: .followers,
                               knownProfile: model.profile)
            } label: {
                ProfileStatCell(value: ProfileLine.statValue(model.followerCount), label: L("フォロワー", "Followers"),
                                unit: ProfileLine.personUnit)
            }
            .buttonStyle(.plain)
            NavigationLink {
                FollowListView(userId: model.profile?.userId ?? auth.userId ?? "", kind: .following,
                               knownProfile: model.profile)
            } label: {
                ProfileStatCell(value: ProfileLine.statValue(model.followingCount), label: L("フォロー中", "Following"),
                                unit: ProfileLine.personUnit)
            }
            .buttonStyle(.plain)
        }
        // 試験が「顔の右に並ぶ」を測る目印（中の3つはそれぞれ読み上げる）
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mypage.stats")
    }

    /// 旅の記録の一行（2026-12-28・`TravelSummaryCard`）: 小さい日本地図・行った県・国と地域・旅した距離。押すと旅の記録の
    /// 画面（写真をつないだ線と、行った県の札）。2026-12-02 の高さ 64 の札は、枠が場所を取るのでやめた。
    ///
    /// マイページは**自分の写真すべて**から作る（今までどおり・人のページは公開写真だけ）。写真を読み終えるまでは骨組み、
    /// 読めなければ「読み込めませんでした」と「もう一度」。計算は控えから（写真が変わったときだけ数える・`MyPageTabMemo`・2026-10-28）
    private var travelSummary: some View {
        let summary: ProfileTravelRecord.Summary?
        switch model.photoCount {
        // 人が替わった直後の一瞬は、写真がまだ前の人のもの。次の人の分として数えない
        case .loaded where model.activeUser == auth.userId:
            // UI テストのときだけ: 旅の記録が0の姿を撮る（`-JPPreviewNoTravel`・Release では必ず false）
            summary = PreviewSession.forcesNoTravel ? ProfileTravelRecord.Summary(photos: [])
                                                    : tabMemo.travelSummary(model.photos)
        case .loaded, .pending, .failed:
            summary = nil
        }
        // 読めなかった回は、押した先の旅の記録の画面に失敗の状態と「もう一度」（引き下げと同じ読み直し）
        return TravelSummaryCard(summary: summary, failed: model.photoCount == .failed,
                                 isMine: true, userId: auth.userId,
                                 retrying: isReloading, retry: { Task { await reloadAll() } },
                                 myPhotos: model.photos, publicPhotos: feed)
    }

    /// プロフィールのBGM（モック2-4）。
    ///
    /// **入れている人にだけ出す。** サーバーは前から `songs` を返していて、
    /// アプリが復号していなかっただけだった（⛔ にしていたのは誤り）。
    /// 曲は `MusicPreviewPlayer` に通す——**専用の再生器を作らない**
    /// （画面をまたいだ操作は `MiniPlayerBar` が受け持っている）。
    ///
    /// 見た目は `ProfileBgmLine`（再生器の見張りを行の中に閉じる）。**見出しの中の曲の行（高さ 44、曲名と歌手名の2段）**
    /// （2026-10-21 判断・左右の余白は見出しが持つ）。2026-12-02（札 #794・案 A）: 札をやめ、
    /// 「[ジャケット] 曲名と歌手名 …… Apple Music で聴く ↗」の行にした（リンクは審査 5.2.5 のため行の右に残す）。
    /// 2026-12-10（owner「曲の枠は少し小さすぎる」）: 行を 44 にし、ジャケット 44・曲名と歌手名の2段にした。
    /// 2026-12-14（owner「曲5個くらい」「カルーセルみたいにスワイプ」）: 2曲以上は同じ行を横に送る `ProfileBgmCarousel`
    /// （場所と高さは1曲のときと同じ）
    @ViewBuilder
    private func bgmLine(_ profile: UserProfile) -> some View {
        // UI テストのときだけ: 曲の無い姿を撮る（`-JPPreviewNoSong`・Release では必ず false）
        let songs = profile.bgmSongs
        if !songs.isEmpty, !PreviewSession.forcesNoSong {
            ProfileBgmCarousel(songs: songs)
        }
    }

    /// ストーリーハイライト（モック2-5）。
    ///
    /// **サーバーにある本物の輪**（`api-user/src/highlights.ts`）。
    /// 以前はここに「旅の一冊」の丸い並びを出していた——サーバーに
    /// ハイライトが無かったので、いちばん近いものを当てていた。
    /// develop でハイライトそのものが入ったので、本物に差し替える。
    /// **旅の一冊は消していない**（下のタブの「旅の記録」から入る）。
    ///
    /// 2026-12-02（札 #794・案 A）: **0件の間は列を出さない**（空の「新規」の丸だけの列が格子を押し下げていた）。
    /// 1件目はプロフィールの編集（名前の段の「編集」）の「ハイライトを作る」から。1件以上あれば今までどおり「新規」も並ぶ
    @ViewBuilder
    private var highlightsRow: some View {
        if let userId = auth.userId {
            HighlightsRow(userId: userId, isMine: true, bottomGap: 14)
        }
    }

    /// お気に入り＝**保存した写真**（板 05c のタブ「お気に入り」・しおりの印・板 35）。
    ///
    /// 以前の中身はいいねした写真で、見出し（英語は "Saved"）と食い違い、
    /// 保存した写真を見返す場所がどこにも無かった（2026-09-26 のキャンバスとの
    /// 突き合わせ 6・8）。いいねした写真はメニューと、この欄の一番上の行から開く（`FavoritesView`）。
    ///
    /// 2026-12-21 判断（板 18e・ひゃんさんの許可）: 一番上に「いいねした写真」の行を置く（前は保存の下の一行の文で
    /// 「メニューの『いいねした写真』」と案内していた）。押す回数 3（≡、いいねした写真…）→ 2（保存、行）
    @ViewBuilder
    private var favoritesArea: some View {
        likedPhotosRow
        savedPhotosArea
    }

    /// 保存のタブの一番上の「いいねした写真」の行（板 18e）。メニューの行と同じ行き先・同じ呼び名
    private var likedPhotosRow: some View {
        NavigationLink { FavoritesView() } label: {
            HStack(spacing: JPSpace.s) {
                Image(systemName: "heart")
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityHidden(true)
                Text(Labels.Navigation.favorites)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: JPHeight.secondaryButton)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, ProfileV2.gutter)
        .accessibilityIdentifier("mypage.likedPhotos")
    }

    /// 保存した写真の格子（空・読み込み中・失敗の形も）
    @ViewBuilder
    private var savedPhotosArea: some View {
        // ブロック・通報した人の写真を落とす（`FavoritesView` と同じ）
        // **先に公開一覧を絞ってから引き当てる**。引き当ててから
        // 絞ると、公開一覧の古い写しが先に当たって落ち、自分の非公開の写し（新しい方）が
        // 使われずに、非公開にした自分の写真が保存から消えた
        // 計算は控えから（入力が変わったときだけ計算し直す・`MyPageTabMemo`）
        let publicPool = tabMemo.visibleFeed(feed, hidden: dropped)
        let saved = tabMemo.savedPhotos(ids: savedIds, publicPool: publicPool, mine: model.photos)
        if let emptyState = savedEmptyState {
            switch emptyState {
            case .loading:
                // v2: 読み込みは中身と同じ形の骨格（0.3 秒より早ければ出さない）
                JPLoadingState(kind: .photoGrid(count: 9, aspect: ProfileV2.gridAspect))
            case .none:
                // 2026-10-16: 保存は写真の詳細のしおりから。写真に出会う所（ホーム）へ1手
                EmptyState(icon: "bookmark", title: MyPageEmpty.savedTitle, message: MyPageEmpty.savedMessage,
                           actionTitle: MyPageEmpty.browseTitle, actionIdentifier: "mypage.emptySaved") {
                    tabRouter.openHome()
                }
            case .nothingShown:
                EmptyState(icon: "bookmark", title: LikedPhotos.nothingShownMessage, message: MyPageEmpty.savedGoneMessage,
                           actionTitle: MyPageEmpty.browseTitle, actionIdentifier: "mypage.savedGone") {
                    tabRouter.openHome()
                }
            case .unresolved:
                ErrorBanner(title: MyPageEmpty.savedFailedTitle, message: Labels.Common.checkConnection) {
                    Task {
                        await loadFeed()
                        await model.load(for: auth.userId)
                    }
                }
            }
        } else {
            // 保存は他人の写真と自分の写真が混ざる。公開一覧から引き当てた写真だけ
            // 個別ページが在る（`LikedPhotos.fromPublicFeed`）
            let isPublic = LikedPhotos.fromPublicFeed(publicPool)
            // 板 v2 MyPage（保存）: 投稿と同じ 3 列・縦長 4:5 の格子と、何の一覧かの一行
            LazyVGrid(columns: columns, spacing: ProfileV2.gridSpacing) {
                ForEach(saved) { photo in
                    PhotoZoomButton(photo: photo) { space in
                        ZoomedPhotoPage(photo: photo, fromPublicFeed: isPublic(photo), context: saved, space: space)
                            .open(in: $openedPhoto)
                    } label: {
                        PhotoFrame(photo: photo, aspect: ProfileV2.gridAspect, corner: 0)
                            .background(WebTheme.card)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(PhotoSpoken.label(photo))
                    .accessibilityIdentifier("mypage.saved.photo")
                }
            }
            // 押したマスから写真の詳細が広がる（`PhotoZoom`）
            .photoZoomScope(saved)
            Text(L("保存した写真。あなただけに見え、作者には届きません",
                   "Photos you saved. Only you can see them, and the photographer isn't notified."))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, ProfileV2.gutter)
        }
    }

    /// 保存のタブに写真が1枚も並ばない理由（並ぶなら nil）
    private var savedEmptyState: LikedPhotos.EmptyState? {
        let publicPool = tabMemo.visibleFeed(feed, hidden: dropped)
        guard tabMemo.savedPhotos(ids: savedIds, publicPool: publicPool, mine: model.photos).isEmpty else { return nil }
        return LikedPhotos.emptyState(idCount: savedIds.count, loaded: feedLoaded && !model.isLoading, failed: feedFailed)
    }

    /// 自分の写真の初回が取れていない回も「取れていない」（非公開の写真・一覧に
    /// まだ載っていない投稿の撮影地は、公開一覧からは引けない）
    private var wishlistSourceFailed: Bool { feedFailed || model.errorMessage != nil }

    /// 行きたい場所のタブに何を出すか。**「まだ無い」と「取れていない」を分ける**（`ProfileSections`）。
    /// 数えるのは撮影地の行とスポットの行の両方。「取れていない」は
    /// **公開一覧の読み込みの失敗**で決める（件数の食い違いでは決めない）
    private var wishlistState: ProfileSections.WishlistState {
        let pool = tabMemo.wishlistPool(own: model.photos, feed: feed, hidden: dropped)
        let official = tabMemo.officialWishRows(keys: wishIds, index: spotIndex)
        let shown = tabMemo.wantedPlaces(keys: wishIds, pool: pool).count + official.rows.count
        // 読み直しのたびに輪へ戻さない（一度読めたら「読めた」）
        return ProfileSections.wishlist(wantedCount: shown, savedIdCount: wishIds.count,
                                        loaded: feedLoaded && model.hasLoadedPhotos, sourceFailed: wishlistSourceFailed,
                                        spots: official.phase)
    }

    /// 行きたい場所（モック2）。**サーバーの一覧の控え**（`WishlistStore`・`/user/spots`）。
    /// Web の「行きたい場所」と同じ一覧なので、「この端末に覚えています」の注記は外した
    @ViewBuilder
    private var wishlistArea: some View {
        // **撮影地から導いた地点**のうち、「行きたい」に入れたもの。
        // 🔴 **公開一覧（`feed`）と自分の写真を合わせて導く**（`ProfileSections.wishlistPool`）。
        // 「行きたい」は地図などで**他人の写真**から押すのがふつうで、自分の写真だけでは出ない
        // **ブロック・通報した人の写真を外してから導く**（お気に入りと同じ `dropped`）。
        // `feed` が絞られるのは取った時点だけで、その後のブロックも、同期の前に
        // 返った一覧も素通りして、行のサムネに出ていた
        // **自分の写真は落とさない**（`wishlistPool(own:feed:hidden:)`・main 側の決まり）
        // 計算は控えから（入力が変わったときだけ計算し直す・`MyPageTabMemo`）
        let unfiltered = tabMemo.unfilteredWishlistPool(own: model.photos, feed: feed)
        let pool = tabMemo.wishlistPool(own: model.photos, feed: feed, hidden: dropped)
        let wanted = tabMemo.wantedPlaces(keys: wishIds, pool: pool)
        // 「一部を読み込めませんでした」を数える側は**絞る前**で引く——ブロックした人の
        // 写真にしか無い撮影地は、読み込めていないのではなく見せないだけ
        // （公開一覧の失敗のときしか使わないので、そのときだけ導き直す）
        let reachable = feedFailed
            ? tabMemo.unfilteredWantedPlaces(keys: wishIds, pool: unfiltered).count
            : wanted.count
        let sourceFailed = wishlistSourceFailed
        // 台帳の撮影スポット（`SPOT-<slug>`）。索引と突き合わせて名前を引く。
        // 名前がまだ分からない場所は行にせず、読んでいるか読めなかったかを言う（`WishSpotIndex`）
        let official = tabMemo.officialWishRows(keys: wishIds, index: spotIndex)
        let officialRows = official.rows
        let spotBand = WishSpotIndexBand(phase: official.phase, hasSpots: !officialSpots.isEmpty) { spotAttempt += 1 }
        // 行きたい場所に行けた（札 #710 の案1）: 自分の写真と鍵を毎回突き合わせて導く（保存しない）
        let visits = tabMemo.wishVisits(keys: wishIds, mine: model.photos, spots: officialSpots)
        VStack(alignment: .leading, spacing: 10) {
            switch wishlistState {
            case .loading:
                // v2 WishlistTab B2: 行と同じ形の骨格
                JPLoadingState(kind: .rows)
                    .padding(.horizontal, ProfileV2.gutter)
            case .couldNotLoad:
                // 地図とシートの行きたい場所と同じ失敗の形
                WishPlacesError(phase: official.phase, isLoadingPhotos: isReloading) {
                    Task { await reloadAll() }
                }
            case .empty:
                // v2 WishlistTab B1: 何が無いか（明朝の見出し）→ どうすれば埋まるか → 一手
                // 2026-10-16: 見出しと本文で「まだありません」を重ねない（本文は「どうすれば埋まるか」だけ）
                EmptyState(icon: "flag", title: L("行きたい場所はまだありません", "No places yet"),
                           message: MyPageEmpty.wishlistMessage,
                           actionTitle: FindSpotsButton.title, actionIdentifier: FindSpotsButton.identifier,
                           actionHint: FindSpotsButton.hint) {
                    tabRouter.openMap()
                }
            case .list:
                // 先頭に「この中から旅行プランを作る」（2026-12-11 札 #875・12-02 の決定）。押すと行きたい場所を全部選んだ状態で
                // 日付の画面（ホームの先頭の旅行プランの札と同じ行き先・押す回数 1）。写真のある画面の主ボタン＝白
                Button {
                    showWishlistCreate = true
                } label: {
                    Text(MyPageWishlistText.makeTrip)
                        .jpPillButton(.main(onPhoto: true))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, ProfileV2.gutter)
                .accessibilityIdentifier("mypage.wishlistTrip")
                // 「地図で見る」（保存を地図で見る・2026-10-03）。並べるのは下の一覧と同じ行
                wishlistMapLink(SavedSpotsMap.split(places: wanted, officialRows: officialRows),
                                pool: pool,
                                photosKnown: !sourceFailed && feedLoaded && model.hasLoadedPhotos,
                                // 伏せた場所があるうちは、行けた数を決められない
                                progress: official.withheld > 0 ? nil
                                    : WishVisit.progress(visited: visits.count, total: wanted.count + officialRows.count),
                                withheld: official.withheld, spotBand: spotBand)
                    // 前から行っていた場所は、次の投稿で「行けました」と言わない（`WishVisitMemory`）
                    .task(id: visits.keys.sorted()) { WishVisitMemory().note(visits.keys, for: auth.userId) }
                // 公開一覧の失敗（自分の写真の失敗は上の一行が既に言う）か、観光スポットを読めていないとき
                if let note = ProfileSections.wishlistPartlyMissing(shownCount: reachable + officialRows.count + official.withheld,
                                                                    savedIdCount: wishIds.count, sourceFailed: feedFailed)
                    ? L("一部の場所を読み込めませんでした。引き下げて読み直してください", "Some places couldn't be loaded. Pull to refresh.")
                    : spotBand.title {
                    HStack(spacing: 8) {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(official.phase == .catchingUp && !feedFailed ? WebTheme.text2 : WebTheme.danger)
                        Spacer(minLength: 0)
                        // 引き下げを知らない人にも出口を（2026-10-02 の調査）
                        RetryButton(isBusy: isReloading || spotBand.isBusy, compact: true) { Task { await reloadAll() } }
                    }
                    .padding(.horizontal, ProfileV2.gutter)
                }
                // 2026-12-21（最高の案「新しい案」4）: まだ行っていない所を上に、行った所を下に（撮影地とスポットをまたいで）。
                // 行を長押しすると「地図で見る」「行きたい場所から外す」（見た目は変えない）。
                // 「旅行プランに入れる」はマイページに置かない（2026-11-10 owner「マイページはかえなくていい」・札 #519）
                ForEach(wanted.filter { visits[$0.slug] == nil }) { place in
                    wantedPlaceLink(place, pool: pool, visit: nil).viewTypeBoundary()
                }
                ForEach(officialRows.filter { visits[$0.key] == nil }) { row in
                    officialRowLink(row, pool: pool, visit: nil, photosKnown: !sourceFailed && feedLoaded && model.hasLoadedPhotos)
                        .viewTypeBoundary()
                }
                ForEach(wanted.filter { visits[$0.slug] != nil }) { place in
                    wantedPlaceLink(place, pool: pool, visit: visits[place.slug]).viewTypeBoundary()
                }
                ForEach(officialRows.filter { visits[$0.key] != nil }) { row in
                    officialRowLink(row, pool: pool, visit: visits[row.key],
                                    photosKnown: !sourceFailed && feedLoaded && model.hasLoadedPhotos)
                        .viewTypeBoundary()
                }
            }
        }
    }

    /// 撮影地の行きたい場所の行（押すと撮影地の頁・長押しで地図と外す）
    private func wantedPlaceLink(_ place: DerivedSpot.Place, pool: [Photo], visit: Photo?) -> some View {
        NavigationLink {
            SpotDetailView(spot: place, photos: pool)
        } label: {
            wishlistRow(place, visit: visit).viewTypeBoundary()
        }
        .buttonStyle(.plain)
        .contextMenu {
            wishMenu(name: LocationMatch.display(place.label), key: place.slug, onMap: true)
        }
    }

    /// 台帳のスポットの行。**索引に無い鍵は行だけ**（開く先が無い・長押しは外すだけ）
    @ViewBuilder
    /// `photosKnown`: pool には自分の写真が混ざり、公開一覧が取れなくても空にならない。pool の空では決めず、読み込みの状態だけで決める
    private func officialRowLink(_ row: OfficialWishlist.Row, pool: [Photo], visit: Photo?, photosKnown: Bool) -> some View {
        if let spot = row.spot {
            NavigationLink {
                OfficialSpotView(spot: spot, spots: officialSpots, photos: pool, photosKnown: photosKnown)
            } label: {
                officialWishlistRow(row, visit: visit).viewTypeBoundary()
            }
            .buttonStyle(.plain)
            .contextMenu { wishMenu(name: row.name, key: row.key, onMap: true) }
        } else {
            officialWishlistRow(row, visit: visit)
                .viewTypeBoundary()
                .contextMenu { wishMenu(name: row.name, key: row.key, onMap: false) }
        }
    }

    /// 行きたい場所の行の長押し（最高の案「新しい案」4・2026-12-21）。外すは行の旗と同じ動き
    @ViewBuilder
    private func wishMenu(name: String, key: String, onMap: Bool) -> some View {
        if onMap {
            Button {
                TabRouter.shared.openMap(query: name)
            } label: {
                Label(L("地図で見る", "Show on map"), systemImage: "map")
            }
        }
        Button(role: .destructive) {
            Task {
                let outcome = await WishlistSync.set(key, wanted: false, store: wishlist, service: environment.savedSpots)
                if let notice = WishlistSync.removalNotice(for: outcome) { toasts.show(notice.text, kind: notice.kind) }
            }
        } label: {
            Label(L("行きたい場所から外す", "Remove from list"), systemImage: "flag.slash")
        }
    }

    /// 「地図で見る」の小さな文字ボタン（板 DesignSystem「『地図で見る』など小さな文字ボタンは
    /// min-height 44」）。黒地の上の手がかりなので真鍮（owner の好み「デザインの箇所は白より真鍮」）。
    /// 件数は数なので白（数は合図ではない・CLAUDE.md の実例）
    private func wishlistMapLink(_ split: SavedSpotsMap.Split, pool: [Photo], photosKnown: Bool,
                                 progress: String? = nil, withheld: Int = 0, spotBand: WishSpotIndexBand? = nil) -> some View {
        HStack(spacing: JPSpace.s) {
            // v2 WishlistTab: 節の見出しは眉（真鍮＋消える線）。見出しの読み上げは部品が付ける
            JPEyebrowLine(L("すべての行きたい場所\u{2002}\(split.count + withheld)", "All places\u{2002}\(split.count + withheld)"))
            // 行けた数（札 #710 の案1）。数は合図ではないので白の濃淡（text3）・等幅の数字。順位や目標は言わない
            if let progress {
                Text(progress)
                    .font(JPFont.mono(JPTypeScale.caption, relativeTo: .caption))
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityIdentifier("mypage.wishVisitedCount")
            }
            NavigationLink {
                SavedSpotsMapView(split: split, officialSpots: officialSpots, photos: pool,
                                  photosKnown: photosKnown, spotBand: spotBand)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "map")
                        .font(.footnote)
                        .accessibilityHidden(true)
                    Text(L("地図で見る", "View on map"))
                        .font(.footnote.weight(.semibold))
                }
                .foregroundStyle(WebTheme.accent)
                .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("行きたい場所を地図で見る", "View places on a map"))
            .accessibilityIdentifier("mypage.wishlistMap")
        }
        .padding(.horizontal, ProfileV2.gutter)
    }

    /// 台帳のスポットの行。撮影地の行と同じ並び。
    ///
    /// 🔴 **台帳に写真（Wikimedia Commons）があれば表紙に敷く**（2026-10-03 owner「ピンだけで悲しい」）。
    /// 写真の無い行（索引に無い鍵・写真の無いスポット）だけ印を出す。出典は開いた先の
    /// スポットの画面に出る（地図の一覧の丸い写真と同じ扱い・`PhotoMapView.spotRow`）。
    /// 小さな枠なので**縮めて読む**（元の画像をそのまま展開しない）
    private func officialWishlistRow(_ row: OfficialWishlist.Row, visit: Photo? = nil) -> some View {
        HStack(spacing: 12) {
            Group {
                if let visit {
                    // 行けた場所は、自分の写真に替える（札 #710 の案1）
                    DownsampledRemoteImage(url: visit.gridImageURL, contentMode: .fill,
                                           aspectRatio: visit.aspectRatio.map { CGFloat($0) },
                                           assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                } else if let photo = row.spot?.photo {
                    // 台帳の写真は縦横比を持たないので、2:1 までの形と見込んで読む（56pt なら 512px）
                    // 縮小版があればそれを読む（無い・読めなければ元の画像・`SpotThumbImage`）
                    SpotThumbImage(image: photo, assumedRatioLimit: 2)
                } else {
                    // 写真の無い行は真鍮の旗の札（板 v2 WishlistTab「無ければ真鍮の旗の札」・黒地の上）
                    Image(systemName: "flag")
                        .font(.title3)
                        .foregroundStyle(WebTheme.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(WebTheme.card)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                // v2: 場所の名前は明朝（下限の 18。板の 16 は明朝の下限を割るので上げた）
                Text(row.name)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                if let visit {
                    WishVisitedLine(photo: visit)
                } else {
                HStack(spacing: 6) {
                    if let region = row.regionLabel {
                        Text(region)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                    if row.spot?.isDraft ?? false {
                        Text(L("下書き", "Draft"))
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                }
            }
            Spacer(minLength: 8)

            // **一覧からも外せる。** 索引に無い鍵はここでしか外せない
            Button {
                // ログイン中はサーバーからも外す。失敗したら戻して知らせる（`WishlistSync`）
                Task {
                    let outcome = await WishlistSync.set(row.key, wanted: false, store: wishlist,
                                                         service: environment.savedSpots)
                    if let notice = WishlistSync.removalNotice(for: outcome) {
                        toasts.show(notice.text, kind: notice.kind)
                    }
                }
            } label: {
                // v2 WishlistTab: 外すのは真鍮の旗（行きたい＝旗・`PhotoTripSection` と同じ印）。
                // 黒地の上なので真鍮。いいねのハート（白）と紛れない
                Image(systemName: "flag.fill")
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.accent)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("\(row.name)を「行きたい」から外す", "Remove \(row.name)"))
        }
        .padding(.horizontal, ProfileV2.gutter)
        .frame(minHeight: 72)
        .overlay(alignment: .bottom) { wishlistDivider }
        .accessibilityIdentifier("mypage.officialWish")
    }

    private func wishlistRow(_ spot: DerivedSpot.Place, visit: Photo? = nil) -> some View {
        // 行けた場所は自分の写真を出す（札 #710 の案1）。ほかは**いちばん多く押された1枚**（数えた値）
        let cover = visit ?? spot.cover
        return HStack(spacing: 12) {
            DownsampledRemoteImage(url: cover?.gridImageURL, contentMode: .fill,
                                       aspectRatio: cover?.aspectRatio.map { CGFloat($0) },
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                .frame(width: 56, height: 56)
                .background(WebTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))

            VStack(alignment: .leading, spacing: 2) {
                Text(LocationMatch.display(spot.label))
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                let place = spot.broader.map { LocationMatch.display($0) }.joined(separator: L("、", ", "))
                if let visit {
                    WishVisitedLine(photo: visit)
                } else if !place.isEmpty {
                    Text(place)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)

            // **一覧からも外せる。** 外すのに詳細まで行かせない
            Button {
                // ログイン中はサーバーからも外す。失敗したら戻して知らせる（`WishlistSync`）
                Task {
                    let outcome = await WishlistSync.set(spot.slug, wanted: false, store: wishlist,
                                                         service: environment.savedSpots)
                    if let notice = WishlistSync.removalNotice(for: outcome) {
                        toasts.show(notice.text, kind: notice.kind)
                    }
                }
            } label: {
                // v2 WishlistTab: 外すのは真鍮の旗（行きたい＝旗・`PhotoTripSection` と同じ印）。
                // 黒地の上なので真鍮。いいねのハート（白）と紛れない
                Image(systemName: "flag.fill")
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.accent)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("\(LocationMatch.display(spot.label)) を「行きたい」から外す", "Remove \(LocationMatch.display(spot.label))"))
        }
        .padding(.horizontal, ProfileV2.gutter)
        .frame(minHeight: 72)
        .overlay(alignment: .bottom) { wishlistDivider }
    }

    /// 行の間の線（板 v2 の `.sr`: 下に白 8%）。端の 16 から引く
    private var wishlistDivider: some View {
        Rectangle()
            .fill(WebTheme.hairline)
            .frame(height: JPStroke.hairline)
            .padding(.horizontal, ProfileV2.gutter)
    }

    /// 整理案 05c の4つ（投稿 / 旅の記録 / 行きたい場所 / お気に入り）。
    /// 見た目は人のページと同じ下線の札（`ProfileTabBar`）
    /// 区分の札。`stuck` は上に留まった姿（地を黒 100%・下の線を白 12%・2026-10-30 owner 採用 #418）
    /// 2026-11-13 owner 承認（#187・案 B「絵と字」）: 幅を4つに等しく割り、印の下に名前・高さ 56。
    /// 払っている間、線が指に付いてくる（中身の横の量 `tabPager.drag` を見る）
    private func tabPicker(stuck: Bool) -> some View {
        ProfileTabBar(tabs: ProfileTab.tabs(isMe: true), selection: $tab, stuck: stuck,
                      iconColumns: true, follow: tabPager.drag)
    }

    /// 上に留まった区分の札（流れている元の行が見えている上端を越えている間だけ重ねる）。
    ///
    /// 2026-10-30 判断（確かめ役の見直し）: `LazyVStack` の節の見出しで留めると、上の段（カバー・ハイライト）が
    /// 画面外で作り直され、戻るたびに読み直しが走った。中身は `VStack` のまま、札だけを重ねて描く。
    /// 横の払い: 重ねた札はスクロールの外なので、縦の送りに足すパン（`ProfileTabSwipe`）は届かない。
    /// 2026-10-31（#426）: ホームの留まった札と同じく SwiftUI の指の操作（`ProfileTabOverlaySwipe`）で受け、
    /// 中身と横の量の箱を分け合う——札の行の上で払っても中身が指に付いてくる（ホームと手ざわりを割らない）
    private var pinnedTabRow: some View {
        tabPicker(stuck: true)
            .modifier(ProfileTabOverlaySwipe(tabs: ProfileTab.tabs(isMe: true), selection: $tab, control: tabPager))
            // 札の目印（`profile.tab.*`）は中に残す（入れ物の目印で上書きしない）
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mypage.tabs.pinned")
    }

    // 横の払いは `ProfileTabSwipe`（札の行と中身の両方・人のページと同じ部品・2026-10-24）。
    // 中身は指に付いてくる（2026-10-28・UIKit のパンで縦の送りと向きを分ける）

    /// 旅の記録（旅の一冊の棚）。**自分の写真から**その場でまとめる（`TripBook.shelfTrips`）
    /// ——日付で束ねるのは公開写真だけ。1つの投稿にまとめた束は非公開でも一冊（自分だけの印付き）。
    /// マイページは本人にしか出ない
    /// 棚は `TripShelfList`。**旅の一覧の画面（`TripsView`）はここへ畳んだ**
    /// ——入口がマイページの札1つだけだった
    @ViewBuilder
    private var tripsArea: some View {
        // 計算は控えから（入力が変わったときだけ計算し直す・`MyPageTabMemo`）
        let trips = tabMemo.shelfTrips(model.photos)
        // 端末の写真の一冊（2026-10-16・`DeviceTripSection`）。投稿済みの日がある旅は外す
        let posted = tabMemo.postedShots(model.photos)
        // **旅の道具はタブの頭に置く**（札 #714・2026-11-23 owner 決定）。旅が何冊増えても道具の位置は変わらない
        tripToolsCard
        if trips.isEmpty && model.isLoading {
            // **読み込み中に「空」の文言を出さない**（初回は写真がまだ0枚）。v2: 行の骨格
            JPLoadingState(kind: .rows)
                .padding(.horizontal, ProfileV2.gutter)
        } else {
            // 公開一覧に載っている写真だけ個別ページが在る（`LikedPhotos.fromPublicFeed`）
            MyPageTripsShelf(deviceTrips: deviceTrips, trips: PreviewSession.tripShelfSample(trips, photos: model.photos),
                             posted: posted,
                             isPublic: LikedPhotos.fromPublicFeed(tabMemo.visibleFeed(feed, hidden: dropped)),
                             photos: model.photos, onNewTrip: { showWishlistCreate = true })
        }
    }

    /// 旅の記録のタブの頭の、**荷札の道具の列**（札 #714・2026-11-23 owner 決定・案の頁「旅の道具の入口」）。
    ///
    /// 2026-10-07 に縦の札の行で置いた入口を、荷札の列に替えた。旅の一冊の下にあると旅が増えるほど道具が下がった（約1.5画面）。
    /// 並びは決まった順（`TripTool`）。
    ///
    /// 2026-12-11 判断（札 #875 の3・owner 承認）: 荷札は旅行プランと共同アルバムの2つにした。
    /// すれちがい帳と旅のトランクは ≡ のメニューの「旅の楽しみ」へ移した（トランクの件数の点もそちらへ・`SiteMenuDot`）。
    /// 2026-12-21 判断（板 18e・ひゃんさんの許可）: 旅のスタンプ帳を3つ目に足した。3つは幅に収まらないので**横に送る列**にし、
    /// 右の端を薄くして送れると分かるようにする（`TripTool.fadeWidth`）。列の終わりにも同じ幅の余白を足し、送り切ったら
    /// 最後の札は薄くならない。大きな字では縦に積む（横の列では名前が折れて札が伸びる）
    private var tripToolsCard: some View {
        Group {
            if TripTool.wrapsTags(isAccessibilitySize: typeSize.isAccessibilitySize) {
                VStack(spacing: TripToolTag.spacing) { tripToolTags }
                    .padding(.horizontal, ProfileV2.gutter)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: TripToolTag.spacing) { tripToolTags }
                        .padding(.leading, ProfileV2.gutter)
                        .padding(.trailing, ProfileV2.gutter + TripTool.fadeWidth)
                }
                .mask {
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: TripTool.fadeWidth)
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("旅の道具", "Travel tools"))
    }

    /// 荷札の印の色（旅行プランは真鍮・ほかは字と同じ白）
    private func tagTint(_ tool: TripTool) -> Color {
        tool == .plans ? WebTheme.accent : Color.white.opacity(TripToolTag.textOpacity)
    }

    /// 荷札の並び（決まった順・`TripTool`）
    private var tripToolTags: some View {
        ForEach(TripTool.allCases) { tool in
            NavigationLink {
                switch tool {
                case .plans: TripPlansView()
                case .albums: AlbumsView()
                case .stamps: StampBookEntry.destination()
                }
            } label: {
                // 旅行プランの印は真鍮（案の模型どおり・黒地の上の合図）、ほかは字と同じ白。
                // 縦に積むとき（大きな字）は幅いっぱい、横の列では名前の長さ
                TripToolTag(title: tool.title, systemImage: tool.systemImage, iconTint: tagTint(tool),
                            fillsWidth: TripTool.wrapsTags(isAccessibilitySize: typeSize.isAccessibilitySize))
            }
            .buttonStyle(TripToolTagStyle())
            .modifier(TripToolTapFeedback())
            .accessibilityIdentifier(tool.identifier)
        }
    }

    /// 「行きたい」の地点を導く写真の集まり。自分の写真を先に、公開一覧を後に
    /// 並べ、**同じ写真は1枚に数える**（両方に載る自分の公開写真で枚数が倍にならない）。
    /// **公開一覧はブロックした人・非表示にした写真を落とす**——落とさないと、
    /// その写真が地点の代表（表紙）になって画面に出る。自分の写真は落とさない
    /// 寄せ方（ID で1枚・自分の写真が先）は `ProfileSections.wishlistPool` の1本に任せる
    nonisolated static func wishlistPool(own: [Photo], feed: [Photo],
                                         hidden: ModerationSnapshot) -> [Photo] {
        ProfileSections.wishlistPool(feed: hidden.visible(feed), mine: own)
    }

    /// 保存した写真の引き当て先（公開一覧）を読む。取れなくても自分の写真の分は出せる。
    /// 自分の写真（`model.photos`）の失敗は `model.errorMessage` が知らせる（手元に無ければタブごと）
    private func loadFeed(force: Bool = false) async {
        let fetched = try? await environment.gallery.fetchPhotos(force: force)
        guard !Task.isCancelled else { return }
        feedFailed = fetched == nil
        feed = fetched ?? feed
        feedLoaded = true
        refreshSavedIds()
    }

    /// 札の上の知らせ（どの札でも同じ所に出す）
    @ViewBuilder
    private var photoBanners: some View {
        // 下に「もう一度」のある札が出ていれば、同じ失敗を上で重ねない（札の「もう一度」が自分の写真も読み直す）
        let cardBelow = ProfileSections.failureCardShown(tab: tab, saved: savedEmptyState, wishlist: wishlistState)
        // **読み直しの失敗は、格子の上に再試行つきで出す**（格子は残す）
        if !cardBelow, let reloadError = model.reloadError {
            // 一部だけ読めない回の共通の帯（写真は残っているので、真ん中の失敗にしない）
            let text = ErrorBanner.resolvedText(title: nil, message: reloadError, fallbackMessage: Labels.Common.checkConnection)
            JPStateBand(kind: .partial, title: text.title, message: text.message, isBusy: model.isLoading,
                        actionIdentifier: "mypage.reloadRetry", stacksWhenNarrow: true) {
                Task { await model.load(for: auth.userId) }
            }
            .padding(.horizontal, ProfileV2.gutter)
        }
        if let action = model.actionMessage {
            // **一覧の代わりではなく、一覧に添える。**
            Text(action)
                .font(.footnote)
                .foregroundStyle(WebTheme.danger)
                .padding(.horizontal, ProfileV2.gutter)
        } else if !cardBelow, tab == .wishlist || tab == .favorites, let error = model.errorMessage {
            // この2つは読み込みの失敗で覆わないが、**自分の写真から導くぶん**
            // （撮影地の地点・自分の非公開写真の保存）は欠けるので、一行添える
            Text(error)
                .font(.footnote)
                .foregroundStyle(WebTheme.danger)
                .padding(.horizontal, ProfileV2.gutter)
        }
    }

    private var postsState: ProfileSections.Posts {
        ProfileSections.posts(isEmpty: model.photos.isEmpty, isLoading: model.isLoading, hasLoaded: model.hasLoadedPhotos,
                              reloadFailed: model.reloadError != nil)
    }

    /// 投稿の格子の骨組み（場所は初めから取り、灰は 0.3 秒たってから）。読み上げは「読み込み中」1つ
    private var postBones: some View {
        ForEach(0..<(draftCount > 0 ? 8 : 9), id: \.self) { cell in
            Rectangle()
                .fill(WebTheme.surface4)
                .aspectRatio(ProfileV2.gridAspect, contentMode: .fit)
                .revealsLate()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("読み込み中", "Loading"))
                .accessibilityHidden(cell > 0)
        }
    }

    /// 札ごとの中身。**`tab` ではなく渡された札で分ける**——選んでいない札も持ち続ける（`ProfileTabPager`）
    @ViewBuilder
    private func tabContent(_ tab: ProfileTab) -> some View {
        // **一度読めた中身は、読み直しの失敗で消さない。** 詳細から戻るたびに
        // 読み直すので、一瞬の圏外で格子・旅の記録・保存した写真まで
        // 知らせ1枚に置き換わっていた。読み直しの失敗はモデルが上の
        // `reloadError`（格子の上の知らせ）に入れる。`errorMessage` は
        // **一度も写真を読めていない回だけ**で、そのときだけ欄ごと知らせに替える。
        // **行きたい場所・お気に入りは自分の写真の読み込みと無関係**なので、
        // その失敗の知らせで覆わない（以前は端末だけで出せるタブまで知らせに置き換わっていた）
        if tab == .wishlist {
            // **写真の有無とは無関係。** 行きたい場所は台帳の話で、
            // 1枚も撮っていない人にも中身がある
            wishlistArea.viewTypeBoundary()
        } else if tab == .favorites {
            // **写真の有無とは無関係。** 保存は他人の写真にもする
            favoritesArea
        } else if let error = model.errorMessage {
            ErrorBanner(message: error) { Task { await model.load(for: auth.userId) } }
            // **旅の記録のタブでは、共同アルバム・旅行プランの札を残す**（2026-10-07 判断）。
            // どちらも自分の写真の読み込みと無関係なのに、最初の読み込みの失敗で入口ごと消えていた
            if tab == .trips {
                tripToolsCard
            }
        } else if tab == .trips {
            // **写真の有無とは無関係に、ここで空の理由まで言う**
            tripsArea
        } else if postsState == .empty {
            // 一度も読めていない回（初回が知らせ無しで取り消された）には言わない
            // 読み直しに失敗した回は上の知らせ1枚だけ（「読めなかった」と
            // 「まだ無い」を2枚重ねて出さない）
            // **この文言は「投稿」の話。** 以前はタブの判定より前に
            // 置いてあったので、写真が0枚の人は地図もお気に入りも
            // 「まだ写真がありません」に潰れていた
            // 2026-10-16: 次の一手を1つ（「写真を投稿」・下の「投稿」と同じ道 `TabRouter.openPost`）
            // 写真は0枚でも、端末の下書きがあれば入口を出す（#400）
            if draftCount > 0 {
                LazyVGrid(columns: columns, spacing: ProfileV2.gridSpacing) { draftsTile }
            }
            MyPageEmptyPosts(deviceTrips: deviceTrips, onPost: { tabRouter.openPost(.photo) },
                             onShowTrips: { self.tab = .trips })
        } else {
            let multiple = tabMemo.multiPhotoIds(model.photos)
            LazyVGrid(columns: columns, spacing: ProfileV2.gridSpacing) {
                // 写真の並びの先頭に「下書き」の札（インスタのプロフィールと同じ置き方・2026-10-29・#400）
                if draftCount > 0 { draftsTile }
                // はじめの読み込み: 下書きの札は残したまま、続きのマスに骨組み（あとから写真が現れても形が変わらない）
                if postsState == .bones { postBones }
                ForEach(model.photos) { photo in
                    PhotoZoomButton(photo: photo) { space in
                        ZoomedPhotoPage(photo: photo, fromPublicFeed: false, context: model.photos, space: space)
                            .open(in: $openedPhoto)
                    } label: {
                        gridCell(photo, multiple: multiple.contains(photo.id))
                    }
                    .buttonStyle(.plain)
                    // 撮影の試験が自分の写真を開く目印（`ScreenshotTests`）
                    .accessibilityIdentifier("mypage.photo")
                    // 何の写真か（題）を名前に、印（ピン・下書き・複数枚）を値にして読む。
                    // 名前だけ差し替えると中の印が読まれなくなる
                    .accessibilityLabel(PhotoSpoken.label(photo, showsAuthor: false))
                    .accessibilityValue(ProfileLine.gridState(
                        pinned: model.isPinned(photo.id),
                        draft: photo.published == false,
                        multiple: multiple.contains(photo.id)))
                    // **長押しでピン留めと並べ替え**。一覧の見た目は変えず、操作だけ足す
                    .contextMenu {
                        MyPagePhotoMenu(
                            pinned: model.isPinned(photo.id),
                            onPin: { pinned in Task { await model.setPinned(photo.id, pinned: pinned) } },
                            onArrange: model.photos.count < 2 ? nil : {
                                arranging = PhotoArrange(profile: model.photos, pinned: model.pinnedIds)
                            },
                            onArrangePost: !multiple.contains(photo.id) ? nil : {
                                arranging = PhotoArrange(post: PhotoGroups.siblings(of: photo, in: model.photos))
                            })
                    }
                }
            }
            // 押したマスから写真の詳細が広がる（`PhotoZoom`）
            .photoZoomScope(model.photos)
            .viewTypeBoundary()
        }
    }

    /// 写真の格子の先頭の「下書き」の札（2026-10-29・#400・モックの入口）。押すと下書きの一覧を積み、
    /// 長押しで最新の下書きを続きから編集・削除（2026-10-30・#408・`MyPageDraftsTile`）
    private var draftsTile: some View {
        MyPageDraftsTile(count: draftCount, entries: draftRecent,
                         onShowList: openDraftsList,
                         onOpen: { entry in
                             // 作る画面を開く前に、待っている削除を済ませる（一覧の「閉じたら確定」とそろえる。
                             // 開いた先では札が見えず、元に戻せないまま残る・見直し #408）
                             draftDeleter.finish()
                             tabRouter.openDraft(entry)
                         },
                         onDelete: { ids in draftDeleter.delete(ids, owner: auth.userId ?? "") })
    }

    /// 枠から下書きの一覧を積む。待っている削除は先に済ませる（一覧の中では札が見えず元に戻せない・
    /// 一覧の「閉じたら確定」とそろえる・見直し #408）
    private func openDraftsList() {
        draftDeleter.finish()
        showDraftsList = true
    }

    /// 端末の下書きの件数と、枠の長押しに出す先頭5件を読み直す（前の版の1件を新しい形に移し、期限の過ぎたものを
    /// 消してから・`prepare` は1回）。呼ぶのは下書きが変わった・画面に戻った・人が替わったときだけ
    /// 外から指された札を開く（`TabRouter.openMyPage(tab:)`）。受け取るのは1回だけ。自分の札に無いものは開かない
    private func takeRequestedTab() {
        guard let requested = tabRouter.takePendingMyPageTab(),
              ProfileTab.tabs(isMe: true).contains(requested) else { return }
        tab = requested
    }

    private func refreshDraftCount() {
        guard let userId = auth.userId else {
            draftCount = 0
            draftRecent = []
            return
        }
        // 「元に戻す」を待っているものは数えない（枠の長押しで消したらすぐ減らす・#408）
        let shown = DraftLibrary.shared.shown(for: userId, sendingStoryStamp: StoryUploadCenter.shared.pendingDraftStamp,
                                              limit: DraftsTileMenu.recentLimit)
        draftCount = shown.count
        draftRecent = shown.recent
    }

    private func gridCell(_ photo: Photo, multiple: Bool) -> some View {
        MyPageGridCell(photo: photo, multiple: multiple, pinned: model.isPinned(photo.id))
    }

    /// 型の境目で切った段と部品の、具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る。値も `body` も作らない）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = MyPageView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("pageBase", D.type { (v: V) in v.pageBase }),
            ("pageLoads", D.type { (v: V) in v.pageLoads }),
            ("pageLifecycle", D.type { (v: V) in v.pageLifecycle }),
            ("pageSheets", D.type { (v: V) in v.pageSheets }),
            ("content", D.type { (v: V) in v.content }),
            ("settingsButton", D.type { (v: V) in v.settingsButton }),
            ("stats", D.type { (v: V) in v.stats }),
            ("travelSummary", D.type { (v: V) in v.travelSummary }),
            ("highlightsRow", D.type { (v: V) in v.highlightsRow }),
            ("favoritesArea", D.type { (v: V) in v.favoritesArea }),
            ("likedPhotosRow", D.type { (v: V) in v.likedPhotosRow }),
            ("savedPhotosArea", D.type { (v: V) in v.savedPhotosArea }),
            ("wishlistArea", D.type { (v: V) in v.wishlistArea }),
            ("pinnedTabRow", D.type { (v: V) in v.pinnedTabRow }),
            ("tripsArea", D.type { (v: V) in v.tripsArea }),
            ("tripToolsCard", D.type { (v: V) in v.tripToolsCard }),
            ("photoBanners", D.type { (v: V) in v.photoBanners }),
            ("scroll", D.type { (v: V, a: CGFloat, b: CGFloat) in v.scroll(topInset: a, viewport: b) }),
            ("header", D.type { (v: V, p: UserProfile) in v.header(p) }),
            ("avatar", D.type { (v: V, p: UserProfile) in v.avatar(p, side: 1) }),
            ("nameLine", D.type { (v: V, p: UserProfile) in v.nameLine(p) }),
            ("nameSlot", D.type { (v: V) in v.nameSlot() }),
            ("qrLink", D.type { (v: V) in v.qrLink() }),
            ("editLink", D.type { (v: V) in v.editLink() }),
            ("profileSetupNotice", D.type { (v: V, p: UserProfile) in v.profileSetupNotice(p) }),
            ("wantedPlaceLink", D.type { (v: V, p: DerivedSpot.Place) in v.wantedPlaceLink(p, pool: [], visit: nil) }),
            ("wishlistRow", D.type { (v: V, p: DerivedSpot.Place) in v.wishlistRow(p) }),
            ("officialRowLink", D.type { (v: V, r: OfficialWishlist.Row) in v.officialRowLink(r, pool: [], visit: nil, photosKnown: true) }),
            ("officialWishlistRow", D.type { (v: V, r: OfficialWishlist.Row) in v.officialWishlistRow(r) }),
            ("tabContent", D.type { (v: V, t: ProfileTab) in v.tabContent(t) }),
        ]
    }
}

/// 格子の写真の長押しのメニュー（格子の型を深くしないよう、1つの型に分ける）
private struct MyPagePhotoMenu: View {
    let pinned: Bool
    let onPin: (Bool) -> Void
    /// 写真が1枚だけなら nil
    let onArrange: (() -> Void)?
    /// 1枚だけの投稿なら nil
    let onArrangePost: (() -> Void)?

    var body: some View {
        Button { onPin(!pinned) } label: {
            Label(pinned ? L("ピン留めを解除", "Unpin") : L("先頭にピン留め", "Pin to top"),
                  systemImage: pinned ? "pin.slash" : "pin")
        }
        if let onArrange {
            Button(action: onArrange) { Label(PhotoArrange.arrangeTitle, systemImage: "arrow.up.arrow.down") }
                .accessibilityIdentifier("mypage.arrange")
        }
        if let onArrangePost {
            Button(action: onArrangePost) { Label(PhotoArrange.postTitle, systemImage: "square.on.square") }
                .accessibilityIdentifier("mypage.arrangePost")
        }
    }
}

/// マイページの格子の1枚（`MyPageView.gridCell` から出した・2026-11-15 札 #409）。投稿の前のプレビューの
/// マイページのページも**この部品で描く**（写しを作らない）。
///
/// **非公開の写真は一目で分かるようにする**
/// ——公開したつもりの写真が出ていない、がいちばん困る。
///
/// v2（板 MyPage・2026-10-14）: 縦長 4:5。ピン留めと複数枚は右上の白い印（影つき・写真の上は白だけ）、
/// 非公開は写真を 55% に沈めて、同じ並びに鍵の印（2026-12-28 owner「写真に字を重ねない」。前は左下に「非公開」の字の札）。
/// **印は読み上げない**（格子の1枚の値として「非公開」と読む）
struct MyPageGridCell: View {

    let photo: Photo
    /// 同じ投稿の兄弟が並びに居るか（右上の複数枚の印）
    let multiple: Bool
    /// 先頭にピン留めしているか（右上のピンの印）
    var pinned = false

    var body: some View {
        PhotoFrame(photo: photo, aspect: ProfileV2.gridAspect, corner: 0)
            .opacity(photo.published == false ? 0.55 : 1)
            .background(WebTheme.card)
            .overlay(alignment: .topTrailing) {
                HStack(spacing: JPSpace.xxs) {
                    ForEach(Self.marks(isPrivate: photo.published == false, pinned: pinned, multiple: multiple), id: \.self) {
                        Image(systemName: $0)
                    }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.white)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                .padding(6)
                .accessibilityHidden(true)
            }
    }

    /// 右上に並べる印（左から 鍵＝非公開、ピン、複数枚）
    nonisolated static func marks(isPrivate: Bool, pinned: Bool, multiple: Bool) -> [String] {
        [isPrivate ? "lock.fill" : nil, pinned ? "pin.fill" : nil, multiple ? "square.on.square" : nil].compactMap { $0 }
    }
}

/// 旅の記録の棚（投稿した一冊と端末の一冊を1つの本棚に・札 #714）。**端末の一冊の店を見張るのはここだけ**
/// （2026-10-28 判断・`MyPageView.deviceTrips` の注記）。端末の写真の読み取りで描き直すのはこの棚の中だけ
private struct MyPageTripsShelf: View {
    @ObservedObject var deviceTrips: DeviceTripShelfStore
    let trips: [TripBook.Trip]
    let posted: [LibraryTrips.PostedShot]
    let isPublic: (Photo) -> Bool
    /// 自分の写真（旅の途中の旅行プランの背の写真）
    let photos: [Photo]
    /// 点線の背「旅を計画する」（行きたい場所から旅行プランを作る画面へ）
    let onNewTrip: () -> Void

    /// 棚に出す端末の旅。見本の「旅が無いとき」と人の棚（`others`）では出さない（`PreviewSession.tripShelfSample`）
    static func shownDeviceBooks(_ store: DeviceTripShelfStore, posted: [LibraryTrips.PostedShot]) -> [LibraryTrip] {
        PreviewSession.hidesDeviceTrips || PreviewSession.showsShelfAsOthers ? [] : store.books(posted: posted, isMine: true)
    }

    /// 写真を読み終えたら、棚の一冊と木目の絵を主の糸の外で先に作り、一冊は自分の棚の控え（`BookMemo.mine`）に入れる（2026-12-10 判断・札 #857）。
    /// 棚を開いた時に一冊を作ると、作り終えるまで骨組みを挟み、そのあと棚を一度に組むことになる（Mac run 2306・2311 の塞がりが
    /// main より大きかった）。旅をまとめる計算も外で行う。旅が無ければ何もしない
    static func prewarm(photos: [Photo], deviceTrips: DeviceTripShelfStore) async {
        guard !photos.isEmpty else { return }
        // 棚の木目の絵も先に作る（本棚を初めて描く1コマで作らない）
        await WoodGrain.prepare()
        let grouped = await OffMain.run { (trips: TripBook.shelfTrips(from: photos, labels: TripBookNames.own), posted: LibraryTrips.postedShots(of: photos)) }
        let input = TripShelfList.ShelfInput(posted: PreviewSession.tripShelfSample(grouped.trips, photos: photos),
                                             device: shownDeviceBooks(deviceTrips, posted: grouped.posted).filter(TripBookshelf.showsOnShelf),
                                             names: deviceTrips.names)
        guard !input.isEmpty else { return }
        _ = await TripShelfList.makeBooks(input, memo: .mine)
    }

    /// 棚に出す「旅が見つかりませんでした」。投稿した旅があれば棚が埋まっているので言わない
    static func shownNotFound(_ store: DeviceTripShelfStore, hasTrips: Bool) -> DeviceTripNotFound? {
        hasTrips || PreviewSession.hidesDeviceTrips || PreviewSession.showsShelfAsOthers ? nil : store.notFound
    }

    var body: some View {
        let notFound = Self.shownNotFound(deviceTrips, hasTrips: !trips.isEmpty)
        VStack(alignment: .leading, spacing: 20) {
            // 背表紙の棚と、旅が無いときの1行は `TripShelfList`（旅の側の部品）
            // 見本の `others` だけ、人の棚として開く（UI テストで人の一冊を撮る・Release では必ず自分の棚）
            // これからの旅行プラン（白い本）は、棚が出たあとに足す（`TripPlanShelfLoader`・2026-12-23）
            TripPlanShelfLoader(photos: photos) { upcoming in
                TripShelfList(trips: trips, isPublic: isPublic, isMine: !PreviewSession.showsShelfAsOthers,
                              deviceBooks: Self.shownDeviceBooks(deviceTrips, posted: posted), deviceNames: deviceTrips.names,
                              deviceNotFound: notFound, upcoming: upcoming, onNewTrip: onNewTrip, sharedMemo: .mine)
            }
                // 開いている一冊の表紙と見開き（`BookStageLayer`）を下の段より手前に描く
                .zIndex(1)
            DeviceTripSection(store: deviceTrips, shelfOffersPhotos: notFound == .limited)
        }
    }
}

@MainActor
final class MyPageViewModel: ObservableObject {

    @Published private(set) var profile: UserProfile?
    /// プロフィールを取りに行った順の番号と、いま出ている値の番号。
    /// **後から出した要求の答えだけが勝つ**——ログイン直後の `load()` は表示名の
    /// PUT より前に出るので、あとで返っても `reloadProfile` の答えを上書きしない。
    /// 失敗した要求は番号を進めない（残った印で良い答えを捨てない）
    private var profileRequestSeq = 0
    /// いまの人（`load(for:)`・`forgetPhotos(for:)` が入れる）
    private(set) var activeUser: String?
    /// 人が替わった回数（`forgetPhotos`）。走っている読み込みの答えを捨てる目印
    private var generation = 0
    private var shownProfileSeq = 0
    /// 留めている写真。**サーバーが返した一覧をそのまま持つ**
    /// （増減の結果は向こうが決める——3枚の上限も、消えた写真の掃除も）
    @Published private(set) var pinnedIds: [String] = []
    @Published private(set) var photos: [Photo] = []
    /// **サーバーから読めた**自分の写真（公開中の id と、取りに行った時刻）。
    /// 画面はこれで「消した・非公開にした」印を外す（`ModerationStore.confirmPublished`）。
    /// `photos` の変化で見ない——ピン留めの並べ替えでも変わり、読み直しに失敗した古い
    /// 一覧で印を外していた
    struct ServerRead: Equatable {
        /// 答えの持ち主（受け取った時点の `auth.userId` ではなく、取りに行った人）
        let owner: String?
        let publishedIds: [String]
        let startedAt: Date
    }
    @Published private(set) var serverRead: ServerRead?
    @Published private(set) var isLoading = false
    /// **読み込みに失敗した**。画面はこの時だけ一覧の代わりに知らせを出す。
    @Published var errorMessage: String?
    /// **操作が断られた**（ピン留めの上限など）。一覧は出したまま添える。
    ///
    /// 読み込みの失敗と混ぜると、ピン留めを断られた瞬間に写真グリッドごと
    /// 知らせに差し替わり、**解除する長押しメニューまで消える**——
    /// 断られた人が直す手立てを画面から奪ってしまう。
    @Published var actionMessage: String?
    /// **一度読めた後の読み直しの失敗。** 格子の上に再試行つきの知らせを出す
    /// （格子は消さない）。`actionMessage`（ピン留めの断り）とは分ける——
    /// 同じ欄だと、ピン留めが通った瞬間に読み直しの失敗の知らせまで消えていた
    @Published private(set) var reloadError: String?

    private let profiles: ProfileService
    private let photoService: PhotoService
    private let social: SocialService

    /// フォロワー／フォロー中の数（提案の絵の並び）。
    /// **数え札はサーバーが持っている**（`followstats#`）ので、
    /// 一覧の長さから数えない——50人で切ったぶんが落ちる
    @Published private(set) var followers = 0
    @Published private(set) var following = 0
    /// フォロー数を読めたか（nil: まだ・false: 取れなかった）。**数の 0 と見分ける**——
    /// 読み込み中・失敗のあいだ「0」と出ていた（人のページの `PhotoCount` と同じ決まりにする）
    @Published private(set) var followStatsRead: Bool?

    /// 画面に出す写真の数。**読み終えるまで言わず、取れなければ「—」**（`ProfileLine.PhotoCount`）
    var photoCount: ProfileLine.PhotoCount {
        if hasLoadedPhotos { return .loaded(photos.count) }
        return errorMessage != nil ? .failed : .pending
    }
    var followerCount: ProfileLine.PhotoCount { followCount(followers) }
    var followingCount: ProfileLine.PhotoCount { followCount(following) }

    private func followCount(_ value: Int) -> ProfileLine.PhotoCount {
        switch followStatsRead {
        case true?: return .loaded(value)
        case false?: return .failed
        // まだ取りに行けていない（プロフィールで落ちた）回も、読み込みが失敗していれば「—」
        case nil: return errorMessage != nil ? .failed : .pending
        }
    }

    /// 公開一覧。**鍵の要らない経路で描くときだけ使う**（下の `loadPublicly`）。
    private let gallery: PublicGalleryService

    /// - Parameters:
    ///   - api: 叩き先。**テストで差し替えるため**に開けてある。
    ///   - gallery: 公開写真の出どころ。同上（既定は本物のサイトを叩く）。
    init(api: APIClient = .app(),
         gallery: PublicGalleryService = PublicGalleryService(liveURL: AppConfig.livePhotosURL)) {
        self.profiles = ProfileService(api: api)
        self.photoService = PhotoService(api: api)
        self.social = SocialService(api: api)
        self.gallery = gallery
    }

    /// 画面から呼ぶ読み込み。**誰の画面かを渡す。** 人が替わっていたら、
    /// ここで前の人のぶんを手放してから読む——`.onChange(of: userId)` と
    /// `.task(id: userId)` のどちらが先に走っても同じ結果になるように。
    /// ログインしていなければ何もしない
    func load(for userId: String?) async {
        guard let userId else { return }
        if userId != activeUser { forgetPhotos(for: userId) }
        await load()
    }

    func load() async {
        // **2本同時に走らせない。** タブの出入りでは `.task(id:)` と
        // `.onAppear` の両方が走ることがあり、`defer` で片方が先に
        // `isLoading` を解くと、もう片方の途中で「まだ写真がありません」が
        // 一瞬出る。片方が失敗すれば知らせに差し替わる
        guard !isLoading else { return }
        // この回の世代。**人が替わる（`forgetPhotos`）たびに進む**ので、
        // 替わった後に返った答えは何も入れない（A → ログアウト → A でも別の世代）
        let gen = generation
        let pinsAtStart = pinWrites
        let ordersAtStart = orderWrites
        isLoading = true
        let startedAt = Date()
        // 取り消された回に戻す（先に消したまま抜けると、写真0枚の欄に
        // 「まだ写真がありません」と嘘が出ていた）
        let previousError = errorMessage
        errorMessage = nil
        // 人が替わった後に返った回は、次の人の「読み込み中」を解かない
        defer { if gen == generation { isLoading = false } }
        // 先に足した控えは、この読み直しが**成功・失敗・取り消しのどれで終わっても**手放す
        // （残すと、あとで消した写真が次の読み直しで戻る・`PostedPhotos.keepSeconds`）
        defer { if gen == generation { justPosted = nil } }
        // 🔴 **鍵を持たずに入っている回は、鍵の要る口を叩かない。**
        //
        // `AuthStore` の `PreviewSession`（Debug のみ）は利用者 ID だけを
        // 入れてトークンを作らない。そこに書いてある約束は「作品の格子は
        // **本物のデータで描かれる**」だったが、ここは `/user/profile` と
        // `/user/photos`（どちらも鍵が要る）しか見ていなかったので、
        // **読み込みごと失敗して「ログインが必要です」しか出ていなかった**
        // （run 63・64 のマイページの絵がそれ）。
        //
        // 逃がす先は**人のページと同じ経路**（`UserProfileView`）——
        // 公開プロフィールと、公開一覧から自分のぶんを選り分ける。
        // **嘘の中身は出ない**（下書き＝非公開は公開一覧に無いので出ない）。
        if let previewId = PreviewSession.userId {
            await loadPublicly(userId: previewId, gen: gen)
            return
        }
        do {
            profileRequestSeq += 1
            let seq = profileRequestSeq
            async let profile = self.profiles.myProfile()
            async let photos = self.photoService.myPhotos()
            let loaded = try await profile
            // 🔴 **返ってくる間に人が替わっていたら、何も入れない。**
            // `onAppear` などの Task は人が替わっても止まらず、`forgetPhotos` で
            // 空にした後に前の人の写真（非公開を含む）・名前が入っていた
            guard gen == generation else { return }
            // **途中で外から書き換わったら、古い方で上書きしない**
            // （ログイン直後の表示名: この読み込みが PUT より前に出て後に返る）
            if seq > shownProfileSeq || self.profile == nil {
                self.profile = loaded
                shownProfileSeq = seq
            }
            // **フォロー数は写真と並べて取り、写真を待たせない。** 写真だけ落ちた回も
            // 名前・アイコン・フォロー数は出す（写真の欄だけが知らせになる）。
            // 数を写真の後ろに置くと写真の失敗で「0」と出る（a5259c0）、
            // 数を待ってから写真を入れると格子が往復1回ぶん遅れる（3ecb6a5）
            async let stats = self.followStatsIfAny(self.profile?.userId)
            var photosOutcome: Result<[Photo], Error>
            do {
                photosOutcome = .success(try await photos)
            } catch {
                photosOutcome = .failure(error)
            }
            if case .success(let loadedPhotos) = photosOutcome, gen == generation {
                // 自分のページでも、留めた写真は先頭（他人から見えている並びと揃える）
                // 読んでいる間に留めた・外したら、読んだ答えはその前の並びかもしれないので使わない（元の並びへ戻っていた）
                if pinsAtStart == pinWrites { self.pinnedIds = self.profile?.pinnedPhotoIds ?? [] }
                // 投稿したばかりでまだ索引に無い写真も残す（`showPosted`・id で重複を除く）
                var merged = PostedPhotos.merge(loaded: loadedPhotos, posted: justPosted?.photos(at: Date()) ?? [],
                                                owner: activeUser)
                // 読んでいる間に並べ替えたら、いま見えている順を残す（読んだ答えは並べる前の順）
                if ordersAtStart != orderWrites { merged = PhotoArrange.copyOrder(from: self.photos, onto: merged) }
                self.photos = PhotoPinning.pinnedFirst(merged, pinned: self.pinnedIds)
                hasLoadedPhotos = true
                serverRead = ServerRead(owner: activeUser, publishedIds: loadedPhotos.filter { $0.published != false }.map(\.id),
                                        startedAt: startedAt)
            }
            let loadedStats = await stats
            guard gen == generation else { return }
            if let loadedStats {
                self.followers = loadedStats.followers
                self.following = loadedStats.following
                followStatsRead = true
            } else if followStatsRead != true, !Task.isCancelled {
                // 一度読めた数は、読み直しの失敗で「—」にしない
                followStatsRead = false
            }
            _ = try photosOutcome.get()
        } catch is CancellationError {
            // 取り消された（画面を離れた・引き下げの途中で描き直された）。失敗と言わない
            // （読めたとも言わない——読み直しの失敗の知らせは残す）
            if gen == generation, errorMessage == nil { errorMessage = previousError }
            return
        } catch {
            // 人が替わった後に返った失敗は、次の人の画面に出さない
            guard gen == generation else { return }
            let message = (error as? LocalizedError)?.errorDescription ?? Labels.Common.loadFailed
            // **一度読めていれば、読み直しの失敗は一覧に添える。** 戻ってくるたびに
            // 読み直すので、圏外で写真を開いて戻っただけで格子ごと知らせに置き換わっていた
            if hasLoadedPhotos {
                reloadError = message
            } else {
                errorMessage = message
            }
            return
        }
        // 読み直しの失敗の知らせは、次に読めたら消す
        reloadError = nil
    }


    /// フォロー数。**取れなければ nil**（数は 0 のまま・画面は出す）
    private func followStatsIfAny(_ userId: String?) async -> SocialService.FollowStats? {
        guard let userId else { return nil }
        let stats = try? await social.followStats(userId: userId)
        return stats
    }

    /// 自分の写真を**一度でも読めたか**。`profile` では決めない——プロフィールは写真より
    /// 先に入るので、初回に写真だけ落ちた回を「読めている」と取り違え、格子に
    /// 「まだ写真がありません」と嘘を出していた
    private(set) var hasLoadedPhotos = false

    /// 鍵を持たない回の読み込み（`PreviewSession` のときだけ通る）。
    ///
    /// **`myPhotos()` を使わない**——あれは下書きまで返す代わりに鍵が要る。
    /// ここは公開されているぶんだけで足りる。
    private func loadPublicly(userId: String, gen: Int) async {
        let publicProfile = try? await self.profiles.publicProfile(userId: userId)
        guard gen == generation else { return }
        self.profile = publicProfile
        self.pinnedIds = publicProfile?.pinnedPhotoIds ?? []
        let all = try? await self.gallery.fetchPhotos()
        if let all, gen == generation {
            let mine = all.filter { ($0.userId ?? $0.uploadedBy) == userId }
            self.photos = PhotoPinning.pinnedFirst(mine, pinned: self.pinnedIds)
            hasLoadedPhotos = true
        } else if all == nil, !Task.isCancelled, gen == generation, !hasLoadedPhotos {
            // 取れなかった回を言う（言わないと「読めた」にも「失敗」にもならず、輪のまま残る）
            errorMessage = Labels.Common.loadFailed
        }
        let stats = try? await self.social.followStats(userId: userId)
        if let stats, gen == generation {
            self.followers = stats.followers
            self.following = stats.following
            followStatsRead = true
        } else if gen == generation, followStatsRead != true, !Task.isCancelled {
            followStatsRead = false
        }
    }

    /// 人が替わったとき、前の人の写真を手放す。次の人の読み込みが落ちても、
    /// 前の人の写真（非公開を含む）が保存の引き当て先に残らないように。
    /// **見出し（名前・アイコン・カバー）とフォロー数も手放す**——フォロー数は
    /// 取れなかった回に上書きしないので、残すと前の人の数が次の人の数として出る
    /// - Parameter newUser: 次の人。**走っている前の人の読み込みの答えを捨てる**目印になる。
    ///   読み込み中の印も解く——解かないと、次の人の最初の読み込みが
    ///   「走っている」と見て何もせずに帰る
    ///   **同じ人のままなら何もしない**——`.task(id:)` の読み込みが先に走って
    ///   いた場合に、その回を捨ててしまわないように
    func forgetPhotos(for newUser: String? = nil) {
        if let newUser, newUser == activeUser { return }
        activeUser = newUser
        generation += 1
        isLoading = false
        photos = []
        justPosted = nil
        pinnedIds = []
        profile = nil
        followers = 0
        following = 0
        followStatsRead = nil
        errorMessage = nil
        // 前の人あての知らせ（読み直しの失敗・ピン留めの断り）も残さない
        actionMessage = nil
        reloadError = nil
        hasLoadedPhotos = false
        // 前の人の「公開中」の答えも手放す
        serverRead = nil
    }

    /// 投稿したばかりで、まだ読み直しの結果に合わせていない写真（`PostedPhotos.Pending`）。
    /// 次の読み直しが終わったら（成功・失敗・取り消しのどれでも）手放す。`keepSeconds` を過ぎた控えは使わない。
    /// 読めた回に索引がまだ返さなくても一覧には残り、その次の読み直しはサーバーの答えだけになる
    private var justPosted: PostedPhotos.Pending?

    /// 投稿画面を閉じた（`TabRouter.lastPosted`）。保存の応答の行を**読み直しの前に**一覧へ足す。
    /// 人が替わっていたら何もしない。まだ一度も読めていなければ一覧には触らず、読めた回に合わせる。
    /// **公開範囲を絞った写真は足さない**（`PostedPhotos.showable`・署名の無い URL で画像が出ない）
    func showPosted(_ posted: [Photo], for userId: String?, at now: Date = Date()) {
        let shown = PostedPhotos.showable(posted)
        guard let userId, userId == activeUser, !shown.isEmpty else { return }
        justPosted = PostedPhotos.Pending(photos: shown, receivedAt: now)
        guard hasLoadedPhotos else { return }
        photos = PhotoPinning.pinnedFirst(PostedPhotos.merge(loaded: photos, posted: shown, owner: userId),
                                          pinned: pinnedIds)
    }

    func isPinned(_ photoId: String) -> Bool { pinnedIds.contains(photoId) }

    /// ピン留めは1本ずつ。先の要求の答えが後から着くと、あとの留めを画面から消す
    private var pinTail: Task<Void, Never>?
    /// ピン留めの答えを画面に書いた回数（読み直しの途中で留めたかを `load` が見る）
    private var pinWrites = 0
    /// 並び順を画面に書いた回数（`pinWrites` と同じ）
    private var orderWrites = 0

    /// ピン留めの増減。
    ///
    /// **画面を先に動かさない。** 3枚の上限はサーバーが持っていて
    /// （`userProfile.ts`）、断られたときにそのときの一覧も返ってくる。
    /// 先に動かすと「留まったように見えて、次の読み込みで戻る」になる。
    func setPinned(_ photoId: String, pinned: Bool) async {
        // 🔴 **重ねて送らない**（2026-10-17）。長押しを続けて2枚留めると、先に返った
        // 古い一覧が、後の留めを画面から消していた。1本終わってから次を送る。
        // 押した時点の人を渡す——待ち行列の中で人が替わったら、その1本は送らない
        let user = activeUser
        let gen = generation
        let earlier = pinTail
        let job = Task { @MainActor in
            await earlier?.value
            await self.writePin(photoId, pinned: pinned, user: user, generation: gen)
        }
        pinTail = job
        await job.value
    }

    /// 並べ替えて保存できた写真の順を一覧に写す。**読み直さない**（索引が遅れて前の順が返り、戻って見える）
    func applyOrder(_ saved: [Photo]) {
        orderWrites += 1
        photos = PhotoPinning.pinnedFirst(PhotoArrange.sorted(PhotoArrange.copyOrder(from: saved, onto: photos)), pinned: pinnedIds)
    }

    /// ピン留めを1本送って、**押した人の画面にだけ**書く
    private func writePin(_ photoId: String, pinned: Bool, user: String?, generation gen: Int) async {
        // 🔴 **人が替わったあとの答えは書かない**（2026-10-17）。
        // 読み込みは `generation` で捨てているのに、ここだけ書いていたので、
        // ログアウトしたあとに返った前の人のピンが次の人の画面に残った
        let still = { gen == self.generation && user == self.activeUser }
        guard still() else { return }
        do {
            let ids = try await profiles.setPinned(photoId: photoId, pinned: pinned)
            guard still() else { return }
            pinnedIds = ids
            pinWrites += 1
            photos = PhotoPinning.pinnedFirst(photos, pinned: pinnedIds)
            actionMessage = nil
        } catch {
            guard still() else { return }
            // 上限（409）のときは、サーバーが「ピン留めは3枚までです」を返す。
            // **一覧を消さない側に入れる**——消すと解除する手立てが無くなる
            actionMessage = (error as? LocalizedError)?.errorDescription
                ?? L("ピン留めを変えられませんでした", "Couldn't change the pin")
            // **断られたら、サーバーが持っている一覧に揃える。**
            //
            // 揃えないと、別の端末で留めたぶんが画面に出ないまま
            // 「3枚までです」と言われ続ける——**見えていないものは
            // 外せない**ので、画面の中に直す手立てが無くなる
            // （`userProfile.ts` が 409 の本体にも今の一覧を入れているのは
            //  そのため。`APIError` は本体を持ち歩かないので引き直す）。
            // `if let x = try? await …` と1行で書かない
            // ——`Tools/check-swift-syntax.js` が使っている tree-sitter の
            // 文法が解釈できず、検査が赤くなる（Swift としては正しい）
            let fresh = try? await profiles.myProfile()
            guard still() else { return }
            if let ids = fresh?.pinnedPhotoIds {
                pinnedIds = ids
                pinWrites += 1
                photos = PhotoPinning.pinnedFirst(photos, pinned: pinnedIds)
            }
        }
    }

    /// プロフィールだけ読み直す（`AuthStore.profileRevision`）。**失敗したら今のまま。**
    /// 返ってくる間に人が替わっていたら捨てる（前の人の名前・アイコンを出さない）
    func reloadProfile(expecting userId: String?) async {
        guard let userId, userId == activeUser else { return }
        let gen = generation
        profileRequestSeq += 1
        let seq = profileRequestSeq
        let fresh = try? await profiles.myProfile()
        guard let fresh, fresh.userId == userId, gen == generation, seq > shownProfileSeq else { return }
        profile = fresh
        shownProfileSeq = seq
        // 写真の詳細の ⋯ でピン留めを変えた（2026-11-12・説明なしで分かる 項目9）。並びもそろえる
        if let ids = fresh.pinnedPhotoIds, ids != pinnedIds {
            pinnedIds = ids
            photos = PhotoPinning.pinnedFirst(photos, pinned: pinnedIds)
        }
    }
}

/// マイページの空の画面の文言（2026-10-16・行き止まりの直し）。画面を持たないのでテストから読める
enum MyPageEmpty {
    /// 投稿0枚の次の一手（下の「投稿」の「写真を投稿」と同じ語）
    static var postTitle: String { L("写真を投稿する", "Post a photo") }
    /// 投稿0枚の本文
    static var postsMessage: String {
        L("最初の1枚を投稿すると、ここに並びます。", "Post your first photo and it shows up here.")
    }
    /// 保存0枚の見出しと本文
    static var savedTitle: String { L("保存した写真はまだありません", "No saved photos yet") }
    static var savedMessage: String {
        L("写真の詳細で保存の印を押すと、ここに入ります。", "Tap Save on a photo to keep it here.")
    }
    /// 保存はあるのに、出せる写真が1枚も無い（消された、非公開になった、ブロックした人の写真だけ）
    static var savedGoneMessage: String {
        L("保存した写真は、削除されたか、見られなくなっています。", "The photos you saved were removed or are no longer available.")
    }
    /// 保存はあるのに、引き当て先を読めなかった（「まだありません」と言うと、保存が消えたように読める）
    static var savedFailedTitle: String { L("保存した写真を読み込めませんでした", "Couldn't load your saved photos") }
    /// 保存0枚の次の一手（写真に出会うホームへ）
    static var browseTitle: String { L("写真を見に行く", "Browse photos") }
    /// 行きたい場所0件の本文。見出しが「まだありません」と言うので、ここは埋め方だけ
    static var wishlistMessage: String {
        L("観光スポットの画面で「行きたい」を押すと、ここに並びます。",
          "Tap “Want to go” on a place to add it here.")
    }
}

/// マイページの名前の横の点線の丸（2026-11-12 owner 案 A）。出す条件と寸法（画面に依らない・試験で見張る）
enum MyPageNameSlot {
    /// 出すのは**メダル（名前の横に置ける絵のあるバッジ）を1つ以上持っていて、名前の横に何も飾っていない**とき。
    /// 飾っている人は今の見た目のまま（バッジも名前も押せば選ぶ画面）。1つも持っていない人には出さない
    /// ——押しても選べる物が無い。「飾っている」は名前の横に実際に出ているか（`NameMarks` と同じく、
    /// 持っていない鍵・絵の無い鍵を選んでいても出ていなければ飾っていない）
    static func shows(_ profile: UserProfile) -> Bool {
        guard !BadgeCatalog.owned(profile.earnedBadges).isEmpty else { return false }
        if let badge = profile.shownBadge, BadgeCatalog.isKnown(badge.key) { return false }
        return true
    }

    /// 読み上げ（ボタンとして）
    static var label: String { L("名前の横にバッジを飾る", "Add a badge beside your name") }
    /// 見た目の丸の大きさ（当たりは 44）
    static let side: CGFloat = 22
    /// 点線は白 35%（真鍮にしない・隣の QR の印が真鍮）
    static let ringOpacity: Double = 0.35
    static let ringLineWidth: CGFloat = 1.4
    static let dash: [CGFloat] = [2.6, 2.4]
    /// ＋は白 85%（資料の模型の値）
    static let plusOpacity: Double = 0.85
    static let plusSize: CGFloat = 11
    /// 名前の横の印（無ければ名前）と丸の間（資料の模型: 6pt）
    static let gapAfterMarks: CGFloat = 6
    /// 当たり（44）の余りを左へ張り出す量。丸の左が印から `gapAfterMarks` 離れる
    static var leadingPull: CGFloat { WebTheme.minTapTarget - side - gapAfterMarks }
}

/// マイページの見出しの並びの値（2026-10-30 owner #415・案 ①②。板 MyPage・MyPageNoCover・MyPageCoverFrame）。
/// 顔の段（顔の右に数）と名前の段（右端に「編集」）は、カバーの有無で同じ並び
enum MyPageHeaderLayout {
    /// 顔と数の間（見本: gap 16）
    static let avatarStatsGap: CGFloat = JPSpace.m
    /// 数の列の間（板 MyPage・MyPageNoCover・MyPageCoverFrame の grid の gap 8）
    static let statColumnGap: CGFloat = JPSpace.xs
    /// 数の列で、数と名前（「フォロー中」）を1行に保つために縮めてよい下限。
    /// 12pt の名前が 0.6 で約 7pt まで縮めば、最も狭い列（約 65pt）でも6桁と「フォロー中」が入る
    static let statMinimumScale: CGFloat = 0.6
    /// 名前と「編集」の間の最小（見本: gap 12）
    static let nameEditGap: CGFloat = JPSpace.s
    /// 名前の段の右端のボタンの字（読み上げは「プロフィールを編集」のまま）
    static var editTitle: String { L("編集", "Edit") }

    /// 数を顔の下の段へ移すか。顔の右では、数はカバーの帯の下の 44pt（顔の下半分の横の黒い地）に収める。
    /// 標準の字で 43pt なので、1段でも大きくすると写真に掛かる。カバーの有る無しで並びを変えない
    nonisolated static func statsBelowFace(_ size: DynamicTypeSize) -> Bool { size > .large }

    /// 数の並びの右に空ける幅。**カバーが無い人だけ**、顔の段が右上の設定の丸（44pt）と
    /// 同じ高さに来るので、丸の幅だけ空ける。カバー（額縁を含む）がある人は丸が帯の上にあるので 0
    static func statsTrailingReserve(coverBand: Bool) -> CGFloat {
        coverBand ? 0 : WebTheme.minTapTarget
    }
}

/// 行きたい場所の行の「行った　11月23日、あなたの1枚」（札 #710 の案1）。✓ の形と字で伝える（色だけにしない）。
/// 数・日付は合図ではないので白の濃淡（text2）
struct WishVisitedLine: View {
    let photo: Photo

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark")
                .font(.caption2.weight(.bold))
                .accessibilityHidden(true)
            Text(WishVisit.rowLine(photo))
                .font(JPFont.caption)
                .lineLimit(1)
        }
        .foregroundStyle(WebTheme.text2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mypage.wishVisited")
    }
}
