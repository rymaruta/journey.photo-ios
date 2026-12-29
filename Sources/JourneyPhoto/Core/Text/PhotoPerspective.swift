import Foundation

/// 遠近の直し（**純**・2026-12-29・くわしくの「切り抜き」）。見上げて撮った建物の上すぼまりなど、奥へ傾いた写真を起こす。
///
/// **カメラを回して撮り直したのと同じ変形**にする（四隅を引っぱるだけの変形だと、直した建物が縦に伸びる）。
/// 焦点距離は、iPhone のふだんのカメラ（35mm 換算 26mm）を、写真の長い辺に対する割合で置く。
/// だから見本と大きい書き出しで同じ形になる。座標は `PhotoGeometryPlan` と同じ y が上向き
enum PhotoPerspective {

    /// つまみの端（100）で回す角度（度）
    static let maxDegrees = 25.0
    /// 焦点距離 ÷ 写真の長い辺
    static let focal = 26.0 / 36

    /// 写真の変形（3×3。w で割る）。点は (a·x + b·y + c, d·x + e·y + f) ÷ w、w = g·x + h·y + i
    struct Projection: Equatable {
        var a = 1.0, b = 0.0, c = 0.0
        var d = 0.0, e = 1.0, f = 0.0
        var g = 0.0, h = 0.0, i = 1.0

        static let identity = Projection()

        init() {}

        init(_ t: PhotoGeometryPlan.Affine) {
            (a, b, c, d, e, f) = (t.a, t.c, t.tx, t.b, t.d, t.ty)
        }

        /// 先に自分、次に `next`
        func then(_ n: Projection) -> Projection {
            var r = Projection()
            (r.a, r.b, r.c) = (n.a * a + n.b * d + n.c * g, n.a * b + n.b * e + n.c * h, n.a * c + n.b * f + n.c * i)
            (r.d, r.e, r.f) = (n.d * a + n.e * d + n.f * g, n.d * b + n.e * e + n.f * h, n.d * c + n.e * f + n.f * i)
            (r.g, r.h, r.i) = (n.g * a + n.h * d + n.i * g, n.g * b + n.h * e + n.i * h, n.g * c + n.h * f + n.i * i)
            return r
        }

        func then(_ next: PhotoGeometryPlan.Affine) -> Projection { then(Projection(next)) }

        /// カメラからの奥行き。0 以下は見えない所（カメラの後ろ）
        func depth(_ x: Double, _ y: Double) -> Double { g * x + h * y + i }

        func apply(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            let w = depth(x, y)
            return ((a * x + b * y + c) / w, (d * x + e * y + f) / w)
        }

