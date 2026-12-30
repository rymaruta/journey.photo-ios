import SwiftUI
import MapKit

/// 撮影地の地図（モック3）。
///
///     地図（画面いっぱい）の上に: 検索の欄と種類の丸 → 右の操作の列 → 下の「リストで見る」
///
/// **2026-12-11 判断（札 #875 の案4・owner 決定）**: 上に3段積んでいた検索の欄、種類のチップ、地図 / スポット / リストの札を
/// 地図の上に浮かせ、地図を約 530pt から約 770pt に広げた。一覧は「リストで見る」のシート（観光スポット / 県ごと）にまとめた。
/// 種類は右上の丸から選ぶか、欄に種類の名前（「建築」など）を打つ（`PhotoMapViewModel.typedCategory`）。
///
/// **座標は約1km に丸めてある**ので、点が重なる。ピンを重ねて置くと
/// 数が分からなくなるため、同じ座標の写真はまとめて1つの印にする。
///
/// **モックにあって出さないもの**: 「500m以内・8件」「半径5km」のような
/// 距離の数（測っていない）、スポットの評価・口コミ（集計していない）。
/// 出す数は全部 `shown` から数えたもの。
struct PhotoMapView: View {

    // 起動直後の停止の切り分け（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429）: 作られた時刻
    private let perfInit: Void = PerfRecorder.shared.event("PhotoMapView.init")

    /// 見出しはどの画面でも同じ（`AppHeaderItems`）
    var unread: Int = 0
    var onOpenNotifications: () -> Void = {}
    /// 見出しの吹き出しの点（受信箱に未読の会話がある・2026-11-10 札 #505）
    var messagesUnread = false
    /// 投稿の入口（`RootView` の2択）。地点に写真が無いときの「写真を投稿する」から開く
    var onPost: () -> Void = {}

    @EnvironmentObject private var environment: AppEnvironment
    /// 下の「マップ」をもう一度押した合図（`MapTabReselect`）
    private var tabRouter: TabRouter { TabRouter.shared }
    /// ブロック／通報したぶんをピンから落とすため（`needsDrop`）
    @EnvironmentObject private var hidden: ModerationStore
    /// 電波があるか（無いときは地図の上にガラスの帯・2026-11-12 第2章）
    @EnvironmentObject private var connectivity: Connectivity
    /// 「行きたい」の鍵（地図の下の「行きたい場所 · 旅行プランを作る」・2026-11-12）
    @EnvironmentObject private var wishlist: WishlistStore
    /// 札の「行きたい」を押した知らせ（`WishlistSync.tell`）
    @ToastSender private var toasts
    @Environment(\.tabMovesReachable) private var tabMovesReachable
    /// ブロック／通報があったが、まだピンから落としていない。
    /// **見ている最中には絞らない**（`FavoritesView` の `photos` の注記）——
    /// 押した元の `NavigationLink` が消えると、開いている詳細がその場で閉じ、
    /// 通報の「受け付けました」も見えない。戻ってきたとき（`onAppear`）に絞る
    @State private var needsDrop = false
    /// ピンを読んだときの人（`ModerationStore.userRevision`）。**人が替わったら
    /// 絞るだけでなく読み直す**——前の人あての「フォロワーのみ」は、
    /// 次の人のブロック・通報では落ちない
    @State private var loadedUserRevision = 0
    /// `onChange(of: hidden.revision)` が最後に見た人の数。**数の進みが人の入れ替わりか
    /// ブロックかを見分けるため**（`loadedUserRevision` は読み込みが落ちると遅れるので、
    /// それで見るとブロック1回を入れ替わりと取り違える）
    @State private var seenUserRevision = 0
    /// いまこの画面が出ているか。**上に画面を積んでいる間は札を下げない**
    /// （`PhotoMapViewModel.showsCard(official:onScreen:)`）。
    /// **出ていない間は人が替わっても読み直さない**——札の `NavigationLink` の先を
    /// 開いている間に札を下げると、その場で閉じる。戻ってきたとき `.task` が読み直す
    @State private var isOnScreen = false
    /// 戻るスワイプ途中の `onAppear` でピンを落とさない印（`FrontConfirm`）
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    @StateObject private var model = PhotoMapViewModel()
    /// 行きたい場所の札に出す旅行プランの件数（板 18b）。**地図の本体では見張らない**（`@State` に置くだけ）
    /// ——件数が届くたびに地図ぜんぶを描き直さない。見張るのは札（`MapWishlistBar`）だけ
    @State private var tripPlans = TripPlansModel()
    /// 旅行プランが1つ以上あるか（行きたい場所が無くても札を出す・`MapTripPlanCountLoader` が有無の替わり目だけ知らせる）
    @State private var hasTripPlans = false
    /// 行きたい場所と旅行プランのシート（板 18c）。札のどちらの口から開いたか
    @State private var wishSheet: MapWishlistSheetText.Tab?
    @StateObject private var location = CurrentLocation()
    /// 取れた現在地。**この画面が開いている間だけ**持つ
    /// （保存も送信もしない——`CurrentLocation` の約束をここでも守る）
    private var here: Photo.Coords? { hereFix?.coords }
    /// 取った時刻も持つ。古くなったら、戻ってきたときに取り直す（`refreshHere`）
    @State private var hereFix: SavedSpotsNearest.Fix?
    /// 現在地で並べているシートを見ている間に、静かな取り直しで届いた位置。閉じてから入れる
    @State private var heldHere: SavedSpotsNearest.Fix?
    /// 静かに取り直している回か。**取れても地図を動かさない**
    @State private var refreshingHere = false
    @State private var showNearby = false
    /// 「近くに写真はありません」の帯を下げたか。「全体を見る」を押したか、
    /// 指で地図を動かしたら下げる（現在地を取り直したら、また出す）
    @State private var noneNearbyBanner = NearbyPhotos.NoneNearbyBanner()
    /// 押したピン。**下の札に出す**（シートで画面を覆うと地図が見えない）
    @State private var selected: MapPin?
    /// 押した撮影スポットのピン（台帳）。札は同時に1枚——写真のピン・
    /// Apple の地点と取り合わせず、どれかを押したら他は下げる
    @State private var selectedOfficial: OfficialPins.Pin?
    /// 欄に打っているか（「もしかして」を押したらキーボードを下げる）
    @FocusState private var searchFocused: Bool
    /// 地図の札の「最初の1枚を投稿する」で開く投稿（札 #710 の案7）
    @State private var firstPost: TripStopPostTarget?
    /// 観光スポットと地点の札の「経路」から開く画面
    @State private var route: SpotRouteRequest?
    /// 札から開いた頁（写真の詳細、観光スポットの頁）の箱。押したときだけ立ち、札は頁を持たない（`PageBox`）
    @State private var opened: PageBox<AppPage>?
    /// 一覧を開くとき（札の「12枚の写真を見る」）
    @State private var listing: MapPin?
    /// 「リストで見る」の「県ごと」の県の開閉（`MapListSheet`）。シートを閉じて開き直しても残すので、地図の側が持つ
    @State private var regionOpen: [String: Bool] = [:]
    /// 起点の県として一度でも開いた県（`MapListSheet.autoOpenedRegions`）
    @State private var autoOpenedRegions: Set<String> = []
    /// 「観光スポット」「県ごと」で詳細（丸写真）を読む深さ（`MapListSheet`・`SpotDetailNeeds.ListDepth`）。
    /// 測ったときの絞り込みと一緒に持ち、描く回の中で今の絞り込みと突き合わせる（変わっていれば頭から）
    @State private var spotListDepth = SpotDetailNeeds.ListDepth()
    @State private var regionListDepth = SpotDetailNeeds.ListDepth()
    /// 押した地点（Apple の地図が描く POI）。**iOS 18 以降だけ**入る
    /// （`PlaceSelectableMap`）。ピンの札とは同時に出さない
    @State private var chosenPlace: ChosenPlace?
    /// Apple の詳細カードに出す地点（札の「場所の詳細」）
    @State private var placeDetail: MKMapItem?
    /// 地図の見ている場所。**現在地が取れたらそこ、取れなければ写真に合わせる**
    /// （以前は写真に合わせるだけ・指示書 9-2。既定を自分の今の場所にしたのは
    /// owner の判断 2026-09-26）
    @State private var camera: MapCameraPosition = .automatic
    /// 開いたときに現在地を取りにいったか。**最初の1回だけ**——タブを
    /// 行き来するたびに取り直して、指で動かした場所から引き戻さない
    @State private var autoLocateStarted = false
    /// 写真の範囲へ一度寄せたか。**寄せるのは最初の1回だけ**——詳細から戻るたびに
    /// `.task` が走り直し、見ていた場所から写真の範囲へ引き戻していた
    @State private var firstFraming = MapFirstFraming()
    /// 探すから受け取った語で寄せる印（`MapQueryFraming`）。読み込みの前に受け取った回は
    /// 枠が決まってから寄せ、開いたときの自動の現在地で上書きしない
    @State private var queryFraming = MapQueryFraming()
    /// 場所のバッジで絞った所へ、まだ寄せていないか（台帳と現在地がそろってから1度だけ寄せる・`framePlaceIfReady`）
    @State private var placeWaiting = false
    /// 拡大・縮小を続けて押したときの土台（`MapFraming.ZoomChain`）
    @State private var zoomChain = MapFraming.ZoomChain()
    /// 方位磁針を地図の外（右の操作列）に置くための名前。
    /// 置かないと、iOS が右上に出す方位磁針が操作列と重なる
    @Namespace private var mapScope
    /// 動きを減らす設定（撮影スポットのピンを選んだときのばねを止める）
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 撮影スポットのピンを選び直した回数（触覚の合図の引き金）
    @State private var spotSelectTicks = 0
    /// 指で地図を動かしたか（最後に「このエリアを検索」を押してから・2026-11-16 判断 A9・`MapAreaButton`）
    @State private var movedSinceAreaSearch = false
    /// 地図を押して札を閉じる予約（2回たたいて寄せたときは取り消す・`MapCardDismiss.Pending`）
    @State private var pendingCardClose = MapCardDismiss.Pending()
    /// UI テストのときだけ読む数（地図を押した合図の回数・2026-11-16 run 1429 の調べ・`map.cardCloseProbe`）
    @State private var cardCloseProbe = ""
    @State private var cardCloseCounts = (single: 0, double: 0, closed: 0)
    /// 前の1回押しの合図が届いた時刻（UI テストのときだけ・2回の押しの間を ms で出す・run 1454 の調べ）
    @State private var lastSingleProbeAt: Date?
    @State private var singleGapMs = -1
    /// 「リストで見る」のシート（観光スポット / 県ごと）を出しているか
    @State private var showList = false
    /// 種類のチップの段を開いているか（右上の丸で開け閉め・選んだら閉じる）
    @State private var showsCategories = false
    /// 見頃の前線を出しているか（検索欄の右の丸・`SeasonFrontCard`）。出している間は写真と観光スポットのピンを下げる
    @State private var seasonOn = false
    /// 前線の種類（nil ならいちばん写真の多い種類）と、見ている週（0 が6週前、6 が今週）
    @State private var seasonKind: SeasonFront.Kind?
    @State private var seasonWeek = SeasonFront.thisWeek

    // **画面は段に分け、段の頭を型の境目（`viewTypeBoundary`）で切る**（札 #1068。写真の詳細と同じ形）。
    // 修飾子や部品を足すときは、近い段に入れて `ScreenTypeStackTests` の上限（24）を守る

