import SwiftUI

/// カプセルの機械の絵。300×540 の箱に描き、光は左上の1つ。
/// 形は SVG の書き方の字（`SVGPath`）、色の段は「色 位置 濃さ」を並べた字で持つ
enum TrunkGachaArt {

    // MARK: 真鍮

    /// 横に寝かせた円柱（ろくろで挽いた金具）と、その上下の陰
    private static let turned = "54401F 0, 8F6D3A .07, C9A66B .18, F6E6BC .31, E6CB90 .4, C9A66B .55, 8F6D3A .8, 54401F .94, 7A5C30 .98, 54401F 1"
    private static let metal = "F6E6BC 0, C9A66B .5, 6E5630 1"

    /// 角ごとの丸み（左上、右上、右下、左下）
    private static func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ a: Double, _ b: Double? = nil) -> String {
        let r = min(a, h / 2), q = min(b ?? a, h / 2)
        return "M\(x + r) \(y)H\(x + w - r)A\(r) \(r) 0 0 1 \(x + w) \(y + r)V\(y + h - q)A\(q) \(q) 0 0 1 \(x + w - q) \(y + h)"
            + "H\(x + q)A\(q) \(q) 0 0 1 \(x) \(y + h - q)V\(y + r)A\(r) \(r) 0 0 1 \(x + r) \(y)Z"
    }

    private static func bead(_ c: GraphicsContext, _ x: Double, _ y: Double, _ w: Double, _ h: Double, r: Double? = nil) {
        let d = box(x, y, w, h, r ?? h / 2)
        c.fill(d, .lin(x, 0, x + w, 0, turned))
        c.fill(d, .lin(0, y, 0, y + h, "FFFFFF 0 .35, FFFFFF .22 0, 000000 .55 0, 000000 1 .45"))
    }

    private static func screw(_ c: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ turn: Double) {
        c.disc(x + 0.5, y + 0.9, r + 0.5, .hex(0, 0.5))
        c.disc(x, y, r, .lin(x - r, y - r, x + r, y + r, "F6E6BC 0, C9A66B .45, 6E5630 1"))
        c.moved(x, y, turn).line("M\(-r * 0.72) 0H\(r * 0.72)", .hex(0x2B1E0C, 0.8), r * 0.3)
    }

    // MARK: カプセル（色の半分だけが回り、照りと陰は回らない）

    /// 上の半分の形（継ぎ目は玉の丸みに沿った弧）
    static func seam(_ r: Double, tilt: Double) -> (top: Path, line: Path) {
        let arc = "A\(r) \(abs(tilt) * r) 0 0 \(tilt > 0 ? 1 : 0) \(-r) 0"
        return (TrunkPaint.path(SVGPath.parse("M\(-r) 0A\(r) \(r) 0 0 1 \(r) 0\(arc)Z")), TrunkPaint.path(SVGPath.parse("M\(r) 0\(arc)")))
    }

    /// 玉の色（中心が原点）
    static func colors(_ c: GraphicsContext, _ r: Double, _ seam: (top: Path, line: Path), top: Color, bottom: Color) {
        c.disc(0, 0, r, .color(bottom))
        c.fill(seam.top, with: .color(top))
        c.stroke(seam.line, with: .hex(0, 0.34), lineWidth: r * 0.075)
        c.moved(0, r * 0.075).stroke(seam.line, with: .hex(0xFFFFFF, 0.5), lineWidth: r * 0.05)
    }

    /// 玉の照りと陰
    static func light(_ c: GraphicsContext, _ r: Double) {
        c.disc(0, 0, r, .rad(-r * 0.36, -r * 0.42, r * 1.5, "FFFFFF 0 .34, FFFFFF .28 .05, 000000 .5 0, 000000 .76 .11, 000000 1 .4"))
        c.disc(0, 0, r, .rad(-r * 0.2, -r * 0.2, r * 1.2, "FFDFA6 .82 0, FFDFA6 1 .2"))
        c.ring(0, 0, r - 0.4, .hex(0, 0.28), 0.8)
        c.glow(-r * 0.36, -r * 0.5, r * 0.3, r * 0.17, "FFFFFF 0 .95, FFFFFF .45 .7, FFFFFF 1 0", turn: -36)
    }

    /// やわらかい影
    static func soft(_ c: GraphicsContext, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ a: Double) {
        c.glow(x, y, rx, ry, "000000 0 \(a), 000000 .55 \(a * 0.6), 000000 1 0")
    }

    // MARK: ガラスの球（260×260 の箱）

    static let globe = "M1 130A129 129 0 1 1 259 130A129 129 0 1 1 1 130Z"

    static func well(_ c: GraphicsContext) {
        c.disc(130, 130, 129, .rad(104, 92, 170, "2A2B2F 0, 1A1B1E .55, 0C0C0E 1"))
        c.clipped(globe)
            .glow(130, 252, 112, 30, "C9A66B 0 .3, C9A66B 1 0")
    }

    /// `floor` は底の暗さ（透きとおったカプセルを入れる「中身と確率」では薄くする）
    static func glass(_ outer: GraphicsContext, floor: Double = 0.5) {
        let c = outer.clipped(globe), all = box(0, 0, 260, 260, 0)
        c.fill(all, .lin(0, 150, 0, 250, "000000 0 0, 000000 1 \(floor)"))
        c.fill(all, .lin(0, 205, 0, 246, "C9A66B 0 0, C9A66B 1 .26"))
        c.fill(all, .rad(130, 130, 130, "000000 .78 0, 000000 .93 .42, 000000 .975 .2, FFFFFF .98 .1, FFFFFF 1 .16"))
        // 左上の窓の照りと、縁に沿った細い光、右下へ抜けた弱い光
        c.glow(79, 45, 45, 23, "FFFFFF 0 .36, FFFFFF 1 0", turn: -28)
        c.fill("M42 80Q56 40 108 22L122 34Q80 48 64 88Z", .lin(42, 22, 122, 88, "FFFFFF 0 .36, FFFFFF 1 0"))
        c.fill(pane(121, 118.5, 196, 262), .lin(20, 90, 130, 10, "FFFFFF 0 0, FFFFFF .45 .55, FFFFFF 1 0"))
        c.fill(pane(119, 113, 18, 58), .lin(240, 165, 190, 232, "FFE9C2 0 0, FFE9C2 .5 .3, FFE9C2 1 0"))
        c.glow(130, 13, 58, 13, "C9A66B 0 .4, C9A66B 1 0")
        outer.ring(130, 130, 129.2, .lin(30, 30, 230, 230, "FFFFFF 0 .66, FFFFFF .35 .26, FFFFFF .62 .2, FFE3B0 1 .42"), 1.5)
    }

    private static func pane(_ r1: Double, _ r2: Double, _ a: Double, _ b: Double) -> String {
        func p(_ r: Double, _ d: Double) -> String { "\(130 + r * cos(d * .pi / 180)) \(130 + r * sin(d * .pi / 180))" }
        return "M\(p(r1, a))A\(r1) \(r1) 0 0 1 \(p(r1, b))L\(p(r2, b))A\(r2) \(r2) 0 0 0 \(p(r2, a))Z"
    }

    // MARK: 蓋、首、胴、足

    static func floor(_ c: GraphicsContext) {
        c.glow(146, 535, 190, 13, "6B5638 0 .42, 6B5638 .5 .16, 6B5638 1 0")
        c.glow(156, 535, 136, 6, "000000 0 .95, 000000 .75 .7, 000000 1 0")
    }

    /// 球の手前にある、動かない物を全部
    static func front(_ c: GraphicsContext) {
        lid(c); cabinet(c); feet(c); collar(c); slot(c)
        seat(c.moved(crank.x, crank.y))
        mouthFrame(c.moved(mouth.x, mouth.y))
    }

    private static func lid(_ c: GraphicsContext) {
        c.glow(150, 29, 46, 6, "000000 0 .7, 000000 1 0")
        let dome = "M114 21C116 6 132 -1 150 -1S184 6 186 21Z"
        c.fill(dome, .lin(112, 0, 188, 0, turned))
        c.fill(dome, .lin(0, -1, 0, 21, "FFFFFF 0 .3, FFFFFF .35 0, 000000 .7 .05, 000000 1 .38"))
        c.line("M121 11Q150 7 179 11", .hex(0x2B1E0C, 0.5), 0.9)
        c.line("M121 12Q150 8 179 12", .hex(0xFFF2CF, 0.35), 0.7)
        bead(c, 109, 20.5, 82, 6.5, r: 3)
        c.fill("M145 2h10l1.5 -4h-13z", .lin(143, 0, 157, 0, turned))
        c.disc(150, -4.4, 6.4, .rad(147.6, -7.4, 10, "F6E6BC 0, E6CB90 .25, C9A66B .5, 8F6D3A .8, 54401F 1"))
        c.glow(147.7, -7.2, 2.2, 1.4, "FFFFFF 0 .75, FFFFFF 1 .75", turn: -34)
    }

    static func collar(_ c: GraphicsContext) {
        c.fill(box(50, 248, 200, 8, 0), .lin(0, 248, 0, 256, "000000 0 0, 000000 1 .6"))
        bead(c, 47, 252, 206, 7)
        c.fill(box(52, 258, 196, 9, 0), .lin(52, 0, 248, 0, turned))
        c.fill(box(52, 258, 196, 9, 0), .lin(0, 258, 0, 267, "000000 0 .5, 000000 .4 .12, 000000 1 .28"))
        bead(c, 42, 266, 216, 8)
    }

    /// 黒塗りの胴。窓の光がやわらかく1筋
    private static func cabinet(_ c: GraphicsContext) {
        let shape = box(30, 272, 240, 250, 10, 16), rim = box(38.5, 280.5, 223, 233, 8, 12)
        c.glow(156, 410, 152, 150, "000000 0 .5, 000000 1 0")
        c.fill(shape, .rad(84, 296, 250, "36363B 0, 1F1F23 .42, 0E0E10 1"))
        let inside = c.clipped(shape)
        inside.fill("M30 272H122L30 424Z", .lin(30, 272, 92, 334, "FFFFFF 0 .1, FFFFFF .8 .03, FFFFFF 1 .015"))
        inside.fill("M134 272H152L30 474V442Z", .hex(0xFFFFFF, 0.02))
        inside.fill(shape, .lin(30, 0, 270, 0, "FFFFFF 0 .2, FFFFFF .035 .05, FFFFFF .12 0, FFFFFF .86 0, FFFFFF .955 .07, 000000 .975 .1, 000000 1 .5"))
        inside.fill(shape, .lin(0, 272, 0, 522, "000000 0 .55, 000000 .05 0, 000000 .7 0, 000000 1 .4"))
        c.line(shape, .lin(30, 272, 270, 522, "FFFFFF 0 .34, FFFFFF .45 .1, FFE3B0 1 .12"), 1)
        c.moved(0.4, 0.9).line(rim, .hex(0, 0.7), 1.4)
        c.line(rim, .lin(38, 280, 262, 514, "E0C188 0 .8, A9844A .45 .8, 7E6236 1 .8"), 1.1)
        for x in [94.0, 206] {
            let star = c.moved(x, 299)
            star.fill("M0 -6.5L1.45 -1.45L0 0ZM6.5 0L1.45 1.45L0 0ZM0 6.5L-1.45 1.45L0 0ZM-6.5 0L-1.45 -1.45L0 0Z", .hex(0xE9CF97))
            star.fill("M0 -6.5L-1.45 -1.45L0 0ZM6.5 0L1.45 -1.45L0 0ZM0 6.5L1.45 1.45L0 0ZM-6.5 0L-1.45 1.45L0 0Z", .hex(0x94733E))
        }
        for (x, y, turn) in [(52.0, 294.0, 24.0), (248, 294, -38), (52, 501, 70), (248, 501, 8)] { screw(c, x, y, 2.8, turn) }
    }

    private static func feet(_ c: GraphicsContext) {
        for x in [42.0, 228] {
            c.glow(x + 17, 534, 24, 4, "000000 0 1, 000000 .6 .7, 000000 1 0")
            let foot = "M\(x + 3) 522H\(x + 27)Q\(x + 33) 528 \(x + 26) 534H\(x + 4)Q\(x - 3) 528 \(x + 3) 522Z"
            c.fill(foot, .lin(x - 1, 0, x + 31, 0, turned))
            c.fill(foot, .lin(0, 522, 0, 534, "000000 0 .55, 000000 .35 0, 000000 1 .5"))
        }
        let base = box(24, 513, 252, 10, 3)
        c.fill(base, .lin(24, 0, 276, 0, "D9BC82 0, EBD39D .22, C09B5E .55, 7D6034 1"))
        c.fill(base, .lin(0, 513, 0, 523, "FFFFFF 0 .5, FFFFFF .16 .1, 000000 .4 0, 000000 1 .5"))
        c.line("M25 516.5H275", .hex(0x2B1E0C, 0.35), 0.7)
    }

    // MARK: 入れ口

    private static func slot(_ outer: GraphicsContext) {
        let c = outer.moved(60, 324), plate = box(0, 0, 64, 84, 8)
        c.fill(box(1.5, 3, 64, 85, 8), .hex(0, 0.45))
        c.fill(box(-0.6, -0.6, 65.2, 85.6, 8.5), .hex(0, 0.6))
        c.fill(plate, .lin(0, 0, 51.2, 84, sheet))
        c.clipped(plate).fill("M0 30L42 0H58L0 46Z", .hex(0xFFFFFF, 0.1))
        c.line(box(0.7, 0.7, 62.6, 82.6, 7.4), .lin(0, 0, 64, 84, bevel), 1.4)
        c.line(box(4.5, 4.5, 55, 75, 4.5), .hex(0x2B1E0C, 0.38), 0.7)
        c.line(box(5, 5.2, 55, 75, 4.5), .hex(0xFFF2CF, 0.32), 0.6)
        // 一段盛り上がった縁と、奥の闇
        c.fill(box(23, 14, 20, 45, 10), .hex(0, 0.22))
        c.fill(box(22, 12, 20, 45, 10), .lin(22, 12, 42, 57, "F6E6BC 0, C9A66B .5, 86663A 1"))
        c.line(box(22, 12, 20, 45, 10), .hex(0x2B1E0C, 0.45), 0.6)
        c.fill(box(27.2, 16.4, 9.6, 36.2, 4.8), .lin(27, 16, 37, 53, "6E5630 0, FFF2CF 1"))
        c.fill(box(28, 17.2, 8, 34.6, 4), .lin(28, 0, 36, 0, "050301 0, 171008 .8, 3A2A12 1"))
        for (x, y, turn) in [(9.5, 9.5, 30.0), (54.5, 9.5, -20), (9.5, 74.5, 80), (54.5, 74.5, 12)] { screw(c, x, y, 2.1, turn) }
    }

    /// 真鍮の板（入れ口、名札）と、その縁の光
    static let sheet = "E3C78D 0, D2B078 .3, BE9A5E .65, 9A7842 1"
    static let bevel = "FFF2CF 0 .95, FFF2CF .3 .35, 3A290F .62 .35, 3A290F 1 .8"

    /// 口の中を落ちる、横を向いた硬貨（口の形で切る）
    static func sinkingCoin(_ outer: GraphicsContext, depth: Double) {
        let c = outer.clipped(box(88, 341.2, 8, 34.6, 4)).moved(89, 344.2 + depth)
        c.fill(box(0.5, 0.5, 5, 26, 2.4), .lin(0, 0, 6, 0, "F2DFAE 0, C9A66B .4, 6E5630 1"))
        for i in 0..<12 { c.line("M1 \(2.5 + Double(i) * 2)H5", .hex(0x4A3517, 0.5), 0.7) }
    }

    // MARK: ハンドル（中心が原点。台と円盤は動かず、腕と握りだけ回る）

    static let crank = CGPoint(x: 189, y: 364)

    private static func ticks(_ c: GraphicsContext, _ paint: GraphicsContext.Shading, _ width: Double, lit: (Int) -> Bool) {
        for i in 0..<12 where lit(i) {
            c.moved(0, 0, Double(i) * 30).stroke(TrunkPaint.path(SVGPath.parse("M0 -42V-45.6")), with: paint,
                                                 style: StrokeStyle(lineWidth: i == 0 ? width * 1.5 : width, lineCap: .round))
        }
    }

    private static func seat(_ c: GraphicsContext) {
        c.glow(3, 6, 58, 57, "000000 .8 .6, 000000 1 0")
        c.disc(0, 0, 51.6, .hex(0, 0.7))
        c.disc(0, 0, 51, .lin(-40, -40, 40, 40, "F6E6BC 0, C9A66B .35, 8F6D3A .7, 54401F 1"))
        c.disc(0, 0, 48.6, .lin(-40, -40, 40, 40, "54401F 0, 8F6D3A .5, E6CB90 1"))
        c.disc(0, 0, 47.6, .rad(-14, -18, 64, "1D1D20 0, 060607 1"))
        ticks(c, .hex(0xC9A66B, 0.5), 1.6) { _ in true }
        c.disc(1.5, 3, 41, .hex(0, 0.6))
        c.disc(0, 0, 38.6, .conicGradient(.trunk("D3B076 0, A98549 .133, 977440 .222, C9A568 .311, DDBD84 .375, C09A5C .444, 97743F .556, "
                                                 + "A37F46 .653, E0C188 .792, F7E8C0 .883, E8CD94 .944, D3B076 1"),
                                          center: .zero, angle: .degrees(-90)))
        c.ring(0, 0, 38, .lin(-38, -38, 38, 38, bevel), 1.3)
        for i in 0..<11 { c.ring(0, 0, 13 + Double(i) * 2.2, .hex(i % 2 == 0 ? 0xFFF2CF : 0x3A290F, 0.09), 0.6) }
        // 回す向きの矢印（彫り）
        func p(_ r: Double, _ d: Double) -> String { "\(r * cos(d * .pi / 180)) \(r * sin(d * .pi / 180))" }
        let arrow = "M\(p(32.5, -54))A32.5 32.5 0 0 1 \(p(32.5, -8))M\(p(28.8, -14.5))L\(p(32.5, -7))L\(p(36.2, -14.5))"
        c.moved(0.5, 0.8).line(arrow, .hex(0xFFF2CF, 0.6), 1.5, round: true)
        c.line(arrow, .hex(0x3A2810, 0.9), 1.5, round: true)
    }

    /// 点いた目盛り（北は1周したときに点く）
    static func litTicks(_ c: GraphicsContext, _ count: Int) {
        ticks(c, .hex(0xFFE9B8), 1.8) { count >= 12 || ($0 > 0 && $0 <= count) }
    }

    private static let arm = "M-5 -27L-8.4 1A8.6 8.6 0 1 0 8.4 1L5 -27A5 5 0 0 0 -5 -27Z"

    /// 腕、軸、握り。影はいつも右下へ落ち、照りは左上のまま
    static func lever(_ c: GraphicsContext, _ turn: Double) {
        let t = turn * .pi / 180, grip = c.moved(27 * sin(t), -27 * cos(t))
        c.moved(2.6, 4.2, turn).fill(arm, .hex(0, 0.2))
        c.moved(1.4, 2.2, turn).fill(arm, .hex(0, 0.34))
        soft(grip, 4.5, 8, 16.5, 16.5, 0.8)
        c.moved(0, 0, turn).clipped(arm).moved(0, 0, -turn).disc(0, 0, 42, .lin(-26, -32, 26, 32, "F6E6BC 0, DDBD82 .4, B8935A .62, 7E6236 1"))
        for side in [-1.0, 1] {
            // 腕の左右の面が、光へ向く度合いで明るくも暗くもなる
            let v = min(1, max(-1, side * (-0.62 * cos(t) - 0.78 * sin(t))))
            c.moved(0, 0, turn).line("M\(5.2 * side) -27L\(7.4 * side) 2", .hex(v > 0 ? 0xFFF4D6 : 0x2B1E0C, abs(v) * 0.9), 1.4)
        }
        c.moved(0, 0, turn).line(arm, .hex(0x2B1E0C, 0.5), 0.6)
        c.disc(1, 1.8, 8.4, .hex(0, 0.35))
        c.disc(0, 0, 7.6, .lin(-6, -6, 6, 6, metal))
        c.disc(0, 0, 4.6, .lin(-4, -4, 4, 4, "8F6D3A 0, E6CB90 1"))
        c.moved(0, 0, turn + 28).line("M-3.2 0H3.2", .hex(0x2B1E0C, 0.8), 1.3)
        grip.disc(0, 0, 12.4, .lin(-9, -9, 9, 9, "F6E6BC 0, 8F6D3A .6, 54401F 1"))
        grip.disc(0, 0, 11, .rad(-3.8, -4.6, 17, "5E5E65 0, 2C2C31 .35, 111113 .75, 060607 1"))
        grip.glow(-3.9, -4.9, 3.7, 2.1, "FFFFFF 0 .95, FFFFFF .45 .6, FFFFFF 1 0", turn: -36)
    }

    // MARK: 取り出し口（100×66。左上が原点）

    static let mouth = CGPoint(x: 100, y: 430)
    /// 止まったカプセル（直径 40）の中心
    static let capsuleRest = CGPoint(x: 50, y: 42.6)
    private static let opening = box(0, 0, 100, 66, 10, 30)

    private static func mouthFrame(_ c: GraphicsContext) {
        c.line(opening, .hex(0, 0.6), 12)
        c.moved(1.5, 3).line(opening, .hex(0, 0.5), 10)
        c.line(opening, .lin(-5, -5, 90, 76, "F6E6BC 0, D6B57C .28, B08B51 .6, 77592E 1"), 8.6)
        c.line(opening, .hex(0x2B1E0C), 3.4)
        let inside = c.clipped(opening)
        inside.fill(opening, .lin(0, 0, 0, 66, "020202 0, 0C0B0B .6, 141211 1"))
        inside.fill("M0 48Q50 40 100 48V66H0Z", .lin(0, 43, 0, 66, "1D1916 0, 352A1E 1"))
        inside.line("M0 48Q50 40 100 48", .hex(0, 0.6), 1.5)
        inside.glow(34, 58, 40, 9, "FFE0B0 0 .16, FFE0B0 1 0")
        inside.fill(box(0, 0, 100, 20, 0), .lin(0, 0, 0, 20, "000000 0 .95, 000000 1 0"))
    }

    /// 出てきたカプセル（`at` は止まる所からのずれと向き）、煙ガラスのふた、蝶番
    static func mouthInside(_ c: GraphicsContext, top: Color?, at pose: (x: Double, y: Double, turn: Double), flap: Double) {
        let inside = c.clipped(opening)
        if let top {
            var shadow = inside
            shadow.opacity = min(1, max(0, 1 + pose.y / 30))
            shadow.glow(50 + pose.x, 61, 26, 4.5, "000000 0 .9, 000000 1 0")
            let ball = inside.moved(capsuleRest.x + pose.x, capsuleRest.y + pose.y)
            colors(ball.moved(0, 0, pose.turn), 20, seam(20, tilt: 0.34), top: top, bottom: bottomColor)
            light(ball, 20)
        }
        inside.fill(box(0, 0, 100, 12, 0), .lin(0, 0, 0, 12, "000000 0 .8, 000000 1 0"))
        var lid = inside.moved(0, 3)
        lid.scaleBy(x: 1, y: flap)
        lid = lid.moved(0, -3)
        lid.fill(box(0, 3, 100, 61, 2, 29), .lin(0, 0, 100, 66, "FFFFFF 0 .17, FFFFFF .32 .07, FFFFFF .6 .03, FFFFFF 1 .07"))
        lid.fill("M14 4L40 4L20 63L4 45Z", .hex(0xFFFFFF, 0.07))
        lid.fill("M47 4L53 4L33 65L27 65Z", .hex(0xFFFFFF, 0.05))
        lid.line("M4 44A29 29 0 0 0 29 63.4H71A29 29 0 0 0 96 44", .lin(0, 40, 100, 66, "FFF1C4 0 .75, C9A66B 1 .4"), 1.6)
        bead(c, 3, 1, 94, 4)
        bead(c, 14, 0, 14, 6, r: 2)
        bead(c, 72, 0, 14, 6, r: 2)
        c.line(opening, .lin(0, 0, 100, 66, "5A4322 0, 5A4322 .35, F3DDA8 1"), 1.1)
    }

    // MARK: 開けた画面（舞台 390×360 の座標。閉じたカプセルは直径 120）

    /// 閉じたカプセル（中心が原点）。継ぎ目だけが傾き、照りは左上のまま
    static func shut(_ c: GraphicsContext, top: Color, turn: Double, tilt: Double) {
        colors(c.moved(0, 0, turn), 60, seam(60, tilt: tilt), top: top, bottom: bottomColor)
        light(c, 60)
    }

    static let bottomColor = Color(trunk: TrunkRGBA(0xF4F1EA))
    private static let half = "M-60 0A60 60 0 0 1 60 0Z"
    private static let bowl = "M-60 0A60 60 0 0 0 60 0A60 11 0 0 1 -60 0Z"

    private static func placed(_ c: GraphicsContext, _ at: (x: Double, y: Double, turn: Double), _ pose: TrunkMotion.OpenPose) -> GraphicsContext {
        var c = c.moved(at.x, at.y, at.turn)
        c.scaleBy(x: pose.halfScale * (1 + pose.squash), y: pose.halfScale * (1 - pose.squash))
        return c
    }

    /// 部品の後ろ: 淡い光、床、床に着いた影、下の半分の内側
    static func openBehind(_ c: GraphicsContext, _ pose: TrunkMotion.OpenPose, glow: Double) {
        func under(_ opacity: Double, _ draw: (GraphicsContext) -> Void) {
            var layer = c
            layer.opacity = opacity
            draw(layer)
        }
        under(glow * pose.glow) { $0.glow(195, 165, 150, 140, "F3DCA6 0 .26, C9A66B .45 .09, C9A66B 1 0") }
        under(pose.glow) { $0.glow(195, 298, 190, 26, "C9A66B 0 .3, C9A66B .55 .12, C9A66B 1 0") }
        under(0.85 * pose.shade) {
            $0.glow(92, 290, 52, 7, "000000 0 1, 000000 .6 .8, 000000 1 0")
            $0.glow(302, 301, 42, 7, "000000 0 1, 000000 .6 .8, 000000 1 0")
        }
        under(0.75 * pose.glow) { $0.glow(195, 285, 74, 8, "000000 0 .95, 000000 1 0") }
        guard pose.isSplit else { return }
        let lip = placed(c, pose.bottom, pose)
        lip.fill("M-59.4 0A59.4 11 0 1 1 59.4 0A59.4 11 0 1 1 -59.4 0Z", .lin(-56, -10, 56, 8, "6F6A5E 0, A39D8F .5, D8D2C3 1"))
        lip.line("M-59 0A59.4 11 0 0 1 59 0", .hex(0xFFF8E6, 0.8), 1.4)
    }

    /// 部品の手前: 下の半分、継ぎ目の光、上の半分
    static func openFront(_ c: GraphicsContext, _ pose: TrunkMotion.OpenPose, top: Color) {
        guard pose.isSplit else { return }
        let bottom = placed(c, pose.bottom, pose), inBowl = bottom.clipped(bowl)
        inBowl.disc(0, 0, 76, .color(bottomColor))
        light(inBowl, 60)
        bottom.line("M-59.4 0A59.4 11 0 0 0 59.4 0", .hex(0xFFF8E6, 0.85), 1.4)
        var gleam = c
        gleam.opacity = pose.seam
        gleam.glow(195, 160, 68, 9, "FFF1C4 0 .95, F3DCA6 .5 .5, F3DCA6 1 0")
        let lid = placed(c, pose.top, pose)
        var inside = lid
        inside.opacity = min(1, pose.open * 4)
        inside.fill("M-59.6 0A59.6 9 0 1 1 59.6 0A59.6 9 0 1 1 -59.6 0Z", .lin(0, -9, 0, 9, "2A2010 0, 5A4522 1"))
        let dome = lid.clipped(half)
        dome.disc(0, 0, 61, .color(top))
        light(dome, 60)
        dome.fill("M-60 -2H60V0H-60Z", .hex(0x3A270C, 0.4))
    }
}

