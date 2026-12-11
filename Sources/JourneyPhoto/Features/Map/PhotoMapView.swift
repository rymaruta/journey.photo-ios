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
    @ObservedObject private var tabRouter = TabRouter.shared
    /// 写真の詳細で自動の結びを外した・戻した（`SpotLinkRevision`・#425）。「スポット」「リスト」の数を読み直す
    @ObservedObject private var linkRevision = SpotLinkRevision.shared
    /// ブロック／通報したぶんをピンから落とすため（`needsDrop`）
    @EnvironmentObject private var hidden: ModerationStore
    /// 電波があるか（無いときは地図の上にガラスの帯・2026-11-12 第2章）
    @EnvironmentObject private var connectivity: Connectivity
    /// 「行きたい」の鍵（地図の下の「行きたい場所 · 旅行プランを作る」・2026-11-12）
    @EnvironmentObject private var wishlist: WishlistStore
    /// 札の「行きたい」が送れなかったときの知らせ（`WishlistSync.notice`）
    @EnvironmentObject private var toasts: ToastCenter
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
    @StateObject private var location = CurrentLocation()
    /// 取れた現在地。**この画面が開いている間だけ**持つ
    /// （保存も送信もしない——`CurrentLocation` の約束をここでも守る）
    @State private var here: Photo.Coords?
    @State private var showNearby = false
    /// 「近くに写真はありません」の帯を下げたか。「全体を見る」を押したか、
    /// 指で地図を動かしたら下げる（現在地を取り直したら、また出す）
    @State private var noneNearbyBanner = NearbyPhotos.NoneNearbyBanner()
    /// 押したピン。**下の札に出す**（シートで画面を覆うと地図が見えない）
    @State private var selected: MapPin?
    /// 押した撮影スポットのピン（台帳）。札は同時に1枚——写真のピン・
    /// Apple の地点と取り合わせず、どれかを押したら他は下げる
    @State private var selectedOfficial: OfficialPins.Pin?
    /// 地図の札の「最初の1枚を投稿する」で開く投稿（札 #710 の案7）
    @State private var firstPost: TripStopPostTarget?
    /// 撮影スポットの「経路」の検索。押し直し・札の切り替え・画面を離れたら止める
    @State private var directionsTask: Task<Void, Never>?
    /// 一覧を開くとき（札の「写真を見る」）
    @State private var listing: MapPin?
    /// リストの県の開閉。**押した県**だけを持つ（押した県は起点が動いても押したまま）
    @State private var regionOpen: [String: Bool] = [:]
    /// 起点の県として一度でも開いた県。**起点が替わっても閉じない**——閉じると、
    /// その県から開いていた詳細が元の行ごと消えてその場で閉じる
    @State private var autoOpenedRegions: Set<String> = []
    /// 「スポット」「リスト」の札で詳細（丸写真）を読む深さ（頭から何行・`SpotDetailNeeds.ListDepth`）。
    /// 分けた置き場の詳細の和が予算を超えたあと、**見えた行の頁と次の頁まで**だけ読む（2026-10-08）。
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
    @State private var framedToPhotos = false
    /// 探すから受け取った語で寄せる印（`MapQueryFraming`）。読み込みの前に受け取った回は
    /// 枠が決まってから寄せ、開いたときの自動の現在地で上書きしない
    @State private var queryFraming = MapQueryFraming()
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

    var body: some View {
        // UI テストのときだけ: body の評価を数える（`PerfTimeline`・札 #594 の下調べ。無効なら何もしない）
        let _ = PerfTimeline.shared.count("body.map")
        let _ = PerfChangeLog.note(Self.self)   // なぜ評価し直したか（UI テストのときだけ・札 #594 の下調べ）
        GeometryReader { geo in
            mapArea(topInset: geo.safeAreaInsets.top)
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
            // 現在地が先に取れていたら、写真の読み込みで引き戻さない
            if here == nil, !framedToPhotos, let photosFrame = model.frame {
                framedToPhotos = true
                frame(photosFrame)
            }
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
        .onChange(of: tabRouter.mapRequests) { _, _ in
            applyPendingQuery()
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
            isOnScreen = false
            tabRouter.mapRootOnScreen = false
            directionsTask?.cancel()
        }
        // 札を切り替えた・閉じたら、前の札の「経路」の検索は捨てる
        .onChange(of: selectedOfficial) { _, _ in
            directionsTask?.cancel()
        }
        .onChange(of: model.query) { _, query in
            // 欄を空にした（× や手で消した）ら、探すから来た語の寄せ待ちも下ろす
            if query.isEmpty { queryFraming.cleared() }
            guard model.areaFrame == nil else { return }
            frame(model.frame)
        }
        // 欄を手で消した時点で寄せ待ちを下ろす。2026-10-07 判断: 絞りは間引く（`typedQuery`）ので、
        // 消してすぐ別の語を打つと `query` が "" を通らず、上の `cleared()` が呼ばれない。
        // 呼ぶのは上と同じ `cleared()` だけ（印の中身には触らない）
        .onChange(of: model.typedQuery) { _, typed in
            if typed.isEmpty { queryFraming.cleared() }
        }
        .onChange(of: model.activeCategory) { _, _ in
            guard model.areaFrame == nil else { return }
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
            guard case .located(let latitude, let longitude) = state else { return }
            here = Photo.Coords(lat: latitude, lng: longitude)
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
        // **地図を開いたまま「マップ」をもう一度押したら現在地へ**
        // （`TabRouter.mapLocateRequests`）。位置情報が切られていれば、
        // ボタンを押した回と同じく `locationNote` が言葉にする
        .onChange(of: tabRouter.mapLocateRequests) { _, _ in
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
        // 近くの写真のシートの中でブロックした回も同じ（地図は見え続けている）
        .sheet(isPresented: $showNearby, onDismiss: { if needsDrop { dropHidden() } }) {
            if let here {
                NearbyPhotosSheet(center: here, photos: model.photos,
                                  couldNotLoad: !model.loaded || model.loadFailed,
                                  onRetry: model.loaded && model.loadFailed ? { retryLoad() } : nil)
            }
        }
        // 一覧のシートの中の詳細でブロックした回は、地図は見え続けていて
        // `onAppear` が来ない。閉じたときに落とす
        .sheet(item: $listing, onDismiss: { if needsDrop { dropHidden() } }) { pin in
            NavigationStack {
                // シートの中の詳細でブロックして戻ったら、ここでも落とす（`VisiblePhotos`）
                VisiblePhotos(photos: pin.photos) { photos in
                List(photos) { photo in
                    NavigationLink {
                        PhotoDetailView(photo: photo, context: photos)
                    } label: {
                        HStack(spacing: 10) {
                            DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                                   aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                                   alignment: photo.gridAlignment,
                                                   assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            Text(photo.displayTitle.isEmpty ? (photo.location.map { LocationMatch.display($0) } ?? L("写真", "Photo")) : photo.displayTitle)
                        }
                    }
                }
                }
                .navigationTitle(pin.hasPlaceName ? LocationMatch.display(pin.title) : L("場所の名前なし", "No place name"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                }
            }
        }
        // 「リストで見る」（案4）。下から半分の高さで出し、上へ引くと全体。地図は後ろに見えたまま。
        // 中の詳細でブロックした回は、閉じたときに落とす（一覧のシートと同じ）
        .sheet(isPresented: $showList, onDismiss: { if needsDrop { dropHidden() } }) {
            listSheet
        }
    }

    // MARK: - 絞る口

    /// 探すから渡された語で絞り、地図の表示にする（一度きり・根が出ているときだけ）。
    /// 範囲（このエリアを検索）とカテゴリは外す——残すと語で当たる所が範囲の外で0件になる
    private func applyPendingQuery() {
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

    /// 探すからの語の当たりへ寄せる（`MapQueryFraming`）。写真を読み終えてから。
    /// 索引も取り終えて何にも当たらないと決まったら、印を下ろす（現在地の自動の寄せも戻す）
    private func frameToQueryIfReady() {
        guard model.loaded else { return }
        // 別名まで取り終えてから「当たらなかった」と決める（別名だけで当たる語がある）
        let settled = model.officialIndexState != .loading && model.aliasesSettled
        guard let queryFrame = queryFraming.frameIfReady(model.frame, settled: settled) else { return }
        framedToPhotos = true
        frame(queryFrame)
    }

    /// **撮影地の文字列とスポットの名前だけ**で絞る（通信しない）。種類の名前（「建築」など）を打てば種類で絞る
    /// （`PhotoMapViewModel.typedCategory`）。
    ///
    /// **2026-12-11 判断（札 #875 の案4）**: 地図の上に浮かせたガラスの丸（高さ 44・左 12・右は種類の丸の分 64）。
    /// 地図の上なので字と印は白（真鍮はガラスの上に置かない）。チップで種類を選んでいる間は、欄の右に白の「建築 ×」
    private var searchField: some View {
        HStack(spacing: JPSpace.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(WebTheme.muted2)
                .accessibilityHidden(true)
            JPTextField(L("場所や観光スポットを探す", "Search places and spots"),
                      text: $model.typedQuery)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("map.search")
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
            if let category = model.category {
                chosenCategoryChip(category)
            }
        }
        .padding(.leading, JPSpace.m)
        .padding(.trailing, model.category == nil ? JPSpace.xs : JPSpace.xxs)
        .frame(height: Self.searchFieldHeight)
        .jpGlass(in: Capsule())
    }

    /// 欄の中の「建築 ×」（案4の模型: 高さ 30・左右 10・白の地に墨の字）。押すと種類の絞り込みを外す（当たりは欄の高さ 44）
    private func chosenCategoryChip(_ category: String) -> some View {
        let name = Labels.Category.name(category)
        return Button {
            model.select(category: nil)
        } label: {
            HStack(spacing: JPSpace.xxs) {
                Text(name)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(WebTheme.accentText)
            .padding(.horizontal, 10)
            .frame(height: Self.chosenChipHeight)
            .background(WebTheme.accentBackground, in: Capsule())
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("「\(name)」の絞り込みを外す", "Clear “\(name)” filter"))
        .accessibilityIdentifier("map.category.clear")
    }

    /// 欄の高さ（押せるものの最小と同じ 44）と、欄の中の「建築 ×」の高さ（案4の模型の 30）
    nonisolated static let searchFieldHeight: CGFloat = WebTheme.minTapTarget
    nonisolated static let chosenChipHeight: CGFloat = 30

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
                    if model.activeCategory != nil {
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
        .accessibilityValue(model.activeCategory.map { Labels.Category.name($0) } ?? Labels.Category.all)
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
                chip(Labels.Category.all, selected: model.activeCategory == nil) {
                    model.select(category: nil)
                }
                ForEach(model.categories, id: \.self) { category in
                    chip(Labels.Category.name(category),
                         symbol: CategoryChoices.symbol(category),
                         selected: model.activeCategory.map {
                             CategoryChoices.isChosen(current: $0, choice: category)
                         } ?? false) {
                        model.select(category: category)
                    }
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
    /// 選んでいるものは白 94% に墨の字・太字＋チェックの印（色だけで選んだことを伝えない）。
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
                .foregroundStyle(selected ? WebTheme.accentText : WebTheme.text)
                // 選んだものは白の地をガラスの上に重ねる（縁は消す）
                .background(selected ? AnyShapeStyle(WebTheme.accentBackground) : AnyShapeStyle(Color.clear),
                            in: Capsule())
                .jpGlass(in: Capsule(), border: selected ? 0 : 0.10)
                .padding(.vertical, Self.chipTapSlack)
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 「観光スポット / 県ごと」（シートの見出しの行・板の「表示の切替」の繋がった形 `.seg`）。
    /// 溝は白 7%、選んだ側は surface-8（案4の模型）。押す前に何が変わるかを形で読める
    private var listModePicker: some View {
        TravelStorySegment(items: PhotoMapViewModel.ListMode.allCases, selection: model.listMode, label: \.label,
                           groupLabel: L("一覧の見せ方", "List view"), idPrefix: "map.list",
                           groove: WebTheme.surface) { mode in
            model.listMode = mode
        }
        .frame(maxWidth: Self.listPickerWidth)
    }

    /// 切り替えの幅（板 MapList の `tablist` の 236）
    nonisolated static let listPickerWidth: CGFloat = 236

    /// 「リストで見る」のシートの中身。地図と同じ絞り込み（欄・種類）で並べる
    private var listSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                switch model.listMode {
                case .spots: spotsArea
                case .regions: listArea
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .jpSheetHeader(closeIdentifier: "map.list.close", background: WebTheme.sheet) {
                listModePicker
            } trailing: {
                EmptyView()
            }
        }
        .jpSheetDetents([.medium, .large])
        .presentationBackground(WebTheme.sheet)
        .presentationCornerRadius(JPRadius.xl)
        .presentationDragIndicator(.visible)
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
                searchField
                filterButton
            }
            if showsCategories {
                categoryChips
                    .transition(.opacity)
            }
            // 帯と現在地の札は右の操作列（幅 44・間 8）の分を空ける——同じ高さに並ぶので、
            // 横いっぱいや長い字の札は現在地・拡大の操作に重なる（案4の模型: 右 64）
            statusLine
                .frame(maxWidth: .infinity)
                .padding(.trailing, WebTheme.minTapTarget + JPSpace.xs)
        }
        .padding(.horizontal, JPSpace.s)
        .padding(.top, JPSpace.xs)
    }

    /// 右の操作の列の上端（欄の下 12。チップの段を開いている間はその下）
    private var controlsTop: CGFloat {
        JPSpace.xs + Self.searchFieldHeight + JPSpace.s
            + (showsCategories ? WebTheme.minTapTarget + JPSpace.xs : 0)
    }

    // MARK: - 地図

    /// - Parameter topInset: 時計とバーの高さ（その裏に黒のぼかしを敷く・`TopBarScrim`）
    private func mapArea(topInset: CGFloat) -> some View {
        // 2026-11-16 判断（使い勝手の見直し A7）: 地図の空いている所を押したら札を閉じる（札の × をやめた・`MapCardDismiss`）。
        // **同時の合図**にして、地図を動かす指・地点を選ぶ指・ピンのボタンは今までどおり効かせる
        // 2回たたいて寄せる操作では閉じない: 1回目では閉じる予約だけをして、2回目が来たら取り消す（`MapCardDismiss.Pending`）
        MapReader { proxy in
            mapCanvas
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
        // 2026-11-12 判断（第2章）: 読み込み中は**ピンの形の灰**（今は何も出ず、ピンが無いだけの地図だった）
        .overlay {
            if !model.loaded { MapPinSkeleton() }
        }
        // 時計とバーの裏に黒のぼかし（地図を上端まで敷いたので、ロゴと見出しの帯を読めるように・マイページと同じ）。
        // 欄より先に重ねる（欄の上には掛けない）
        .overlay(alignment: .top) { TopBarScrim(topInset: topInset) }
        .overlay(alignment: .top) { topControls }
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
        .overlay(alignment: .topTrailing) {
            mapControls
                .padding(.trailing, JPSpace.s)
                .padding(.top, controlsTop)
        }
        // **下の帯にまとめる**（モック3）。上に置いていた「このエリアを検索」は
        // 左上のピンと重なっていた（実機の絵・run 45）。札が出ているときは
        // その上に乗る
        .overlay(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                // 2026-11-12 判断（デザインの案 第10章「どこに何を置くか」・マップ＝計画する）: 行きたい場所があれば、
                // 地図の下に「行きたい場所 N · 旅行プランを作る」。押すと行きたい場所の地図（選んで旅行プランを作る・
                // `SavedSpotsMapView`）。旅行プランを作るまで 3 → 2回。札（ピン・スポット・地点）が出ている間は出さない
                if showsWishlistLink {
                    wishlistLink
                        .padding(.horizontal, 16)
                }
                if showsAreaRow {
                    HStack(alignment: .bottom) {
                        areaControl
                        Spacer(minLength: 8)
                        // 近くの写真への入口。**現在地が取れた回だけ**出す
                        if here != nil {
                            nearbyButton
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
                if let current = PhotoMapViewModel.refreshed(selected, in: model.pins) {
                    pinCard(current)
                        .padding(.horizontal, 16)
                } else if let selectedOfficial,
                          model.showsCard(official: selectedOfficial, onScreen: isOnScreen) {
                    officialCard(selectedOfficial)
                        .padding(.horizontal, 16)
                } else if let chosenPlace {
                    placeCard(chosenPlace)
                        .padding(.horizontal, 16)
                } else {
                    // 一覧はシートへ（案4）。札が出ている間は札に場所を譲る
                    listButton
                        .frame(maxWidth: .infinity)
                }
            }
            // **地図の出どころの表示を覆わない。** Apple の地図は左下に
            // 「法律に基づく情報」を出す決まりで、実機の絵（run 47）では
            // 「このエリアを検索」がそこへ重なっていた
            .padding(.bottom, 34)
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

    /// 範囲の札・近くの写真の段を出すか（どちらも無い回に空の段で余白を作らない）。
    /// **札が出ている間は出さない**——札は背が高く、段が右の操作列（拡大・縮小）の上に重なった（Mac run 2364 の 13c）
    private var showsAreaRow: Bool {
        guard selected == nil, selectedOfficial == nil, chosenPlace == nil else { return false }
        return model.areaFrame != nil || here != nil
            || MapAreaButton.shows(areaApplied: false, movedByUser: movedSinceAreaSearch)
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
        ForEach(model.pinLayout.pins) { pin in
            Annotation(LocationMatch.display(pin.title), coordinate: pin.coordinate) {
                Button {
                    selected = pin
                    selectedOfficial = nil
                    chosenPlace = nil
                } label: {
                    ZStack(alignment: .topTrailing) {
                        // 44pt の印に 512px は要らない（256px の `thumbSm` から）
                        Self.photoPinFrame(RemoteImage(url: pin.photos.first?.pinImageURL,
                                                       alignment: pin.photos.first?.gridAlignment ?? .center))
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
        ForEach(model.pinLayout.clusters) { cluster in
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
                        Self.photoPinFrame(RemoteImage(url: cluster.cover?.pinImageURL,
                                                       alignment: cluster.cover?.gridAlignment ?? .center))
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
        ForEach(model.officialPins) { pin in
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
            framedToPhotos = true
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
        // 字と「もう一度試す」だけの丸い札は、何が起きたかが印で分からなかった。現在地の様子は今までどおりの札
        let choice = Self.stateBand(offline: connectivity.isOffline, loaded: model.loaded, empty: emptyKind,
                                    areaOnly: model.areaFrame != nil && MapSearch.fold(model.query).isEmpty
                                        && model.activeCategory == nil,
                                    hasLocationNote: locationNote != nil, photosFailed: loadFailedNote != nil)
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
            mapBand(JPStateBand(kind: .empty(symbol: "mappin"), title: message, skin: .glass))
        } else if choice == .location, let note = locationNote {
            // 現在地の様子が先（押した回の答えを隠さない・`loadFailedNote` の注記）
            statusCapsule(note, retry: false)
        } else if choice == .offlinePinsAndLocation, let note = locationNote {
            // 2026-11-12（run 1132 の記録）: 電波が無いのに現在地の札だけが出て、許可を待つ間ずっと電波なしを
            // 知らせていなかった（choice=location offline=true location=asking・ピン 16 本）。両方を重ねて出す
            VStack(spacing: 0) {
                mapBand(JPStateBand(kind: .offline, title: JPStateBand.offlineTitle,
                                    message: L("前に見たピンだけを出しています", "Showing pins you've already seen"),
                                    skin: .glass, isBusy: model.isLoading, actionIdentifier: "map.offline.retry") {
                    retryLoad()
                })
                statusCapsule(note, retry: false)
            }
        } else if choice == .offlinePins {
            // 電波が無くても前に読めたピンはそのまま（画面は閉じない）。ピンがあるときだけここに来る
            mapBand(JPStateBand(kind: .offline, title: JPStateBand.offlineTitle,
                                message: L("前に見たピンだけを出しています", "Showing pins you've already seen"),
                                skin: .glass, isBusy: model.isLoading, actionIdentifier: "map.offline.retry") {
                retryLoad()
            })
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
        /// 現在地の様子（今までどおりの丸い札）
        case location
        /// 電波が無いが、前に読めたピンがある
        case offlinePins
        /// 電波が無く前に読めたピンがあり、現在地の様子もある（帯の下に現在地の札を重ねる・どちらも隠さない）
        case offlinePinsAndLocation
        /// スポットのピンは出ているが写真を読めなかった
        case photosFailed
        case none
    }

    /// どの帯を出すか。**空・見つからない・現在地の様子を電波なしの帯で隠さない**。
    /// 「前に見たピンだけ」はピンがあるときだけ（`empty == nil` はピンか写真が1つ以上ある）。
    /// 範囲の出口は、絞り込みが範囲だけの回に限る（語・カテゴリでも絞っていると範囲を外しても空のまま）
    nonisolated static func stateBand(offline: Bool, loaded: Bool, empty: EmptyBanner?, areaOnly: Bool,
                                      hasLocationNote: Bool, photosFailed: Bool) -> StateBandChoice {
        if let empty {
            switch empty {
            case .failed: return offline ? .offlineNothing : .failed
            case .noResults: return areaOnly ? .areaEmpty : .empty
            case .noPlaces: return .empty
            }
        }
        if offline && loaded { return hasLocationNote ? .offlinePinsAndLocation : .offlinePins }
        if hasLocationNote { return .location }
        if photosFailed { return .photosFailed }
        return .none
    }

    /// 地図の上の帯（何も出ていないとき）に何と言うか
    enum EmptyBanner: Equatable {
        /// 写真を読めなかった（「もう一度試す」を添える）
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

    /// 🔴 **読めなかった回は「もう一度試す」を添える**（以前は「開き直すと読み直します」と
    /// 言うだけで、押して読み直す出口が無かった。2026-10-02 の調査）
    private static var loadFailedText: String {
        L("写真を読み込めませんでした", "Couldn't load photos")
    }

    /// リストが空のときに何と言うか
    enum ListEmpty: Equatable {
        /// 写真を読めなかった（警告と「もう一度試す」）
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

    /// 写真を読み直す（「もう一度試す」）
    private func retryLoad() {
        // 読んでいる最中は重ねない（ボタンも止めている。古い回の答えは模型が捨てる）
        guard !model.isLoading else { return }
        Task { await model.load(environment: environment) }
    }

    /// `map.stateProbe` の値（UI テストのときだけ読む）
    private var stateProbeValue: String {
        let choice = Self.stateBand(offline: connectivity.isOffline, loaded: model.loaded, empty: emptyKind,
                                    areaOnly: model.areaFrame != nil && MapSearch.fold(model.query).isEmpty
                                        && model.activeCategory == nil,
                                    hasLocationNote: locationNote != nil, photosFailed: loadFailedNote != nil)
        return "choice=\(choice) offline=\(connectivity.isOffline) loaded=\(model.loaded) "
            + "empty=\(emptyKind.map { "\($0)" } ?? "nil") location=\(location.state) "
            + "locationNote=\(locationNote ?? "nil") photoCount=\(model.photos.count) shownCount=\(model.shown.count) "
            + "pinCount=\(model.pins.count) spotPinCount=\(model.officialPins.count) loadFailed=\(model.loadFailed)"
    }

    /// 地図の上のガラスの帯（第2章）。欄の下 12・左は欄にそろえる。右は操作列の分を空ける（`topControls`）
    private func mapBand(_ band: JPStateBand) -> some View {
        band
            .padding(.top, JPSpace.xxs)
            .accessibilityIdentifier("map.stateBand")
    }

    /// 地図の上の帯1本。`retry` なら右に「もう一度試す」
    private func statusCapsule(_ text: String, retry: Bool) -> some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(WebTheme.foreground)
            if retry {
                // 当たりは**ラベルの中で** 44pt に（ボタンの外の余白は押せない）
                Button { retryLoad() } label: {
                    Text(Labels.Common.retry)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.isLoading)
                .opacity(model.isLoading ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, retry ? 0 : 8)
        // 地図の上の札はガラス（v2 の板 Map・`jpGlass`）
        .jpGlass(in: Capsule())
        .padding(.top, JPSpace.xxs)
    }

    /// リスト・札の中の「読めなかった」と「もう一度試す」
    private var loadFailedListNote: some View {
        HStack(spacing: 8) {
            listNote(Self.loadFailedText)
            RetryButton(isBusy: model.isLoading, compact: true) { retryLoad() }
        }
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

    /// 現在地の様子。**取れる前・拒否・失敗を言葉にする**（黙って何も起きない状態にしない）。
    /// ただし拒否・失敗は**ボタンを押した回だけ**——開いたときの自動の回は、
    /// 写真に合わせた地図がそのまま答えになる（断った人に毎回出さない）
    private var locationNote: String? {
        switch location.state {
        case .idle, .located: return nil
        case .asking, .locating: return L("現在地を探しています…", "Finding your location…")
        case .denied:
            guard location.requestedByUser else { return nil }
            return L("位置情報が許可されていません（設定で変更できます）",
                     "Location access is off (you can change it in Settings)")
        case .failed:
            guard location.requestedByUser else { return nil }
            return L("現在地を取れませんでした", "Couldn't get your location")
        }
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

    /// 地図の下の「行きたい場所」の口を出すか: 地図を見ていて、行きたい場所があり、札が出ていないとき
    private var showsWishlistLink: Bool {
        MapWishlistLink.shows(wishCount: wishlist.spotIds.count,
                              cardShown: selected != nil || selectedOfficial != nil || chosenPlace != nil)
    }

    /// 「行きたい場所 N · 旅行プランを作る」（地図の上なのでガラスの地に白の字・CLAUDE.md「写真・地図の上は白」）
    private var wishlistLink: some View {
        NavigationLink {
            MapWishlistDestination(keys: wishlist.spotIds, photos: model.photos, officialSpots: model.officialSpots,
                                   photosKnown: model.photosKnown)
        } label: {
            HStack(spacing: JPSpace.xs) {
                // 行きたい＝旗（2026-11-14 判断・#593。いいねのハートと紛れないよう旗にそろえる。行きたい場所の一覧と同じ塗りの旗）
                Image(systemName: "flag.fill")
                    .font(.footnote)
                    .accessibilityHidden(true)
                Text(MapWishlistLink.title(count: wishlist.spotIds.count))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(WebTheme.foreground)
            .padding(.horizontal, 14)
            .frame(minHeight: WebTheme.minTapTarget)
            .jpGlass(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("map.wishlist")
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

    /// 押したピンの札:
    ///
    ///     ┌──┐ 日本・宮城県
    ///     │📷│ この周辺の写真 12枚
    ///     └──┘ 写真を見る ›   撮影地の詳細 ›（名前のある地点だけ）
    /// 札のリンクの形（印、字、右の ›）。押せる高さは 44
    private func pinCardLink(icon: String, title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(title)
            Image(systemName: "chevron.right").font(.caption2)
                .accessibilityHidden(true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(WebTheme.foreground)
        .frame(minHeight: WebTheme.minTapTarget)
        .contentShape(Rectangle())
    }

    private func pinCard(_ pin: MapPin) -> some View {
        // **撮影地を地点として引く。** 名前の無いピンには出さない。
        // 1枚だけの地点も出さない——その写真の個別ページと中身が同じになる
        let spotPlace: DerivedSpot.Place? = {
            guard pin.hasPlaceName else { return nil }
            return DerivedSpot.openable(pin.title, in: model.photos)
        }()
        return HStack(alignment: .top, spacing: JPSpace.s) {
            DownsampledRemoteImage(url: pin.photos.first?.gridImageURL, contentMode: .fill,
                                       aspectRatio: pin.photos.first?.aspectRatio.map { CGFloat($0) },
                                       alignment: pin.photos.first?.gridAlignment ?? .center,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.field))
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                // 題は明朝（v2 の板 MapPlace の場所の名前）
                Text(pin.hasPlaceName ? LocationMatch.display(pin.title) : L("場所の名前なし", "No place name"))
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                Text(PhotoMapViewModel.nearbyCountLabel(pin.photos.count))
                    .font(.footnote)
                    .foregroundStyle(WebTheme.muted2)
                // 何が写っているかの見本（モック3-3）。**3枚まで＋残りの数**
                // ——数は数えた値。押すと一覧へ（下のボタンと同じ行き先）
                if pin.photos.count > 1 {
                    Button {
                        listing = pin
                    } label: {
                        HStack(spacing: 4) {
                            ForEach(pin.photos.prefix(3)) { photo in
                                DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                                       aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                                       alignment: photo.gridAlignment,
                                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                                    .frame(width: 36, height: 36)
                                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                            }
                            if pin.photos.count > 3 {
                                Text("+\(pin.photos.count - 3)")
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
                    // ——下の「写真を見る」との間（spacing 4）に収まり、重ならない
                    .padding(.vertical, -(WebTheme.minTapTarget - 36) / 2)
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("この撮影地の写真を見る", "See photos here"))
                }

                // 2026-11-30 判断: 2つのリンクは同じ形（印、字、右の ›）。前は「写真を見る →」だけ矢印の字だった
                Button {
                    listing = pin
                } label: {
                    pinCardLink(icon: "photo.on.rectangle", title: L("写真を見る", "See photos"))
                }
                .buttonStyle(.plain)
                // **撮影地を地点として開く。** 台帳（`OfficialSpot`）は
                // ここでは引かない——写真のピンは撮影地の文字列の話で、
                // 台帳のスポットは自分のピン（`officialCard`）から開く。
                // 名前の無いピン・1枚だけの地点には出さない
                if let place = spotPlace {
                    NavigationLink {
                        SpotDetailView(spot: place, photos: model.photos)
                    } label: {
                        // 呼び名は写真の詳細と同じ「撮影地の詳細」。名前は札の上に出ているので繰り返さない（読み上げだけ名前を添える）
                        pinCardLink(icon: "mappin.and.ellipse", title: Labels.Common.placeDetails)
                            .accessibilityLabel(L("\(place.label)の撮影地の詳細", "Place details for \(place.label)"))
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            // 2026-11-16 判断（使い勝手の見直し A7）: 右上の × はやめ、地図を押せば閉じる（`MapCardDismiss`）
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

    /// 札のボタンの高さ。主（経路）と線（撮影スポットを見る・場所の詳細）が横に並ぶので 44 にそろえる
    /// （2026-10-14 判断: v2 は主 50・副 44 だが、地図の上の札は地図を広く残したい。板 MapPlace も 46）
    nonisolated static let cardButtonHeight: CGFloat = JPHeight.secondaryButton
    /// 押した撮影スポット（台帳）の札。地点の札（`placeCard`）と同じ並び:
    ///
    ///     ◎ 高屋神社                                 ✕
    ///       香川県 · 観音寺市  下書き
    ///     [ 経路 ]  [ スポットを見る ]
    ///
    /// 「経路」は端末の地図アプリ（`SpotScreen.mapURL`）。「スポットを見る」は
    /// モック13の画面（`OfficialSpotView`）。**「公式」とは書かない**——
    /// 索引の全件が運営未確認の下書きなので、その語を札に置く
    private func officialCard(_ pin: OfficialPins.Pin) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // **写真があれば札の頭に大きく**（ピンの丸 40pt だけでは何の場所か
            // 分からない・owner の指摘 2026-09-26）。出典は下の名前の行に出す
            if let photo = pin.photo {
                Color.clear
                    .frame(height: 150)
                    .overlay(RemoteImage(url: photo.url))
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
                    .accessibilityHidden(true)
            }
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
                    // **出典は写真と必ず一緒に**（CC BY・CC BY-SA の条件）
                    // 押すと作者は出典のページへ・ライセンスは文面へ（`SpotImageCredit`）
                    if let photo = pin.photo {
                        SpotImageCredit(photo: photo)
                            .font(.caption)
                            .foregroundStyle(WebTheme.muted2)
                            .lineLimit(1)
                            // 長い作者名で**ライセンスを消さない**（末尾から切ると
                            // 「/ CC BY-SA」がまるごと落ちる）。作者の中ほどを削る
                            .truncationMode(.middle)
                    }
                }
                Spacer()
                // 2026-11-16 判断（使い勝手の見直し A7）: 右上の × はやめ、地図を押せば閉じる（`MapCardDismiss`）
            }
            // 写真の無い観光スポット（札 #710 の案7）: お願いする一言と「最初の1枚を投稿する」。
            // 押す回数 札 → 観光スポットの頁 → 下まで送る → 投稿（約4）→ 札のボタン → 投稿（2）。
            // 写真の数を読めていて0のときだけ（`FirstPhoto.announces`）。札はガラスの地なので白（真鍮は黒地の上だけ）
            if let spot = model.officialSpot(for: pin),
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
                    cardActionFace(FirstPhoto.postLabel, systemImage: "camera")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map.officialCard.firstPost")
            }

            // 2026-11-16 判断（使い勝手の見直し A7・案の模型）: 下の段は**同じ幅の3つ**「行きたい | 経路 | スポットを見る」。
            // 行きたい場所に入れるのに ピン → 観光スポットを見る → 行きたい の3回だったのを、ピン → 行きたい の2回にする。
            // 3つとも白 7% の地に白の字（高さ 44・角 12・すき間 8）。行きたい場所に入っていれば白の塗りに墨（形の印も旗の塗り）
            HStack(spacing: JPSpace.xs) {
                let wishKey = SavedSpotKey.official(pin.slug)
                let wanted = wishlist.contains(wishKey)
                Button {
                    Task { await toggleWish(pin) }
                } label: {
                    // 行きたい＝旗（2026-11-14 判断・#593。いいねのハートと紛れないよう旗にそろえる）
                    cardActionFace(L("行きたい", "Want to go"), systemImage: wanted ? "flag.fill" : "flag",
                                   filled: wanted, busy: wishlist.isSending(wishKey))
                }
                .buttonStyle(.plain)
                .disabled(wishlist.isSending(wishKey))
                .accessibilityValue(wanted ? L("行きたい場所に入っています", "Saved") : "")
                .accessibilityAddTraits(wanted ? .isSelected : [])
                .accessibilityIdentifier("map.officialCard.wish")
                // **地点の札の「経路」と同じ挙動**（Apple の地図で経路を出す）。
                // 同じ語で片方だけ「地点を表示」にしない
                Button {
                    openDirections(to: pin)
                } label: {
                    cardActionFace(L("経路", "Directions"), systemImage: "arrow.triangle.turn.up.right.diamond")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map.officialCard.directions")
                if let spot = model.officialSpot(for: pin) {
                    NavigationLink {
                        OfficialSpotView(spot: spot, spots: model.officialSpots, photos: model.photos,
                                         photosKnown: model.photosKnown)
                    } label: {
                        // 案の模型は幅に入らないので「スポットを見る」と縮めていたが、行き先の名前は「観光スポットを見る」の
                        // 決まり（2026-10-11 owner 承認・`PlaceTermWordingTests`）を守る。**この札だけ字の幅を取り**
                        // （`fitsText`）、残りを「行きたい」「経路」が同じ幅で分ける。1行に収め、縮めても 12pt まで
                        cardActionFace(L("観光スポットを見る", "See photo spot"), systemImage: nil, fitsText: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map.officialCard.open")
                }
            }
        }
        .modifier(MapCardStyle())
        .sheet(item: $firstPost, onDismiss: { TabRouter.shared.postSheetClosed() }) { target in
            NavigationStack {
                UploadView(spot: target.spot, onSaved: { TabRouter.shared.notePosted($0) })
            }
        }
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

    /// 撮影スポットの札の下の段のボタンの顔（2026-11-16 判断 A7・案の模型: 同じ幅・高さ 44・角 12・白 7% の地に白の字 13 太字。
    /// 入れてあるもの（行きたい場所）は白の塗りに墨）。札はガラスの地（地図が透ける）なので真鍮は使わない（CLAUDE.md）
    /// - Parameter fitsText: 字の幅だけ取る（長い名前の札）。ほかの札は残りを同じ幅で分ける
    private func cardActionFace(_ title: String, systemImage: String?, filled: Bool = false,
                                busy: Bool = false, fitsText: Bool = false) -> some View {
        HStack(spacing: 5) {
            if busy {
                ProgressView().controlSize(.mini)
                    .tint(filled ? WebTheme.accentText : WebTheme.foreground)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
            Text(title)
                .lineLimit(1)
                // 大きな文字でも1行に。縮めるのは 0.93 まで（13pt × 0.93 ≈ 12pt: 本文の最小 12 を守る下限）
                .minimumScaleFactor(0.93)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(filled ? WebTheme.accentText : WebTheme.foreground)
        .padding(.horizontal, fitsText ? JPSpace.s : 0)
        .frame(maxWidth: fitsText ? nil : .infinity, minHeight: Self.cardButtonHeight)
        .fixedSize(horizontal: fitsText, vertical: false)
        .background(filled ? WebTheme.accentBackground : WebTheme.surface,
                    in: RoundedRectangle(cornerRadius: JPRadius.field))
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.field))
    }

    /// 札の「行きたい」。ログイン中はサーバーへ送り、送れなければ戻して知らせる（`WishlistSync`・撮影スポットの画面と同じ）。
    /// 入れたときは、みんなの「行きたい」にも数える（下書きのスポットは数えない・`OfficialSpotView` と同じ）
    private func toggleWish(_ pin: OfficialPins.Pin) async {
        let outcome = await WishlistSync.toggle(SavedSpotKey.official(pin.slug), store: wishlist,
                                                service: environment.savedSpots)
        if let notice = WishlistSync.notice(for: outcome) { toasts.show(notice.text, kind: notice.kind) }
        if SpotWants.counts(outcome), !pin.isDraft {
            SpotWantSender.want(pin.slug, service: environment.spotWants)
            SpotWantSender.flush(service: environment.spotWants)
        }
    }

    /// 撮影スポットへの経路を Apple の地図で開く。`placeCard` と同じ
    /// `directions` の起動指定で渡す。
    ///
    /// 🔴 **索引の座標は約1km に丸めてある**（丸める前の値は台帳にも無い）。
    /// そのまま渡すと最大0.7km ずれた道の上へ案内するので、**スポット名で
    /// Apple の地点（施設だけ・町の中心は拾わない）を探し直し、丸めた座標の近く
    /// （`directionsMatchKm`）のものを行き先にする**（`PlaceSelectableMap.lookUp` と
    /// 同じ拾い直し）。見つからない・`directionsTimeout` 秒で返らなければ、
    /// 丸めた座標にスポット名を付けて渡す。
    ///
    /// **開く直前に、押した札がまだ出ているかを確かめる**——検索の間に札を
    /// 閉じた・別のスポットへ移った・画面を離れたのに地図アプリが開くと、
    /// 押していないものが開いたように見える
    private func openDirections(to pin: OfficialPins.Pin) {
        directionsTask?.cancel()
        directionsTask = Task {
            let item = await SpotDirections.item(name: pin.name, coords: pin.coords)
            // 🔴 **札がいま見えているかまで見る。** 引いてピンが消えた（`selectedOfficial` は
            // 残る）・「スポット」「リスト」へ移った回にも、地図アプリが開いていた
            guard !Task.isCancelled, isOnScreen, !showList,
                  selectedOfficial?.spotId == pin.spotId,
                  model.showsCard(official: selectedOfficial, onScreen: isOnScreen) else { return }
            item.openInMaps(launchOptions: [
                MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault
            ])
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
                    place.mapItem?.openInMaps(launchOptions: [
                        MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault
                    ])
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
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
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
                            Text(L("撮影地を見る", "See place"))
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


    // MARK: - スポット（板 04c 案A）

    /// 撮影スポットを近い順に（`OfficialSpotList`）。起点は現在地、無ければ地図の中心
    @ViewBuilder
    private var spotsArea: some View {
        let center = here ?? model.visibleFrame.map { Photo.Coords(lat: $0.latitude, lng: $0.longitude) }
        // 上の欄（「撮影地・スポット名で絞る」）で打った語は、地図のピンと同じく名前で当てる
        // 種類の名前を打った回は名前に当てない（`textQuery`・地図のピンと同じ）
        let spots = MapSearch.fold(model.textQuery).isEmpty
            ? model.officialSpots
            : OfficialSpotIndex.matches(model.officialSpots, query: model.textQuery, aliases: model.spotAliases)
        let rows = OfficialSpotList.rows(spots, photos: model.photos, from: center, links: model.photoLinks)
        // 丸写真の詳細を読む行（分けた置き場の索引だけの行のうち、頭から今の絞り込みでの深さまで）。
        // 詳細の和が小さいうちはどれも重ね済みで空——通信しない（`SpotDetailNeeds`・2026-10-08）
        let detailNeeds = SpotDetailNeeds.mapSpotList(
            rows, through: spotListDepth.depth(query: model.query, category: model.category))
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // 起点が何かを言う（現在地か地図の中心か）。v2: 真鍮の眉ラベルと消えていく線（黒地の上）
                JPEyebrowLine(spotsHeading(hasHere: here != nil, hasCenter: center != nil))
                // 写真が読めなかった回は、各行の「写真 0枚」が本当の0ではないと言う
                // （「リスト」の札は `listNotes` で言っていた）
                // （前に読めた写真が手元に残っている回は数が本物なので言わない——
                // 他の知らせと同じく `model.photos.isEmpty` まで見る）
                if model.loadFailed, model.photos.isEmpty {
                    loadFailedListNote
                }
                // 読み込み中・失敗・空は v2 の共通の部品（Components 06「4つの状態」・同じ並び）
                if model.officialIndexState == .loading {
                    // **読み込み中に「無い」と言わない**。0.3 秒より早く届けば骨格も出さない。
                    // 2026-11-12 判断（第2章）: 2本の線ではなく場所の行の形（写真 56・2 行の字）
                    JPLoadingState(kind: .places)
                } else if model.officialIndexState == .failed {
                    ErrorBanner(title: L("観光スポットを読み込めませんでした", "Couldn't load photo spots"),
                                message: ErrorBanner.defaultMessage, isBusy: model.isLoading) { retryLoad() }
                } else if rows.isEmpty {
                    EmptyState(icon: "mappin", message: MapSearch.fold(model.textQuery).isEmpty
                               ? L("公開中の観光スポットはまだありません", "No photo spots yet")
                               : L("見つかりませんでした", "No results"))
                } else {
                    // **Lazy にする。** 一覧は全件（公開済み364件・写真つき315件）で、
                    // 素の VStack だと開いた瞬間に全行の写真（960px・計約31MB）を一斉に
                    // 取りに行き、回線の細い端末では上の行まで時間切れで「読めない」の
                    // 記号になっていた（owner の実機の絵・2026-09-28）
                    LazyVStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            NavigationLink {
                                OfficialSpotView(spot: row.spot, spots: model.officialSpots, photos: model.photos,
                                                 photosKnown: model.photosKnown)
                            } label: {
                                spotRow(row)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("map.spotRow")
                            .onAppear {
                                let next = spotListDepth.seen(index, query: model.query, category: model.category)
                                if next != spotListDepth { spotListDepth = next }
                            }
                        }
                    }
                    // v2 の板 MapList: 行は札に入れず黒地に直に並べ、行の下に白 8% の線（`spotRow`）
                }
                // 読み終えたときだけ件数を言う（読み込み中・失敗の「0件」は事実と違う）
                if model.officialIndexState == .ready {
                // **「運営が確かめた」とは書かない**——公開済みには AI 照合で出した行も
                // 含まれ、人の確認（`verifiedBy`）とは別の印（photo-gallery の CLAUDE.md）
                Text(L("公開中の観光スポットだけ（いまは\(rows.count)件）。",
                       "Published photo spots only (\(rows.count) now)."))
                    .font(.caption)
                    .lineSpacing(3)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.top, JPSpace.xxs)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        // 重ねたら鍵が空になって止まる。取れなかった区分は鍵が変わらないので叩き直さない。
        // 読み直し（`load`）で回が変われば走り直す（`SpotDetailNeeds.listTaskId`）
        .task(id: SpotDetailNeeds.listTaskId(detailNeeds, generation: model.loadGeneration)) {
            await model.loadListDetails(detailNeeds)
        }
        // 写真の詳細で外した・戻したら、行の枚数を読み直す（出直したときにも走る・#425）
        .task(id: linkRevision.value) { await model.refreshPhotoLinks(revision: linkRevision.value, spots: environment.spots) }
    }

    private func spotsHeading(hasHere: Bool, hasCenter: Bool) -> String {
        if hasHere { return L("観光スポット\u{2002}近い順", "Photo spots\u{2002}nearest first") }
        if hasCenter { return L("観光スポット\u{2002}地図の中心から近い順", "Photo spots\u{2002}nearest to the map") }
        return L("観光スポット", "Photo spots")
    }

    /// 1行（`OfficialSpotRow`・探すの撮影スポットの一覧と同じ部品・札 #524 で切り出した）
    private func spotRow(_ row: OfficialSpotList.Row) -> some View {
        OfficialSpotRow(row: row, photosKnown: model.photosKnown)
    }

    // MARK: - リスト（都道府県ごと）

    /// 撮影スポットと写真を**都道府県ごとのまとまり**にする（`RegionList`・owner の提案 2026-09-28）。
    /// いまいる県（現在地、無ければ地図の中心）を先頭にして開き、ほかの県は閉じて件数だけ。
    /// 県の先頭にその県で撮られた写真を横に並べ（**写真が主役**）、下に撮影スポットの行
    /// （「スポット」の札と同じ行・近い順）。
    ///
    /// 絞り込みは上の欄とカテゴリだけ効かせる。**地図の見えている範囲では切らない**
    /// （全国を県で並べる札なので）。座標の無い写真も「県・国に分けられない写真」に入る。
    /// 種類は写真だけに効く（観光スポットの行は残す・地図のピンと同じ・2026-12-11 案4）
    @ViewBuilder
    private var listArea: some View {
        let center = here ?? model.visibleFrame.map { Photo.Coords(lat: $0.latitude, lng: $0.longitude) }
        let sections = RegionList.sections(photos: model.photos, spots: model.officialSpots,
                                           query: model.textQuery, category: model.activeCategory,
                                           aliases: model.spotAliases, links: model.photoLinks, from: center)
        let currentId = sections.first(where: \.isCurrent)?.id
        // 開いている県の撮影スポットの行を並ぶ順につないだもの。丸写真の詳細は頭から `regionListDepth` 行だけ読む
        // （閉じた県は描かないので読まない・`SpotDetailNeeds`・2026-10-08）
        let openRows = SpotDetailNeeds.mapRegionRows(sections, isOpen: isOpen)
        let detailNeeds = SpotDetailNeeds.listed(
            openRows, through: regionListDepth.depth(query: model.query, category: model.category))
        let filtering = !MapSearch.fold(model.textQuery).isEmpty || model.activeCategory != nil
        // **撮影スポットの台帳が届くまでは並べない。** 届く前は県を当てる手がかりが無く、
        // 座標だけの写真が「県・国に分けられない」段に入る。そこから詳細を開いた後に台帳が届くと、
        // 写真が県へ移って元の行が消え、詳細がその場で閉じる（台帳は控えがあればすぐ届く）
        if model.officialIndexState == .loading || (sections.isEmpty && !model.loaded) {
            // **読み込み中に「無い」と言わない**。v2 の読み込みの骨格（0.3 秒より早ければ出さない）。
            // 2026-11-12 判断（第2章）: 格子ではなく場所の行の形（リストの中身と同じ形）
            JPLoadingState(kind: .places)
                .padding(.horizontal, JPSpace.gutter)
            Spacer()
        } else if sections.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                // 写真の失敗は地図の帯が言う（二度言わない）。ここでは台帳の失敗だけ
                indexNote
                // **失敗と空を分ける**（`listEmpty`）。空に警告の三角と「もう一度試す」を出さない
                switch Self.listEmpty(loadFailed: model.loadFailed, photosEmpty: model.photos.isEmpty,
                                      filtering: filtering) {
                case .failed:
                    ErrorBanner(title: Self.loadFailedText, message: ErrorBanner.defaultMessage,
                                isBusy: model.isLoading) { retryLoad() }
                case .noResults:
                    EmptyState(icon: "mappin", message: L("見つかりませんでした", "No results"))
                case .noPlaces:
                    EmptyState(icon: "mappin", message: L("撮影地の分かる写真がありません", "No photos with a place yet"))
                }
            }
            .padding(.top, 8)
            Spacer()
        } else {
            ScrollView {
                // v2 の板 MapList: 県は札に入れず、見出しの行（下に白 8% の線）で区切って黒地に直に並べる
                LazyVStack(alignment: .leading, spacing: 0) {
                    listNotes
                    ForEach(sections) { section in
                        regionSection(section, openRows: openRows)
                    }
                }
                .padding(.horizontal, JPSpace.m)
                .padding(.top, JPSpace.xxs)
                .padding(.bottom, JPSpace.xl)
            }
            .onAppear { if let currentId { autoOpenedRegions.insert(currentId) } }
            .onChange(of: currentId) { _, id in if let id { autoOpenedRegions.insert(id) } }
            // 重ねたら鍵が空になって止まる（「スポット」の札と同じ）
            .task(id: SpotDetailNeeds.listTaskId(detailNeeds, generation: model.loadGeneration)) {
                await model.loadListDetails(detailNeeds)
            }
            // 写真の詳細で外した・戻したら、県の段の数を読み直す（#425）
            .task(id: linkRevision.value) { await model.refreshPhotoLinks(revision: linkRevision.value, spots: environment.spots) }
        }
    }

    /// 片方だけ取れていない回の断り書き（リストは取れた方だけで描くので、黙ると
    /// 「写真が無い」「スポットが無い」と読める）
    @ViewBuilder
    private var listNotes: some View {
        if model.loadFailed {
            loadFailedListNote
        }
        indexNote
    }

    @ViewBuilder
    private var indexNote: some View {
        if model.officialIndexState == .failed {
            HStack(spacing: 8) {
                listNote(L("観光スポットを読み込めませんでした", "Couldn't load photo spots"))
                // 写真も読めていない回は上の行の「もう一度試す」が両方を読み直す（2つ並べない）
                if !model.loadFailed {
                    RetryButton(isBusy: model.isLoading, compact: true) { retryLoad() }
                }
            }
        }
    }

    /// 一覧の上の断り書き（12 の text-3・黒地の上）
    private func listNote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(WebTheme.text3)
            .padding(.vertical, JPSpace.xxs)
    }

    /// 開いているか。押した県は押したとおり。押していない県は、起点の県（と、これまでに
    /// 起点だった県）だけ開く
    private func isOpen(_ section: RegionList.Section) -> Bool {
        regionOpen[section.id] ?? (section.isCurrent || autoOpenedRegions.contains(section.id))
    }

    /// - Parameter openRows: 開いている県の撮影スポットの行を並ぶ順につないだもの（詳細を読む深さに使う。
    ///   番号は行が見えたときにだけ引く——描くたびに表を作らない）
    private func regionSection(_ section: RegionList.Section, openRows: [OfficialSpot]) -> some View {
        let open = isOpen(section)
        // **中も Lazy に。** 開いた県の行を一斉に描くと、丸写真を全部同時に取りに行く
        // （「スポット」の札で「読めない」記号になった穴・`spotsArea` の注記）
        return LazyVStack(spacing: 0) {
            // 見出しは観光スポットの一覧と同じ部品（板 MapList・`RegionFoldHeader`）
            RegionFoldHeader(title: section.title, count: RegionList.countLabel(section), open: open,
                             tag: section.isCurrent ? currentTagText(section) : nil,
                             identifier: "map.region") {
                regionOpen[section.id] = !open
            }
            if open {
                if !section.photos.isEmpty {
                    regionPhotos(section.photos)
                }
                ForEach(section.spots) { row in
                    NavigationLink {
                        OfficialSpotView(spot: row.spot, spots: model.officialSpots, photos: model.photos,
                                         photosKnown: model.photosKnown)
                    } label: {
                        spotRow(row)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map.regionSpotRow")
                    .onAppear {
                        guard let index = openRows.firstIndex(where: { $0.spotId == row.id }) else { return }
                        let next = regionListDepth.seen(index, query: model.query, category: model.category)
                        if next != regionListDepth { regionListDepth = next }
                    }
                }
            }
        }
    }

    /// 見出しの「いまいる県」の札の字。現在地が無ければ地図の中心から決めている（「スポット」の札の見出しと同じ言い分け）
    private func currentTagText(_ section: RegionList.Section) -> String {
        here != nil ? (section.key.isCountry ? L("いまいる国", "You're here") : L("いまいる県", "You're here"))
            : L("地図の中心", "Map center")
    }

    /// その県で撮られた写真を横に並べる。押すと写真の詳細。
    /// **v2（板 MapList）**: 4:3 の写真をすき間 2 で並べ、外枠だけ角 12（板は 3 列の格子。
    /// 4 枚目より先を見られなくしないよう横に送る・2026-10-14 判断）
    private func regionPhotos(_ photos: [Photo]) -> some View {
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
                            .frame(width: Self.regionPhotoSize.width, height: Self.regionPhotoSize.height)
                            .clipped()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(photo.accessibilityText)
                }
            }
        }
        .frame(height: Self.regionPhotoSize.height)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.field))
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xxs)
    }

    /// 県の写真の大きさ（4:3・板の 3 列の 1 枚ぶん）
    nonisolated static let regionPhotoSize = CGSize(width: 116, height: 87)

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

    /// 選んでいた札を、読み直したピンに差し替える（札は押した時点の写しなので、
    /// そのままだと前の人あての写真を持ち続ける）。ピンが消えていれば下げる
    private func refreshSelected() {
        selected = PhotoMapViewModel.refreshed(selected, in: model.pins)
        if listing != nil { listing = PhotoMapViewModel.refreshed(listing, in: model.pins) }
    }

    /// 前面が確定したときだけ、ピンの落下と探すから来た語を受ける
    private func landMapFront() {
        isOnScreen = true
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

/// 地図の下の「行きたい場所」の口（2026-11-12・案 第10章）。出す決まりと文（試験で見る）
enum MapWishlistLink {
    static func shows(wishCount: Int, cardShown: Bool) -> Bool {
        wishCount > 0 && !cardShown
    }

    static func title(count: Int) -> String {
        L("行きたい場所 \(count)\u{2002}旅行プランを作る", "Wishlist \(count)\u{2002}Plan a trip")
    }
}

/// 行きたい場所の地図の行き先。**押されて開くときだけ並べる**（`NavigationLink` の行き先は先に作られるので、
/// 撮影地を写真から束ねる計算を地図を描くたびにしない）。並べ方はマイページの「地図で見る」と同じ
/// （`ProfileSections.wantedPlaces`・`OfficialWishlist.rows`・`SavedSpotsMap.split`）。引き当て先は地図の写真（公開の一覧）
struct MapWishlistDestination: View {
    let keys: Set<String>
    let photos: [Photo]
    let officialSpots: [OfficialSpot]
    let photosKnown: Bool

    var body: some View {
        let places = ProfileSections.wantedPlaces(keys: keys, pool: photos)
        let rows = OfficialWishlist.rows(keys: keys, index: officialSpots)
        SavedSpotsMapView(split: SavedSpotsMap.split(places: places, officialRows: rows),
                          officialSpots: officialSpots, photos: photos, photosKnown: photosKnown)
    }
}
