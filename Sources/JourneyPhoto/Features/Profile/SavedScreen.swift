import SwiftUI

/// 「保存」の画面の札
enum SavedTab: String, CaseIterable, PagedTab {
    case photos, places

    var tabTitle: String {
        switch self {
        case .photos: return L("写真", "Photos")
        case .places: return L("行きたい場所", "Want to go")
        }
    }

    var tabIdentifier: String { "saved.tab.\(rawValue)" }
}

/// マイページから「保存」の画面を積む箱の中身
struct SavedPage: BoxedPage {
    let tab: SavedTab
    let model: MyPageViewModel

    static func == (a: SavedPage, b: SavedPage) -> Bool { a.tab == b.tab && a.model === b.model }

    func page(_ input: NoPageInput) -> some View { SavedScreen(model: model, tab: tab) }
}

/// 保存した写真と行きたい場所（2026-12-31 owner）。前はマイページの札2つ。いまはマイページの右上のしおりから開く。
/// どちらも本人の控え（`SavedPhotosStore`・`WishlistStore`）なので、自分にだけ見える。
///
/// 自分の写真はマイページのもの（`MyPageViewModel`）を使い、公開一覧と観光スポットの索引はここで読む
struct SavedScreen: View {

    @ObservedObject var model: MyPageViewModel
    @State var tab: SavedTab

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var savedPhotos: SavedPhotosStore
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore
    @ToastSender private var toasts
    private var tabRouter: TabRouter { TabRouter.shared }

    /// 公開一覧。無いと**他人の写真の保存が一度も出ない**
    @State private var feed: [Photo] = []
    /// 公開一覧を読み終えたか（「まだ」と「0件」を混ぜない）
    @State private var feedLoaded = false
    @State private var feedFailed = false
    /// 一覧に無い保存（ほかの人の日常）。1枚ずつ引く（`LoosePhotos`）
    @State private var loose: [Photo] = []
    @State private var looseLoaded = false
    /// 出す保存の ID と行きたい場所の鍵の写し。**描くたびに控えを読まない**——積んだ先で外した瞬間に
    /// 元の行が消え、見ている画面が閉じる。取り直すのは画面に出ている間だけ（`landOnScreen`）
    @State private var savedIds: Set<String> = []
    @State private var wishIds: Set<String> = []
    /// 「見せない」の写し（同じ理由で、前面が確定したときだけ取る）
    @State private var dropped = ModerationSnapshot()
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    @State private var isOnScreen = false
    /// 観光スポットの名前を引く索引と、その読み具合（札 #1108）
    @State private var spotIndex = WishSpotIndex()
    /// 引き下げ、「もう一度試す」の回数（索引を読み直す合図）
    @State private var spotAttempt = 0
    private var officialSpots: [OfficialSpot] { spotIndex.spots }
    /// 読み直しの最中（重ねて走らせない）
    @State private var isReloading = false
    /// 行きたい場所の「旅行プランに入れる」
    @State private var wishlistTrip = WishlistTripStep.idle
    @State private var openedPhoto: PageBox<ZoomedPhotoPage>?
    /// 計算の控え（描き直しのたびに計算しない）
    @State private var memo = MyPageTabMemo()
    @State private var viewport: CGFloat = 0

