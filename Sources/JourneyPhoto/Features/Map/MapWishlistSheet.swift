import SwiftUI

/// マップの札（`MapWishlistBar`）を押すと、地図の上に半分の高さで開くシート（板「journey.photo 最高の案」18c）。
///
///     ╭────────────────────────────────╮
///     │            ───                 │
///     │ ［行きたい場所 12］［旅行プラン 1］│
///     │ 今日の日の入りと天気   この中から旅行プランを作る │
///     │ ▢ 伏見稲荷大社  日の入り 16:46、晴れ  ○ │
///     │ ▢ 高屋神社      日の入り 17:05、くもり ○ │
///     ╰────────────────────────────────╯
///
/// 2026-12-21 判断（ひゃんさんの許可「最高の案作業していいよ！」）:
/// - 地図は上に見えたまま（半分の高さ。上に引けば全部の高さ）。地図の見える所を減らす帯は足さない（札を押したときだけ開く）
/// - 行きたい場所の側: 場所ごとに今日の日の入り（端末で計算）と、Pro の人には夕方の天気（光と天気の知らせと同じ口）。
///   写真と名前を押すとその場所のページ、右の丸を押すと選ぶ／外す（2026-12-28。前は行のどこを押しても選ぶだけで、
///   ページまで4回かかった → 2回。選ぶのは1回のまま）。作る口は、何も選んでいなければ全部から、選んだらその場所で作る流れの日付の段を開く。
///   押す回数: 行きたい場所から旅行プランを作るまで 3 → 2（札、作る）
/// - 2026-12-26: マップがもう現在地を知っていれば、行を**近い順**に並べて距離を添える（`SavedSpotsNearest`）。眉は「現在地から近い順」。
///   並びは開いたときの位置で決め、開いている間は動かさない（離れて戻った回に古ければ、1回だけ決め直す）。分からない回は今までのまま（ここでは位置を取らない・尋ねない）
/// - 旅行プランの側: プランの一覧。押すとそのプランの日程を開く
/// - 今までの行き先（ピンを選ぶ地図・旅行プランの一覧）は、それぞれの側のいちばん下の行から開く
/// - 天気を出すときは Apple Weather の印と法的な出典を添える（WeatherKit の表示の決まり・`AppleWeatherAttributionRow`）
struct MapWishlistSheet: View {

    let initialTab: MapWishlistSheetText.Tab
    let keys: Set<String>
    let photos: [Photo]
    let photosKnown: Bool
    /// 地図が写真を読めなかったときの読み直し（読めている間と読んでいる途中は nil）
    let retryPhotos: (() -> Void)?
    let isLoadingPhotos: Bool
    /// 札と同じ旅行プランの一覧（札が件数を読んでいる・読み直しもここで）
    @ObservedObject var plans: TripPlansModel
    /// マップが知っている現在地（ここでは取らない）
    let here: SavedSpotsNearest.Source

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var store: StoreService
    /// Pro の1行から開く案内
    @State private var paywall = ProPaywallGate()
    /// 「観光スポットを探す」で開いている47都道府県の箱（押した時だけ立つ・`PageBox`）
    @State private var findingSpots: PageBox<SpotDestination>?
    @ToastSender private var toasts

    @State private var tab: MapWishlistSheetText.Tab
    @State private var detent: PresentationDetent = .medium
    /// 観光スポットの索引。地図が読んである分から始め、足りなければここで読む（札 #1108）
    @State private var spotIndex: WishSpotIndex
    /// 「もう一度」を押した回数（索引を読み直す合図）
    @State private var spotAttempt = 0
    /// 名前がまだ分からない観光スポットの読み具合（`split` と一緒に決まる）
    @State private var spotPhase = WishSpotIndex.Phase.current
    /// 行きたい場所の行。読み終えるまで nil（骨組み）。写真をなめるのでメインの外で作る
    @State private var split: SavedSpotsMap.Split?
    /// `split` を作ったとき、写真を読めていたか
    @State private var splitPhotosKnown = false
    /// 出す順の行と距離（`split` と一緒に作る）
    @State private var rows = SavedSpotsNearest.Rows(items: [], km: [:])
    /// 開いたときに1回だけ決めた現在地。**あとから取り直されても替えない**（見ている行を動かさない）
    @State private var origin: SavedSpotsNearest.Fix?
    @State private var originSettled = false
    /// 起点を決め直した回数（行を作り直す合図）
    @State private var originRound = 0
    @State private var selection = SavedSpotsTrip.Selection()
    @State private var weather: Weather = .unknown
    /// 日の入りを計算した時刻（開いたとき）
    @State private var now = Date()
    /// 旅行プランを作るボタンを押した（ログインしていなければ先に聞く・`TripSignInGate`）
    @State private var asksToCreate = false
    @State private var showCreate = false
    /// 作る流れで保存したプラン。**全画面が閉じ切ってから積む**
    @State private var pendingPlanId: String?
    @State private var openedPlanId: String?
    @State private var showMap = false
    /// 行から開いた場所の写しと、そのページを開いているか
    @State private var openedItem: SavedSpotsMap.Item?
    @State private var showPlace = false
    @State private var showAllPlans = false

