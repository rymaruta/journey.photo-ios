import Foundation

/// 「白い所を選んで色を合わせる」の計算（**純**・2026-12-29）。押した所が灰色（赤、緑、青が同じ）になる
/// 色温度と色かぶりを探す。
///
/// **式を逆に解かず、本物のフィルターに掛けた色を見て探す**（`render`）。`CITemperatureAndTint` の中身は公開されておらず、
/// 自前の式で解くと、選んだ所に少し色が残る。どちらのつまみも効き方は一方向なので、真ん中から半分ずつ狭めれば届く
enum PhotoWhiteBalance {

    /// つまみと同じ −1…+1
    struct Answer: Equatable {
        var temperature: Double
        var tint: Double
    }

    typealias RGB = (red: Double, green: Double, blue: Double)

    /// 光の量で見て、これより暗い所は色が分からない。これより明るい所は、飛んで白くなっている
    static let darkest = 0.02
    static let brightest = 0.97

    /// `render` は、押した所の色に色温度と色かぶりを当てた色（光の量・sRGB の原色）を返す。
    /// 暗すぎる、飛んでいる、読めないときは nil。幅の端でも灰色にならない色は、いちばん近い端の値を返す
    static func solve(render: (Double, Double) -> RGB?) -> Answer? {
        guard let first = render(0, 0), isUsable(first) else { return nil }
        var answer = Answer(temperature: 0, tint: 0)
        var failed = false
        /// `value` が＋から−へ変わる所を探す（`value` は x が増えるほど減る）
        func zero(_ value: (Double) -> Double?) -> Double {
            var low = -1.0, high = 1.0
            guard let atLow = value(low), let atHigh = value(high) else {
                failed = true
                return 0
            }
            if atLow <= 0 { return low }
            if atHigh >= 0 { return high }
            for _ in 0..<8 {
                let middle = (low + high) / 2
                guard let v = value(middle) else {
                    failed = true
                    return 0
                }
                if v > 0 { low = middle } else { high = middle }
            }
            return (low + high) / 2
        }
        // 色温度（青と赤）と色かぶり（緑とほか）は少しだけ影響し合うので、交互に3回
        for _ in 0..<3 where !failed {
            answer.temperature = zero { t in render(t, answer.tint).map { log($0.blue / $0.red) } }
            answer.tint = zero { t in render(answer.temperature, t).map { log($0.green * $0.green / ($0.red * $0.blue)) } }
        }
        guard !failed else { return nil }
        return Answer(temperature: rounded(answer.temperature), tint: rounded(answer.tint))
    }

    static func isUsable(_ c: RGB) -> Bool {
        let values = [c.red, c.green, c.blue]
        guard values.allSatisfy({ $0.isFinite && $0 > 0 }) else { return false }
        return values.max() ?? 0 >= darkest && values.min() ?? 0 < brightest
    }

    /// つまみの刻み（1/100）
    private static func rounded(_ value: Double) -> Double {
        let v = (value * 100).rounded() / 100
        return v == 0 ? 0 : v
    }

    /// 写真の上の指の位置（枠の左上から・pt）が、写真のどこか（割合・左上が原点）。写真の外なら nil。
    /// `content` は枠に収めたときの写真の大きさ、`zoom` は拡大と移動
    static func fraction(at point: CGPoint, container: CGSize, content: CGSize, zoom: ZoomPan) -> CGPoint? {
        guard content.width > 0, content.height > 0 else { return nil }
        let x = (point.x - container.width / 2 - zoom.offset.width) / CGFloat(zoom.scale) / content.width + 0.5
        let y = (point.y - container.height / 2 - zoom.offset.height) / CGFloat(zoom.scale) / content.height + 0.5
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return CGPoint(x: x, y: y)
    }
}
