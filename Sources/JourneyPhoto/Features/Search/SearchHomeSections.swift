import SwiftUI

/// 探すから積む画面（札 #797）。最初の画面の段と、打っている途中の候補が同じ道で積む
/// （`SearchView` の `.navigationDestination(item:)`）。候補から積むときは、先に欄から焦点を外す——
/// 焦点を外すと候補の段が消えるので、候補の中の `NavigationLink` では積めない
enum SearchDestination: Hashable {
    case prefecture(String, city: String? = nil, filter: SpotListFilter? = nil)
    case filtered(SpotListFilter)
    case near
    case prefectures
    /// 海外の国と地域（`CountryGridView`・47都道府県には入れない・札 #1057）
    case countries
    case matched(query: String, slugs: [String])
    case spot(slug: String)
    case person(userId: String)
    /// スクショから見つける（`ScreenshotPlacesView`）
    case screenshots
}

/// 「場所から探す」の「海外の国と地域から選ぶ」の出し分け（札 #1057）
enum CountriesEntry: Equatable {
    case hidden
    /// 索引を読んでいる間、数えている間（骨組みで高さを取る）
    case loading
    case shown

    /// - Parameters:
    ///   - load: 索引の読み込みの段階。読めなかったときは出さない
    ///   - hasSpots: 索引に行があるか
    ///   - abroad: 日本の外の観光スポットの数。数え終わる前は nil
    static func make(load: SpotPrefectureIndex.Load, hasSpots: Bool, abroad: Int?) -> CountriesEntry {
        switch load {
        case .failed: return .hidden
        case .loading: return .loading
        case .ready:
            guard hasSpots else { return .hidden }
            guard let abroad else { return .loading }
            return abroad > 0 ? .shown : .hidden
        }
    }
}

/// 探すの最初の画面の「近くの観光スポット」の1行（案A の模型 `.p-near`）。
/// 旅の途中に使う回数が多いので頭に置く。1行なので場所を取らない。押すと近い順の一覧（初めてだけ位置を聞く）
struct SearchNearRow: View {
    /// 索引がまだ無い（圏外で読めていないなど）。薄く出して押せない
    var unavailable = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: JPSpace.s) {
                Image(systemName: "location.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(WebTheme.text)
                    .frame(width: 34, height: 34)
                    .background(WebTheme.surface8, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("近くの観光スポット", "Spots near you"))
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text)
                    Text(L("現在地から近い順", "Closest first"))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 10)
            .padding(.trailing, JPSpace.s)
            .frame(maxWidth: .infinity, minHeight: JPHeight.row, alignment: .leading)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .buttonStyle(.plain)
        .disabled(unavailable)
        .opacity(unavailable ? 0.45 : 1)
        .padding(.horizontal, JPSpace.gutter)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search.near")
    }
}

/// 「場所から探す」の段: 場所の札6つ（`PlaceTilePicker`）と「47都道府県から選ぶ」（案A の模型）。
/// 海外の観光スポットがあるときだけ、その下に「海外の国と地域から選ぶ」（47都道府県とは別の入口・札 #1057）
struct SearchPlacesSection: View {
    let prefectures: [String]
    /// 県ごとの観光スポットの数。nil はまだ分からない
    let counts: [String: Int]?
    /// 件数を読み込んでいる最中（札の件数は骨格）。読み込めなかったときは件数を空ける
    var loading = false
    /// 「海外の国と地域から選ぶ」の出し分け（`CountriesEntry.make`）
    var countries: CountriesEntry = .hidden
    let open: (SearchDestination) -> Void

    /// 眉（日本語の表示は和文・`WebWordingAlignmentTests`）
    static var eyebrow: String { L("場所", "PLACES") }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: Self.eyebrow, spoken: L("場所", "Places"), title: L("場所から探す", "Browse by place")) {
                PlaceCoverCreditsButton(covers: prefectures.compactMap(PlaceCover.prefecture))
            }
            .padding(.horizontal, JPSpace.gutter)
            PlaceTileGrid {
                ForEach(prefectures, id: \.self) { p in
                    Button { open(.prefecture(p)) } label: {
                        PlaceTile(title: PrefectureAreas.displayName(p), count: counts.map { $0[p] ?? 0 },
                                  cover: PlaceCover.prefecture(p), loading: loading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("search.place.\(p)")
                }
            }
            Button { open(.prefectures) } label: {
                Text(L("47都道府県から選ぶ", "All 47 prefectures"))
                    .jpPillButton(.outline)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xxs)
            .accessibilityIdentifier("search.prefectures")
            // 47都道府県のピルと同じ余白（.padding(.top, JPSpace.xxs)）。数え終わる前は骨組みで高さを取り、あとから下を押し下げない
            switch countries {
            case .hidden:
                EmptyView()
            case .loading:
                Capsule().fill(WebTheme.surface3)
                    .frame(height: JPPillStyle.outline.height)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.xxs)
                    .accessibilityHidden(true)
            case .shown:
                Button { open(.countries) } label: {
                    Text(L("海外の国と地域から選ぶ", "Overseas countries and regions")).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.xxs)
                .accessibilityIdentifier("search.countries")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.places")
    }
}