    /// 天気（Pro の人の観光スポットだけ）
    enum Weather: Equatable {
        /// 読んでいる（Pro かどうかも含めて）
        case unknown
        /// Pro でないと分かっている（下に Pro の1行を出す）
        case needsPro
        /// 出さない（ログインしていない・読めなかった）
        case none
        case loaded(LightForecast)

        /// 予報を読まない回の値。プロフィールを読めなかった人には Pro の1行を出さない
        static func withoutForecast(_ profile: UserProfile?) -> Weather {
            LightAlertSettingsText.knownNotPro(profile) ? .needsPro : .none
        }
    }

    init(initialTab: MapWishlistSheetText.Tab, keys: Set<String>, photos: [Photo], spotIndex: WishSpotIndex,
         photosKnown: Bool, retryPhotos: (() -> Void)?, isLoadingPhotos: Bool, plans: TripPlansModel,
         here: SavedSpotsNearest.Source) {
        self.initialTab = initialTab
        self.keys = keys
        self.photos = photos
        self.photosKnown = photosKnown
        self.retryPhotos = retryPhotos
        self.isLoadingPhotos = isLoadingPhotos
        self.here = here
        _plans = ObservedObject(wrappedValue: plans)
        _tab = State(initialValue: initialTab)
        _spotIndex = State(initialValue: spotIndex)
    }

    private var items: [SavedSpotsMap.Item] { rows.items }

    /// 47都道府県の画面へ渡す索引と写真（今の値）
    private var pageInput: SpotPageInput { SpotPageInput(spots: spotIndex.spots, photos: photos, photosKnown: photosKnown) }

    private var selectedItems: [SavedSpotsMap.Item] { selection.items(in: items) }

    private var forecastByKey: [String: LightForecast.Place] {
        if case .loaded(let forecast) = weather { return MapWishlistSheetText.forecastByKey(forecast) }
        return [:]
    }

    private var showsWeather: Bool {
        guard case .loaded(let forecast) = weather else { return false }
        return forecast.places.contains { $0.forecast }
    }

    /// シートの中身と、読む仕事
    private var loads: some View {
        pages
        .viewTypeBoundary()
        .proPaywall($paywall)
        .viewTypeBoundary()
        .task(id: SpotReadKey(keys: keys, attempt: spotAttempt)) { await loadSpots() }
        .task(id: LoadKey(keys: keys, spotPhase: spotIndex.phase, spotCount: spotIndex.spots.count, photosKnown: photosKnown,
                          round: originRound)) { await loadItems() }
        // Pro の案内で Pro になったら読み直す（`ProPaywallCover` が `profileRevision` を上げる）
        .task(id: WeatherKey(account: auth.state, revision: auth.profileRevision)) { await loadWeather() }
    }

