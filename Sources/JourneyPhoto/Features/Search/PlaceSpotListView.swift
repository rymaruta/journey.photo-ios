import SwiftUI
import UIKit

/// 探すの「場所から探す」の一覧（札 #797・2026-12-02・案A の模型の「一覧」）。
///
/// - **県の一覧**（`prefecture`）: 場所の札・47都道府県・候補の県から。市町村の候補からは、その市町村だけ（`city`）
/// - **国の一覧**（`country`・2026-12-23）: 国の札から。頭に国旗と「観光スポット一覧　230か所」、種類のチップ（その国に多い順）。
///   季節のチップ、名前で絞る欄、並びは置かない（owner の絵。代表の観光スポットを先頭にした おすすめ順）
/// - **季節の一覧**（`filtered`）: 「季節で探す」の札・候補の季節から。上に県のチップ（全国と多い県から8つ）
/// - **近くの一覧**（`near`）: 「近くの観光スポット」から。開いたときに位置を聞く（まだ聞いていなければ）。
///   頭に「いまから回る」（`NowRouteEntryRow`）
/// - **当たった観光スポット**（`matched`）: 候補の観光スポットの「すべて見る」から
///
/// 並び（上から）: 題と件数 → 名前で絞る欄 → 季節のチップ → 件数と並び → 場所の札の行（`PlaceSpotRow`）。
/// 季節のチップは今の季節から（12月なら 冬、春、夏、秋、雪景色、桜、紅葉）、0件のチップは出さない（`SpotListRules.chips`）。
/// 並びは おすすめ・近い順・名前順（`SpotListSort`）。近い順は選んだときに位置を聞き、許されなければ おすすめ のまま知らせる。
/// 右上の「地図で見る」は、いま出している一覧だけを並べた地図（`SpotListMapView`・2026-12-22）。
/// **観光スポットの頁から戻ったら、見ていた位置・絞り込み・並びはそのまま**（画面が持ち続ける・`SpotListState`）。
/// 並びは次に開いたときも同じ（近い順は覚えない・`SpotListSortStore`）
struct PlaceSpotListView: View {

    typealias Kind = SpotListKind

    let kind: Kind
    /// 探すが持っている観光スポットの索引（空なら自分で読む）
    let spots: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool
    /// 開いたときに選んでおく季節のチップ（候補の「京都 紅葉」から）
    var initialFilter: SpotListFilter?
    /// 県を開いた回数に数えるか（場所の札6つの選び方・`PrefectureViewLog`）。
    /// スタンプ帳から開いたときは数えない（探すで「よく見る県」と言えるのは、探すから開いた回だけ・2026-12-02 判断）
    var countsView = true

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @ToastSender private var toasts
    @Environment(PlaceListProbe.openURLPath) private var openURL
    @StateObject private var location = CurrentLocation()
    @State private var state = SpotListState()
    /// 季節の一覧の県のチップ（nil は全国）
    @State private var prefectureChip: String?
    /// 自分で読んだ索引（`spots` が空のとき）・詳細を重ねた索引
    @StateObject private var index = SpotIndexHolder()
    @State private var aliases: [String: [String]] = [:]
    @State private var depth = SpotDetailNeeds.ListDepth()
    /// 近い順を選んで、位置を待っている
    @State private var awaitingNearest = false
    /// 開いたときの一度だけの準備（並びを読む・県を開いた回数を数える）
    @State private var prepared = false
    /// みんなの「行きたい」（県の一覧の頭の3つ・2026-11-11 撮影スポットを払うの②。数が無ければ置かない）
    @State private var wants = SpotWants.ListTop()
    /// 出す物（範囲の件数・チップ・行）。入力が替わったときだけ主スレッドの外で作る（`SpotListBuild`）
    @State private var built: SpotListBuild?
    /// 探すから渡された索引が替わった回数（配列を比べずに作り直す合図）
    @State private var spotsGeneration = 0

