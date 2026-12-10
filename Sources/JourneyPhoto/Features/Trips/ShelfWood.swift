import SwiftUI
import UIKit

// 旅の本棚の木の棚（2026-12-10 owner「推奨でお願い」・案の頁「旅の本棚の写真集」の「棚の木 ウォルナット」）。
//
// 前（2026-12-08）は灰白の壁と白い棚板。黒い画面になじむよう、上と左右の枠・奥の板・棚板をウォルナットの木にした。
// 黒い画面の中でいちばん明るい所が写真の背になる。数と色は `TripBookshelf` の「木の棚」。
// **枠と奥の板と影は、段ごとに1枚の絵**（`drawingGroup` は1回・背を押さえても描き直さない）。木目は小さな絵を1回だけ作って敷き詰める（`WoodGrain`）

/// 段の箱: 木の枠と奥の板（1枚の絵・`ShelfWall`）の中に本を並べ、下に木の棚板
struct ShelfCase<Books: View>: View {
    /// 並べる背の大きさ（左から・板に落ちる影の場所）
    let spines: [CGSize]
    @ViewBuilder let books: () -> Books

    var body: some View {
        let frame = CGFloat(TripBookshelf.frameWidth)
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                ShelfWall(spines: spines)
                books()
                    .padding(.horizontal, CGFloat(TripBookshelf.rowInset))
                    .frame(maxWidth: .infinity, minHeight: CGFloat(TripBookshelf.wallHeight),
                           maxHeight: CGFloat(TripBookshelf.wallHeight), alignment: .bottomLeading)
                    .clipped()
                    .padding(.horizontal, frame)
            }
            .frame(height: frame + CGFloat(TripBookshelf.wallHeight))
            ShelfPlank()
        }
        .padding(.horizontal, CGFloat(TripBookshelf.wallInset))
    }
}

/// 木の枠と奥の板（**段ごとに1枚の絵**・`drawingGroup` は1回）。押せない・読み上げない。
/// - 枠: 上と左右に 9pt。上は横の木目、左右は縦の木目。光は左上から（左が明るく右が暗い）。上の縁に 1pt の明かり
/// - 奥の板: 濃い木に縦の木目。上の枠の下と左右の枠の際に陰。本の影は板に落とす（光は左上から）
struct ShelfWall: View {
    let spines: [CGSize]

    var body: some View {
        let frame = CGFloat(TripBookshelf.frameWidth)
        let colors = TripBookshelf.frameColors.map(ProMarkColors.color)
        ZStack(alignment: .top) {
            // 左右の枠（縦の木目）
            HStack(spacing: 0) {
                side(colors)
                Spacer(minLength: 0)
                side(colors)
            }
            // 上の枠（横の木目）
            ZStack {
                LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
                WoodGrainFill(horizontal: true)
            }
            .frame(height: frame)
            .overlay(alignment: .top) {
                ProMarkColors.color(TripBookshelf.woodHighlight).opacity(TripBookshelf.woodHighlightOpacity).frame(height: 1)
            }
            back
                .frame(height: CGFloat(TripBookshelf.wallHeight))
                .clipped()
                .padding(.top, frame)
                .padding(.horizontal, frame)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 0,
                                          bottomTrailingRadius: 0, topTrailingRadius: 3))
        .shelfDrawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func side(_ colors: [Color]) -> some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
            WoodGrainFill(horizontal: false)
        }
        .frame(width: CGFloat(TripBookshelf.frameWidth))
    }

    /// 奥の板と、陰と、板に落ちる本の影
    private var back: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [ProMarkColors.color(TripBookshelf.backTop), ProMarkColors.color(TripBookshelf.backBottom)],
                           startPoint: .top, endPoint: .bottom)
            WoodGrainFill(horizontal: false)
                .opacity(TripBookshelf.grainBackOpacity)
            // 上の枠の下の陰と、左右の枠の際の陰
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.black.opacity(TripBookshelf.backShadeTop), Color.black.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: CGFloat(TripBookshelf.backShadeTopDepth))
                Spacer(minLength: 0)
            }
            HStack(spacing: 0) {
                LinearGradient(colors: [Color.black.opacity(TripBookshelf.backShadeSide), Color.black.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: CGFloat(TripBookshelf.backShadeSideDepth))
                Spacer(minLength: 0)
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(TripBookshelf.backShadeSide)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: CGFloat(TripBookshelf.backShadeSideDepth))
            }
            // 板に落ちる本の影（背の並びと同じ幅で、背の真ん中に）
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(spines.enumerated()), id: \.offset) { _, spine in
                    RoundedRectangle(cornerRadius: CGFloat(TripBookshelf.cornerRadius))
                        .fill(ProMarkColors.color(TripBookshelf.castColor).opacity(TripBookshelf.castOpacity))
                        .frame(width: spine.width, height: spine.height)
                        .blur(radius: CGFloat(TripBookshelf.castBlur / 2))
                        .offset(x: CGFloat(TripBookshelf.castX), y: CGFloat(TripBookshelf.castY))
                        .frame(width: spine.width + CGFloat(TripBookshelf.spineGap))
                }
            }
            .padding(.horizontal, CGFloat(TripBookshelf.rowInset))
        }
    }
}

