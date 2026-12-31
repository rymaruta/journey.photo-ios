import SwiftUI
import UIKit

/// 他の人のプロフィール（板 31）。
///
/// 並びはマイページ（板 05c）と同じ部品で組む: カバー（`ProfileCover`）に 84pt の
/// アイコンを重ね、名前・「@ユーザー名 · 居住地」・ひとことと自己紹介、数の1行、
/// ストーリーハイライト、下線の札（`ProfileTabBar`）、写真の格子。
///
/// **上のバーは見えなくするが、消さない。** 板はバーを出さずにカバーの上に「戻る」と
/// 「この人の操作」の丸を浮かせる。バーを隠して自前の「戻る」を置くと、画面の左端から
/// 払って戻る操作が効かなくなる（`MyPageView` はタブの根なので戻る先が無く、隠せる）。
/// だから地を透かし（`toolbarBackground(.hidden)`）、中央の題を塞ぐ。
/// iOS 26 ではバーの戻ると右の項目がガラスの丸で描かれる＝板と同じ形になる。
/// **それより前の iOS では丸の地が無い**（矢印と「…」だけがカバーの上に乗る）
struct UserProfileView: View {

    let userId: String
    /// 会話（`DMConversationView` の見出し・…）から開いたか。**そのときは「メッセージ」で会話を積み直さず、戻る**
    /// （会話 → プロフィール → 同じ会話…と重なり、どれも10秒ごとに読み直していた・2026-11-10）
    var fromConversation = false
    @Environment(\.dismiss) private var dismiss
    /// 下の札へ移っても見えるか（ストーリーやいいねした人のシートの中では偽。空の画面のボタンを出さない）
    @Environment(\.tabMovesReachable) private var tabMovesReachable

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @StateObject private var model = UserProfileViewModel()
    /// この人の日常（`GET /user/daily/{id}`・2026-12-31）。口の無いサーバー、読めなかった回は空＝札を出さない
    @StateObject private var daily = DailyPages()
    /// この人の旅のトランク（板 ProfileTrunk・2026-10-18）。見せていない（404）・読めないときは段ごと出さない
    @StateObject private var trunk = TheirTrunkModel()
    @EnvironmentObject private var connectivity: Connectivity
    @State private var showBlockConfirm = false
    /// 通報のシート（写真の通報と同じ `ReportSheet`・2026-12-07 札 #782。前はメールのアプリを開いていた）
    @State private var showReport = false
    @State private var showUnfollowConfirm = false
    /// ログインしていない人の「フォローする」から開くログインの画面と、ログインできたら済ませる続き（2026-11-16 判断 A4）
    @State private var signInAsk: SignInRequest?
    @State private var signInOpen: SignInRequest?
    @State private var afterSignIn: SignInFollowUp?
    @State private var tab: ProfileTab = .posts
    /// 札の行の上端（スクロールの見えている枠から）と高さ。替えたとき頭から見せるか・最低の高さに使う（2026-10-24）
    /// 札の行の上端の控え（見張らない箱。送るたびに画面全体を作り直さない・`ProfileTabRowSpot`）
    @State private var tabRow = ProfileTabRowSpot()
    /// 中身の横の量の箱を札の行と分け合う（払っている間、札の行の線が指に付いてくる・2026-11-13 #187 案 B）
    @State private var tabPager = ProfileTabPagerControl<ProfileTab>()
    @State private var tabRowHeight: CGFloat = WebTheme.minTapTarget
    /// 旅の記録の計算の控え（描き直しのたびに数え直さない・2026-10-28）
    @State private var travelMemo = OthersTravelMemo()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// カバー写真が出せたか（板 31。出せなければ帯を出さない）
    @State private var hasCover = false
    /// 中身が時計の下に入ったか（`ScrolledUnderClock`）
    @State private var scrolledUnderClock = false
    @EnvironmentObject private var hidden: ModerationStore
    /// 格子から落とす「見せない」の写し。**前面が確定したときだけ取る**
    /// ——見ている最中／スワイプ途中に絞ると、押した元が消えて詳細が閉じる
    @State private var dropped = ModerationSnapshot()
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    @ToastSender private var toasts
    /// 画面に出ているか（`MyPageView` と同じ）。ブロックを解いたときの読み直しを、
    /// 出ている間だけその場で・出ていなければ戻ってきたときにする
    @State private var isOnScreen = false
    /// ブロックを解いたが、まだ読み直していない（画面に出ていなかった）
    @State private var reloadOnAppear = false
    /// 名前の横のバッジを押した → この人のバッジの棚。「メッセージ」を押した → この人との会話。どちらも箱に入れて積む（`PageBox`）
    @State private var opened: PageBox<AppPage>?
    /// 格子で押した写真
    @State private var openedPhoto: PageBox<ZoomedPhotoPage>?

    /// 板 v2 UserProfile: 3列・隙間 2pt・縦長 4:5・角なし（マイページと同じ `ProfileV2`）
    private let columns = ProfileV2.gridItems

    /// ログインしていて、自分以外で、ブロック中でないページか
    /// （フォロー・一覧の丸・ハイライト・ブロックはこの時だけ。`ProfileLine.canAct`）。
    /// ブロックはこの画面でも起きるので、`hidden` の中身を毎回見る
    private var canAct: Bool {
        ProfileLine.canAct(viewerId: auth.userId, userId: userId, blocked: hidden.blockedUserIds)
    }
    private var isBlocked: Bool { hidden.blockedUserIds.contains(userId) }
    /// ⋯ の「プロフィールを共有」に渡すリンク（自分の頁・ブロックした人は nil・`ProfileShareLink`）
    private var shareURL: URL? {
        ProfileShareLink.url(userId: userId, viewerId: auth.userId, blocked: hidden.blockedUserIds)
    }

    // **画面は段に分け、段の頭を型の境目（`viewTypeBoundary`）で切る**（札 #1068。写真の詳細と同じ形）。
    // 修飾子や部品を足すときは、近い段に入れて `ScreenTypeStackTests` の上限（24）を守る

    /// 頁の中身（いちばん内側の段）
    private var pageContent: some View {
        GeometryReader { geo in
            if model.isMissing {
                missingState
            } else {
                ZStack(alignment: .top) {
                    scroll(topInset: geo.safeAreaInsets.top, viewport: geo.size.height)
                        .viewTypeBoundary()
                        // カバーがあれば画面の上端から敷く（戻るの丸がカバーの上に乗る）。
                        // 無ければ帯も灰色の空き地も置かず、バーの下から始める
                        .ignoresSafeArea(edges: hasCover ? .top : [])
                    // **時計とバーの裏に黒のぼかし**（マイページと同じ `TopBarScrim`）。
                    // バーの地を透かしているので、敷かないと上へ送った写真が時計・戻る・
                    // 「…」の真下を流れて読めない。iOS 17〜25 は丸に地が無く、明るい
                    // カバーの上でも矢印が沈む
                    TopBarScrim(topInset: geo.safeAreaInsets.top, covered: scrolledUnderClock)
                        .animation(.easeOut(duration: 0.2), value: scrolledUnderClock)
                }
            }
        }
        .webScreen()
    }

    /// 見出しのバーと、積む画面とシートの段
    private var profilePage: some View {
        pageContent
        .viewTypeBoundary()
        // 題は戻る文字（次の画面）と読み上げのために持つ。見えるところには出さない
        .navigationTitle(model.shownName ?? Labels.Navigation.profile)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .boxedDestination(item: $opened)
        .boxedDestination(item: $openedPhoto, input: NoPageInput())
        .sheet(isPresented: $showReport) {
            // 写真の通報と同じシート・同じ理由の選び方。「この人をブロックする」も同じ所に出る
            ReportSheet(photoId: "", ownerId: userId,
                        user: ReportSheet.UserReport(userId: userId, name: model.shownName ?? ""))
        }
        .blockConfirmation(isPresented: $showBlockConfirm) {
            Task { await run(.block) }
        }
        // いちばん深い枝なので外側に置く（内側だと、上の修飾子のぶんまで深くなる）
        .toolbar { toolbarItems }
    }