    /// 開いている先（押した時だけ立つ。行は頁を持たない・`SpotPageTarget`）
    @State private var opened: Opened?
    /// 直す前の形の「地図で見る」（測り用の枝だけ）
    @State private var legacyMap: SpotListMap?
    @State private var legacyShowMap = false

    /// 一覧から開く先: 押した行の観光スポットか、「地図で見る」（押したときの一覧の写し）
    fileprivate enum Opened: Hashable {
        case spot(SpotPageTarget)
        case map(SpotListMap)

        private var key: String? {
            if case .spot(let target) = self { return target.id }
            return nil
        }
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }
        func hash(into hasher: inout Hasher) { hasher.combine(key) }
    }

    private var month: Int { Calendar.current.component(.month, from: Date()) }
    private var source: [OfficialSpot] { index.spots ?? spots }

    private var here: Photo.Coords? {
        if case .located(let latitude, let longitude) = location.state {
            return Photo.Coords(lat: latitude, lng: longitude)
        }
        return nil
    }

    /// 作り直す合図（自分で読んだ索引・探すの索引・別名のどれかが替わったら）
    private var buildInput: SpotListBuild.Input {
        SpotListBuild.Input(kind: kind, state: state, prefectureChip: prefectureChip, month: month, here: here,
                            generation: index.generation, spotsGeneration: spotsGeneration,
                            hasSource: !source.isEmpty, aliasesCount: aliases.count)
    }

    /// 画面に出す物。県の一覧は「今月いちばん行きたい」を出すか決まるまで、読み込み中のまま（`SpotWants.ListTop`）
    private var ready: SpotListBuild? {
        if case .prefecture = kind, !wants.isDecided { return nil }
        return built
    }

    var body: some View {
        let _ = PlaceListProbe.shared.hit("list")
        let _ = PerfChangeLog.note(Self.self)
        let _ = trackInputs()
        let list = ready ?? SpotListBuild()
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                // 読み終えるまでは件数を出さない（「0件」が出てから数に跳ねていた・2026-12-12）
                header(total: ready == nil ? nil : list.total)
                if showsFilterBox(total: list.total) {
                    SearchBox(prompt: filterPrompt, text: $state.name, identifier: "placeList.field")
                        .padding(.horizontal, JPSpace.gutter)
                        .padding(.top, JPSpace.xs)
                        .padding(.bottom, JPSpace.xxs)
                }
                chips(list)
                if sortable, list.total > 0 { sortBar(count: list.rows.count) }
                content(list)
            }
            .padding(.bottom, JPSpace.screenEnd)
            // 型の境目（札 #1068・`viewTypeBoundary`）。一覧の行は切らない: `LazyVStack` が行の数を先に数えられるままにする
            .viewTypeBoundary()
        }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("placeList.list")
        .webScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(PlaceListBar(canMap: !list.rows.isEmpty) { openMap(list.rows) })
        .modifier(destinations)
        .viewTypeBoundary()
        .onAppear(perform: prepare)
        .onAppear(perform: watchObjects)
        .task { if spots.isEmpty { await index.load(environment: environment) } }
        .task { aliases = await environment.spots.fetchAliases() }
        .task {
            guard case .prefecture = kind, !wants.isDecided else { return }
            let file = await environment.spotWants.file()
            guard !Task.isCancelled else { return }
            wants.decide(file)
        }
        .task {
            guard case .prefecture = kind, !wants.isDecided else { return }
            try? await Task.sleep(nanoseconds: UInt64(SpotWants.ListTop.longestWait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            wants.decide(nil)
        }
        // 入力（絞り込み・並び・県のチップ・現在地・索引）が替わったときだけ、主スレッドの外で作り直す。
        // 作っている間は前の行を出したまま（ちらつかせない）。次の字を打ったら前の分は取り消す（`OffMain.run`）
        .task(id: buildInput) {
            let input = buildInput, rows = source, names = aliases
            let next = await OffMain.run { SpotListBuild.make(rows, input: input, aliases: names) }
            guard !Task.isCancelled else { return }
            built = next
        }
        // 見えた所までの行の写真（索引だけの行は写真を持たない）。重ねたら鍵が空になって止まる
        .task(id: SpotDetailNeeds.key(detailNeeds(list.rows))) {
            let needs = detailNeeds(list.rows)
            guard !needs.isEmpty else { return }
            let merged = await environment.spots.withDetails(source, for: needs)
            guard !Task.isCancelled else { return }
            index.replace(SpotDetailNeeds.overlay(source, with: merged))
        }
        .onChange(of: spots.count) { _, _ in spotsGeneration += 1 }
        .onChange(of: location.state) { _, next in locationChanged(next) }
        .onChange(of: state.sort) { _, sort in SpotListSortStore().save(sort, userId: auth.userId) }
    }

    /// body が読む物の、前の描画との違いを数える（測り用の枝だけ）。body が読まない `opened` などは、読むと見張る物が増えるので入れない
    private func trackInputs() {
        let probe = PlaceListProbe.shared
        probe.track("openURL", openURL)
        probe.track("kind", kind)
        probe.track("spots", spots)
        probe.track("photos", photos)
        probe.track("photosKnown", photosKnown)
        probe.track("state", state)
        probe.track("prefectureChip", prefectureChip)
        probe.track("aliases", aliases)
        probe.track("depth", depth)
        probe.track("wants", wants)
        probe.track("built", built)
        probe.track("spotsGeneration", spotsGeneration)
        probe.track("index.spots", index.spots)
        probe.track("location.state", location.state)
    }

    private func watchObjects() {
        let probe = PlaceListProbe.shared
        probe.watch("environment", environment)
        probe.watch("auth", auth)
        probe.watch("location", location)
        probe.watch("index", index)
    }

    /// 行き先（測り用の枝だけ: 直す前は「地図で見る」の `isPresented`、直した形は `item` が1つ）
    private var destinations: some ViewModifier {
        PlaceListDestinations(opened: $opened, legacyShowMap: $legacyShowMap) { target in
            switch target {
            case .spot(let target):
                SpotPage(spot: target.spot, spots: source, photos: photos, photosKnown: photosKnown)
                    .equatable()
            case .map(let map):
                SpotListMapView(list: map, source: source, photos: photos, photosKnown: photosKnown)
            }
        } legacyMap: {
            if let legacyMap {
                SpotListMapView(list: legacyMap, source: source, photos: photos, photosKnown: photosKnown)
            }
        }
    }

    // MARK: - 頭

    private var title: String {
        switch kind {
        case .prefecture(let p, let city): return city ?? PrefectureAreas.displayName(p)
        case .country(let country): return country
        case .filtered(let filter): return Self.filteredTitle(filter)
        case .near: return L("近くの観光スポット", "Spots near you")
        case .matched(let query, _): return L("「\(query)」", "\"\(query)\"")
        }
    }

    /// 季節の一覧の題。季節は「冬に楽しめる観光スポット」（札の「冬に楽しめる」と同じ言い方）、見どころは「桜の観光スポット」
    nonisolated static func filteredTitle(_ filter: SpotListFilter) -> String {
        switch filter {
        case .season(let s): return L("\(s.label)に楽しめる観光スポット", "Spots to enjoy in \(s.label.lowercased())")
        case .sight(let s): return L("\(s.label)の観光スポット", "\(s.label) spots")
        }
    }

    /// 「観光スポット 75件」
    nonisolated static func countLine(_ n: Int) -> String {
        L("観光スポット \(n.formatted())か所", n == 1 ? "1 spot" : "\(n.formatted()) spots")
    }

    private func header(total: Int?) -> some View {
        HStack(spacing: JPSpace.m) {
            if case .country(let country) = kind { CountryFlagImage(country: country, width: 60) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(subline(total: total))
                    .font(JPFont.footnote.monospacedDigit())
                    .foregroundStyle(WebTheme.text2)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xxs)
        .padding(.bottom, JPSpace.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("placeList.header")
    }

    private func subline(total: Int?) -> String {
        // 数がまだ分からない間は「観光スポット」だけ（0件と読めないように）
        let count = total.map(Self.countLine) ?? L("観光スポット", "Spots")
        switch kind {
        case .prefecture(let p, .some):
            return PrefectureAreas.displayName(p) + "\u{3000}" + count
        case .country:
            let list = L("観光スポット一覧", "All spots")
            return total.map { list + "\u{3000}" + CountryText.count($0) } ?? list
        case .near:
            return L("現在地から近い順", "Closest first")
        default:
            return count
        }
    }

    /// いま出している一覧（絞り込みのあと）だけの地図を、この画面の先に開く
    private func openMap(_ rows: [SpotListRules.Row]) {
        let map = SpotListMap(rows: rows.map(\.spot), kind: kind, state: state, prefectureChip: prefectureChip, source: source)
        guard !PlaceListProbe.legacy else {
            legacyMap = map
            legacyShowMap = true
            return
        }
        opened = .map(map)
    }

    private var sortable: Bool {
        if case .prefecture = kind { return true }
        return false
    }

    private func showsFilterBox(total: Int) -> Bool {
        switch kind {
        case .near, .country: return false
        default: return total > 0
        }
    }

    private var filterPrompt: String {
        switch kind {
        case .prefecture(let p, let city):
            let place = city ?? PrefectureAreas.displayName(p)
            return L("\(place)の観光スポットを名前で絞る", "Filter \(place) spots by name")
        default:
            return L("観光スポットの名前で絞る", "Filter spots by name")
        }
    }

    // MARK: - チップと並び

    @ViewBuilder
    private func chips(_ list: SpotListBuild) -> some View {
        switch kind {
        case .prefecture:
            if list.seasonChips.count > 1 {
                chipRow {
                    ForEach(list.seasonChips) { chip in
                        PillChip(title: chip.label, count: chip.count, selected: chip.filter == state.filter) {
                            state.choose(chip.filter)
                        }
                        .id("placeList.chip.\(chip.id)")
                        .accessibilityIdentifier("placeList.chip.\(chip.id)")
                    }
                }
            }
        case .country:
            // 「すべて」のほかに2つ以上あるときだけ（種類が1つなら絞っても同じ）
            if list.categoryChips.count > 2 {
                chipRow(L("種類で絞る", "Filter by type")) {
                    ForEach(list.categoryChips) { chip in
                        PillChip(title: chip.label, selected: chip.category == state.category, fill: .brass) {
                            state.category = chip.category
                        }
                        .id("placeList.chip.\(chip.id)")
                        .accessibilityIdentifier("placeList.chip.\(chip.id)")
                    }
                }
            }
        case .filtered:
            if !list.prefectureChips.isEmpty {
                chipRow {
                    PillChip(title: L("全国", "All Japan"), count: list.total, selected: prefectureChip == nil) {
                        prefectureChip = nil
                    }
                    .accessibilityIdentifier("placeList.chip.all")
                    ForEach(list.prefectureChips, id: \.prefecture) { item in
                        PillChip(title: PrefectureAreas.displayName(item.prefecture), count: item.count,
                                 selected: prefectureChip == item.prefecture) {
                            prefectureChip = item.prefecture
                        }
                        .accessibilityIdentifier("placeList.chip.\(item.prefecture)")
                    }
                }
            }
        case .near, .matched:
            EmptyView()
        }
    }

    private func chipRow<Content: View>(_ spoken: String = L("季節で絞る", "Filter by season"),
                                        @ViewBuilder _ content: () -> Content) -> some View {
        let chips = content()
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JPSpace.xs) { chips }
                    .padding(.horizontal, JPSpace.gutter)
            }
            // 戻ったときに選んでいるチップが見える所まで送る
            .onAppear { proxy.scrollTo("placeList.chip.\(state.category ?? state.filter?.id ?? "all")", anchor: .center) }
        }
        .padding(.vertical, JPSpace.xxs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spoken)
    }

    private func sortBar(count: Int) -> some View {
        HStack {
            Text(L("\(count.formatted())か所", count == 1 ? "1 spot" : "\(count.formatted()) spots"))
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
            Spacer()
            Menu {
                ForEach(SpotListSort.allCases) { sort in
                    Button { choose(sort) } label: {
                        if sort == state.sort {
                            Label(sort.label, systemImage: "checkmark")
                        } else {
                            Text(sort.label)
                        }
                        Text(sort.detail)
                    }
                    .accessibilityIdentifier("placeList.sort.\(sort.rawValue)")
                }
            } label: {
                HStack(spacing: 4) {
                    Text(L("並び: \(state.sort.label)", "Sort: \(state.sort.label)"))
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text2)
                .frame(minHeight: WebTheme.minTapTarget)
                .padding(.leading, JPSpace.s)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("placeList.sort")
        }
        .padding(.horizontal, JPSpace.gutter)
    }

    /// 並びを選んだ。近い順は位置が要る（まだ聞いていなければ聞く。許されなければ おすすめ のまま知らせる）
    private func choose(_ sort: SpotListSort) {
        guard sort == .nearest, here == nil else {
            awaitingNearest = false
            state.sort = sort
            return
        }
        awaitingNearest = true
        location.locate()
        if location.state == .denied { locationChanged(.denied) }
    }

    private func locationChanged(_ next: CurrentLocation.State) {
        switch next {
        case .located:
            if awaitingNearest { state.sort = .nearest }
            awaitingNearest = false
        case .denied:
            guard awaitingNearest else { return }
            awaitingNearest = false
            toasts.show(L("位置情報がオフのため、おすすめ順のままです", "Location is off, so the list stays in recommended order"),
                        kind: .info, actionTitle: L("設定を開く", "Open Settings")) {
                // 設定でオンにして戻ったら、選んだとおり近い順に並ぶ（`CurrentLocation.handle(status:)`）
                awaitingNearest = true
                openSettings()
            }
        case .failed:
            guard awaitingNearest else { return }
            awaitingNearest = false
            toasts.show(L("現在地が分かりませんでした。もう一度お試しください", "Couldn't find your location. Please try again"),
                        kind: .failure)
        default:
            break
        }
    }

    // MARK: - 中身

    @ViewBuilder
    private func content(_ list: SpotListBuild) -> some View {
        let shown = list.rows
        if source.isEmpty && index.failed {
            ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection, isBusy: index.loading) {
                Task { await index.load(environment: environment, force: true) }
            }
            .padding(.top, JPSpace.l)
        } else if source.isEmpty || nearWaiting || ready == nil {
            JPLoadingState(kind: .places)
        } else if case .near = kind, location.state == .denied {
            nearDenied
        } else if case .near = kind, location.state == .failed {
            // 現在地が分からなかった（屋内で測れないなど）。「近くに無い」とは言わず、その場で測り直す
            ErrorBanner(title: L("現在地が分かりませんでした", "Couldn't find your location"),
                        message: L("少し待ってから、もう一度お試しください", "Wait a moment and try again")) {
                location.locate()
            }
            .padding(.top, JPSpace.l)
        } else if list.total == 0 {
            emptyScope
        } else if shown.isEmpty {
            EmptyState(icon: "line.3.horizontal.decrease.circle",
                       title: L("当てはまる観光スポットはありません", "No matching spots"),
                       message: noMatchMessage(total: list.total),
                       actionTitle: L("絞り込みを外す", "Clear filters"),
                       actionIdentifier: "placeList.unfilter") {
                state.clearFilters()
                prefectureChip = nil
            }
        } else {
            nowRouteEntry(nearestKm: shown.first?.km)
            // 絞っていない県の一覧の頭に「今月いちばん行きたい」3つ（並びの既定は変えない）
            if case .prefecture = kind, state.filter == nil, state.name.isEmpty { wantsTop(shown) }
            if PlaceListProbe.legacy {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, row in
                    NavigationLink {
                        OfficialSpotView(spot: row.spot, spots: source, photos: photos, photosKnown: photosKnown)
                    } label: {
                        PlaceSpotRow(spot: row.spot, km: showsDistance ? row.km : nil, abroad: kind.isCountry)
                            .padding(.horizontal, JPSpace.gutter)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("placeList.row")
                    .spotWishFlag(row.spot, inset: JPSpace.gutter)
                    .onAppear {
                        PlaceListProbe.shared.hit("rowAppear")
                        let next = depth.seen(i, query: depthKey, category: nil)
                        if next != depth { depth = next }
                    }
                }
            } else {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, row in
                    Button { opened = .spot(SpotPageTarget(spot: row.spot)) } label: {
                        PlaceSpotRow(spot: row.spot, km: showsDistance ? row.km : nil, abroad: kind.isCountry)
                            .padding(.horizontal, JPSpace.gutter)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("placeList.row")
                    .spotWishFlag(row.spot, inset: JPSpace.gutter)
                    .onAppear {
                        PlaceListProbe.shared.hit("rowAppear")
                        let next = depth.seen(i, query: depthKey, category: nil)
                        if next != depth { depth = next }
                    }
                }
            }
            Text(L("\(shown.count.formatted())か所", shown.count == 1 ? "1 spot" : "\(shown.count.formatted()) spots"))
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
                .frame(maxWidth: .infinity)
                .padding(.vertical, JPSpace.l)
        }
    }

    /// 近くの一覧の頭の「いまから回る」（現在地が分かっていて、回れる近さに観光スポットがあるときだけ）
    @ViewBuilder
    private func nowRouteEntry(nearestKm: Double?) -> some View {
        if case .near = kind, let here, let nearestKm, nearestKm <= NowRoute.farKm {
            NowRouteEntryRow(here: here, spots: source, photos: photos, photosKnown: photosKnown)
        }
    }

    /// 「今月いちばん行きたい」3つ（数が無ければ置かない・`SpotWants.areaTop`）
    @ViewBuilder
    private func wantsTop(_ shown: [SpotListRules.Row]) -> some View {
        let top = SpotWants.areaTop(wants.file, slugs: shown.map(\.spot.slug))
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                JPEyebrowLine(L("今月いちばん行きたい", "Most wanted this month"))
                    .padding(.bottom, JPSpace.xs)
                ForEach(Array(top.enumerated()), id: \.element.slug) { index, entry in
                    if let row = shown.first(where: { $0.spot.slug == entry.slug }) {
                        wantsTopRow(row.spot, rank: index + 1, count: entry.n)
                        .viewTypeBoundary()
                    }
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.s)
            .padding(.bottom, JPSpace.m)
        }
    }

    /// 「今月いちばん行きたい」の1行（測り用の枝だけ: 直す前の形と切り替える）
    @ViewBuilder
    private func wantsTopRow(_ spot: OfficialSpot, rank: Int, count: Int) -> some View {
        if PlaceListProbe.legacy {
            NavigationLink {
                OfficialSpotView(spot: spot, spots: source, photos: photos, photosKnown: photosKnown)
            } label: {
                wantsTopFace(spot, rank: rank, count: count)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("spotIndex.wantsTop")
        } else {
            Button { opened = .spot(SpotPageTarget(spot: spot)) } label: { wantsTopFace(spot, rank: rank, count: count) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("spotIndex.wantsTop")
        }
    }

    private func wantsTopFace(_ spot: OfficialSpot, rank: Int, count: Int) -> some View {
        HStack(spacing: JPSpace.s) {
            Text("\(rank)")
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.accent)
                .frame(width: 24)
            Text(spot.name)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.foreground)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(SpotWants.count(count))
                .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                .foregroundStyle(WebTheme.text2)
        }
        .frame(minHeight: JPHeight.row)
        .contentShape(Rectangle())
    }

    private var showsDistance: Bool {
        if case .near = kind { return true }
        return state.sort == .nearest
    }

    /// 近くの一覧で、現在地を待っている間
    private var nearWaiting: Bool {
        guard case .near = kind else { return false }
        switch location.state {
        case .idle, .asking, .locating: return true
        default: return false
        }
    }

    /// 並びや絞り込みが替わったら、写真を読む深さを頭に戻す
    private var depthKey: String { "\(state.filter?.id ?? "")|\(state.category ?? "")|\(state.name)|\(state.sort.rawValue)|\(prefectureChip ?? "")" }

    private func detailNeeds(_ shown: [SpotListRules.Row]) -> [OfficialSpot] {
        SpotDetailNeeds.listed(shown.map(\.spot), through: depth.depth(query: depthKey, category: nil))
    }

    private func noMatchMessage(total: Int) -> String {
        let name = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = name.isEmpty ? "" : L("「\(name)」に合う名前はありません。", "No names match \"\(name)\". ")
        return head + L("絞り込みを外すと \(total.formatted())か所あります。", "Clear filters to see \(total.formatted()).")
    }

    @ViewBuilder
    private var emptyScope: some View {
        switch kind {
        case .near:
            EmptyState(icon: "location", title: L("近くに観光スポットはありません", "No spots nearby"),
                       message: L("\(Int(OfficialSpotIndex.nearbyMaxKm))km以内に観光スポットがありません。県から選ぶこともできます。",
                                  "No spots within \(Int(OfficialSpotIndex.nearbyMaxKm)) km. You can also pick a prefecture."))
            prefecturesLink
        case .country:
            EmptyState(icon: "mappin", title: L("まだ観光スポットがありません", "No spots yet"),
                       message: L("観光スポットは順に増やしています。ほかの国と地域から探せます。",
                                  "We're adding spots over time. Try another country or region."))
            NavigationLink {
                CountryGridView(spots: source, photos: photos, photosKnown: photosKnown)
            } label: {
                Text(L("すべての国と地域", "All countries and regions")).jpPillButton(.outline)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, JPSpace.xl)
            .accessibilityIdentifier("placeList.countries")
        default:
            // 観光スポットは編集部が載せる物で、投稿しても増えない（2026-12-02 確かめ役の指摘で「投稿すると載ります」をやめた）。
            // 行き先のあるボタンにする: ほかの都道府県を選ぶ（47都道府県）
            EmptyState(icon: "mappin", title: L("まだ観光スポットがありません", "No spots yet"),
                       message: L("観光スポットは順に増やしています。ほかの都道府県から探せます。",
                                  "We're adding spots over time. Try another prefecture."))
            prefecturesLink
        }
    }

    /// 位置を許していない（近くの一覧）
    @ViewBuilder
    private var nearDenied: some View {
        EmptyState(icon: "location.slash", title: L("位置情報がオフです", "Location is off"),
                   message: L("近い順に並べるには、設定で位置情報をオンにしてください。県から選ぶこともできます。",
                              "Turn on location in Settings, or pick a prefecture."),
                   actionTitle: L("設定を開く", "Open Settings"), actionIdentifier: "placeList.openSettings") {
            openSettings()
        }
        prefecturesLink
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    private var prefecturesLink: some View {
        NavigationLink {
            PrefectureGridView(spots: source, photos: photos, photosKnown: photosKnown)
        } label: {
            Text(L("47都道府県から選ぶ", "All 47 prefectures"))
                .jpPillButton(.outline)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.xl)
        .accessibilityIdentifier("placeList.prefectures")
    }

    // MARK: - 読み込み

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        // 国の一覧は並びを選べないので、県の一覧で選んだ並び（名前順など）を持ち込まない
        if !kind.isCountry { state.sort = SpotListSortStore().load(userId: auth.userId) }
        state.filter = initialFilter
        switch kind {
        case .prefecture(let p, _):
            if countsView { PrefectureViewLog().record(p, userId: auth.userId) }
        case .near:
            location.locate()
        default:
            break
        }
    }
}

