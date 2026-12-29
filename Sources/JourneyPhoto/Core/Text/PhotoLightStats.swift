import Foundation

/// 写真の明るさと色の分布（**純**・2026-12-29）。「くわしく」の上のバーの小さなグラフと、
/// 「おまかせ」（`PhotoAutoLook`）が同じ数え方を使う。
///
/// 渡すのは縮めた絵の画素（sRGB の RGBA・8bit）。画素を取り出すのは `PhotoRenderer.lightStats`
struct PhotoLightStats: Equatable {

    /// 縮める先の長い辺。分布の形を見るだけなのでこれで足りる
    static let sampleSize = 256

    /// 明るさ（0…255）ごとの画素の数
    private(set) var luma = [Int](repeating: 0, count: 256)
    /// 赤、緑、青それぞれの値（0…255）ごとの画素の数
    private(set) var red = [Int](repeating: 0, count: 256)
    private(set) var green = [Int](repeating: 0, count: 256)
    private(set) var blue = [Int](repeating: 0, count: 256)
    /// 白く飛んだ所と黒くつぶれた所の画素の数（`PhotoClipMarks`）
    private(set) var blown = 0
    private(set) var crushed = 0
    private(set) var count = 0
    /// 色の濃さ（HSV の彩度）の平均
    private(set) var meanSaturation = 0.0
    /// 灰色に近い画素（色かぶりを測る相手）の割合と、その赤・緑・青の平均（0…1）
    private(set) var neutralShare = 0.0
    private(set) var neutral = (red: 0.0, green: 0.0, blue: 0.0)
    /// 濃い暖色（夕焼け、紅葉）と濃い寒色（青い時間、海）の画素の割合
    private(set) var warmShare = 0.0
    private(set) var coolShare = 0.0

    static func == (a: PhotoLightStats, b: PhotoLightStats) -> Bool {
        a.luma == b.luma && a.red == b.red && a.green == b.green && a.blue == b.blue
            && a.blown == b.blown && a.crushed == b.crushed && a.meanSaturation == b.meanSaturation && a.neutralShare == b.neutralShare
            && a.neutral == b.neutral && a.warmShare == b.warmShare && a.coolShare == b.coolShare
    }

    /// `rgba` は隙間なく並んだ RGBA。ほぼ透明の画素は数えない（`DominantColor.alphaFloor`）。
    /// 数えられる画素が無ければ nil
    init?(rgba: [UInt8]) {
        var saturation = 0.0, neutrals = 0, warm = 0, cool = 0
        var sum = (red: 0.0, green: 0.0, blue: 0.0)
        var i = 0
        while i + 3 < rgba.count {
            defer { i += 4 }
            guard rgba[i + 3] >= DominantColor.alphaFloor else { continue }
            let r = Double(rgba[i]) / 255, g = Double(rgba[i + 1]) / 255, b = Double(rgba[i + 2]) / 255
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            luma[min(255, Int((y * 255).rounded()))] += 1
            red[Int(rgba[i])] += 1
            green[Int(rgba[i + 1])] += 1
            blue[Int(rgba[i + 2])] += 1
            switch PhotoClipMarks.mark(rgba[i], rgba[i + 1], rgba[i + 2]) {
            case .blown?: blown += 1
            case .crushed?: crushed += 1
            case nil: break
            }
            count += 1
            let high = max(r, g, b)
            let s = high > 0 ? (high - min(r, g, b)) / high : 0
            saturation += s
            if s < 0.25, y > 0.2, y < 0.95 {
                neutrals += 1
                sum = (sum.red + r, sum.green + g, sum.blue + b)
            } else if s > 0.35, y > 0.05 {
                if r > b { warm += 1 } else if b > r { cool += 1 }
            }
        }
        guard count > 0 else { return nil }
        let n = Double(count)
        meanSaturation = saturation / n
        neutralShare = Double(neutrals) / n
        if neutrals > 0 {
            let m = Double(neutrals)
            neutral = (sum.red / m, sum.green / m, sum.blue / m)
        }
        warmShare = Double(warm) / n
        coolShare = Double(cool) / n
    }

    /// 暗いほうから `share`（0…1）の所にある明るさ（0…1）
    func percentile(_ share: Double) -> Double {
        let target = min(max(share, 0), 1) * Double(count)
        var seen = 0
        for (level, n) in luma.enumerated() {
            seen += n
            if Double(seen) >= target, seen > 0 { return Double(level) / 255 }
        }
        return 1
    }

    /// 明るさが `level`（0…1）より暗い画素の割合
    func share(below level: Double) -> Double {
        let end = min(max(Int((level * 255).rounded()), 0), 256)
        return Double(luma[..<end].reduce(0, +)) / Double(count)
    }

    /// 白く飛んだ画素の割合
    var clippedShare: Double { Double(luma[252...].reduce(0, +)) / Double(count) }

    /// グラフ（赤、緑、青を重ねて見せる）。3つとも同じ基準で高さをそろえる。
    /// **両端の柱は高さの基準にしない**——真っ黒と真っ白に画素が集まる写真で、ほかの柱が全部つぶれて見えなくなる
    /// （両端は 1 で頭打ち）
    func graph(columns number: Int = 48) -> PhotoLightGraph {
        func sums(_ counts: [Int]) -> [Double] {
            var out = [Double](repeating: 0, count: max(number, 1))
            for (level, n) in counts.enumerated() { out[min(out.count - 1, level * out.count / 256)] += Double(n) }
            return out
        }
        let all = [red, green, blue].map(sums)
        let inner = number > 2 ? all.flatMap { $0[1..<(number - 1)] }.max() ?? 0 : 0
        let top = max(inner > 0 ? inner : all.joined().max() ?? 0, 1)
        let heights = all.map { $0.map { min(1, $0 / top) } }
        return PhotoLightGraph(red: heights[0], green: heights[1], blue: heights[2],
                               blownShare: Double(blown) / Double(count), crushedShare: Double(crushed) / Double(count))
    }
}

/// 上のバーの光の分布に出すもの。柱の高さは 0…1 で、左が暗い所
struct PhotoLightGraph: Equatable, Sendable {
    var red: [Double]
    var green: [Double]
    var blue: [Double]
    /// 白く飛んだ所と黒くつぶれた所の割合（読み上げに使う）
    var blownShare: Double
    var crushedShare: Double

    /// 読み上げ。少しでもあれば「1%未満」と言い、無いのと区別する
    var spoken: String {
        func percent(_ share: Double) -> String {
            guard share > 0 else { return L("なし", "none") }
            return share < 0.01 ? L("1%未満", "under 1%") : "\(Int((share * 100).rounded()))%"
        }
        return L("白く飛んだ所 \(percent(blownShare))、黒くつぶれた所 \(percent(crushedShare))",
                 "Blown highlights \(percent(blownShare)), crushed shadows \(percent(crushedShare))")
    }
}
