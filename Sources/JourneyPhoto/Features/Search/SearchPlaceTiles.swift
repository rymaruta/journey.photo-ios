import SwiftUI

/// 選ぶ札の写真の枠（場所、季節、時間帯、国の札で同じ部品）。角 14、白 8% の縁。**写真の上には何も置かない**
struct TilePhotoFrame<Face: View>: View {
    /// 縦横の比（幅 ÷ 高さ）
    let aspect: CGFloat
    /// 幅の決まっていない並びでの幅（`SearchCardRows` が列の数を決める物差し）。ほかの並びでは使わない
    var idealWidth: CGFloat = 10
    @ViewBuilder let face: () -> Face

    var body: some View {
        Color.clear
            .frame(idealWidth: idealWidth, idealHeight: idealWidth / aspect)
            .aspectRatio(aspect, contentMode: .fit)
            .overlay { face() }
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            .overlay {
                RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline)
            }
    }
}

/// 写真の無い札の面（灰の地の真ん中に印）
struct TileSymbolFace: View {
    let symbol: String

    var body: some View {
        ZStack {
            WebTheme.surface3
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(WebTheme.text3)
        }
        .accessibilityHidden(true)
    }
}

/// 場所の札（札 #797）。探すの「場所から探す」の6つ、「47都道府県」の札、「季節で探す」の札で同じ部品。
///
/// - 写真（`TilePhotoFrame`・アプリに持つ作例 `PlaceCover`）の**下**に名前と件数（2026-12-28 owner「写真に字を重ねない」。
///   前は写真の上に白い字と黒いかげを重ねていた）。海外の国の札（`CountryTile`）と同じ形。寸法は板 SearchHome と PrefectureGrid
/// - 件数の所はいつも同じ高さ（読み込み中は灰の骨格、読めなかったときは「—」。「0か所」と言わない・`CountFace`）
/// - **写真の無い札**: 灰の地に印。名前と件数は同じ所
/// - **0件の札**は薄く（55%）、件数の代わりに「まだありません」。押すと空の一覧（「まだ観光スポットがありません」）
/// - **横長の札**（`.band`・北海道と沖縄）: 幅いっぱい・縦横 2.6:1。名前と件数は段の見出しにあるので、写真だけ
struct PlaceTile: View {

    let title: String
    /// 件数。nil はまだ分からない（読み込み中・読み込めなかった）
    let count: Int?
    let cover: PlaceCover?
    var shape: Shape = .landscape
    /// 件数を読み込んでいる最中（件数の所に骨格）。読み込めなかったときは false（「—」）
    var loading = true

    enum Shape {
        /// 探すの最初の画面の札（場所と季節・縦横 3:2・名前は明朝 18）
        case landscape
        /// 47都道府県の札（正方形・名前は 15 の太字）
        case square
        /// 47都道府県の北海道と沖縄（横長 2.6:1・字なし）
        case band

        var aspect: CGFloat {
            switch self {
            case .landscape: return 1.5
            case .square: return 1
            case .band: return 2.6
            }
        }

        /// 写真の下に名前と件数を出すか
        var showsLabel: Bool { self != .band }
        /// 写真と名前の間
        var labelGap: CGFloat { self == .landscape ? JPSpace.xs : 6 }
        /// 名前と件数の左の余り
        var labelInset: CGFloat { self == .square ? 2 : 0 }
        var nameFont: Font { self == .landscape ? JPFont.rowTitle : JPFont.bodyEmphasis }
    }

    /// 件数の所に出すもの
    enum CountFace: Equatable {
        case text(String)
        /// 読み込んでいる最中の灰の骨格
        case skeleton
    }

    nonisolated static func countFace(_ count: Int?, loading: Bool) -> CountFace {
        if let count { return .text(spotCount(count)) }
        return loading ? .skeleton : .text("—")
    }

    /// 件数の字（「75か所」。0件は「まだありません」）
    nonisolated static func spotCount(_ n: Int) -> String {
        n == 0 ? L("まだありません", "None yet") : L("\(n)か所", n == 1 ? "1 spot" : "\(n) spots")
    }

    private var isZero: Bool { count == 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: shape.labelGap) {
            TilePhotoFrame(aspect: shape.aspect) {
                if let cover {
                    Image(cover.asset)
                        .resizable()
                        .scaledToFill()
                } else {
                    TileSymbolFace(symbol: "camera")
                }
            }
            if shape.showsLabel { label }
        }
        .opacity(isZero ? 0.55 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(shape.nameFont)
                .foregroundStyle(WebTheme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
            countText
        }
        .padding(.leading, shape.labelInset)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var countText: some View {
        switch Self.countFace(count, loading: loading) {
        case .text(let text):
            Text(text)
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
                .lineLimit(1)
        case .skeleton:
            // 字と同じ高さを取り、件数が入っても下の札を動かさない
            Text(verbatim: "0")
                .font(JPFont.caption.monospacedDigit())
                .hidden()
                .frame(width: 36, alignment: .leading)
                .overlay { RoundedRectangle(cornerRadius: 5).fill(WebTheme.surface6).frame(height: 10) }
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
    /// 札の段の間（板: 探すの最初の画面 12、47都道府県 16）
    var rowSpacing: CGFloat = JPSpace.s
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    /// 2列にする字の大きさ（標準の大きさの上から2つ目から）
    nonisolated static func columns(for size: DynamicTypeSize) -> Int {
        size >= .xxLarge ? 2 : 3
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs, alignment: .top),
                                 count: Self.columns(for: typeSize)),
                  alignment: .leading, spacing: rowSpacing) {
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
