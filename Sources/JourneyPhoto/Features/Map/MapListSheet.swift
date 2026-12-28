import SwiftUI

/// 地図の「リストで見る」のシート（2026-12-11 判断・札 #875 の案4）。「観光スポット」（近い順）と「県ごと」を切り替える。
///
/// 前は地図の上の「地図 / スポット / リスト」の札の中身だった。シートにまとめたあと、`PhotoMapView`（2,400 行）から
/// 分けた（見た目と動きは同じ）。県の開け閉め・詳細を読む深さは地図の側が持つ——シートを閉じて開き直しても残す
struct MapListSheet: View {

    @ObservedObject var model: PhotoMapViewModel
    /// 取れた現在地（近い順の起点。無ければ地図の中心）
    let here: Photo.Coords?
    /// 県の開閉。**押した県**だけを持つ（押した県は起点が動いても押したまま）
    @Binding var regionOpen: [String: Bool]
    /// 起点の県として一度でも開いた県。**起点が替わっても閉じない**——閉じると、
    /// その県から開いていた詳細が元の行ごと消えてその場で閉じる
    @Binding var autoOpenedRegions: Set<String>
    /// 詳細（丸写真）を読む深さ（頭から何行・`SpotDetailNeeds.ListDepth`）。
    /// 分けた置き場の詳細の和が予算を超えたあと、**見えた行の頁と次の頁まで**だけ読む（2026-10-08）
    @Binding var spotListDepth: SpotDetailNeeds.ListDepth
    @Binding var regionListDepth: SpotDetailNeeds.ListDepth
    /// 写真を読み直す（「もう一度」）
    let retry: () -> Void

    @EnvironmentObject private var environment: AppEnvironment
    /// 押した行の観光スポットの箱（行は頁を持たない・`PageBox`）
    @State private var opened: PageBox<SpotDestination>?
    /// 写真の詳細で自動の結びを外した・戻した（`SpotLinkRevision`・#425）。行の枚数と県の段を読み直す
    @ObservedObject private var linkRevision = SpotLinkRevision.shared

    /// 2026-12-14 軽量化・札 #899: 「観光スポット」の行と「県ごと」の段は、入力（索引、写真、語、種類、別名、結び、起点）が
    /// 変わったときだけ作り直す。前は描き直すたびに（行が1つ見えるたびにも）全部の観光スポットと写真を突き合わせていた。
    /// 初めて描くときにその場で作るので、中身は前と同じ
    @State private var spotRowsMemo = DerivedMemo<ListKey, [OfficialSpotList.Row]>()
    @State private var sectionsMemo = DerivedMemo<ListKey, [RegionList.Section]>()

    /// 一覧を作る入力。「観光スポット」の行は種類を使わないので `category` は nil で作る
    struct ListKey: Equatable {
        let spots: [OfficialSpot]
        let photos: [Photo]
        let query: String
        let category: String?
        let aliases: [String: [String]]
        let links: SpotPhotoLinks
        let center: Photo.Coords?
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // いま効いている絞り込み（2026-12-11 確かめ役の指摘: シートに出ていないと、一覧が少ない訳が分からない）
                filterRows
                switch model.listMode {
                case .spots: spotsArea
                case .regions: listArea
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .boxedDestination(item: $opened, input: pageInput)
            .jpSheetHeader(closeIdentifier: "map.list.close", background: WebTheme.sheet) {
                listModePicker
            } trailing: {
                EmptyView()
            }
        }
        // シートの上では、アプリの下の知らせ（`RootView`）が隠れるので、ここにも置く（行の「行きたい」の旗）
        .sheetToasts(tabMoves: false, bottom: JPSpace.l)
        .jpSheetDetents([.medium, .large])
        .presentationBackground(WebTheme.sheet)
        .presentationCornerRadius(JPRadius.xl)
        .presentationDragIndicator(.visible)
    }

    /// 開く頁へ渡す索引と写真（今の値）
    private var pageInput: SpotPageInput {
        SpotPageInput(spots: model.officialSpots, photos: model.photos, photosKnown: model.photosKnown)
    }

    private func openPage(_ spot: OfficialSpot) {
        opened = .opening(.spot(SpotPageTarget(spot: spot)), over: opened, with: pageInput)
    }

