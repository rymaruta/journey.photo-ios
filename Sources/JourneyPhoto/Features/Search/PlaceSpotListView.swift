import SwiftUI
import UIKit

/// 探すの「場所から探す」の一覧（札 #797・2026-12-02・案A の模型の「一覧」）。
///
/// - **県の一覧**（`prefecture`）: 場所の札・47都道府県・候補の県から。市町村の候補からは、その市町村だけ（`city`）
/// - **季節の一覧**（`filtered`）: 「季節で探す」の札・候補の季節から。上に県のチップ（全国と多い県から8つ）
/// - **近くの一覧**（`near`）: 「近くの観光スポット」から。開いたときに位置を聞く（まだ聞いていなければ）
/// - **当たった観光スポット**（`matched`）: 候補の観光スポットの「すべて見る」から
///
/// 並び（上から）: 題と件数 → 名前で絞る欄 → 季節のチップ → 件数と並び → 場所の札の行（`PlaceSpotRow`）。
/// 季節のチップは今の季節から（12月なら 冬、春、夏、秋、雪景色、桜、紅葉）、0件のチップは出さない（`SpotListRules.chips`）。
/// 並びは おすすめ・近い順・名前順（`SpotListSort`）。近い順は選んだときに位置を聞き、許されなければ おすすめ のまま知らせる。
/// **観光スポットの頁から戻ったら、見ていた位置・絞り込み・並びはそのまま**（画面が持ち続ける・`SpotListState`）。
/// 並びは次に開いたときも同じ（近い順は覚えない・`SpotListSortStore`）
struct PlaceSpotListView: View {

    enum Kind: Hashable {
        case prefecture(String, city: String? = nil)
        case filtered(SpotListFilter)
        case near
        case matched(query: String, slugs: [String])
    }

    let kind: Kind
    /// 探すが持っている観光スポットの索引（空なら自分で読む）
    let spots: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool
    /// 開いたときに選んでおく季節のチップ（候補の「京都 紅葉」から）
    var initialFilter: SpotListFilter?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var toasts: ToastCenter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var location = CurrentLocation()
    @State private var state = SpotListState()
    /// 見どころの一覧の県のチップ（nil は全国）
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
    @State private var wants: SpotWants.File?

    private var month: Int { Calendar.current.component(.month, from: Date()) }
    private var source: [OfficialSpot] { index.spots ?? spots }

    private var here: Photo.Coords? {
        if case .located(let latitude, let longitude) = location.state {
            return Photo.Coords(lat: latitude, lng: longitude)
        }
        return nil
    }

