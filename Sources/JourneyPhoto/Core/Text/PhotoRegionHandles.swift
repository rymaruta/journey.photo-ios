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

    /// 縁の点をどちらに置くか。見えている中に収まる側のうち、いちばん右。引いている間は替えない。
    /// どの側も収まらないときは、写真の端に寄せた点が真ん中の点からいちばん離れる側。
    /// 真ん中も見えていなければ出さない（nil）。2つの点が端の同じ所に重なり、引き戻す指を縁の点が取ってしまう
    static func edgeSide(_ region: PhotoRegion, _ map: PhotoFrameMap) -> Int? {
        let points = edgeAngles(region).map { rawEdge(region, map, angle: $0) }
        let inside = points.indices.filter { (0.02...0.98).contains(points[$0].x) && (0.02...0.98).contains(points[$0].y) }
        if let side = inside.max(by: { points[$0].x < points[$1].x - 1e-9 }) { return side }
        let middle = map.shown(region.x, region.y)
        guard (0...1).contains(middle.x), (0...1).contains(middle.y) else { return nil }
        func reach(_ p: Point) -> Double { hypot(clamp(p.x) - middle.x, clamp(p.y) - middle.y) }
        return points.indices.max { reach(points[$0]) < reach(points[$1]) - 1e-9 }
    }

    private static func rawEdge(_ region: PhotoRegion, _ map: PhotoFrameMap, angle: Double) -> Point {
        let p = map.moved((region.x, region.y), angle: angle, by: region.kind == .linear ? armLength(map) : region.radius)
        return map.shown(p.x, p.y)
    }

    // MARK: - 指の当たり

    /// 写真の欄の上の点1つ（欄の左上から・pt）
    struct Spot: Equatable {
        let handle: Handle
        let dot: CGPoint
        /// 指の当たり
        let hit: CGRect
    }

    /// 写真の欄 `box` の中に出す点と、それぞれ `target` 四方の当たり。欄の外に出た点は出さない（上のバーや札の指を取らない）。
    /// 2つの点が近いとき（小さい丸）は、当たりを互いの反対側へずらして分ける。欄の端では中へずらす
    static func spots(center: CGPoint, edge: CGPoint?, box: CGSize, target: CGFloat) -> [Spot] {
        var push = CGPoint.zero
        if let edge {
            let dx = edge.x - center.x, dy = edge.y - center.y, apart = hypot(dx, dy)
            if apart > 0, apart < target { push = CGPoint(x: dx / apart * (target - apart) / 2, y: dy / apart * (target - apart) / 2) }
        }
        func spot(_ handle: Handle, _ dot: CGPoint, _ way: CGFloat) -> Spot? {
            // 0.5 は、ちょうど端にある点を小数の誤差で落とさない分
            guard CGRect(origin: .zero, size: box).insetBy(dx: -0.5, dy: -0.5).contains(dot) else { return nil }
            func start(_ middle: CGFloat, _ length: CGFloat) -> CGFloat { min(max(middle - target / 2, 0), max(0, length - target)) }
            return Spot(handle: handle, dot: dot, hit: CGRect(x: start(dot.x + push.x * way, box.width), y: start(dot.y + push.y * way, box.height),
                                                              width: min(target, box.width), height: min(target, box.height)))
        }
        return [spot(.center, center, -1), edge.flatMap { spot(.edge, $0, 1) }].compactMap { $0 }
    }

    /// 触れた所の点。当たりが重なっている所では近い方
    static func handle(at touch: CGPoint, in spots: [Spot]) -> Handle? {
        func away(_ spot: Spot) -> CGFloat { hypot(spot.dot.x - touch.x, spot.dot.y - touch.y) }
        return spots.filter { $0.hit.contains(touch) }.min { away($0) < away($1) }?.handle
    }

    /// 指がこれだけ動くまでは押しただけと見る（pt。触れただけで手が増え、やり直しが消えるのを防ぐ）
    static let dragStart: CGFloat = 4

    // MARK: - 引く

    /// `handle` を見えている写真の `from` から `to` へ引いた。`start` は引き始めの範囲
    static func dragged(_ start: PhotoRegion, _ handle: Handle, from: Point, to: Point, map: PhotoFrameMap) -> PhotoRegion {
        // 元の所へ戻したら、引き始めのまま（行き来の計算で最後の桁が変わり、何も変えていないのに手が増えるのを防ぐ）
        guard from != to else { return start }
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
