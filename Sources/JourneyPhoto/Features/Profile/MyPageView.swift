import SwiftUI

/// 自分のページ。ログインしていなければログイン画面を出す。
struct MyPageView: View {

    // 起動直後の停止の切り分け（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429）: 作られた時刻
    private let perfInitStart: Void = PerfRecorder.shared.event("MyPageView.init>")

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts
    @StateObject private var model = MyPageViewModel()
    /// 引き下げ・「もう一度試す」の読み直しの最中（重ねて走らせない）
    @State private var isReloading = false
    /// 公開一覧（個別ページの在る写真の見分けと、旅の記録の画面の1年のふり返りに使う）
    @State private var feed: [Photo] = []
    /// 「保存」の画面（右上のしおり）
    @State private var openedSaved: PageBox<SavedPage>?
    @State private var tab: ProfileTab = .posts
    /// 「見る」で日常を頼まれたが、まだ札が無い（写真を読み終えたら開く）
    @State private var wantsDaily = false
    /// 日常の口がサーバーに在るか（在れば「日常」の札をいつも出す）
    @ObservedObject private var dailyAvailability = DailyAvailability.shared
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
    @Environment(\.dynamicTypeSize) private var typeSize
    /// 一度でもこの画面が出たか。**戻ってきた回だけ読み直す**ための印
    @State private var didAppear = false
    /// いまこの画面が出ているか（`onAppear`〜`onDisappear`）
    @State private var isOnScreen = false
    /// 「見せない」の写し。**前面が確定したときだけ取る**
    @State private var dropped = ModerationSnapshot()
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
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
    /// 本棚の「旅行プラン」と、点線の背「旅を計画する」から積む旅行プランの画面
    @State private var showTripPlans = false
    /// 投稿か人気の格子で押した写真
    @State private var openedPhoto: PageBox<ZoomedPhotoPage>?
    /// 旅のトランクの口が在るか（無い間は入口を出さない・2026-10-17）
    @ObservedObject private var trunkAvailability = TrunkAvailability.shared
    @State private var trunkForeground = TrunkForegroundGate()
    @Environment(\.scenePhase) private var scenePhase
    /// 端末の写真の一冊（本棚・2026-10-16）。**ここでは見張らない**（2026-10-28 判断）——
    /// 見張るのは本棚の札の中の部品（`MyPageTripsShelf`）だけ。マイページ全体で見張ると、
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

    private let perfInitEnd: Void = PerfRecorder.shared.event("MyPageView.init<")

