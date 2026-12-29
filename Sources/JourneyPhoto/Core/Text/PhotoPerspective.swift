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

    /// 変形した写真（真ん中が原点）の中に収まる、元と同じ縦横比の一番大きい枠。
    /// 強く直すと、手前に広がった分だけ元より大きくなることがある（呼ぶ側が全体を縮める）
    ///
    /// 枠の大きさを決めると、枠の真ん中を置ける所は「四角形の4つの辺を枠の半分だけ内へ寄せたもの」になる。
    /// 置ける所が残る一番大きい枠を二分して探し、残った所の真ん中に置く
    static func fitted(width: Double, height: Double, by p: Projection) -> PhotoGeometryPlan.Rect {
        let quad = [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { p.apply($0.0 * width / 2, $0.1 * height / 2) }
        func centers(_ scale: Double) -> [(x: Double, y: Double)] {
            var area = quad
            for k in quad.indices {
                let from = quad[k], to = quad[(k + 1) % 4]
                // 左回りの四角形なので、辺の左側が内
                let nx = -(to.y - from.y), ny = to.x - from.x
                let limit = nx * from.x + ny * from.y + scale * (abs(nx) * width + abs(ny) * height) / 2
                area = clipped(area) { nx * $0.x + ny * $0.y - limit }
            }
            return area
        }
        var low = 0.0, high = 4.0, best = centers(0)
        for _ in 0..<46 {
            let middle = (low + high) / 2, area = centers(middle)
            if area.isEmpty { high = middle } else { (low, best) = (middle, area) }
        }
        let count = Double(max(best.count, 1))
        let x = best.map(\.x).reduce(0, +) / count, y = best.map(\.y).reduce(0, +) / count
        return .init(x: x - width * low / 2, y: y - height * low / 2, width: width * low, height: height * low)
    }

    /// 多角形のうち、`side` が 0 以上の側だけを残す
    private static func clipped(_ polygon: [(x: Double, y: Double)],
                                _ side: ((x: Double, y: Double)) -> Double) -> [(x: Double, y: Double)] {
        var out: [(x: Double, y: Double)] = []
        for k in polygon.indices {
            let from = polygon[k], to = polygon[(k + 1) % polygon.count], a = side(from), b = side(to)
            if a >= 0 { out.append(from) }
            if (a >= 0) != (b >= 0) {
                let t = a / (a - b)
                out.append((from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t))
            }
        }
        return out
    }
}
