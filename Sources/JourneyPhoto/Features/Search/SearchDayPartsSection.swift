import SwiftUI

/// 「時間帯で探す」の段（朝、日中、夕方、夜）。探すの最初の画面で「季節で探す」の次に置く。
///
/// 2026-12-04 判断（owner 採用の案「探すのチップ」）: 前は「季節で探す」の下に時間帯のチップ（朝、夕方、夜）の1行があった。
/// 頭のチップ「時間帯」から飛べるよう、段に分けた。日中も出す（案の4枚）。
/// - **当たるものが無い時間帯の札は出さない**（「季節で探す」と同じ決まり・`shown(available:)`）。1つも無ければ段ごと出さない
/// - 当たるかどうかは、検索を送った後の時間帯の絞り込みと同じ物差し（`SearchView.availableDayParts`）
/// - 押すと、その時間帯で絞った結果へ移る（検索の後の絞り込みと同じ `SearchViewModel.select(dayPart:)`）
/// - 札は機材の札と同じ形（`SearchIconCard`）。時間帯の写真はアプリに持っていないので、印と時刻の区切りで見せる
struct SearchDayPartsSection: View {
    /// 出す時間帯（`shown(available:)` で絞った物）
    let parts: [ShootingTime.DayPart]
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

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: Self.eyebrow, spoken: L("時間帯", "Time of day"),
                             title: L("時間帯で探す", "Browse by time of day"))
                .padding(.horizontal, JPSpace.gutter)
            // 札は同じ幅、同じ高さ（`SearchCardRows`）。4枚が1列に入らなければ2列に折る
            SearchCardRows(spacing: SearchView.gearCardSpacing) {
                ForEach(parts) { part in
                    Button { onSelect(part) } label: {
                        SearchIconCard(symbol: Self.symbol(part), title: Self.title(part), detail: part.hours)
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

/// 印と名前と小さい字の札（板 Search の②の機材の札・2026-10-30 owner 採用）。機材と時間帯で同じ部品。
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
