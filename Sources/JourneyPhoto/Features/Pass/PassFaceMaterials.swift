import SwiftUI

// MARK: - 動かない地紋（一度だけ作って描く。光の位置では描き直さない）

/// 地紋の形（300×430 の座標）。**一度だけ作る**——傾きで 30 回/秒描き直しても、形は作り直さない
@MainActor
enum PassFaceTextures {

    /// 決まった並びの乱数（同じ券面はいつも同じ地紋）
    struct Seeded {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
    }

    /// 01 ヘアライン（モック: 90deg に 1px 明・1px 暗の縞）
    static let hairlineLight: Path = Path { p in
        for x in stride(from: 0, to: 300, by: 2) { p.addRect(CGRect(x: x, y: 0, width: 1, height: 430)) }
    }
    static let hairlineDark: Path = Path { p in
        for x in stride(from: 1, to: 300, by: 2) { p.addRect(CGRect(x: x, y: 0, width: 1, height: 430)) }
    }

    /// 10 綿紙の細かな粒（モック: 3px おきに 1px の明るい点）
    static let paperGrain: Path = Path { p in
        for x in stride(from: 1, to: 300, by: 3) {
            for y in stride(from: 1, to: 430, by: 3) { p.addRect(CGRect(x: x, y: y, width: 1, height: 1)) }
        }
    }

    /// 21 裾の金粉（モック: 霞は裾に溜まる。細かな粒）。明るい粒と淡い粒。
    /// 2026-10-17 の Mac の画面写真で、粒が多すぎて字の上まで散っていた（モックより濃い）。
    /// 名前の行（`dustTop` より上）には置かず、裾へ向けて増やす（2026-10-17 の読み直し: 名前にかかっていた）
    static let dustTop = 350.0
    static let goldDust: (bright: Path, faint: Path) = {
        var rng = Seeded(state: 21)
        var bright = Path(), faint = Path()
        var placed = 0
        while placed < 260 {
            let x = rng.next() * 300, y = rng.next() * 430
            let t = (y - dustTop) / (430 - dustTop)
            let haze = t < 0 ? 0 : 0.2 + t * 0.8
            guard rng.next() < haze else { continue }
            let r = 0.35 + rng.next() * 0.6
            let dot = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            if rng.next() < 0.25 { bright.addEllipse(in: dot) } else { faint.addEllipse(in: dot) }
            placed += 1
        }
        return (bright, faint)
    }()

    /// 21 の裏の平目地（金粉の散らし・2026-10-18 owner がすやり霞を外した）。`PassHirame` の 140×64 の中で、
    /// **右下の隅ほど濃く**撒く。明るい粒と淡い粒
    static let hirame: (bright: Path, faint: Path) = {
        var bright = Path(), faint = Path()
        for dot in hirameDots {
            let rect = CGRect(x: dot.x - dot.r, y: dot.y - dot.r, width: dot.r * 2, height: dot.r * 2)
            if dot.bright { bright.addEllipse(in: rect) } else { faint.addEllipse(in: rect) }
        }
        return (bright, faint)
    }()

    /// 平目地の粒（中心・半径・明るいか）。決まった並びの乱数で、隅に近いほど置く見込みが高い（近さの3乗）
    nonisolated static let hirameDots: [(x: Double, y: Double, r: Double, bright: Bool)] = {
        var rng = Seeded(state: 5)
        var dots: [(x: Double, y: Double, r: Double, bright: Bool)] = []
        var tries = 0
        let width = 140.0, height = 64.0
        while dots.count < hirameCount, tries < 4000 {
            tries += 1
            let x = rng.next() * width, y = rng.next() * height
            let near = x / width * 0.55 + y / height * 0.45
            guard rng.next() <= near * near * near else { continue }
            let r = 0.3 + rng.next() * 0.55
            dots.append((x, y, r, rng.next() < 0.3))
        }
        return dots
    }()

    /// 平目地の粒の数
    nonisolated static let hirameCount = 90
    /// 右下の4分の1（70〜140 × 32〜64）にある粒の数（隅に寄っているかを測る）
    nonisolated static var hirameCorner: Int { hirameDots.filter { $0.x >= 70 && $0.y >= 32 }.count }

