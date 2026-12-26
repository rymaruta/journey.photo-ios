import SwiftUI

extension View {
    /// 名前で探して**0件と決まった所の文**に付け、近い名前の観光スポットを探す（「もしかして」・`SpotSuggest`・2026-12-26 判断）。
    ///
    /// 0件の文が出ている間だけ数え、続けて打っている間は始めない。画面の body ではなく0件の文に付ける
    /// （当たっている間は重い索引を作らない）
    func findsCloseSpots(_ query: String, in spots: [OfficialSpot], into found: Binding<SpotSuggest.Found>) -> some View {
        task(id: "\(spots.count)#\(query)") {
            if let next = await SpotSuggest.find(query: query, spots: spots, after: SpotSuggest.typingPause) {
                found.wrappedValue = next
            }
        }
    }
}

/// マップの「見つかりませんでした」の帯の下に出す「もしかして」（3件まで・似た名前が無ければ何も出さない）。
/// 押すと、その所へ動いて札が開く（`PhotoMapView.choose(suggested:)`）。地図の上なのでガラスに白い字だけ
struct MapDidYouMean: View {
    let query: String
    let spots: [OfficialSpot]
    let choose: (OfficialSpot) -> Void

    @State private var found = SpotSuggest.Found()

    /// 地図に置けない所（座標の無い行）と、運営の下書きは勧めない
    private var rows: [OfficialSpot] { found.spots(for: query).filter { $0.coords != nil && !$0.isDraft } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !rows.isEmpty {
                // 大きい文字で3件がキーボードの裏へはみ出す回だけ、中を送れるようにする
                ViewThatFits(in: .vertical) {
                    card
                    ScrollView { card }
                }
                .viewTypeBoundary()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .findsCloseSpots(query, in: spots, into: $found)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(SpotSuggest.heading)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.muted2)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, JPSpace.s)
            ForEach(rows) { spot in
                Button { choose(spot) } label: { row(spot) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map.didYouMean")
            }
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.bottom, JPSpace.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jpGlass(in: RoundedRectangle(cornerRadius: JPStateBand.glassCorner))
    }

    private func row(_ spot: OfficialSpot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(spot.name)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.foreground)
            if let region = spot.regionLabel {
                Text(region)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.muted2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, JPSpace.xs)
        .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
        .contentShape(Rectangle())
    }
}