    var body: some View {
        profilePage
        .viewTypeBoundary()
        .onAppear {
            switch front.appear() {
            case .first:
                landOnScreen()
            case .returning:
                frontSettle?.cancel()
                frontSettle = Task {
                    try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                    guard !Task.isCancelled, front.confirm() else { return }
                    landOnScreen()
                }
            }
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
            isOnScreen = false
        }
        // 🔴 **ブロックを解いたら読み直す。** ブロックで格子を空にしたまま、下に残った
        // この画面で設定（ブロック中の人）から解くと、「0 写真」「まだありません」と
        // ブロック前のフォロワー数が出たままだった
        .onChange(of: isBlocked) { was, now in
            guard was, !now else { return }
            if isOnScreen {
                dropped = hidden.snapshot
                Task { await model.load(userId: userId, environment: environment, viewerId: auth.userId) }
                Task { await loadDaily() }
                Task { await loadTrunk() }
            } else {
                reloadOnAppear = true
            }
        }
        // **見ている人が替わっても読み直す。** 相手だけを鍵にしていたので、開いたまま
        // 別の人でログインし直すと「フォロー中」が前の人の値のまま出て、押すと
        // 逆向きに送っていた（前の人が誰をフォローしているかも見えた）
        .task(id: "\(userId)|\(auth.userId ?? "")") {
            await model.load(userId: userId, environment: environment, viewerId: auth.userId)
            await runAfterSignIn()
        }
        // 2026-11-16 判断（A4）: ログインしていない人の「フォローする」→ 登録の側でログインの画面 → ログインできたらフォロー
        .signInPrompt(ask: $signInAsk, open: $signInOpen, onSignedIn: { followUp in
            afterSignIn = followUp
            Task { await runAfterSignIn() }
        })
        // 日常も別に読む
        .task(id: "daily|\(userId)|\(auth.userId ?? "")") { await loadDaily() }
        // トランクは写真の一覧と別に読む（遅くても見出し・格子を待たせない）
        .task(id: "trunk|\(userId)|\(auth.userId ?? "")") { await loadTrunk() }
        // 共通のフォロー（案8・`MutualFollowers`）。プロフィールの読み込みと並べて読む（格子を待たせない）
        .task(id: "mutual|\(userId)|\(auth.userId ?? "")") {
            await model.loadMutual(userId: userId, environment: environment, viewerId: auth.userId)
        }
    }

    /// 退会した・見つからない人（404）の頁（2026-11-30 判断）。**「もう一度試す」は出さない**（読み直しても同じ）。
    /// 空の形で「見られない」と言い、戻る一手を置く（会話の「この会話は表示できません」と同じ並び）
    private var missingState: some View {
        ScrollView {
            EmptyState(icon: nil, title: UserProfileEmpty.missingTitle, message: UserProfileEmpty.missingMessage,
                       actionTitle: L("戻る", "Go back"), actionIdentifier: "profile.missing.back") {
                dismiss()
            }
            .padding(.top, JPSpace.emptyTop)
        }
        .accessibilityIdentifier("profile.missing")
    }

    private func loadTrunk() async {
        await trunk.load(userId: userId, service: environment.trunk, signedIn: auth.userId != nil,
                         offline: connectivity.isOffline, isSelf: userId == auth.userId)
    }

    /// 前面確定後: 写しを当て、ブロック解除後の読み直しがあれば走らせる
    private func landOnScreen() {
        dropped = hidden.snapshot
        isOnScreen = true
        if reloadOnAppear {
            reloadOnAppear = false
            Task { await model.load(userId: userId, environment: environment, viewerId: auth.userId) }
            Task { await loadDaily() }
            Task { await loadTrunk() }
        }
    }

    private func loadDaily() async {
        let service = environment.daily
        let (owner, signedIn) = (userId, auth.userId != nil)
        await daily.load(keepingPages: true) { try await service.of(userId: owner, cursor: $0, signedIn: signedIn) }
    }