    /// 26 革のしぼ（ずらした格子に小さな粒）。光の当たる側の明るい縁と、反対の陰。
    /// 左から当てた形と右から当てた形を作り、傾きで混ぜる（`PassFaceLight.leatherFromLeft`）
    struct Grain {
        let body: Path
        let bodyAlt: Path
        let lit: Path
        let shade: Path
    }

    static let leatherFromLeft: Grain = grain(fromLeft: true)
    static let leatherFromRight: Grain = grain(fromLeft: false)

    private static func grain(fromLeft: Bool) -> Grain {
        var rng = Seeded(state: 26)
        var body = Path(), alt = Path(), lit = Path(), shade = Path()
        let step = 6.0
        let dir = fromLeft ? -1.0 : 1.0
        var row = 0
        for yy in stride(from: 0.0, through: 432, by: step) {
            let shift = row % 2 == 0 ? 0 : step / 2
            for xx in stride(from: -step, through: 304, by: step) {
                let cx = xx + shift + (rng.next() - 0.5) * 2.4
                let cy = yy + (rng.next() - 0.5) * 2.4
                let rx = 2.0 + rng.next() * 1.4, ry = 1.7 + rng.next() * 1.2
                let rect = CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
                // 光の側に 0.7 ずらした明るい縁・反対に 0.9 ずらした陰（上からも少し当てる）
                lit.addEllipse(in: rect.offsetBy(dx: dir * 0.7, dy: -0.6))
                shade.addEllipse(in: rect.offsetBy(dx: -dir * 0.9, dy: 0.8))
                if rng.next() < 0.5 { body.addEllipse(in: rect) } else { alt.addEllipse(in: rect) }
            }
            row += 1
        }
        return Grain(body: body, bodyAlt: alt, lit: lit, shade: shade)
    }
}

/// 01 のヘアライン（動かない層）
struct PassBrassHairline: View {
    var body: some View {
        ZStack {
            PassFaceTextures.hairlineLight.fill(Color.white.opacity(0.035))
            PassFaceTextures.hairlineDark.fill(Color.black.opacity(0.035))
        }
        .frame(width: 300, height: 430)
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 10 綿紙の粒（動かない層）
struct PassPaperGrain: View {
    var body: some View {
        PassFaceTextures.paperGrain.fill(Color.white.opacity(0.035))
            .frame(width: 300, height: 430)
            .drawingGroup()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 21 裾の金粉（動かない層）
struct PassGoldDust: View {
    var body: some View {
        ZStack {
            PassFaceTextures.goldDust.faint.fill(PassFaceColor.of(PassFacePalette.goldDust, 0.35))
            PassFaceTextures.goldDust.bright.fill(PassFaceColor.of(PassFacePalette.goldDust, 0.8))
        }
        .frame(width: 300, height: 430)
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 26 革のしぼの1枚（動かない層・左から／右から）
struct PassLeatherGrain: View {
    let fromLeft: Bool

    var body: some View {
        let grain = fromLeft ? PassFaceTextures.leatherFromLeft : PassFaceTextures.leatherFromRight
        ZStack {
            PassFaceColor.of(PassFacePalette.leatherShade)
            grain.shade.fill(Color.black.opacity(0.35))
            grain.lit.fill(PassFaceColor.of(0xFFE6C8, 0.10))
            grain.body.fill(PassFaceColor.of(PassFacePalette.leather))
            grain.bodyAlt.fill(PassFaceColor.of(0x34261B))
        }
        .frame(width: 300, height: 430)
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - 地（素材）。選ぶ画面の見本もこれを使う

/// 01 真鍮の板（ヘアラインと、傾けると滑る光の帯）
struct PassBrassMaterial: View {
    let light: PassFaceLight.Point

    var body: some View {
        let ends = PassFaceLight.gradientPoints(cssDegrees: PassFaceLight.brassAngle(light))
        let sheen = PassFaceLight.bandPoints(center: light.x, half: 0.25, cssDegrees: 105)
        ZStack {
            LinearGradient(stops: [
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.brassEdge), location: 0),
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.brassMid), location: 0.28),
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.brassLight), location: PassFaceLight.brassHighlight(light)),
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.brassMid), location: 0.62),
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.brassEdge), location: 1),
            ], startPoint: UnitPoint(x: ends.start.x, y: ends.start.y), endPoint: UnitPoint(x: ends.end.x, y: ends.end.y))
            PassBrassHairline()
            // brassSheen: 金属を滑る光の帯（写真の窓より下の層）
            LinearGradient(colors: [Color.clear, PassFaceColor.of(0xFFF1CC, 0.28), Color.clear],
                           startPoint: UnitPoint(x: sheen.start.x, y: sheen.start.y),
                           endPoint: UnitPoint(x: sheen.end.x, y: sheen.end.y))
        }
        .frame(width: 300, height: 430)
        .accessibilityHidden(true)
    }
}

