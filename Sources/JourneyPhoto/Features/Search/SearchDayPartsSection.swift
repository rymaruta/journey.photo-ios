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

    @Environment(\.dynamicTypeSize) private var typeSize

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

    /// 列の数。ふだんは4つを1列に、大きな文字では2列に折る（字を切らない）
    nonisolated static func columns(for size: DynamicTypeSize) -> Int {
        size >= .xLarge ? 2 : 4
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: Self.eyebrow, spoken: L("時間帯", "Time of day"),
                             title: L("時間帯で探す", "Browse by time of day"))
                .padding(.horizontal, JPSpace.gutter)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SearchView.gearCardSpacing, alignment: .top),
                                     count: Self.columns(for: typeSize)),
                      alignment: .leading, spacing: SearchView.gearCardSpacing) {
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
