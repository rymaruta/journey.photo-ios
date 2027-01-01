import SwiftUI

/// 中身と確率。上から、ガラスの中の20個、機械の胴に出る確率、決まりの文、種類ごとの部品 108 点の絵。
/// **確率は必ず出す**（めずらしさごとと、1点あたり）。下へ送っても、印の意味と1点あたりの確率が上に残る
struct TrunkGachaOddsView: View {
    let odds: TrunkOdds

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var thumbs = TrunkPartThumbs()
    /// 押した部品（大きく見る）
    @State private var picked: TrunkPart?
    /// 送り始めた（題の地を黒くする。いちばん上では球が題の後ろに見える）
    @State private var scrolled = false

    var body: some View {
        GeometryReader { geo in
            page(Double(geo.size.width)).viewTypeBoundary()
        }
        .webScreen()
        .toolbarBackground(scrolled ? .visible : .hidden, for: .navigationBar)
        .navigationTitle(TrunkOdds.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $picked) { part in
            TrunkOddsPartSheet(part: part, odds: odds)
                .jpSheetDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
        }
        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.odds")
    }

    private func page(_ width: Double) -> some View {
        let edge = width < 350 ? 16.0 : 20
        return ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                TrunkOddsGlobe(width: width, thumbs: thumbs) { picked = $0 }.viewTypeBoundary()
                VStack(alignment: .leading, spacing: 0) {
                    card.viewTypeBoundary()
                    if odds.onlyMissing { now.viewTypeBoundary() }
                    rules.viewTypeBoundary()
                    inside.viewTypeBoundary()
                }
                .padding(.horizontal, edge)
                Section {
                    ForEach(TrunkPartKind.allCases) { kind in
                        TrunkOddsBoard(kind: kind, odds: odds, thumbs: thumbs) { picked = $0 }
                            .padding(.horizontal, edge - 4)
                            .padding(.top, 12)
                    }
                } header: {
                    TrunkOddsStrip(odds: odds)
                        .padding(.horizontal, edge + 4)
                        .background(WebTheme.background)
                        .hairline(.bottom)
                        .accessibilityIdentifier("trunk.odds.strip")
                }
            }
            .padding(.bottom, 32)
            .onGeometryChange(for: Bool.self) { proxy in
                ScrolledUnderClock.covered(contentMinY: proxy.frame(in: .scrollView).minY)
            } action: { scrolled = $0 }
        }
    }

    // MARK: 機械の胴の札

    /// 黒塗りに真鍮の細い線。機械の胴と同じ作り
    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { cardTitle; Spacer(minLength: 0); globeNote }
                VStack(alignment: .leading, spacing: 2) { cardTitle; globeNote }
            }
            .padding(.bottom, 4)
            ForEach(TrunkPartRarity.allCases, id: \.self) { rarity in
                TrunkOddsRow(rarity: rarity)
                    .overlay(alignment: .top) { if rarity != .common { TrunkStyle.line.frame(height: 1) } }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .background {
            let shape = UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 16, bottomTrailingRadius: 16, topTrailingRadius: 12)
            shape.fill(RadialGradient(gradient: .trunk("303035 0, 1B1B1F .42, 0D0D0F 1"), center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 420))
                .overlay(shape.strokeBorder(Color.white.opacity(0.13), lineWidth: 1))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WebTheme.accent.opacity(0.5), lineWidth: 1).padding(7))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.odds.perPart")
    }

    private var cardTitle: some View {
        Text(L("出る確率", "Odds"))
            .font(JPFont.rowTitle)
            .foregroundStyle(WebTheme.accent)
            .accessibilityAddTraits(.isHeader)
    }

    private var globeNote: some View {
        Text(TrunkOdds.globeNote).font(JPFont.caption).foregroundStyle(TrunkStyle.muted)
    }

    // MARK: 残りが少ないとき、決まりの文、部品の見出し

    /// 残り12点以下: いまの1点あたりの確率を、下へ送らなくても見せる
    private var now: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(odds.leftTitle)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.accent)
                .accessibilityIdentifier("trunk.odds.now")
            TrunkOddsStrip(odds: odds)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .trunkCard(radius: 12, border: WebTheme.accent.opacity(0.45))
        .padding(.top, 12)
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(TrunkOdds.rules, id: \.self) { rule in
                Text(rule).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(JPFont.footnote)
        .foregroundStyle(TrunkStyle.muted)
        .padding(.horizontal, 4)
        .padding(.top, 14)
    }

    private var inside: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { insideTitle; Spacer(minLength: 0); insideCount }
                VStack(alignment: .leading, spacing: 2) { insideTitle; insideCount }
            }
            if !odds.owned.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TrunkOddsCheck()
                    Text(TrunkOdds.ownedNote).font(JPFont.footnote).foregroundStyle(TrunkStyle.muted)
                }
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 24)
        .padding(.bottom, 8)
    }

    private var insideTitle: some View {
        Text(L("入っている部品", "Inside"))
            .font(JPFont.rowTitle)
            .foregroundStyle(WebTheme.text)
            .accessibilityAddTraits(.isHeader)
    }

    private var insideCount: some View {
        Text(TrunkOdds.inside).font(JPFont.mono(13)).foregroundStyle(TrunkStyle.muted)
    }
}

