import Foundation

/// 回転・反転・傾きの補正・切り抜きの計算（**純**・2026-12-14）。描くのは `PhotoRenderer`。
///
/// 座標は Core Image と同じ **y が上向き**（画面の y とは逆）。並びは
/// 「90° ずつ回す → 左右反転 → 遠近を直す（`PhotoPerspective`） → 傾きを直す → 切り抜く」。
/// 傾きと遠近を直すと四隅に何も無い所ができるので、**元と同じ縦横比の、入るだけ大きい枠**で切る（Lightroom と同じ）。
/// 切り抜きの枠（`PhotoCropRect`）はその枠に対する割合で持つ——傾きを変えても枠は同じ所を指す
enum PhotoGeometryPlan {

    /// 平面の変換（`CGAffineTransform` と同じ並び: x' = a·x + c·y + tx、y' = b·x + d·y + ty）
    struct Affine: Equatable {
        var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0

        static let identity = Affine()

        static func translation(_ x: Double, _ y: Double) -> Affine { Affine(tx: x, ty: y) }
        static func scale(_ x: Double, _ y: Double) -> Affine { Affine(a: x, d: y) }
        /// 左回り（y が上向きで正の角）に `radians`
        static func rotation(_ radians: Double) -> Affine {
            Affine(a: cos(radians), b: sin(radians), c: -sin(radians), d: cos(radians))
        }

        /// 先に自分、次に `next`
        func then(_ next: Affine) -> Affine {
            Affine(a: a * next.a + b * next.c,
                   b: a * next.b + b * next.d,
                   c: c * next.a + d * next.c,
                   d: c * next.b + d * next.d,
                   tx: tx * next.a + ty * next.c + next.tx,
                   ty: tx * next.b + ty * next.d + next.ty)
        }

        func apply(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            (a * x + c * y + tx, b * x + d * y + ty)
        }

        /// 逆の変換（つぶれていて戻せなければ nil）
        var inverted: Affine? {
            let det = a * d - b * c
            guard det.isFinite, abs(det) > 1e-12 else { return nil }
            return Affine(a: d / det, b: -b / det, c: -c / det, d: a / det,
                          tx: (c * ty - d * tx) / det, ty: (b * tx - a * ty) / det)
        }
    }

    /// 長方形（y が上向き・左下が原点）
    struct Rect: Equatable {
        var x: Double, y: Double, width: Double, height: Double
    }

    /// 描き方: 写真を `transform` で動かし、`crop` で切り、`crop` の左下を原点へ寄せる
    struct Plan: Equatable {
        let transform: PhotoPerspective.Projection
        let crop: Rect
    }

    /// 90° ずつ回したあとの大きさ
    static func turnedSize(width: Double, height: Double, quarterTurns: Int) -> (width: Double, height: Double) {
        quarterTurns % 2 == 0 ? (width, height) : (height, width)
    }

    /// 傾きを直したあとに残す枠の倍率（元と同じ縦横比で、回した写真の内に収まる一番大きい枠）
    static func straightenScale(width w: Double, height h: Double, degrees: Double) -> Double {
        let t = abs(degrees) * .pi / 180
        guard t > 0, w > 0, h > 0 else { return 1 }
        let sinT = sin(t), cosT = cos(t)
        return min(w / (w * cosT + h * sinT), h / (w * sinT + h * cosT))
    }

    /// 回して傾きを直した写真（切り抜く前の枠）の大きさ。画面で切り抜きの枠を描くときの土台
    static func frameSize(width: Double, height: Double, geometry: PhotoGeometry) -> (width: Double, height: Double) {
        let g = geometry.sanitized
        let turned = turnedSize(width: width, height: height, quarterTurns: g.quarterTurns)
        let frame = leveled(width: turned.width, height: turned.height, geometry: g).frame
        return (frame.width, frame.height)
    }

