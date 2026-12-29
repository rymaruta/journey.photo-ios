import Foundation

/// 写真の空を見分ける計算（**純**・2026-12-29・くわしくの「範囲」）。公開された API が無いので、色、なめらかさ、境目から探す。
/// 写真は端末の外へ出さない。渡すのは縮めた絵の画素（`PhotoRenderer`）。
///
/// 1. 空らしい色（青、白から灰の雲、夕焼け）でなめらかな所を、写真の上の端から下へたどる。境目では止まる
/// 2. 端から端まで続く境目の下が、上より暗い（海、遠くの山）なら、そこから下は外す
/// 3. **自信が無ければ nil**（上の端に少ししか無い、狭い、白い壁や天井かもしれない）。間違った所を選ぶより、見つからなかったと言う
/// 4. 縁を写真の境目に合わせてなめらかにする（建物や枝の線に沿わせる）
enum PhotoSkyFinder {

    /// 渡す絵の長い辺（画素）。答えの絵も同じ大きさ
    static let sampleSize = PhotoMatte.longSide

    /// 空の濃さ（0…1・左上から）。`rgba` は隙間なく並んだ sRGB の RGBA
    static func find(rgba: [UInt8], width: Int, height: Int) -> [Float]? {
        guard width >= 32, height >= 32, rgba.count >= width * height * 4 else { return nil }
        let full = Picture(rgba: rgba, width: width, height: height)
        // 見分けるのは半分の大きさで（細かいざらつきに左右されず、速い）
        let small = full.halved()
        guard var sky = region(in: small) else { return nil }
        growToEdges(&sky, in: small)
        cutBelowHorizon(&sky, in: small)
        fillHoles(&sky, in: small)
        guard isSure(sky, in: small) else { return nil }
        return refined(sky, small: small, full: full)
    }

    // MARK: - 絵

    private struct Picture {
        let width: Int, height: Int
        var r: [Float], g: [Float], b: [Float]

        init(width: Int, height: Int) {
            (self.width, self.height) = (width, height)
            r = [Float](repeating: 0, count: width * height)
            g = r
            b = r
        }

        init(rgba: [UInt8], width: Int, height: Int) {
            self.init(width: width, height: height)
            for i in 0..<width * height {
                r[i] = Float(rgba[i * 4]) / 255
                g[i] = Float(rgba[i * 4 + 1]) / 255
                b[i] = Float(rgba[i * 4 + 2]) / 255
            }
        }

        func halved() -> Picture {
            var next = Picture(width: width / 2, height: height / 2)
            for y in 0..<next.height {
                for x in 0..<next.width {
                    let a = y * 2 * width + x * 2, i = y * next.width + x
                    next.r[i] = (r[a] + r[a + 1] + r[a + width] + r[a + width + 1]) / 4
                    next.g[i] = (g[a] + g[a + 1] + g[a + width] + g[a + width + 1]) / 4
                    next.b[i] = (b[a] + b[a + 1] + b[a + width] + b[a + width + 1]) / 4
                }
            }
            return next
        }

        func luma(_ i: Int) -> Float { 0.3 * r[i] + 0.59 * g[i] + 0.11 * b[i] }
        /// 2つの画素の色の差（いちばん大きい色）
        func step(_ i: Int, _ j: Int) -> Float { max(abs(r[i] - r[j]), abs(g[i] - g[j]), abs(b[i] - b[j])) }
    }

    /// 空らしい色か。`warm` は、上の端が夕焼けの色のとき（ふだんは、日の当たった壁や塔を空と見ない）
    private static func looksLikeSky(_ p: Picture, _ i: Int, warm: Bool) -> Bool {
        let r = p.r[i], g = p.g[i], b = p.b[i], light = p.luma(i)
        let high = max(r, g, b), spread = high - min(r, g, b)
        guard light > 0.16 else { return false }
        // 青空
        if b >= g * 0.98, b > r * 1.04 { return true }
        // 雲と曇り空（暖かい白い壁は少し黄色く、かすんだ山は少し緑なので外れる）
        if spread < 0.12, light > 0.42, b >= r * 0.95, g <= max(r, b) + 0.015 { return true }
        return warm && isSunset(p, i)
    }

    /// 夕焼けの色（赤から黄、桃色）。明るいものだけ
    private static func isSunset(_ p: Picture, _ i: Int) -> Bool {
        let r = p.r[i], g = p.g[i], b = p.b[i]
        return p.luma(i) > 0.45 && r >= g && r > 0.65 && g > b * 0.75 && b > 0.2 && r > b * 1.05
    }

    // MARK: - たどる

