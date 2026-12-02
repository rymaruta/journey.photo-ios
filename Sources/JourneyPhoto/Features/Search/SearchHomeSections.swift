import SwiftUI

/// 探すから積む画面（札 #797）。最初の画面の段と、打っている途中の候補が同じ道で積む
/// （`SearchView` の `.navigationDestination(item:)`）。候補から積むときは、先に欄から焦点を外す——
/// 焦点を外すと候補の段が消えるので、候補の中の `NavigationLink` では積めない
enum SearchDestination: Hashable {
    case prefecture(String, city: String? = nil, filter: SpotListFilter? = nil)
    case filtered(SpotListFilter)
    case near
    case prefectures
    case matched(query: String, slugs: [String])
    case spot(slug: String)
    case person(userId: String)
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
                    Text(L("いる所から近い順", "Closest first"))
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

/// 「場所から探す」の段: 場所の札6つ（`PlaceTilePicker`）と「47都道府県から選ぶ」（案A の模型）
struct SearchPlacesSection: View {
    let prefectures: [String]
    /// 県ごとの観光スポットの数。nil はまだ分からない
    let counts: [String: Int]?
    /// 件数を読み込んでいる最中（札の件数は骨格）。読み込めなかったときは件数を空ける
    var loading = false
    let open: (SearchDestination) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: L("場所", "PLACES"), spoken: L("場所", "Places"), title: L("場所から探す", "Browse by place")) {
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
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.places")
    }
}

/// 「最近見た観光スポット」の段（横に送る札・案A の模型 `.p-card`）。**見たことのある人だけ**（初めての人には出さない）
struct SearchRecentSpotsSection: View {
    let spots: [OfficialSpot]
    let open: (SearchDestination) -> Void

    nonisolated static let cardWidth: CGFloat = 132
    nonisolated static let photoHeight: CGFloat = 92

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: L("最近見た", "RECENT"), spoken: L("最近見た", "Recent"),
                             title: L("最近見た観光スポット", "Recently viewed"))
                .padding(.horizontal, JPSpace.gutter)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(spots) { spot in
                        Button { open(.spot(slug: spot.slug)) } label: { card(spot) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("search.recentSpot")
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
        }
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

/// 「季節で探す」の段（桜、紅葉、雪景色の札・案A の模型 `.p-season`）。**0件の札は出さない**（`SpotSight`）
struct SearchSightsSection: View {
    /// 並べる見どころと件数（0件は渡さない）
    let sights: [(sight: SpotSight, count: Int)]
    let open: (SearchDestination) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: L("季節", "SEASON"), spoken: L("季節", "Season"), title: L("季節で探す", "Browse by season")) {
                PlaceCoverCreditsButton(covers: sights.compactMap { PlaceCover.sight($0.sight) })
            }
            .padding(.horizontal, JPSpace.gutter)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs, alignment: .top), count: 3),
                      alignment: .leading, spacing: JPSpace.xs) {
                ForEach(sights, id: \.sight) { item in
                    Button { open(.filtered(.sight(item.sight))) } label: {
                        PlaceTile(title: item.sight.label, count: item.count, cover: PlaceCover.sight(item.sight),
                                  shape: .season)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("search.sight.\(item.sight.rawValue)")
                }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
    }
}
