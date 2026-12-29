import Foundation

/// 元の写真の場所と、切り抜いて回した後の見えている写真の場所を行き来する（**純**）。どちらも左上が原点の割合。
/// 写真の形の変え方は `PhotoGeometryPlan` の1か所だけに置く（ここはそれを点に当てるだけ）
struct PhotoFrameMap: Equatable {
    /// 元の写真の大きさ（画素。比が合っていればよい）
    let width: Double
    let height: Double
    private let plan: PhotoGeometryPlan.Plan
    private let back: PhotoPerspective.Projection

    init?(width: Double, height: Double, geometry: PhotoGeometry) {
        guard width >= 1, height >= 1 else { return nil }
        let plan = PhotoGeometryPlan.plan(width: width, height: height, geometry: geometry)
            ?? .init(transform: .identity, crop: .init(x: 0, y: 0, width: width, height: height))
        guard let back = plan.transform.inverted else { return nil }
        (self.width, self.height, self.plan, self.back) = (width, height, plan, back)
    }

    var longSide: Double { max(width, height) }

    /// 遠近を直した写真では、元の写真のずっと外の点がカメラの後ろに回り、反対側へ飛び出す。
    /// その手前まで真ん中へ寄せてから移す（写真の中の奥行きは、いちばん浅い所でも `nearest` の倍以上ある）
    private static let nearest = 0.1

    private static func apply(_ p: PhotoPerspective.Projection, _ x: Double, _ y: Double,
                              middle: (x: Double, y: Double)) -> (x: Double, y: Double) {
        let depth = p.depth(x, y), center = p.depth(middle.x, middle.y), floor = center * nearest
        guard depth < floor, center > depth else { return p.apply(x, y) }
        let t = (center - floor) / (center - depth)
        return p.apply(middle.x + (x - middle.x) * t, middle.y + (y - middle.y) * t)
    }

    /// 元の写真の2点を結ぶ線のうち、写せる所（手前に回り込む所を落とす）。まったく写せなければ nil
    func visible(from a: (x: Double, y: Double), to b: (x: Double, y: Double)) -> (from: (x: Double, y: Double), to: (x: Double, y: Double))? {
        func depth(_ p: (x: Double, y: Double)) -> Double { plan.transform.depth(p.x * width, (1 - p.y) * height) }
        let floor = depth((0.5, 0.5)) * Self.nearest * 1.01, start = depth(a), end = depth(b)
        guard max(start, end) > floor else { return nil }
        func cut(_ from: (x: Double, y: Double), _ to: (x: Double, y: Double), _ near: Double, _ far: Double) -> (x: Double, y: Double) {
            guard near < floor else { return from }
            let t = (floor - near) / (far - near)
            return (from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t)
        }
        return (cut(a, b, start, end), cut(b, a, end, start))
    }

    func shown(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        let p = Self.apply(plan.transform, x * width, (1 - y) * height, middle: (width / 2, height / 2))
        return ((p.x - plan.crop.x) / plan.crop.width, 1 - (p.y - plan.crop.y) / plan.crop.height)
    }

    func original(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        let crop = plan.crop
        let p = Self.apply(back, crop.x + x * crop.width, crop.y + (1 - y) * crop.height,
                           middle: (crop.x + crop.width / 2, crop.y + crop.height / 2))
        return (p.x / width, 1 - p.y / height)
    }

    /// 元の写真の2点の間の動き（長い辺に対する割合）
    func distance(from a: (x: Double, y: Double), to b: (x: Double, y: Double)) -> (x: Double, y: Double) {
        ((b.x - a.x) * width / longSide, (b.y - a.y) * height / longSide)
    }

    /// 元の写真の点から、向き `angle` に `length`（長い辺に対する割合）進んだ点
    func moved(_ from: (x: Double, y: Double), angle: Double, by length: Double) -> (x: Double, y: Double) {
        (from.x + cos(angle) * length * longSide / width, from.y + sin(angle) * length * longSide / height)
    }
}

/// 写真の上で範囲を動かす点と線の計算（**純**）。描くのは `PhotoRegionOverlay`
enum PhotoRegionHandles {

    enum Handle: Hashable {
        /// 真ん中（場所を動かす）
        case center
        /// 丸の縁（大きさ）、まっすぐの線の先（傾き）
        case edge
    }

    typealias Point = (x: Double, y: Double)

    /// まっすぐの線の先の点までの長さ。見えている写真の短い辺の3割（切り抜いて小さくしても、点が中に収まる）
    private static func armLength(_ map: PhotoFrameMap) -> Double {
        let across = map.distance(from: map.original(0, 0.5), to: map.original(1, 0.5))
        let down = map.distance(from: map.original(0.5, 0), to: map.original(0.5, 1))
        return 0.3 * min(hypot(across.x, across.y), hypot(down.x, down.y))
    }