    var body: some View {
        loads
        .viewTypeBoundary()   // 行き先と知らせを足した分、型の入れ子を深くしない（`ScreenTypeStackTests` の上限 24）
        .sheetToasts(tabMoves: false)
        .jpSheetDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(WebTheme.sheet)
        // 半分の高さの間は、上の地図も触れる（地図を見ながら選ぶ）
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .accessibilityIdentifier("map.wishSheet")
        .fullScreenCover(isPresented: $showCreate, onDismiss: {
            guard let planId = pendingPlanId else { return }
            pendingPlanId = nil
            selection = SavedSpotsTrip.Selection()
            open(planId)
        }) {
            createCover
        }
        // 先の画面を開いたら全部の高さにする（半分のまま日程や地図を読ませない）
        .onChange(of: showMap) { _, shown in if shown { detent = .large } }
        .onChange(of: showAllPlans) { _, shown in if shown { detent = .large } }
        .onChange(of: findingSpots) { _, shown in if shown != nil { detent = .large } }
        .background {
            MapReturnWatcher { renewOrigin() }
            TripSignInGate(isRequested: $asksToCreate) { showCreate = true }
        }
    }

    /// 見出しの2つの口の一覧と、シートの中に積む画面
    private var pages: some View {
        NavigationStack {
            page
            .viewTypeBoundary()
            .navigationDestination(isPresented: $showPlace) {
                SavedSpotDestination(item: openedItem, officialSpots: spotIndex.spots, photos: photos, photosKnown: photosKnown)
            }
            .navigationDestination(isPresented: $showMap) {
                if let split {
                    SavedSpotsMapView(split: split, officialSpots: spotIndex.spots, photos: photos, photosKnown: photosKnown,
                                      here: origin, spotBand: spotBand)
                }
            }
            .navigationDestination(isPresented: $showAllPlans) { TripPlansView() }
            // シートの中に積む（地図の札はもう前にあり、`openMap` では何も起きない）。「行きたい」を押して戻ると一覧に並ぶ
            .boxedDestination(item: $findingSpots, input: pageInput)
            .navigationDestination(item: $openedPlanId) { planId in
                TripPlanDetailView(planId: planId, model: plans)
            }
        }
    }