    /// 遠近と傾きの直し（真ん中が原点）と、直した後に残す枠
    private static func leveled(width: Double, height: Double,
                                geometry g: PhotoGeometry) -> (transform: PhotoPerspective.Projection, frame: Rect) {
        let turn = Affine.rotation(-g.straighten * .pi / 180)
        guard g.hasPerspective else {
            let s = straightenScale(width: width, height: height, degrees: g.straighten)
            return (.init(g.straighten == 0 ? .identity : turn),
                    Rect(x: -width * s / 2, y: -height * s / 2, width: width * s, height: height * s))
        }
        var p = PhotoPerspective.projection(vertical: g.vertical, horizontal: g.horizontal, longSide: max(width, height))
        if g.straighten != 0 { p = p.then(turn) }
        let frame = PhotoPerspective.fitted(width: width, height: height, by: p)
        // 書き出しの大きさの上限を超えないよう、元より大きくなる分は全体を縮める
        let k = min(1, width / frame.width)
        return (k < 1 ? p.then(.scale(k, k)) : p,
                Rect(x: frame.x * k, y: frame.y * k, width: frame.width * k, height: frame.height * k))
    }

    /// 仕上がりの大きさ（切り抜いた後）
    static func outputSize(width: Double, height: Double, geometry: PhotoGeometry) -> (width: Double, height: Double) {
        let frame = frameSize(width: width, height: height, geometry: geometry)
        let crop = geometry.sanitized.crop ?? .full
        return (frame.width * crop.width, frame.height * crop.height)
    }

    /// 描き方。`origin` は写真の左下（Core Image の `extent.origin`）。形を変えないなら nil
    static func plan(originX: Double = 0, originY: Double = 0, width: Double, height: Double,
                     geometry: PhotoGeometry) -> Plan? {
        let g = geometry.sanitized
        guard !g.isIdentity, width >= 1, height >= 1 else { return nil }
        var t = Affine.translation(-originX, -originY)
        // 1. 右回りに 90° ずつ（y が上向きなので負の角）。回したら左下を原点へ戻す
        if g.quarterTurns != 0 {
            let r = Affine.rotation(-Double(g.quarterTurns) * .pi / 2)
            let corners = [(0.0, 0.0), (width, 0), (0, height), (width, height)].map { r.apply($0.0, $0.1) }
            let minX = corners.map(\.x).min() ?? 0, minY = corners.map(\.y).min() ?? 0
            t = t.then(r).then(.translation(-minX, -minY))
        }
        let turned = turnedSize(width: width, height: height, quarterTurns: g.quarterTurns)
        // 2. 左右反転
        if g.flipped {
            t = t.then(.scale(-1, 1)).then(.translation(turned.width, 0))
        }
        // 3. 遠近と傾き（右回りが＋）。真ん中を軸に直す
        let cx = turned.width / 2, cy = turned.height / 2
        let level = leveled(width: turned.width, height: turned.height, geometry: g)
        let bends = g.straighten != 0 || g.hasPerspective
        var transform = PhotoPerspective.Projection(t)
        if bends { transform = transform.then(.translation(-cx, -cy)).then(level.transform).then(.translation(cx, cy)) }
        // 4. 切り抜き（割合は左上が原点。y を上向きに直す）
        let fw = level.frame.width, fh = level.frame.height
        let ox = cx + level.frame.x, oy = cy + level.frame.y
        let crop = g.crop ?? .full
        var x0 = ox + crop.x * fw
        var y0 = oy + (1 - crop.y - crop.height) * fh
        var x1 = x0 + crop.width * fw
        var y1 = y0 + crop.height * fh
        // 半端な画素を内へ丸める。傾けたときは縁のにじみ（透明の混じり）を1画素落とす
        let inset = bends ? 1.0 : 0
        x0 = (x0 + inset - 1e-6).rounded(.up)
        y0 = (y0 + inset - 1e-6).rounded(.up)
        x1 = (x1 - inset + 1e-6).rounded(.down)
        y1 = (y1 - inset + 1e-6).rounded(.down)
        guard x1 - x0 >= 1, y1 - y0 >= 1 else { return nil }
        return Plan(transform: transform, crop: Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
    }

    // MARK: - 画面で切り抜きの枠を動かす

    /// 縦横比（幅 ÷ 高さ）。元の比率は枠（回して傾きを直した写真）の比
    static func ratio(_ aspect: PhotoCropAspect, frameWidth: Double, frameHeight: Double) -> Double? {
        if aspect == .original { return frameHeight > 0 ? frameWidth / frameHeight : nil }
        return aspect.ratio
    }

    /// 比 `ratio` の一番大きい枠を、`center`（割合）の近くに置く
    static func fitted(ratio: Double, frameWidth: Double, frameHeight: Double,
                       centerX: Double = 0.5, centerY: Double = 0.5) -> PhotoCropRect {
        guard ratio > 0, frameWidth > 0, frameHeight > 0 else { return .full }
        let frameRatio = frameWidth / frameHeight
        let w = ratio > frameRatio ? 1 : ratio / frameRatio
        let h = ratio > frameRatio ? frameRatio / ratio : 1
        return PhotoCropRect(x: centerX - w / 2, y: centerY - h / 2, width: w, height: h).sanitized
    }

    /// 右回りに 90° 回したときの枠（割合のまま回す）
    static func turnedClockwise(_ crop: PhotoCropRect) -> PhotoCropRect {
        PhotoCropRect(x: 1 - crop.y - crop.height, y: crop.x, width: crop.height, height: crop.width)
    }

    /// 左右反転したときの枠
    static func flipped(_ crop: PhotoCropRect) -> PhotoCropRect {
        PhotoCropRect(x: 1 - crop.x - crop.width, y: crop.y, width: crop.width, height: crop.height)
    }

    /// 枠の四隅
    enum Corner: CaseIterable, Equatable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing
    }