    var body: some View {
        loads
            .viewTypeBoundary()
            .onAppear {
                switch front.appear() {
                case .first:
                    landOnScreen()
                case .returning:
                    // 戻るスワイプの途中で絞ると、押した元が消えて詳細が閉じる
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
            .onChange(of: hidden.revision) { _, _ in
                if isOnScreen { dropped = hidden.snapshot }
            }
            .onChange(of: wishlist.spotIds) { _, next in
                if isOnScreen { wishIds = next }
            }
            // 後から届いた同期（`AccountListSync`）は、増えたときだけ拾う
            .onChange(of: savedPhotos.ids) { _, next in
                if isOnScreen, next.isSuperset(of: savedIds) { savedIds = next }
            }
    }

    /// 読み込みの段
    private var loads: some View {
        page
            .viewTypeBoundary()
            .task { await loadFeed() }
            // マイページを開いてすぐここへ来ると、マイページの読み込みは途中で取り消される。読めていなければここで読む
            .onChange(of: model.isLoading, initial: true) { _, loading in
                guard !loading, !model.hasLoadedPhotos, model.errorMessage == nil else { return }
                Task { await model.load(for: auth.userId) }
            }
            .modifier(OwnPhotosRefetch(model: model))
            .task(id: SpotReadKey(keys: wishIds, attempt: spotAttempt)) {
                let service = environment.spots
                await WishSpotIndex.load(keys: wishIds, from: spotIndex,
                                         read: { try await service.readIndex(waitsForLatest: $0) },
                                         apply: { spotIndex.apply($0) })
            }
            // スポットの詳細（行の写真・地図の札）。分けた置き場の索引だけの行のときだけ読む（`SpotDetailNeeds`）。
            // 索引が替わったら読み直す（前の索引に重ねた行で、新しい索引を上書きしない）
            .task(id: SpotDetailKey(needs: SpotDetailNeeds.key(SpotDetailNeeds.wished(wishIds, spots: officialSpots)), phase: spotIndex.phase)) {
                let needs = SpotDetailNeeds.wished(wishIds, spots: officialSpots)
                guard !needs.isEmpty else { return }
                let merged = await environment.spots.withDetails(officialSpots, for: needs)
                guard !Task.isCancelled else { return }
                spotIndex.spots = merged
            }
    }

    private struct SpotReadKey: Equatable {
        let keys: Set<String>
        let attempt: Int
    }

    private struct SpotDetailKey: Equatable {
        let needs: String
        let phase: WishSpotIndex.Phase
    }

    private var page: some View {
        ScrollView {
            ProfileTabSection(tabs: SavedTab.allCases, selection: $tab, viewport: viewport, spacing: JPSpace.s) { which in
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    failureBand(which).viewTypeBoundary()
                    switch which {
                    case .photos: photosArea.viewTypeBoundary()
                    case .places: placesArea.viewTypeBoundary()
                    }
                }
            }
        }
        .refreshable { await reloadAll() }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { viewport = $0 }
        .webScreen()
        .navigationTitle(L("保存", "Saved"))
        .navigationBarTitleDisplayMode(.inline)
        .wishlistTripAdd(step: $wishlistTrip)
        .boxedDestination(item: $openedPhoto, input: NoPageInput())
    }

    /// 前面が確定した: 積んだ先で外した分、ブロックや通報をした分を落とす
    private func landOnScreen() {
        isOnScreen = true
        savedIds = savedPhotos.ids
        wishIds = wishlist.spotIds
        dropped = hidden.snapshot
    }

    /// 公開一覧を読む。取れなくても、自分の写真の分は出せる
    private func loadFeed(force: Bool = false) async {
        let fetched = try? await environment.gallery.fetchPhotos(force: force)
        guard !Task.isCancelled else { return }
        feedFailed = fetched == nil
        feed = fetched ?? feed
        feedLoaded = true
        if isOnScreen { savedIds = savedPhotos.ids }
        if fetched != nil {
            let photos = environment.photos
            let found = await LoosePhotos.shared.photos(savedPhotos.ids, missingFrom: [feed, model.allPhotos], owner: auth.userId,
                                                        force: force) { try await photos.photo(id: $0) }
            guard !Task.isCancelled else { return }
            loose = found
        }
        looseLoaded = true
    }

    /// 引き下げと「もう一度」。保存の ID は端末の控えを写すだけで、サーバーには聞き直さない——一覧の読み取りは
    /// 強い整合でなく、外した直後に入れ替えると外した保存が戻る（合わせるのは `AccountListSync` だけ）
    private func reloadAll() async {
        guard !isReloading else { return }
        isReloading = true
        defer { isReloading = false }
        spotAttempt += 1
        await model.load(for: auth.userId)
        await loadFeed(force: true)
    }

    /// 自分の写真を読めなかった知らせ。下に「もう一度」のある失敗が出ていれば重ねない
    @ViewBuilder
    private func failureBand(_ which: SavedTab) -> some View {
        if let error = model.reloadError ?? model.errorMessage,
           !ProfileSections.failureCardShown(tab: which, saved: savedEmptyState, wishlist: wishlistState) {
            let text = ErrorBanner.resolvedText(title: nil, message: error, fallbackMessage: Labels.Common.checkConnection)
            JPStateBand(kind: .partial, title: text.title, message: text.message, isBusy: isReloading || model.isLoading,
                        actionIdentifier: "saved.reloadRetry", stacksWhenNarrow: true) {
                Task { await reloadAll() }
            }
            .padding(.horizontal, ProfileV2.gutter)
        }
    }

    // MARK: - 写真

    @ViewBuilder
    private var photosArea: some View {
        if UserDefaults.standard.integer(forKey: "JPProbePager") != 3 { likedPhotosRow.viewTypeBoundary() }
        savedGrid.viewTypeBoundary()
    }

    /// 一番上の「いいねした写真」の行。メニューの行と同じ行き先、同じ呼び名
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
    private var savedGrid: some View {
        // ブロック・通報した人の写真を落とす（`FavoritesView` と同じ）
        // **先に公開一覧を絞ってから引き当てる**。引き当ててから
        // 絞ると、公開一覧の古い写しが先に当たって落ち、自分の非公開の写し（新しい方）が
        // 使われずに、非公開にした自分の写真が保存から消えた
        // 計算は控えから（入力が変わったときだけ計算し直す・`MyPageTabMemo`）
        let publicPool = memo.visibleFeed(feed, hidden: dropped)
        let saved = memo.savedPhotos(ids: savedIds, publicPool: publicPool, mine: savedPool)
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
                    Task { await reloadAll() }
                }
            }
        } else {
            // 保存は他人の写真と自分の写真が混ざる。公開一覧から引き当てた写真だけ
            // 個別ページが在る（`LikedPhotos.fromPublicFeed`）
            let isPublic = LikedPhotos.fromPublicFeed(publicPool)
            // 板 v2 MyPage（保存）: 投稿と同じ 3 列・縦長 4:5 の格子と、何の一覧かの一行
            LazyVGrid(columns: ProfileV2.gridItems, spacing: ProfileV2.gridSpacing) {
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
            Text(OnlyMe.text)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, ProfileV2.gutter)
                .padding(.vertical, JPSpace.xxs)
        }
    }

    /// 公開一覧のほかに保存を引き当てる写真: 自分の旅と日常、1枚ずつ引いたほかの人の日常
    private var savedPool: [Photo] { loose.isEmpty ? model.allPhotos : model.allPhotos + dropped.visible(loose) }

    /// 写真が1枚も並ばない理由（並ぶなら nil）
    private var savedEmptyState: LikedPhotos.EmptyState? {
        let publicPool = memo.visibleFeed(feed, hidden: dropped)
        guard memo.savedPhotos(ids: savedIds, publicPool: publicPool, mine: savedPool).isEmpty else { return nil }
        return LikedPhotos.emptyState(idCount: savedIds.count, loaded: looseLoaded && !model.isLoading, failed: feedFailed)
    }

    // MARK: - 行きたい場所

    /// 自分の写真の初回が取れていない回も「取れていない」（非公開の写真・一覧に
    /// まだ載っていない投稿の撮影地は、公開一覧からは引けない）
    private var wishlistSourceFailed: Bool { feedFailed || model.errorMessage != nil }

    /// 行きたい場所に何を出すか。**「まだ無い」と「取れていない」を分ける**（`ProfileSections`）。
    /// 数えるのは撮影地の行とスポットの行の両方。「取れていない」は
    /// **公開一覧の読み込みの失敗**で決める（件数の食い違いでは決めない）
    private var wishlistState: ProfileSections.WishlistState {
        let pool = memo.wishlistPool(own: model.photos, feed: feed, hidden: dropped)
        let official = memo.officialWishRows(keys: wishIds, index: spotIndex)
        let shown = memo.wantedPlaces(keys: wishIds, pool: pool).count + official.rows.count
        // 読み直しのたびに輪へ戻さない（一度読めたら「読めた」）
        return ProfileSections.wishlist(wantedCount: shown, savedIdCount: wishIds.count,
                                        loaded: feedLoaded && model.hasLoadedPhotos, sourceFailed: wishlistSourceFailed,
                                        spots: official.phase)
    }

    /// 行きたい場所（モック2）。**サーバーの一覧の控え**（`WishlistStore`・`/user/spots`）。
    /// Web の「行きたい場所」と同じ一覧なので、「この端末に覚えています」の注記は外した
    @ViewBuilder
    private var placesArea: some View {
        // **撮影地から導いた地点**のうち、「行きたい」に入れたもの。
        // 🔴 **公開一覧（`feed`）と自分の写真を合わせて導く**（`ProfileSections.wishlistPool`）。
        // 「行きたい」は地図などで**他人の写真**から押すのがふつうで、自分の写真だけでは出ない
        // **ブロック・通報した人の写真を外してから導く**（お気に入りと同じ `dropped`）。
        // `feed` が絞られるのは取った時点だけで、その後のブロックも、同期の前に
        // 返った一覧も素通りして、行のサムネに出ていた
        // **自分の写真は落とさない**（`wishlistPool(own:feed:hidden:)`・main 側の決まり）
        // 計算は控えから（入力が変わったときだけ計算し直す・`MyPageTabMemo`）
        let unfiltered = memo.unfilteredWishlistPool(own: model.photos, feed: feed)
        let pool = memo.wishlistPool(own: model.photos, feed: feed, hidden: dropped)
        let wanted = memo.wantedPlaces(keys: wishIds, pool: pool)
        // 「一部を読み込めませんでした」を数える側は**絞る前**で引く——ブロックした人の
        // 写真にしか無い撮影地は、読み込めていないのではなく見せないだけ
        // （公開一覧の失敗のときしか使わないので、そのときだけ導き直す）
        let reachable = feedFailed
            ? memo.unfilteredWantedPlaces(keys: wishIds, pool: unfiltered).count
            : wanted.count
        let sourceFailed = wishlistSourceFailed
        // 台帳の撮影スポット（`SPOT-<slug>`）。索引と突き合わせて名前を引く。
        // 名前がまだ分からない場所は行にせず、読んでいるか読めなかったかを言う（`WishSpotIndex`）
        let official = memo.officialWishRows(keys: wishIds, index: spotIndex)
        let officialRows = official.rows
        let spotBand = WishSpotIndexBand(phase: official.phase, hasSpots: !officialSpots.isEmpty) { spotAttempt += 1 }
        // 行きたい場所に行けた（札 #710 の案1）: 自分の写真と鍵を毎回突き合わせて導く（保存しない）
        let visits = memo.wishVisits(keys: wishIds, mine: model.photos, spots: officialSpots)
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
                // 先頭に「旅行プランに入れる」（2026-12-11 札 #875・12-02 の決定、言葉は 2026-12-30）。まだ終わっていないプランが無い人は、
                // 行きたい場所を全部選んだ状態で日付の画面（押す回数 1）。写真のある画面の主ボタン＝白
                if UserDefaults.standard.integer(forKey: "JPProbePager") == 5 {
                    Button("probe") { wishlistTrip = .asked([]) }
                        .frame(maxWidth: .infinity, minHeight: 50).background(Color.gray)
                        .accessibilityIdentifier("probe.plain")
                }
                Button {
                    wishlistTrip = .asked([])
                } label: {
                    HStack(spacing: JPSpace.xs) {
                        if wishlistTrip == .working { ProgressView().tint(WebTheme.accentText) }
                        Text(SavedSpotsTrip.addLabel())
                    }
                    .jpPillButton(.main(onPhoto: true))
                }
                .buttonStyle(.plain)
                .disabled(wishlistTrip == .working)
                .padding(.horizontal, ProfileV2.gutter)
                .accessibilityIdentifier("mypage.wishlistTrip")
                .viewTypeBoundary()
                // 「地図で見る」（保存を地図で見る・2026-10-03）。並べるのは下の一覧と同じ行
                wishlistMapLink(SavedSpotsMap.split(places: wanted, officialRows: officialRows),
                                pool: pool,
                                photosKnown: !sourceFailed && feedLoaded && model.hasLoadedPhotos,
                                // 伏せた場所があるうちは、行けた数を決められない
                                progress: official.withheld > 0 ? nil
                                    : WishVisit.progress(visited: visits.count, total: wanted.count + officialRows.count),
                                withheld: official.withheld, spotBand: spotBand)
                    .viewTypeBoundary()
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
                // まだ行っていない所を上に、行った所を下に（撮影地とスポットをまたいで・2026-12-21）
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

    /// 行から外す。ログイン中はサーバーからも外し、失敗したら戻して知らせる（`WishlistSync`）
    private func unwish(_ key: String) {
        Task {
            let store = wishlist, service = environment.savedSpots
            let outcome = await WishlistSync.set(key, wanted: false, store: store, service: service)
            guard let notice = WishlistSync.notice(for: outcome) else { return }
            toasts.show(notice.text, kind: notice.kind, undo: notice.kind == .success ? .init(title: L("元に戻す", "Undo")) {
                WishlistSync.addProblemNotice(for: await WishlistSync.set(key, wanted: true, store: store, service: service)) == nil
            } : nil)
        }
    }

    /// 行の右の旗（外す）
    private func unwishButton(_ key: String, name: String) -> some View {
        Button { unwish(key) } label: {
            Image(systemName: "flag.fill")
                .font(.subheadline)
                .foregroundStyle(WebTheme.accent)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("\(name)を行きたい場所から外す", "Remove \(name)"))
    }

    /// 行きたい場所の行の長押し（2026-12-21）。外すは行の旗と同じ動き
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
            unwish(key)
        } label: {
            Label(L("行きたい場所から外す", "Remove from list"), systemImage: "flag.slash")
        }
    }

    /// 「5か所　行けた 1」と、右の「地図で見る」
    private func wishlistMapLink(_ split: SavedSpotsMap.Split, pool: [Photo], photosKnown: Bool,
                                 progress: String? = nil, withheld: Int = 0, spotBand: WishSpotIndexBand? = nil) -> some View {
        HStack(spacing: JPSpace.s) {
            let count = split.count + withheld
            Text(L("\(count)か所", Plural.count(count, "place")))
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.foreground)
                .accessibilityAddTraits(.isHeader)
            // 数は合図ではないので白の濃淡
            if let progress {
                Text(progress)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityIdentifier("mypage.wishVisitedCount")
            }
            Spacer(minLength: 0)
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

            unwishButton(row.key, name: row.name)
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

            unwishButton(spot.slug, name: LocationMatch.display(spot.label))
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

    /// 「行きたい」の撮影地を導く写真。自分の写真を先に、公開一覧を後に並べ、同じ写真は1枚に数える。
    /// **公開一覧はブロックした人・非表示にした写真を落とす**（落とさないと、その写真が表紙になる）。自分の写真は落とさない
    nonisolated static func wishlistPool(own: [Photo], feed: [Photo], hidden: ModerationSnapshot) -> [Photo] {
        ProfileSections.wishlistPool(feed: hidden.visible(feed), mine: own)
    }

    /// 型の境目で切った段と部品の、具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = SavedScreen
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("loads", D.type { (v: V) in v.loads }),
            ("page", D.type { (v: V) in v.page }),
            ("failureBand", D.type { (v: V, t: SavedTab) in v.failureBand(t) }),
            ("photosArea", D.type { (v: V) in v.photosArea }),
            ("likedPhotosRow", D.type { (v: V) in v.likedPhotosRow }),
            ("savedGrid", D.type { (v: V) in v.savedGrid }),
            ("placesArea", D.type { (v: V) in v.placesArea }),
            ("wishlistMapLink", D.type { (v: V, s: SavedSpotsMap.Split) in v.wishlistMapLink(s, pool: [], photosKnown: true) }),
            ("wantedPlaceLink", D.type { (v: V, p: DerivedSpot.Place) in v.wantedPlaceLink(p, pool: [], visit: nil) }),
            ("wishlistRow", D.type { (v: V, p: DerivedSpot.Place) in v.wishlistRow(p) }),
            ("officialRowLink", D.type { (v: V, r: OfficialWishlist.Row) in v.officialRowLink(r, pool: [], visit: nil, photosKnown: true) }),
            ("officialWishlistRow", D.type { (v: V, r: OfficialWishlist.Row) in v.officialWishlistRow(r) }),
        ]
    }
}

/// 自分だけの物に添える一言（「保存」と「本棚」で同じ）
enum OnlyMe {
    static var text: String { L("自分だけに見えます", "Only you can see this") }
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