    /// 中身（いちばん内側の段。段の頭は型の境目で切る・`ScreenTypeStackTests`）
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
        // 旅と日常を入れ替えた（長押し、詳細の「…」、「元に戻す」）。画面に出ている間だけ並べ直す
        .onChange(of: shelves.showsDaily) { _, shows in
            guard shows, wantsDaily else { return }
            wantsDaily = false
            tab = .daily
        }
        .background {
            DailyMoveWatcher {
                guard isOnScreen else { return }
                model.applyMoves()
                // 旅に戻した写真の題と撮影地は、サーバーだけが持っている
                Task { await model.load(for: auth.userId) }
            }
        }
    }

    /// 上のバーと、積む画面の段
    private var pageBars: some View {
        pageBase
        .viewTypeBoundary()
        .navigationDestination(isPresented: $showTripPlans) { TripPlansView() }
        .boxedDestination(item: $openedPhoto, input: NoPageInput())
        .boxedDestination(item: $openedSaved, input: NoPageInput())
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
        pageBars
        .viewTypeBoundary()
        .task(id: auth.userId) {
            guard auth.userId != nil else { return }
            PerfRecorder.shared.event("mypage.load>")   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07）
            await model.load(for: auth.userId)
            PerfRecorder.shared.event("mypage.load<")
            // 本棚の一冊を、主の糸の外で先に作っておく（棚を開いたときに県を引かない・札 #857）
            await MyPageTripsShelf.prewarm(photos: model.photos, all: model.allPhotos, deviceTrips: deviceTrips)
        }
        // 端末の検索に、自分の旅と公開の写真だけを載せ直す（案8・`OwnSpotlightSync`）
        .modifier(OwnSpotlightSync(photos: model.photos, loaded: model.hasLoadedPhotos, ownerId: auth.userId))
        .modifier(OwnPhotosRefetch(model: model))
        // **外で書き換えたプロフィールを取り直す。** `load()` は走っている間の
        // 2本目を捨てるので、ここはプロフィールだけを読み直す
        .onChange(of: auth.profileRevision) { _, _ in
            let expected = auth.userId
            Task { await model.reloadProfile(expecting: expected) }
        }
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
            Color.clear.onChange(of: tabRouter.myPageRequests) { _, _ in takeRequested() }
        }
        .onAppear {
            takeRequested()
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
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
            isOnScreen = false
            wantsDaily = false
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
            // 印が残った写真（消した・非公開にした直後の古い答え）は、公開中と読まない
            PassCoordinator.shared.ownPhotosPublished(read.openIds.filter { hidden.goneMarks[$0] == nil },
                                                      for: read.owner)
            // 実際に外したときだけ一覧へ渡す
            if hidden.revision != before {
                Task { await environment.gallery.setHidden(hidden.snapshot) }
            }
        }
        // **人が替わったら前の人のぶんを持ち越さない。** 自分の写真も公開一覧（フォロワー限定を含む）も前の人のもので、
        // 次の人の読み込みが落ちると残る
        .onChange(of: auth.userId) { _, _ in
            // 枠の長押しで消した下書きの「元に戻す」を次の人に残さない（前の人のぶんとして済ませる・見直し #408）
            draftDeleter.finish()
            refreshDraftCount()
            // 並べる画面にも前の人の写真（非公開を含む）が並んでいる
            arranging = nil
            feed = []
            openedSaved = nil
            wantsDaily = false
            model.forgetPhotos(for: auth.userId)
            takeRequested()
        }
    }

    /// 前面確定後: 写し・必要なら読み直し
    private func landOnScreen(reload: Bool) {
        isOnScreen = true
        tabRouter.myPageRootOnScreen = true
        dropped = hidden.snapshot
        model.applyMoves()
        takeRequested()
        guard reload, auth.userId != nil else { return }
        Task { await model.load(for: auth.userId) }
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
                        // **丸を先に置く**（読み上げで見出しの途中に挟まらない）。見た目は前に出す
                        topButtons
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
                    profileSetupNotice(profile).viewTypeBoundary()
                }
                // **「投稿する」とストーリーの行は置かない**（下の札の「投稿」とホームのストーリーの行と入口が重なる）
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
                            .modifier(ProfileTabSwipe(tabs: tabs, selection: $tab,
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
                        ProfileTabPager(tabs: tabs, selection: $tab,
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
        .onChange(of: tab) { _, now in
            if now != .posts { wantsDaily = false }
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
        await model.load(for: auth.userId)
        await loadFeed(force: true)
    }

    /// 右上の丸2つ（44pt のガラス）: 保存（写真と行きたい場所・2026-12-31 owner）と設定。**上のバーを出さないので、ここが入口**
    private var topButtons: some View {
        HStack(spacing: JPSpace.xs) {
            if auth.userId != nil {
                Button { openSaved(.photos) } label: { topButtonFace("bookmark") }
                    .accessibilityLabel(L("保存と行きたい場所", "Saved and Want to go"))
                    .accessibilityIdentifier("mypage.savedButton")
            }
            // 読んであるプロフィールを渡す（設定の頭のアカウントの札が、開いたときからそろう・2026-12-10）
            NavigationLink { SettingsView(profile: model.profile) } label: { topButtonFace("gearshape") }
                .accessibilityLabel(L("設定", "Settings"))
        }
        .buttonStyle(.plain)
        .padding(.trailing, JPSpace.s)
    }

    private func topButtonFace(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(Color.white)
            .frame(width: 44, height: 44)
            .jpGlass(in: Circle())
    }

    private func openSaved(_ tab: SavedTab) {
        openedSaved = .opening(SavedPage(tab: tab, model: model), over: openedSaved, with: NoPageInput())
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
        // 無ければ右上の丸の下から（数を丸の下に潜らせない）
        .padding(.top, bandShown ? -ProfileCover.avatarOverlap : WebTheme.minTapTarget)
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
    /// **旅の一冊は消していない**（下の札の「本棚」から入る）。
    ///
    /// 2026-12-02（札 #794・案 A）: **0件の間は列を出さない**（空の「新規」の丸だけの列が格子を押し下げていた）。
    /// 1件目はプロフィールの編集（名前の段の「編集」）の「ハイライトを作る」から。1件以上あれば今までどおり「新規」も並ぶ
    @ViewBuilder
    private var highlightsRow: some View {
        if let userId = auth.userId {
            HighlightsRow(userId: userId, isMine: true, bottomGap: 14)
        }
    }

    /// 札「人気」の中身（公開の写真だけ・`ProfilePopular`）
    private var popular: ProfilePopular {
        tabMemo.popular.value(for: model.photos) { ProfilePopular(model.photos) }
    }

    private var tabs: [ProfileTab] {
        ProfileTab.tabs(isMe: true, showsDaily: shelves.showsDaily, showsPopular: popular.showsTab(open: tab))
    }

    /// 「投稿」と「日常」の札に並べる写真
    private var shelves: ProfileShelves { ProfileShelves(trips: model.photos, daily: model.daily, alwaysShowsDaily: dailyAvailability.isAvailable) }

    /// 区分の札。`stuck` は上に留まった姿（地を黒 100%・下の線を白 12%・2026-10-30 owner 採用 #418）
    /// 2026-11-13 owner 承認（#187・案 B「絵と字」）: 幅を札の数で等しく割り、印の下に名前・高さ 56。
    /// 払っている間、線が指に付いてくる（中身の横の量 `tabPager.drag` を見る）
    private func tabPicker(stuck: Bool) -> some View {
        ProfileTabBar(tabs: tabs, selection: $tab, stuck: stuck,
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
            .modifier(ProfileTabOverlaySwipe(tabs: tabs, selection: $tab, control: tabPager))
            // 札の目印（`profile.tab.*`）は中に残す（入れ物の目印で上書きしない）
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mypage.tabs.pinned")
    }

    // 横の払いは `ProfileTabSwipe`（札の行と中身の両方・人のページと同じ部品・2026-10-24）。
    // 中身は指に付いてくる（2026-10-28・UIKit のパンで縦の送りと向きを分ける）

    /// 本棚。**自分の写真から**その場でまとめる（`TripBook.shelfTrips`）
    /// ——日付で束ねるのは公開写真だけ。1つの投稿にまとめた束は非公開でも一冊（自分だけの印付き）。
    /// マイページは本人にしか出ない
    /// 棚は `TripShelfList`。**旅の一覧の画面（`TripsView`）はここへ畳んだ**
    /// ——入口がマイページの札1つだけだった
    @ViewBuilder
    private var tripsArea: some View {
        // 計算は控えから（入力が変わったときだけ計算し直す・`MyPageTabMemo`）
        let trips = tabMemo.shelfTrips(model.photos)
        // 端末の写真の一冊（2026-10-16・`DeviceTripSection`）。投稿済みの日がある旅は外す
        // 載せたコマを端末の一冊から外す。日常に載せた写真も外す
        let posted = tabMemo.postedShots(model.allPhotos)
        shelfHeader.viewTypeBoundary()
        if trips.isEmpty && model.isLoading {
            // **読み込み中に「空」の文言を出さない**（初回は写真がまだ0枚）。v2: 行の骨格
            JPLoadingState(kind: .rows)
                .padding(.horizontal, ProfileV2.gutter)
        } else {
            // 公開一覧に載っている写真だけ個別ページが在る（`LikedPhotos.fromPublicFeed`）
            MyPageTripsShelf(deviceTrips: deviceTrips, trips: PreviewSession.tripShelfSample(trips, photos: model.photos),
                             posted: posted,
                             isPublic: LikedPhotos.fromPublicFeed(tabMemo.visibleFeed(feed, hidden: dropped)),
                             photos: model.photos, places: model.hasLoadedPhotos ? tabMemo.travelSummary(model.photos) : nil,
                             userId: auth.userId, onNewTrip: { showTripPlans = true })
        }
    }

    /// 本棚の頭: 自分だけに見えることと、旅行プランの入口
    private var shelfHeader: some View {
        // 大きな字で1行に入らないときは2行に分ける
        ViewThatFits(in: .horizontal) {
            HStack(spacing: JPSpace.s) {
                onlyMeNote
                Spacer(minLength: 0)
                tripPlansButton
            }
            VStack(alignment: .leading, spacing: 0) {
                onlyMeNote
                tripPlansButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ProfileV2.gutter)
    }

    private var onlyMeNote: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock").accessibilityHidden(true)
            Text(OnlyMe.text)
        }
        .font(JPFont.caption)
        .foregroundStyle(WebTheme.text3)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trips.onlyMe")
    }

    private var tripPlansButton: some View {
        Button { showTripPlans = true } label: {
            HStack(spacing: JPSpace.xs) {
                Image(systemName: "calendar").foregroundStyle(WebTheme.accent)
                Text(L("旅行プラン", "Trip plans"))
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(WebTheme.text3)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(WebTheme.foreground)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trips.plans")
    }

    /// 公開一覧を読む
    private func loadFeed(force: Bool = false) async {
        let fetched = try? await environment.gallery.fetchPhotos(force: force)
        guard !Task.isCancelled, let fetched else { return }
        feed = fetched
    }

    /// 札の上の知らせ（どの札でも同じ所に出す）
    @ViewBuilder
    private var photoBanners: some View {
        // **読み直しの失敗は、格子の上に再試行つきで出す**（格子は残す）
        if let reloadError = model.reloadError {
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
        }
    }

    private var postsState: ProfileSections.Posts { photosState(isEmpty: shelves.posts.isEmpty) }

    private func photosState(isEmpty: Bool) -> ProfileSections.Posts {
        ProfileSections.posts(isEmpty: isEmpty, isLoading: model.isLoading, hasLoaded: model.hasLoadedPhotos,
                              reloadFailed: model.reloadError != nil)
    }

    /// 投稿の格子の骨組みの1枚（場所は初めから取り、灰は 0.3 秒たってから）。読み上げは「読み込み中」1つ
    private func postBone(_ photo: Photo) -> some View {
        Rectangle()
            .fill(WebTheme.surface4)
            .revealsLate()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("読み込み中", "Loading"))
            .accessibilityHidden(photo.id != PhotoBones.grid.first?.id)
    }

    /// 札ごとの中身。**`tab` ではなく渡された札で分ける**——選んでいない札も持ち続ける（`ProfileTabPager`）
    @ViewBuilder
    private func tabContent(_ tab: ProfileTab) -> some View {
        // **一度読めた中身は、読み直しの失敗で消さない。** 詳細から戻るたびに
        // 読み直すので、一瞬の圏外で格子と本棚まで
        // 知らせ1枚に置き換わっていた。読み直しの失敗はモデルが上の
        // `reloadError`（格子の上の知らせ）に入れる。`errorMessage` は
        // **一度も写真を読めていない回だけ**で、そのときだけ欄ごと知らせに替える。
        if let error = model.errorMessage {
            ErrorBanner(message: error) { Task { await model.load(for: auth.userId) } }
            // 旅行プランは自分の写真の読み込みと無関係なので、読めない回も入口を残す
            if tab == .trips { shelfHeader.viewTypeBoundary() }
        } else if tab == .trips {
            // **写真の有無とは無関係に、ここで空の理由まで言う**
            tripsArea
        } else if tab == .daily {
            let state = photosState(isEmpty: shelves.dailyTab.isEmpty)
            if state == .empty {
                EmptyState(title: MyPageEmpty.dailyTitle, message: MyPageEmpty.dailyMessage, actionTitle: MyPageEmpty.dailyPostTitle,
                           actionIdentifier: "mypage.emptyDaily") { tabRouter.openPost(.daily) }
            } else {
                photoGrid(shelves.dailyTab, tab: .daily, bones: state == .bones)
                    // 押したマスから写真の詳細が広がる（`PhotoZoom`）
                    .photoZoomScope(shelves.dailyTab)
                    .viewTypeBoundary()
            }
        } else if tab == .popular {
            ProfilePopularGrid(photos: popular.photos, isMine: true, opened: $openedPhoto)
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
                photoGrid([], tab: .posts, showsDrafts: true).viewTypeBoundary()
            }
            MyPageEmptyPosts(deviceTrips: deviceTrips, onPost: { tabRouter.openPost(.photo) },
                             onShowTrips: { self.tab = .trips })
        } else {
            // 写真の並びの先頭に「下書き」の札（インスタのプロフィールと同じ置き方・2026-10-29・#400）。
            // はじめの読み込みでも札は残し、続きのマスに骨組みを置く
            photoGrid(shelves.posts, tab: .posts, showsDrafts: draftCount > 0, bones: postsState == .bones)
            // 押したマスから写真の詳細が広がる（`PhotoZoom`）
            .photoZoomScope(shelves.posts)
            .viewTypeBoundary()
        }
    }

    /// 自分の写真の格子（「投稿」と「日常」で同じ）
    private func photoGrid(_ photos: [Photo], tab: ProfileTab, showsDrafts: Bool = false, bones: Bool = false) -> some View {
        let multiple = tabMemo.multiPhotoIds(photos, tab: tab)
        return PhotoEvenGrid(photos: bones ? Array(PhotoBones.grid.dropLast(showsDrafts ? 1 : 0)) : photos,
                             leadAspect: showsDrafts ? ProfileV2.gridAspect : nil) {
            draftsTile
        } cell: { photo, large in
            if bones {
                postBone(photo)
            } else {
                photoCell(photo, in: photos, multiple: multiple.contains(photo.id), large: large)
            }
        }
    }

    private func photoCell(_ photo: Photo, in photos: [Photo], multiple: Bool, large: Bool) -> some View {
        PhotoZoomButton(photo: photo) { space in
            ZoomedPhotoPage(photo: photo, fromPublicFeed: false, context: photos, space: space)
                .open(in: $openedPhoto)
        } label: {
            MyPageGridCell(photo: photo, multiple: multiple, pinned: model.isPinned(photo.id), large: large)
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
            multiple: multiple))
        // **長押しで、旅と日常の入れ替え、ピン留め、並べ替え**。一覧の見た目は変えず、操作だけ足す
        .contextMenu {
            MyPagePhotoMenu(photo: photo, shelf: photos, pinned: model.pinnedIds, multiple: multiple) {
                choose($0, for: photo, in: photos)
            }
        }
    }

    private func choose(_ item: MyPagePhotoMenu.Item, for photo: Photo, in shelf: [Photo]) {
        switch item {
        case .move(let toDaily):
            let post = PhotoGroups.siblings(of: photo, in: model.allPhotos)
            Task {
                await DailyMove.shared.run(post, toDaily: toDaily, ledger: environment.gallery.edits, toasts: toasts,
                                           send: environment.photos.sendPatch)
            }
        case .pin(let on): Task { await model.setPinned(photo.id, pinned: on) }
        case .arrange: arranging = PhotoArrange(profile: shelf, pinned: model.pinnedIds)
        case .arrangePost: arranging = PhotoArrange(post: PhotoGroups.siblings(of: photo, in: shelf))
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

    /// 外から指された所を開く（`TabRouter.openMyPage(_:)`）。受け取るのは1回だけ。「保存」（上に積む）と「日常」は、
    /// 根が見えているときまで受け取らない
    private func takeRequested() {
        switch tabRouter.pendingMyPage {
        case .tab(.daily)?:
            guard isOnScreen else { return }
            _ = tabRouter.takePendingMyPage()
            if tabs.contains(.daily) {
                tab = .daily
            } else {
                // 日常の札がまだ無い（口が在るか分かる前）。写真を読み終えて札が出たら「日常」へ
                tab = .posts
                wantsDaily = !model.hasLoadedPhotos || !model.photos.isEmpty
            }
        case .tab(let requested)?:
            _ = tabRouter.takePendingMyPage()
            if tabs.contains(requested) { tab = requested }
        case .saved(let requested)?:
            guard auth.userId != nil, isOnScreen else { return }
            _ = tabRouter.takePendingMyPage()
            openSaved(requested)
        case nil: break
        }
    }

    /// 端末の下書きの件数と、枠の長押しに出す先頭5件を読み直す（前の版の1件を新しい形に移し、期限の過ぎたものを
    /// 消してから・`prepare` は1回）。呼ぶのは下書きが変わった・画面に戻った・人が替わったときだけ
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

    /// 型の境目で切った段と部品の、具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る。値も `body` も作らない）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = MyPageView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("pageBase", D.type { (v: V) in v.pageBase }),
            ("pageBars", D.type { (v: V) in v.pageBars }),
            ("pageLoads", D.type { (v: V) in v.pageLoads }),
            ("pageLifecycle", D.type { (v: V) in v.pageLifecycle }),
            ("pageSheets", D.type { (v: V) in v.pageSheets }),
            ("content", D.type { (v: V) in v.content }),
            ("topButtons", D.type { (v: V) in v.topButtons }),
            ("stats", D.type { (v: V) in v.stats }),
            ("travelSummary", D.type { (v: V) in v.travelSummary }),
            ("highlightsRow", D.type { (v: V) in v.highlightsRow }),
            ("pinnedTabRow", D.type { (v: V) in v.pinnedTabRow }),
            ("tripsArea", D.type { (v: V) in v.tripsArea }),
            ("shelfHeader", D.type { (v: V) in v.shelfHeader }),
            ("photoBanners", D.type { (v: V) in v.photoBanners }),
            ("scroll", D.type { (v: V, a: CGFloat, b: CGFloat) in v.scroll(topInset: a, viewport: b) }),
            ("header", D.type { (v: V, p: UserProfile) in v.header(p) }),
            ("avatar", D.type { (v: V, p: UserProfile) in v.avatar(p, side: 1) }),
            ("nameLine", D.type { (v: V, p: UserProfile) in v.nameLine(p) }),
            ("nameSlot", D.type { (v: V) in v.nameSlot() }),
            ("qrLink", D.type { (v: V) in v.qrLink() }),
            ("editLink", D.type { (v: V) in v.editLink() }),
            ("profileSetupNotice", D.type { (v: V, p: UserProfile) in v.profileSetupNotice(p) }),
            ("photoGrid", D.type { (v: V, a: [Photo]) in v.photoGrid(a, tab: .posts) }),
            ("photoCell", D.type { (v: V, p: Photo) in v.photoCell(p, in: [], multiple: false, large: false) }),
            ("gridCell", MyPageGridCell.Body.self),
            ("tabContent", D.type { (v: V, t: ProfileTab) in v.tabContent(t) }),
        ]
    }
}

/// 格子の写真の長押しのメニュー（「投稿」と「日常」で同じ・格子の型を深くしないよう、1つの型に分ける）
struct MyPagePhotoMenu: View {

    /// 並びは詳細の「…」と同じ（入れ替え、ピン留め）。そのあとに並べ替え
    enum Item: Hashable {
        case move(toDaily: Bool), pin(Bool), arrange, arrangePost

        var title: String {
            switch self {
            case .move(let toDaily): return DailyMove.menuTitle(toDaily: toDaily)
            case .pin(let on): return ProfilePinMenu.title(pinned: !on)
            case .arrange: return PhotoArrange.arrangeTitle
            case .arrangePost: return PhotoArrange.postTitle
            }
        }
        var symbol: String {
            switch self {
            case .move: return DailyMove.menuSymbol
            case .pin(let on): return on ? "pin" : "pin.slash"
            case .arrange: return "arrow.up.arrow.down"
            case .arrangePost: return "square.on.square"
            }
        }
        var identifier: String {
            switch self {
            case .move: return "mypage.move"
            case .pin: return "mypage.pin"
            case .arrange: return "mypage.arrange"
            case .arrangePost: return "mypage.arrangePost"
            }
        }
    }

    /// - Parameters:
    ///   - shelf: その札に並ぶ写真。並べ替えはこの中だけ（旅と日常を混ぜない）。動かせる写真が2枚から
    ///   - movesKind: 日常の口があるか（`DailyAvailability`）
    static func items(_ photo: Photo, in shelf: [Photo], pinned: [String], multiple: Bool, movesKind: Bool) -> [Item] {
        var items: [Item] = movesKind ? [.move(toDaily: !photo.isDaily)] : []
        items.append(.pin(!pinned.contains(photo.id)))
        if shelf.lazy.filter({ !pinned.contains($0.id) }).prefix(2).count == 2 { items.append(.arrange) }
        if multiple { items.append(.arrangePost) }
        return items
    }

    let photo: Photo
    let shelf: [Photo]
    let pinned: [String]
    let multiple: Bool
    let onSelect: (Item) -> Void

    var body: some View {
        ForEach(Self.items(photo, in: shelf, pinned: pinned, multiple: multiple,
                           movesKind: DailyAvailability.shared.isAvailable), id: \.self) { item in
            Button { onSelect(item) } label: { Label(item.title, systemImage: item.symbol) }
                .accessibilityIdentifier(item.identifier)
        }
    }
}

/// 自分の一覧の絞った写真は期限つきの URL（`/user/photos` が署名する）。期限切れで割れたら読み直して
/// 新しい URL をもらう（2026-10-18・札 #294・`SignedImageExpiry`）。マイページと「保存」に付ける
struct OwnPhotosRefetch: ViewModifier {
    let model: MyPageViewModel
    @EnvironmentObject private var auth: AuthStore

    func body(content: Content) -> some View {
        content.task(id: auth.userId) {
            guard auth.userId != nil else { return }
            var gate = SignedImageRefetchGate()
            for await url in SignedImageExpiry.signals() {
                // **この画面の写真のときだけ**・15秒に1回まで（ホームの1枚でマイページを読み直さない）
                guard model.allPhotos.containsImageURL(url), gate.shouldRefetch(after: url, now: Date()) else { continue }
                await model.load(for: auth.userId)
            }
        }
    }
}

/// マイページの格子の1枚（`MyPageView.gridCell` から出した・2026-11-15 札 #409）。投稿の前のプレビューの
/// マイページのページも**この部品で描く**（写しを作らない）。
///
/// **非公開の写真は一目で分かるようにする**
/// ——公開したつもりの写真が出ていない、がいちばん困る。
///
/// 大きさは置く側が決める（写真の形のマスに置くので切れない）。ピン留めと複数枚は右上の白い印（影つき・写真の上は白だけ）、
/// 非公開は写真を 55% に沈めて、同じ並びに鍵の印（2026-12-28 owner「写真に字を重ねない」。前は左下に「非公開」の字の札）。
/// **印は読み上げない**（格子の1枚の値として「非公開」と読む）
struct MyPageGridCell: View {

    let photo: Photo
    /// 同じ投稿の兄弟が並びに居るか（右上の複数枚の印）
    let multiple: Bool
    /// 先頭にピン留めしているか（右上のピンの印）
    var pinned = false
    /// 1枚で幅いっぱいか（大きい絵で読む）
    var large = false

    var body: some View {
        PhotoTile(photo: photo, style: .flush, large: large)
            .opacity(photo.published == false ? 0.55 : 1)
            .background(WebTheme.card)
            .overlay(alignment: .topTrailing) {
                // 細い縦長の写真では、印を縦に積む（隣の写真へはみ出さない）
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: JPSpace.xxs) { marks }
                    VStack(spacing: JPSpace.xxs) { marks }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.white)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                .padding(6)
                .accessibilityHidden(true)
            }
    }

    private var marks: some View {
        ForEach(Self.marks(isPrivate: photo.published == false, pinned: pinned, multiple: multiple), id: \.self) {
            Image(systemName: $0)
        }
    }

    /// 右上に並べる印（左から 鍵＝非公開、ピン、複数枚）
    nonisolated static func marks(isPrivate: Bool, pinned: Bool, multiple: Bool) -> [String] {
        [isPrivate ? "lock.fill" : nil, pinned ? "pin.fill" : nil, multiple ? "square.on.square" : nil].compactMap { $0 }
    }
}