    /// 枠ごと動かす（`dx`・`dy` は割合。写真の外へは出さない）
    static func moved(_ crop: PhotoCropRect, dx: Double, dy: Double) -> PhotoCropRect {
        PhotoCropRect(x: min(max(crop.x + dx, 0), 1 - crop.width),
                      y: min(max(crop.y + dy, 0), 1 - crop.height),
                      width: crop.width, height: crop.height)
    }

    /// 隅を引っぱる。向かいの隅は動かさない。`ratio`（幅 ÷ 高さ・画素で）があれば比を保つ
    static func dragged(_ crop: PhotoCropRect, corner: Corner, dx: Double, dy: Double,
                        ratio: Double?, frameWidth: Double, frameHeight: Double) -> PhotoCropRect {
        let minSide = PhotoCropRect.minimumSide
        let leading = corner == .topLeading || corner == .bottomLeading
        let top = corner == .topLeading || corner == .topTrailing
        // 動かさない隅
        let fixedX = leading ? crop.x + crop.width : crop.x
        let fixedY = top ? crop.y + crop.height : crop.y
        // 引いた隅の行き先（写真の中に収める）
        let movingX = min(max((leading ? crop.x : crop.x + crop.width) + dx, 0), 1)
        let movingY = min(max((top ? crop.y : crop.y + crop.height) + dy, 0), 1)
        var w = max(abs(fixedX - movingX), minSide)
        var h = max(abs(fixedY - movingY), minSide)
        // 向かいの隅から外へ伸ばせる幅（写真の端まで）
        let roomW = leading ? fixedX : 1 - fixedX
        let roomH = top ? fixedY : 1 - fixedY
        if let ratio, ratio > 0, frameWidth > 0, frameHeight > 0 {
            // 割合での比（画素の比を枠の比で割る）
            let k = ratio * frameHeight / frameWidth
            // 動かした量の大きい方に合わせ、もう片方を比で決める
            if w / k >= h { h = w / k } else { w = h * k }
            // 端を越えるなら両方を縮める
            let fit = min(1, roomW / w, roomH / h)
            w *= fit
            h *= fit
        } else {
            w = min(w, roomW)
            h = min(h, roomH)
        }
        let x = leading ? fixedX - w : fixedX
        let y = top ? fixedY - h : fixedY
        return PhotoCropRect(x: x, y: y, width: w, height: h).sanitized
    }
}
