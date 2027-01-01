import SwiftUI

/// 透きとおったカプセルの絵（「中身と確率」。中の部品が見える）。中心が原点、半径 30、受け皿の口は y = 7。
/// 受け皿の色と印でめずらしさを分ける: 生成りに輪、真鍮に丸、黒塗りにひし形
enum TrunkClearCapsule {
    static let radius = 30.0
    /// 影まで入る枠の半分
    static let reach = 34.0
    private static let half = "M-29.17 7A29.17 6 0 0 0 29.17 7A30 30 0 0 1 -29.17 7Z"
    private static let mouth = "M-29.17 7A29.17 6 0 1 1 29.17 7A29.17 6 0 1 1 -29.17 7Z"

    /// 口の奥の色と、奥の縁
    private static func inside(_ rarity: TrunkPartRarity) -> (fill: UInt32, rim: UInt32) {
        switch rarity {
        case .common: return (0x8E846F, 0xFFFDF6)
        case .rare: return (0x5E4722, 0xE6CB90)
        case .veryRare: return (0x030303, 0xC9A66B)
        }
    }

    /// 部品の後ろ（`open` はふたを開けた姿）
    static func back(_ c: GraphicsContext, _ rarity: TrunkPartRarity, open: Bool = false) {
        let color = inside(rarity)
        if !open { c.disc(0, 0, 29.6, .rad(-8, -12, 42, "FFFFFF 0 .13, FFFFFF .6 .05, FFFFFF 1 .1")) }
        c.fill(mouth, .hex(color.fill, open ? 1 : 0.75))
        if open { c.line("M-29.17 7A29.17 6 0 0 1 29.17 7", .hex(color.rim, 0.7), 1) }
    }

    /// 部品の手前の受け皿と、めずらしさの印
    static func cup(_ c: GraphicsContext, _ rarity: TrunkPartRarity) {
        let (face, lip, width): (String, String, Double)
        switch rarity {
        case .common: (face, lip, width) = ("FFFDF6 0, E9E1CF .4, B9AE97 1", "FFFFFF 0, FFFDF6 .5, 9A907C 1", 1.5)
        case .rare: (face, lip, width) = ("F2DFAE 0, C9A66B .45, 7E6438 1", "FFF6DC 0, E6CB90 .5, 8F6D3A 1", 1.5)
        case .veryRare: (face, lip, width) = ("4A4A50 0, 1D1D21 .4, 08080A 1", "F6E6BC 0, C9A66B .5, 8F6D3A 1", 2.2)
        }
        c.fill(half, .lin(-30, -6, 30, 18, face))
        c.fill(half, .rad(-11, 4, 44, "FFFFFF 0 .2, FFFFFF .3 0, 000000 .55 0, 000000 1 .5"))
        c.line("M-29.17 7A29.17 6 0 0 0 29.17 7", .lin(-29, 0, 29, 0, lip), width)
        switch rarity {
        case .common: c.ring(0, 20.6, 4, .hex(0x6E6350), 1.6)
        case .rare: c.disc(0, 20.6, 4.3, .hex(0x4A3615))
        case .veryRare: c.fill("M0 15.4L5.2 20.6L0 25.8L-5.2 20.6Z", .hex(0xE3C98F))
        }
    }

    /// 透きとおった上の半分
    static func dome(_ c: GraphicsContext) {
        c.fill("M-29.17 7A30 30 0 1 1 29.17 7A29.17 6 0 0 1 -29.17 7Z",
               .rad(-9, -11, 38, "FFFFFF 0 .1, FFFFFF .35 .02, FFFFFF .8 .03, FFFFFF 1 .22"))
        c.line("M-29.17 7A30 30 0 1 1 29.17 7", .lin(-22, -22, 24, 14, "FFFFFF 0 .8, FFFFFF .45 .28, FFFFFF 1 .42"), 1)
        c.fill("M-23.5 -7Q-21 -20 -7 -24.5L-4 -21.5Q-16 -17.5 -19 -5Z", .lin(-22, -22, -10, -4, "FFFFFF 0 .62, FFFFFF 1 .06"))
        c.line("M23.5 -9A25 25 0 0 1 25.6 2", .hex(0xFFFFFF, 0.34), 1.4, round: true)
    }

    /// 閉じたカプセル。`part` は部品の絵（`TrunkPartThumbs`）
    static func shut(_ c: GraphicsContext, _ rarity: TrunkPartRarity, part: (image: Image, box: TrunkRect)? = nil) {
        back(c, rarity)
        if let part {
            let b = part.box, k = min(0.66, 39 / b.w, 35 / b.h, 46 / (b.w * b.w + b.h * b.h).squareRoot())
            // 絵は 96 の枠の外に影の余白を持つ
            let margin = TrunkPartThumbs.margin * 96 / TrunkPartThumbs.size
            c.draw(part.image, in: CGRect(x: -(b.midX + margin) * k, y: -7 - (b.midY + margin) * k,
                                          width: (96 + 2 * margin) * k, height: (96 + 2 * margin) * k))
        }
        cup(c, rarity)
        dome(c)
    }
}

/// 確率の札の印（中が空のカプセル）
struct TrunkClearCapsuleIcon: View {
    let rarity: TrunkPartRarity
    var size = 40.0