/// 「最近見た観光スポット」の段（横に送る札・案A の模型 `.p-card`）。**見たことのある人だけ**（初めての人には出さない）。
/// 札ごとの「×」と、見出しの「すべて消す」で消せる（最近の検索と同じ形・`RecentSearchesSection`）
struct SearchRecentSpotsSection: View {
    let spots: [OfficialSpot]
    let open: (SearchDestination) -> Void
    let onRemove: (String) -> Void
    let onRemoveAll: () -> Void

    nonisolated static let cardWidth: CGFloat = 132
    nonisolated static let photoHeight: CGFloat = 92

    static var eyebrow: String { L("最近見た", "RECENT") }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: Self.eyebrow, spoken: L("最近見た", "Recent"),
                             title: L("最近見た観光スポット", "Recently viewed")) {
                Button(action: onRemoveAll) {
                    Text(L("すべて消す", "Clear all"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("最近見た観光スポットをすべて消す", "Clear all recently viewed spots"))
                .accessibilityIdentifier("search.recentSpot.clearAll")
            }
            .padding(.horizontal, JPSpace.gutter)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(spots) { spot in
                        ZStack(alignment: .topTrailing) {
                            Button { open(.spot(slug: spot.slug)) } label: { card(spot) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("search.recentSpot")
                            removeButton(spot)
                        }
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    /// 写真の右上の「×」。押せる所は 44pt、見える丸は 24pt（写真の上なので黒の半透明の地に白）
    private func removeButton(_ spot: OfficialSpot) -> some View {
        Button { onRemove(spot.slug) } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.black.opacity(0.55), in: Circle())
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("「\(spot.name)」を最近見た観光スポットから消す", "Remove \"\(spot.name)\" from recently viewed"))
        .accessibilityIdentifier("search.recentSpot.remove")
    }

    private func card(_ spot: OfficialSpot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let photo = spot.photo {
                    SpotThumbImage(image: photo)
                } else {
                    Image(systemName: "camera")
                        .font(.system(size: 22))
                        .foregroundStyle(WebTheme.text3)
                }
            }
            .frame(width: Self.cardWidth, height: Self.photoHeight)
            .background(WebTheme.surface3)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            Text(spot.name)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.text)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let p = spot.region?.prefecture ?? spot.region?.country {
                Text(PrefectureAreas.displayName(p))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
            }
        }
        .frame(width: Self.cardWidth, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 「季節で探す」の段（案A の模型 `.p-season`）。**0件の札は出さない**。
/// - 札は索引に見どころの印があれば 桜、紅葉、雪景色。無い間は「冬に楽しめる」など季節の札（`SearchPlaceCounts.seasonTiles`）
/// - 2026-12-04: 下にあった時間帯のチップの1行は、次の段「時間帯で探す」（`SearchDayPartsSection`）に移した
struct SearchSightsSection: View {
    /// 並べる札と件数（0件は渡さない）
    let tiles: [(filter: SpotListFilter, count: Int)]
    let open: (SearchDestination) -> Void

    static var eyebrow: String { L("季節", "SEASON") }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: Self.eyebrow, spoken: L("季節", "Season"), title: L("季節で探す", "Browse by season")) {
                PlaceCoverCreditsButton(covers: tiles.compactMap { PlaceCover.filter($0.filter) })
            }
            .padding(.horizontal, JPSpace.gutter)
            if !tiles.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs, alignment: .top), count: 3),
                          alignment: .leading, spacing: JPSpace.xs) {
                    ForEach(tiles, id: \.filter) { item in
                        Button { open(.filtered(item.filter)) } label: {
                            PlaceTile(title: item.filter.tileTitle, count: item.count, cover: PlaceCover.filter(item.filter),
                                      shape: .season)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("search.sight.\(Self.identifier(item.filter))")
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    /// 札の名前（UI テスト）: 見どころは `snow` など、季節は `season-winter` など
    static func identifier(_ filter: SpotListFilter) -> String {
        switch filter {
        case .sight(let s): return s.rawValue
        case .season(let s): return "season-\(s.rawValue)"
        }
    }
}
