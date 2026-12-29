import Foundation

/// 赤・緑・青のトーンカーブ、カラーミキサー、影と光の色を、1枚の**色の表**（3D LUT）にまとめる（**純**・2026-12-14）。
/// 描く側は `CIColorCubeWithColorSpace` に渡す（`PhotoRecipePlan`）。
///
/// - 表の色空間は **Display P3（ガンマあり）**。iPhone の写真の鮮やかな色が 0…1 に収まり、
///   人の目に近い明るさの刻みで曲線と色の帯が効く（リニアのままだと暗い所の刻みが粗い）
/// - 並びは Core Image の決まり: **赤が一番速く変わり、次に緑、最後に青**。1つの色は RGBA の4つ（Float）
/// - 先に赤・緑・青の曲線、次にカラーミキサー、最後に影と光の色（Lightroom と同じ順）
/// - 同じ中身の表は使い回す（つまみを動かすたびに作り直さない・`cache`）。
///   数枚ぶん持つ（2026-12-29）: フィルムにも色ごとのずらしが入ったので、見本の列を描いている間に、
///   編集中の写真の表が押し出されて作り直しになっていた
enum PhotoColorLUT {

    /// 表の一辺の数。33 は Lightroom の書き出しの表と同じ細かさ（33³ ≒ 3.6 万色・約 575KB）
    static let dimension = 33
    /// 表の色空間（`CGColorSpace` の名前・`kCGColorSpaceDisplayP3`）
    static let colorSpaceName = "kCGColorSpaceDisplayP3"

    /// 色相をずらす幅（度）。±1 で ±30°（隣の帯まで届かない）
    static let hueShiftDegrees = 30.0
    /// 輝度の効き。±1 で明るさを ±50%（色の濃さに比例。灰色には効かない）
    static let luminanceAmount = 0.5

    /// 要るか（赤・緑・青の曲線、ミキサー、影と光の色のどれかを変えてある）
    static func isNeeded(curves: PhotoCurves, mixer: PhotoColorMixer, grading: PhotoColorGrading = .identity) -> Bool {
        curves.hasColorCurves || !mixer.isIdentity || !grading.isIdentity
    }

    private struct Key: Equatable {
        let curves: PhotoCurves
        let mixer: PhotoColorMixer
        let grading: PhotoColorGrading
        let dimension: Int
    }

    /// 新しい順の表。1枚 約575KB なので、`cacheLimit` 枚で 約3.4MB
    private static let cache = Locked<[(key: Key, data: Data)]>([])
    static let cacheLimit = 6

    /// 表のバイト列（Float の RGBA）
    static func cubeData(curves: PhotoCurves, mixer: PhotoColorMixer, grading: PhotoColorGrading = .identity,
                         dimension: Int = dimension) -> Data {
        let key = Key(curves: curves, mixer: mixer, grading: grading, dimension: dimension)
        let hit = cache.withLock { entries -> Data? in
            guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
            let entry = entries.remove(at: index)
            entries.insert(entry, at: 0)
            return entry.data
        }
        if let hit { return hit }
        let values = table(curves: curves, mixer: mixer, grading: grading, dimension: dimension)
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        cache.withLock { entries in
            entries.removeAll { $0.key == key }
            entries.insert((key, data), at: 0)
            if entries.count > cacheLimit { entries.removeLast(entries.count - cacheLimit) }
        }
        return data
    }

