import SwiftUI

/// 旅のトランクの最初の画面のカードの絵（真鍮の線画・44 の升目で描いて、置く大きさに合わせる）。
///
/// 2026-12-12 判断（案1「集める棚と飾る棚」・デザインの板の頁19 の模型どおり）: 前の SF Symbols の印は、
/// どのカードも同じ太さの記号で見分けにくかった。カードごとに中身が分かる絵にする（カプセルの機械・部品箱・手荷物タグ・
/// 2枚のラベル・開いたトランク・鞄）。線は真鍮、塗りは真鍮の薄い色だけ（黒い地の上だけで使う）
struct TrunkShelfIcon: View {
    let tile: TrunkHomeTile
    var size: CGFloat = 40

    var body: some View {
        Canvas { context, canvas in
            let k = canvas.width / 44
            context.scaleBy(x: k, y: k)
            let line = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            let brass = GraphicsContext.Shading.color(WebTheme.accent)
            for part in Self.parts(tile) {
                // 傾けるラベルは、その中心で描く先を回す（絵の層を増やさない）
                var c = context
                if let turn = part.turn {
                    c.translateBy(x: turn.center.x, y: turn.center.y)
                    c.rotate(by: .degrees(turn.degrees))
                    c.translateBy(x: -turn.center.x, y: -turn.center.y)
                }
                if let fill = part.fill { c.fill(part.path, with: .color(WebTheme.accent.opacity(fill))) }
                var style = line
                if part.dashed { style.dash = [2.2, 1.6] }
                c.stroke(part.path, with: brass, style: style)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// 絵の1つの線（塗りの濃さ・点線・中心で傾ける角度）
    struct Part {
        let path: Path
        var fill: Double?
        var dashed = false
        var turn: (degrees: Double, center: CGPoint)?
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    static func parts(_ tile: TrunkHomeTile) -> [Part] {
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
            var p = Path()
            p.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            return p
        }
        func line(_ points: [CGPoint]) -> Path {
            var p = Path()
            guard let first = points.first else { return p }
            p.move(to: first)
            for point in points.dropFirst() { p.addLine(to: point) }
            return p
        }
        /// 下の角だけ丸い箱（上の辺は蓋と重なる）
        func box(_ rect: CGRect, radius r: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
            p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
            return p
        }
        func rounded(_ rect: CGRect, _ r: CGFloat) -> Path {
            var p = Path()
            p.addRoundedRect(in: rect, cornerSize: CGSize(width: r, height: r))
            return p
        }

        switch tile {
        case .gacha:
            // カプセルの機械: 丸い窓に3つの玉、下に台と硬貨の口
            return [Part(path: circle(22, 15, 10)),
                    Part(path: circle(18, 14, 2.6), fill: 0.35),
                    Part(path: circle(25, 17, 2.6), fill: 0.35),
                    Part(path: circle(22, 10.5, 2.4), fill: 0.35),
                    Part(path: rounded(CGRect(x: 12, y: 25, width: 20, height: 14), 2.5)),
                    Part(path: circle(22, 32, 3.2)),
                    Part(path: line([CGPoint(x: 22, y: 30.2), CGPoint(x: 22, y: 33.8)]))]
        case .parts:
            // 部品箱: 箱・蓋の縁・取っ手・札
            var handle = Path()
            handle.move(to: CGPoint(x: 17, y: 12))
            handle.addCurve(to: CGPoint(x: 27, y: 12), control1: CGPoint(x: 17, y: 7), control2: CGPoint(x: 27, y: 7))
            return [Part(path: box(CGRect(x: 8, y: 19, width: 28, height: 19), radius: 2)),
                    Part(path: line([CGPoint(x: 8, y: 19), CGPoint(x: 12, y: 12), CGPoint(x: 32, y: 12), CGPoint(x: 36, y: 19)])),
                    Part(path: handle),
                    Part(path: line([CGPoint(x: 18, y: 26), CGPoint(x: 26, y: 26)]))]
        case .tags:
            // 手荷物タグ: 尖った札・穴・紐・2本の字の線
            var tag = Path()
            tag.move(to: CGPoint(x: 15, y: 13))
            tag.addLine(to: CGPoint(x: 22, y: 6))
            tag.addLine(to: CGPoint(x: 29, y: 13))
            tag.addLine(to: CGPoint(x: 29, y: 36))
            tag.addQuadCurve(to: CGPoint(x: 27, y: 38), control: CGPoint(x: 29, y: 38))
            tag.addLine(to: CGPoint(x: 17, y: 38))
            tag.addQuadCurve(to: CGPoint(x: 15, y: 36), control: CGPoint(x: 15, y: 38))
            tag.closeSubpath()
            var string = Path()
            string.move(to: CGPoint(x: 22, y: 11))
            string.addCurve(to: CGPoint(x: 34, y: 6), control1: CGPoint(x: 22, y: 6), control2: CGPoint(x: 30, y: 3))
            return [Part(path: tag),
                    Part(path: circle(22, 13, 2)),
                    Part(path: string),
                    Part(path: line([CGPoint(x: 19, y: 22), CGPoint(x: 25, y: 22)])),
                    Part(path: line([CGPoint(x: 19, y: 27), CGPoint(x: 25, y: 27)]))]
        case .stick:
            // ラベルを貼る: 点線の置き場に、少し傾いたラベルを重ねる
            return [Part(path: rounded(CGRect(x: 7, y: 14, width: 20, height: 15), 2), dashed: true,
                         turn: (-8, CGPoint(x: 17, y: 21))),
                    Part(path: rounded(CGRect(x: 17, y: 17, width: 20, height: 15), 2), fill: 0.18,
                         turn: (6, CGPoint(x: 27, y: 24))),
                    Part(path: line([CGPoint(x: 23, y: 24.5), CGPoint(x: 31, y: 24.5)]))]
        case .open:
            // ふたを開ける: 開いた蓋と、中のメダル
            return [Part(path: box(CGRect(x: 8, y: 24, width: 28, height: 13), radius: 2)),
                    Part(path: line([CGPoint(x: 8, y: 24), CGPoint(x: 13, y: 9), CGPoint(x: 39, y: 9), CGPoint(x: 36, y: 24)])),
                    Part(path: circle(22, 30.5, 3.4), fill: 0.3),
                    Part(path: line([CGPoint(x: 20, y: 27), CGPoint(x: 19, y: 24)])),
                    Part(path: line([CGPoint(x: 24, y: 27), CGPoint(x: 25, y: 24)]))]
        case .models:
            // トランクの型: 取っ手のある鞄と2本の帯
            var handle = Path()
            handle.move(to: CGPoint(x: 17, y: 15))
            handle.addLine(to: CGPoint(x: 17, y: 12))
            handle.addQuadCurve(to: CGPoint(x: 19, y: 10), control: CGPoint(x: 17, y: 10))
            handle.addLine(to: CGPoint(x: 25, y: 10))
            handle.addQuadCurve(to: CGPoint(x: 27, y: 12), control: CGPoint(x: 27, y: 10))
            handle.addLine(to: CGPoint(x: 27, y: 15))
            return [Part(path: rounded(CGRect(x: 7, y: 15, width: 30, height: 21), 3)),
                    Part(path: handle),
                    Part(path: line([CGPoint(x: 15, y: 15), CGPoint(x: 15, y: 36)])),
                    Part(path: line([CGPoint(x: 29, y: 15), CGPoint(x: 29, y: 36)])),
                    Part(path: line([CGPoint(x: 7, y: 21), CGPoint(x: 37, y: 21)]))]
        }
    }
}
