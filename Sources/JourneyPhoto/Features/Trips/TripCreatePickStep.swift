import SwiftUI

// MARK: - ① 行き先を選ぶ

struct TripCreatePickStep: View {

    @ObservedObject var model: TripCreateModel
    let next: () -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore
    @ToastSender private var toasts

    @State private var index: [OfficialSpot] = []
    /// 索引の鍵の表（行の写真を引く）。索引と一緒に入れる
    @State private var lookup: TripPlanText.SpotLookup?
    @State private var places: [DerivedSpot.Place] = []
    @State private var loaded = false
    @State private var failed = false
    /// 「もう一度試す」で読み直す
    @State private var attempt = 0
    /// 「スクショから見つける」（見つかった場所を、この行き先に足す）
    @State private var showScreenshots = false
    /// 名前で探す欄（「場所を足す」のシートと同じ探し方・2026-12-22）
    @State private var query = ""
    @State private var aliases: [String: [String]] = [:]
    /// 打った字の結果。まだ探し終えていない間は nil（「見つかりません」と先に言わない）
    @State private var results: SearchResults?
    /// 0件のときの「もしかして」（探すと同じ計算・`SpotSuggest`）
    @State private var didYouMean = SpotSuggest.Found()
    /// 行きたい場所の一覧の控え（打つたび・選ぶたびに作り直さない）
    @State private var wishedMemo = DerivedMemo<WishedKey, Wished>()

    private struct SearchResults {
        let query: String
        let rows: [TripDraft.Place]
    }

    private struct WishedKey: Equatable {
        let keys: Set<String>
        let index: [OfficialSpot]
        let places: [DerivedSpot.Place]
    }

    private struct Wished {
        let choices: [TripPlanText.Choice]
        let rows: [TripDraft.Place]
        let ids: Set<String>
    }

    private var wished: Wished {
        wishedMemo.value(for: WishedKey(keys: wishlist.spotIds, index: index, places: places)) {
            let choices = TripPlanText.choices(wishlistKeys: wishlist.spotIds, places: places, index: index)
            let rows = choices.map { TripDraft.place(for: $0.item, index: index, places: places) }
            return Wished(choices: choices, rows: rows, ids: Set(rows.map(\.id)))
        }
    }

    private var searching: Bool { TripPlanSearch.isSearching(query) }

    /// 探し直す合図（字・材料が届いた・行きたい場所が変わった）
    private struct SearchNeed: Hashable {
        let query: String
        let loaded: Bool
        let index: Int
        let places: Int
        let aliases: Int
        let wished: Int
    }

