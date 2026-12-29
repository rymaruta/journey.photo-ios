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
        a.luma == b.luma && a.meanSaturation == b.meanSaturation && a.neutralShare == b.neutralShare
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

    /// グラフの柱の高さ（0…1・左が暗い）。**両端の柱は高さの基準にしない**——真っ黒と真っ白に画素が集まる
    /// 写真で、ほかの柱が全部つぶれて見えなくなる（両端は 1 で頭打ち）
    func columns(_ number: Int = 48) -> [Double] {
        guard number > 0 else { return [] }
        var sums = [Double](repeating: 0, count: number)
        for (level, n) in luma.enumerated() { sums[min(number - 1, level * number / 256)] += Double(n) }
        let inner = number > 2 ? sums[1..<(number - 1)].max() ?? 0 : 0
        guard let top = inner > 0 ? inner : sums.max(), top > 0 else { return sums }
        return sums.map { min(1, $0 / top) }
    }
}