    /// この一覧の範囲の観光スポット（絞る前・下書きは除く）
    private var scoped: [OfficialSpot] {
        let published = source.filter { !$0.isDraft }
        switch kind {
        case .prefecture(let p, let city):
            return published.filter { spot in
                spot.region?.prefecture == p
                    && (city.map { c in spot.region?.city.map(SpotListRules.cityName) == c } ?? true)
            }
        case .filtered(let filter):
            return published.filter(filter.matches)
        case .near:
            guard let here else { return [] }
            return published.filter { spot in
                spot.coords.map { TravelDistance.kilometers(from: here, to: $0) <= OfficialSpotIndex.nearbyMaxKm } ?? false
            }
        case .matched(_, let slugs):
            let order = Dictionary(slugs.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            return published.filter { order[$0.slug] != nil }.sorted { (order[$0.slug] ?? 0) < (order[$1.slug] ?? 0) }
        }
    }

    private var rows: [SpotListRules.Row] {
        var base = scoped
        if case .filtered = kind, let p = prefectureChip { base = base.filter { $0.region?.prefecture == p } }
        switch kind {
        case .near:
            return SpotListRules.sorted(SpotListRules.named(base, query: state.name, aliases: aliases),
                                        by: .nearest, month: month, here: here)
        case .matched:
            // 候補と同じ並び（名前の頭で当たった物から）
            return SpotListRules.named(base, query: state.name, aliases: aliases).map { SpotListRules.Row(spot: $0, km: nil) }
        default:
            return SpotListRules.rows(base, state: state, month: month, here: here, aliases: aliases)
        }
    }

    var body: some View {
        let scope = scoped
        let shown = rows
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header(total: scope.count)
                if showsFilterBox(scope) {
                    SearchBox(prompt: filterPrompt, text: $state.name, identifier: "placeList.field")
                        .padding(.horizontal, JPSpace.gutter)
                        .padding(.top, JPSpace.xs)
                        .padding(.bottom, JPSpace.xxs)
                }
                chips(scope)
                if sortable, !scope.isEmpty { sortBar(count: shown.count) }
                content(scope: scope, shown: shown)
            }
            .padding(.bottom, JPSpace.screenEnd)
        }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("placeList.list")
        .webScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 題は中身の頭に大きく出す（案の模型）。上の帯には出さない（戻るの字と読み上げには `navigationTitle` を使う）
            ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) }
            ToolbarItem(placement: .topBarTrailing) {
                Button { TabRouter.shared.openMap(query: mapQuery) } label: {
                    Text(L("地図で見る", "Map"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("placeList.map")
            }
        }
        .onAppear(perform: prepare)
        .task { if spots.isEmpty { await index.load(environment: environment) } }
        .task { aliases = await environment.spots.fetchAliases() }
        .task {
            if case .prefecture = kind { wants = await environment.spotWants.file() }
        }
        // 見えた所までの行の写真（索引だけの行は写真を持たない）。重ねたら鍵が空になって止まる
        .task(id: SpotDetailNeeds.key(detailNeeds(shown))) {
            let needs = detailNeeds(shown)
            guard !needs.isEmpty else { return }
            let merged = await environment.spots.withDetails(source, for: needs)
            guard !Task.isCancelled else { return }
            index.replace(SpotDetailNeeds.overlay(source, with: merged))
        }
        .onChange(of: location.state) { _, next in locationChanged(next) }
        .onChange(of: state.sort) { _, sort in SpotListSortStore().save(sort, userId: auth.userId) }
    }

    // MARK: - 頭

    private var title: String {
        switch kind {
        case .prefecture(let p, let city): return city ?? PrefectureAreas.displayName(p)
        case .filtered(let filter): return Self.filteredTitle(filter)
        case .near: return L("近くの観光スポット", "Spots near you")
        case .matched(let query, _): return L("「\(query)」", "\"\(query)\"")
        }
    }

    /// 季節の一覧の題。季節は「冬の案内がある観光スポット」（案内が「冬季は通行止め」のこともある・`ShootingTime.Filter.spotsHeading`）、
    /// 見どころは「桜の観光スポット」
    nonisolated static func filteredTitle(_ filter: SpotListFilter) -> String {
        switch filter {
        case .season(let s): return L("\(s.label)の案内がある観光スポット", "Spots with \(s.label.lowercased()) notes")
        case .sight(let s): return L("\(s.label)の観光スポット", "\(s.label) spots")
        }
    }

    /// 「観光スポット 75件」
    nonisolated static func countLine(_ n: Int) -> String {
        L("観光スポット \(n.formatted())件", n == 1 ? "1 spot" : "\(n.formatted()) spots")
    }

    private func header(total: Int) -> some View {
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
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xxs)
        .padding(.bottom, JPSpace.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("placeList.header")
    }

    private func subline(total: Int) -> String {
        switch kind {
        case .prefecture(let p, .some):
            return PrefectureAreas.displayName(p) + "\u{3000}" + Self.countLine(total)
        case .near:
            return L("いる所から近い順", "Closest first")
        default:
            return Self.countLine(total)
        }
    }

    private var mapQuery: String? {
        switch kind {
        case .prefecture(let p, let city): return city ?? PrefectureAreas.shortName(p)
        default: return nil
        }
    }

    private var sortable: Bool {
        if case .prefecture = kind { return true }
        return false
    }

    private func showsFilterBox(_ scope: [OfficialSpot]) -> Bool {
        if case .near = kind { return false }
        return !scope.isEmpty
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
    private func chips(_ scope: [OfficialSpot]) -> some View {
        switch kind {
        case .prefecture:
            let list = SpotListRules.chips(scope, month: month)
            if list.count > 1 {
                chipRow {
                    ForEach(list) { chip in
                        PillChip(title: chip.label, count: chip.count, selected: chip.filter == state.filter) {
                            state.choose(chip.filter)
                        }
                        .id("placeList.chip.\(chip.id)")
                        .accessibilityIdentifier("placeList.chip.\(chip.id)")
                    }
                }
            }
        case .filtered:
            let list = SpotListRules.prefectureChips(scope)
            if !list.isEmpty {
                chipRow {
                    PillChip(title: L("全国", "All Japan"), count: scope.count, selected: prefectureChip == nil) {
                        prefectureChip = nil
                    }
                    .accessibilityIdentifier("placeList.chip.all")
                    ForEach(list, id: \.prefecture) { item in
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

    private func chipRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let chips = content()
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JPSpace.xs) { chips }
                    .padding(.horizontal, JPSpace.gutter)
            }
            // 戻ったときに選んでいるチップが見える所まで送る
            .onAppear { proxy.scrollTo("placeList.chip.\(state.filter?.id ?? "all")", anchor: .center) }
        }
        .padding(.vertical, JPSpace.xxs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("季節で絞る", "Filter by season"))
    }

    private func sortBar(count: Int) -> some View {
        HStack {
            Text(L("\(count.formatted())件", count == 1 ? "1 spot" : "\(count.formatted()) spots"))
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
                        kind: .info)
        case .failed:
            guard awaitingNearest else { return }
            awaitingNearest = false
            toasts.show(L("いる所が分かりませんでした。もう一度お試しください", "Couldn't find your location. Please try again"),
                        kind: .failure)
        default:
            break
        }
    }

    // MARK: - 中身

    @ViewBuilder
    private func content(scope: [OfficialSpot], shown: [SpotListRules.Row]) -> some View {
        if source.isEmpty && index.failed {
            ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection, isBusy: index.loading) {
                Task { await index.load(environment: environment, force: true) }
            }
            .padding(.top, JPSpace.l)
        } else if source.isEmpty || nearWaiting {
            JPLoadingState(kind: .places)
        } else if case .near = kind, location.state == .denied {
            nearDenied
        } else if case .near = kind, location.state == .failed {
            // いる所が分からなかった（屋内で測れないなど）。「近くに無い」とは言わず、その場で測り直す
            ErrorBanner(title: L("いる所が分かりませんでした", "Couldn't find your location"),
                        message: L("少し待ってから、もう一度お試しください", "Wait a moment and try again")) {
                location.locate()
            }
            .padding(.top, JPSpace.l)
        } else if scope.isEmpty {
            emptyScope
        } else if shown.isEmpty {
            EmptyState(icon: "line.3.horizontal.decrease.circle",
                       title: L("当てはまる観光スポットはありません", "No matching spots"),
                       message: noMatchMessage(total: scope.count),
                       actionTitle: L("絞り込みを外す", "Clear filters"),
                       actionIdentifier: "placeList.unfilter") {
                state.clearFilters()
                prefectureChip = nil
            }
        } else {
            // 絞っていない県の一覧の頭に「今月いちばん行きたい」3つ（並びの既定は変えない）
            if case .prefecture = kind, state.filter == nil, state.name.isEmpty { wantsTop(shown) }
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, row in
                NavigationLink {
                    OfficialSpotView(spot: row.spot, spots: source, photos: photos, photosKnown: photosKnown)
                } label: {
                    PlaceSpotRow(spot: row.spot, km: showsDistance ? row.km : nil)
                        .padding(.horizontal, JPSpace.gutter)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("placeList.row")
                .onAppear {
                    let next = depth.seen(i, query: depthKey, category: nil)
                    if next != depth { depth = next }
                }
            }
            Text(L("\(shown.count.formatted())件", shown.count == 1 ? "1 spot" : "\(shown.count.formatted()) spots"))
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
                .frame(maxWidth: .infinity)
                .padding(.vertical, JPSpace.l)
        }
    }

    /// 「今月いちばん行きたい」3つ（数が無ければ置かない・`SpotWants.areaTop`）
    @ViewBuilder
    private func wantsTop(_ shown: [SpotListRules.Row]) -> some View {
        let top = SpotWants.areaTop(wants, slugs: shown.map(\.spot.slug))
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                JPEyebrowLine(L("今月いちばん行きたい", "Most wanted this month"))
                    .padding(.bottom, JPSpace.xs)
                ForEach(Array(top.enumerated()), id: \.element.slug) { index, entry in
                    if let row = shown.first(where: { $0.spot.slug == entry.slug }) {
                        NavigationLink {
                            OfficialSpotView(spot: row.spot, spots: source, photos: photos, photosKnown: photosKnown)
                        } label: {
                            HStack(spacing: JPSpace.s) {
                                Text("\(index + 1)")
                                    .font(JPFont.rowTitle)
                                    .foregroundStyle(WebTheme.accent)
                                    .frame(width: 24)
                                Text(row.spot.name)
                                    .font(JPFont.bodyEmphasis)
                                    .foregroundStyle(WebTheme.foreground)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Text(SpotWants.count(entry.n))
                                    .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                                    .foregroundStyle(WebTheme.text2)
                            }
                            .frame(minHeight: JPHeight.row)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("spotIndex.wantsTop")
                    }
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.s)
            .padding(.bottom, JPSpace.m)
        }
    }

    private var showsDistance: Bool {
        if case .near = kind { return true }
        return state.sort == .nearest
    }

    /// 近くの一覧で、いる所を待っている間
    private var nearWaiting: Bool {
        guard case .near = kind else { return false }
        switch location.state {
        case .idle, .asking, .locating: return true
        default: return false
        }
    }

    /// 並びや絞り込みが替わったら、写真を読む深さを頭に戻す
    private var depthKey: String { "\(state.filter?.id ?? "")|\(state.name)|\(state.sort.rawValue)|\(prefectureChip ?? "")" }

    private func detailNeeds(_ shown: [SpotListRules.Row]) -> [OfficialSpot] {
        SpotDetailNeeds.listed(shown.map(\.spot), through: depth.depth(query: depthKey, category: nil))
    }

    private func noMatchMessage(total: Int) -> String {
        let name = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = name.isEmpty ? "" : L("「\(name)」に合う名前はありません。", "No names match \"\(name)\". ")
        return head + L("絞り込みを外すと \(total.formatted())件あります。", "Clear filters to see \(total.formatted()).")
    }

    @ViewBuilder
    private var emptyScope: some View {
        switch kind {
        case .near:
            EmptyState(icon: "location", title: L("近くに観光スポットはありません", "No spots nearby"),
                       message: L("\(Int(OfficialSpotIndex.nearbyMaxKm))km以内に観光スポットがありません。県から選ぶこともできます。",
                                  "No spots within \(Int(OfficialSpotIndex.nearbyMaxKm)) km. You can also pick a prefecture."))
            prefecturesLink
        default:
            EmptyState(icon: "mappin", title: L("まだ観光スポットがありません", "No spots yet"),
                       message: L("ここで撮った写真を投稿すると、撮影地として載ります。", "Post a photo taken here and it will show up."),
                       actionTitle: L("戻る", "Back"), actionIdentifier: "placeList.emptyBack") { dismiss() }
        }
    }

    /// 位置を許していない（近くの一覧）
    @ViewBuilder
    private var nearDenied: some View {
        EmptyState(icon: "location.slash", title: L("位置情報がオフです", "Location is off"),
                   message: L("近い順に並べるには、設定で位置情報をオンにしてください。県から選ぶこともできます。",
                              "Turn on location in Settings, or pick a prefecture."),
                   actionTitle: L("設定を開く", "Open Settings"), actionIdentifier: "placeList.openSettings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        prefecturesLink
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
        state.sort = SpotListSortStore().load(userId: auth.userId)
        state.filter = initialFilter
        switch kind {
        case .prefecture(let p, _):
            PrefectureViewLog().record(p, userId: auth.userId)
        case .near:
            location.locate()
        default:
            break
        }
    }
}