// MARK: - 描く道具

extension Gradient {
    /// 「C9A66B .45 .5, …」（色、位置、濃さ。濃さは省くと 1）
    static func trunk(_ s: String) -> Gradient {
        Gradient(stops: s.split(separator: ",").map { item in
            let v = item.split(separator: " ").map(String.init)
            let color = TrunkRGBA(css: v[0]) ?? TrunkRGBA(0)
            return Gradient.Stop(color: Color(trunk: color.alpha(v.count > 2 ? Double(v[2]) ?? 1 : 1)), location: Double(v[1]) ?? 0)
        })
    }
}

extension GraphicsContext.Shading {
    static func hex(_ c: UInt32, _ a: Double = 1) -> Self { .color(Color(trunk: TrunkRGBA(c, alpha: a))) }
    static func lin(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ s: String) -> Self {
        .linearGradient(.trunk(s), startPoint: CGPoint(x: x1, y: y1), endPoint: CGPoint(x: x2, y: y2))
    }
    static func rad(_ x: Double, _ y: Double, _ r: Double, _ s: String) -> Self {
        .radialGradient(.trunk(s), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r)
    }
}

extension GraphicsContext {
    func fill(_ d: String, _ paint: Shading) { fill(TrunkPaint.path(SVGPath.parse(d)), with: paint) }
    func line(_ d: String, _ paint: Shading, _ width: Double, round: Bool = false) {
        stroke(TrunkPaint.path(SVGPath.parse(d)), with: paint,
               style: round ? StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) : StrokeStyle(lineWidth: width))
    }
    private func circle(_ x: Double, _ y: Double, _ r: Double) -> Path { Path { $0.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) } }
    func disc(_ x: Double, _ y: Double, _ r: Double, _ paint: Shading) { fill(circle(x, y, r), with: paint) }
    func ring(_ x: Double, _ y: Double, _ r: Double, _ paint: Shading, _ width: Double) { stroke(circle(x, y, r), with: paint, lineWidth: width) }
    /// 中心から外へ変わる楕円
    func glow(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ s: String, turn: Double = 0) {
        var c = moved(x, y, turn)
        c.scaleBy(x: rx, y: ry)
        c.disc(0, 0, 1, .rad(0, 0, 1, s))
    }
    func moved(_ x: Double, _ y: Double, _ turn: Double = 0) -> GraphicsContext {
        var c = self
        c.translateBy(x: x, y: y)
        if turn != 0 { c.rotate(by: .degrees(turn)) }
        return c
    }
    func clipped(_ d: String) -> GraphicsContext {
        var c = self
        c.clip(to: TrunkPaint.path(SVGPath.parse(d)))
        return c
    }
}

