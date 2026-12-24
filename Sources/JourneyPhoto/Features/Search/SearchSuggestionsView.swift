import SwiftUI

/// 探すの欄を押した後の候補（札 #797・2026-12-02・案A の模型 `.p-sug`）。結果の代わりに、欄に焦点がある間だけ出す。
///
/// **欄が空のとき**（並びは `blankSections`）: 最近の検索（`RecentSearchesSection`・無ければ見出しごと出さない）→
/// 近くの観光スポット → スクショから見つける → 場所から探す（札の6つと同じ県のチップと「47都道府県」）→ 季節 →
/// 最近見た観光スポット（2つ）。
/// 2026-12-23 判断（札 #1055 の行14）: 最近の検索はいちばん下に在り、キーボードの裏に隠れやすかったので、いちばん上へ移した
///
/// **打っている途中**（段の並びと当て方は `SearchSuggestions`）: 県と季節の組み合わせ → 場所（都道府県、市町村）→
/// 観光スポット（4つと「すべて見る」）→ 季節 → 人 → 写真とタグ（「◯◯の写真を見る」「#◯◯」「◯◯で人を探す」）。
/// 当たった字は太字。見分けは、県は地図の印、市町村は建物の印、観光スポットは写真、人は丸い顔、タグは #。
/// 下の行の頭に「都道府県」「市町村」「観光スポット」と書く。
/// 何も当たらないときは「合う場所と観光スポットはありません」と、47都道府県・写真と人の検索への出口
struct SearchSuggestionsView: View {

    let query: String
    /// 索引から作った段（まだ作っている間は nil・「ありません」と言わない）
    let result: SearchSuggestions.Result?
    let people: [UserProfile]
    let peopleSearching: Bool
    /// 欄が空のときの県のチップ（最初の画面の札6つと同じ）
    let picks: [String]
    let counts: [String: Int]?
    /// 日本の外の観光スポットの数（0なら「海外」のチップを出さない）
    var abroad = 0
    /// 「季節で探す」と同じ札（見どころか季節・0件は渡さない・`SearchPlaceCounts.seasonTiles`）
    let sights: [(filter: SpotListFilter, count: Int)]
    let recentSpots: [OfficialSpot]
    let recentWords: [String]
    let open: (SearchDestination) -> Void
    let onRecentWord: (String) -> Void
    let onRemoveWord: (String) -> Void
    let onRemoveAllWords: () -> Void
    /// 写真の結果を見る（打った字をそのまま送る）
    let onPhotos: () -> Void
    /// タグで探す
    let onTag: (String) -> Void
    /// 人を探す（範囲を「人」にして送る）
    let onPeople: () -> Void
    /// 観光スポットの索引が読めなかった（段を作れない）。骨組みの代わりに「もう一度」の帯を出す
    var spotsFailed = false
    /// 索引を読み直している最中（帯の「もう一度」を止める）
    var spotsRetrying = false
    /// 帯の「もう一度」
    var onRetrySpots: (() -> Void)?

    /// 打っている途中の観光スポットの段を作れるか（2026-12-21 判断: 索引が読めない回に骨組みが終わらなかった）
    enum SpotIndexState: Equatable {
        /// 段を作っている（索引を読んでいる・材料を作っている）。骨組み
        case building
        /// 段を作れる
        case ready
        /// 索引が読めなかった。「観光スポットを読み込めませんでした」と「もう一度」
        case failed
        /// 索引は読めたが空。「ありません」
        case empty
    }