/// めずらしさ1つの行: 空のカプセル、名前と点数と1点あたり、大きい％
private struct TrunkOddsRow: View {
    let rarity: TrunkPartRarity
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = TrunkOdds.count(TrunkPartCatalog.count(rarity)), each = TrunkGachaText.percentText(TrunkGachaText.perPart(rarity))
        HStack(spacing: 12) {
            TrunkClearCapsuleIcon(rarity: rarity)
            VStack(alignment: .leading, spacing: 2) {
                Text(rarity.name).font(JPFont.body).foregroundStyle(WebTheme.text)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { detail(count, each) }
                    VStack(alignment: .leading, spacing: 2) { detail(count, each) }
                }
                if typeSize.isAccessibilitySize { percent }
            }
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize { percent }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([rarity.name, "\(rarity.percent)%", count, "\(TrunkOdds.perPartTitle) \(each)"].joined(separator: L("、", ", ")))
    }

    @ViewBuilder
    private func detail(_ count: String, _ each: String) -> some View {
        Text(count).font(JPFont.mono(13)).foregroundStyle(TrunkStyle.muted)
        HStack(spacing: 4) {
            Text(TrunkOdds.perPartTitle).font(JPFont.footnote).foregroundStyle(TrunkStyle.muted)
            Text(each).font(JPFont.mono(13, medium: true)).foregroundStyle(WebTheme.text)
        }
    }

    private var percent: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text("\(rarity.percent)").font(JPFont.number(28, weight: .semibold, relativeTo: .title)).foregroundStyle(WebTheme.text)
            Text("%").font(JPFont.number(16, weight: .medium, relativeTo: .callout)).foregroundStyle(TrunkStyle.muted)
        }
        .fixedSize()
    }
}

/// 印の意味と、いまの1点あたりの確率の1行。狭いときと大きい字では、めずらしさの名前を省いて印だけにする（読み上げは名前を言う）
private struct TrunkOddsStrip: View {
    let odds: TrunkOdds

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { title(lines: true); items(named: true) }
            HStack(spacing: 10) { title(lines: true); items(named: false) }
            VStack(alignment: .leading, spacing: 4) {
                title(lines: false)
                HStack(spacing: 6) { items(named: false) }
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
        // 上に残る帯なので、部品の見える所を狭めすぎない大きさで止める
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(odds.spokenStrip)
    }

    private func title(lines: Bool) -> some View {
        Text(odds.perPartTitle(lines: lines)).font(JPFont.caption).foregroundStyle(TrunkStyle.muted).fixedSize()
    }

    private func items(named: Bool) -> some View {
        ForEach(TrunkPartRarity.allCases, id: \.self) { rarity in
            Spacer(minLength: 0)
            TrunkOddsStripItem(rarity: rarity, percent: odds.perPartText(rarity), named: named)
        }
    }
}

/// 帯の中のめずらしさ1つ（印、名前、1点あたりの確率）
private struct TrunkOddsStripItem: View {
    let rarity: TrunkPartRarity
    let percent: String
    let named: Bool

    var body: some View {
        HStack(alignment: named ? .top : .center, spacing: 6) {
            TrunkRarityMark(rarity: rarity, size: 9).padding(.top, named ? 3 : 0)
            VStack(alignment: .leading, spacing: 1) {
                if named { Text(rarity.name).font(JPFont.caption).foregroundStyle(TrunkStyle.muted) }
                Text(percent).font(JPFont.mono(13, medium: true)).foregroundStyle(WebTheme.text)
            }
        }
        .fixedSize()
    }
}

/// 持っている部品の印
private struct TrunkOddsCheck: View {
    var body: some View {
        Image(systemName: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(WebTheme.accent)
    }
}

/// 種類1つの部品（黒い布張りの板に真鍮の名札）。4列、大きい字では2列
private struct TrunkOddsBoard: View {
    let kind: TrunkPartKind
    let odds: TrunkOdds
    let thumbs: TrunkPartThumbs
    let pick: (TrunkPart) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let parts = TrunkPartCatalog.parts(of: kind), columns = typeSize.isAccessibilitySize ? 2 : 4
        VStack(spacing: 0) {
            HStack {
                Text(kind.title)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.accentText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background { plate }
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(TrunkOdds.count(parts.count)).font(JPFont.mono(13)).foregroundStyle(TrunkStyle.muted).fixedSize()
            }
            .padding(12)
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(stride(from: 0, to: parts.count, by: columns)), id: \.self) { start in
                    GridRow {
                        ForEach(Array(parts[start..<min(start + columns, parts.count)].enumerated()), id: \.element) { i, part in
                            TrunkOddsCell(part: part, order: start + i, odds: odds, thumbs: thumbs, large: columns == 2, pick: pick)
                        }
                    }
                }
            }
        }
        .background {
            RadialGradient(gradient: .trunk("323234 0, 262628 .55, 1B1B1D 1"), center: UnitPoint(x: 0.18, y: 0), startRadius: 0, endRadius: 480)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.12), lineWidth: 1).allowsHitTesting(false))
    }

    private var plate: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(LinearGradient(gradient: .trunk(TrunkGachaArt.sheet), startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 4)
                .strokeBorder(LinearGradient(gradient: .trunk(TrunkGachaArt.bevel), startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.55), radius: 1.5, x: 1, y: 2)
    }
}