extension View {
    /// 止まった姿を1枚の絵にする
    @MainActor
    func picture() -> Image? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

// MARK: - 置く部品（どれも機械の左上に重ねる。300×540 の座標）

/// 動かない絵。1度描いたら1枚の絵のまま重ねる
struct TrunkGachaLayer: View {
    enum Kind { case floor, well, glass, front }
    let kind: Kind

    private var box: CGRect {
        switch kind {
        case .floor: return CGRect(x: -46, y: 520, width: 384, height: 30)
        case .well, .glass: return CGRect(x: 20, y: 12, width: 260, height: 260)
        case .front: return CGRect(x: 0, y: -12, width: 310, height: 574)
        }
    }

    var body: some View {
        Canvas { ctx, _ in
            let c = ctx.moved(-box.minX, -box.minY)
            switch kind {
            case .floor: TrunkGachaArt.floor(c)
            case .well: TrunkGachaArt.well(ctx)
            case .glass: TrunkGachaArt.glass(ctx)
            case .front: TrunkGachaArt.front(c)
            }
        }
        .overlay { if kind == .front { engraving } }
        .frame(width: box.width, height: box.height)
        .drawingGroup()
        .offset(x: box.minX, y: box.minY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 銘と COIN の刻印（金属に刷った字。Dynamic Type で伸ばさない）
    private var engraving: some View {
        ZStack {
            nameplate.foregroundStyle(Color.white.opacity(0.18)).position(x: 153, y: 298.8)
            nameplate.foregroundStyle(Color.black).position(x: 152.1, y: 297.1)
            nameplate.foregroundStyle(LinearGradient(colors: [Color(trunk: TrunkRGBA(0xB08B4E)), Color(trunk: TrunkRGBA(0xE3C68E))],
                                                       startPoint: UnitPoint(x: 0.5, y: 0.2), endPoint: UnitPoint(x: 0.5, y: 0.9)))
                .position(x: 152.6, y: 297.9)
            coin.foregroundStyle(Color(trunk: TrunkRGBA(0xFFF2CF, alpha: 0.65))).position(x: 93.4, y: 392.4)
            coin.foregroundStyle(Color(trunk: TrunkRGBA(0x3A2810))).position(x: 92.9, y: 391.7)
        }
        .offset(x: -box.minX, y: -box.minY)
    }
    private var nameplate: Text {
        // 英語は両脇の星の間（幅 98）に収まる大きさで
        let english = Locale.preferredAppLanguage == "en"
        return Text(L("旅の部品", "TRAVEL PARTS"))
            .font(.custom(JPFont.displayName, fixedSize: english ? 10 : 14))
            .tracking(english ? 0.6 : 5.2)
    }
    private var coin: Text {
        Text(verbatim: "COIN").font(.system(size: 7, weight: .bold)).tracking(1.8)
    }
}

/// 中のカプセルの山を持ち、動いている間だけ時計を進める
@MainActor
final class TrunkPileModel: ObservableObject {
    @Published private(set) var pile = TrunkCapsulePile()
    private var last: Date?

    func change(_ body: (inout TrunkCapsulePile) -> Void) {
        if !pile.moving { last = nil }
        body(&pile)
    }

    func advance(to now: Date) {
        if let last { pile.advance(now.timeIntervalSince(last)) }
        last = now
    }
}

/// 中のカプセルの山
struct TrunkGachaPileView: View {
    @ObservedObject var model: TrunkPileModel

    private static let radius = 23.0
    private static let seams = TrunkCapsulePile.tilts.map { TrunkGachaArt.seam(radius - 0.2, tilt: $0) }
    private static let colors = TrunkCapsulePile.colors.map { (top: Color(trunk: TrunkRGBA($0.top)), bottom: Color(trunk: TrunkRGBA($0.bottom))) }
    /// 影と照りは1度だけ絵にして、全部の玉で使い回す（できるまでは、同じ物をその場で描く）
    private static var made: (shadow: Image, light: Image, backLight: Image)?
    @State private var pictures = Self.made

    private static func shadow(_ c: GraphicsContext) { TrunkGachaArt.soft(c, 2.5, 5, 29, 29, 0.62) }
    private static func light(_ c: GraphicsContext, back: Bool) {
        TrunkGachaArt.light(c, radius)
        if back { c.disc(0, 0, radius, .hex(0x0E0B0A, 0.36)) }
    }

    private static func picture(_ draw: @escaping (GraphicsContext) -> Void) -> Image? {
        Canvas { ctx, _ in draw(ctx.moved(35, 35)) }.frame(width: 70, height: 70).picture()
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !model.pile.moving)) { time in
            pile(model.pile.balls)
                .onChange(of: time.date) { _, now in model.advance(to: now) }
        }
        .frame(width: 260, height: 260)
        .clipShape(Circle())
        .offset(x: 20, y: 12)
        .accessibilityHidden(true)
        // 絵にするのは画面が出てから（描いている最中に別の絵を作らない）
        .onAppear {
            if Self.made == nil, let shadow = Self.picture({ Self.shadow($0) }), let light = Self.picture({ Self.light($0, back: false) }),
               let backLight = Self.picture({ Self.light($0, back: true) }) {
                Self.made = (shadow, light, backLight)
            }
            pictures = Self.made
        }
    }