    /// 真ん中の点。切り抜いて見えなくなった範囲も、縁に置いて引き戻せるようにする
    static func center(_ region: PhotoRegion, _ map: PhotoFrameMap) -> Point {
        let p = map.shown(region.x, region.y)
        return (clamp(p.x), clamp(p.y))
    }

    /// 縁の点を置く向きの数（丸は4つ、まっすぐは線の両側の2つ）
    private static func edgeAngles(_ region: PhotoRegion) -> [Double] {
        region.kind == .linear ? [region.angle + .pi / 2, region.angle - .pi / 2] : [0, .pi, .pi / 2, -.pi / 2]
    }

    /// 縁の点。`side` は `edgeAngles` の何番目か
    static func edge(_ region: PhotoRegion, _ map: PhotoFrameMap, side: Int) -> Point {
        let angles = edgeAngles(region)
        let p = rawEdge(region, map, angle: angles[min(max(side, 0), angles.count - 1)])
        return (clamp(p.x), clamp(p.y))
    }

    /// 縁の点をどちらに置くか。見えている中に収まる側のうち、いちばん右。引いている間は替えない
    static func edgeSide(_ region: PhotoRegion, _ map: PhotoFrameMap) -> Int {
        let points = edgeAngles(region).map { rawEdge(region, map, angle: $0) }
        let inside = points.indices.filter { (0.02...0.98).contains(points[$0].x) && (0.02...0.98).contains(points[$0].y) }
        return inside.max { points[$0].x < points[$1].x - 1e-9 } ?? 0
    }

    private static func rawEdge(_ region: PhotoRegion, _ map: PhotoFrameMap, angle: Double) -> Point {
        let p = map.moved((region.x, region.y), angle: angle, by: region.kind == .linear ? armLength(map) : region.radius)
        return map.shown(p.x, p.y)
    }

    /// `handle` を見えている写真の `from` から `to` へ引いた。`start` は引き始めの範囲
    static func dragged(_ start: PhotoRegion, _ handle: Handle, from: Point, to: Point, map: PhotoFrameMap) -> PhotoRegion {
        var next = start
        let a = map.original(from.x, from.y), b = map.original(to.x, to.y)
        switch handle {
        case .center:
            // 見えていない所にあった範囲は、縁に出した点の所から動かす
            let inside = map.original(clamp(to.x), clamp(to.y))
            (next.x, next.y) = (clamp(inside.x), clamp(inside.y))
        case .edge:
            let was = map.distance(from: (start.x, start.y), to: a), now = map.distance(from: (start.x, start.y), to: b)
            if start.kind == .linear {
                guard hypot(now.x, now.y) > 0.01 else { return start }
                next.angle += atan2(now.y, now.x) - atan2(was.y, was.x)
            } else {
                next.radius += hypot(now.x, now.y) - hypot(was.x, was.y)
            }
        }
        return next.sanitized ?? start
    }

    /// 足すときの形（見えている写真の真ん中あたり。まっすぐは上の側を選ぶ）
    static func added(_ kind: PhotoRegion.Kind, map: PhotoFrameMap) -> PhotoRegion {
        var region = PhotoRegion(kind: kind, feather: PhotoRegion.startFeather(kind))
        let start: Point = kind == .radial ? (0.5, 0.6) : (0.5, 0.45)
        let middle = map.original(start.x, start.y)
        (region.x, region.y) = middle
        let up = map.distance(from: middle, to: map.original(start.x, start.y - 0.1))
        region.angle = atan2(up.y, up.x)
        // 丸は、見えている写真の短い辺の半分くらいの幅
        let right = map.distance(from: middle, to: map.original(start.x + 0.25, start.y))
        let down = map.distance(from: middle, to: map.original(start.x, start.y + 0.25))
        region.radius = min(hypot(right.x, right.y), hypot(down.x, down.y))
        return region.sanitized ?? region
    }

    /// 写真の上に描く線
    struct Line {
        let points: [Point]
        /// ぼかしの端を示す細い点線か
        let isSoftEdge: Bool
    }

    static func lines(_ region: PhotoRegion, _ map: PhotoFrameMap) -> [Line] {
        switch region.kind {
        case .sky, .person: return []
        case .radial:
            return [Line(points: (0...72).map { step in
                let p = map.moved((region.x, region.y), angle: Double(step) / 72 * 2 * .pi, by: region.radius)
                return map.shown(p.x, p.y)
            }, isSoftEdge: false)]
        case .linear:
            return [0, region.band / 2, -region.band / 2].compactMap { shift in
                let middle = map.moved((region.x, region.y), angle: region.angle, by: shift)
                let ends = [-3.0, 3.0].map { map.moved(middle, angle: region.angle + .pi / 2, by: $0) }
                return map.visible(from: ends[0], to: ends[1]).map { line in
                    Line(points: [line.from, line.to].map { map.shown($0.x, $0.y) }, isSoftEdge: shift != 0)
                }
            }
        }
    }

    private static func clamp(_ value: Double) -> Double { PhotoRecipe.clamp(value, 0...1) }
}