/// 部品1点。右上にめずらしさの印、持っていれば名前の前に印。押すと大きく見る
private struct TrunkOddsCell: View {
    let part: TrunkPart
    let order: Int
    let odds: TrunkOdds
    let thumbs: TrunkPartThumbs
    let large: Bool
    let pick: (TrunkPart) -> Void

    var body: some View {
        Button { pick(part) } label: {
            VStack(spacing: 2) {
                TrunkPartThumb(part: part, order: order, thumbs: thumbs, size: large ? 112 : TrunkPartThumbs.size)
                TrunkOddsPartName(name: part.name, owned: odds.has(part))
            }
            .padding(.top, 12)
            .padding(.bottom, 10)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // 黒い部品が地に沈まないように、後ろを明るくする
            .background {
                EllipticalGradient(gradient: .trunk("FFFAF0 0 .27, FFFAF0 1 0"), center: UnitPoint(x: 0.5, y: 0.42), startRadiusFraction: 0, endRadiusFraction: 0.5)
            }
            .overlay(alignment: .top) { Color.black.opacity(0.55).frame(height: 1) }
            .overlay(alignment: .topTrailing) { TrunkRarityMark(rarity: part.rarity, size: 9).padding(8) }
            .contentShape(Rectangle())
        }
        .buttonStyle(TrunkPressStyle())
        .accessibilityLabel(odds.spoken(part))
        .accessibilityHint(L("大きく見ます", "See it larger"))
        .accessibilityIdentifier("trunk.odds.part.\(part.id)")
    }
}

/// 部品の名前。持っていれば前に印
private struct TrunkOddsPartName: View {
    let name: String
    let owned: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if owned { TrunkOddsCheck() }
            Text(name)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 押した部品を大きく見る（めずらしさ、いまの1点あたりの確率、持っているか）
private struct TrunkOddsPartSheet: View {
    let part: TrunkPart
    let odds: TrunkOdds

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                TrunkOpenedCapsule(part: part)
                Text(TrunkGachaText.title(part))
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("trunk.odds.sheet")
                TrunkOddsSheetRow(title: L("めずらしさ", "Rarity"), value: part.rarity.name) { TrunkRarityMark(rarity: part.rarity, size: 10) }
                TrunkOddsSheetRow(title: odds.perPartTitle(), value: odds.perPartText(part)) { EmptyView() }
                if odds.has(part) { TrunkOddsSheetRow(title: L("部品箱", "Parts box"), value: TrunkOdds.have) { TrunkOddsCheck() } }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .jpSheetHeader(closeIdentifier: "trunk.odds.sheet.close", background: WebTheme.sheet)
        .background(WebTheme.sheet)
    }
}

/// 大きく見るシートの1行（題、印、値）
private struct TrunkOddsSheetRow<Mark: View>: View {
    let title: String
    let value: String
    @ViewBuilder let mark: Mark

    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(TrunkStyle.muted)
            Spacer(minLength: 8)
            mark
            Text(value).monospacedDigit().foregroundStyle(WebTheme.text)
        }
        .font(JPFont.body)
        .padding(.vertical, 12)
        .hairline(.top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

extension TrunkGachaOddsView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TrunkGachaOddsView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("page", D.type { (v: V) in v.page(1) }),
            ("card", D.type { (v: V) in v.card }),
            ("now", D.type { (v: V) in v.now }),
            ("rules", D.type { (v: V) in v.rules }),
            ("inside", D.type { (v: V) in v.inside }),
            ("Globe", TrunkOddsGlobe.Body.self),
            ("Row", TrunkOddsRow.Body.self),
            ("Strip", TrunkOddsStrip.Body.self),
            ("StripItem", TrunkOddsStripItem.Body.self),
            ("Board", TrunkOddsBoard.Body.self),
            ("Cell", TrunkOddsCell.Body.self),
            ("PartName", TrunkOddsPartName.Body.self),
            ("Thumb", TrunkPartThumb.Body.self),
            ("PartSheet", TrunkOddsPartSheet.Body.self),
            ("SheetRow", TrunkOddsSheetRow<TrunkRarityMark>.Body.self),
            ("OpenedCapsule", TrunkOpenedCapsule.Body.self),
        ]
    }
}