    private func pile(_ balls: [TrunkCapsulePile.Ball]) -> some View {
        let seams = Self.seams, colors = Self.colors, pictures = pictures, square = CGRect(x: -35, y: -35, width: 70, height: 70)
        return Canvas { ctx, _ in
            for (i, ball) in balls.enumerated() {
                let c = ctx.moved(ball.x, ball.y), color = colors[ball.color]
                if let pictures { c.draw(pictures.shadow, in: square) } else { Self.shadow(c) }
                TrunkGachaArt.colors(c.moved(0, 0, ball.turn), Self.radius - 0.2, seams[i % seams.count], top: color.top, bottom: color.bottom)
                if let pictures { c.draw(ball.back ? pictures.backLight : pictures.light, in: square) } else { Self.light(c, back: ball.back) }
            }
        }
    }
}

/// ハンドルの回る所と、点いた目盛り。角度を途中の値ごとに描き直す（照りと影の向きを保つため、絵ごとは回さない）
struct TrunkGachaLever: View, Animatable {
    var angle: Double
    let lit: Int

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        Canvas { ctx, _ in
            let c = ctx.moved(54, 54)
            TrunkGachaArt.litTicks(c, lit)
            TrunkGachaArt.lever(c, angle)
        }
        .frame(width: 108, height: 108)
    }
}

