import Foundation

/// 経路の画面の地図の枠。現在地、行き先、道すじの全体が、× と行き先の名前に隠れずに入る範囲を決める。
///
/// 計算は平面に広げた世界の地図（メルカトル・左上が 0、右下が 1）で行い、画面が `MKMapRect` に直す。
/// 点ごとに「字や丸がはみ出す量」（`Box`・pt）を持たせ、**名前の字ごと**枠に入れる
enum SpotRouteFrame {

    struct Rect: Equatable {
        let x: Double, y: Double, width: Double, height: Double
    }

    /// 点のまわりに要る広さ（pt）
    struct Box: Equatable {
        var left = 0.0, right = 0.0, top = 0.0, bottom = 0.0

        static func around(_ r: Double) -> Box { Box(left: r, right: r, top: r, bottom: r) }
    }

    /// 地図の広さと、よける所（pt・地図の左上から）
    struct Canvas: Equatable {
        let width: Double, height: Double
        /// 時計の帯の下端
        var safeTop = 0.0
        /// 行き先の名前の字の広さ
        var labelWidth = 90.0, labelHeight = 18.0

        /// × の右端と下端（画面の端 16、時計の帯から 8、大きさ 44）
        var closeRight: Double { 16 + 44 }
        var closeBottom: Double { safeTop + 8 + 44 }
    }

    /// 端との間
    static let margin = 12.0
    /// Apple の地図のロゴと「リーガル」の分
    static let bottomInset = 28.0
    /// 名前の字と丸の間、丸の半径
    static let labelGap = 6.0
    static let pinRadius = 11.0
    /// 現在地の点（光の輪の分も）
    static let hereRadius = 18.0
    /// 行き先だけのときの、左右の経度の幅（観光スポットの地図の寄せ方と同じ）
    static let aloneSpan = 0.05
    /// 近い2点でも、これより寄らない（道の名前が分からなくなる）
    static let closestSpan = 0.004

    // MARK: - 平面の座標

    static func x(_ lng: Double) -> Double { lng / 360 + 0.5 }

    static func y(_ lat: Double) -> Double {
        let s = sin(max(-85, min(85, lat)) * .pi / 180)
        return 0.5 - log((1 + s) / (1 - s)) / (4 * .pi)
    }

    // MARK: - 枠

    /// - Parameters:
    ///   - origin: 今いる場所（無ければ行き先だけの地図）
    ///   - line: 道すじ、または2点を結ぶ点線
    static func rect(destination: Photo.Coords, origin: Photo.Coords?, line: [Photo.Coords], canvas: Canvas) -> Rect? {
        guard canvas.width > 2 * margin, canvas.height > canvas.safeTop + bottomInset + 2 * margin else { return nil }
        var others = thinned(line).map { Point($0, .around(4), near: destination) }
        if let origin { others.append(Point(origin, .around(hereRadius), near: destination)) }
        let span = others.isEmpty ? aloneSpan : closestSpan
        /// 丸と、名前の高さのうち `share` の分までを入れる枠（0 なら丸だけ）
        func framed(_ share: Double) -> (points: [Point], rect: Rect, fits: Bool) {
            let half = share > 0 ? max(canvas.labelWidth / 2, pinRadius) : pinRadius
            let above = share > 0 ? pinRadius + labelGap + canvas.labelHeight * share : pinRadius
            let points = [Point(destination, Box(left: half, right: half, top: above, bottom: pinRadius), near: destination)] + others
            let (rect, fits) = fit(points, top: canvas.safeTop + margin, canvas: canvas, span: span)
            return (points, rect, fits)
        }
        let bare = framed(0)
        // 低い地図で名前が3行だと、名前の全部は入らない、または点が潰れるほど引かないと入らない。
        // そのときは、入れる名前の高さを詰める（名前の上が切れる方が、道の見えない地図よりよい）
        let best = [1, 0.75, 0.5, 0.25].lazy.map(framed)
            .first { $0.fits && $0.rect.width <= bare.rect.width * widestDetour } ?? bare
        let points = best.points, high = best.rect
        // 名前や線が × の下に入るときだけ、× の下から使う（いつも避けると、地図の上が無駄に空く）
        let hidden = points.contains { p in
            let px = (p.x - high.x) / high.width * canvas.width - p.box.left
            let py = (p.y - high.y) / high.height * canvas.height - p.box.top
            return px < canvas.closeRight + 4 && py < canvas.closeBottom + 4
        }
        guard hidden else { return high }
        // 低い地図で名前が2行以上だと、× の下には入りきらない、または点が潰れるほど引かないと入らない。
        // そのときは × をよけない（名前が少し隠れる方が、道の見えない地図よりよい）
        let low = fit(points, top: canvas.closeBottom + margin, canvas: canvas, span: span)
        return low.fits && low.rect.width <= high.width * widestDetour ? low.rect : high
    }

