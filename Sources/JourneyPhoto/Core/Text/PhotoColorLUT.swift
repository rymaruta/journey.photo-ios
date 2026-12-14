import Foundation

/// 赤・緑・青のトーンカーブとカラーミキサーを、1枚の**色の表**（3D LUT）にまとめる（**純**・2026-12-14）。
/// 描く側は `CIColorCubeWithColorSpace` に渡す（`PhotoRecipePlan`）。
///
/// - 表の色空間は **Display P3（ガンマあり）**。iPhone の写真の鮮やかな色が 0…1 に収まり、
///   人の目に近い明るさの刻みで曲線と色の帯が効く（リニアのままだと暗い所の刻みが粗い）
/// - 並びは Core Image の決まり: **赤が一番速く変わり、次に緑、最後に青**。1つの色は RGBA の4つ（Float）
/// - 先に赤・緑・青の曲線、次にカラーミキサー（Lightroom と同じ順）
/// - 同じ曲線と同じミキサーの表は使い回す（つまみを動かすたびに作り直さない・`cache`）
enum PhotoColorLUT {

    /// 表の一辺の数。33 は Lightroom の書き出しの表と同じ細かさ（33³ ≒ 3.6 万色・約 575KB）
    static let dimension = 33
    /// 表の色空間（`CGColorSpace` の名前・`kCGColorSpaceDisplayP3`）
    static let colorSpaceName = "kCGColorSpaceDisplayP3"

    /// 色相をずらす幅（度）。±1 で ±30°（隣の帯まで届かない）
    static let hueShiftDegrees = 30.0
    /// 輝度の効き。±1 で明るさを ±50%（色の濃さに比例。灰色には効かない）
    static let luminanceAmount = 0.5

    /// 要るか（赤・緑・青の曲線かミキサーを変えてある）
    static func isNeeded(curves: PhotoCurves, mixer: PhotoColorMixer) -> Bool {
        curves.hasColorCurves || !mixer.isIdentity
    }

    private struct Key: Equatable {
        let curves: PhotoCurves
        let mixer: PhotoColorMixer
        let dimension: Int
    }

    /// 最後に作った表（同じ値なら作り直さない）
    private static let cache = Locked<(Key, Data)?>(nil)

    /// 表のバイト列（Float の RGBA）
    static func cubeData(curves: PhotoCurves, mixer: PhotoColorMixer, dimension: Int = dimension) -> Data {
        let key = Key(curves: curves, mixer: mixer, dimension: dimension)
        if let hit = cache.value, hit.0 == key { return hit.1 }
        let values = table(curves: curves, mixer: mixer, dimension: dimension)
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        cache.value = (key, data)
        return data
    }

    /// 表の中身（RGBA の Float を `dimension³ × 4` 個）
    static func table(curves: PhotoCurves, mixer: PhotoColorMixer, dimension n: Int = dimension) -> [Float] {
        var out = [Float](repeating: 1, count: n * n * n * 4)
        let step = 1 / Double(n - 1)
        // 曲線は軸ごとに先に引いておく（表の格子の上の値は n 通りしかない）
        let red = (0..<n).map { curvedChannel(Double($0) * step, curves.red) }
        let green = (0..<n).map { curvedChannel(Double($0) * step, curves.green) }
        let blue = (0..<n).map { curvedChannel(Double($0) * step, curves.blue) }
        let mixes = !mixer.isIdentity
        var i = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    var rgb = (red[r], green[g], blue[b])
                    if mixes { rgb = mix(rgb, mixer) }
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

    /// 色相 `hue`（度）に対する、各帯の重み。**隣り合う2つの帯の間をなめらかに分ける**
    /// （重みの和はいつも 1。帯の境目で色が跳ばない）
    static func bandWeights(hue: Double) -> [PhotoColorBand: Double] {
        let bands = PhotoColorBand.allCases
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        for (i, band) in bands.enumerated() {
            let next = bands[(i + 1) % bands.count]
            let start = band.hue
            let end = next.hue == 0 ? 360 : next.hue
            guard h >= start, h < end else { continue }
            let t = (h - start) / (end - start)
            let smooth = t * t * (3 - 2 * t)
            return [band: 1 - smooth, next: smooth]
        }
        return [bands[0]: 1]
    }

    /// 1つの色にミキサーを当てる（ガンマありの 0…1）
    static func mix(_ rgb: (Double, Double, Double), _ mixer: PhotoColorMixer) -> (Double, Double, Double) {
        var (h, s, v) = hsv(rgb)
        // 色の薄い所（灰色に近い）には弱く効かせる。灰色は色相が決まらない
        let chroma = min(1, s / 0.15)
        guard chroma > 0 else { return rgb }
        var hueShift = 0.0, satShift = 0.0, lumShift = 0.0
        for (band, weight) in bandWeights(hue: h) {
            let shift = mixer[band]
            hueShift += weight * shift.hue
            satShift += weight * shift.saturation
            lumShift += weight * shift.luminance
        }
        h += hueShift * hueShiftDegrees * chroma
        s = min(max(s * (1 + satShift * chroma), 0), 1)
        v = min(max(v * (1 + lumShift * luminanceAmount * s * chroma), 0), 1)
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