/// 06 大圏航路の地（墨の紙）
struct PassRouteMaterial: View {
    var body: some View {
        PassFaceColor.of(PassFacePalette.routeGround)
            .frame(width: 300, height: 430)
            .accessibilityHidden(true)
    }
}

/// 10 墨の綿紙
struct PassPaperMaterial: View {
    var body: some View {
        ZStack {
            PassFaceColor.of(PassFacePalette.paper)
            PassPaperGrain()
        }
        .frame(width: 300, height: 430)
        .accessibilityHidden(true)
    }
}

/// 21 黒漆（奥に朱の沈む艶・裾の金粉・傾けると走る鏡面の光）。裏（`PassUrushiBack`）は裾に一行の字があるので
/// 金粉を敷かない（`dust: false`・金粉が字に掛かると #999 の比が 4.5 を割る）
struct PassLacquerMaterial: View {
    let light: PassFaceLight.Point
    var dust: Bool = true

    var body: some View {
        let glint = PassFaceLight.lacquerCenter(light)
        ZStack {
            RadialGradient(stops: [
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.lacquerTop), location: 0),
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.lacquerMid), location: 0.45),
                Gradient.Stop(color: PassFaceColor.of(PassFacePalette.lacquerDeep), location: 1),
            ], center: UnitPoint(x: 0.3, y: 0.1), startRadius: 0, endRadius: 470)
            if dust { PassGoldDust() }
            // lacquerSheen: 鏡面に細く鋭く走る光（モック 34%×9% の楕円）と、広く淡い艶（70%×40%）
            Rectangle()
                .fill(RadialGradient(stops: [
                    Gradient.Stop(color: PassFaceColor.of(0xFFE6D2, 0.05), location: 0),
                    Gradient.Stop(color: Color.clear, location: 0.7),
                ], center: UnitPoint(x: glint.x, y: glint.y), startRadius: 0, endRadius: 210))
                .scaleEffect(x: 1, y: 120.0 / 210.0, anchor: UnitPoint(x: glint.x, y: glint.y))
            Rectangle()
                .fill(RadialGradient(stops: [
                    Gradient.Stop(color: PassFaceColor.of(PassFacePalette.lacquerGlint, PassFaceLight.lacquerPeak), location: 0),
                    Gradient.Stop(color: PassFaceColor.of(PassFacePalette.lacquerGlint, PassFaceLight.lacquerPeak * 0.2), location: 0.55),
                    Gradient.Stop(color: Color.clear, location: 0.75),
                ], center: UnitPoint(x: glint.x, y: glint.y), startRadius: 0, endRadius: 102))
                .scaleEffect(x: 1, y: 39.0 / 102.0, anchor: UnitPoint(x: glint.x, y: glint.y))
        }
        .frame(width: 300, height: 430)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 26 黒茶の革（光でしぼが立つ・裾の暗がり・真鍮の糸のステッチ）。**磨き込みすぎない**
/// （owner「やりすぎて本物っぽさが消えた」版がある。モックの今の版の控えめな艶に合わせる）
struct PassLeatherMaterial: View {
    let light: PassFaceLight.Point

    var body: some View {
        let fromLeft = PassFaceLight.leatherFromLeft(light)
        ZStack {
            PassLeatherGrain(fromLeft: false)
            // leatherSheen: 傾きで、左から当てたしぼを重ねる（混ぜるだけ・形は作り直さない）
            PassLeatherGrain(fromLeft: true)
                .opacity(fromLeft)
            RadialGradient(stops: [
                Gradient.Stop(color: Color.clear, location: 0.4),
                Gradient.Stop(color: Color.black.opacity(0.45), location: 1),
            ], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: 400)
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.black.opacity(0.5), lineWidth: 2)
                .frame(width: 284, height: 414)
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(WebTheme.accent.opacity(0.75), style: StrokeStyle(lineWidth: 1.2, dash: [5, 3.5]))
                .frame(width: 283.2, height: 413.2)
        }
        .frame(width: 300, height: 430)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