    private var searchNeed: SearchNeed {
        SearchNeed(query: query, loaded: loaded, index: index.count, places: places.count, aliases: aliases.count, wished: wished.rows.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                Text(L("行き先を選ぶ", "Choose places"))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                // 読めなかったときは「0」と言わない（実際より少ない数を出さない）
                TripCreateTabs(tab: $model.tab, wishlistCount: loaded && !(failed && wished.rows.isEmpty) ? wished.rows.count : nil)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.s)

            switch model.tab {
            case .wishlist:
                ScrollView {
                    VStack(alignment: .leading, spacing: JPSpace.s) {
                        PeopleSearchField(query: $query, placeholder: TripPlanSearch.placeholder,
                                          identifier: "tripCreate.search")
                        if searching {
                            searchList
                        } else {
                            VStack(spacing: 0) {
                                if model.resumed { resumedRow }
                                ScreenshotEntryRow { showScreenshots = true }
                                extraList
                            }
                            wishlistList
                        }
                    }
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.bottom, JPSpace.xl)
                }
                .scrollDismissesKeyboard(.interactively)
            case .photos:
                TripPickerView(model: model.picker)
            case .map:
                TripMapPickView(trip: model, map: model.map, index: index, loaded: loaded, retry: reload)
            }
        }
        .webScreen()
        .navigationTitle(L("旅行プランを作る", "New trip"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 閉じるは左上（2026-11-13 owner 承認・#187・右上は決める操作だけ）
            ToolbarItem(placement: .cancellationAction) {
                SheetCloseButton().disabled(model.saving)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: next) {
                Text(Self.nextTitle(count: model.count))
                    .jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            .disabled(model.count == 0)
            .opacity(model.count == 0 ? TripStyle.disabledOpacity : 1)
            .accessibilityIdentifier("tripCreate.next")
            .jpBottomBar()
        }
        .navigationDestination(isPresented: $showScreenshots) { ScreenshotPlacesView(trip: model) }
        .task { aliases = await environment.spots.fetchAliases() }
        // 台帳を全部なめるので、字か材料が変わったときだけ主スレッドの外で探す（次の字を打ったら前の分は取り消す）。
        // 探し直す間は前の結果を出したまま（打つたびに消えて出直さない）
        .task(id: searchNeed) {
            guard searching, loaded else {
                results = nil
                return
            }
            let query = query, choices = wished.choices, index = index, places = places, aliases = aliases
            let found = await OffMain.run {
                let groups = TripPlanSearch.groups(query: query, wanted: choices, index: index, aliases: aliases)
                return (groups.wanted + groups.spots).map { TripDraft.place(for: $0.item, index: index, places: places) }
            }
            guard !Task.isCancelled else { return }
            results = SearchResults(query: query, rows: found)
        }
        .task(id: attempt) {
            guard !loaded else { return }
            let fetchedIndex = try? await environment.spots.fetchIndex()
            let fetchedPhotos = try? await environment.gallery.fetchPhotos()
            // 撮影地の行は公開の写真を全部なめるので、主スレッドの外で作る（2026-12-14 軽量化・札 #899）。
            // 作り終えてから索引と一緒に入れる（それまでは今どおり読み込み中の骨組み）
            var fetchedPlaces: [DerivedSpot.Place]?
            if let fetchedPhotos {
                let snapshot = hidden.snapshot
                fetchedPlaces = await OffMain.run { DerivedSpot.allMergedBySlug(in: snapshot.visible(fetchedPhotos)) }
            }
            if let fetchedIndex {
                lookup = await OffMain.run { TripPlanText.SpotLookup(fetchedIndex) }
                index = fetchedIndex
            }
            if let fetchedPlaces { places = fetchedPlaces }
            failed = fetchedIndex == nil || fetchedPhotos == nil
            loaded = true
        }
    }

    @ViewBuilder
    private var wishlistList: some View {
        let rows = wished.rows
        if !loaded {
            JPLoadingState(kind: .rows)
        } else if rows.isEmpty && failed {
            ErrorBanner(title: L("行きたい場所を読み込めませんでした", "Couldn't load your saved places"),
                        message: Labels.Common.checkConnection, retry: reload)
        } else if rows.isEmpty {
            EmptyState(title: L("行きたい場所はまだありません", "No saved places yet"),
                       message: L("上の欄で観光スポットを探すか、写真を見て選べます",
                                  "Search for photo spots above, or pick by photo."),
                       actionTitle: L("写真から選ぶ", "Pick by photo"),
                       action: { model.tab = .photos })
                .padding(.top, JPSpace.l)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(L("いくつでも選べます。押し直すと外れます", "Pick as many as you like. Tap again to deselect."))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.bottom, JPSpace.xs)
                // 見えている行の写真だけを読む
                LazyVStack(spacing: 0) { ForEach(rows) { choiceRow($0) } }
            }
        }
    }

    /// 「もう一度試す」
    private func reload() {
        loaded = false
        failed = false
        attempt += 1
    }

    /// 前回の続きから始めたとき。「最初から選ぶ」は押し間違えても、知らせの「元に戻す」で戻せる
    private var resumedRow: some View {
        HStack(spacing: JPSpace.s) {
            Text(L("前回選んだ場所が残っています", "Your last picks are still here"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                let draft = model.draft
                model.startOver()
                toasts.show(L("選んだ場所を外しました", "Cleared your picks"), undo: ToastCenter.Undo(
                    title: L("元に戻す", "Undo"), failure: L("元に戻せませんでした", "Couldn't undo")) {
                        model.startOver()
                        model.resume(draft)
                        return true
                    })
            } label: {
                Text(L("最初から選ぶ", "Start over"))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityIdentifier("tripCreate.startOver")
        }
    }

    /// 行きたい場所に無い、足した場所と選んだ場所（スクショ・探す欄・写真から・地図で囲む・前回の続き）。
    /// 行きたい場所にある分は下の一覧に出るので、ここには出さない
    private var extraList: some View {
        ForEach(TripPlanSearch.extraRows(found: model.found, picked: model.picked, listed: wished.ids)) { choiceRow($0) }
    }

    /// 打っている間の結果と、その下の「選んだ場所」（結果に出ている分は重ねない）
    @ViewBuilder
    private var searchList: some View {
        let rows = results?.rows ?? []
        // 「もしかして」を出している間だけ（探している途中に、選んだ所を「選んだ場所」から外さない）
        let close = loaded && rows.isEmpty && results?.query == query ? TripPlanSearch.choices(didYouMean.spots(for: query))
            .map { TripDraft.place(for: $0.item, index: index, places: places) } : []
        // 前の字が0件だった間に次の字を打った回は、探し終えるまで「見つかりません」と言わない
        if !loaded || results == nil || (rows.isEmpty && results?.query != query) {
            JPLoadingState(kind: .rows)
        } else if rows.isEmpty && index.isEmpty && failed {
            ErrorBanner(title: L("観光スポットを読み込めませんでした", "Couldn't load photo spots"),
                        message: Labels.Common.checkConnection, retry: reload)
        } else if rows.isEmpty {
            Text(TripPlanSearch.noResults(query))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tripCreate.noResults")
                .findsCloseSpots(query, in: index, into: $didYouMean)
            if !close.isEmpty { section(SpotSuggest.heading, close) }
        } else {
            LazyVStack(spacing: 0) { ForEach(rows) { choiceRow($0) } }
        }
        let chosen = TripPlanSearch.extraRows(found: [], picked: model.picked, listed: Set((rows + close).map(\.id)))
        if !chosen.isEmpty { section(L("選んだ場所", "Selected"), chosen) }
    }

    /// 小さな見出しと行（「もしかして」「選んだ場所」）
    private func section(_ title: String, _ rows: [TripDraft.Place]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, JPSpace.xs)
            LazyVStack(spacing: 0) { ForEach(rows) { choiceRow($0) } }
        }
    }

    /// 行の左の絵に渡す観光スポット。読み終えても索引が無ければ読めなかった回なので、待たずに印を出す
    nonisolated static func photos(for place: TripDraft.Place, lookup: TripPlanText.SpotLookup?, loaded: Bool) -> [OfficialSpot]? {
        TripPlanText.photoSpots(for: [place.item], lookup: lookup, failed: loaded)
    }

    private func choiceRow(_ place: TripDraft.Place) -> some View {
        TripChoiceRow(place: place, spots: Self.photos(for: place, lookup: lookup, loaded: loaded),
                      isOn: model.isSelected(place.id),
                      locked: model.isFull && !model.isSelected(place.id)) {
            if model.toggle(place) {
                // 行きたい場所に無い所は覚えておく（外しても行が残り、押し直せば戻せる）
                if !wished.ids.contains(place.id) { model.remember(place) }
            } else {
                toasts.show(L("選べるのは\(TripPicker.pickMax)か所までです",
                              "You can pick up to \(TripPicker.pickMax) places."), kind: .failure)
            }
        }
    }

    /// 「5 か所で次へ」（0 のときは「次へ」）
    nonisolated static func nextTitle(count: Int) -> String {
        guard count > 0 else { return L("次へ", "Next") }
        return L("\(count)か所で次へ", count == 1 ? "Next with 1 place" : "Next with \(count) places")
    }
}