    /// 段の材料（`hasIndex`）、索引の行があるか（`hasSpots`）、索引を読んだ結果から、打っている途中の段の出し方を決める
    nonisolated static func spotIndexState(hasIndex: Bool, hasSpots: Bool,
                                           load: SpotPrefectureIndex.Load) -> SpotIndexState {
        if hasIndex { return .ready }
        // 行はある（前に読めた分も含む）。材料を作っている途中
        if hasSpots { return .building }
        switch load {
        case .loading: return .building
        case .failed: return .failed
        case .ready: return .empty
        }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if trimmed.isEmpty {
                blank
            } else {
                typed
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.suggest")
    }

    // MARK: - 欄が空

    /// 欄が空のときの段
    enum BlankSection: Hashable {
        case recentWords, entries, places, seasons, recentSpots
    }

    /// 欄が空のときの段の並び。中身の無い段は見出しごと出さない
    nonisolated static func blankSections(hasWords: Bool, hasSeasons: Bool, hasRecentSpots: Bool) -> [BlankSection] {
        var sections: [BlankSection] = hasWords ? [.recentWords] : []
        sections += [.entries, .places]
        if hasSeasons { sections.append(.seasons) }
        if hasRecentSpots { sections.append(.recentSpots) }
        return sections
    }

    private var blank: some View {
        ForEach(Self.blankSections(hasWords: !recentWords.isEmpty, hasSeasons: !sights.isEmpty,
                                   hasRecentSpots: !recentSpots.isEmpty), id: \.self) { section in
            switch section {
            case .recentWords:
                RecentSearchesSection(words: recentWords, onPick: onRecentWord, onRemove: onRemoveWord,
                                      onRemoveAll: onRemoveAllWords)
                divider
            case .entries: entries
            case .places: places
            case .seasons: seasons
            case .recentSpots: viewedSpots
            }
        }
    }

    @ViewBuilder
    private var entries: some View {
        row(icon: .symbol("location.fill", round: true), title: Text(L("近くの観光スポット", "Spots near you")),
            sub: Text(L("現在地から近い順", "Closest first")), identifier: "search.suggest.near") { open(.near) }
        row(icon: .symbol(ScreenshotEntryRow.symbol, round: true), title: Text(ScreenshotPlacesText.title),
            sub: Text(ScreenshotPlacesText.entryNote), identifier: "search.suggest.screenshots") { open(.screenshots) }
    }

    @ViewBuilder
    private var places: some View {
        heading(L("場所から探す", "Browse by place"))
        chips {
            ForEach(picks, id: \.self) { p in
                PillChip(title: PrefectureAreas.displayName(p), count: counts?[p], selected: false) { open(.prefecture(p)) }
                    .accessibilityIdentifier("search.suggest.place.\(p)")
            }
            PillChip(title: L("47都道府県", "All 47"), selected: false) { open(.prefectures) }
                .accessibilityIdentifier("search.suggest.prefectures")
            if abroad > 0 {
                PillChip(title: L("海外", "Overseas"), selected: false) { open(.countries) }
                    .accessibilityIdentifier("search.suggest.countries")
            }
        }
    }

    @ViewBuilder
    private var seasons: some View {
        heading(L("季節", "Seasons"))
        chips {
            ForEach(sights, id: \.filter) { item in
                PillChip(title: item.filter.tileTitle, count: item.count, selected: false) { open(.filtered(item.filter)) }
                    .accessibilityIdentifier("search.suggest.sight.\(SearchSightsSection.identifier(item.filter))")
            }
        }
    }

    @ViewBuilder
    private var viewedSpots: some View {
        heading(L("最近見た観光スポット", "Recently viewed"))
        ForEach(recentSpots.prefix(2)) { spot in
            row(icon: .spot(spot), title: Text(spot.name), kind: L("観光スポット", "Spot"),
                sub: Text(spot.region?.prefecture.map(PrefectureAreas.displayName) ?? ""),
                identifier: "search.suggest.recentSpot") { open(.spot(slug: spot.slug)) }
        }
    }

    // MARK: - 打っている途中

    @ViewBuilder
    private var typed: some View {
        if spotsFailed {
            // 観光スポットは出せない。写真、タグ、人の行はそのまま出す
            JPStateBand(kind: .partial, title: L("観光スポットを読み込めませんでした", "Couldn't load spots"),
                        isBusy: spotsRetrying, actionIdentifier: "search.suggest.spots.retry", action: onRetrySpots)
                .padding(.horizontal, JPSpace.gutter)
                .padding(.vertical, JPSpace.xs)
            peopleRows
            tail
        } else if let result {
            if result.isEmpty && people.isEmpty && !peopleSearching {
                empty
            } else {
                if let combo = result.combo {
                    row(icon: .symbol("leaf", round: false),
                        title: Text(PrefectureAreas.displayName(combo.prefecture)).bold()
                            + Text(L("と", " and ")) + Text(combo.filter.label).bold(),
                        kind: L("都道府県と季節", "Place and season"),
                        sub: Text(PlaceSpotListView.filteredTitle(combo.filter)),
                        count: combo.count, identifier: "search.suggest.combo") {
                        open(.prefecture(combo.prefecture, filter: combo.filter))
                    }
                }
                if !result.places.isEmpty {
                    heading(L("場所", "Places"))
                    ForEach(result.places) { place in
                        if let city = place.city {
                            row(icon: .symbol("building.2", round: false), title: marked(place.title), kind: L("市町村", "City"),
                                sub: place.sub.map(marked), count: place.count, identifier: "search.suggest.city") {
                                open(.prefecture(place.prefecture, city: city))
                            }
                        } else {
                            row(icon: .symbol("mappin.and.ellipse", round: false), title: marked(place.title),
                                kind: L("都道府県", "Prefecture"), sub: place.sub.map(marked), count: place.count,
                                identifier: "search.suggest.prefecture") {
                                open(.prefecture(place.prefecture))
                            }
                        }
                    }
                }
                if !result.spots.isEmpty {
                    heading(L("観光スポット", "Spots"), more: result.allSpots.count > result.spots.count ? result.allSpots.count : nil)
                    ForEach(result.spots) { hit in
                        row(icon: .spot(hit.spot), title: marked(hit.title), kind: L("観光スポット", "Spot"),
                            sub: marked(hit.sub), identifier: "search.suggest.spot") { open(.spot(slug: hit.spot.slug)) }
                    }
                }
                if !result.seasons.isEmpty {
                    heading(L("季節", "Seasons"))
                    ForEach(result.seasons) { item in
                        row(icon: .symbol("leaf", round: false), title: marked(item.title), kind: L("季節", "Season"),
                            sub: Text(PlaceSpotListView.filteredTitle(item.filter)), count: item.count,
                            identifier: "search.suggest.season") { open(.filtered(item.filter)) }
                    }
                }
                peopleRows
                tail
            }
        } else {
            // 索引の段を作っている間（初めて欄を押した直後だけ・ほとんど一瞬）。「ありません」と言わない
            JPLoadingState(kind: .rows)
        }
    }

    @ViewBuilder
    private var peopleRows: some View {
        if !people.isEmpty {
            heading(L("人", "People"))
            ForEach(people.prefix(3)) { user in
                row(icon: .person(user), title: marked(SearchSuggestions.mark(user.name, KanaRomaji.normalized(trimmed))),
                    kind: L("人", "Person"),
                    sub: user.username.map { marked(SearchSuggestions.mark("@" + $0, KanaRomaji.normalized(trimmed))) },
                    identifier: "search.suggest.person") { open(.person(userId: user.userId)) }
            }
        }
    }

    @ViewBuilder
    private var tail: some View {
        divider
        row(icon: .symbol("magnifyingglass", round: false),
            title: Text(L("「\(trimmed)」の写真を見る", "Photos for \"\(trimmed)\"")),
            identifier: "search.suggest.photos", action: onPhotos)
        let tag = trimmed.filter { !$0.isWhitespace }
        row(icon: .symbol("number", round: false), title: Text("#" + tag), kind: L("タグ", "Tag"),
            identifier: "search.suggest.tag") { onTag(tag) }
        if people.isEmpty {
            row(icon: .symbol("person.fill", round: true), title: Text(L("「\(trimmed)」で人を探す", "Find people named \"\(trimmed)\"")),
                identifier: "search.suggest.people", action: onPeople)
        }
    }

    private var empty: some View {
        VStack(spacing: JPSpace.s) {
            Text(L("「\(trimmed)」に合う場所と観光スポットはありません", "No places or spots match \"\(trimmed)\""))
                .font(JPFont.stateTitle)
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
                // 名前は見出しの字に付ける。入れ物の VStack に付けても、要素の木には入れ物が出ない
                // （Mac の回 2107 の要素の木: 見出しと出口のボタンは `search.suggest` の直下に並び、`search.suggest.empty` が無かった）
                .accessibilityIdentifier("search.suggest.empty")
            Text(L("字を短くするか、ひらがなで打ってみてください。県から選ぶこともできます。",
                   "Try fewer letters, or pick a prefecture."))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
            HStack(spacing: JPSpace.xs) {
                Button { open(.prefectures) } label: {
                    Text(L("47都道府県から選ぶ", "All 47 prefectures")).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.suggest.empty.prefectures")
                Button(action: onPhotos) {
                    Text(L("写真と人を探す", "Search photos and people")).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.suggest.empty.photos")
            }
            .padding(.top, JPSpace.xxs)
        }
        .padding(.horizontal, JPSpace.xl)
        .padding(.top, JPSpace.emptyTop)
        .frame(maxWidth: .infinity)
    }

    // MARK: - 部品

    /// 段の間の細い線
    private var divider: some View {
        Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.vertical, 6)
    }

    private func heading(_ text: String, more: Int? = nil) -> some View {
        HStack {
            Text(text)
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text2)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let more {
                Button { open(.matched(query: trimmed, slugs: result?.allSpots.map(\.slug) ?? [])) } label: {
                    Text(L("すべて見る \(more)か所", "See all \(more)"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -JPSpace.s)
                .accessibilityIdentifier("search.suggest.allSpots")
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, 18)
        .padding(.bottom, JPSpace.xs)
    }

    private func chips<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.xs) { content() }
                .padding(.horizontal, JPSpace.gutter)
        }
        .padding(.vertical, -PillChip.tapSlack)
    }

    /// 太字の所のある字（当たった字だけ太字の白・残りはふつうの太さ）
    private func marked(_ m: SearchSuggestions.Marked) -> Text {
        guard let range = m.range else { return Text(m.text) }
        let chars = Array(m.text)
        let head = String(chars[..<range.lowerBound])
        let mid = String(chars[range])
        let tail = String(chars[range.upperBound...])
        return Text(head) + Text(mid).bold() + Text(tail)
    }

    enum Icon {
        case symbol(String, round: Bool)
        case spot(OfficialSpot)
        case person(UserProfile)
    }

    private func row(icon: Icon, title: Text, kind: String? = nil, sub: Text? = nil, count: Int? = nil,
                     identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                iconView(icon)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(2)
                    if kind != nil || sub != nil {
                        HStack(spacing: JPSpace.xs) {
                            if let kind {
                                Text(kind).foregroundStyle(WebTheme.text2)
                            }
                            if let sub { sub.foregroundStyle(WebTheme.text3) }
                        }
                        .font(JPFont.caption)
                        .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let count {
                    Text(L("\(count)か所", "\(count)"))
                        .font(JPFont.footnote.monospacedDigit())
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize()
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func iconView(_ icon: Icon) -> some View {
        switch icon {
        case .symbol(let name, let round):
            Image(systemName: name)
                .font(.system(size: 16))
                .foregroundStyle(WebTheme.text)
                .frame(width: 40, height: 40)
                .background(round ? WebTheme.surface8 : WebTheme.surface3,
                            in: RoundedRectangle(cornerRadius: round ? 20 : JPRadius.s))
        case .spot(let spot):
            Group {
                if let photo = spot.photo {
                    SpotThumbImage(image: photo)
                } else {
                    Image(systemName: "camera")
                        .font(.system(size: 16))
                        .foregroundStyle(WebTheme.text3)
                }
            }
            .frame(width: 40, height: 40)
            .background(WebTheme.surface3)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        case .person(let user):
            // 検索の結果の人の行と同じ、プロフィールの色の輪（札 #772・候補と結果で顔の形を割らない）
            FaceImage(profile: user, url: user.avatarURL())
                .frame(width: 40, height: 40)
                .clipShape(Circle())
                .profileColorRing(ProfileColorRing.shownColor(user.themeColor, userId: user.userId),
                                  probe: "search.suggestion.colorRing")
        }
    }
}