/// 本棚（投稿した一冊と端末の一冊を1つに・札 #714）。**端末の一冊の店を見張るのはここだけ**
/// （2026-10-28 判断・`MyPageView.deviceTrips` の注記）。端末の写真の読み取りで描き直すのはこの棚の中だけ
private struct MyPageTripsShelf: View {
    @ObservedObject var deviceTrips: DeviceTripShelfStore
    let trips: [TripBook.Trip]
    let posted: [LibraryTrips.PostedShot]
    let isPublic: (Photo) -> Bool
    /// 自分の写真（旅の途中の旅行プランの背の写真）
    let photos: [Photo]
    /// 「旅した場所」の地図に出す数と持ち主
    let places: ProfileTravelRecord.Summary?
    let userId: String?
    /// 点線の背「旅を計画する」（旅行プランの画面へ）
    let onNewTrip: () -> Void

    /// 棚に出す端末の旅。見本の「旅が無いとき」は出さない（`PreviewSession.tripShelfSample`）
    static func shownDeviceBooks(_ store: DeviceTripShelfStore, posted: [LibraryTrips.PostedShot]) -> [LibraryTrip] {
        PreviewSession.hidesDeviceTrips ? [] : store.books(posted: posted, isMine: true)
    }

    /// 写真を読み終えたら、棚の一冊と木目の絵を主の糸の外で先に作り、一冊は自分の棚の控え（`BookMemo.mine`）に入れる（2026-12-10 判断・札 #857）。
    /// 棚を開いた時に一冊を作ると、作り終えるまで骨組みを挟み、そのあと棚を一度に組むことになる（Mac run 2306・2311 の塞がりが
    /// main より大きかった）。旅をまとめる計算も外で行う。旅が無ければ何もしない
    static func prewarm(photos: [Photo], all: [Photo], deviceTrips: DeviceTripShelfStore) async {
        guard !photos.isEmpty else { return }
        // 棚の木目の絵も先に作る（本棚を初めて描く1コマで作らない）
        await WoodGrain.prepare()
        let grouped = await OffMain.run { (trips: TripBook.shelfTrips(from: photos, labels: TripBookNames.own), posted: LibraryTrips.postedShots(of: all)) }
        let input = TripShelfList.ShelfInput(posted: PreviewSession.tripShelfSample(grouped.trips, photos: photos),
                                             device: shownDeviceBooks(deviceTrips, posted: grouped.posted).filter(TripBookshelf.showsOnShelf),
                                             names: deviceTrips.names)
        guard !input.isEmpty else { return }
        _ = await TripShelfList.makeBooks(input, memo: .mine)
    }

