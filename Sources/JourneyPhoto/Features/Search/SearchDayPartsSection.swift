import SwiftUI

/// 「時間帯で探す」の段（朝、日中、夕方、夜）。探すの最初の画面で「季節で探す」の次に置く。
///
/// 2026-12-04 判断（owner 採用の案「探すのチップ」）: 前は「季節で探す」の下に時間帯のチップ（朝、夕方、夜）の1行があった。
/// 頭のチップ「時間帯」から飛べるよう、段に分けた。日中も出す（案の4枚）。
/// - **当たるものが無い時間帯の札は出さない**（「季節で探す」と同じ決まり・`shown(available:)`）。1つも無ければ段ごと出さない
/// - 当たるかどうかは、検索を送った後の時間帯の絞り込みと同じ物差し（`SearchView.availableDayParts`）
/// - 押すと、その時間帯で絞った結果へ移る（検索の後の絞り込みと同じ `SearchViewModel.select(dayPart:)`）
/// - 札は写真の札（案の模型 82×110 の縦長・`SearchDayPartCard`）。写真はその時間帯に撮られた写真の中でいちばん人気の1枚
///   （`ShootingTime.covers`・カテゴリの札と同じ決まり）。読んでいる間は骨組み、写真が無い・読めないときは印の札（`SearchIconCard`）
struct SearchDayPartsSection: View {
    /// 出す時間帯（`shown(available:)` で絞った物）
    let parts: [ShootingTime.DayPart]
    /// 札の写真（`SearchViewModel.dayPartCovers`）。nil はまだ選んでいない
    let covers: [ShootingTime.DayPart: Photo]?
    /// 写真の一覧の読み込みが（成功でも失敗でも）返ったか
    let photosLoaded: Bool
    let onSelect: (ShootingTime.DayPart) -> Void

    static var eyebrow: String { L("時間帯", "TIME OF DAY") }

    /// 出す時間帯。並びは朝 → 日中 → 夕方 → 夜で、**当たるものがある物だけ**
    nonisolated static func shown(available: Set<ShootingTime.DayPart>) -> [ShootingTime.DayPart] {
        ShootingTime.DayPart.allCases.filter { available.contains($0) }
    }

    /// 札の字（「夕」では何の札か分かりにくいので「夕方」）
    static func title(_ part: ShootingTime.DayPart) -> String {
        switch part {
        case .morning: return L("朝", "Morning")
        case .day: return L("日中", "Daytime")
        case .evening: return L("夕方", "Evening")
        case .night: return L("夜", "Night")
        }
    }

    /// 札の印
    nonisolated static func symbol(_ part: ShootingTime.DayPart) -> String {
        switch part {
        case .morning: return "sunrise"
        case .day: return "sun.max"
        case .evening: return "sunset"
        case .night: return "moon.stars"
        }
    }

    /// 札の顔。写真の一覧と札の写真が決まるまでは骨組み（写真の札か印の札か、途中で形を変えない）。
    /// 決まったら、写真がある時間帯は写真、無い時間帯（撮影地の案内だけで当たる）と読めなかったときは印の札
    enum Face: Equatable {
        case loading
        case photo(URL)
        case icon
    }

    nonisolated static func face(_ part: ShootingTime.DayPart, covers: [ShootingTime.DayPart: Photo]?,
                                 photosLoaded: Bool) -> Face {
        guard photosLoaded, let covers else { return .loading }
        guard let url = covers[part]?.gridImageURL else { return .icon }
        return .photo(url)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: Self.eyebrow, spoken: L("時間帯", "Time of day"),
                             title: L("時間帯で探す", "Browse by time of day"))
                .padding(.horizontal, JPSpace.gutter)
            // 札は同じ幅、同じ高さ（`SearchCardRows`）。4枚が1列に入らなければ2列に折る
            SearchCardRows(spacing: SearchView.gearCardSpacing) {
                ForEach(parts) { part in
                    Button { onSelect(part) } label: {
                        SearchDayPartCard(part: part, face: Self.face(part, covers: covers, photosLoaded: photosLoaded))
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("時間帯 \(Self.title(part))（\(part.hours)）",
                                          "Time of day: \(Self.title(part)) (\(part.hours))"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("search.homeDayPart.\(part.rawValue)")
                }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
    }
}

/// 時間帯の写真の札（案の模型 `.card` 82×110・2026-12-04 owner「探すは案で」）。
///
/// - 角、かげ、写真の上の字は「季節で探す」の札と同じ（`PlaceTile`）。字は白だけ（写真の上に真鍮は置かない）
/// - 写真は縮めた画像だけを読む（`DownsampledRemoteImage`）。他人の写真なので、見せて押すだけ（長押しのメニュー、保存の道は置かない）
/// - 読んでいる間は同じ形の骨組み。写真が読めなかったら印の札に戻す（`SearchIconCard`）
/// - 大きな文字では2列に折る（場所の札と同じ境目・`PlaceTileGrid.columns(for:)`）
struct SearchDayPartCard: View {
    let part: ShootingTime.DayPart
    let face: SearchDayPartsSection.Face

    @Environment(\.dynamicTypeSize) private var typeSize
    /// 読めなかった写真（印の札に戻す）
    @State private var failedURL: URL?

    /// 縦横（幅 ÷ 高さ・案の模型の 82×110）
    nonisolated static let aspect: CGFloat = 82.0 / 110.0
    /// 折らずに並べられる札の幅の下限（`SearchCardRows` が列の数を決める物差し）。
    /// 幅 375 の iPhone（左右 16 を除いて 343）でも4枚が1列に入る幅にする。実際の幅は列の等分で、幅 390 で約 84（案の模型の 82）。
    /// 大きな文字では `wideIdealWidth` にして2列に折る
    nonisolated static let idealWidth: CGFloat = 76
    nonisolated static let wideIdealWidth: CGFloat = 160

    private var ideal: CGFloat {
        PlaceTileGrid<EmptyView>.columns(for: typeSize) == 2 ? Self.wideIdealWidth : Self.idealWidth
    }

    var body: some View {
        switch face {
        case .photo(let url) where failedURL != url:
            frame
                .overlay {
                    DownsampledRemoteImage(url: url, contentMode: .fill,
                                           assumedRatioLimit: PhotoFrame.assumedRatioLimit,
                                           onSettled: { shown in if !shown { failedURL = url } })
                        .accessibilityHidden(true)
                }
                .overlay { PlaceTile.shade }
                .overlay(alignment: .bottomLeading) { label }
                .clipShape(RoundedRectangle(cornerRadius: PlaceTile.corner))
                .contentShape(RoundedRectangle(cornerRadius: PlaceTile.corner))
        case .loading:
            // 骨組み（字は出さない・「0件」と言わない）
            frame
                .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: PlaceTile.corner))
                .overlay(RoundedRectangle(cornerRadius: PlaceTile.corner)
                    .strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        default:
            SearchIconCard(symbol: SearchDayPartsSection.symbol(part), title: SearchDayPartsSection.title(part),
                           detail: part.hours)
        }
    }

    /// 札の枠（幅は並べ方が決め、高さは縦横の比から）
    private var frame: some View {
        Color.clear
            .frame(idealWidth: ideal, idealHeight: ideal / Self.aspect)
            .aspectRatio(Self.aspect, contentMode: .fit)
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(SearchDayPartsSection.title(part))
                .font(JPFont.rowTitle)
                .foregroundStyle(Color.white)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
            Text(part.hours)
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.bottom, 9)
    }
}