    private func scroll(topInset: CGFloat, viewport: CGFloat) -> some View {
        // 見えている上端（カバーを時計の裏まで伸ばしたときは時計の下）と、スクロールの見えている高さ
        let visibleTop = hasCover ? topInset : 0
        let scrollHeight = viewport + visibleTop
        return ScrollViewReader { reader in
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                // 板: 見出し・数・ハイライトの間は 14pt 前後（v2 の物差しで 12）、その下の札と格子は 16pt
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    VStack(alignment: .leading, spacing: 0) {
                        ProfileCover(url: model.profile?.coverURL(cacheBust: model.cacheBust),
                                     reserve: hasCover) { hasCover = $0 }
                        if model.profile == nil && model.isLoading && model.errorMessage == nil {
                            // 2026-11-12 判断（第2章「画面の状態とそろえ」）: 開き始めは**頭の形の灰**（顔 88・数・名前・「フォローする」）。
                            // 空の丸と名前の無い頭を出さない。下の札の行と格子の骨格はそのまま続く
                            JPLoadingState(kind: .profile(mainAction: ProfileLine.reservesFollow(
                                viewerId: auth.userId, userId: userId, blocked: hidden.blockedUserIds)))
                        } else {
                            header.viewTypeBoundary()
                        }
                    }
                    if model.profile != nil {
                        // 「A、B ほかN人がフォローしています」（案8）
                        mutualRow
                        // 旅のトランク（訪れた場所の上）
                        theirTrunk.viewTypeBoundary()
                        // 国と距離の数だけ（旅の一冊と地図は本人だけのもの・2026-12-31 owner）
                        travelRecord
                        if canAct {
                            // 板 31 の丸の列。**無い人には何も出さない**（`ProfileSections.showsHighlights`）。
                            // 見られるのは本人とフォロワーだけなので、**フォローを変えたら
                            // 作り直して読み直す**（鍵が変わる）。そのままだと外した後も
                            // 輪が残り、押すと 404 になる
                            HighlightsRow(userId: userId, isMine: false)
                                .id(ProfileLine.highlightsKey(userId: userId,
                                                              isFollowing: model.isFollowing))
                        }
                    }
                }

                // **端末にしか無い札は出さない**（`ProfileTab.tabs`）
                // 札の行と中身は横に払っても切り替わる（マイページと同じ部品・2026-10-24 判断）。
                // 2026-11-13（#187・案 B「絵と字」）: マイページと同じ札の行（印の下に名前・高さ 56）。札が1つの間は行ごと出さない。
                // 札の行と中身は横の量の箱（`tabPager`）を分け合い、どちらで払っても中身と線が指に付いてくる
                if tabs.count > 1 {
                    ProfileTabBar(tabs: tabs, selection: $tab,
                                  iconColumns: true, follow: tabPager.drag)
                        .modifier(ProfileTabSwipe(tabs: tabs, selection: $tab,
                                                  follow: tabPager.drag,
                                                  willShow: { next in tabPager.willShow?(next) },
                                                  probeTag: "row", yieldsToHorizontalScrollers: false))
                        .id(ProfileTabScroll.rowID)
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .scrollView)
                        } action: { frame in
                            if let height = tabRow.record(frame, height: tabRowHeight) { tabRowHeight = height }
                        }
                }

                // 最低の高さは「見えている高さ − 札の行と間」（いちばん下まで送っても札の行が上端に残る）
                ProfileTabPager(tabs: tabs, selection: $tab,
                                minHeight: ProfileTabScroll.minPageHeight(viewport: scrollHeight, visibleTop: visibleTop,
                                                                          rowHeight: tabRowHeight, spacing: JPSpace.m),
                                rowOverflow: { ProfileTabScroll.rowOverflow(rowMinY: tabRow.minY, visibleTop: visibleTop) },
                                control: tabPager) { page in
                    VStack(alignment: .leading, spacing: JPSpace.m) {
                        tabContent(page)
                    }
                }
            }
            // 中身が時計の下に入ったかを見る（入ったときだけ時計の下を黒で塗る・`TopBarScrim.covered`）
            .onGeometryChange(for: Bool.self) { proxy in
                ScrolledUnderClock.covered(contentMinY: proxy.frame(in: .scrollView).minY)
            } action: { scrolledUnderClock = $0 }
        }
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

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        // **中央は空けておく**（`AppHeader` と同じ塞ぎ方）。名前は下の見出しにある
        ToolbarItem(placement: .principal) {
            Color.clear.frame(width: 1, height: 1)
                .accessibilityHidden(true)
        }
        // 見られないアカウントには「…」を出さない（共有・通報・ブロックする相手の頁が無い）
        if (canAct || shareURL != nil) && !model.isMissing {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // プロフィールのリンクを共有（2026-11-15・札 #545 段1）。リンクだけ（画像は渡さない・`ProfileShareLink`）。
                    // 自分の頁・ブロックした人には出さない。ログインしていなくても渡せる
                    if let shareURL {
                        ShareLink(item: shareURL, preview: SharePreview(ProfileShareLink.previewTitle(model.shownName ?? Labels.Navigation.profile))) {
                            Label(ProfileShareLink.shareProfileLabel, systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("userProfile.share")
                    }
                    // 通報（審査 1.2）。2026-12-07（札 #782）: 写真の通報と同じアプリの中のシートで送る
                    // （`POST /users/{id}/report`。前はメールのアプリを開いていた）
                    if canAct {
                        Button { showReport = true } label: {
                            Label(Labels.Common.report, systemImage: Labels.Common.reportSymbol)
                        }
                        Button(role: .destructive) { showBlockConfirm = true } label: {
                            Label(L("この人をブロック", "Block this person"), systemImage: "hand.raised")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .webToolbarIcon()
                        .accessibilityLabel(L("この人の操作", "More actions"))
                }
                // 画面写真の試験が ⋯ を探す目印（2026-11-15・run 1337 で読み上げの名前では見つからなかった）
                .accessibilityIdentifier("userProfile.more")
            }
        }
    }

    /// 🔴 ブロック・通報した写真を落とした一覧。以前は読み込んだまま描いていて、
    /// 詳細でブロックして戻っても、その人の写真の格子が押せた（審査 1.2）
    ///
    /// 2026-12-14 軽量化・札 #899: 写真と落とした人が変わったときだけ絞り直す。前は描き直すたびに十回ほど、
    /// 格子のマスごとの前後の写真でも絞り直していた。同じ入れ物を返すので、旅の記録の控えの比べも速い
    private var shownPhotos: [Photo] {
        let key = ShownPhotosKey(photos: model.photos, dropped: dropped)
        return shownPhotosMemo.value(for: key) { dropped.visible(model.photos) }
    }

    @State private var shownPhotosMemo = DerivedMemo<ShownPhotosKey, [Photo]>()

    /// 札「人気」の中身（公開の写真だけ・`ProfilePopular`）。写真が変わったときだけ並べ直す
    private var popular: ProfilePopular {
        let photos = shownPhotos
        return popularMemo.value(for: photos) { ProfilePopular(photos) }
    }

    @State private var popularMemo = DerivedMemo<[Photo], ProfilePopular>()

    private var tabs: [ProfileTab] {
        ProfileTab.tabs(isMe: false, showsDaily: shelves.showsDaily, showsPopular: popular.showsTab(open: tab))
    }

    /// 「投稿」と「日常」の札に並べる写真
    private var shelves: ProfileShelves {
        ProfileShelves(trips: shownPhotos,
                       daily: isBlocked ? [] : PhotoPinning.pinnedFirst(dropped.visible(daily.photos ?? []),
                                                                        pinned: model.profile?.pinnedPhotoIds ?? []))
    }

    /// 写真の数。旅と日常の合計なので、日常の答えが出るまで言わない
    private var photoCount: ProfileLine.PhotoCount {
        guard daily.photos != nil else { return .pending }
        let shelves = shelves
        if case .failed = model.photoCount, !shelves.daily.isEmpty { return .loaded(shelves.daily.count) }
        return model.photoCount.shown(shelves.trips.count + shelves.daily.count)
    }

    struct ShownPhotosKey: Equatable {
        let photos: [Photo]
        let dropped: ModerationSnapshot
    }

    /// 旅のトランクの段（板 ProfileTrunk）。**読めて中身があるときだけ**出す——見せていない（404）・
    /// 読み込み中・失敗・ブロックの関係では、空の枠も灰色の空き地も置かない
    @ViewBuilder
    private var theirTrunk: some View {
        if trunk.showsOnProfile(blocked: isBlocked), let shown = trunk.trunk {
            NavigationLink {
                TheirTrunkView(userId: userId, ownerName: model.shownName, handle: model.profile?.username,
                               homeLocation: model.profile?.homeLocation, profile: model.profile, photos: shownPhotos,
                               photosReady: model.photoCount != .pending, model: trunk)
            } label: {
                TheirTrunkCard(trunk: shown, ownerName: model.shownName)
            }
            .buttonStyle(TrunkPressStyle())
            .padding(.horizontal, ProfileV2.gutter)
            .accessibilityIdentifier("profile.trunk")
        }
    }

    /// 旅の記録の一行（マイページと同じ `TravelSummaryCard`・2026-12-28）。
    /// 国と地域と旅した距離（行った県は本人の端末の記録なので出さない）。**数だけで、押しても開かない**。
    /// **この人の公開写真だけ**から作り、ブロックの関係なら出さない（`ProfileTravelRecord.othersPhotos`・2026-10-16 判断）。
    /// 国も距離も無い人・読み込み中・取れなかった回は行ごと出さない（板 F33「灰色の空き地も置かない」）
    @ViewBuilder
    private var travelRecord: some View {
        let summary = travelMemo.othersSummary(shownPhotos, blocked: isBlocked)
        if TravelSummaryCardModel.showsForOthers(summary) {
            TravelSummaryCard(summary: summary, isMine: false)
        }
    }

    /// 札ごとの中身。**`tab` ではなく渡された札で分ける**——選んでいない札も持ち続ける（`ProfileTabPager`）
    @ViewBuilder
    private func tabContent(_ tab: ProfileTab) -> some View {
        let shelves = shelves
        switch UserProfileContent.resolve(errorMessage: model.errorMessage, isBlocked: isBlocked,
                                          // 旅が1枚も無い間は、日常の答えも待ってから「まだありません」と言う
                                          photoCount: shelves.trips.isEmpty && daily.photos == nil ? .pending : model.photoCount,
                                          fetched: model.photos.count + shelves.daily.count, shown: shelves.posts.count) {
        case .error(let message):
            ErrorBanner(message: message) {
                Task { await model.load(userId: userId, environment: environment, viewerId: auth.userId) }
            }
        case .blocked:
            blockedState
        case .photosFailed:
            ErrorBanner(message: Labels.Common.loadFailed) {
                Task { await model.load(userId: userId, environment: environment, viewerId: auth.userId) }
            }
        case .loading:
            // 2026-11-12 判断（第2章）: 字の線は付けず格子だけ（格子と同じ縦長の形）
            JPLoadingState(kind: .photoGrid(count: 9, aspect: ProfileV2.gridAspect))
        case .empty:
            // 全部通報して戻った回も、白紙にせず案内を出す。
            // 2026-11-12 判断（第2章「画面の状態とそろえ」）: 空の一手も**ほかの画面と同じボタン1つ**
            // （写真の無い画面の主ボタン＝真鍮の塗り＋墨）。以前は真鍮の下線の字で、空の形が画面ごとに割れていた
            // 見出しは「公開された写真」のまま（見ている人に見えるのは公開の写真だけ）。自分のページなら自分向けの文と一手
            let empty = UserProfileEmpty(isSelf: userId == auth.userId)
            EmptyState(title: UserProfileEmpty.title, message: empty.message,
                       actionTitle: empty.offeredAction(reachable: tabMovesReachable), actionIdentifier: empty.actionIdentifier) {
                if empty.isSelf { TabRouter.shared.openPost(.photo) } else { TabRouter.shared.openSearch() }
            }
        case .photos where tab == .popular:
            ProfilePopularGrid(photos: popular.photos, isMine: false, opened: $openedPhoto)
        case .photos:
            photoGrid(tab == .daily ? shelves.dailyTab : shelves.posts).viewTypeBoundary()
        }
    }

    /// 写真の格子（「投稿」と「日常」で同じ）。日常は下まで送ると続きを読む
    private func photoGrid(_ photos: [Photo]) -> some View {
        VStack(spacing: JPSpace.xs) {
            LazyVGrid(columns: columns, spacing: ProfileV2.gridSpacing) {
                ForEach(photos) { photo in
                    PhotoZoomButton(photo: photo) { space in
                        // 日常は、作り置きの頁が無い（公開の一覧の写真ではない）
                        ZoomedPhotoPage(photo: photo, fromPublicFeed: !photo.isDaily, context: photos, space: space).open(in: $openedPhoto)
                    } label: {
                        PhotoFrame(photo: photo, aspect: ProfileV2.gridAspect, corner: 0)
                            .background(WebTheme.card)
                    }
                    .buttonStyle(.plain)
                    // 読み上げ: 「場所の写真。撮った人 さん。日付。」（案8・札 #800。前は名前が空だった）
                    .accessibilityLabel(PhotoSpoken.label(photo))
                    // 写真を開いて閉じる試験が人のページの写真を見分ける目印（`testPhotoZoomReturnsToGridCell`）
                    .accessibilityIdentifier("profile.photo")
                    // 最後のマスが出たら続きを読む（読めなかった回は、下の「もう一度」に任せる）
                    .onAppear {
                        if photo.id == photos.last?.id, photo.isDaily, !daily.moreFailed { Task { await daily.loadMore() } }
                    }
                }
            }
            // 押したマスから写真の詳細が広がる（`PhotoZoom`）
            .photoZoomScope(photos)
            if photos.first?.isDaily == true { DailyMoreRow(pages: daily) }
        }
    }

    /// 見出し（2026-12-28 の板 UserProfile。マイページと同じ並び）: 88pt のアイコン（黒い 4pt の縁）の右に数の3列、
    /// その下に明朝 26 の名前、「@ユーザー名 居住地」、幅いっぱいの「フォローする」、ひとことと自己紹介、曲。
    /// ボタンは自己紹介より上に置く（長い自己紹介で最初の画面の外へ押し出されない）。
    /// フォロワーとフォロー中の一覧へは数の札から開く
    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            faceRow.viewTypeBoundary()
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                HStack(spacing: 6) {
                    Text(model.shownName ?? "—")
                        .font(JPFont.screenTitle)
                        .foregroundStyle(Color.white)
                        // 題は上のバーに出さないので、画面の見出しは名前が受け持つ
                        .accessibilityAddTraits(.isHeader)
                    // 公式の封印 → Pro マーク → 選んだバッジ。バッジを押すとこの人の棚
                    NameMarks(profile: model.profile, nameSize: 26, relativeTo: .title, fit: .mincho,
                              showsBadge: true, onBadgeTap: { _ in openBadges() })
                }
                // 公開プロフィールの口（`toPublicProfile`）が username と居住地を返す
                if let line = ProfileLine.handleAndHome(username: model.profile?.username,
                                                        home: model.profile?.homeLocation) {
                    ProfileHandleLine(line: line, showsPin: false)
                }
            }
            mainActions.viewTypeBoundary()
            actionFailureBand
            // ひとことと自己紹介。v2: 本文 15・text-2・行間 1.7
            ForEach(ProfileLine.about(status: model.profile?.statusText,
                                      bio: model.profile?.bio), id: \.self) { text in
                Text(text)
                    .font(JPFont.body)
                    .lineSpacing(6)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // BGM（2026-12-15）: マイページと同じ曲の行（2曲以上は左右に払って切り替え・`ProfileBgmCarousel`）。
            // 前は人のページに出しておらず、編集で選んだ曲がほかの人には聴けなかった。公開プロフィールの口
            // （`toPublicProfile`）は前から曲を返している。編集の見本（`ProfileEditPreview`）と同じ並び
            if let songs = model.profile?.bgmSongs, !songs.isEmpty, !PreviewSession.forcesNoSong {
                ProfileBgmCarousel(songs: songs)
            }
        }
        .padding(.horizontal, ProfileV2.gutter)
        .padding(.top, hasCover ? -ProfileCover.avatarOverlap : 8)
    }

    /// 顔の段（マイページと同じ `ProfileFaceRow`）
    private var faceRow: some View {
        ProfileFaceRow {
            face
        } stats: {
            // 読めなかった間は数を出さない（下の断りの「もう一度」が先）
            if model.profile != nil { counts }
        }
    }

    private var face: some View {
        // **ストーリーがあれば顔に輪を描き、押すとその人のストーリーから**（2026-10-22・`StoryAvatar`）。
        // ストーリーが無いときだけ、その人が選んだプロフィールの色の細い輪（2026-11-29 判断・`ProfileColorRing`。
        // マイページと Web の人のページも同じ形。黒い地で見えにくい色は出さない）
        StoryAvatar(userId: userId, name: model.shownName ?? "", diameter: ProfileCover.avatarSize) {
            FaceImage(profile: model.profile, url: model.profile?.avatarURL(cacheBust: model.cacheBust))
                .background(WebTheme.card)
        } plain: {
            FaceImage(profile: model.profile, url: model.profile?.avatarURL(cacheBust: model.cacheBust))
                .frame(width: ProfileCover.avatarSize, height: ProfileCover.avatarSize)
                .background(WebTheme.card)
                .clipShape(Circle())
                .profileColorRing(ProfileColorRing.shownColor(model.profile?.themeColor, userId: userId), probe: "profile.colorRing")
        }
        .frame(width: ProfileCover.avatarSize, height: ProfileCover.avatarSize)
        // **板どおり黒の縁**（板 31）。カバーの写真の上でも丸が割れない。色の輪はこの縁の内側（顔の縁）
        .coverCutout(true)
    }

    /// 主の操作。フォローする前は幅いっぱいの「フォローする」1つ。フォローしたら同じ場所に「フォロー中」と
    /// 「メッセージ」を半分ずつ（名前が入らない字の大きさでは縦に積む）。自分とブロック中の人には出さない
    @ViewBuilder
    private var mainActions: some View {
        // 読めなかった間は、フォローの状態が分からないので押す札を出さない（下の断りの「もう一度」が先）
        if canAct && model.profile != nil {
            ActionTilesLayout(scale: 1) {
                followButton.viewTypeBoundary()
                if showsMessageButton { messageButton.viewTypeBoundary() }
            }
            .padding(.top, JPSpace.xxs)
        } else if ProfileLine.showsSignedOutFollow(viewerId: auth.userId, resolving: auth.isResolving,
                                                   userId: userId, blocked: hidden.blockedUserIds) {
            // 2026-11-16 判断（使い勝手の見直し A4）: ログインしていなくても「フォローする」を出す
            followButton.viewTypeBoundary()
                .padding(.top, JPSpace.xxs)
        }
    }

    /// 押した操作の失敗。**押したボタンのすぐ下**に出し、その場でやり直せる（2026-12-23 判断、札 #1055。
    /// 前は札の行の下に赤い字だけで、ボタンから離れていた）
    @ViewBuilder
    private var actionFailureBand: some View {
        if let failure = model.actionFailure, canAct {
            JPFailureBand(title: failure.title, reason: failure.reason, isBusy: model.isWorking,
                          identifier: "userProfile.actionFailed") {
                Task { await run(failure.action) }
            }
        }
    }

    /// ブロックしている人の頁の中身。写真が無い人と見分けが付くように、わけと解除のしかたを言う
    private var blockedState: some View {
        EmptyState(icon: "nosign", title: BlockConfirmationText.blockedTitle, message: BlockConfirmationText.blockedMessage,
                   actionTitle: UserProfileEmpty(isSelf: false).offeredAction(reachable: tabMovesReachable),
                   actionIdentifier: "userProfile.blockedFindOthers", actionLook: .outline) {
            TabRouter.shared.openSearch()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("userProfile.blocked")
    }

    /// フォローする、外す、ブロックする。**押したときも「もう一度」も同じ道を通る**。失敗は読み上げでも知らせる
    /// - Parameter whenFollowed: フォローできた直後に行う（写真とストーリーの読み直しの通信を待たせない）
    private func run(_ action: ProfileActionFailure.Action, whenFollowed: () -> Void = {}) async {
        switch action {
        case .follow(let wanted):
            await model.toggleFollow(userId: userId, environment: environment, follow: wanted)
            announceFailure()
            if model.isFollowing { whenFollowed() }
            await refreshAfterFollow()
        case .block:
            await model.block(userId: userId, environment: environment, store: hidden, toasts: toasts)
            announceFailure()
        }
    }

    private func announceFailure() {
        guard let failure = model.actionFailure else { return }
        UIAccessibility.post(notification: .announcement, argument: failure.spoken)
    }

    /// 数の並び（投稿、フォロワー、フォロー中）。顔の右の3列で、形はマイページと同じ `ProfileStatCell`。
    /// ブロックした人では「投稿」を外して左へ詰め、列の幅は3つのときのまま。
    ///
    /// 写真の数は**下の格子に並べている枚数そのもの**（公開一覧からこの人のぶんを
    /// 選り分けたもの）。**読み終えるまで出さず、取れなければ「—」**（`PhotoCount`）。
    /// 押して一覧を開けるのは、ログインしていて1人以上いるときだけ
    /// （`FollowCounts.isTappable`）。一覧の口は認証が要るので、未ログインで
    /// 押せると赤字だけの行き止まりになる。
    /// フォロワー・フォロー中も写真と同じく、読み終えるまで出さず取れなければ「—」
    /// （以前は読み込み中に 0 と出ていた。マイページの `statValue` と同じ決まり）
    private var counts: some View {
        ProfileStatColumns {
            countCells
            if isBlocked { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
        }
    }

    private var countCells: some View {
        ForEach(ProfileLine.counts(followers: model.followerCount, following: model.followingCount,
                                   photos: isBlocked ? nil : photoCount, photosHaveMore: daily.hasMore)) { item in
            switch item.kind {
            case .followers:
                countLink(item, kind: .followers, count: model.followers)
            case .following:
                countLink(item, kind: .following, count: model.following)
            case .photos:
                countText(item)
            }
        }
    }

    /// 共通のフォロー（2026-12-19 板「最高の案」の案8・40p）。顔を3つ重ね、名前を2人まで。押すとこの人のフォロワーの一覧。
    /// 出すのはフォローなどを押せる相手（`canAct`）で、見つかったときだけ（0人の行は出さない）
    @ViewBuilder
    private var mutualRow: some View {
        if canAct, let source = model.mutualSource,
           let summary = MutualFollowers.summary(followers: source.users, total: source.total,
                                                 myFollowing: source.myFollowing, me: auth.userId,
                                                 hidden: hidden.blockedUserIds) {
            NavigationLink {
                FollowListView(userId: userId, kind: .followers)
            } label: {
                HStack(spacing: 10) {
                    HStack(spacing: -8) {
                        ForEach(summary.faces) { user in
                            FaceImage(url: UserProfile.profileAssetURL(userId: user.id, suffix: nil, cacheBust: nil),
                                      name: user.displayName)
                                .frame(width: Self.mutualFace, height: Self.mutualFace)
                                .clipShape(Circle())
                                // 重なりの境目は黒の縁（板 40p: 黒 2px）
                                .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
                        }
                    }
                    .accessibilityHidden(true)
                    mutualText(summary)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
                .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(MutualFollowers.accessibilityLabel(summary))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("profile.mutualFollowers")
            .padding(.horizontal, ProfileV2.gutter)
            .transition(.opacity)
        }
    }

    /// 名前だけ白の太字（板 40p）。文の組み立ては `MutualFollowers.segments`
    private func mutualText(_ summary: MutualFollowers.Summary) -> Text {
        MutualFollowers.segments(summary).reduce(Text("")) { text, part in
            text + (part.isName
                    ? Text(part.text).fontWeight(.semibold).foregroundStyle(Color.white)
                    : Text(part.text))
        }
    }

    /// 共通のフォローの顔の大きさ（板 40p: 26）
    private static let mutualFace: CGFloat = 26

    @ViewBuilder
    private func countLink(_ item: ProfileLine.Count, kind: FollowListView.Kind, count: Int) -> some View {
        if FollowCounts.isTappable(signedIn: auth.userId != nil, count: count) {
            NavigationLink {
                FollowListView(userId: userId, kind: kind)
            } label: {
                countText(item)
            }
            .buttonStyle(.plain)
            // 一覧への口はここだけ（見出しの丸は 2026-10-09 に消した）。画面写真の試験が押す
            .accessibilityIdentifier(kind == .followers ? "profile.count.followers" : "profile.count.following")
        } else {
            countText(item)
        }
    }

    private func countText(_ item: ProfileLine.Count) -> some View {
        // 読み上げの単位はマイページと同じ（2026-12-21・細かい直し 19）
        ProfileStatCell(value: item.value, label: item.label,
                        unit: item.kind == .photos ? ProfileLine.postUnit : ProfileLine.personUnit)
    }

    /// 「メッセージ」を出すか（2026-11-10 owner「普通にDMできる機能がいい」）。**フォローしていると分かっているときだけ**
    /// ——サーバーは、相手をフォローしている人からの新しい会話しか受けない（`dm.ts` の `sendDm`）。
    /// フォローしていない人に出して、押してから断られる体験を作らない（`DMStart.showsMessageButton`）
    private var showsMessageButton: Bool {
        DMStart.showsMessageButton(viewerId: auth.userId, userId: userId, isFollowing: model.isFollowing,
                                   blocked: hidden.blockedUserIds)
    }

    /// 名前の横のバッジから。**自分の頁なら自分の棚**（進み具合つき）、人なら持っているものだけ
    private func openBadges() {
        opened = .opening(.badges(userId == auth.userId ? .mine : .other(userId: userId), model.profile), over: opened)
    }

    /// 「メッセージ」→ この人との会話（同じ積み重ねに積む。ストーリーの返信の一覧から開くのと同じ画面）。
    /// まだ無ければ空の会話から1通目（2026-11-10）
    private func openConversation() {
        guard let id = DMStart.conversationId(me: auth.userId, peer: userId) else { return }
        let peer = DMPeerSeed(id: userId, name: model.shownName, username: model.profile?.username)
        opened = .opening(.conversation(id, startingWith: peer), over: opened)
    }

    /// 「メッセージ」（フォロー中 ▾ の右・同じ線の形・`ProfileMessageButtonLabel`）。押すとこの人との会話
    private var messageButton: some View {
        Button {
            switch DMStart.messageAction(fromConversation: fromConversation) {
            case .openConversation: openConversation()
            case .backToConversation: dismiss()
            }
        } label: {
            ProfileMessageButtonLabel()
        }
        .buttonStyle(.plain)
        .accessibilityHint(DMStart.messageHint(fromConversation: fromConversation))
        .accessibilityIdentifier("profile.message")
    }

    /// ログインできたあと、「フォローする」の続きを済ませる（2026-11-16 判断 A4）。
    /// ログインした人のフォローの状態を読み終えるまで待ち、もうフォロー中・自分のページなら忘れる
    private func runAfterSignIn() async {
        guard case .follow(let target)? = afterSignIn else { return }
        let step = SignInFollowUp.followStep(
            userId: target, me: auth.userId, shownUserId: userId,
            isFollowing: model.followReadFor == auth.userId && auth.userId != nil ? model.isFollowing : nil,
            lookupFailed: model.followReadFor == auth.userId && model.followUnknown)
        switch step {
        case .wait:
            return
        case .drop:
            afterSignIn = nil
        case .run:
            afterSignIn = nil
            await run(.follow(true)) {
                // 押してからログインまで間が空くので、済んだことを一言で知らせる（案の模型 A4）
                toasts.show(ProfileLine.followedNotice(name: model.shownName))
            }
        }
    }

    /// フォローした・外したあと、見え方の変わるものだけ読み直す: 「フォロワーのみ」の写真と、顔の輪のストーリー
    /// （ストーリーは読めなければ前の控えのまま・失敗の控えで圏外のたびには読まない・`StoryRingDirectory`）
    private func refreshAfterFollow() async {
        await model.reloadPhotosIfFollowChanged(userId: userId, environment: environment)
        await loadDaily()
        await StoryRingDirectory.shared.refresh(environment: environment, auth: auth)
    }

    /// 「フォローする」（白 94% に墨）／「フォロー中 ▾」（線）。板 v2 UserProfile の見出しのボタン
    /// （`ProfileFollowButtonLabel`・見た目 40・当たり 44）。形で分ける——色だけで状態を言わない。
    ///
    /// 🔴 `.borderedProminent` は使わない——`RootView` の
    /// `.tint(WebTheme.foreground)` が白なので、白地に白い字＝
    /// **ただの白い帯**になる（run 60 の実機の絵で2か所そうだった）
    private var followButton: some View {
        Button {
            // ログインしていなければ登録の側で開き、ログインできたらフォローまで済ませる（2026-11-16 判断 A4）
            if auth.userId == nil {
                signInOpen = SignInPrompt.direct(signUpReason: SignInPrompt.followSignUp,
                                                 followUp: .follow(userId: userId),
                                                 userId: auth.userId, isResolving: auth.isResolving)
                return
            }
            // 外すときだけ確認を挟む（`unfollowConfirmation`）
            if model.isFollowing {
                showUnfollowConfirm = true
            } else {
                Task { await run(.follow(true)) }
            }
        } label: {
            ProfileFollowButtonLabel(isFollowing: model.isFollowing)
        }
        .buttonStyle(.plain)
        // 送っている間は薄くする（押したことが見て分かる。二度押しは `toggleFollow` の頭で止める）
        .opacity(model.isWorking ? 0.6 : 1)
        .disabled(model.isWorking)
        .unfollowConfirmation(isPresented: $showUnfollowConfirm) {
            // **向きは押した時点で決める。** 確認が出ている間に読み込みが「もう外れていた」を
            // 書いても、「外す」を選んだのに follow を送らない
            Task { await run(.follow(false)) }
        }
    }
}

@MainActor
final class UserProfileViewModel: ObservableObject {

    @Published private(set) var profile: UserProfile?
    @Published private(set) var photos: [Photo] = []
    @Published private(set) var followers = 0
    @Published private(set) var following = 0
    /// フォロー数を読めたか（nil: まだ・false: 取れなかった）。**数の 0 と見分ける**
    /// ——読み込み中・失敗のあいだ「0」と出ていた（マイページの `followStatsRead` と同じ）
    @Published private(set) var followStatsRead: Bool?
    @Published private(set) var isFollowing = false
    /// 自分のフォロー一覧が取れず、**フォロー中かどうか分からない**。ボタンは「フォローする」で
    /// 出すが、押されたら送る前に取り直す（`toggleFollow`）——分からないまま送ると、
    /// フォロー中の人に follow を送り直していた（写真の詳細の `followLookupFailed` と同じ形）
    private(set) var followUnknown = false
    /// フォローの状態を**誰の分として**読み終えたか（ログインしたあとの続きを、読む前に送らない・2026-11-16 A4）
    private(set) var followReadFor: String?
    /// 写真の数を言えるか。**配列の長さを直接出さない**（読み込み中・失敗で 0 になる）
    @Published private(set) var photoCount: ProfileLine.PhotoCount = .pending
    @Published private(set) var isLoading = false
    @Published private(set) var isWorking = false
    @Published var errorMessage: String?
    /// 退会した・見つからない人（`/profile/{id}` が 404）。頁ごと「見られません」に替える（`errorMessage` には入れない）
    @Published private(set) var isMissing = false
    /// フォロー・ブロックの失敗。**読み込みの失敗（`errorMessage`）と分ける**
    /// ——同じ欄だと、押し損ねただけで格子と地図が知らせ1枚に置き換わっていた
    @Published private(set) var actionFailure: ProfileActionFailure?
    /// 共通のフォロー（案8）の材料: この人のフォロワー（新しい順の最大50人）と、自分のフォロー中。
    /// 突き合わせは画面が `MutualFollowers.summary` で行う（ブロックの絞りを画面の今の値で掛ける）
    @Published private(set) var mutualSource: MutualSource?

    struct MutualSource: Equatable {
        let users: [FollowUser]
        let total: Int
        let myFollowing: Set<String>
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

    private(set) var cacheBust = ""
    /// フォロー・ブロックが**受け付けられた**回数。**読み込みの間に増えたら、その読み込みの
    /// フォロワー数と「フォロー中か」は書かない**——読み込み中にフォローを押すと、押す前の
    /// 数と「フォローしていない」が後から届いて戻していた。断られた回は数えない。
    /// 「フォロー中」の数（この人が何人をフォローしているか）は押しても変わらないので止めない
    private var followWrites = 0
    /// ブロックが受け付けられた回数。**ブロックで変わるのは「フォロー中か」だけ**なので、
    /// こちらはフォロワー数を止めない
    private var blockWrites = 0
    /// フォローが変わって、まだ写真を読み直していない（`reloadPhotosIfFollowChanged`）
    private var photosNeedReload = false
    /// 写真を読む回。**後から始まった回があれば、前の回は書かない**（フォローの前に読み始めた一覧で戻さない）
    private var photoReads = 0

    /// 前回の読み込みで見ていた人
    private var lastViewerId: String??
    /// 読み込みの回。**後から始まった回があれば、前の回は何も書かない**——見ている人が
    /// 替わって `.task` が走り直すと、取り消された前の回が「読み込めませんでした」を
    /// 後から書き、成功した新しい回の格子を覆ったままになっていた
    private var loadSeq = 0

    func load(userId: String, environment: AppEnvironment, viewerId: String?) async {
        // 見ている人が替わったら「フォロー中」を先に倒す（読み直しの間も前の人の値を出さない）
        if let last = lastViewerId, last != viewerId {
            isFollowing = false
            followUnknown = false
        }
        lastViewerId = .some(viewerId)
        let writes = followWrites
        let blocks = blockWrites
        loadSeq += 1
        let seq = loadSeq
        let current = { seq == self.loadSeq }
        isLoading = true
        errorMessage = nil
        // 読み直したら前の操作の失敗も消す（再試行のあとに古い文が残る）
        actionFailure = nil
        // **読み直すたびに替えない**（`ProfileImageVersions`）。替わるのは本人が変えたとき・開き直したとき
        cacheBust = ProfileImageVersions.shared.token(for: userId)
        defer { if current() { isLoading = false } }

        // 人が替わった直後は前の人の数を出さない（取れなかった回に残すと嘘になる）
        if profile?.userId != userId {
            followers = 0
            following = 0
            followStatsRead = nil
        }

        // 🔴 **出している最中に取り消された回は失敗として書かない。** 戻ると `.task` が
        // 走り直し、読み終わる前に次の写真・ハイライトを開くと取り消される。それを失敗の帯
        // （`errorMessage`）にすると、格子ごと差し替わって開いたばかりの詳細が閉じた。
        // 取り消しは `APIError.unreachable` に化けて届くことがあるので、型ではなく
        // `Task.isCancelled` で見る。前の回に出していた中身はそのまま残す。
        // **まだ何も出していない回（`profile == nil`）は今までどおり書く**——書かないと
        // 見出しの無い画面に「まだありません」が出る（開いている詳細も無い）
        let keepsShown = { Task.isCancelled && self.profile != nil }
        do {
            let fetched = try await environment.profiles.publicProfile(userId: userId)
            guard current() else { return }
            profile = fetched
            isMissing = false
        } catch let error as APIError {
            guard current(), !keepsShown() else { return }
            // **「取れなかった」と「退会した」を混ぜない**。退会・見つからないは読み直しても同じなので「もう一度」を出さない
            if case .server(let status, _) = error, status == 404 {
                isMissing = true
                return
            }
            errorMessage = error.errorDescription
            return
        } catch is CancellationError {
            // 取り消された（画面を離れた・引き下げの途中で描き直された）。
            // **出している最中なら失敗と言わない**が、まだ何も出していない初回は
            // 上と同じく書く（`keepsShown`）——黙って戻ると、見出しの無い画面に
            // 「まだありません」が出る
            guard current(), !keepsShown() else { return }
            errorMessage = Labels.Common.loadFailed
            return
        } catch {
            guard current(), !keepsShown() else { return }
            errorMessage = Labels.Common.loadFailed
            return
        }

        let stats = try? await environment.social.followStats(userId: userId)
        guard current() else { return }
        if let stats {
            if writes == followWrites { followers = stats.followers }
            following = stats.following
            followStatsRead = true
        } else if followStatsRead != true, !Task.isCancelled {
            // 一度読めた数は、読み直しの失敗で「—」にしない（マイページと同じ）
            followStatsRead = false
        }
        if viewerId != nil {
            // **取れなかった回は書かない**（`FollowListView` と同じ）。圏外で
            // 「フォローする」に戻すと、フォロー中の人に follow を送り直す
            let ids = try? await environment.social.myFollowingIds()
            guard current() else { return }
            if writes == followWrites, blocks == blockWrites {
                if let ids {
                    isFollowing = ids.contains(userId)
                    followUnknown = false
                } else {
                    followUnknown = true
                }
                followReadFor = viewerId
            }
        }
        await readPhotos(userId: userId, environment: environment, blocks: blocks, current: current)
    }

    /// フォローが変わったら、写真だけ読み直す（限定公開の控えは `SocialService.follow` が古くしてある）（2026-12-21。前は「フォロワーのみ」の写真が、
    /// 頁を開き直すまで出ない・外しても残っていた）。**読み終えるまで今の格子のまま**（骨格に戻さない・跳ねさせない）
    func reloadPhotosIfFollowChanged(userId: String, environment: AppEnvironment) async {
        guard photosNeedReload else { return }
        photosNeedReload = false
        let seq = loadSeq
        await readPhotos(userId: userId, environment: environment, blocks: blockWrites) { seq == self.loadSeq }
    }

    private func readPhotos(userId: String, environment: AppEnvironment, blocks: Int, current: () -> Bool) async {
        photoReads += 1
        let read = photoReads
        // **その人の写真は公開 JSON から絞る。** 「ある人の公開写真」を返す
        // 口が api-user に無いため（Web も静的ページを書き出している）
        let all = try? await environment.gallery.fetchPhotos()
        // 後から始まった回があれば書かない。ただし、まだ何も出していなければ先に出す（後の回が書き直す）
        guard current(), read == photoReads || photoCount == .pending else { return }
        // 読んでいる間にブロックした（`block` が格子を空にした）なら、写真を戻さない。
        // **失敗とも言わない**——取れなかった枝（下の else）に落とすと、初回は
        // 「読み込めませんでした」が出ていた（84aaf23 の回帰）
        guard blocks == blockWrites else { return }
        if let all {
            photos = PhotoPinning.pinnedFirst(all.filter { ($0.userId ?? $0.uploadedBy) == userId },
                                      pinned: profile?.pinnedPhotoIds ?? [])
            photoCount = .loaded(photos.count)
        } else {
            // 前の回に取れていた一覧は残す（数もそのまま）。一度も取れていなければ「—」
            switch photoCount {
            case .loaded: break
            case .pending, .failed: photoCount = .failed
            }
        }
    }

    /// 共通のフォローを読む（案8）。**自分のフォロー中が0人なら、相手のフォロワーは読まない**（読んでも出せる人がいない）。
    /// 相手のフォロワーは今の口が返す最大50人だけ（名前を1人ずつ引く口なので、サーバーが切っている）。
    /// 読めなかった回は行を出さない（「0人」とは言わない）
    func loadMutual(userId: String, environment: AppEnvironment, viewerId: String?) async {
        guard let viewerId, viewerId != userId else {
            mutualSource = nil
            return
        }
        // 人が替わったら前の人の行を残さない
        if mutualFor != "\(userId)|\(viewerId)" { mutualSource = nil }
        guard let ids = try? await environment.social.myFollowingIds(), !Task.isCancelled else { return }
        let mine = Set(ids).subtracting([viewerId, userId])
        guard !mine.isEmpty else {
            mutualSource = nil
            return
        }
        guard let list = try? await environment.social.followers(userId: userId), !Task.isCancelled else { return }
        mutualSource = MutualSource(users: list.users, total: list.total, myFollowing: mine)
        mutualFor = "\(userId)|\(viewerId)"
    }

    /// `mutualSource` を誰（相手と自分）の分として読んだか
    private var mutualFor: String?

    /// 画面に出す名前。
    ///
    /// 🔴 **プロフィールの名前だけを見ていた。** `UserProfile.name` は
    /// 名前が無いとき「ユーザー」を返す＝**nil にならない**ので、
    /// この人の写真に添えられている名前（`displayName`）まで降りてこない。
    /// run 58 の実機の絵では、ホームと写真詳細が `luzhj` を出しているのに
    /// **人のページだけ「ユーザー」**だった（写真詳細で直したのと同じ形が
    /// ここにも残っていた＝3か所目）。
    ///
    /// **まだ何も取れていないうちは nil**——「ユーザー」と出してから
    /// 名前に入れ替わると、読み込みの途中が壊れて見える
    var shownName: String? { AuthorName.forProfilePage(profile: profile, photos: photos) }

    /// 🔴 **失敗は押したボタンの下の帯（`actionFailure`）に出す**（`errorMessage` に入れない）。`errorMessage` は
    /// 読み込みの失敗で、写真の格子ごと差し替えて出す——圏外でフォローを押すと
    /// 格子が消えていた（マイページが `actionMessage` で分けたのと同じ形）
    /// - Parameter follow: 押したボタンの向き（フォローしたいか）。nil はいまの姿の逆
    func toggleFollow(userId: String, environment: AppEnvironment, follow: Bool? = nil) async {
        // 🔴 **送っている間の2回目は送らない。** `disabled` は描き直しの後にしか効かず、素早く2回押すと
        // 2本走り、先に終わった方の `defer` が `isWorking` を下ろして、もう1本の最中に押せる姿へ戻っていた
        // （2026-10-16 判断: 写真詳細の `toggleFollow` と同じ形で頭で止める）
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        // **押したボタンの向きを覚えておく**（「フォローする」を押した＝フォローしたい）。
        // 取り直した結果で向きを決め直すと、「フォロー中」を外そうとして何も送られない・
        // 逆向きに follow を送る、が起きた
        let wantsFollow = follow ?? !isFollowing
        // 同じ操作のやり直しの間は帯を残す（消してまた出すと、下の中身が2度動く）
        if actionFailure?.action != .follow(wantsFollow) { actionFailure = nil }
        // 押した時点で見ていた人。🔴 **押した人の答えだけを書く。** 待っている間にログアウトして
        // 別の人で入り直すと、前の人の「フォロー中」と数が次の人の画面に残っていた
        // （`FollowListView.setFollowing` の `auth.userId == viewer` と同じ守り）
        let viewer = lastViewerId
        // **分からないままフォローを送らない。** 取り直して、既にフォロー中なら送らずに姿だけ直す。
        // 外す方は取り直さない（外すのは何度送っても同じ）
        if followUnknown && wantsFollow {
            let ids: [String]
            do {
                ids = try await environment.social.myFollowingIds()
            } catch is CancellationError {
                return
            } catch {
                // 前の人の失敗を次の人の画面に出さない
                guard lastViewerId == viewer else { return }
                actionFailure = ProfileActionFailure(.follow(true), reason: L("フォローの状態を確かめられませんでした",
                                                                              "Couldn't check follow status"))
                return
            }
            // 待っている間に見ている人が替わったら、前の人の一覧を書かない
            guard lastViewerId == viewer else { return }
            followUnknown = false
            // 取り直した値を、先に始まっていた読み込みの古い答えで戻させない
            followWrites += 1
            if ids.contains(userId) {
                isFollowing = true
                actionFailure = nil
                return
            }
        }
        do {
            let result = wantsFollow
                ? try await environment.social.follow(userId: userId)
                : try await environment.social.unfollow(userId: userId)
            // 前の人の「フォロー中か」を次の人の画面に書かない（書くと followWrites が進み、
            // 次の人の読み込みも直さなくなる）
            guard lastViewerId == viewer else { return }
            actionFailure = nil
            followWrites += 1
            photosNeedReload = true
            isFollowing = result.following
            // サーバーの答えは確かな値——外したあとにフォローし直すとき、また取り直しに行かない
            followUnknown = false
            followers = result.followers
            followStatsRead = true
        } catch {
            // 前の人が押した失敗を、次の人の画面に出さない
            guard lastViewerId == viewer else { return }
            actionFailure = ProfileActionFailure(.follow(wantsFollow), error: error)
        }
    }

    /// ブロック後のフォロー数は次に読み込むまで古いまま（2026-09-30 判断: 同時の読み込み・
    /// 人の切り替え・失敗との組み合わせで回帰が続いたため）
    func block(userId: String, environment: AppEnvironment, store: ModerationStore,
               toasts: ToastCenter) async {
        actionFailure = nil
        // 控えるのは押した人の控えだけ（待っている間に人が替わったら書かない）
        let owner = store.owner
        // 押した時点で見ていた人。🔴 **前の人のブロックで次の人の格子を空にしない**
        // （2026-10-17）。答えが返ってから `photos = []` と `blockWrites` を進めていたので、
        // ログアウトして入り直したあとに、次の人の読み込みが写真を書き戻せなくなっていた
        let viewer = lastViewerId
        do {
            try await environment.moderation.block(userId: userId)
            // 人が替わっていたら、格子も `blockWrites` も触らない。
            // 進めたまま格子を空にすると、次の人の読み込みが写真を書き戻せない
            guard lastViewerId == viewer else { return }
            blockWrites += 1
            store.block(userId, for: owner)
            isFollowing = false
            followUnknown = false
            photos = []
            // 数も「読み込み中」に戻す。ブロックを解いたとき、読み直すまで「0 写真」と出ていた
            photoCount = .pending
            // **成功を赤字で出さない。** それまで `errorMessage` に入れて
            // いたので、うまくいった操作が「失敗」の見た目で出ていた
            toasts.show(BlockConfirmationText.done)
            await environment.gallery.setHidden(store.snapshot)
        } catch {
            guard lastViewerId == viewer else { return }
            actionFailure = ProfileActionFailure(.block, error: error)
        }
    }
}

/// 人のページの写真が0枚のときの字（2026-11-12 第2章・確かめ役の指摘）。
///
/// 見出しは今までの「公開された写真はまだありません」の意味を保つ（見ている人に見えるのは公開の写真だけ。
/// 非公開の写真がある人にも「まだ写真がありません」と言い切らない）。**自分のページなら自分向けの文と一手**
/// （「この人が」と言わず、写真を投稿へ）
struct UserProfileEmpty: Equatable {
    let isSelf: Bool

    /// 退会した・見つからない人の頁（2026-11-30 判断）
    static var missingTitle: String { L("このアカウントは見られません", "This account isn't available") }
    static var missingMessage: String {
        L("退会したか、見られない状態になっています。", "It was deleted or can't be viewed right now.")
    }

    static var title: String { L("公開された写真はまだありません", "No public photos yet") }

    var message: String {
        isSelf
            ? L("写真を公開にすると、ほかの人にはここに並んで見えます",
                "Photos you make public appear here for others")
            : L("この人が写真を公開すると、ここに並びます", "Photos this person makes public will appear here")
    }

    var actionTitle: String {
        isSelf ? L("写真を投稿する", "Post a photo") : L("ほかの人の写真を探す", "Find other people's photos")
    }

    /// 出すボタンの名前。どちらのボタンも下の札へ移るので、移っても見えない所（`tabMovesReachable` が偽。ストーリーや
    /// いいねした人のシートの中）では nil＝ボタンを出さない（2026-12-28。押しても何も変わらず、裏で札だけ替わっていた）
    func offeredAction(reachable: Bool) -> String? { reachable ? actionTitle : nil }

    var actionIdentifier: String { isSelf ? "userProfile.emptyPost" : "userProfile.emptyFindOthers" }
}

extension UserProfileView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = UserProfileView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("pageContent", D.type { (v: V) in v.pageContent }),
            ("profilePage", D.type { (v: V) in v.profilePage }),
            ("missingState", D.type { (v: V) in v.missingState }),
            ("scroll", D.type { (v: V, a: CGFloat, b: CGFloat) in v.scroll(topInset: a, viewport: b) }),
            ("theirTrunk", D.type { (v: V) in v.theirTrunk }),
            ("travelRecord", D.type { (v: V) in v.travelRecord }),
            ("photoGrid", D.type { (v: V, a: [Photo]) in v.photoGrid(a) }),
            ("tabContent", D.type { (v: V, a: ProfileTab) in v.tabContent(a) }),
            ("header", D.type { (v: V) in v.header }),
            ("faceRow", D.type { (v: V) in v.faceRow }),
            ("mainActions", D.type { (v: V) in v.mainActions }),
            ("actionFailureBand", D.type { (v: V) in v.actionFailureBand }),
            ("blockedState", D.type { (v: V) in v.blockedState }),
            ("counts", D.type { (v: V) in v.counts }),
            ("countCells", D.type { (v: V) in v.countCells }),
            ("mutualRow", D.type { (v: V) in v.mutualRow }),
            ("countLink", D.type { (v: V, a: ProfileLine.Count, b: FollowListView.Kind, c: Int) in v.countLink(a, kind: b, count: c) }),
            ("countText", D.type { (v: V, a: ProfileLine.Count) in v.countText(a) }),
            ("messageButton", D.type { (v: V) in v.messageButton }),
            ("followButton", D.type { (v: V) in v.followButton }),
        ]
    }
}