    /// 地図と見出しのバー、読み込み、出入りの段（いちばん内側）
    private var mapPage: some View {
        GeometryReader { geo in
            mapArea(topInset: geo.safeAreaInsets.top).viewTypeBoundary()
        }
        // 行きたい場所の札の旅行プランの件数（板 18b）。読むのはこの見えない部品だけ
        .background {
            MapTripPlanCountLoader(plans: tripPlans, hasWishes: !wishlist.spotIds.isEmpty, hasPlans: $hasTripPlans)
            // 前面に戻ったことを知るのも、この見えない部品だけ（地図の本体に見張らせない）
            MapReturnWatcher { if isOnScreen { refreshHere() } }
        }
        .webScreen()
        .navigationTitle(Labels.Navigation.mapTab)  // 見た目はロゴ（AppHeaderItems）。この字は次の画面の「戻る」と読み上げに使う
        .navigationBarTitleDisplayMode(.inline)
        // 地図を上端まで敷く（バーの地を透かす・`TopBarScrim`）
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { AppHeaderItems(unread: unread, onOpenNotifications: onOpenNotifications, messagesUnread: messagesUnread) }
        .task {
            PerfRecorder.shared.event("map.task>")   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07）
            if !autoLocateStarted {
                autoLocateStarted = true
                location.locate(requestedByUser: false)
                PerfRecorder.shared.event("map.locate")
            }
            let revision = hidden.userRevision
            seenUserRevision = revision
            let userChanged = loadedUserRevision != revision
            await model.load(environment: environment)
            // 🔴 **取り消された回（戻るスワイプを途中でやめた）は何もしない。**
            // 札を差し替えると開いている詳細が閉じ、印だけ進めると本当に戻った
            // ときに読み直さない
            // 読んでいる間にまた人が替わった回も触らない（そちらの `reloadForNewUser`
            // が進めた印を、古い数で戻さない）
            if userChanged, !Task.isCancelled, !model.loadFailed, hidden.userRevision == revision {
                loadedUserRevision = revision
                // 見ていない間に人が替わった: 札は前の人の一覧から作ったので、読み直した
                // ピンに差し替える（下げると、戻るスワイプの途中で詳細が閉じる）
                refreshSelected()
            }
            // 読んでいる間に通報された回、古い集合で絞った結果を残さない
            dropHidden()
            // 探すから語を受け取っていれば、その当たりへ寄せる（現在地が先でも）
            frameToQueryIfReady()
            // 現在地が先に取れて寄せていたら、写真の読み込みで引き戻さない（静かに取り直しただけの回は、まだ寄せていない）
            if let photosFrame = firstFraming.photosLoaded(model.frame) { frame(photosFrame) }
        }
        // 絞りが変わったら、残ったピンに寄せ直す（範囲で絞ったときは
        // 見ている場所を動かさない——押した範囲がそのまま答え）
        .onChange(of: hidden.revision) { _, _ in
            needsDrop = true
            // 🔴 **人が替わったら、見ている最中でも読み直す。** ログアウトは
            // 見出しのメニュー（シート）から来るので、閉じても `onAppear` も
            // `.task` も来ず、前の人あての限定写真のピンが残っていた。
            // 見ていない間は `.task`（戻ってきたとき）に任せる
            let userChanged = hidden.userRevision != seenUserRevision
            seenUserRevision = hidden.userRevision
            model.use(owner: hidden.owner)
            if isOnScreen, userChanged { reloadForNewUser() }
        }
        .onAppear {
            PerfRecorder.shared.event("map.onAppear")
            switch front.appear() {
            case .first:
                landMapFront()
            case .returning:
                // スワイプ途中で落とすと、リストやピンの札から開いた詳細が閉じる
                frontSettle?.cancel()
                frontSettle = Task {
                    try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                    guard !Task.isCancelled, front.confirm() else { return }
                    landMapFront()
                }
            }
        }
        // 探すの0件の出口から来た回。地図がもう出来ていれば `onAppear` より先にここで受ける
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.mapRequests) { _, _ in
                applyPendingQuery()
            }
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
            isOnScreen = false
            tabRouter.mapRootOnScreen = false
        }
    }

    /// 絞り込みと索引と現在地が変わったときの段
    private var mapEvents: some View {
        mapPage
        .viewTypeBoundary()
        .onChange(of: model.query) { _, query in
            // 欄を空にした（× や手で消した）ら、探すから来た語の寄せ待ちも下ろす
            if query.isEmpty { queryFraming.cleared() }
            // 種類の名前を打っただけでは寄せない（確定でチップへ移ったときに寄せる・`reframesOnFilterChange`）
            guard model.reframesOnFilterChange else { return }
            frame(model.frame)
        }
        // 欄を手で消した時点で寄せ待ちを下ろす。2026-10-07 判断: 絞りは間引く（`typedQuery`）ので、
        // 消してすぐ別の語を打つと `query` が "" を通らず、上の `cleared()` が呼ばれない。
        // 呼ぶのは上と同じ `cleared()` だけ（印の中身には触らない）
        .onChange(of: model.typedQuery) { _, typed in
            if typed.isEmpty { queryFraming.cleared() }
        }
        .onChange(of: model.activeCategory) { _, _ in
            guard model.reframesOnFilterChange else { return }
            frame(model.frame)
        }
        // 索引を読み直してピンの中身（写真・出典・下書き）が変わったら、開いている札も
        // 新しい中身に差し替える（札だけ古い写真と出典のまま残らないように）
        // 索引が届いてもピンが空のまま（語がスポットにも当たらない）だと上の知らせは来ない。
        // 取り終えたことで「何にも当たらなかった」と決める
        .onChange(of: model.aliasesSettled) { _, _ in
            frameToQueryIfReady()
        }
        .onChange(of: model.officialIndexState) { _, _ in
            frameToQueryIfReady()
            framePlaceIfReady()
        }
        .onChange(of: model.officialPins) { _, _ in
            // 探すからの語がスポットの名前だけで当たる回は、索引が届いて初めて枠が決まる。
            // 写真の読み込みの後に限る（先に索引で寄せると、写真で当たる回に寄せ直せない）
            frameToQueryIfReady()
            guard let selected = selectedOfficial,
                  let fresh = model.officialPins.first(where: { $0.id == selected.id }),
                  fresh != selected else { return }
            selectedOfficial = fresh
        }
        // 現在地が取れたら、そこへ寄せる。**絞りはしない**——代わりに
        // 「近くの写真」の入口を出す（押すまで何も変えない）
        //
        // **寄せたあとは自分の位置を追う**（普通の地図アプリと同じ）。
        // 追うのは地図（MapKit）の中だけで、位置は保存も送信もしない
        .onChange(of: location.state) { _, state in
            guard case .located(let latitude, let longitude) = state else {
                if state == .failed { refreshingHere = false }
                return
            }
            // 取り直しの途中で現在地のボタンを押した回は、いつもどおり寄せる
            let quiet = refreshingHere && !location.requestedByUser
            refreshingHere = false
            let fix = SavedSpotsNearest.Fix(coords: Photo.Coords(lat: latitude, lng: longitude), takenAt: Date())
            if quiet, showList || showNearby {
                heldHere = fix
                return
            }
            setHere(fix, quiet: quiet)
            firstFraming.located(quiet: quiet)
            // 絞り込みを先に外していたら、いつもどおり現在地へ寄せる
            if placeWaiting, model.place != nil {
                framePlaceIfReady()
                return
            }
            if quiet { return }
            // 探すからの語で寄せている間・指で動かしたあとは、開いたときの自動の現在地で
            // 上書きしない（ボタンで取った回は寄せる）
            guard queryFraming.followsLocation(requestedByUser: location.requestedByUser) else { return }
            // 「近くに写真はありません」を出し直すのは、現在地へ寄せる回だけ。
            // 寄せない回に出し直すと、指で動かして下げた帯が、動かない地図の上に戻っていた
            noneNearbyBanner.located()
            zoomChain.reset()
            camera = .userLocation(fallback: .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))))
        }
    }

    var body: some View {
        // UI テストのときだけ: body の評価を数える（`PerfTimeline`・札 #594 の下調べ。無効なら何もしない）
        let _ = PerfTimeline.shared.count("body.map")
        let _ = PerfChangeLog.note(Self.self)   // なぜ評価し直したか（UI テストのときだけ・札 #594 の下調べ）
        mapEvents
        .viewTypeBoundary()
        // **地図を開いたまま「マップ」をもう一度押したら現在地へ**
        // （`TabRouter.mapLocateRequests`）。位置情報が切られていれば、
        // ボタンを押した回と同じく `locationNote` が言葉にする
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.mapLocateRequests) { _, _ in
                switch MapTabReselect.action(onScreen: isOnScreen,
                                             isMapMode: !showList,
                                             followsLocation: camera.followsUserLocation,
                                             followsHeading: camera.followsUserHeading) {
                case .ignore:
                    break
                case .stopHeading:
                    zoomChain.reset()
                    camera = .userLocation(fallback: camera.fallbackPosition ?? camera)
                case .locate:
                    zoomChain.reset()
                    location.locate()
                }
            }
        }
        // 札は地図を動かすと消えることがあるので、経路と投稿の画面は札ではなく地図に付ける
        // （現在地を追って札が消えた回に、書きかけの投稿ごと閉じない）
        .spotRoute($route)
        .boxedDestination(item: $opened, input: pageInput)
        .viewTypeBoundary()
        .sheet(item: $firstPost, onDismiss: { TabRouter.shared.postSheetClosed() }) { target in
            NavigationStack {
                UploadView(spot: target.spot, onSaved: { TabRouter.shared.notePosted($0) })
            }
        }
        .viewTypeBoundary()
        // 近くの写真のシートの中でブロックした回も同じ（地図は見え続けている）
        .sheet(isPresented: $showNearby, onDismiss: hereSheetClosed) {
            if let here {
                NearbyPhotosSheet(center: here, photos: model.photos,
                                  couldNotLoad: !model.loaded || model.loadFailed,
                                  onRetry: model.loaded && model.loadFailed ? { retryLoad() } : nil)
            }
        }
        // 札から開く行きたい場所と旅行プランのシート（板 18c）。中で開いた写真でブロックした回も、閉じたときに落とす
        .sheet(item: $wishSheet, onDismiss: { if needsDrop { dropHidden() } }) { tab in
            MapWishlistSheet(initialTab: tab, keys: wishlist.spotIds, photos: model.photos,
                             spotIndex: WishSpotIndex(spots: model.officialSpots, isCurrent: model.officialSpotsAreCurrent),
                             photosKnown: model.photosKnown,
                             retryPhotos: model.loaded && model.loadFailed ? { retryLoad() } : nil,
                             isLoadingPhotos: model.isLoading, plans: tripPlans,
                             here: .init(ask: { refreshHere() },
                                         read: { SavedSpotsNearest.here(hereFix, finding: findingHere, now: Date()) }))
        }
        // 一覧のシートの中の詳細でブロックした回は、地図は見え続けていて
        // `onAppear` が来ない。閉じたときに落とす
        .sheet(item: $listing, onDismiss: { if needsDrop { dropHidden() } }) { pin in
            PinPhotosSheet(pin: pin).viewTypeBoundary()
        }
        // 「リストで見る」（案4）。下から半分の高さで出し、上へ引くと全体。地図は後ろに見えたまま。
        // 中の詳細でブロックした回は、閉じたときに落とす（一覧のシートと同じ）
        .sheet(isPresented: $showList, onDismiss: hereSheetClosed) {
            MapListSheet(model: model, here: here, regionOpen: $regionOpen, autoOpenedRegions: $autoOpenedRegions,
                         spotListDepth: $spotListDepth, regionListDepth: $regionListDepth) { retryLoad() }
        }
    }

    // MARK: - 絞る口

    /// 探すから渡された語で絞り、地図の表示にする（一度きり・根が出ているときだけ）。
    /// 範囲（このエリアを検索）とカテゴリは外す——残すと語で当たる所が範囲の外で0件になる
    private func applyPendingQuery() {
        // 前の人の絞り込みを外すのは、受け取った語を入れる前（後だと、いまの人の語まで消える）
        model.use(owner: hidden.owner)
        if let place = tabRouter.takePendingMapPlace(rootOnScreen: tabRouter.mapRootOnScreen) {
            model.show(place: place)
            showList = false
            queryFraming.cleared()
            placeWaiting = true
            // ここでは許可を尋ねない（尋ねるのは地図を開いたときの今までの道）。許していれば、取れたところで近くへ寄る
            if here == nil { location.locateIfAllowed() }
            framePlaceIfReady()
            return
        }
        guard let query = tabRouter.takePendingMapQuery(rootOnScreen: tabRouter.mapRootOnScreen) else { return }
        model.clearArea()
        model.select(category: nil)
        model.query = query
        // 語の当たりを地図で見せる（一覧のシートは下ろす）
        showList = false
        // 空の語（タグ・語なしで探した回）は前の語を消すだけ（前の語の寄せ待ちも下ろす）
        queryFraming.received(query: query)
        guard !query.isEmpty else { return }
        // 読み込み済みならその場で寄せる。まだなら `.task` と索引の知らせが寄せる
        frameToQueryIfReady()
    }

    /// 場所のバッジで絞った所へ寄せる（近い3か所と自分の位置が入る枠・`BadgePlace.frame`）。位置が取れなければ、
    /// 見ている場所のまま印だけを絞る
    private func framePlaceIfReady() {
        guard placeWaiting, let place = model.place, model.officialIndexState == .ready,
              let target = place.frame(model.officialSpots, from: here) else { return }
        placeWaiting = false
        firstFraming.moved()
        frame(target)
    }

    /// 探すからの語の当たりへ寄せる（`MapQueryFraming`）。写真を読み終えてから。
    /// 索引も取り終えて何にも当たらないと決まったら、印を下ろす（現在地の自動の寄せも戻す）
    private func frameToQueryIfReady() {
        guard model.loaded else { return }
        // 別名まで取り終えてから「当たらなかった」と決める（別名だけで当たる語がある）
        let settled = model.officialIndexState != .loading && model.aliasesSettled
        guard let queryFrame = queryFraming.frameIfReady(model.frame, settled: settled) else { return }
        firstFraming.moved()
        frame(queryFrame)
    }

    /// **撮影地の文字列とスポットの名前だけ**で絞る（通信しない）。種類の名前（「建築」など）を打てば種類で絞る
    /// （`PhotoMapViewModel.typedCategory`）。
    ///
    /// **2026-12-11 判断（札 #875 の案4）**: 地図の上に浮かせたガラスの丸（高さ 44・左 12・右は種類の丸の分 64）。
    /// 地図の上なので字と印は白（真鍮はガラスの上に置かない）。チップで種類を選んでいる間は、欄の右に「建築 ×」
    private var searchField: some View {
        HStack(spacing: JPSpace.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(WebTheme.muted2)
                .accessibilityHidden(true)
            JPTextField(L("場所や観光スポットを探す", "Search places and spots"),
                      text: $model.typedQuery)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("map.search")
                .focused($searchFocused)
                .foregroundStyle(WebTheme.foreground)
                // 打っている間は間引いて絞る（`typedQuery`）。確定はその場で（種類の名前ならチップへ移す）
                .onSubmit { model.submitQuery() }
            if !model.typedQuery.isEmpty {
                Button {
                    model.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(WebTheme.faint)
                        .webTappable()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("消す", "Clear"))
            }
            // 欄に種類の名前を打っている間は出さない（効いている値は1つ・`showsChosenCategoryChip`）
            if model.showsChosenCategoryChip, let category = model.category {
                chosenCategoryChip(category).viewTypeBoundary()
            } else if model.withoutPhotos {
                chosenWithoutPhotosChip.viewTypeBoundary()
            } else if let place = model.place {
                chosenChip(place.name, identifier: "map.place.clear") { model.show(place: nil) }.viewTypeBoundary()
            }
        }
        .padding(.leading, JPSpace.m)
        .padding(.trailing, model.showsChosenCategoryChip || model.hidesPhotos ? JPSpace.xxs : JPSpace.xs)
        // 大きな文字の設定では字に合わせて伸ばす（44 は下限）
        .frame(minHeight: Self.searchFieldHeight)
        .jpGlass(in: Capsule())
    }

    /// 欄の中の「建築 ×」（案4の模型: 高さ 30・左右 10）。押すと種類の絞り込みを外す（当たりは欄の高さ 44）
    private func chosenCategoryChip(_ category: String) -> some View {
        chosenChip(Labels.Category.name(category), identifier: "map.category.clear") {
            model.select(category: nil)
        }
    }

    /// 欄の中の「写真がまだ無い所 ×」（種類の「建築 ×」と同じ形・頁29 案5）
    private var chosenWithoutPhotosChip: some View {
        chosenChip(PhotoMapViewModel.withoutPhotosLabel, identifier: "map.withoutPhotos.clear") {
            model.toggleWithoutPhotos()
        }
    }

    /// 欄の中の選択の札（選んだチップと同じ真鍮の字と縁に ×。透けない暗い地を敷くので地図の上でも読める・`JPChosenLook`）。
    /// 押すとその絞り込みを外す
    private func chosenChip(_ name: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: JPSpace.xxs) {
                Text(name)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(WebTheme.accent)
            .padding(.horizontal, 10)
            // 高さは字に合わせる（13pt で 30・案4の模型）。大きな文字の設定で字が切れないよう決め打ちにしない
            .padding(.vertical, Self.chosenChipInset)
            .jpChosenFace(true)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("「\(name)」の絞り込みを外す", "Clear “\(name)” filter"))
        .accessibilityIdentifier(identifier)
    }

    /// 欄の高さの下限（押せるものの最小と同じ 44）と、欄の中の「建築 ×」の上下の内側
    /// （13pt の字の行の高さ 18 ＋ 6 × 2 で、案4の模型の 30）
    nonisolated static let searchFieldHeight: CGFloat = WebTheme.minTapTarget
    nonisolated static let chosenChipInset: CGFloat = 6

    /// 種類の丸（欄の右・44 のガラスの丸）。押すとチップの段を開け閉めする。種類で絞っている間は右上に白の点
    /// （地図の上なので白。色だけで言わない——欄の「建築 ×」と読み上げの値でも言う）
    private var filterButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showsCategories.toggle() }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: WebTheme.toolbarIconSize, weight: .regular))
                .foregroundStyle(WebTheme.foreground)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .overlay(alignment: .topTrailing) {
                    if model.activeCategory != nil || model.hidesPhotos {
                        Circle()
                            .fill(WebTheme.foreground)
                            .frame(width: Self.filterDotSize, height: Self.filterDotSize)
                            .padding(JPSpace.xs)
                            .accessibilityHidden(true)
                    }
                }
                .jpGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("種類で絞る", "Filter by category"))
        .accessibilityValue(model.withoutPhotos ? PhotoMapViewModel.withoutPhotosLabel
                            : model.place?.name ?? model.activeCategory.map { Labels.Category.name($0) }
                                ?? Labels.Category.all)
        .accessibilityAddTraits(showsCategories ? .isSelected : [])
        .accessibilityIdentifier("map.filter")
    }

    /// 種類の丸の点（板の未読の点と同じ 8）
    nonisolated static let filterDotSize: CGFloat = 8

    /// カテゴリ。**「すべて」を先頭に置く**（戻れない絞り込みを作らない）。
    /// 出すのは座標のある写真に実際にある種類だけ。選んだら段を閉じる（地図を広く見せる・欄に「建築 ×」が出る）
    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.xs) {
                // 2026-12-16（頁29 案5）: 「写真がまだ無い所」を先頭に。写真を読めていて、観光スポットの台帳が
                // あるときだけ出す。押すと写真のピンを隠し、写真が1枚も無い観光スポットだけを残す
                if model.canFilterWithoutPhotos || model.withoutPhotos {
                    chip(PhotoMapViewModel.withoutPhotosLabel, symbol: "camera.badge.ellipsis",
                         selected: model.withoutPhotos) {
                        model.toggleWithoutPhotos()
                    }
                        .viewTypeBoundary()
                    .accessibilityIdentifier("map.withoutPhotos")
                }
                chip(Labels.Category.all, selected: model.activeCategory == nil && !model.hidesPhotos) {
                    model.select(category: nil)
                }
                    .viewTypeBoundary()
                ForEach(model.categories, id: \.self) { category in
                    chip(Labels.Category.name(category),
                         symbol: CategoryChoices.symbol(category),
                         selected: model.activeCategory.map {
                             CategoryChoices.isChosen(current: $0, choice: category)
                         } ?? false) {
                        model.select(category: category)
                    }
                        .viewTypeBoundary()
                }
            }
        }
        .accessibilityIdentifier("map.categories")
    }

    /// チップの見た目の高さ（板 v2 MapList の `.chip` 34）と、押せる 44 までの上下の余白（5）
    nonisolated static let chipHeight: CGFloat = 34
    nonisolated static let chipTapSlack: CGFloat = (WebTheme.minTapTarget - chipHeight) / 2

    /// チップ（**v2 の板 MapList の `.chip`**・2026-10-14）: 見た目 34・左右 14・13pt。
    /// 2026-12-11（案4）: 地図の上に浮かせたので、選んでいないものはガラス（白 7% の地は地図の上で読めない）。
    /// 選んでいるものは、透けない暗い地に真鍮の字と縁・太字＋チェックの印（`JPChosenLook`・ほかの画面のチップと同じ）。
    /// 上下 5 の余白まで押せる＝**押せる範囲は 44**。押したら段を閉じる
    private func chip(_ title: String, symbol: String? = nil, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button {
            action()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showsCategories = false }
        } label: {
            HStack(spacing: 6) {
                // 選んでいる札は先頭にチェック（板）。分類の記号はそのあと
                if selected {
                    Image(systemName: "checkmark").font(.caption.weight(.bold))
                }
                // **記号は持っている分類にだけ**（`CategoryChoices.symbol`）。
                // 知らない語に当てずっぽうの絵を付けない
                if let symbol {
                    Image(systemName: symbol).font(.caption)
                }
                Text(title)
                    .font(.footnote.weight(selected ? .semibold : .regular))
            }
                .padding(.horizontal, 14)
                .frame(minHeight: Self.chipHeight)
                .foregroundStyle(selected ? WebTheme.accent : WebTheme.text)
                // 選んだものは暗い地をガラスの上に重ねる（ガラスの縁は消す）
                .jpChosenFace(selected)
                .jpGlass(in: Capsule(), border: selected ? 0 : 0.10)
                .padding(.vertical, Self.chipTapSlack)
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 「リストで見る」（地図の下の真ん中・ガラスの丸に白の字）。札が出ている間は札に場所を譲る
    private var listButton: some View {
        Button {
            showList = true
        } label: {
            HStack(spacing: JPSpace.xs) {
                Image(systemName: "list.bullet")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                Text(L("リストで見る", "View as list"))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(WebTheme.foreground)
            .padding(.horizontal, 18)
            .frame(minHeight: WebTheme.minTapTarget)
            .jpGlass(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("map.listButton")
    }

    /// 地図の上の段（欄と種類の丸 → チップの段 → 状態の帯）。左右 12・バーの下 8（案4の模型）
    private var topControls: some View {
        VStack(spacing: JPSpace.xs) {
            HStack(spacing: JPSpace.xs) {
                searchField.viewTypeBoundary()
                SeasonFrontButton(isOn: seasonOn) { toggleSeasonFront() }
                filterButton.viewTypeBoundary()
            }
            if showsCategories {
                categoryChips
                    .viewTypeBoundary()
                    .transition(.opacity)
            }
            // 帯と現在地の札は、右の操作列（幅 44・間 8）と同じ段に横に並べる（案4の模型: 帯は右 64、操作は欄の下 12）。
            // 2026-12-11 判断: 前は操作列を別に重ね、上端を「欄 44＋チップの段 44」の決め打ちで計算していた——
            // 大きな文字の設定で欄とチップが伸びると、操作列が欄やチップに重なった。並べれば伸びた分だけ下がる
            HStack(alignment: .top, spacing: JPSpace.xs) {
                statusLine
                    .viewTypeBoundary()
                    .frame(maxWidth: .infinity)
                mapControls
                    .viewTypeBoundary()
                    .padding(.top, JPSpace.xxs)
            }
            // 🔴 **右に寄せる。** 帯が何も無い回は `statusLine` が幅を取らず、操作列が段の真ん中に来て
            // ピンと札に重なった（Mac run 2391・地図を押しても札が閉じない）
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, JPSpace.s)
        .padding(.top, JPSpace.xs)
    }

    // MARK: - 地図

    /// 地図そのもの（重ねる物より内側の段）
    private var mapSurface: some View {
        // 2026-11-16 判断（使い勝手の見直し A7）: 地図の空いている所を押したら札を閉じる（札の × をやめた・`MapCardDismiss`）。
        // **同時の合図**にして、地図を動かす指・地点を選ぶ指・ピンのボタンは今までどおり効かせる
        // 2回たたいて寄せる操作では閉じない: 1回目では閉じる予約だけをして、2回目が来たら取り消す（`MapCardDismiss.Pending`）
        MapReader { proxy in
            mapCanvas
                .viewTypeBoundary()
                .simultaneousGesture(
                    SpatialTapGesture(coordinateSpace: .named(Self.mapSpace))
                        .onEnded { value in
                            noteCardCloseProbe(single: 1)
                            closeCardsIfMapTapped(at: value.location, proxy: proxy)
                        }
                )
                .simultaneousGesture(
                    SpatialTapGesture(count: 2, coordinateSpace: .named(Self.mapSpace))
                        .onEnded { _ in
                            noteCardCloseProbe(double: 1)
                            pendingCardClose.cancel()
                        }
                )
        }
        .coordinateSpace(.named(Self.mapSpace))
        // 地図は画面の上端まで（案4: 約 530pt → 約 770pt）。上の段と操作はバーの下に置く（重ねた物は安全な範囲に収まる）
        .ignoresSafeArea(edges: .top)
        // 方位磁針・現在地・拡大縮小を**1本の列にまとめる**（`mapControls`）
        .mapScope(mapScope)
    }

    /// 地図と、上に重ねる物の段
    /// - Parameter topInset: 時計とバーの高さ（その裏に黒のぼかしを敷く・`TopBarScrim`）
    private func mapLayers(topInset: CGFloat) -> some View {
        mapSurface
        .viewTypeBoundary()
        // 2026-11-12 判断（第2章）: 読み込み中は**ピンの形の灰**（今は何も出ず、ピンが無いだけの地図だった）
        .overlay {
            if !model.loaded { MapPinSkeleton() }
        }
        // 時計とバーの裏に黒のぼかし（地図を上端まで敷いたので、ロゴと見出しの帯を読めるように・マイページと同じ）。
        // 欄より先に重ねる（欄の上には掛けない）
        .overlay(alignment: .top) { TopBarScrim(topInset: topInset) }
        .overlay(alignment: .top) { topControls.viewTypeBoundary() }
        // UI テストのときだけ（電波なしの絵・`PreviewSession.forcesOffline`・Debug のみ）: いま出している帯・札の種類を
        // 見えない要素 `map.stateProbe` に出す（2026-11-12・run 1117 で帯が出なかった訳を記録で調べる）
        .overlay(alignment: .topLeading) {
            if PreviewSession.userId != nil {
                Text(" ")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("map.cardCloseProbe")
                    .accessibilityValue(cardCloseProbe)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if PreviewSession.forcesOffline {
                Text(" ")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("map.stateProbe")
                    .accessibilityValue(stateProbeValue)
            }
        }
        // **下の帯にまとめる**（モック3）。上に置いていた「このエリアを検索」は
        // 左上のピンと重なっていた（実機の絵・run 45）。札が出ているときは
        // その上に乗る
        .overlay(alignment: .bottom) {
            if searchFocused && model.searchesCloseSpots {
                // 打っている間は下の段がキーボードの上まで上がり、「もしかして」の行に重なって押しを取る
                EmptyView()
            } else if seasonOn {
                // 見頃の前線を出している間は、札をこの1枚にする（行きたい場所、範囲、ピンの札は前線を閉じてから）
                SeasonFrontCard(snapshot: model.seasonFront,
                                loaded: model.loaded,
                                failed: model.loadFailed,
                                isBusy: model.isLoading,
                                kind: $seasonKind,
                                week: $seasonWeek,
                                onOpen: { place, week in openSeasonPlace(place, week: week) },
                                onRetry: { retryLoad() })
                    .padding(.horizontal, 16)
                    .padding(.bottom, 34)
            } else {
                bottomControls.viewTypeBoundary()
            }
        }
    }

    /// - Parameter topInset: 時計とバーの高さ（`mapLayers` へ渡す）
    private func mapArea(topInset: CGFloat) -> some View {
        mapLayers(topInset: topInset)
        .viewTypeBoundary()
        .onChange(of: seasonKind) { _, _ in
            if seasonOn { frameSeasonFront() }
        }
        // 読み込みの前に前線を開いた回は、写真が届いてから寄せる
        .onChange(of: model.seasonFront) { old, _ in
            if seasonOn, old.fronts.isEmpty { frameSeasonFront() }
        }
        // **選んだピンが束に吸われた（または多すぎて枠の外で置かれなくなった）ら選びを外す**
        // ——札が地図に無いピンを指さない（2026-10-02 のレビュー）。絞りで結果から外れたぶんは
        // 持ち続ける（2026-09-30 判断）ので、`pins` に居るのに置かれていないときだけ
        .onChange(of: model.pinLayout) { _, layout in
            if layout.hides(selected, among: model.pins) { selected = nil }
        }
        // 撮影スポットのピンを選んだ合図（触覚1回・板 SpotPinOptions）
        .sensoryFeedback(.selection, trigger: spotSelectTicks)
        // 地点を選んだら、ピンの札は下げる（札は1枚だけ）
        .onChange(of: chosenPlace) { _, place in
            if place != nil {
                selected = nil
                selectedOfficial = nil
            }
        }
    }

    /// 地図の下の段（行きたい場所 → 範囲と近くの写真 → ピンの札か「リストで見る」）。見頃の前線の間は `SeasonFrontCard` に替わる
    private var bottomControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 2026-11-12 判断（デザインの案 第10章「どこに何を置くか」・マップ＝計画する）: 行きたい場所があれば、
            // 地図の下に行きたい場所の札。押すと地図の上に半分の高さのシート（日の入りと天気、旅行プランを作る・`MapWishlistSheet`）。
            // 札（ピン・スポット・地点）が出ている間は出さない。
            // 2026-12-20 判断（板 18b「マップ、今の札を入口に」）: 札は足さず、行きたい場所と旅行プランの件数の
            // 2つの口にして、近くの写真と**1段に並べる**（今までは2段。地図の見える所が1段ぶん広い）。
            // 「このエリアを検索」（指で地図を動かした後だけ）は、行きたい場所の札がある間はその上の段に置く
            if showsWishlistLink, showsAreaControl {
                areaControl
                    .padding(.horizontal, 16)
            }
            if showsWishlistLink || showsAreaRow {
                // 狭い画面や大きな文字で1段に入らないときは、今までどおり2段にする（字を切らない）
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom) {
                        bottomLeading.viewTypeBoundary()
                        Spacer(minLength: 8)
                        // 近くの写真への入口。**現在地が取れた回だけ**出す
                        if here != nil {
                            nearbyButton.viewTypeBoundary()
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        bottomLeading.viewTypeBoundary()
                        if here != nil {
                            nearbyButton.viewTypeBoundary()
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            // **消えたピンの札は出さない。** 絞り込みを変えるとピンは
            // 入れ替わるが、札は値の写しなので残ってしまう。
            // 撮影スポットの札は、そこから開いた画面を積んでいる間だけ残す（`showsCard`）
            // **札は model.pins から引き直した最新のピンで描く。** `selected` は
            // 押した時点の写しで、`MapPin ==` は id（座標）しか比べないので、
            // 絞り込みで同じ座標の写真が減っても写しは古い枚数・写真のままだった
            // **選びは絞りの間も持ち続け、見える結果に入れば札を出す**（2026-09-30 判断:
            // 絞りで下ろすと、日本語入力・×・倍率・範囲との組み合わせで回帰が続いたため）
            // 上の段（行きたい場所、範囲、近くの写真）も同じ `shownCard` を見る——札が出ていないのに段だけ隠れたままにしない
            if case .pin(let current) = shownCard {
                pinCard(current)
                    .viewTypeBoundary()
                    .padding(.horizontal, 16)
            } else if case .official(let official) = shownCard {
                officialCard(official)
                    .viewTypeBoundary()
                    .padding(.horizontal, 16)
            } else if shownCard == .place, let chosenPlace {
                placeCard(chosenPlace)
                    .viewTypeBoundary()
                    .padding(.horizontal, 16)
            } else {
                // 一覧はシートへ（案4）。札が出ている間は札に場所を譲る
                listButton
                    .viewTypeBoundary()
                    .frame(maxWidth: .infinity)
            }
        }
        // **地図の出どころの表示を覆わない。** Apple の地図は左下に
        // 「法律に基づく情報」を出す決まりで、実機の絵（run 47）では
        // 「このエリアを検索」がそこへ重なっていた
        .padding(.bottom, 34)
    }

    /// 下の段の左: 行きたい場所の札があればそれ、無ければ範囲の札
    @ViewBuilder
    private var bottomLeading: some View {
        if showsWishlistLink {
            wishlistBar
        } else {
            areaControl
        }
    }

    /// 範囲の札（「このエリアを検索」か、絞った結果と解除）を出すか
    private var showsAreaControl: Bool {
        model.areaFrame != nil || MapAreaButton.shows(areaApplied: false, movedByUser: movedSinceAreaSearch)
    }

    /// 範囲の札・近くの写真の段を出すか（どちらも無い回に空の段で余白を作らない）。
    /// **札が出ている間は出さない**——札は背が高く、段が右の操作列（拡大・縮小）の上に重なった（Mac run 2364 の 13c）
    private var showsAreaRow: Bool {
        guard shownCard == nil else { return false }
        return showsAreaControl || here != nil
    }

    /// いま描く札。**札そのものと、札が出ている間は下げる段の両方がこれを見る**（2026-12-25 判断: 段は選びの有無だけを
    /// 見ていたので、絞りや地図の動きで札が消えたあとも、行きたい場所と「このエリアを検索」と近くの写真が戻らなかった）
    private var shownCard: PhotoMapViewModel.ShownCard? {
        model.shownCard(pin: selected, official: selectedOfficial, hasPlace: chosenPlace != nil, onScreen: isOnScreen)
    }

    /// 地図を押した所の座標を測る名前（`MapCardDismiss`）
    private static let mapSpace = "photoMap.canvas"

    /// 地図を押したら、写真のピンと観光スポットの札を下げる。**ピンの上を押したときは下げない**
    /// （ピンのボタンが札を開き直す合図と同時に届く・`MapCardDismiss`）
    ///
    /// Apple の地点の札も閉じる。地点を押すと地図の選び（`PlaceSelectableMap`）が別の地点に替わるので、
    /// **閉じるのは少し待ってから**、その間に札が替わっていなければ（`MapCardDismiss.Snapshot`）。
    /// 2回たたいて寄せたときは、2回目で予約を取り消す
    private func closeCardsIfMapTapped(at point: CGPoint, proxy: MapProxy) {
        guard selected != nil || selectedOfficial != nil || chosenPlace != nil else { return }
        let space = NamedCoordinateSpace.named(Self.mapSpace)
        var coordinates = model.pinLayout.pins.map(\.coordinate)
        coordinates += model.pinLayout.clusters.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        coordinates += model.officialPins.map { CLLocationCoordinate2D(latitude: $0.coords.lat, longitude: $0.coords.lng) }
        let points = coordinates.compactMap { proxy.convert($0, to: space) }
        guard MapCardDismiss.closes(tap: point, pinPoints: points) else { return }
        let before = cardSnapshot
        // 2回目の押し（2回たたいて寄せる）なら予約しない（`MapCardDismiss.Pending.tap`）
        guard let ticket = pendingCardClose.tap(at: Date()) else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: MapCardDismiss.closeDelayNanoseconds)
            guard pendingCardClose.isCurrent(ticket), cardSnapshot == before else { return }
            noteCardCloseProbe(closed: 1)
            selected = nil
            selectedOfficial = nil
            chosenPlace = nil
        }
    }

    /// UI テストのときだけ: 地図を押した合図の回数を見えない要素に出す（Debug・見本の利用者で起動したときだけ）
    private func noteCardCloseProbe(single: Int = 0, double: Int = 0, closed: Int = 0) {
        guard PreviewSession.userId != nil else { return }
        cardCloseCounts.single += single
        cardCloseCounts.double += double
        cardCloseCounts.closed += closed
        if single > 0 {
            let now = Date()
            if let lastSingleProbeAt { singleGapMs = Int(now.timeIntervalSince(lastSingleProbeAt) * 1000) }
            lastSingleProbeAt = now
        }
        cardCloseProbe = "single=\(cardCloseCounts.single) double=\(cardCloseCounts.double) closed=\(cardCloseCounts.closed) "
            + "gapMs=\(singleGapMs)"
    }

    /// いま出している札（閉じる予約の間に替わったかを見る）
    private var cardSnapshot: MapCardDismiss.Snapshot {
        MapCardDismiss.Snapshot(pin: selected?.id, official: selectedOfficial?.id, place: chosenPlace?.id)
    }

    /// **地点を押せるのは iOS 18 以降。** 17 では今まで通りの地図
    /// （Apple の地点は描かれるが押しても何も起きない）
    @ViewBuilder
    private var mapCanvas: some View {
        if #available(iOS 18.0, *) {
            PlaceSelectableMap(camera: $camera,
                               scope: mapScope,
                               chosen: $chosenPlace,
                               detail: $placeDetail,
                               onCameraChange: cameraChanged) {
                pinMarkers
            }
        } else {
            Map(position: $camera, scope: mapScope) {
                pinMarkers
            }
            .mapControls {
                // 既定の方位磁針は消す——`mapControls` の列に置いた方を使う
                MapCompass().mapControlVisibility(.hidden)
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                cameraChanged(context)
            }
        }
    }

    /// 写真のピン。同じ座標の写真は1つにまとめてある（`MapPin.group`）
    ///
    /// **自分の位置（青い点と向き）も描く。** 以前は現在地のボタンで地図を
    /// 寄せるだけで、**自分がどこにいてどちらを向いているか**が地図に
    /// 出なかった（owner の指摘・2026-09-25）。点は位置の権限があるときだけ
    /// 出て、これ自体は権限を尋ねない
    ///
    /// **撮影スポット（台帳）のピンは3つ目。** 出るのは寄せたときと名前で
    /// 絞ったときだけで、その判断は頭（`OfficialPins.visible`）にある。
    /// 名前は写真のピンと同じく `Annotation` の題として MapKit が下に描く
    @MapContentBuilder
    private var pinMarkers: some MapContent {
        UserAnnotation()
        // **置くのは `pinLayout`**——多すぎるときだけ近いピンを束ねてある（`MapPinClusters`）
        // 見頃の前線を出している間は、写真と観光スポットのピンを下げる（前線の印だけにする）
        ForEach(seasonOn ? [] : model.pinLayout.pins) { pin in
            Annotation(LocationMatch.display(pin.title), coordinate: pin.coordinate) {
                Button {
                    selected = pin
                    selectedOfficial = nil
                    chosenPlace = nil
                } label: {
                    ZStack(alignment: .topTrailing) {
                        // 44pt の印に 512px は要らない（256px の `thumbSm` から）
                        Self.photoPinFrame(PhotoPinImage(photo: pin.photos.first))
                        // **数えた枚数**（モックのクラスタの数字にあたる）
                        if pin.photos.count > 1 {
                            CountBadge(count: pin.photos.count)
                                .offset(x: Self.badgeOffset.x, y: Self.badgeOffset.y)
                        }
                    }
                }
                .buttonStyle(.plain)
                // 読み上げは撮影地と枚数（見た目は写真だけで、名前は無かった）
                .accessibilityLabel(PhotoMapViewModel.pinSpokenLabel(
                    place: pin.hasPlaceName ? LocationMatch.display(pin.title) : nil, count: pin.photos.count))
                // UI テスト（`ScreenshotTests`）が写真のピンを数える目印
                .accessibilityIdentifier("map.photoPin")
            }
        }
        // 束。押すとその束が収まる枠まで寄る（札は出さない——ピンを選んだことにしない）
        ForEach(seasonOn ? [] : model.pinLayout.clusters) { cluster in
            Annotation("", coordinate: CLLocationCoordinate2D(latitude: cluster.latitude,
                                                              longitude: cluster.longitude)) {
                Button {
                    frame(cluster.frame)
                } label: {
                    ZStack(alignment: .topTrailing) {
                        // 後ろに1枚ずらして重ね、1つの撮影地のピンと見分ける（白い縁の札をもう1枚）
                        RoundedRectangle(cornerRadius: Self.photoPinRadius)
                            .fill(Color.white.opacity(0.55))
                            .frame(width: Self.photoPinSize, height: Self.photoPinSize)
                            .offset(x: 3, y: 3)
                        Self.photoPinFrame(PhotoPinImage(photo: cluster.cover))
                        CountBadge(count: cluster.photoCount)
                            .offset(x: Self.badgeOffset.x, y: Self.badgeOffset.y)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PhotoMapViewModel.clusterSpokenLabel(photos: cluster.photoCount,
                                                                         places: cluster.pins.count))
                .accessibilityIdentifier("map.photoCluster")
            }
        }
        ForEach(seasonOn ? [] : model.officialPins) { pin in
            Annotation(pin.name, coordinate: CLLocationCoordinate2D(latitude: pin.coords.lat,
                                                                      longitude: pin.coords.lng)) {
                Button {
                    // 選んだときはばね 0.3 秒で大きく（板 SpotPinOptions）。動きを減らす設定なら動かさない
                    // 選び直したときだけ触覚1回（板 SpotPinOptions）。同じピンの押し直しでは鳴らさない
                    if selectedOfficial?.id != pin.id { spotSelectTicks += 1 }
                    withAnimation(reduceMotion ? nil : Self.pinSelectAnimation) {
                        selectedOfficial = pin
                    }
                    selected = nil
                    chosenPlace = nil
                } label: {
                    // 印は 32〜40pt のまま、押せる範囲だけ 44pt に広げる（中心は変わらない）
                    officialMarker(pin, selected: selectedOfficial?.id == pin.id)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedOfficial?.id == pin.id ? .isSelected : [])
                // 読み上げでも下書きだと分かるように（画面の札と同じ語）
                .accessibilityLabel(pin.isDraft ? L("\(pin.name)（下書き）", "\(pin.name) (draft)") : pin.name)
            }
        }
        // 見頃の前線の印（光と、その週の写真）。先頭だけ名前を地図に出す。
        // 先頭は全部の場所から探すので、印ごとに求めず1回だけ（印の数の2乗の計算にしない）
        let seasonHeadId = seasonHead?.id
        let seasonKindNow = seasonFrontNow?.kind ?? .autumnLeaves
        ForEach(seasonPlaces) { place in
            Annotation(place.id == seasonHeadId ? (place.name ?? "") : "",
                       coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                       anchor: .center) {
                SeasonFrontMarker(place: place, kind: seasonKindNow, week: seasonWeek,
                                  isHead: place.id == seasonHeadId) {
                    openSeasonPlace(place, week: seasonWeek)
                }
            }
        }
    }

    /// 撮影スポットの印。見た目は `SpotMapMarker`（「行きたい場所」の地図と同じ部品）。
    /// 写真の出典は札（`officialCard`）に出す
    private func officialMarker(_ pin: OfficialPins.Pin, selected: Bool = false) -> some View {
        // 40pt の丸なので縮小版（`SpotImage.smallURL`・読めなければ元の画像）。札の頭の大きな写真は元の画像のまま
        SpotMapMarker(photoURL: pin.photo?.smallURL, fallbackURL: pin.photo?.smallFallbackURL)
            .selected(selected)
    }

    /// みんなの写真のピン（**v2 の板 Map の `.pin`**・2026-10-14）: 44 の角丸 12 の白い札に
    /// 2 の余白で写真（角 10）。板の影 14 / 55% は外した（2026-10-28）。撮影スポット（真鍮の丸）・Apple の名所（白い縁の丸）と
    /// **形で見分ける**（板 SpotPinOptions の「見分け方」）。v1 は縁の無い角 8 の写真だった
    nonisolated static let photoPinSize: CGFloat = 44
    nonisolated static let photoPinRadius: CGFloat = 12
    nonisolated static let photoPinInset: CGFloat = 2
    /// 件数バッジの位置（板 `.cnt` の top -6・right -8 は真鍮の丸の角。黒の縁 2 の分だけ外へ）
    nonisolated static let badgeOffset = (x: 8 + JPStroke.emphasis, y: -(6 + JPStroke.emphasis))
    /// 撮影スポットのピンを選んだときの動き（板「ばね 0.3 秒」）
    static let pinSelectAnimation = Animation.spring(response: 0.3, dampingFraction: 0.7)

    private static func photoPinFrame<Content: View>(_ image: Content) -> some View {
        image
            .frame(width: photoPinSize - photoPinInset * 2, height: photoPinSize - photoPinInset * 2)
            .clipShape(RoundedRectangle(cornerRadius: photoPinRadius - photoPinInset))
            .padding(photoPinInset)
            .background(Color.white, in: RoundedRectangle(cornerRadius: photoPinRadius))
            // 影は付けない（2026-10-28 判断・重さの直し・owner 承認。理由は `SpotMapMarker` の注記）。白い札の縁で地図から浮く
    }

    /// 見えている範囲を控えるだけ。**絞るのはボタンを押したとき**
    private func cameraChanged(_ context: MapCameraUpdateContext) {
        let visible = MapFraming.Frame(
            latitude: context.region.center.latitude,
            longitude: context.region.center.longitude,
            latitudeSpan: context.region.span.latitudeDelta,
            longitudeSpan: context.region.span.longitudeDelta
        )
        model.update(visible: visible)
        zoomChain.observe(visible)
        // 指で地図を触ったら「近くに写真はありません」を下げる（ずらす・つまむ・回す
        // のどれでも。つまんだだけで現在地を見たままでも下げる——地図を自分で見始めた合図）。
        // こちらが寄せた回（現在地を追う・全体へ寄せる・拡大縮小のボタン）は下げない
        noneNearbyBanner.cameraMoved(byUser: camera.positionedByUser)
        // 指で動かしたら、あとから語の当たりへも写真の範囲へも引き戻さない
        // （現在地が無いまま読み込みの間に寄せた回、読み終えて写真の範囲へ戻り、札も消えていた）
        if camera.positionedByUser {
            queryFraming.userMovedCamera()
            placeWaiting = false
            firstFraming.moved()
            // 「このエリアを検索」を出す（2026-11-16 判断 A9・`MapAreaButton`）
            if !movedSinceAreaSearch {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { movedSinceAreaSearch = true }
            }
        }
    }

    /// 地図の上に1行。**空の状態を隠さない**——ピンが消えただけの画面にしない
    @ViewBuilder
    private var statusLine: some View {
        // 2026-11-12 判断（デザインの案 第2章「画面の状態とそろえ」）: 地図の上の失敗・空・電波なしは
        // **ガラスの帯**（`JPStateBand`・黒地の帯と同じ並び——印・見出しと説明・右に一手）。
        // 字と「もう一度」だけの丸い札は、何が起きたかが印で分からなかった。現在地の様子は `MapLocationBand`
        let choice = Self.stateBand(offline: connectivity.isOffline, loaded: model.loaded, empty: emptyKind,
                                    areaOnly: model.areaFrame != nil && MapSearch.fold(model.query).isEmpty
                                        && model.activeCategory == nil && !model.hidesPhotos,
                                    hasLocationNote: locationNote != nil, photosFailed: loadFailedNote != nil,
                                    categoryEmpty: model.categoryEmptyHere)
        if choice == .offlineNothing {
            // 電波が無く、前に見たピンも無い（「前に見たピンだけ」と言わない・確かめ役の指摘）
            mapBand(JPStateBand(kind: .offline, title: JPStateBand.offlineTitle,
                                message: L("電波の届く所で開くと、写真のピンが並びます",
                                           "Open the map where you have a signal to see photo pins"),
                                skin: .glass, isBusy: model.isLoading, actionIdentifier: "map.offline.retry") {
                retryLoad()
            })
        } else if choice == .failed {
            mapBand(JPStateBand(kind: .partial, title: Self.loadFailedText,
                                message: L("通信が途切れたようです", "The connection seems to have dropped"),
                                skin: .glass, isBusy: model.isLoading, actionIdentifier: "map.retry") {
                retryLoad()
            })
        } else if choice == .areaEmpty {
            // 範囲だけで絞って空だった回は、1回で出られる出口（範囲を外して写真全体へ寄せる）
            mapBand(JPStateBand(kind: .empty(symbol: "mappin"),
                                title: L("この範囲にはまだ写真がありません", "No photos in this area yet"),
                                skin: .glass, actionTitle: L("写真全体を見る", "Show all photos"),
                                actionIdentifier: "map.empty.showAll") {
                model.clearArea()
                frame(model.frame)
            })
        } else if choice == .empty, let message = emptyMessage {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                mapBand(JPStateBand(kind: .empty(symbol: "mappin"), title: message, skin: .glass))
                didYouMean
            }
        } else if choice == .location, let note = locationNote {
            // 現在地の様子が先（押した回の答えを隠さない・`loadFailedNote` の注記）
            locationBand(note)
        } else if choice == .offlinePinsAndLocation, let note = locationNote {
            // 2026-11-12（run 1132 の記録）: 電波が無いのに現在地の札だけが出て、許可を待つ間ずっと電波なしを
            // 知らせていなかった（choice=location offline=true location=asking・ピン 16 本）。両方を重ねて出す
            VStack(spacing: 0) {
                mapBand(JPStateBand(kind: .offline, title: JPStateBand.offlineTitle,
                                    message: L("前に見たピンだけを出しています", "Showing pins you've already seen"),
                                    skin: .glass, isBusy: model.isLoading, actionIdentifier: "map.offline.retry") {
                    retryLoad()
                })
                locationBand(note)
            }
        } else if choice == .offlinePins {
            // 電波が無くても前に読めたピンはそのまま（画面は閉じない）。ピンがあるときだけここに来る
            mapBand(JPStateBand(kind: .offline, title: JPStateBand.offlineTitle,
                                message: L("前に見たピンだけを出しています", "Showing pins you've already seen"),
                                skin: .glass, isBusy: model.isLoading, actionIdentifier: "map.offline.retry") {
                retryLoad()
            })
        } else if choice == .categoryEmpty, model.withoutPhotos {
            // 「写真がまだ無い所」で、見えている所に当たる観光スポットが無い。引いている回は「寄せると出る」と言う
            // （頁29 案5）。1回で外せる
            mapBand(JPStateBand(kind: .empty(symbol: "camera"),
                                title: Self.withoutPhotosEmptyLine(zoomedOut: model.officialPinsNeedZoom),
                                skin: .glass, actionTitle: L("絞り込みを外す", "Clear filter"),
                                actionIdentifier: "map.withoutPhotos.clearBand") {
                model.toggleWithoutPhotos()
            })
        } else if choice == .categoryEmpty, let category = model.activeCategory {
            // 種類で絞って、この辺りにその種類の写真が無い（観光スポットのピンは残る・2026-12-11）。1回で外せる
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                mapBand(JPStateBand(kind: .empty(symbol: "photo"),
                                    title: Self.categoryEmptyLine(Labels.Category.name(category)),
                                    skin: .glass, actionTitle: L("種類を外す", "Clear filter"),
                                    actionIdentifier: "map.categoryEmpty.clear") {
                    model.select(category: nil)
                })
                // 語も打っていて何にも当たらない回は、種類ではなく打ち間違いのことがある
                didYouMean
            }
        } else if choice == .photosFailed, let note = loadFailedNote {
            mapBand(JPStateBand(kind: .partial, title: note, skin: .glass, isBusy: model.isLoading,
                                actionIdentifier: "map.retry") {
                retryLoad()
            })
        } else if !noneNearbyBanner.dismissed, model.areaFrame == nil, !model.isFiltering,
                  model.frame != nil, let here,
                  NearbyPhotos.noneNearby(model.photos, here: here) {
            // **現在地のまわりに写真が無い**ときの出口。押すと写真全体に寄せる
            // （現在地を追うのはやめる。現在地のボタンでいつでも戻れる）。
            // - 現在地の様子（探しています・取れませんでした）が先。押した回の答えを隠さない
            // - 絞り込み中は出さない（絞ると地図はもう残ったピンへ寄っている）
            // - 寄せる先が無ければ出さない（押しても動かないボタンにしない）
            Button {
                noneNearbyBanner.showedAll()
                frame(model.frame)
            } label: {
                HStack(spacing: 6) {
                    Text(L("近くに写真はありません", "No photos nearby"))
                    Text(L("全体を見る", "Show all")).font(.subheadline.weight(.semibold))
                }
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(WebTheme.foreground)
                .padding(.horizontal, 14)
                .frame(minHeight: WebTheme.minTapTarget)
                // 地図の上の札はガラス（v2 の板 Map・`jpGlass`）
                .jpGlass(in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            // 右の操作列と同じ高さに並ぶ（列の分は `topControls` が空ける）
            .padding(.top, JPSpace.xxs)
            .accessibilityIdentifier("map.showAll")
        }
    }

    /// 「もしかして」（語が何にも当たらないときだけ）
    @ViewBuilder
    private var didYouMean: some View {
        if model.searchesCloseSpots {
            MapDidYouMean(query: model.textQuery, spots: model.officialSpots, choose: choose(suggested:))
        }
    }

    /// 「もしかして」を押した。その所へ動いて、ピンを押したときと同じ札を開く。
    /// 枠へ寄せるのは語が変わったとき（`mapEvents`）。あとから届く自動の現在地へは引き戻さない
    private func choose(suggested spot: OfficialSpot) {
        searchFocused = false
        queryFraming.userMovedCamera()
        firstFraming.moved()
        // 見頃の前線を出している間は、観光スポットのピンも札も出ない
        seasonOn = false
        guard let pin = model.choose(suggested: spot) else { return }
        spotSelectTicks += 1
        withAnimation(reduceMotion ? nil : Self.pinSelectAnimation) { selectedOfficial = pin }
        selected = nil
        chosenPlace = nil
    }

    /// 「無い」と「見つからない」を分ける。**スポットのピンが1本でも出ていれば
    /// 帯は出さない**（名前で絞ってスポットだけ当たった回に、ピンの上に
    /// 「見つかりませんでした」が乗っていた）
    private var emptyMessage: String? {
        guard model.hasNothingToShow else { return nil }
        // 地図は画面に戻るたびに読み直す（`.task`）ので、案内はそれを言う
        switch Self.emptyBanner(loadFailed: model.loadFailed, photosEmpty: model.photos.isEmpty,
                                filtering: model.isFiltering) {
        case .failed: return Self.loadFailedText
        case .noResults: return L("見つかりませんでした", "No results")
        case .noPlaces: return L("撮影地の分かる写真がありません", "No photos with a place yet")
        }
    }

    /// いまの「何も出ていない」の種類（`emptyMessage` と同じ決め方）
    private var emptyKind: EmptyBanner? {
        guard model.hasNothingToShow else { return nil }
        return Self.emptyBanner(loadFailed: model.loadFailed, photosEmpty: model.photos.isEmpty,
                                filtering: model.isFiltering)
    }

    /// 地図の上に出す帯（2026-11-12・第2章と確かめ役の指摘）
    enum StateBandChoice: Equatable {
        /// 電波が無く、前に見たピンも無い
        case offlineNothing
        /// 写真を読めなかった（電波はある）
        case failed
        /// 範囲だけで絞って空だった（「写真全体を見る」）
        case areaEmpty
        /// 見つからない・撮影地の分かる写真が無い（字は `emptyMessage`）
        case empty
        /// 現在地の様子（`MapLocationBand`）
        case location
        /// 電波が無いが、前に読めたピンがある
        case offlinePins
        /// 電波が無く前に読めたピンがあり、現在地の様子もある（帯の下に現在地の様子を重ねる・どちらも隠さない）
        case offlinePinsAndLocation
        /// スポットのピンは出ているが写真を読めなかった
        case photosFailed
        /// 種類で絞っていて、この辺りにその種類の写真が無い（観光スポットのピンは残る）
        case categoryEmpty
        case none
    }

    /// どの帯を出すか。**空・見つからない・現在地の様子を電波なしの帯で隠さない**。
    /// 「前に見たピンだけ」はピンがあるときだけ（`empty == nil` はピンか写真が1つ以上ある）。
    /// 範囲の出口は、絞り込みが範囲だけの回に限る（語・カテゴリでも絞っていると範囲を外しても空のまま）
    /// - Parameter categoryEmpty: 種類で絞っていて、見えている範囲にその種類の写真が無い（`categoryEmptyHere`）
    nonisolated static func stateBand(offline: Bool, loaded: Bool, empty: EmptyBanner?, areaOnly: Bool,
                                      hasLocationNote: Bool, photosFailed: Bool,
                                      categoryEmpty: Bool = false) -> StateBandChoice {
        if let empty {
            switch empty {
            case .failed: return offline ? .offlineNothing : .failed
            case .noResults: return areaOnly ? .areaEmpty : (categoryEmpty ? .categoryEmpty : .empty)
            case .noPlaces: return .empty
            }
        }
        if offline && loaded { return hasLocationNote ? .offlinePinsAndLocation : .offlinePins }
        if hasLocationNote { return .location }
        if photosFailed { return .photosFailed }
        if categoryEmpty { return .categoryEmpty }
        return .none
    }

    /// 種類で絞って、この辺りにその種類の写真が無いときの帯の字（2026-12-11）
    nonisolated static func categoryEmptyLine(_ name: String) -> String {
        L("この辺りに「\(name)」の写真はありません", "No “\(name)” photos around here")
    }

    /// 「写真がまだ無い所」で、見えている所に当たる観光スポットが無いときの帯の字（頁29 案5）
    nonisolated static func withoutPhotosEmptyLine(zoomedOut: Bool) -> String {
        zoomedOut
            ? L("地図を寄せると、写真がまだ無い観光スポットが出ます", "Zoom in to see spots with no photos yet")
            : L("この辺りの観光スポットには、どこも写真があります", "Every spot around here already has photos")
    }

    /// 地図の上の帯（何も出ていないとき）に何と言うか
    enum EmptyBanner: Equatable {
        /// 写真を読めなかった（「もう一度」を添える）
        case failed
        /// 絞り込んで当たらなかった
        case noResults
        /// 読めたが撮影地の分かる写真が無い
        case noPlaces
    }

    /// 2026-12-11（札 #875 の案4）: 種類で絞っても観光スポットのピンは残すので、「種類がスポットを隠している」の言い分けは無くした
    nonisolated static func emptyBanner(loadFailed: Bool, photosEmpty: Bool, filtering: Bool) -> EmptyBanner {
        if loadFailed && photosEmpty { return .failed }
        return filtering ? .noResults : .noPlaces
    }

    /// 🔴 **読めなかった回は「もう一度」を添える**（以前は「開き直すと読み直します」と
    /// 言うだけで、押して読み直す出口が無かった。2026-10-02 の調査）
    static var loadFailedText: String {
        L("写真を読み込めませんでした", "Couldn't load photos")
    }

    /// リストが空のときに何と言うか
    enum ListEmpty: Equatable {
        /// 写真を読めなかった（警告と「もう一度」）
        case failed
        /// 絞り込んで当たらなかった
        case noResults
        /// 読めたが撮影地の分かる写真が無い
        case noPlaces
    }

    /// リストが空の理由。**読めなかったのを「無い」と言わない**——前に読めた写真が
    /// 手元に残っている回は数が本物なので「無い」側（帯の知らせと同じ `photos.isEmpty`）
    nonisolated static func listEmpty(loadFailed: Bool, photosEmpty: Bool, filtering: Bool) -> ListEmpty {
        if loadFailed && photosEmpty { return .failed }
        return filtering ? .noResults : .noPlaces
    }

    /// 写真を読み直す（「もう一度」）
    private func retryLoad() {
        // 読んでいる最中は重ねない（ボタンも止めている。古い回の答えは模型が捨てる）
        guard !model.isLoading else { return }
        Task { await model.load(environment: environment) }
    }

    /// `map.stateProbe` の値（UI テストのときだけ読む）
    private var stateProbeValue: String {
        let choice = Self.stateBand(offline: connectivity.isOffline, loaded: model.loaded, empty: emptyKind,
                                    areaOnly: model.areaFrame != nil && MapSearch.fold(model.query).isEmpty
                                        && model.activeCategory == nil && !model.hidesPhotos,
                                    hasLocationNote: locationNote != nil, photosFailed: loadFailedNote != nil,
                                    categoryEmpty: model.categoryEmptyHere)
        return "choice=\(choice) offline=\(connectivity.isOffline) loaded=\(model.loaded) "
            + "empty=\(emptyKind.map { "\($0)" } ?? "nil") location=\(location.state) "
            + "locationNote=\(locationNote.map { "\($0)" } ?? "nil") photoCount=\(model.photos.count) shownCount=\(model.shown.count) "
            + "pinCount=\(model.pins.count) spotPinCount=\(model.officialPins.count) loadFailed=\(model.loadFailed)"
    }

    /// 地図の上のガラスの帯（第2章）。欄の下 12・左は欄にそろえる。右は操作列の分を空ける（`topControls`）
    private func mapBand(_ band: JPStateBand) -> some View {
        band
            .padding(.top, JPSpace.xxs)
            .accessibilityIdentifier("map.stateBand")
    }

    private func locationBand(_ note: CurrentLocation.Note) -> some View {
        MapLocationBand(note: note) { location.locate() }
            .padding(.top, JPSpace.xxs)
    }

    /// 🔴 **撮影スポットのピンだけ出ている回も、写真が取れなかったことを言う**
    /// （ピンがあるので `emptyMessage` は黙り、写真が無いことを誰も言わなかった）。
    ///
    /// **地図の上の帯だけに出す。** リスト（`listArea`）は県ごとのまとまりで、
    /// 写真が取れなくても撮影スポットの行は出る（そちらには混ぜない）。
    /// 現在地の様子（`locationNote`）より後に置く
    private var loadFailedNote: String? {
        guard model.loaded, model.loadFailed, model.photos.isEmpty, !model.hasNothingToShow else { return nil }
        return Self.loadFailedText
    }

    /// 現在地の様子。**取れる前・拒否・失敗を言葉にする**（黙って何も起きない状態にしない・`CurrentLocation.note`）
    private var locationNote: CurrentLocation.Note? {
        // 静かに取り直している回は、利用者は何も頼んでいないので「探しています」を出さない
        if refreshingHere, !location.requestedByUser { return nil }
        return CurrentLocation.note(state: location.state, requestedByUser: location.requestedByUser)
    }

    /// 「このエリアを検索」。適用中は**数えた結果**と解除の口に変わる。
    /// 2026-11-16 判断（使い勝手の見直し A9）: 開いたばかりの地図では出さず、**指で地図を動かした後だけ**出す（`MapAreaButton`）
    @ViewBuilder
    private var areaControl: some View {
        if model.areaFrame != nil {
            Button {
                model.clearArea()
                movedSinceAreaSearch = false
            } label: {
                HStack(spacing: 6) {
                    Text(PhotoMapViewModel.areaCountLabel(photos: model.shown.count, places: model.pins.count))
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WebTheme.accentText)
                .padding(.horizontal, 14)
                .frame(minHeight: WebTheme.minTapTarget)
                .background(WebTheme.accentBackground, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("範囲の絞り込みを解除", "Clear area filter"))
        } else if MapAreaButton.shows(areaApplied: false, movedByUser: movedSinceAreaSearch) {
            Button {
                model.applyArea()
                movedSinceAreaSearch = false
            } label: {
                // v2 の板 Map: ガラスの丸に 13pt の太字と回る矢印（押すと読み直す合図）
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                    Text(L("このエリアを検索", "Search this area"))
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.foreground)
                .padding(.horizontal, JPSpace.m)
                .frame(minHeight: WebTheme.minTapTarget)
                .jpGlass(in: Capsule())
                .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            // 範囲がまだ届いていない間は押せない（何も起きないボタンにしない）
            .disabled(!model.canSearchArea)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .accessibilityIdentifier("map.searchArea")
        }
    }

    /// 地図の操作（モック3-4）。方位磁針・現在地・拡大・縮小を縦に重ねる。
    ///
    /// **方位磁針もこの列に入れる。** 既定のままだと iOS が右上に置き、
    /// この列と重なった（実機の絵・2026-09-25）
    ///
    /// **v2（2026-10-14・板 Map の右の列）**: 現在地は1つのガラスの丸、拡大・縮小は1本のガラスの帯に
    /// 縦に2つ（間に白 12% の線）。印は 17pt regular（上のバーと同じ `toolbarIconSize`）。
    /// v1 は黒 70% の丸を4つ離して置いていた
    private var mapControls: some View {
        VStack(spacing: WebTheme.mapControlSpacing) {
            // **常に出す。** 北向きの間だけ消えると列が1段詰まり、
            // 回したとき（現在地の2回目）に＋−の位置が1段ずれて、
            // 同じ所を叩いても別のボタンに当たる
            MapCompass(scope: mapScope)
                .mapControlVisibility(.visible)
            locateButton
                .jpGlass(in: Capsule())
            VStack(spacing: 0) {
                zoomButton(systemImage: "plus", factor: 1 / MapFraming.zoomStep,
                           label: L("拡大", "Zoom in"))
                // 2つの間の線（板の `height: 1px; margin: 0 10px; background: rgba(255,255,255,.12)`）
                Rectangle()
                    .fill(WebTheme.border)
                    .frame(width: WebTheme.minTapTarget - Self.controlDividerInset * 2, height: JPStroke.hairline)
                    .accessibilityHidden(true)
                zoomButton(systemImage: "minus", factor: MapFraming.zoomStep,
                           label: L("縮小", "Zoom out"))
            }
            .jpGlass(in: Capsule())
            // **＋と−の間の線は地図へ素通しさせない**（現在地と＋の間は
            // 素通しする——外の列には方位磁針が入っている）。素通しすると、
            // −を狙って線の上を2回叩いたとき地図のダブルタップ（＝拡大）になる。
            // 方位磁針（中身は UIKit）には掛けない——親の手振りと取り合わせない
            .contentShape(Rectangle())
            .onTapGesture {}
        }
    }

    /// 拡大・縮小の帯の中の線の左右の余白（板 10）
    nonisolated static let controlDividerInset: CGFloat = 10

    /// **いま見えている枠から数える。** `camera` は `.automatic` のことも
    /// あるので読めない——見えている枠は `onMapCameraChange` が控えている。
    /// 続けて押したときは `ZoomChain` が前に頼んだ枠を土台にする。
    ///
    /// **丸ごと押せるようにする（`contentShape`）。** `.plain` のボタンは
    /// 描いた所しか当たらないので、以前は**記号の線だけ**が押せた——
    /// −は横棒1本ぶんの高さしか無く、外れた指は下の地図に届いていた
    /// （owner の「押すと少し変」・2026-09-25）。
    /// 現在地のボタンと同じ丸にして、1つずつ離して置く
    private func zoomButton(systemImage: String, factor: Double, label: String) -> some View {
        Button {
            move(to: zoomChain.step(from: model.visibleFrame, by: factor))
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: WebTheme.toolbarIconSize, weight: .regular))
                .foregroundStyle(WebTheme.foreground)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                // 地はガラスの帯（`mapControls`）。押せるのは 44 の四角ぜんぶ
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// 地図の下の行きたい場所と旅行プランの札を出すか: どちらかが1つ以上あり、ピンの札が出ていないとき
    private var showsWishlistLink: Bool {
        MapWishlistLink.shows(wishCount: wishlist.spotIds.count, hasPlans: hasTripPlans, cardShown: shownCard != nil)
    }

    /// 行きたい場所と旅行プランの札（板 18b・`MapWishlistBar`）。行き先はここで作る
    /// （地図の写真の値 `photosKnown` を渡す所を地図の本体に残す・`MapPhotosKnownTests`）
    private var wishlistBar: some View {
        MapWishlistBar(wishCount: wishlist.spotIds.count, plans: tripPlans) { tab in
            wishSheet = tab
        }
    }

    /// 近くの写真へ。**現在地は端末の中だけ**（送らない・残さない）
    private var nearbyButton: some View {
        Button {
            showNearby = true
        } label: {
            Label(L("近くの写真", "Photos near me"), systemImage: "location.magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                // 押せる高さ 44pt。隣の範囲の札（`areaControl`）と同じ作りにして高さをそろえる
                // （以前は上下 10 の余白で約38pt）
                .frame(minHeight: WebTheme.minTapTarget)
                .background(WebTheme.accentBackground, in: Capsule())
                .foregroundStyle(WebTheme.accentText)
        }
        .buttonStyle(.plain)
        // 近くの写真の画面写真（2026-11-12・`testCapturesNearbyPhotos`）
        .accessibilityIdentifier("map.nearby")
    }

    /// 現在地。押すたびに**普通の地図アプリと同じ3段**で切り替わる:
    ///
    ///     location                 → 現在地へ寄せて、自分を追う
    ///     location.fill（追っている）→ 向いている方向に地図を回す
    ///     location.north.line.fill → 回すのをやめる（追うのは続ける）
    ///
    /// 指で地図を動かすと MapKit が追うのをやめ、最初の段に戻る。
    /// 位置は**保存も送信もしない**（地図に描くだけ）
    private var locateButton: some View {
        Button {
            zoomChain.reset()
            // 控えは元の控えを引き継ぐ（押すたびに入れ子を深くしない）
            let fallback = camera.fallbackPosition ?? camera
            if camera.followsUserHeading {
                camera = .userLocation(fallback: fallback)
            } else if camera.followsUserLocation {
                camera = .userLocation(followsHeading: true, fallback: fallback)
            } else {
                location.locate()
            }
        } label: {
            Image(systemName: locateSymbol)
                .font(.system(size: WebTheme.toolbarIconSize, weight: .regular))
                .foregroundStyle(WebTheme.foreground)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                // 地はガラスの丸（`mapControls`）
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(locateLabel)
    }

    private var locateSymbol: String {
        if camera.followsUserHeading { return "location.north.line.fill" }
        if camera.followsUserLocation { return "location.fill" }
        return "location"
    }

    private var locateLabel: String {
        if camera.followsUserHeading { return L("向きに合わせるのをやめる", "Stop following heading") }
        if camera.followsUserLocation { return L("向いている方向に合わせる", "Follow my heading") }
        return L("現在地へ", "Go to my location")
    }

    /// 押したピンの札（2026-12-28 の板 MapPinCard）:
    ///
    ///     ┌──┐ 日本・宮城県
    ///     │📷│ この周辺の写真 12枚
    ///     └──┘ □ □ +9
    ///     [ 12枚の写真を見る ] [ 撮影地の詳細 ]（名前のある地点だけ）
    ///
    /// 左の写真を押すと、その写真が開く。1枚だけのピンは上の段の全部が押せて、一覧のボタンは置かない（2026-12-30）
    private func pinCard(_ pin: MapPin) -> some View {
        // **撮影地を地点として引く。** 名前の無いピンには出さない。
        // 1枚だけの地点も出さない——その写真の個別ページと中身が同じになる
        let spotPlace: DerivedSpot.Place? = {
            guard pin.hasPlaceName else { return nil }
            return DerivedSpot.openable(pin.title, in: model.photos)
        }()
        // 2026-11-16 判断（使い勝手の見直し A7）: 右上の × はやめ、地図を押せば閉じる（`MapCardDismiss`）
        return VStack(alignment: .leading, spacing: JPSpace.m) {
            pinCardHead(pin).viewTypeBoundary()
            let openAll = PhotoMapViewModel.openAllLabel(pin.photos.count)
            // 主の操作は白の「12枚の写真を見る」1つ。並ばない字の大きさでは縦に積む
            if openAll != nil || spotPlace != nil {
                ActionTilesLayout(scale: 1) {
                    if let openAll {
                        Button {
                            listing = pin
                        } label: {
                            Self.cardButton(openAll, systemImage: "photo.on.rectangle", style: .primary)
                                .viewTypeBoundary()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("map.pinCard.all")
                    }
                    // **撮影地を地点として開く。** 台帳（`OfficialSpot`）は
                    // ここでは引かない——写真のピンは撮影地の文字列の話で、
                    // 台帳のスポットは自分のピン（`officialCard`）から開く。
                    // 名前の無いピン・1枚だけの地点には出さない
                    if let place = spotPlace {
                        NavigationLink {
                            SpotDetailView(spot: place, photos: model.photos)
                        } label: {
                            // 呼び名は写真の詳細と同じ「撮影地の詳細」。名前は札の上に出ているので繰り返さない（読み上げだけ名前を添える）
                            Self.cardButton(Labels.Common.placeDetails, systemImage: "mappin.and.ellipse", style: .outline)
                                .viewTypeBoundary()
                                .accessibilityLabel(L("\(place.label)の撮影地の詳細", "Place details for \(place.label)"))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .modifier(MapCardStyle())
        // 札を1つの入れ物にしてから名前を付ける（2026-11-16 Mac run 1419・1423 の画面の木: 入れ物でないと、札の名前が
        // 中のボタン全部に付き、`map.officialCard.wish` などの名前が消えていた）。カメラの部屋の札と同じ形
        .accessibilityElement(children: .contain)
        // 読み上げでは × の代わりに「閉じる」の操作（2本指でこする）で閉じる。入れ物にした後ろに付ける
        // （入れ物にする前に付けた run 1419 では、札の名前が中のボタンにも付いた）
        .accessibilityAction(.escape) { selected = nil }
        .accessibilityIdentifier("map.pinCard")
    }

    /// 札の上の段: 写真と、場所の名前と枚数。1枚だけのピンは段の全部がその写真への入口（右に矢印）。
    /// 何枚かあるピンは、左の写真がその写真、小さな見本が一覧への入口
    @ViewBuilder
    private func pinCardHead(_ pin: MapPin) -> some View {
        if pin.photos.count > 1 {
            HStack(alignment: .top, spacing: JPSpace.s) {
                Button { openFirstPhoto(of: pin) } label: { pinCardPhoto(pin).viewTypeBoundary() }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("この写真を開く", "Open this photo"))
                    .accessibilityIdentifier("map.pinCard.photo")
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    pinCardTitle(pin)
                    pinCardSamples(pin).viewTypeBoundary()
                }
                Spacer(minLength: 0)
            }
        } else {
            Button { openFirstPhoto(of: pin) } label: {
                HStack(spacing: JPSpace.s) {
                    pinCardPhoto(pin).viewTypeBoundary()
                    VStack(alignment: .leading, spacing: JPSpace.xxs) { pinCardTitle(pin) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.muted2)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
                .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("写真を開きます", "Opens the photo"))
            .accessibilityIdentifier("map.pinCard.photo")
        }
    }

    /// 札から開いた頁へ渡す公開写真（今の値。観光スポットの索引は開くときに一緒に渡す）
    private var pageInput: SpotPageInput { SpotPageInput(spots: [], photos: model.photos, photosKnown: model.photosKnown) }

    /// 札の写真（1枚目）を開く。大きく見るときは、同じピンの写真へ左右に送れる
    private func openFirstPhoto(of pin: MapPin) {
        guard let photo = pin.photos.first else { return }
        opened = .opening(.photo(LinkedPhoto(photo: photo, fromPublicFeed: true), context: pin.photos), over: opened, with: pageInput)
    }

    /// 札の観光スポットの頁を開く（写真、名前、下の「観光スポットを見る」のどれからも同じ）
    private func openOfficialSpot(_ spot: OfficialSpot) {
        opened = .opening(.spot(RequestedSpot(spot: spot, spots: model.officialSpots)), over: opened, with: pageInput)
    }

    /// 場所の名前と枚数
    @ViewBuilder
    private func pinCardTitle(_ pin: MapPin) -> some View {
        // 題は明朝（v2 の板 MapPlace の場所の名前）
        Text(pin.hasPlaceName ? LocationMatch.display(pin.title) : L("場所の名前なし", "No place name"))
            .font(JPFont.rowTitle)
            .foregroundStyle(WebTheme.foreground)
            .lineLimit(1)
        Text(PhotoMapViewModel.nearbyCountLabel(pin.photos.count))
            .font(.footnote)
            .foregroundStyle(WebTheme.muted2)
    }

    /// 札の左の写真（1枚目）
    private func pinCardPhoto(_ pin: MapPin) -> some View {
        DownsampledRemoteImage(url: pin.photos.first?.gridImageURL, contentMode: .fill,
                               aspectRatio: pin.photos.first?.aspectRatio.map { CGFloat($0) },
                               alignment: pin.photos.first?.gridAlignment ?? .center,
                               assumedRatioLimit: PhotoFrame.assumedRatioLimit)
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.field))
            // 枠からはみ出した所（切り取った写真の外）は押しを取らない
            .contentShape(Rectangle())
    }

    /// 何が写っているかの見本（モック3-3）。左の写真と同じ物を2度出さないよう**2枚目から2枚＋残りの数**。
    /// 押すと一覧へ（「12枚の写真を見る」と同じ行き先）
    private func pinCardSamples(_ pin: MapPin) -> some View {
        let samples = Self.pinSamples(pin.photos)
        return Button {
            listing = pin
        } label: {
            HStack(spacing: 4) {
                ForEach(samples.photos) { photo in
                    DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                           aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                           alignment: photo.gridAlignment,
                                           assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                        .frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                }
                if samples.more > 0 {
                    Text("+\(samples.more)")
                        .font(JPFont.number(JPTypeScale.caption, weight: .semibold))
                        .foregroundStyle(WebTheme.muted2)
                        .frame(width: 36, height: 36)
                        .background(WebTheme.raised, in: RoundedRectangle(cornerRadius: JPRadius.xs))
                }
            }
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        // 見本は 36pt のまま、押せる高さだけ 44pt。張り出し（上下 4pt）は並びの上で詰める
        .padding(.vertical, -(WebTheme.minTapTarget - 36) / 2)
        .buttonStyle(.plain)
        .accessibilityLabel(L("この撮影地の写真を見る", "See photos here"))
    }

    /// 見本に出す写真（2枚目から2枚）と、残りの数
    nonisolated static func pinSamples(_ photos: [Photo]) -> (photos: [Photo], more: Int) {
        let samples = Array(photos.dropFirst().prefix(2))
        return (samples, max(photos.count - 1 - samples.count, 0))
    }

    /// 札の下のボタンの顔（印と字。主は白の塗り、ほかは線。札はガラスの地なので真鍮は使わない・CLAUDE.md）
    private static func cardButton(_ title: String, systemImage: String, style: JPPillStyle, busy: Bool = false) -> some View {
        HStack(spacing: 6) {
            if busy {
                ProgressView().controlSize(.mini)
                    .tint(style == .primary ? WebTheme.accentText : WebTheme.foreground)
            } else {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
            }
            Text(title)
        }
        .font(JPFont.bodyEmphasis)
        .jpPillButton(style, height: cardButtonHeight)
    }

    /// 札のボタンの高さ。主（経路）と線（撮影スポットを見る・場所の詳細）が横に並ぶので 44 にそろえる
    /// （2026-10-14 判断: v2 は主 50・副 44 だが、地図の上の札は地図を広く残したい。板 MapPlace も 46）
    nonisolated static let cardButtonHeight: CGFloat = JPHeight.secondaryButton
    /// 押した観光スポット（台帳）の札（2026-12-28 の板 MapOfficialCard）:
    ///
    ///     ┌ 写真 ┐
    ///     写真: 作者 / ライセンス
    ///     ◎ 高屋神社
    ///       香川県 観音寺市
    ///     [ 行きたい ]  [ 経路 ]
    ///     観光スポットを見る            ›
    ///
    /// 写真と名前を押しても、観光スポットの頁が開く（2026-12-30）。
    /// 主の操作は「行きたい」1つ（白の塗り。観光スポットの頁と同じ）。入れたあとは線と塗りの旗。
    /// 「経路」はアプリの中の経路の画面（`SpotRouteView`）。**「公式」とは書かない**——
    /// 索引には運営が確かめていない行もあるので、その語を札に置く
    private func officialCard(_ pin: OfficialPins.Pin) -> some View {
        let spot = model.officialSpot(for: pin)
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            // **写真があれば札の頭に大きく**（ピンの丸 40pt だけでは何の場所か
            // 分からない・owner の指摘 2026-09-26）。
            // **出典は写真と必ず一緒に**（CC BY・CC BY-SA の条件）。写真のすぐ下に、札の幅いっぱいを使って出す
            // 押すと作者は出典のページへ・ライセンスは文面へ（`SpotImageCredit`）
            if let photo = pin.photo {
                VStack(alignment: .leading, spacing: 6) {
                    // 押せるのは写真の枠の中だけ（すぐ下の出典のリンクに重ねない）。読み上げでは名前と下の行から開ける
                    Button { if let spot { openOfficialSpot(spot) } } label: {
                        Color.clear
                            .frame(height: Self.officialPhotoHeight)
                            .overlay(RemoteImage(url: photo.url))
                            .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                            .contentShape(Rectangle())
                            .viewTypeBoundary()
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                    SpotImageCredit(photo: photo)
                        .font(.caption)
                        .foregroundStyle(WebTheme.muted2)
                        .lineLimit(1)
                        // 長い作者名で**ライセンスを消さない**（末尾から切ると
                        // 「/ CC BY-SA」がまるごと落ちる）。作者の中ほどを削る
                        .truncationMode(.middle)
                }
            }
            Button { if let spot { openOfficialSpot(spot) } } label: { officialCardName(pin).viewTypeBoundary() }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map.officialCard.name")
            // 写真の無い観光スポット（札 #710 の案7）: お願いする一言と「最初の1枚を投稿する」。
            // 押す回数 札 → 観光スポットの頁 → 下まで送る → 投稿（約4）→ 札のボタン → 投稿（2）。
            // 写真の数を読めていて0のときだけ（`FirstPhoto.announces`）。札はガラスの地なので白（真鍮は黒地の上だけ）
            if let spot,
               FirstPhoto.announces(photosKnown: model.photosKnown,
                                    count: FirstPhoto.count(spotId: pin.spotId, in: model.photos, links: model.photoLinks)) {
                Text(FirstPhoto.emptyTitle + "。" + FirstPhoto.emptyMessage)
                    .font(.footnote)
                    .foregroundStyle(WebTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("map.officialCard.firstNote")
                Button {
                    var target = UploadSpotTarget(spot)
                    target.announcesFirst = true
                    firstPost = TripStopPostTarget(spot: target)
                } label: {
                    Self.cardButton(FirstPhoto.postLabel, systemImage: "camera", style: .outline).viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map.officialCard.firstPost")
            }

            // 2026-12-28（板 MapOfficialCard）: 「行きたい」と「経路」を同じ幅で並べ、「観光スポットを見る」はその下の1行に。
            // 前は3つを1段に並べていて、字が小さく狭く、どれを押すかも同じ強さだった。押す回数は変わらない
            ActionTilesLayout(scale: 1) {
                let wishKey = SavedSpotKey.official(pin.slug)
                let wanted = wishlist.contains(wishKey)
                Button {
                    Task { await toggleWish(pin) }
                } label: {
                    // 行きたい＝旗（2026-11-14 判断・#593。いいねのハートと紛れないよう旗にそろえる）
                    Self.cardButton(SpotDetailParts.wishActionTitle, systemImage: wanted ? "flag.fill" : "flag",
                                    style: wanted ? .outline : .primary, busy: wishlist.isSending(wishKey))
                        .viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .disabled(wishlist.isSending(wishKey))
                .accessibilityValue(wanted ? L("行きたい場所に入っています", "Saved") : "")
                .accessibilityAddTraits(wanted ? .isSelected : [])
                .accessibilityIdentifier("map.officialCard.wish")
                // **地点の札の「経路」と同じ画面**（`SpotRouteView`）。同じ語で行き先を割らない
                Button {
                    route = spot.flatMap { SpotRouteRequest(spot: $0) }
                        ?? SpotRouteRequest(SpotRoute.Target(name: pin.name, coords: pin.coords, slug: pin.slug))
                } label: {
                    Self.cardButton(L("経路", "Directions"), systemImage: "arrow.triangle.turn.up.right.diamond", style: .outline)
                        .viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map.officialCard.directions")
            }
            if let spot {
                Button { openOfficialSpot(spot) } label: {
                    HStack(spacing: JPSpace.xs) {
                        Text(L("観光スポットを見る", "See photo spot"))
                            .font(JPFont.bodyEmphasis)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.muted2)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(WebTheme.foreground)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .overlay(alignment: .top) {
                        Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                    }
                    .contentShape(Rectangle())
                    .viewTypeBoundary()
                }
                .buttonStyle(.plain)
                // 行の当たり（44）の下の余りぶん、札の下の余白を詰める
                .padding(.bottom, -JPSpace.xs)
                .accessibilityIdentifier("map.officialCard.open")
            }
        }
        .modifier(MapCardStyle())
        // 札が出ている間、知らせ（「行きたい」に追加しました）を札の上に出す。札の「行きたい」を覆うと、もう一度押しても
        // 知らせを閉じるだけで戻せなかった（run 1604・1608・`ToastCenter.keepClearAbove`）
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) { top in
            toasts.keepClearAbove = top
        }
        .onDisappear { toasts.keepClearAbove = nil }
        // 札を1つの入れ物にしてから名前を付ける（2026-11-16 Mac run 1419・1423 の画面の木: 入れ物でないと、札の名前が
        // 中のボタン全部に付き、`map.officialCard.wish` などの名前が消えていた）。カメラの部屋の札と同じ形
        .accessibilityElement(children: .contain)
        // 読み上げでは × の代わりに「閉じる」の操作（2本指でこする）で閉じる。入れ物にした後ろに付ける
        // （入れ物にする前に付けた run 1419 では、札の名前が中のボタンにも付いた）
        .accessibilityAction(.escape) { selectedOfficial = nil }
        .accessibilityIdentifier("map.officialCard")
    }

    /// 観光スポットの札の印と名前と地域（押すと頁が開く）
    private func officialCardName(_ pin: OfficialPins.Pin) -> some View {
        HStack(alignment: .top, spacing: JPSpace.s) {
            officialMarker(pin)
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                // 眉ラベル（v2 の板 MapPlace「PHOTO SPOT」）。**札はガラス（地図が透ける）なので白**——
                // 真鍮は黒地の上だけ（CLAUDE.md）。下書きなら「下書き・未確認」
                Text(eyebrow: SpotScreen.eyebrow(review: pin.isDraft))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.muted)
                // 題は明朝（板 MapPlace）
                Text(pin.name)
                    .font(JPFont.cardTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: JPSpace.xs) {
                    if let region = pin.regionLabel {
                        Text(region)
                            .font(.footnote)
                            .foregroundStyle(WebTheme.muted2)
                            .lineLimit(1)
                    }
                    if pin.isDraft {
                        Text(L("下書き", "Draft"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WebTheme.muted2)
                            .webChip()
                    }
                }
            }
            Spacer()
            // 2026-11-16 判断（使い勝手の見直し A7）: 右上の × はやめ、地図を押せば閉じる（`MapCardDismiss`）
        }
        .frame(minHeight: WebTheme.minTapTarget)
        .contentShape(Rectangle())
    }

    /// 観光スポットの札の写真の高さ。ふだんの字の大きさで、写真のある札の背が3つを1段に並べていた前の形を超えない値
    /// （前: 写真 150・段の間 12・ボタン1段。いま: 写真 112・段の間 8・ボタンと行の2段。板 MapOfficialCard は 128）。
    /// 写真の無い札は、行が1段増えたぶん前より高い
    nonisolated static let officialPhotoHeight: CGFloat = 112

    /// 札の「行きたい」。ログイン中はサーバーへ送り、送れなければ戻して知らせる（`WishlistSync`・撮影スポットの画面と同じ）。
    /// 入れたときは、みんなの「行きたい」にも数える（下書きのスポットは数えない・`OfficialSpotView` と同じ）
    private func toggleWish(_ pin: OfficialPins.Pin) async {
        let key = SavedSpotKey.official(pin.slug)
        let outcome = await WishlistSync.toggle(key, store: wishlist, service: environment.savedSpots)
        WishlistSync.tell(outcome, key: key, store: wishlist, service: environment.savedSpots,
                          toasts: toasts, tabMoves: tabMovesReachable)
        if SpotWants.counts(outcome), !pin.isDraft {
            SpotWantSender.want(pin.slug, service: environment.spotWants)
            SpotWantSender.flush(service: environment.spotWants)
        }
    }

    /// 押した地点の札（デザイン 04b）:
    ///
    ///     金沢21世紀美術館                         ✕
    ///     [ 経路 ]  [ 場所の詳細 ]
    ///     この付近で撮られた写真 12枚     スポットを見る
    ///     ┌──┐┌──┐┌──┐┌──┐ →
    ///
    /// 「経路」「場所の詳細」は Apple の地点情報（MKMapItem）が引けてから押せる。
    /// 写真は**手元の写真から数えたもの**（`PlacePhotos`）。
    private func placeCard(_ place: ChosenPlace) -> some View {
        let photos = PlacePhotos.photos(model.photos, name: place.name, at: place.coords)
        // **名前がそのまま撮影地になっている地点だけ**スポットとして開く。
        // 付近の写真の撮影地から当て推量で選ばない
        let spot = DerivedSpot.openable(place.name, in: model.photos)
        return VStack(alignment: .leading, spacing: JPSpace.s) {
            HStack(alignment: .top, spacing: JPSpace.s) {
                // 題は明朝（v2 の板 MapPlace）
                Text(place.name)
                    .font(JPFont.cardTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                Spacer()
                // 2026-11-16 判断（A7・確かめ役の指摘）: ほかの2つの札とそろえて × をやめ、地図を押せば閉じる（`MapCardDismiss`）
            }

            placeInfo(place)

            HStack(spacing: JPSpace.xs) {
                Button {
                    // Apple の地点が分かっているので、名前で探し直さない
                    route = place.mapItem.map {
                        SpotRouteRequest(SpotRoute.Target(name: place.name, coords: place.coords),
                                         found: SpotDirections.Found(item: $0))
                    }
                } label: {
                    // 白の主ボタン＋線の副ボタン（撮影スポットの札と同じ形・`cardButtonHeight`）
                    Label(L("経路", "Directions"), systemImage: "arrow.triangle.turn.up.right.diamond")
                        .font(JPFont.bodyEmphasis)
                        .jpPillButton(.primary, height: Self.cardButtonHeight)
                }
                .buttonStyle(.plain)
                .disabled(place.mapItem == nil)
                Button {
                    placeDetail = place.detailItem
                } label: {
                    Label(L("場所の詳細", "Details"), systemImage: "info.circle")
                        .jpPillButton(.outline, height: Self.cardButtonHeight)
                }
                .buttonStyle(.plain)
                // 座標だけの地点では出さない（中身の無い詳細カードになる）
                .disabled(place.detailItem == nil)
                .opacity(place.detailItem == nil ? 0.5 : 1)
            }
            .opacity(place.isLoading ? 0.5 : 1)

            placePhotos(photos, spot: spot)
        }
        .modifier(MapCardStyle())
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { chosenPlace = nil }
        .accessibilityIdentifier("map.placeCard")
    }

    /// 地点の中身（住所・電話・Web）。**引けたものだけ出す**。
    ///
    /// 以前は名前しか出ず、中身は「場所の詳細」を開かないと見えなかった。
    /// その詳細も地点情報が引けないと押せないままで、owner には
    /// 「押しても中身が見えない」と映った（2026-09-25）
    @ViewBuilder
    private func placeInfo(_ place: ChosenPlace) -> some View {
        switch place.lookup {
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text(L("場所の情報を読み込んでいます", "Loading place info"))
                    .font(.footnote)
                    .foregroundStyle(WebTheme.muted2)
            }
        case .coordinateOnly:
            // 2026-10-11 判断: 「この場所」は呼び名の決まり（CLAUDE.md）で使わない。地図で押した所の話なので言わずに済む
            Text(L("Apple のマップに詳しい情報がありませんでした。経路は出せます。",
                   "Apple Maps has no details for this place. Directions still work."))
                .font(.footnote)
                .foregroundStyle(WebTheme.muted2)
                .fixedSize(horizontal: false, vertical: true)
        case .found(let item):
            VStack(alignment: .leading, spacing: 6) {
                if let address = item.placemark.title, !address.isEmpty {
                    Label(address, systemImage: "mappin.and.ellipse")
                        .font(.footnote)
                        .foregroundStyle(WebTheme.muted2)
                        .lineLimit(2)
                }
                HStack(spacing: 16) {
                    if let phone = item.phoneNumber, !phone.isEmpty,
                       let tel = URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }) {
                        Link(destination: tel) {
                            Label(phone, systemImage: "phone")
                                .font(.footnote)
                                .frame(minHeight: WebTheme.minTapTarget)
                        }
                    }
                    if let site = item.url {
                        Link(destination: site) {
                            Label(L("Webサイト", "Website"), systemImage: "safari")
                                .font(.footnote)
                                .frame(minHeight: WebTheme.minTapTarget)
                        }
                    }
                }
                .foregroundStyle(WebTheme.foreground)
            }
        }
    }

    /// 札の写真の段。**「読めていない」と「無い」を分ける**（`NearbyPhotosSheet` と同じ）
    @ViewBuilder
    private func placePhotos(_ photos: [Photo], spot: DerivedSpot.Place?) -> some View {
        if !model.loaded {
            // 写真1枚分の灰色の面（回る輪は出さない・2026-12-23 判断・札 #1055）
            RoundedRectangle(cornerRadius: JPRadius.field)
                .fill(WebTheme.surface)
                .frame(width: Self.placePhotoSize, height: Self.placePhotoSize)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement()
                .accessibilityLabel(L("読み込み中", "Loading"))
        } else if photos.isEmpty, model.loadFailed, model.photos.isEmpty {
            // 🔴 **読めなかったのに「まだありません」と言わない**（投稿を勧めていた）
            HStack(spacing: 8) {
                Text(Self.loadFailedText)
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.muted2)
                Spacer(minLength: 0)
                // 地図が透けるガラスの札の中。線だけの 44 では見えにくく、隣の字が折り返すので小さい札（2026-10-14）
                RetryButton(isBusy: model.isLoading, compact: true) { retryLoad() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if photos.isEmpty {
            HStack(spacing: 8) {
                Text(L("この付近の写真はまだありません", "No photos near here yet"))
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.muted2)
                Spacer(minLength: 8)
                Button(action: onPost) {
                    Text(L("写真を投稿する", "Post a photo"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // v2 の板 MapPlace: 13 の灰の見出しに、数だけ白の等幅数字
                    Text(L("この付近で撮られた写真", "Photos taken near here"))
                        .font(.footnote)
                        .foregroundStyle(WebTheme.muted2)
                    Text(PhotoMapViewModel.photoCountLabel(photos.count))
                        .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                        .foregroundStyle(WebTheme.foreground)
                    Spacer(minLength: 8)
                    if let spot {
                        NavigationLink {
                            SpotDetailView(spot: spot, photos: model.photos)
                        } label: {
                            Text(L("撮影地の詳細", "Place details"))
                                .font(.subheadline)
                                .foregroundStyle(WebTheme.muted2)
                                .frame(minHeight: WebTheme.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                // v2 の板 MapPlace: 正方形の写真をすき間 2 で並べ、外枠だけ角 12。
                // 板は 4 列の格子だが、5 枚目より先を見られなくしないよう横に送る（2026-10-14 判断）
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Self.photoStripSpacing) {
                        ForEach(photos) { photo in
                            NavigationLink {
                                PhotoDetailView(photo: photo, context: photos)
                            } label: {
                                DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                                aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                                alignment: photo.gridAlignment,
                                                assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                                    .frame(width: Self.placePhotoSize, height: Self.placePhotoSize)
                                    .clipped()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L("写真を開く", "Open photo"))
                        }
                    }
                }
                .frame(height: Self.placePhotoSize)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.field))
            }
        }
    }

    /// 札の写真の列（正方形・すき間 2・板 MapPlace の 4 列の格子の 1 枚ぶん）
    nonisolated static let placePhotoSize: CGFloat = 76
    nonisolated static let photoStripSpacing: CGFloat = 2


    // MARK: - カメラ

    /// 人が替わったので読み直す。**札はすぐ下げる**——ここに来るのは地図が
    /// 画面に出ている（札の先へ進んでいない）ときだけで、読み込みを待つ間に
    /// 前の人あての写真を次の人に見せない
    private func reloadForNewUser() {
        loadedUserRevision = hidden.userRevision
        selected = nil
        Task {
            // 集合を自分で渡してから読む（`GalleryView.reloadHidden` と同じ理由）
            await environment.gallery.setHidden(hidden.snapshot)
            await model.load(environment: environment)
            // 読んでいる間に押した札・開いた一覧も、前の人の写しなので差し替える。
            // 一覧のシートを出している間もここを通る（シートでは `onDisappear` が
            // 来ない）ので、シートの中で開いている詳細は、その写真が次の人の一覧に
            // 無ければ閉じ、ピン（座標）ごと無ければシートごと閉じる——前の人あての
            // 写真を見せ続けない向きに倒している
            refreshSelected()
            dropHidden()
        }
    }

    /// 前に取った現在地が古いか、前の1回が取れずに終わっていれば、許可済みのときだけ静かに取り直す（尋ねない・地図は動かさない）。
    ///
    /// 2026-12-26 判断: 前は開いた最初の1回だけだったので、朝に開いたまま別の町へ行くと、行きたい場所の
    /// 「現在地から近い順」が前の町からの順になる。現在地で並べているシートを見ている間は取り直さない（行が動く）
    private func refreshHere() {
        guard SavedSpotsNearest.needsRefresh(takenAt: hereFix?.takenAt, state: location.state, now: Date()),
              !showList, !showNearby else { return }
        location.relocateIfAllowed()
        // 許可が無くなっていれば何も始まらない
        refreshingHere = location.state == .locating && !location.requestedByUser
    }

    private func setHere(_ fix: SavedSpotsNearest.Fix, quiet: Bool) {
        if quiet {
            noneNearbyBanner.relocatedQuietly(wasNoneNearby: here.map { NearbyPhotos.noneNearby(model.photos, here: $0) } ?? false,
                                              followsLocation: camera.followsUserLocation)
        }
        heldHere = nil
        hereFix = fix
    }

    /// 「近くの写真」か「リストで見る」を閉じた
    private func hereSheetClosed() {
        if needsDrop { dropHidden() }
        if let heldHere { setHere(heldHere, quiet: true) }
        refreshHere()
    }

    /// 現在地を取っている最中か。取れた値が `here` に入る前の一瞬（知らせは次の描き直しで来る）も「最中」に数える
    private var findingHere: Bool {
        switch location.state {
        case .locating: return true
        case .located: return here == nil || refreshingHere
        case .idle, .asking, .denied, .failed: return false
        }
    }

    /// 選んでいた札を、読み直したピンに差し替える（札は押した時点の写しなので、
    /// そのままだと前の人あての写真を持ち続ける）。ピンが消えていれば下げる
    private func refreshSelected() {
        selected = PhotoMapViewModel.refreshed(selected, in: model.pins)
        if listing != nil { listing = PhotoMapViewModel.refreshed(listing, in: model.pins) }
    }

    /// 前面が確定したときだけ、ピンの落下と探すから来た語を受ける
    private func landMapFront() {
        isOnScreen = true
        refreshHere()
        tabRouter.mapRootOnScreen = true
        if needsDrop { dropHidden() }
        applyPendingQuery()
    }

    /// 手元のピンからブロック／通報したぶんを落とす。選んでいた札が
    /// 落ちた写真を持っていたら下げる（札は押した時点のピンの写しを持つ）
    private func dropHidden() {
        needsDrop = false
        model.drop(hiddenBy: hidden)
        if let pin = selected, hidden.visible(pin.photos).count != pin.photos.count {
            selected = nil
        }
    }

    // MARK: - 見頃の前線

    /// いま出している前線（選んだ種類、無ければいちばん写真の多い種類）
    private var seasonFrontNow: SeasonFront.Front? {
        if let seasonKind, let front = model.seasonFront.front(seasonKind) { return front }
        return model.seasonFront.fronts.first
    }

    /// 地図に置く所（その週か、その前3週までに写真のあった所）。前線を出していない間は空
    private var seasonPlaces: [SeasonFront.Place] {
        guard seasonOn, let front = seasonFrontNow else { return [] }
        return front.places.filter { SeasonFront.strength($0, at: seasonWeek) > 0 }
    }

    /// その週の先頭（いちばん写真の多い所）
    private var seasonHead: SeasonFront.Place? {
        guard seasonOn else { return nil }
        return seasonFrontNow?.head(at: seasonWeek)
    }

    /// 入口の丸。開くときは今週から、札とチップの段は閉じて前線へ寄せる。閉じたら地図はそのまま（見ていた所に残る）
    private func toggleSeasonFront() {
        let opening = !seasonOn
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            seasonOn = opening
            if opening {
                showsCategories = false
                selected = nil
                selectedOfficial = nil
                chosenPlace = nil
                seasonWeek = SeasonFront.thisWeek
            }
        }
        if opening { frameSeasonFront() }
    }

    /// 前線の収まる所へ寄せる（写真がまだ無ければ動かさない）
    private func frameSeasonFront() {
        guard let front = seasonFrontNow else { return }
        frame(SeasonFront.frame(front, week: seasonWeek))
    }

    /// 前線の1か所の、その週の写真を一覧で開く（写真のピンの一覧と同じシート）
    private func openSeasonPlace(_ place: SeasonFront.Place, week: Int) {
        guard place.photosByWeek.indices.contains(week), !place.photosByWeek[week].isEmpty else { return }
        listing = MapPin(id: "season.\(place.id).\(week)",
                         coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                         title: place.name ?? SeasonFrontCard.unnamedPlace,
                         photos: place.photosByWeek[week])
    }

    /// 地図をその枠へ寄せる。nil なら動かさない（既定に戻して地球儀にしない）
    ///
    /// ＋−の続け押しの控え（`ZoomChain`）は忘れる——ボタン以外で動いた
    private func frame(_ frame: MapFraming.Frame?) {
        zoomChain.reset()
        move(to: frame)
    }

    /// 枠へ動かすだけ（＋−から。続け押しの控えは残す）
    private func move(to frame: MapFraming.Frame?) {
        guard let frame else { return }
        camera = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: frame.latitude, longitude: frame.longitude),
            span: MKCoordinateSpan(latitudeDelta: frame.latitudeSpan,
                                   longitudeDelta: frame.longitudeSpan)
        ))
    }
}

struct MapPin: Identifiable, Equatable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let title: String
    let photos: [Photo]

    /// 撮影地の文字列を持つか。無いピンの `title` は仮の語（「撮影地」）で、
    /// 札や一覧のシートではそれを場所の名前として出さない
    var hasPlaceName: Bool {
        photos.contains { !($0.location ?? "").isEmpty }
    }

    static func == (lhs: MapPin, rhs: MapPin) -> Bool { lhs.id == rhs.id }

    /// 同じ座標の写真をまとめる。丸めてあるので、そのまま文字列にして鍵にできる。
    static func group(_ photos: [Photo]) -> [MapPin] {
        var buckets: [String: [Photo]] = [:]
        for photo in photos {
            guard let coords = photo.coords else { continue }
            let key = "\(coords.lat),\(coords.lng)"
            buckets[key, default: []].append(photo)
        }
        return buckets.compactMap { key, photos in
            guard let coords = photos.first?.coords else { return nil }
            let title = photos.first(where: { !($0.location ?? "").isEmpty })?.location ?? L("撮影地", "Place")
            return MapPin(
                id: key,
                coordinate: CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng),
                title: title,
                photos: photos
            )
        }
        .sorted { $0.id < $1.id }
    }
}

/// 地図の上の札（ピン・撮影スポット・地点）。**v2（2026-10-14）**: 角 24（板 MapPlace のシートの角）・
/// 内側 16・地は `jpGlass`（黒 55% ＋ぼかし）。
///
/// 2026-10-14 判断: 板 MapPlace は黒地のシートだが、ここは地図の上に浮かぶ札のまま**ガラス**にした。
/// owner の決まり「地図の札の電話・Webサイトのリンクは白（ガラス越しに地図が透ける地）」が
/// この地を前提にしているため。だから札の中に真鍮は置かない（眉ラベルも白）
struct MapCardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(JPSpace.m)
            .jpGlass(in: RoundedRectangle(cornerRadius: JPRadius.xl), border: 0.12)
    }
}

/// 地図の読み込み中の骨格（2026-11-12 判断・デザインの案 第2章「画面の状態とそろえ」）。
///
/// 写真のピンと同じ 44・角 12 の灰の札を、地図の上に散らして置く（位置は板の模型の 390×844 の座標の比）。
/// **0.3 秒より早く読めたら出さない**（`JPLoadingState.revealDelay`）。押せない・読み上げは「読み込み中」1つ
struct MapPinSkeleton: View {

    /// 札の中心の位置（画面の幅・高さに対する比）
    nonisolated static let spots: [(x: CGFloat, y: CGFloat)] = [
        (270.0 / 390, 322.0 / 844), (294.0 / 390, 228.0 / 844), (142.0 / 390, 542.0 / 844),
        (322.0 / 390, 622.0 / 844), (92.0 / 390, 442.0 / 844), (222.0 / 390, 492.0 / 844),
    ]
    /// 札の大きさ・角（写真のピンと同じ）
    nonisolated static let size: CGFloat = 44
    nonisolated static let corner: CGFloat = 12

    @State private var revealed = false

    var body: some View {
        GeometryReader { proxy in
            if revealed {
                ForEach(Array(Self.spots.enumerated()), id: \.offset) { _, spot in
                    RoundedRectangle(cornerRadius: Self.corner)
                        .fill(WebTheme.surface7)
                        .frame(width: Self.size, height: Self.size)
                        .position(x: proxy.size.width * spot.x, y: proxy.size.height * spot.y)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
        .accessibilityIdentifier("map.loadingPins")
        .task {
            try? await Task.sleep(for: JPLoadingState.revealDelay)
            revealed = true
        }
    }
}

/// 地図の下の「行きたい場所」の口（2026-11-12・案 第10章。2026-12-20 に板 18b の2つの口 `MapWishlistBar` にした）。
/// 出す決まりと文（試験で見る）
enum MapWishlistLink {
    /// 行きたい場所も旅行プランも無いときは出さない（2026-12-28 判断・札 #874 の1。前は行きたい場所が無いと、旅行プランがあっても出なかった）
    static func shows(wishCount: Int, hasPlans: Bool, cardShown: Bool) -> Bool {
        (wishCount > 0 || hasPlans) && !cardShown
    }

    /// 旅行プランの件数を読むか。`knownNone` は、1つも無いと少し前に読めている（`TripPlanMemory.knowsNone`）
    static func readsPlans(hasWishes: Bool, hasPlans: Bool, knownNone: Bool) -> Bool {
        hasWishes || hasPlans || !knownNone
    }

    /// 左の口の字（板 18b「行きたい場所 12」）
    static func title(count: Int) -> String {
        L("行きたい場所 \(count)", "Wishlist \(count)")
    }

    /// 旅行プランの側の題（シートの切り替えと、行きたい場所が無いときの札）
    static func planTitle(count: Int) -> String {
        L("旅行プラン \(count)", "Trip plans \(count)")
    }

    static func wishAccessibility(count: Int) -> String {
        L("行きたい場所 \(count)か所", "Wishlist, \(Plural.count(count, "place"))")
    }

    /// 旅行プランの件数の出し方。**読めたときだけ数**（読めなかった人に「0」と言い切らない）
    enum PlanCount: Equatable {
        case loading
        case known(Int)
        case failed
    }

    static func planCount(status: TripPlansModel.Status, count: Int) -> PlanCount {
        switch status {
        case .loading: return .loading
        case .loaded: return .known(count)
        case .failed: return .failed
        }
    }

    /// 右の口の数。読んでいる間は骨組みの元（同じ幅の「0」を伏せて描く）、読めなかったら「—」
    static func planCountText(_ count: PlanCount) -> String {
        switch count {
        case .loading: return "0"
        case .known(let n): return "\(n)"
        case .failed: return "—"
        }
    }

    static func planAccessibility(_ count: PlanCount) -> String {
        switch count {
        case .known(let n): return L("旅行プラン \(n)件", "Trip plans, \(n)")
        case .loading: return L("旅行プラン、読み込み中", "Trip plans, loading")
        case .failed: return L("旅行プラン", "Trip plans")
        }
    }

    /// 2つの口の間の線の高さ（板 18b）
    static let dividerHeight: CGFloat = 18
    /// 件数を読んでいる間の骨組みの棒の高さ
    static let skeletonHeight: CGFloat = 10
}

/// 地図の写真の印の絵（地図タブの印と束、マイページの地図。2026-12-13・軽量化）。
///
/// 前は `RemoteImage`（`AsyncImage`）で、展開した絵を控えなかった。地図を動かして束の組みが変わると印が作り直され、
/// そのたびに通信の控えから読み直して展開し直し、読み込み中の輪が一瞬出ていた。小さい版（`thumbSm`）の無い写真は
/// 原寸（1920px・展開して約 11MB）を縮めずに展開していた。縮めて展開した絵を URL ごとに控える部品で読む。
/// 地の色、読み込み中の輪、失敗の記号、自動の1回の読み直し、0.15 秒の淡い出は同じ
struct PhotoPinImage: View {
    let photo: Photo?

    var body: some View {
        DownsampledRemoteImage(url: photo?.pinImageURL, contentMode: .fill,
                               aspectRatio: photo?.aspectRatio.map { CGFloat($0) },
                               alignment: photo?.gridAlignment ?? .center,
                               assumedRatioLimit: PhotoFrame.assumedRatioLimit,
                               appearAnimation: .easeOut(duration: 0.15))
    }
}

extension PhotoMapView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = PhotoMapView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("mapPage", D.type { (v: V) in v.mapPage }),
            ("mapEvents", D.type { (v: V) in v.mapEvents }),
            ("searchField", D.type { (v: V) in v.searchField }),
            ("chosenCategoryChip", D.type { (v: V, a: String) in v.chosenCategoryChip(a) }),
            ("chosenWithoutPhotosChip", D.type { (v: V) in v.chosenWithoutPhotosChip }),
            ("chosenChip", D.type { (v: V, a: String, b: String, c: @escaping () -> Void) in v.chosenChip(a, identifier: b, action: c) }),
            ("filterButton", D.type { (v: V) in v.filterButton }),
            ("categoryChips", D.type { (v: V) in v.categoryChips }),
            ("chip", D.type { (v: V, a: String, b: Bool, c: @escaping () -> Void) in v.chip(a, selected: b, action: c) }),
            ("listButton", D.type { (v: V) in v.listButton }),
            ("topControls", D.type { (v: V) in v.topControls }),
            ("mapSurface", D.type { (v: V) in v.mapSurface }),
            ("mapLayers", D.type { (v: V, a: CGFloat) in v.mapLayers(topInset: a) }),
            ("mapArea", D.type { (v: V, a: CGFloat) in v.mapArea(topInset: a) }),
            ("bottomControls", D.type { (v: V) in v.bottomControls }),
            ("bottomLeading", D.type { (v: V) in v.bottomLeading }),
            ("mapCanvas", D.type { (v: V) in v.mapCanvas }),
            ("officialMarker", D.type { (v: V, a: OfficialPins.Pin) in v.officialMarker(a) }),
            ("statusLine", D.type { (v: V) in v.statusLine }),
            ("mapBand", D.type { (v: V, a: JPStateBand) in v.mapBand(a) }),
            ("locationBand", D.type { (v: V, a: CurrentLocation.Note) in v.locationBand(a) }),
            ("areaControl", D.type { (v: V) in v.areaControl }),
            ("mapControls", D.type { (v: V) in v.mapControls }),
            ("zoomButton", D.type { (v: V, a: String, b: Double, c: String) in v.zoomButton(systemImage: a, factor: b, label: c) }),
            ("wishlistBar", D.type { (v: V) in v.wishlistBar }),
            ("nearbyButton", D.type { (v: V) in v.nearbyButton }),
            ("locateButton", D.type { (v: V) in v.locateButton }),
            ("pinCardHead", D.type { (v: V, a: MapPin) in v.pinCardHead(a) }),
            ("officialCardName", D.type { (v: V, a: OfficialPins.Pin) in v.officialCardName(a) }),
            ("pinCardPhoto", D.type { (v: V, a: MapPin) in v.pinCardPhoto(a) }),
            ("pinCardSamples", D.type { (v: V, a: MapPin) in v.pinCardSamples(a) }),
            ("cardButton", D.type { (_: V, a: String) in V.cardButton(a, systemImage: a, style: .primary) }),
            ("pinCard", D.type { (v: V, a: MapPin) in v.pinCard(a) }),
            ("officialCard", D.type { (v: V, a: OfficialPins.Pin) in v.officialCard(a) }),
            ("placeCard", D.type { (v: V, a: ChosenPlace) in v.placeCard(a) }),
            ("placeInfo", D.type { (v: V, a: ChosenPlace) in v.placeInfo(a) }),
            ("placePhotos", D.type { (v: V, a: [Photo], b: DerivedSpot.Place?) in v.placePhotos(a, spot: b) }),
        ]
    }
}