/// 印と名前と小さい字の札（板 Search の②の機材の札・2026-10-30 owner 採用）。機材の札と、時間帯の写真の札が出せないときで同じ部品。
/// 内側 上下10 左右12・角14・地 surface-1・縁 白8%・高さは 88 以上（押せる所の 44 を上回る）
struct SearchIconCard: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: SearchView.gearIconGap) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(WebTheme.text2)
                .frame(height: SearchView.gearIconSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // 名前だけ2行まで折る（アクセシビリティの大きい字で「広角で…」と切れない）
                Text(title)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(SearchView.gearNameLineLimit)
                    .minimumScaleFactor(0.8)
                Text(detail)
                    .font(JPFont.meta)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.vertical, SearchView.gearCardPaddingV)
        .padding(.horizontal, SearchView.gearCardPaddingH)
        .frame(maxWidth: .infinity, minHeight: SearchView.gearCardHeight, maxHeight: .infinity, alignment: .topLeading)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.m)
            .strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
    }
}

/// 札を同じ幅、同じ高さで並べる（「時間帯で探す」の札・2026-12-04 確かめ役の指摘）。
///
/// - **全部が1列に入るなら1列**。入るかは「いちばん広い札の幅 × 枚数」で見る（等分した幅で、どの札の名前も折れない）。
///   入らなければ2列に折る（幅 375 の iPhone や英語の表示で「Daytime」が単語の途中で折れないように）
/// - 高さは、いちばん高い札にそろえる（英語で2行に折れた札だけ背が伸びて、下の端がずれる、を作らない）。
///   `LazyVGrid` は札の高さをそろえない
struct SearchCardRows: Layout {
    var spacing: CGFloat

    /// 列の数。`maxIdeal` はいちばん広い札の、折らないときの幅
    nonisolated static func columns(count: Int, maxIdeal: CGFloat, available: CGFloat, spacing: CGFloat) -> Int {
        guard count > 1 else { return max(count, 1) }
        let oneRow = maxIdeal * CGFloat(count) + spacing * CGFloat(count - 1)
        return oneRow <= available ? count : 2
    }

    /// 1つの札の幅（列の数で等分）
    nonisolated static func columnWidth(available: CGFloat, columns: Int, spacing: CGFloat) -> CGFloat {
        let cols = max(columns, 1)
        return max((available - spacing * CGFloat(cols - 1)) / CGFloat(cols), 0)
    }

    private func measure(_ width: CGFloat?, _ subviews: Subviews) -> (columns: Int, column: CGFloat, row: CGFloat, width: CGFloat) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        let maxIdeal = ideals.max() ?? 0
        let n = subviews.count
        let available = width ?? (maxIdeal * CGFloat(n) + spacing * CGFloat(max(n - 1, 0)))
        let cols = Self.columns(count: n, maxIdeal: maxIdeal, available: available, spacing: spacing)
        let column = Self.columnWidth(available: available, columns: cols, spacing: spacing)
        let row = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        return (cols, column, row, available)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let m = measure(proposal.width.map { CGFloat($0) }, subviews)
        let rows = (subviews.count + m.columns - 1) / m.columns
        return CGSize(width: m.width, height: m.row * CGFloat(rows) + spacing * CGFloat(rows - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let m = measure(bounds.width, subviews)
        for (i, subview) in subviews.enumerated() {
            let c = i % m.columns, r = i / m.columns
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(c) * (m.column + spacing),
                                      y: bounds.minY + CGFloat(r) * (m.row + spacing)),
                          proposal: ProposedViewSize(width: m.column, height: m.row))
        }
    }
}
