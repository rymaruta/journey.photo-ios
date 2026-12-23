import SwiftUI

/// 場所の札（札 #797・2026-12-02・案A の模型 `.p-tile`）。探すの「場所から探す」の6つ、「47都道府県」の札、「季節で探す」の札で同じ部品。
///
/// - 正方形・角 14・写真はアプリに持つ作例（`PlaceCover`）。写真の上の字は白だけ（真鍮は写真の上では読めない）。
///   下 62% に黒 0 → 80% のかげを敷く
/// - 名前は明朝 18（`rowTitle`・明朝の下限。案の模型は 17）、件数は 12 の白 75% の等幅数字
/// - **写真の無い札**（写真を持たない札・2026-12-02 から47県すべてに写真がある）: 地は surface-3 に白 8% の縁。名前を左上、件数を左下（text-3）
/// - **0件の札**は薄く（55%）、件数の代わりに「まだありません」。押すと空の一覧（「まだ観光スポットがありません」）
/// - **横長の札**（`.wide`・北海道と沖縄）: 幅いっぱい・縦横 2.6:1・名前は明朝 22
/// - **季節の札**（`.season`・「季節で探す」）: 縦横 1.3:1
/// - 件数がまだ分からない（索引の読み込み中）ときは、件数の所に灰の骨格を置く（「0件」と言わない）
struct PlaceTile: View {

    let title: String
    /// 件数。nil はまだ分からない（読み込み中・読み込めなかった）
    let count: Int?
    let cover: PlaceCover?
    var shape: Shape = .square
    /// 件数を読み込んでいる最中（件数の所に骨格）。読み込めなかったときは false で、件数の所を空ける（「0件」と言わない）
    var loading = true

    /// 札の角（写真の札・板の `JPRadius.m`）
    nonisolated static let corner: CGFloat = JPRadius.m
    enum Shape {
        /// 正方形（場所の札・47都道府県の札）
        case square
        /// 横長（北海道と沖縄・縦横 2.6:1・名前は明朝 22）
        case wide
        /// 季節の札（縦横 1.3:1）
        case season

        var aspect: CGFloat {
            switch self {
            case .square: return 1
            case .wide: return 2.6
            case .season: return 1.3
            }
        }
    }

    private var solo: Bool { shape == .wide }
    /// かげの始まり（上から 38%）
    nonisolated static let shadeStart: CGFloat = 0.38

    /// 写真の上のかげ（下 62% に黒 0 → 80%）。時間帯の写真の札（`SearchDayPartCard`）も同じかげ
    static var shade: LinearGradient {
        LinearGradient(stops: [.init(color: .black.opacity(0), location: shadeStart),
                               .init(color: .black.opacity(0.8), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// 件数の字（「75件」。0件は「まだありません」）
    nonisolated static func spotCount(_ n: Int) -> String {
        n == 0 ? L("まだありません", "None yet") : L("\(n)か所", n == 1 ? "1 spot" : "\(n) spots")
    }

    private var isZero: Bool { count == 0 }

    var body: some View {
        Color.clear
            .aspectRatio(shape.aspect, contentMode: .fit)
            .overlay {
                if let cover {
                    Image(cover.asset)
                        .resizable()
                        .scaledToFill()
                        .accessibilityHidden(true)
                } else {
                    WebTheme.surface3
                }
            }
            .overlay {
                if cover != nil { Self.shade }
            }
            .overlay(alignment: cover == nil ? .topLeading : .bottomLeading) { label }
            .clipShape(RoundedRectangle(cornerRadius: Self.corner))
            .overlay {
                if cover == nil {
                    RoundedRectangle(cornerRadius: Self.corner).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline)
                }
            }
            .opacity(isZero ? 0.55 : 1)
            .contentShape(RoundedRectangle(cornerRadius: Self.corner))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var label: some View {
        if cover != nil {
            VStack(alignment: .leading, spacing: 2) {
                name.shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                countText.foregroundStyle(Color.white.opacity(0.75))
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.bottom, 9)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                name
                Spacer(minLength: JPSpace.xxs)
                countText.foregroundStyle(WebTheme.text3)
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var name: some View {
        Text(title)
            .font(solo ? JPFont.cardTitle : JPFont.rowTitle)
            .foregroundStyle(Color.white)
            .lineLimit(2)
            .minimumScaleFactor(0.85)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var countText: some View {
        if let count {
            Text(Self.spotCount(count))
                .font(solo ? JPFont.footnote.monospacedDigit() : JPFont.caption.monospacedDigit())
                .lineLimit(1)
        } else if loading {
            // 件数を読み込んでいる間は灰の骨格（「0件」「まだありません」と言わない）
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white.opacity(0.25))
                .frame(width: 32, height: 10)
                .padding(.vertical, 3)
        }
    }

    private var spoken: String {
        var parts = [title]
        if let count { parts.append(Self.spotCount(count)) }
        if let cover { parts.append(L("写真: \(cover.spot)", "Photo: \(cover.spot)")) }
        return parts.joined(separator: L("、", ", "))
    }
}

/// 札を3列に並べる（大きな文字では2列にして、名前を切らない・案の模型の `.scr.big`）
struct PlaceTileGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    /// 2列にする字の大きさ（標準の大きさの上から2つ目から）
    nonisolated static func columns(for size: DynamicTypeSize) -> Int {
        size >= .xxLarge ? 2 : 3
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs, alignment: .top),
                                 count: Self.columns(for: typeSize)),
                  alignment: .leading, spacing: JPSpace.xs) {
            content()
        }
        .padding(.horizontal, JPSpace.gutter)
    }
}

/// 札の写真の出典（作者・ライセンス・出典のページ）。**写真と必ず一緒に出す**（CC BY・CC BY-SA の条件）。
/// 札の下の「写真の出典」から開く（札そのものには字を重ねない・案の模型の札の形のまま）
struct PlaceCoverCreditsSheet: View {
    let credits: [PhotoCredit]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(L("この画面の写真は Wikimedia Commons から使っています。押すと出典のページとライセンスを開けます。",
                           "Photos on this screen are from Wikimedia Commons. Tap one to open its source page and license."))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, JPSpace.s)
                    ForEach(credits) { credit in
                        CreditLinksMenu(links: credit.links, accessibilityLabel: "\(credit.spot)、\(credit.line)",
                                        alignment: .leading) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(credit.spot)
                                    .font(JPFont.bodyEmphasis)
                                    .foregroundStyle(WebTheme.text)
                                Text(credit.line)
                                    .font(JPFont.caption)
                                    .foregroundStyle(WebTheme.accent)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, JPSpace.xs)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                        }
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
                .padding(.vertical, JPSpace.m)
            }
            .webScreen()
            .navigationTitle(L("写真の出典", "Photo credits"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SheetCloseButton()
                }
            }
        }
        .accessibilityIdentifier("search.places.credits")
    }
}

/// 「写真の出典」の小さな文字ボタン（札の並びの下・当たり 44）
struct PlaceCoverCreditsButton: View {
    let credits: [PhotoCredit]
    @State private var open = false

    init(credits: [PhotoCredit]) { self.credits = credits }

    init(covers: [PlaceCover]) { self.init(credits: covers.map(\.photoCredit)) }

    var body: some View {
        if !credits.isEmpty {
            Button { open = true } label: {
                Text(L("写真の出典", "Photo credits"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search.places.creditsButton")
            .sheet(isPresented: $open) { PlaceCoverCreditsSheet(credits: credits) }
        }
    }
}