/// 「行きたい場所 12 ｜ 写真から ｜ 地図で囲む」（選んでいるタブは真鍮の字と下線・owner の好み「選んでいるタブ＝真鍮」）。
/// 大きな文字や狭い画面で入らないときは横に送れる
struct TripCreateTabs: View {
    @Binding var tab: TripCreateModel.Tab
    let wishlistCount: Int?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.l) {
                item(.wishlist, L("行きたい場所", "Want to go"), count: wishlistCount, identifier: "tripCreate.tab.wishlist")
                item(.photos, L("写真から", "By photo"), count: nil, identifier: "tripCreate.tab.photos")
                item(.map, TripMapLasso.tabTitle, count: nil, identifier: "tripCreate.tab.map")
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
    }

    private func item(_ value: TripCreateModel.Tab, _ title: String, count: Int?, identifier: String) -> some View {
        let on = tab == value
        return Button { tab = value } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(on ? JPFont.bodyEmphasis : JPFont.body)
                if let count {
                    Text("\(count)").font(JPFont.meta)
                }
            }
            .foregroundStyle(on ? WebTheme.accent : WebTheme.text2)
            .lineLimit(1)
            .frame(minHeight: WebTheme.minTapTarget)
            .overlay(alignment: .bottom) {
                if on { Rectangle().fill(WebTheme.accent).frame(height: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// 選ぶ行（板 TripPlanPick: 48 の写真か印 → 名前（撮影スポットは明朝）・県と市 → 選んだ印）
struct TripChoiceRow: View {
    let place: TripDraft.Place
    /// 写真を出す観光スポット（`TripPlanText.photoSpots`）。nil は索引を読んでいる
    let spots: [OfficialSpot]?
    let isOn: Bool
    let locked: Bool
    /// 2行目を差し替える（DM の会話から作る下書きの「撮影スポット · 送られた写真から」・2026-11-12）。nil は県と市
    var detail: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                TripPickThumb(item: place.item, spots: spots)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(place.isSpot ? JPFont.rowTitle : JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    } else if let region = place.regionLabel {
                        Text(region)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    } else if !place.isSpot {
                        Text(L("撮影地", "Photo location"))
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                Spacer(minLength: JPSpace.xs)
                TripPickMark(isOn: isOn)
            }
            .padding(.vertical, JPSpace.xs)
            .frame(minHeight: TripStyle.pickRowMinHeight)
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .opacity(locked ? 0.5 : 1)
        .accessibilityLabel([place.name, detail ?? place.regionLabel].compactMap { $0 }.joined(separator: L("、", ", ")))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(isOn ? L("押すと外します", "Tap to deselect") : L("押すと選びます", "Tap to select"))
        .accessibilityIdentifier("tripCreate.choice")
    }
}