    /// 名前を入れる、または × をよけるために引いてよい倍率
    private static let widestDetour = 4.0

    private struct Point {
        let x: Double, y: Double
        let box: Box

        /// 日付変更線をまたぐときは、近い側に回す
        init(_ c: Photo.Coords, _ box: Box, near: Photo.Coords) {
            let base = SpotRouteFrame.x(near.lng)
            var x = SpotRouteFrame.x(c.lng)
            if x - base > 0.5 { x -= 1 }
            if base - x > 0.5 { x += 1 }
            self.x = x
            y = SpotRouteFrame.y(c.lat)
            self.box = box
        }
    }

    /// 全部の点が入るいちばん大きな倍率を探し、余った分は左右と上下に等しく空ける。
    /// `fits` は、入る倍率が1つでも見つかったか（無ければ `rect` は世界全体より広い）
    private static func fit(_ points: [Point], top: Double, canvas: Canvas, span: Double) -> (rect: Rect, fits: Bool) {
        let roomX = canvas.width - 2 * margin
        let roomY = max(1, canvas.height - top - bottomInset)
        /// 倍率（1 = 世界1周あたりの pt）のときに要る広さと、その左上
        func extent(_ s: Double) -> (left: Double, width: Double, top: Double, height: Double) {
            let l = points.map { $0.x * s - $0.box.left }.min() ?? 0, r = points.map { $0.x * s + $0.box.right }.max() ?? 0
            let t = points.map { $0.y * s - $0.box.top }.min() ?? 0, b = points.map { $0.y * s + $0.box.bottom }.max() ?? 0
            return (l, r - l, t, b - t)
        }
        var low = canvas.width / 2, high = canvas.width / (span / 360), fits = false
        for _ in 0..<60 {
            // 倍率は桁が大きく違うので、比で半分ずつ詰める
            let mid = (low * high).squareRoot()
            let e = extent(mid)
            if e.width <= roomX && e.height <= roomY {
                low = mid
                fits = true
            } else {
                high = mid
            }
        }
        let e = extent(low)
        let left = e.left - margin - (roomX - e.width) / 2
        let up = e.top - top - max(0, roomY - e.height) / 2
        return (Rect(x: left / low, y: up / low, width: canvas.width / low, height: canvas.height / low), fits)
    }

    // MARK: - 線

    /// 枠の計算に使う点を間引く（道すじは数千点ある）。両端は残す
    static func thinned(_ line: [Photo.Coords], limit: Int = 300) -> [Photo.Coords] {
        guard line.count > limit, let last = line.last else { return line }
        let step = Double(line.count - 1) / Double(limit - 1)
        return (0..<(limit - 1)).map { line[Int(Double($0) * step)] } + [last]
    }

    /// 2点を結ぶ点線の点（地球の上のいちばん短い道）。遠い所でも、引いた線と枠がずれない
    static func straight(from a: Photo.Coords, to b: Photo.Coords, steps: Int = 32) -> [Photo.Coords] {
        let rad = Double.pi / 180
        func vector(_ c: Photo.Coords) -> (Double, Double, Double) {
            (cos(c.lat * rad) * cos(c.lng * rad), cos(c.lat * rad) * sin(c.lng * rad), sin(c.lat * rad))
        }
        let u = vector(a), v = vector(b)
        let angle = acos(max(-1, min(1, u.0 * v.0 + u.1 * v.1 + u.2 * v.2)))
        // 同じ所・地球の真裏は、決まった道が無い
        guard angle > 1e-9, angle < .pi - 1e-6 else { return [a, b] }
        return (0...steps).map { i in
            if i == 0 { return a }
            if i == steps { return b }
            let t = Double(i) / Double(steps)
            let p = sin((1 - t) * angle) / sin(angle), q = sin(t * angle) / sin(angle)
            let x = p * u.0 + q * v.0, y = p * u.1 + q * v.1, z = p * u.2 + q * v.2
            return Photo.Coords(lat: atan2(z, (x * x + y * y).squareRoot()) / rad, lng: atan2(y, x) / rad)
        }
    }
}