    /// 棚に出す「旅が見つかりませんでした」。投稿した旅があれば棚が埋まっているので言わない
    static func shownNotFound(_ store: DeviceTripShelfStore, hasTrips: Bool) -> DeviceTripNotFound? {
        hasTrips || PreviewSession.hidesDeviceTrips ? nil : store.notFound
    }

    var body: some View {
        let notFound = Self.shownNotFound(deviceTrips, hasTrips: !trips.isEmpty)
        VStack(alignment: .leading, spacing: 20) {
            // 背表紙の棚と、旅が無いときの1行は `TripShelfList`（旅の側の部品）
            // これからの旅行プラン（白い本）は、棚が出たあとに足す（`TripPlanShelfLoader`・2026-12-23）
            TripPlanShelfLoader(photos: photos) { upcoming in
                TripShelfList(trips: trips, isPublic: isPublic,
                              deviceBooks: Self.shownDeviceBooks(deviceTrips, posted: posted), deviceNames: deviceTrips.names,
                              deviceNotFound: notFound, upcoming: upcoming, onNewTrip: onNewTrip,
                              places: places, userId: userId, sharedMemo: .mine)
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
    /// 旅の写真（下書きも）。日常は `daily`
    @Published private(set) var photos: [Photo] = []
    /// 日常の写真（下書きも・2026-12-31）。地図、県、本棚、人気、端末の検索には渡さない
    @Published private(set) var daily: [Photo] = []
    /// 旅と日常の両方（保存の引き当て、投稿済みの見分け）
    var allPhotos: [Photo] { daily.isEmpty ? photos : photos + daily }
    /// **サーバーから読めた**自分の写真（公開中の id と、取りに行った時刻）。
    /// 画面はこれで「消した・非公開にした」印を外す（`ModerationStore.confirmPublished`）。
    /// `photos` の変化で見ない——ピン留めの並べ替えでも変わり、読み直しに失敗した古い
    /// 一覧で印を外していた
    struct ServerRead: Equatable {
        /// 答えの持ち主（受け取った時点の `auth.userId` ではなく、取りに行った人）
        let owner: String?
        let publishedIds: [String]
        /// 公開中のうち、全員が見られる写真（範囲を絞った写真は乗車券にしない）
        let openIds: [String]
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
    private let api: APIClient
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
        // 旅と日常の合計（枚数の上限と同じ数え方）
        if hasLoadedPhotos { return .loaded(photos.count + daily.count) }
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
        self.api = api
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
            // 旅と日常を1回で読み、下で分ける
            async let photos = self.photoService.allMyPhotos()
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
                merged = DailyMove.shared.applied(to: merged)
                // 読んでいる間に並べ替えたら、いま見えている順を残す（読んだ答えは並べる前の順）
                if ordersAtStart != orderWrites { merged = PhotoArrange.copyOrder(from: allPhotos, onto: merged) }
                place(merged)
                hasLoadedPhotos = true
                serverRead = ServerRead(owner: activeUser, publishedIds: loadedPhotos.filter { $0.published != false }.map(\.id),
                                        // 日常の写真は乗車券にしない
                                        openIds: loadedPhotos.filter { !$0.isDaily && PassExchange.isPublicCard($0) }.map(\.id),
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
        // 見本の管理者（`-JPPreviewAdmin`）は、非公開の写真も入った自分の一覧を見本の通信から読む
        // （公開の一覧には、運営が非公開にした写真が無い）。いちばん新しい1枚を先頭で見るので、留めた写真は並べない
        let admin = PreviewSession.admin
        self.pinnedIds = admin ? [] : publicProfile?.pinnedPhotoIds ?? []
        let all = try? await (admin ? self.photoService.myPhotos() : self.gallery.fetchPhotos())
        let daily = await previewDaily(userId)
        if let all, gen == generation {
            let mine = all.filter { ($0.userId ?? $0.uploadedBy) == userId }
            place(mine + daily)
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

    /// 見本の日常（`-JPPreviewMyDaily` のときだけ）
    private func previewDaily(_ userId: String) async -> [Photo] {
        guard PreviewSession.myDailyCount != nil else { return [] }
        return (try? await DailyService(api: api).of(userId: userId, cursor: nil, signedIn: true).items) ?? []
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
        daily = []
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
        place(PostedPhotos.merge(loaded: allPhotos, posted: shown, owner: userId))
    }

    /// 旅と日常に分けて並べる。留めた写真は、それぞれの先頭
    private func place(_ all: [Photo]) {
        photos = PhotoPinning.pinnedFirst(all.filter { !$0.isDaily }, pinned: pinnedIds)
        daily = PhotoPinning.pinnedFirst(all.filter(\.isDaily), pinned: pinnedIds)
    }

    /// 旅と日常を入れ替えた分を、読み直しを待たずに並べ直す
    func applyMoves(_ move: DailyMove = .shared) {
        // 入れ替えで並び順は変わらない。移した姿は前の順を持っていることがあるので、いま見えている順を写す
        let moved = PhotoArrange.copyOrder(from: allPhotos, onto: move.applied(to: allPhotos))
        move.noteOrder(moved)
        guard moved != allPhotos else { return }
        // 移った写真を、投稿した順の場所へ入れる
        place(GallerySort.new.apply(moved))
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
        DailyMove.shared.noteOrder(saved)
        place(PhotoArrange.sorted(PhotoArrange.copyOrder(from: saved, onto: allPhotos)))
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
            place(allPhotos)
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
                place(allPhotos)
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
            place(allPhotos)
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
    /// 日常0枚の見出し、本文、次の一手
    static var dailyTitle: String { L("日常の写真はまだありません", "No everyday photos yet") }
    static var dailyMessage: String {
        L("ふだんの写真を、旅と分けてここに並べられます。場所は付きません。",
          "Keep everyday photos here, apart from your trips. No location is added.")
    }
    static var dailyPostTitle: String { L("日常の写真を投稿する", "Post an everyday photo") }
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
}