    var body: some View {
        Canvas { ctx, _ in
            var c = ctx.moved(size / 2, size / 2)
            c.scaleBy(x: size / 62, y: size / 62)
            TrunkClearCapsule.shut(c, rarity)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 機械のガラスの球と台。中の20個は、出る確率と同じ割合（`TrunkOdds.globe`）。押した部品を大きく見る
struct TrunkOddsGlobe: View {
    let width: Double
    let thumbs: TrunkPartThumbs
    let pick: (TrunkPart) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 下から順に入れたカプセルの絵（`TrunkOdds.globe` の並びの番号）
    @State private var pile: [Int: Image] = [:]

    /// 球の直径。上は題の後ろへ回す
    static func side(_ width: Double) -> Double { min(width - (width < 350 ? 36 : 48), 304) }
    static let underBar = 56.0

    private var side: Double { Self.side(width) }
    private var k: Double { side / 260 }
    private var capsule: Double { side / 2 * 27 / 171.5 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            machine { TrunkGachaArt.well($0) }
            ForEach(Array(TrunkOdds.globe.enumerated()), id: \.offset) { i, item in
                if let image = pile[i] { button(item, image) }
            }
            machine {
                TrunkGachaArt.glass($0, floor: 0.22)
                TrunkGachaArt.collar($0.moved(-20, -12))
            }
            // 題の字の後ろは暗く消す
            LinearGradient(gradient: .trunk("000000 0, 000000 .07, 000000 .39 .72, 000000 1 0"), startPoint: .top, endPoint: .bottom)
                .frame(width: width, height: 118)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: 262 * k, alignment: .topLeading)
        .padding(.top, -Self.underBar)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TrunkOdds.globeNote)
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("trunk.odds.globe")
        .task { await fill() }
    }

    /// 球の絵（260 の箱。台ははみ出す分も描く）
    private func machine(_ draw: @escaping (GraphicsContext) -> Void) -> some View {
        Canvas { ctx, _ in
            var c = ctx.moved(20 * k, 0)
            c.scaleBy(x: k, y: k)
            draw(c)
        }
        .frame(width: 300 * k, height: 264 * k)
        .offset(x: width / 2 - 150 * k)
        .allowsHitTesting(false)
    }

    private func button(_ item: TrunkOdds.Capsule, _ image: Image) -> some View {
        let side = capsule * 2 * TrunkClearCapsule.reach / TrunkClearCapsule.radius
        return Button { pick(item.part) } label: {
            image.resizable()
                .frame(width: side, height: side)
                .frame(width: max(44, capsule * 2), height: max(44, capsule * 2))
                .contentShape(Circle())
        }
        .buttonStyle(TrunkPressStyle())
        .position(x: width / 2 + item.x * self.side / 2, y: self.side / 2 * (1 + item.y))
        .transition(.offset(y: -26).combined(with: .opacity))
    }

    /// 1コマに1つずつ、下から絵にして入れる。動きを減らす人には、そろってから出す
    private func fill() async {
        guard pile.isEmpty else { return }
        var made: [Int: Image] = [:]
        for (i, item) in TrunkOdds.globe.enumerated().reversed() {
            guard let image = picture(item) else { continue }
            made[i] = image
            if !reduceMotion { withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) { pile[i] = image } }
            try? await Task.sleep(for: .milliseconds(16))
        }
        if reduceMotion { pile = made }
    }

    private func picture(_ item: TrunkOdds.Capsule) -> Image? {
        guard let part = thumbs.image(item.part) else { return nil }
        let box = TrunkOdds.artBox(item.part), reach = TrunkClearCapsule.reach
        return Canvas { ctx, _ in
            let c = ctx.moved(reach, reach)
            TrunkGachaArt.soft(c, 1.5, 4, 32, 30, 0.65)
            TrunkClearCapsule.shut(c.moved(0, 0, item.tilt), item.part.rarity, part: (part, box))
        }
        .frame(width: reach * 2, height: reach * 2)
        .picture()
    }
}

/// 開いたカプセルから出た部品（部品を押したシート）
struct TrunkOpenedCapsule: View {
    let part: TrunkPart

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened = false

    private static let height = 196.0
    /// カプセルの中心の、枠の真ん中からのずれ
    private static let drop = 24.0

    var body: some View {
        let box = TrunkOdds.artBox(part), k = min(1.75, 124 / box.w, 124 / box.h)
        ZStack {
            layer {
                $0.glow(0, -46, 120, 96, "FFFFFF 0 .16, FFFFFF 1 0")
                $0.glow(4, 64, 86, 11, "000000 .5 .65, 000000 1 0")
                TrunkClearCapsule.back(Self.scaled($0), part.rarity, open: true)
            }
            layer { TrunkClearCapsule.dome(Self.scaled($0)) }
                .rotationEffect(.degrees(opened ? -38 : 0), anchor: UnitPoint(x: 0.5, y: 0.55))
                .offset(x: opened ? -62 : 0, y: opened ? -12 : 0)
            TrunkPartView(part: part, size: 96 * k)
                .offset(x: (48 - box.midX) * k, y: (48 - box.midY) * k)
                .scaleEffect(opened ? 1 : 0.62)
                .offset(y: Self.drop - 46 + (opened ? 0 : 14))
            layer { TrunkClearCapsule.cup(Self.scaled($0), part.rarity) }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(reduceMotion ? nil : .timingCurve(0.3, 0.7, 0.3, 1, duration: 0.5).delay(0.14)) { opened = true }
        }
    }

    private static func scaled(_ c: GraphicsContext) -> GraphicsContext {
        var c = c
        c.scaleBy(x: 2.1, y: 2.1)
        return c
    }

    private func layer(_ draw: @escaping (GraphicsContext) -> Void) -> some View {
        Canvas { ctx, size in draw(ctx.moved(Double(size.width) / 2, Double(size.height) / 2 + Self.drop)) }
            .frame(width: 320, height: Self.height)
    }
}