/// 棚板。上の面 4pt と前の面 12pt の木の板に横の木目。前の面は左右に少しはみ出し、上の縁に明かり、下の黒い画面へ影
struct ShelfPlank: View {
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(colors: TripBookshelf.plankTopColors.map(ProMarkColors.color), startPoint: .top, endPoint: .bottom)
                WoodGrainFill(horizontal: true)
            }
            .frame(height: CGFloat(TripBookshelf.plankTop))
            ZStack {
                LinearGradient(stops: [.init(color: ProMarkColors.color(TripBookshelf.plankFrontColors[0]), location: 0),
                                       .init(color: ProMarkColors.color(TripBookshelf.plankFrontColors[1]), location: 0.45),
                                       .init(color: ProMarkColors.color(TripBookshelf.plankFrontColors[2]), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                WoodGrainFill(horizontal: true)
            }
            .overlay(alignment: .top) {
                ProMarkColors.color(TripBookshelf.woodHighlight).opacity(TripBookshelf.woodHighlightOpacity).frame(height: 1)
            }
            .frame(height: CGFloat(TripBookshelf.plankFront))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 1, bottomLeadingRadius: 3,
                                              bottomTrailingRadius: 3, topTrailingRadius: 1))
            .shadow(color: Color.black.opacity(TripBookshelf.plankShadow), radius: 7, y: 8)
            .padding(.horizontal, -CGFloat(TripBookshelf.plankOverhang))
        }
        // 描き置き（`drawingGroup`）にしない: 板の外へはみ出す分と、下の黒い画面へ落ちる影が切れる
        .accessibilityHidden(true)
    }
}

/// 本がまだ無いときの棚: 空の木の棚に点線の1冊（白 30%・押せない・読み上げない）
struct EmptyShelfCase: View {
    var body: some View {
        ShelfCase(spines: []) {
            RoundedRectangle(cornerRadius: CGFloat(TripBookshelf.cornerRadius))
                .strokeBorder(Color.white.opacity(TripBookshelf.emptyGhostOpacity), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(width: 46, height: 206)
                .padding(.leading, 8)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 木目を敷き詰めた面（縦の木目は左右の枠と奥の板、横の木目は上の枠と棚板）
struct WoodGrainFill: View {
    let horizontal: Bool

    var body: some View {
        Image(uiImage: horizontal ? WoodGrain.horizontal : WoodGrain.vertical)
            .resizable(resizingMode: .tile)
            .accessibilityHidden(true)
    }
}

/// 木目の小さな絵（2026-12-10 判断）。**アプリで1回だけ作って控える**（描くたびに・送るたびに作らない）。
/// 48×192 画素を 2 倍の絵（24×96pt）にする。明暗は `TripBookshelf.grain`。横の木目は同じ明暗の縦横を入れ替えた絵。
/// 暗い筋は焦げ茶、明るい筋は白みの橙（写真は描かない）。棚の段の数だけ敷き詰めても、絵はこの2枚を使い回す
///
/// 2026-12-10 判断（札 #857）: 2枚で約1万8千の升を塗るので、本棚を初めて描くときに主の糸で作ると、その1コマが重くなる
/// （Mac run 2317 の塞がりの記録: いちばん長い塞がりは、どの形でも本棚が出た直後の1コマ）。マイページが写真を読み終えたら
/// 主の糸の外で先に作る（`prepare`・`MyPageTripsShelf.prewarm`）。描き方は同じ（絵は同じ）
enum WoodGrain {
    /// 作った2枚。Debug では、作るのにかかった ms と主の糸で作ったかも持つ（UI テストの事実取り）
    struct Tiles: @unchecked Sendable {
        let vertical: UIImage
        let horizontal: UIImage
        #if DEBUG
        let milliseconds: Int
        let madeOnMain: Bool
        #endif
    }

    /// 初めて触ったときに1回だけ作る（どの糸から触ってもよい・Swift の `static let` は1回だけ作る）
    static let tiles: Tiles = makeTiles()

    /// 2枚を作る（呼んだ糸で作る）
    static func makeTiles() -> Tiles {
        #if DEBUG
        let start = ProcessInfo.processInfo.systemUptime
        let vertical = make(horizontal: false), horizontal = make(horizontal: true)
        return Tiles(vertical: vertical, horizontal: horizontal,
                     milliseconds: Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded()),
                     madeOnMain: Thread.isMainThread)
        #else
        return Tiles(vertical: make(horizontal: false), horizontal: make(horizontal: true))
        #endif
    }

    static var vertical: UIImage { tiles.vertical }
    static var horizontal: UIImage { tiles.horizontal }

    /// 主の糸の外で先に作る（もう作ってあれば何もしない）
    static func prepare() async {
        await OffMain.run { _ = tiles }
    }

    private static func make(horizontal: Bool) -> UIImage {
        let tile = TripBookshelf.grainTile
        let (columns, rows) = horizontal ? (tile.height, tile.width) : (tile.width, tile.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let point = 1.0 / Double(format.scale)
        func channels(_ rgb: UInt32) -> (Double, Double, Double) {
            (Double(rgb >> 16 & 0xFF) / 255, Double(rgb >> 8 & 0xFF) / 255, Double(rgb & 0xFF) / 255)
        }
        let dark = channels(TripBookshelf.grainDarkColor), light = channels(TripBookshelf.woodHighlight)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: Double(columns) * point, height: Double(rows) * point),
                                               format: format)
        return renderer.image { context in
            for y in 0..<rows {
                for x in 0..<columns {
                    // 横の木目は、縦の木目の明暗を縦横入れ替えて読む
                    let v = horizontal ? TripBookshelf.grain(x: y, y: x) : TripBookshelf.grain(x: x, y: y)
                    guard v != 0 else { continue }
                    let (r, g, b) = v < 0 ? dark : light
                    UIColor(red: r, green: g, blue: b, alpha: v < 0 ? -v * TripBookshelf.grainDark : v * TripBookshelf.grainLight).setFill()
                    context.fill(CGRect(x: Double(x) * point, y: Double(y) * point, width: point, height: point))
                }
            }
        }
    }
}