    private static func region(in p: Picture) -> [Bool]? {
        let w = p.width, h = p.height, count = w * h
        // 境目の強さと、その周りの平均（なめらかさ）
        var edges = [Float](repeating: 0, count: count)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                if x + 1 < w { edges[i] = p.step(i, i + 1) }
                if y + 1 < h { edges[i] = max(edges[i], p.step(i, i + w)) }
            }
        }
        let rough = boxMean(edges, width: w, height: h, radius: 3)
        // 上の端のなめらかな所の3割が夕焼けの色なら、夕焼けの空と見る
        let warm = (0..<w).filter { rough[w + $0] < 0.05 && isSunset(p, w + $0) }.count > w * 3 / 10
        var open = [Bool](repeating: false, count: count)
        for i in 0..<count { open[i] = rough[i] < 0.07 && looksLikeSky(p, i, warm: warm) }
        var sky = [Bool](repeating: false, count: count)
        var queue: [Int] = []
        for y in 0..<max(2, h / 32) {
            for x in 0..<w where open[y * w + x] && !sky[y * w + x] {
                sky[y * w + x] = true
                queue.append(y * w + x)
            }
        }
        guard queue.count > w / 4 else { return nil }
        var head = 0
        while head < queue.count {
            let i = queue[head]
            head += 1
            let x = i % w, y = i / w
            func visit(_ j: Int) {
                guard !sky[j], open[j], p.step(i, j) < 0.09 else { return }
                sky[j] = true
                queue.append(j)
            }
            if x > 0 { visit(i - 1) }
            if x + 1 < w { visit(i + 1) }
            if y > 0 { visit(i - w) }
            if y + 1 < h { visit(i + w) }
        }
        return sky
    }

    /// なめらかさで見ると、建物や枝のすぐ脇が空から外れる。周りの空と色が同じ所を縁まで足す
    private static func growToEdges(_ sky: inout [Bool], in p: Picture) {
        let w = p.width, h = p.height, count = w * h
        func mean(_ value: (Int) -> Float) -> [Float] {
            boxMean((0..<count).map { sky[$0] ? value($0) : 0 }, width: w, height: h, radius: 8)
        }
        let weight = mean { _ in 1 }, r = mean { p.r[$0] }, g = mean { p.g[$0] }, b = mean { p.b[$0] }
        for _ in 0..<6 {
            var added: [Int] = []
            for y in 0..<h {
                for x in 0..<w {
                    let i = y * w + x
                    guard !sky[i], weight[i] > 0.02 else { continue }
                    let touches = (x > 0 && sky[i - 1]) || (x + 1 < w && sky[i + 1]) || (y > 0 && sky[i - w]) || (y + 1 < h && sky[i + w])
                    guard touches, abs(p.r[i] - r[i] / weight[i]) < 0.09, abs(p.g[i] - g[i] / weight[i]) < 0.09,
                          abs(p.b[i] - b[i] / weight[i]) < 0.09 else { continue }
                    added.append(i)
                }
            }
            guard !added.isEmpty else { return }
            for i in added { sky[i] = true }
        }
    }

    /// 横に長く続き、下の方が暗い境目（水平線、遠い山の線）があれば、そこから下を外す
    private static func cutBelowHorizon(_ sky: inout [Bool], in p: Picture) {
        let w = p.width, h = p.height, gap = 3
        var best: (score: Float, slope: Float, row: Int)?
        for slopeStep in -6...6 {
            let slope = Float(slopeStep) * 0.02
            for row in stride(from: h / 8, to: h - gap - 1, by: 1) {
                var members = 0, darker = 0
                var total: Float = 0
                for x in stride(from: 0, to: w, by: 2) {
                    let y = row + Int((slope * Float(x - w / 2)).rounded())
                    guard y >= gap, y + gap < h else { continue }
                    let above = (y - gap) * w + x, below = (y + gap) * w + x
                    guard sky[above], sky[below] else { continue }
                    members += 1
                    let drop = p.luma(above) - p.luma(below)
                    total += drop
                    if drop > 0.015 { darker += 1 }
                }
                guard members > w / 6, Float(darker) > Float(members) * 0.8 else { continue }
                let mean = total / Float(members)
                if mean > 0.035, mean > best?.score ?? 0 { best = (mean, slope, row) }
            }
        }
        guard let best else { return }
        for x in 0..<w {
            let line = best.row + Int((best.slope * Float(x - w / 2)).rounded())
            for y in max(0, line)..<max(h, line) where y < h { sky[y * w + x] = false }
        }
    }

    /// 空に囲まれた穴のうち、小さい物（月、鳥）と、雲の色の物を埋める。ほかの大きい穴（枝の間の葉など）は残す
    private static func fillHoles(_ sky: inout [Bool], in p: Picture) {
        let w = p.width, h = p.height
        var seen = sky
        let limit = w * h / 400
        for start in 0..<w * h where !seen[start] {
            var patch = [start], head = 0, touchesSide = false
            seen[start] = true
            while head < patch.count {
                let i = patch[head], x = i % w, y = i / w
                head += 1
                if x == 0 || y == 0 || x == w - 1 || y == h - 1 { touchesSide = true }
                for j in [x > 0 ? i - 1 : i, x + 1 < w ? i + 1 : i, y > 0 ? i - w : i, y + 1 < h ? i + w : i] where !seen[j] {
                    seen[j] = true
                    patch.append(j)
                }
            }
            guard !touchesSide else { continue }
            let isCloud = patch.filter { looksLikeSky(p, $0, warm: false) }.count > patch.count * 4 / 5
            if patch.count <= limit || isCloud { for i in patch { sky[i] = true } }
        }
    }

    // MARK: - 自信

    private static func isSure(_ sky: [Bool], in p: Picture) -> Bool {
        let w = p.width, h = p.height
        var inside: Float = 0, blue: Float = 0, insideCount = 0
        var outside: Float = 0, outsideCount = 0
        for i in 0..<w * h {
            if sky[i] {
                inside += p.luma(i)
                insideCount += 1
                if p.b[i] > p.r[i] * 1.08 { blue += 1 }
            } else {
                outside += p.luma(i)
                outsideCount += 1
            }
        }
        let share = Float(insideCount) / Float(w * h)
        guard share > 0.03, share < 0.97 else { return false }
        let top = (0..<w).filter { sky[w + $0] }.count
        guard top > w * 3 / 10 else { return false }
        inside /= Float(insideCount)
        outside /= Float(max(outsideCount, 1))
        // 色の無い空は、白い壁や天井と見分けにくい。ほかよりずっと明るく、上の端の大半を占めるときだけ
        if blue / Float(insideCount) < 0.25 {
            return inside > 0.55 && inside - outside > 0.15 && top > w / 2
        }
        return true
    }

    // MARK: - 縁

    /// 半分の大きさで見分けた所を元の大きさに戻し、縁を写真の明るさの境目に沿わせる（誘導フィルター）
    private static func refined(_ sky: [Bool], small: Picture, full: Picture) -> [Float] {
        let w = full.width, h = full.height, count = w * h
        var guide = [Float](repeating: 0, count: count), mask = guide
        for y in 0..<h {
            let sy = min(y / 2, small.height - 1)
            for x in 0..<w {
                let i = y * w + x
                guide[i] = 0.25 * full.r[i] + 0.35 * full.g[i] + 0.4 * full.b[i]
                mask[i] = sky[sy * small.width + min(x / 2, small.width - 1)] ? 1 : 0
            }
        }
        let radius = max(3, max(w, h) / 90)
        func mean(_ values: [Float]) -> [Float] { boxMean(values, width: w, height: h, radius: radius) }
        let meanGuide = mean(guide), meanMask = mean(mask)
        var product = guide, square = guide
        for i in 0..<count {
            product[i] = guide[i] * mask[i]
            square[i] = guide[i] * guide[i]
        }
        let meanProduct = mean(product), meanSquare = mean(square)
        var slope = guide, base = guide
        for i in 0..<count {
            let variance = meanSquare[i] - meanGuide[i] * meanGuide[i]
            slope[i] = (meanProduct[i] - meanGuide[i] * meanMask[i]) / (variance + 0.0006)
            base[i] = meanMask[i] - slope[i] * meanGuide[i]
        }
        slope = mean(slope)
        base = mean(base)
        for i in 0..<count {
            // はっきりした側へ寄せる（空の中と地面の中に薄い濁りを残さない）
            mask[i] = min(max((slope[i] * guide[i] + base[i] - 0.15) / 0.7, 0), 1)
        }
        return mask
    }

    /// 周り（`radius`）の平均。端では、ある分だけで平均する
    private static func boxMean(_ values: [Float], width w: Int, height h: Int, radius: Int) -> [Float] {
        func pass(_ source: [Float], lines: Int, length: Int, across: Int, along: Int) -> [Float] {
            var output = source
            for line in 0..<lines {
                var sum: Float = 0, count = 0
                let start = line * across
                for k in 0..<min(radius, length) {
                    sum += source[start + k * along]
                    count += 1
                }
                for k in 0..<length {
                    if k + radius < length {
                        sum += source[start + (k + radius) * along]
                        count += 1
                    }
                    if k - radius - 1 >= 0 {
                        sum -= source[start + (k - radius - 1) * along]
                        count -= 1
                    }
                    output[start + k * along] = sum / Float(count)
                }
            }
            return output
        }
        let rows = pass(values, lines: h, length: w, across: w, along: 1)
        return pass(rows, lines: w, length: h, across: 1, along: w)
    }
}