    /// 表の中身（RGBA の Float を `dimension³ × 4` 個）
    static func table(curves: PhotoCurves, mixer: PhotoColorMixer, grading: PhotoColorGrading = .identity,
                      dimension n: Int = dimension) -> [Float] {
        var out = [Float](repeating: 1, count: n * n * n * 4)
        let step = 1 / Double(n - 1)
        // 曲線は軸ごとに先に引いておく（表の格子の上の値は n 通りしかない）
        let red = (0..<n).map { curvedChannel(Double($0) * step, curves.red) }
        let green = (0..<n).map { curvedChannel(Double($0) * step, curves.green) }
        let blue = (0..<n).map { curvedChannel(Double($0) * step, curves.blue) }
        let mixes = !mixer.isIdentity
        let shifts = bandShifts(mixer)
        let painter = grading.isIdentity ? nil : PhotoColorGrading.Painter(grading)
        var i = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    var rgb = (red[r], green[g], blue[b])
                    if mixes { rgb = mix(rgb, shifts) }
                    if let painter { rgb = painter.paint(rgb) }
                    out[i] = Float(rgb.0)
                    out[i + 1] = Float(rgb.1)
                    out[i + 2] = Float(rgb.2)
                    i += 4
                }
            }
        }
        return out
    }

    private static func curvedChannel(_ x: Double, _ curve: PhotoToneCurve) -> Double {
        curve.isIdentity ? x : evaluate(curve, at: x)
    }

    // MARK: - 曲線

    /// 曲線の値（単調な3次の補間・Fritsch–Carlson）。点の間で**行き過ぎない**ので、
    /// 右上がりの点なら右上がりのまま（階調が反転しない）。`CIToneCurve` のスプラインに近い形
    static func evaluate(_ curve: PhotoToneCurve, at x: Double) -> Double {
        let xs = PhotoToneCurve.xs, ys = curve.ys
        let n = xs.count
        guard x > xs[0] else { return ys[0] }
        guard x < xs[n - 1] else { return ys[n - 1] }
        // 区間ごとの傾き
        var delta = [Double](repeating: 0, count: n - 1)
        for k in 0..<(n - 1) { delta[k] = (ys[k + 1] - ys[k]) / (xs[k + 1] - xs[k]) }
        // 点の接線
        var m = [Double](repeating: 0, count: n)
        m[0] = delta[0]
        m[n - 1] = delta[n - 2]
        for k in 1..<(n - 1) {
            m[k] = delta[k - 1] * delta[k] <= 0 ? 0 : (delta[k - 1] + delta[k]) / 2
        }
        for k in 0..<(n - 1) where delta[k] == 0 {
            m[k] = 0
            m[k + 1] = 0
        }
        for k in 0..<(n - 1) where delta[k] != 0 {
            let a = m[k] / delta[k], b = m[k + 1] / delta[k]
            let s = a * a + b * b
            if s > 9 {
                let t = 3 / s.squareRoot()
                m[k] = t * a * delta[k]
                m[k + 1] = t * b * delta[k]
            }
        }
        var k = 0
        while k < n - 2 && x > xs[k + 1] { k += 1 }
        let h = xs[k + 1] - xs[k]
        let t = (x - xs[k]) / h
        let t2 = t * t, t3 = t2 * t
        let y = (2 * t3 - 3 * t2 + 1) * ys[k] + (t3 - 2 * t2 + t) * h * m[k]
            + (-2 * t3 + 3 * t2) * ys[k + 1] + (t3 - t2) * h * m[k + 1]
        return min(max(y, 0), 1)
    }

    // MARK: - カラーミキサー

    /// 帯の順（`PhotoColorBand.allCases`）に並べたずらし。表の 3.6 万色ぶん、辞書を引かずに済ませる
    private static func bandShifts(_ mixer: PhotoColorMixer) -> [PhotoColorShift] {
        PhotoColorBand.allCases.map { mixer[$0] }
    }

    private static let bandHues = PhotoColorBand.allCases.map(\.hue)

    /// 色相 `hue`（度）が、どの帯と次の帯の間のどこにあるか。`next` は次の帯の重み（この帯の重みは 1 − `next`）。
    /// **隣り合う2つの帯の間をなめらかに分ける**（重みの和はいつも 1。帯の境目で色が跳ばない）
    private static func bandPosition(hue: Double) -> (band: Int, next: Double) {
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let band = bandHues.lastIndex { $0 <= h } ?? 0
        let end = band + 1 < bandHues.count ? bandHues[band + 1] : 360
        let t = (h - bandHues[band]) / (end - bandHues[band])
        return (band, t * t * (3 - 2 * t))
    }

    /// 1つの色にミキサーを当てる（ガンマありの 0…1）
    static func mix(_ rgb: (Double, Double, Double), _ mixer: PhotoColorMixer) -> (Double, Double, Double) {
        mix(rgb, bandShifts(mixer))
    }

    private static func mix(_ rgb: (Double, Double, Double), _ shifts: [PhotoColorShift]) -> (Double, Double, Double) {
        var (h, s, v) = hsv(rgb)
        // 色の薄い所（灰色に近い）には弱く効かせる。灰色は色相が決まらない
        let chroma = min(1, s / 0.15)
        guard chroma > 0 else { return rgb }
        let position = bandPosition(hue: h)
        let here = shifts[position.band], after = shifts[(position.band + 1) % shifts.count]
        func blend(_ path: KeyPath<PhotoColorShift, Double>) -> Double {
            here[keyPath: path] * (1 - position.next) + after[keyPath: path] * position.next
        }
        h += blend(\.hue) * hueShiftDegrees * chroma
        s = min(max(s * (1 + blend(\.saturation) * chroma), 0), 1)
        v = min(max(v * (1 + blend(\.luminance) * luminanceAmount * s * chroma), 0), 1)
        return rgbFromHSV(h, s, v)
    }

    /// RGB → 色相（度）・彩度・明度（HSV・どれも 0…1。色相だけ度）
    static func hsv(_ rgb: (Double, Double, Double)) -> (Double, Double, Double) {
        let (r, g, b) = rgb
        let maxV = max(r, g, b), minV = min(r, g, b)
        let d = maxV - minV
        var h = 0.0
        if d > 0 {
            if maxV == r {
                h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6)
            } else if maxV == g {
                h = 60 * ((b - r) / d + 2)
            } else {
                h = 60 * ((r - g) / d + 4)
            }
        }
        if h < 0 { h += 360 }
        let s = maxV > 0 ? d / maxV : 0
        return (h, s, maxV)
    }

    static func rgbFromHSV(_ hue: Double, _ s: Double, _ v: Double) -> (Double, Double, Double) {
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let c = v * s
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let (r, g, b): (Double, Double, Double)
        switch h {
        case ..<1: (r, g, b) = (c, x, 0)
        case ..<2: (r, g, b) = (x, c, 0)
        case ..<3: (r, g, b) = (0, c, x)
        case ..<4: (r, g, b) = (0, x, c)
        case ..<5: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return (r + m, g + m, b + m)
    }
}