    /// 見出しの2つの口と、その下の一覧
    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                tabs.viewTypeBoundary()
                switch tab {
                case .wishes: wishes
                case .plans: planList
                }
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.xl)
        }
        .webScreen()
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - 2つの側

    /// 行きたい場所と旅行プランの切り替え（板 18c: 選んだ側は白 14% の地に真鍮の字）
    private var tabs: some View {
        HStack(spacing: 0) {
            tabButton(.wishes, title: MapWishlistLink.title(count: keys.count))
            tabButton(.plans, title: plansTitle)
        }
        .padding(3)
        .background(WebTheme.surface3, in: RoundedRectangle(cornerRadius: 18))
    }

    private var plansTitle: String {
        if case .known(let n) = MapWishlistLink.planCount(status: plans.status, count: plans.plans.count) {
            return MapWishlistLink.planTitle(count: n)
        }
        return L("旅行プラン", "Trip plans")
    }

    private func tabButton(_ value: MapWishlistSheetText.Tab, title: String) -> some View {
        let chosen = tab == value
        return Button { tab = value } label: {
            Text(title)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(chosen ? WebTheme.accent : WebTheme.text2)
                .frame(maxWidth: .infinity)
                .webTappable(width: false)
                .background(chosen ? WebTheme.raised : Color.clear, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(value == .wishes ? "map.wishSheet.tab.wishes" : "map.wishSheet.tab.plans")
    }

    // MARK: - 行きたい場所

    @ViewBuilder
    private var wishes: some View {
        HStack(alignment: .center, spacing: JPSpace.s) {
            Text(eyebrow: MapWishlistSheetText.eyebrow(showsWeather: showsWeather, nearestFirst: rows.isNearestFirst))
                .jpEyebrow()
                // 字が決まるまでは伏せる（「と天気」や「近い順」に後から替わって跳ねない）
                .opacity(eyebrowSettled ? 1 : 0)
            Spacer(minLength: JPSpace.xs)
            Button { startCreate() } label: {
                Text(MapWishlistSheetText.createLabel(selected: selection.count))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .lineLimit(1)
                    .webTappable(width: false, alignment: .trailing)
            }
            .buttonStyle(.plain)
            .disabled(split == nil || items.isEmpty)
            .accessibilityIdentifier("map.wishSheet.create")
        }
        .viewTypeBoundary()
        switch wishesState {
        case .empty:
            // シートの中で全部外した、または写真が消えて1つも引けない
            EmptyState(icon: nil, title: L("行きたい場所はまだありません", "No saved places yet"),
                       message: MyPageEmpty.wishlistMessage,
                       actionTitle: FindSpotsButton.title, actionIdentifier: "map.wishSheet.findSpots") {
                findingSpots = .opening(.prefectures, over: findingSpots, with: pageInput)
            }
        case .couldNotLoad:
            WishPlacesError(phase: spotPhase, isLoadingPhotos: isLoadingPhotos) {
                spotAttempt += 1
                retryPhotos?()
            }
        case .list:
            let byKey = forecastByKey
            spotBand
            VStack(spacing: 0) {
                ForEach(items) { item in
                    row(item, forecast: byKey[item.key]).viewTypeBoundary()
                }
                if split?.pinned.isEmpty == false {
                    linkRow(MapWishlistSheetText.mapLink, systemImage: "map", id: "map.wishSheet.map") { showMap = true }.viewTypeBoundary()
                }
            }
            .viewTypeBoundary()
            if showsWeather, case .loaded(let forecast) = weather {
                AppleWeatherAttributionRow(legalURL: forecast.attribution.legalURL)
                    .padding(.top, JPSpace.xs)
            }
            // いちばん下に置く（Pro かどうかがあとから分かっても、並びを押し下げない）
            if MapWishlistSheetText.showsProLine(needsPro: weather == .needsPro, items: items, spots: spotPhase) {
                MapWishProLine { paywall.open(store: store) }.viewTypeBoundary()
            }
        case .loading:
            JPLoadingState(kind: .rows)
        }
    }

    /// 一覧の様子（マイページの行きたい場所と同じ決まり）
    private var wishesState: ProfileSections.WishlistState {
        guard split != nil else { return .loading }
        return ProfileSections.wishlist(wantedCount: keys.isEmpty ? 0 : items.count, savedIdCount: keys.count, loaded: splitPhotosKnown,
                                        sourceFailed: !photosKnown && retryPhotos != nil, spots: spotPhase)
    }

    /// 観光スポットを読めていないときの帯（一覧の上と「地図で見る」の先で同じもの）
    private var spotBand: WishSpotIndexBand {
        WishSpotIndexBand(phase: spotPhase, hasSpots: !spotIndex.spots.isEmpty) { spotAttempt += 1 }
    }

    /// 眉の字が決まったか。近い順か決まるのは行ができたとき。近い順なら天気を待たない。1行も並んでいない間は出さない
    private var eyebrowSettled: Bool {
        wishesState == .list && originSettled && (rows.isNearestFirst || weather != .unknown)
    }

    /// 左（写真と名前）はその場所のページ、右の丸は旅行プランに選ぶ。開けない場所の左は、選べるなら選ぶ（`leftTap`）
    private func row(_ item: SavedSpotsMap.Item, forecast: LightForecast.Place?) -> some View {
        HStack(spacing: 0) {
            placeButton(item, forecast: forecast).viewTypeBoundary()
            selectButton(item).viewTypeBoundary()
        }
        .fixedSize(horizontal: false, vertical: true)   // 大きな文字で行が伸びても、丸の当たりは行の高さいっぱい
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
    }

    private func placeButton(_ item: SavedSpotsMap.Item, forecast: LightForecast.Place?) -> some View {
        let line = MapWishlistSheetText.line(for: item, forecast: forecast, now: now)
        let distance = rows.distance(of: item)
        let tap = MapWishlistSheetText.leftTap(item)
        return Button {
            switch tap {
            case .open: open(item)
            case .select: toggle(item)
            case .none: break
            }
        } label: {
            HStack(spacing: JPSpace.s) {
                thumbnail(item)
                VStack(alignment: .leading, spacing: 2) {
                    nameLine(item, opens: tap == .open)
                    secondLine(item, line: line, distance: distance)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: MapWishlistSheet.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(tap != .none)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MapWishlistSheetText.rowAccessibility(name: item.name, distance: distance, line: line ?? item.subtitle))
        .accessibilityHint(MapWishlistSheetText.leftHint(item))
        .accessibilityAddTraits(tap == .none ? [] : .isButton)
        .accessibilityIdentifier("map.wishSheet.row")
    }

    /// 名前。開ける場所だけ、すぐ後ろに小さな「›」（右の丸と離し、「名前は開く、丸は選ぶ」と分かれて見える。
    /// フィードの写真の題と同じ形）。長い名前は名前の側を切る
    private func nameLine(_ item: SavedSpotsMap.Item, opens: Bool) -> some View {
        HStack(spacing: JPSpace.xxs) {
            Text(item.name)
                .jpSystemFont(15, weight: .semibold)
                .foregroundStyle(WebTheme.text)
                .lineLimit(1)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
            }
        }
    }

    /// 右の丸。当たりは行の高さいっぱい、幅は丸の左右に 20 ずつ（右はシートの端まで。丸の位置は行の右端のまま）。
    /// 選べない場所は幅だけ空ける（名前の切れる所をそろえる）
    @ViewBuilder
    private func selectButton(_ item: SavedSpotsMap.Item) -> some View {
        if SavedSpotsTrip.canSelect(item) {
            let order = selection.number(of: item.key)
            Button { toggle(item) } label: {
                mark(order: order)
                    .frame(width: MapWishlistSheet.selectWidth)
                    .frame(minHeight: MapWishlistSheet.rowHeight, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -JPSpace.l)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(MapWishlistSheetText.selectAccessibility(name: item.name))
            .accessibilityValue(MapWishlistSheetText.selectedValue(order: order))
            .accessibilityHint(MapWishlistSheetText.selectHint)
            .accessibilityAddTraits(order != nil ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("map.wishSheet.select")
        } else {
            Color.clear
                .frame(width: MapWishlistSheet.selectWidth - JPSpace.l, height: MapWishlistSheet.markSize)
                .accessibilityHidden(true)
        }
    }

    /// 予報を待つ行か（Pro かどうか読んでいる間の観光スポット）。待つ間は字の代わりに薄い棒（後から字が替わって跳ねない）
    private func waitsForWeather(_ item: SavedSpotsMap.Item) -> Bool {
        guard weather == .unknown, case .official = item.target else { return false }
        return true
    }

    private func secondLine(_ item: SavedSpotsMap.Item, line: String?, distance: String?) -> some View {
        SpotDistanceLine(distance: distance) { detailLine(item, line: line) }
            .font(JPFont.mono(12))
    }

    @ViewBuilder
    private func detailLine(_ item: SavedSpotsMap.Item, line: String?) -> some View {
        if waitsForWeather(item) {
            Capsule()
                .fill(WebTheme.border)
                .frame(width: 120, height: 10)
                .padding(.vertical, 3)
        } else if let text = line ?? item.subtitle {
            Text(text)
                .foregroundStyle(WebTheme.text2)
                .lineLimit(1)
        }
    }

    private func thumbnail(_ item: SavedSpotsMap.Item) -> some View {
        Group {
            if let url = item.imageURL {
                SpotThumbImage(url: url, fallbackURL: item.imageFallbackURL)
            } else {
                // 写真の無い場所は地図のピンと同じカメラの印（空の枠にしない）
                Image(systemName: "camera.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .frame(width: MapWishlistSheet.thumbSize, height: MapWishlistSheet.thumbSize)
        .background(WebTheme.surface3)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        .accessibilityHidden(true)
    }

    /// 右の丸。選んだら真鍮の塗りに墨の番号（色だけで言わない——数も出す）
    @ViewBuilder
    private func mark(order: Int?) -> some View {
        if let order {
            Text("\(order)")
                .font(JPFont.number(13, weight: .semibold, relativeTo: .footnote))
                .foregroundStyle(WebTheme.accentText)
                .frame(width: MapWishlistSheet.markSize, height: MapWishlistSheet.markSize)
                .background(WebTheme.accentFill, in: Circle())
        } else {
            Circle()
                .stroke(WebTheme.muted2, lineWidth: 1.5)
                .frame(width: MapWishlistSheet.markSize, height: MapWishlistSheet.markSize)
        }
    }

    private func linkRow(_ title: String, systemImage: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                Image(systemName: systemImage)
                    .font(.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .frame(width: MapWishlistSheet.thumbSize)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.text)
                Spacer(minLength: JPSpace.xs)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .webTappable(width: false)
            .padding(.vertical, JPSpace.xxs)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: - 旅行プラン

    @ViewBuilder
    private var planList: some View {
        switch plans.status {
        case .loading:
            JPLoadingState(kind: .rows)
        case .failed:
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Text(MapWishlistSheetText.plansFailed)
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.text)
                Button {
                    Task { await plans.load(environment: environment) }
                } label: {
                    Text(MapWishlistSheetText.retry)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.accent)
                        .webTappable(width: false, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, JPSpace.xs)
        case .loaded:
            VStack(spacing: 0) {
                if plans.plans.isEmpty {
                    Text(MapWishlistSheetText.noPlansTitle)
                        .font(.subheadline)
                        .foregroundStyle(WebTheme.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, JPSpace.m)
                }
                ForEach(plans.plans) { plan in
                    planRow(plan).viewTypeBoundary()
                }
                linkRow(MapWishlistSheetText.allPlansLink, systemImage: "calendar", id: "map.wishSheet.allPlans") {
                    showAllPlans = true
                }
                    .viewTypeBoundary()
            }
        }
    }

    private func planRow(_ plan: TripPlan) -> some View {
        Button { open(plan.planId) } label: {
            HStack(spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.title.isEmpty ? L("無題のプラン", "Untitled plan") : plan.title)
                        .jpSystemFont(15, weight: .semibold)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(1)
                    Text(MapWishlistSheetText.planLine(plan))
                        .font(JPFont.mono(12))
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: MapWishlistSheet.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .accessibilityIdentifier("map.wishSheet.plan")
    }

    // MARK: - 作る

    /// 何も選んでいなければ行きたい場所を全部選んだ状態で、選んでいればその場所で、作る流れの日付の段を開く
    @ViewBuilder
    private var createCover: some View {
        if selectedItems.isEmpty {
            WishlistTripCreateCover(plans: plans) { planId in finishCreate(planId) }
        } else {
            TripCreateView(plans: plans, initial: SavedSpotsTrip.draftPlaces(selectedItems), startAtDates: true) { planId in
                finishCreate(planId)
            }
        }
    }

    private func startCreate() {
        pendingPlanId = nil
        asksToCreate = true
    }

    private func finishCreate(_ planId: String) {
        pendingPlanId = planId
        showCreate = false
    }

    private func open(_ planId: String) {
        detent = .large
        openedPlanId = planId
    }

    private func open(_ item: SavedSpotsMap.Item) {
        openedItem = item
        detent = .large
        showPlace = true
    }

    private func toggle(_ item: SavedSpotsMap.Item) {
        guard SavedSpotsTrip.canSelect(item) else { return }
        guard selection.toggle(item.key) else {
            toasts.show(SavedSpotsTrip.limitText, kind: .failure)
            return
        }
    }

    // MARK: - 読む

    private struct SpotReadKey: Equatable {
        let keys: Set<String>
        let attempt: Int
    }

    private struct WeatherKey: Equatable {
        let account: AuthStore.State
        let revision: Int
    }

    /// 行を作り直す合図: シートの中の画面で行きたいを外した、索引の読み具合が進んだ、写真が後から届いた、
    /// 起点を決め直した
    private struct LoadKey: Equatable {
        let keys: Set<String>
        let spotPhase: WishSpotIndex.Phase
        let spotCount: Int
        let photosKnown: Bool
        let round: Int
    }

    /// 離れて戻った: 起点が古いか、まだ無ければ決め直す。選んだ場所と順は鍵で持っているので残る。
    /// 決まるまで、行の順は動かさず距離だけ下げる
    private func renewOrigin() {
        guard !SavedSpotsNearest.isFresh(takenAt: origin?.takenAt, now: Date()) else { return }
        rows = SavedSpotsNearest.withoutDistance(rows)
        origin = nil
        originSettled = false
        originRound += 1
    }

    /// 観光スポットの索引を読む（地図が読んである分で足りていれば読まない）
    private func loadSpots() async {
        let service = environment.spots
        await WishSpotIndex.load(keys: keys, from: spotIndex,
                                 read: { try await service.readIndex(waitsForLatest: $0) },
                                 apply: { spotIndex.apply($0) })
    }

    /// 行きたい場所の行を作る（分け方はマイページの「地図で見る」と同じ・位置が分かっていれば近い順・写真をなめるのでメインの外で）
    private func loadItems() async {
        if !originSettled {
            let found = await SavedSpotsNearest.settle(here)
            // 待つ間に合図が変わった: 次の回が決める
            guard !Task.isCancelled else { return }
            origin = found
            originSettled = true
        }
        let keys = keys
        let photos = photos, photosKnown = photosKnown
        let index = spotIndex
        let from = origin?.coords
        let (made, ordered, phase) = await OffMain.run {
            let listing = index.listing(keys: keys)
            let split = SavedSpotsMap.split(places: ProfileSections.wantedPlaces(keys: keys, pool: photos),
                                            officialRows: listing.rows)
            return (split, SavedSpotsNearest.rows(split, from: from), listing.phase)
        }
        // 1度も読めていない間は骨組みのまま（撮影地の行だけ先に出して、あとから並びを変えない）
        guard !Task.isCancelled, phase != .firstRead else { return }
        now = Date()
        spotPhase = phase
        split = made
        splitPhotosKnown = photosKnown
        rows = ordered
        // 消えた行を選びにも残さない（ボタンの「N か所」と、作るプランの中身がずれる）
        selection.keep(only: Set(ordered.items.map(\.key)))
    }

    /// 天気は Pro の人だけ読む（光と天気の知らせと同じ口・サーバーが1時間控えている）。読めなければ日の入りだけ
    private func loadWeather() async {
        guard auth.userId != nil else {
            weather = auth.isResolving ? .unknown : .none
            return
        }
        let profile = try? await environment.profiles.myProfile()
        guard !Task.isCancelled else { return }
        guard profile?.isPro == true else {
            weather = .withoutForecast(profile)
            return
        }
        let forecast = try? await LightForecastService(api: environment.api).fetch()
        guard !Task.isCancelled else { return }
        weather = forecast.map(Weather.loaded) ?? .none
    }

    /// 行の高さ（板 18c の 68）・写真の四角（52・角 10）・右の丸（24）と、その当たりの幅
    static let rowHeight: CGFloat = 68
    static let thumbSize: CGFloat = 52
    static let markSize: CGFloat = 24
    static let selectWidth: CGFloat = markSize + JPSpace.l * 2
}

extension MapWishlistSheet {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = MapWishlistSheet
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("loads", D.type { (v: V) in v.loads }),
            ("pages", D.type { (v: V) in v.pages }),
            ("page", D.type { (v: V) in v.page }),
            ("tabs", D.type { (v: V) in v.tabs }),
            ("tabButton", D.type { (v: V, a: MapWishlistSheetText.Tab, b: String) in v.tabButton(a, title: b) }),
            ("wishes", D.type { (v: V) in v.wishes }),
            ("row", D.type { (v: V, a: SavedSpotsMap.Item, b: LightForecast.Place?) in v.row(a, forecast: b) }),
            ("placeButton", D.type { (v: V, a: SavedSpotsMap.Item, b: LightForecast.Place?) in v.placeButton(a, forecast: b) }),
            ("nameLine", D.type { (v: V, a: SavedSpotsMap.Item, b: Bool) in v.nameLine(a, opens: b) }),
            ("selectButton", D.type { (v: V, a: SavedSpotsMap.Item) in v.selectButton(a) }),
            ("secondLine", D.type { (v: V, a: SavedSpotsMap.Item, b: String?, c: String?) in v.secondLine(a, line: b, distance: c) }),
            ("detailLine", D.type { (v: V, a: SavedSpotsMap.Item, b: String?) in v.detailLine(a, line: b) }),
            ("thumbnail", D.type { (v: V, a: SavedSpotsMap.Item) in v.thumbnail(a) }),
            ("mark", D.type { (v: V, a: Int?) in v.mark(order: a) }),
            ("linkRow", D.type { (v: V, a: String, b: String, c: String, d: @escaping () -> Void) in v.linkRow(a, systemImage: b, id: c, action: d) }),
            ("planList", D.type { (v: V) in v.planList }),
            ("planRow", D.type { (v: V, a: TripPlan) in v.planRow(a) }),
            ("createCover", D.type { (v: V) in v.createCover }),
        ]
    }
}