/// **渡された値が同じなら、一覧を描き直さない**（2026-12-28）。
///
/// 県の一覧から観光スポットの頁を開いた直後に、主スレッドが数十秒から数分返らないことがあった。Mac で SwiftUI の答え
/// （`_printChanges`）を取ると、一覧の body は `@self` だけを理由に数百〜数千回走っていた: 一覧の状態も環境も変わらないのに、
/// 開いた側の行き先が同じ中身の一覧を作り直し続けていた。作る所は `.equatable()` を付ける（`SpotListRowTests` が見張る）。
/// 一覧自身の状態（絞り込み、並び、索引）が変わったときは、今までどおり描き直す
extension PlaceSpotListView: Equatable {
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        let same = lhs.kind == rhs.kind && lhs.photosKnown == rhs.photosKnown && lhs.initialFilter == rhs.initialFilter
            && lhs.countsView == rhs.countsView && lhs.spots == rhs.spots && lhs.photos == rhs.photos
        return PlaceListProbe.shared.compared("list", same)
    }
}

extension PlaceSpotListView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = PlaceSpotListView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("header", D.type { (v: V, a: Int?) in v.header(total: a) }),
            ("chips", D.type { (v: V, a: SpotListBuild) in v.chips(a) }),
            ("sortBar", D.type { (v: V, a: Int) in v.sortBar(count: a) }),
            ("content", D.type { (v: V, a: SpotListBuild) in v.content(a) }),
            ("nowRouteEntry", D.type { (v: V, a: Double?) in v.nowRouteEntry(nearestKm: a) }),
            ("wantsTopRow", D.type { (v: V, a: OfficialSpot) in v.wantsTopRow(a, rank: 1, count: 1) }),
            ("wantsTop", D.type { (v: V, a: [SpotListRules.Row]) in v.wantsTop(a) }),
            ("emptyScope", D.type { (v: V) in v.emptyScope }),
            ("nearDenied", D.type { (v: V) in v.nearDenied }),
            ("prefecturesLink", D.type { (v: V) in v.prefecturesLink }),
        ]
    }
}

/// 行き先の付け方の切り替え（測り用の枝だけ）。起動の間は変わらないので、画面は入れ替わらない
private struct PlaceListDestinations<Page: View, Map: View>: ViewModifier {
    @Binding var opened: PlaceSpotListView.Opened?
    @Binding var legacyShowMap: Bool
    @ViewBuilder let page: (PlaceSpotListView.Opened) -> Page
    @ViewBuilder let legacyMap: () -> Map

    @ViewBuilder
    func body(content: Content) -> some View {
        if PlaceListProbe.legacy {
            content.navigationDestination(isPresented: $legacyShowMap) { legacyMap() }
        } else {
            content.navigationDestination(item: $opened) { page($0) }
        }
    }
}

/// 上の帯（測り用の枝だけ: 付けない形と切り替える）
private struct PlaceListBar: ViewModifier {
    let canMap: Bool
    let openMap: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if PlaceListProbe.noToolbar {
            content
        } else {
            content.toolbar {
                ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: openMap) {
                        Text(L("地図で見る", "Map"))
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canMap)
                    .opacity(canMap ? 1 : 0.4)
                    .accessibilityIdentifier("placeList.map")
                }
            }
        }
    }
}