    /// いま効いている絞り込みの行（「「人物」で絞り込み中 ×」）。地図の欄・種類の丸と同じ値（`PhotoMapViewModel.listFilters`）。
    /// 「観光スポット」の一覧では種類の行を出さない（種類で絞れるのは写真だけ。出すと観光スポットも絞れていると読める）。
    /// **外れるのは「×」の周り 44pt だけ**——行の字を押しただけで外れない（2026-12-11 見直しの指摘）。黒地の上なので字は白、× は text-3
    @ViewBuilder
    private var filterRows: some View {
        let filters = model.listFilters
        if !filters.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(filters) { filter in
                    HStack(spacing: 0) {
                        Text(PhotoMapViewModel.filterLine(filter.name))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.text)
                            .lineLimit(1)
                        Button {
                            model.clear(filter)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(WebTheme.text3)
                                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("「\(filter.name)」の絞り込みを外す", "Clear “\(filter.name)” filter"))
                        .accessibilityIdentifier("map.list.filter.clear")
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: WebTheme.minTapTarget)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("map.list.filter")
                }
            }
            .padding(.horizontal, JPSpace.m)
        }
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

    /// リスト・札の中の「読めなかった」と「もう一度」
    private var loadFailedListNote: some View {
        HStack(spacing: 8) {
            listNote(PhotoMapView.loadFailedText)
            RetryButton(isBusy: model.isLoading, compact: true) { retry() }
        }
    }

    // MARK: - 観光スポット（近い順・板 04c 案A）

    /// 撮影スポットを近い順に（`OfficialSpotList`）。起点は現在地、無ければ地図の中心
    @ViewBuilder
    private var spotsArea: some View {
        let center = here ?? model.visibleFrame.map { Photo.Coords(lat: $0.latitude, lng: $0.longitude) }
        // 上の欄（「撮影地・スポット名で絞る」）で打った語は、地図のピンと同じく名前で当てる
        // 種類の名前を打った回は名前に当てない（`textQuery`・地図のピンと同じ）
        // 「写真がまだ無い所」で絞っている間は、写真の無い観光スポットだけを並べる（地図のピンと同じ・頁29 案5）
        let rowsKey = ListKey(spots: model.listSpots, photos: model.photos, query: model.textQuery, category: nil,
                              aliases: model.spotAliases, links: model.photoLinks, center: center)
        let rows = spotRowsMemo.value(for: rowsKey) {
            let spots = model.matchedListSpots()
            return OfficialSpotList.rows(spots, photos: model.photos, from: center, links: model.photoLinks)
        }
        // 丸写真の詳細を読む行（分けた置き場の索引だけの行のうち、頭から今の絞り込みでの深さまで）。
        // 詳細の和が小さいうちはどれも重ね済みで空——通信しない（`SpotDetailNeeds`・2026-10-08）
        let detailNeeds = SpotDetailNeeds.mapSpotList(
            rows, through: spotListDepth.depth(query: model.query, category: model.category))
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // 起点が何かを言う（現在地か地図の中心か）。v2: 真鍮の眉ラベルと消えていく線（黒地の上）
                JPEyebrowLine(spotsHeading(hasHere: here != nil, hasCenter: center != nil))
                // 写真が読めなかった回は、各行の「写真 0枚」が本当の0ではないと言う
                // （「県ごと」は `listNotes` で言っていた）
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
                                message: ErrorBanner.defaultMessage, isBusy: model.isLoading) { retry() }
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
                            Button { openPage(row.spot) } label: {
                                spotRow(row)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("map.spotRow")
                            .spotWishFlag(row.spot)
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
                Text(L("公開中の観光スポットだけ（いまは\(rows.count)か所）。",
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

    // MARK: - 県ごと（都道府県ごと）

    /// 撮影スポットと写真を**都道府県ごとのまとまり**にする（`RegionList`・owner の提案 2026-09-28）。
    /// いまいる県（現在地、無ければ地図の中心）を先頭にして開き、ほかの県は閉じて件数だけ。
    /// 県の先頭にその県で撮られた写真を横に並べ（**写真が主役**）、下に撮影スポットの行
    /// （「観光スポット」と同じ行・近い順）。
    ///
    /// 絞り込みは上の欄とカテゴリだけ効かせる。**地図の見えている範囲では切らない**
    /// （全国を県で並べる札なので）。座標の無い写真も「県・国に分けられない写真」に入る。
    /// 種類は写真だけに効く（観光スポットの行は残す・地図のピンと同じ・2026-12-11 案4）
    @ViewBuilder
    private var listArea: some View {
        let center = here ?? model.visibleFrame.map { Photo.Coords(lat: $0.latitude, lng: $0.longitude) }
        // 「写真がまだ無い所」の間は写真の段を出さない（写真のピンを隠すのと同じ・頁29 案5）
        let listPhotos = model.hidesPhotos ? [] : model.photos
        let sectionsKey = ListKey(spots: model.listSpots, photos: listPhotos, query: model.textQuery,
                                  category: model.activeCategory, aliases: model.spotAliases, links: model.photoLinks,
                                  center: center)
        let sections = sectionsMemo.value(for: sectionsKey) {
            RegionList.sections(photos: listPhotos, spots: model.listSpots,
                                query: model.textQuery, category: model.activeCategory,
                                aliases: model.spotAliases, links: model.photoLinks, from: center)
        }
        let currentId = sections.first(where: \.isCurrent)?.id
        // 開いている県の撮影スポットの行を並ぶ順につないだもの。丸写真の詳細は頭から `regionListDepth` 行だけ読む
        // （閉じた県は描かないので読まない・`SpotDetailNeeds`・2026-10-08）
        let openRows = SpotDetailNeeds.mapRegionRows(sections, isOpen: isOpen)
        let detailNeeds = SpotDetailNeeds.listed(
            openRows, through: regionListDepth.depth(query: model.query, category: model.category))
        let filtering = !MapSearch.fold(model.textQuery).isEmpty || model.activeCategory != nil || model.hidesPhotos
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
                // **失敗と空を分ける**（`listEmpty`）。空に警告の三角と「もう一度」を出さない
                switch PhotoMapView.listEmpty(loadFailed: model.loadFailed, photosEmpty: model.photos.isEmpty,
                                      filtering: filtering) {
                case .failed:
                    ErrorBanner(title: PhotoMapView.loadFailedText, message: ErrorBanner.defaultMessage,
                                isBusy: model.isLoading) { retry() }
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
            // 重ねたら鍵が空になって止まる（「観光スポット」と同じ）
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
                // 写真も読めていない回は上の行の「もう一度」が両方を読み直す（2つ並べない）
                if !model.loadFailed {
                    RetryButton(isBusy: model.isLoading, compact: true) { retry() }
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
        // （「観光スポット」で「読めない」記号になった穴・`spotsArea` の注記）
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
                    Button { openPage(row.spot) } label: {
                        spotRow(row)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map.regionSpotRow")
                    .spotWishFlag(row.spot)
                    .onAppear {
                        guard let index = openRows.firstIndex(where: { $0.spotId == row.id }) else { return }
                        let next = regionListDepth.seen(index, query: model.query, category: model.category)
                        if next != regionListDepth { regionListDepth = next }
                    }
                }
            }
        }
    }

    /// 見出しの「いまいる県」の札の字。現在地が無ければ地図の中心から決めている（「観光スポット」の見出しと同じ言い分け）
    private func currentTagText(_ section: RegionList.Section) -> String {
        here != nil ? (section.key.isCountry ? L("いまいる国", "You're here") : L("いまいる県", "You're here"))
            : L("地図の中心", "Map center")
    }

    /// その県で撮られた写真を横に並べる。押すと写真の詳細。
    /// **高さをそろえ、幅は写真の形のまま**（切らない・2026-12-28 owner）。右端まで流して、横に送れることを見せる
    private func regionPhotos(_ photos: [Photo]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: JPSpace.xxs) {
                ForEach(photos) { photo in
                    NavigationLink {
                        PhotoDetailView(photo: photo, context: photos)
                    } label: {
                        DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                                aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                                alignment: photo.gridAlignment,
                                                assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                            .frame(width: Self.regionPhotoWidth(photo.aspectRatio), height: Self.regionPhotoHeight)
                            .clipShape(RoundedRectangle(cornerRadius: JPRadius.field))
                            .contentShape(RoundedRectangle(cornerRadius: JPRadius.field))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(photo.accessibilityText)
                }
            }
        }
        .contentMargins(.trailing, JPSpace.m, for: .scrollContent)
        .frame(height: Self.regionPhotoHeight)
        // 一覧の右の余白へ張り出す（画面の右端まで流す）
        .padding(.trailing, -JPSpace.m)
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xxs)
    }

    /// 県の写真の高さ
    nonisolated static let regionPhotoHeight: CGFloat = 132

    /// 県の写真の幅（写真の形のまま）。押せる幅 44 は割らない。縦横比の無い写真は正方形、
    /// 横に細長い写真は1枚で行を埋めないよう高さの 2.5 倍まで
    nonisolated static func regionPhotoWidth(_ aspect: Double?) -> CGFloat {
        let width = regionPhotoHeight * CGFloat(aspect ?? 1)
        return min(max(width, WebTheme.minTapTarget), regionPhotoHeight * 2.5)
    }
}