        /// 逆の変形。写真の真ん中あたりの奥行きが正のままになるよう、行列式で割る。戻せなければ nil
        var inverted: Projection? {
            let det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
            guard det.isFinite, abs(det) > 1e-12 else { return nil }
            var r = Projection()
            (r.a, r.b, r.c) = ((e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det)
            (r.d, r.e, r.f) = ((f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det)
            (r.g, r.h, r.i) = ((d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det)
            return r
        }

        /// 遠近の無い、ふつうの平面の変換ならそれ
        var affine: PhotoGeometryPlan.Affine? {
            guard g == 0, h == 0, i == 1 else { return nil }
            return .init(a: a, b: d, c: b, d: e, tx: c, ty: f)
        }
    }

    /// 真ん中が原点の写真の変形。`vertical` は＋で上を広げ、`horizontal` は＋で右を広げる（どちらも −1…+1）。
    /// 2つを合わせた向きへ1回だけ回す（90° 回す、左右反転と入れ替えても同じ絵になる）
    static func projection(vertical: Double, horizontal: Double, longSide: Double) -> Projection {
        let amount = hypot(vertical, horizontal)
        guard amount > 0, longSide > 0 else { return .identity }
        let ux = horizontal / amount, uy = vertical / amount
        let angle = amount * maxDegrees * .pi / 180, cosA = cos(angle), sinA = sin(angle), focal = focal * longSide
        var p = Projection()
        (p.a, p.b, p.c) = (1 + ux * ux * (cosA - 1), ux * uy * (cosA - 1), ux * focal * sinA)
        (p.d, p.e, p.f) = (ux * uy * (cosA - 1), 1 + uy * uy * (cosA - 1), uy * focal * sinA)
        (p.g, p.h, p.i) = (-ux * sinA / focal, -uy * sinA / focal, cosA)
        return p
    }

    /// 残す枠を、写真の真ん中から離すことの重さ。大きくすると真ん中に留まり、枠が小さくなる。
    /// ふつうの縦横比の写真で、一番大きい枠より小さくなるのは最大で約4%（9割の場合は 0.2% 未満）
    private static let centering = 1.0

    /// 変形した写真（真ん中が原点）の中に収まる、元と同じ縦横比の枠。
    /// 強く直すと、手前に広がった分だけ元より大きくなることがある（呼ぶ側が全体を縮める）
    ///
    /// **「一番大きい枠」だけで決めない。** 傾きだけを直した写真では、一番大きい枠を置ける所が1点ではなく線になり、
    /// 遠近が 0 から 1 に変わっただけで、枠がその線の端へ跳んだ（傾き 10 度で高さの約4%）。
    /// 枠の倍率から、写真の真ん中との離れの2乗を引いた値が一番大きい所に置く。こうすると置き場所は必ず1つに決まり、
    /// つまみに付いて滑らかに動く。遠近が 0 なら、傾きだけのときの枠（`PhotoGeometryPlan.straightenScale`）と同じになる
    static func fitted(width: Double, height: Double, by p: Projection) -> PhotoGeometryPlan.Rect {
        typealias Point = (x: Double, y: Double)
        let quad = [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { p.apply($0.0 * width / 2, $0.1 * height / 2) }
        let middle = p.apply(0, 0), unit = hypot(width, height)
        // 辺ごとに、枠の真ん中を (x, y) に置いたときに入る倍率（at + x·s + y·t）。(x, y) は写真の真ん中からの離れ
        let sides = quad.indices.map { k -> (at: Double, s: Double, t: Double) in
            let from = quad[k], to = quad[(k + 1) % 4]
            // 左回りの四角形なので、辺の左側が内
            let nx = -(to.y - from.y), ny = to.x - from.x, half = (abs(nx) * width + abs(ny) * height) / 2
            return ((nx * (middle.x - from.x) + ny * (middle.y - from.y)) / half, nx * unit / half, ny * unit / half)
        }
        func scale(_ c: Point) -> Double { sides.map { $0.at + $0.s * c.x + $0.t * c.y }.min() ?? 0 }
        // 一番よい所で枠に当たる辺は1つか2つか3つ。その全部の組を試せば、必ず中に答えがある
        var spots = sides.map { Point($0.s / (2 * centering), $0.t / (2 * centering)) }
        for i in sides.indices {
            for j in sides.indices.dropFirst(i + 1) {
                let a = (s: sides[i].s - sides[j].s, t: sides[i].t - sides[j].t, at: sides[j].at - sides[i].at)
                let move = (a.at - a.s * spots[i].x - a.t * spots[i].y) / (a.s * a.s + a.t * a.t)
                spots.append((spots[i].x + a.s * move, spots[i].y + a.t * move))
                for k in sides.indices.dropFirst(j + 1) {
                    let b = (s: sides[i].s - sides[k].s, t: sides[i].t - sides[k].t, at: sides[k].at - sides[i].at)
                    let det = a.s * b.t - a.t * b.s
                    if abs(det) > 1e-12 { spots.append(((a.at * b.t - a.t * b.at) / det, (a.s * b.at - a.at * b.s) / det)) }
                }
            }
        }
        func score(_ c: Point) -> Double { scale(c) - centering * (c.x * c.x + c.y * c.y) }
        let best = spots.max { score($0) < score($1) } ?? (0, 0), size = scale(best)
        return .init(x: middle.x + best.x * unit - width * size / 2, y: middle.y + best.y * unit - height * size / 2,
                     width: width * size, height: height * size)
    }
}
