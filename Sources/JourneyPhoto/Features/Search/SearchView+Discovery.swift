import SwiftUI

/// 探すの最初の画面（発見の段・場所の札・積む画面）。2026-12-24 に `SearchView.swift` から分けた（札 #1059）。
extension SearchView {

    /// 電波が無いときの上の帯（2026-11-12 判断・第2章「画面の状態とそろえ」）。前に読めた撮影スポットと
    /// 写真はそのまま探せる（画面は閉じない）。「もう一度」は引き下げと同じ読み直し
    @ViewBuilder
    var offlineBand: some View {
        if connectivity.isOffline {
            JPStateBand(kind: .offline, title: JPStateBand.offlineTitle,
                        message: L("前に見た観光スポットと写真だけを出しています",
                                   "Showing photo spots and photos you've already seen"),
                        isBusy: isReloading, actionIdentifier: "search.offline.retry") {
                Task { await reloadAll() }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
    }

    // MARK: - 発見

    @ViewBuilder
    func discoverySection(_ section: SearchDiscovery.Section) -> some View {
        switch section {
        case .places: placesSection.viewTypeBoundary()
        case .recentSpots:
            SearchRecentSpotsSection(spots: recentSpots, open: openDestination,
                                     onRemove: { slug in
                                         let left = RecentSpotsStore().remove(slug, userId: auth.userId)
                                         recentSpotSlugs = left
                                         refreshRecentSpots(in: officialSpots, slugs: left)
                                     },
                                     onRemoveAll: {
                                         RecentSpotsStore().removeAll(userId: auth.userId)
                                         recentSpotSlugs = []
                                         recentSpots = []
                                     })
        case .sights:
            SearchSightsSection(tiles: placeCounts.seasonTiles(month: month), open: openDestination)
                .opacity(connectivity.isOffline && officialSpots.isEmpty ? 0.45 : 1)
        case .dayParts:
            // 押すと、検索の後の絞り込みと同じ時間帯で絞った結果へ移る
            SearchDayPartsSection(parts: SearchDayPartsSection.shown(available: availableDayParts),
                                  covers: model.dayPartCovers, photosLoaded: model.hasLoaded,
                                  onSelect: { model.select(dayPart: $0) })
        case .quiz: quizSection.viewTypeBoundary()
        case .spots: popularSpots.viewTypeBoundary()
        case .featured: featured.viewTypeBoundary()
        case .colors: colors.viewTypeBoundary()
        case .seasonal: seasonal.viewTypeBoundary()
        case .gear: gear.viewTypeBoundary()
        case .composition: SearchCompositionSection()
        }
    }

    /// 近くの観光スポットの1行と「場所から探す」（札 #797・案A）。近くの1行と場所の段の間は 24（案の模型）
    var placesSection: some View {
        VStack(alignment: .leading, spacing: JPSpace.xl) {
            // 索引が無い（圏外で読めていない）間は、近くの一覧を作れないので薄く出す
            SearchNearRow(unavailable: officialSpots.isEmpty && spotIndexLoad == .failed) { openDestination(.near) }
            VStack(alignment: .leading, spacing: JPSpace.s) {
                SearchPlacesSection(prefectures: PlaceTilePicker.pick(month: month, counts: placeViews),
                                    counts: spotIndexLoad == .loading ? nil : placeCounts.prefectures,
                                    loading: spotIndexLoad == .loading, countries: CountriesEntry.make(load: spotIndexLoad, hasSpots: !officialSpots.isEmpty,
                                                                   abroad: placeCounts.prefectures == nil ? nil : placeCounts.abroad),
                                    open: openDestination)
                // 索引が読めなかった（電波はある）ときだけ帯。圏外は上の電波なしの帯が言う（帯を2本重ねない）
                if spotIndexLoad == .failed, !connectivity.isOffline {
                    JPStateBand(kind: .partial, title: L("観光スポットを読み込めませんでした", "Couldn't load spots"),
                                message: L("写真と撮影地はそのまま探せます", "You can still search photos and places"),
                                isBusy: spotIndexRetrying, actionIdentifier: "search.spotIndex.retry", action: retrySpotIndex)
                        .padding(.horizontal, JPSpace.gutter)
                }
            }
        }
    }

    /// 最近見た観光スポットの行を作り直す（索引にある物だけ・消された物と下書きは出さない・`RecentSpotsStore.shown`）
    func refreshRecentSpots(in spots: [OfficialSpot], slugs: [String]? = nil) {
        let next = RecentSpotsStore.shown(slugs ?? recentSpotSlugs, in: spots)
        if next != recentSpots { recentSpots = next }
    }

    /// 最近見た所と県を開いた回数を読み直す（画面に戻ったとき・人が替わったとき）
    func refreshPlaceMemory() {
        placeViews = PrefectureViewLog().counts(userId: auth.userId)
        let slugs = RecentSpotsStore().slugs(userId: auth.userId)
        recentSpotSlugs = slugs
        refreshRecentSpots(in: officialSpots, slugs: slugs)
    }

    /// 写真を出すために詳細を重ねる行: 候補の観光スポットの上位4つ（欄を押している間）と、最近見た観光スポット（候補は2つ、段は全部）
    var placePhotoNeeds: [OfficialSpot] {
        let hits = suggesting ? (suggestions?.spots.map(\.spot) ?? []) : []
        return SpotDetailNeeds.indexOnly(hits + recentSpots)
    }

    /// 積む。候補からは焦点を外してから（キーボードを下ろし、戻ったときに最初の画面か結果に戻る）
    func openDestination(_ target: SearchDestination) {
        fieldFocused = false
        PlaceListProbe.shared.beginStarving()
        if PlaceListProbe.form.thin {
            // 箱は押した時に1回だけ作る（行き先のクロージャの中では作らない）
            destinationBox = PageBox(target: target, input: pageInput)
        } else if PlaceListProbe.form.path {
            SearchRoutes.shared.push?(.page(target))
        } else {
            destination = target
        }
    }

    /// 積む画面へ渡す索引と写真（今の値）
    var pageInput: SpotPageInput {
        SpotPageInput(spots: officialSpots, photos: model.everything,
                      photosKnown: SpotScreen.photosKnown(loadFailed: model.loadFailed || !model.hasLoaded, photos: model.everything))
    }

    /// 最初の画面の段と候補から積む画面（`SearchDestination`）。候補は焦点を外してから積む。
    /// 測り用の枝だけ: 3つの形を切り替える（起動の間は変わらない）
    @ViewBuilder
    func withDestinations(_ content: some View) -> some View {
        if PlaceListProbe.form.thin {
            content
                .navigationDestination(item: $destinationBox) { box in
                    let _ = PlaceListProbe.shared.hit(.searchClosure)
                    SearchPageHost(box: box)
                }
                // 積んだあとに届いた索引と写真を、箱を通して渡す
                .onChange(of: pageInput) { _, next in destinationBox?.update(next) }
        } else if PlaceListProbe.form.path {
            content.navigationDestination(for: SearchRoute.self) { route in
                let _ = PlaceListProbe.shared.hit(.searchClosure)
                switch route {
                case .page(let target):
                    destinationView(target)
                case .spot(let id):
                    if let spot = officialSpots.first(where: { $0.spotId == id }) {
                        let input = pageInput
                        SpotPage(spot: spot, spots: input.spots, photos: input.photos, photosKnown: input.photosKnown)
                            .equatable()
                    }
                }
            }
        } else {
            content.navigationDestination(item: $destination) { target in
                let _ = PlaceListProbe.shared.hit(.searchClosure)
                destinationView(target)
            }
        }
    }

    func destinationView(_ target: SearchDestination) -> some View { Self.page(target, pageInput) }

    /// 積む画面の中身（薄い画面の中身も同じ物を使う）
    @ViewBuilder
    static func page(_ target: SearchDestination, _ input: SpotPageInput) -> some View {
        let spots = input.spots, photos = input.photos, known = input.photosKnown
        switch target {
        case .prefecture(let p, let city, let filter):
            PlaceSpotListView(kind: .prefecture(p, city: city), spots: spots, photos: photos, photosKnown: known, initialFilter: filter)
                .equatable()
        case .filtered(let filter):
            PlaceSpotListView(kind: .filtered(filter), spots: spots, photos: photos, photosKnown: known)
                .equatable()
        case .near:
            PlaceSpotListView(kind: .near, spots: spots, photos: photos, photosKnown: known)
                .equatable()
        case .matched(let q, let slugs):
            PlaceSpotListView(kind: .matched(query: q, slugs: slugs), spots: spots, photos: photos, photosKnown: known)
                .equatable()
        case .prefectures:
            PrefectureGridView(spots: spots, photos: photos, photosKnown: known)
        case .countries:
            CountryGridView(spots: spots, photos: photos, photosKnown: known)
        case .spot(let slug):
            if let spot = spots.first(where: { $0.slug == slug }) {
                SpotPage(spot: spot, spots: spots, photos: photos, photosKnown: known)
                    .equatable()
            }
        case .person(let userId):
            UserProfileView(userId: userId)
        case .screenshots:
            ScreenshotPlacesView()
        }
    }

    /// 測り用の枝だけ（`-JPPlaceListAuto YES`）: 索引が届いたら、自分で北海道の一覧を積む
    func autoOpenPrefecture() async {
        guard PlaceListProbe.form.auto, await PlaceListAuto.wait(until: { isOnScreen && !officialSpots.isEmpty }) else { return }
        await PlaceListAuto.pause()
        guard PlaceListProbe.shared.slot(.list).count == 0 else { return }
        openDestination(.prefecture("北海道"))
    }
}