/// 口の中へ落ちる硬貨
struct TrunkGachaSinkingCoin: View {
    let start: Date

    var body: some View {
        TimelineView(.animation) { time in
            Canvas { ctx, _ in
                if let depth = TrunkMotion.coinSink(elapsed: time.date.timeIntervalSince(start)) {
                    TrunkGachaArt.sinkingCoin(ctx.moved(-88, -341), depth: depth)
                }
            }
        }
        .frame(width: 8, height: 35)
        .offset(x: 88, y: 341)
        .accessibilityHidden(true)
    }
}

/// 取り出し口の中（出てきたカプセル、煙ガラスのふた）。落ちて止まるまでだけ時計を回す
struct TrunkGachaMouth: View, Animatable {
    /// カプセルの上の半分の色（まだ出ていない、もう手に取ったなら nil）
    let top: Color?
    let dropAt: Date?
    /// 手に取るときに開くふたの角度
    var lift: Double

    nonisolated var animatableData: Double {
        get { lift }
        set { lift = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: dropAt == nil)) { time in
            let t = dropAt.map { time.date.timeIntervalSince($0) } ?? TrunkMotion.dropSeconds
            Canvas { ctx, _ in
                TrunkGachaArt.mouthInside(ctx.moved(2, 2), top: top, at: TrunkMotion.drop(elapsed: t), flap: TrunkMotion.flapScale(
                    degrees: lift + (dropAt == nil ? 0 : TrunkMotion.flap(sinceLanding: t - TrunkMotion.landsAt))))
            }
        }
        .frame(width: 104, height: 70)
        .offset(x: TrunkGachaArt.mouth.x - 2, y: TrunkGachaArt.mouth.y - 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
