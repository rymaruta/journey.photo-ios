import Foundation

/// ガラスの球の中のカプセルの山（球は 260×260 の箱）。奥 14 個と手前 17 個は別々に積もり、
/// 円の重なりを解くだけの計算で転がる。SwiftUI を読まないので、値で試せる
struct TrunkCapsulePile: Equatable {

    struct Ball: Equatable {
        var x: Double, y: Double
        var vx = 0.0, vy = 0.0
        /// 色の半分の向き（度）。照りは回さない
        var turn: Double
        let back: Bool
        let color: Int
        let tilt: Double
        /// 下の穴へ抜けた
        var out = false
        fileprivate var touching = false
    }

    static let radius = 22.5
    static let backCount = 14
    /// 奥と手前が転がれる範囲（球の中心から）と、底
    static let reach = (back: 119.0, front: 127.0)
    static let floor = 246.0
    static let step = 1.0 / 120
    /// 上の半分と下の半分の色
    static let colors: [(top: UInt32, bottom: UInt32)] = [
        (0xC8352A, 0xF4F1EA), (0x1F4E8C, 0xF4F1EA), (0xE3B23C, 0xF4F1EA), (0x2E5D50, 0xF4F1EA),
        (0x6F5A8E, 0xF4F1EA), (0xC9A66B, 0xF4F1EA), (0x8C2F2B, 0xEFE3C8), (0x5B8FC9, 0xF4F1EA)]
    static let tilts = [0.34, 0.55, -0.38, 0.14, 0.66, 0.24, -0.2]

    /// 落ち着いた山の x、y、向き（奥から）。開くたびに積もらせず、ここから始める
    private static let rest = """
        50.8,185.2,4 84.4,215.1,162 128.6,223.5,280 173.0,216.4,281 225.1,146.1,244 35.4,111.1,205 66.9,143.1,122
        100.5,173.1,193 144.7,181.5,165 196.8,111.2,217 96.3,109.1,104 179.2,152.6,106 207.5,187.5,331 129.9,139.0,182
        50.0,197.3,52 86.6,223.5,335 131.6,223.5,209 211.6,195.3,121 231.5,154.9,244 29.2,157.4,230 74.1,156.3,82
        109.1,184.6,261 176.6,223.5,118 232.6,109.9,269 50.7,117.9,89 102.7,121.6,113 154.1,184.6,84 186.6,153.4,328
        187.6,108.4,125 139.7,96.0,202 143.3,140.9,179
        """

    private static let start: [Ball] = rest.split(whereSeparator: \.isWhitespace).enumerated().map { i, item in
        let v = item.split(separator: ",").compactMap { Double($0) }
        let back = i < backCount
        return Ball(x: v[0], y: v[1], turn: v[2], back: back, color: (i * 5 + (back ? 3 : 0)) % colors.count, tilt: tilts[i % tilts.count])
    }
    private(set) var balls = start
    /// 動いている（false なら時計を止めてよい）
    private(set) var moving = false
    private var calm = 0.0
    private var spare = 0.0
    private var beat = 0

    /// 0〜1 の決まった値（同じ玉と回なら同じ）
    private static func chance(_ a: Int, _ b: Int) -> Double {
        let v = sin(Double(a) * 127.1 + Double(b) * 311.7) * 43758.5453
        return v - v.rounded(.down)
    }

    private mutating func wake() {
        moving = true
        calm = 0
    }

    /// 目盛り1つぶん、底の羽根が押す（下ほど強く、上へ伝わる）
    mutating func stir(_ k: Double) {
        wake()
        beat += 1
        for i in balls.indices {
            let low = min(1, max(0, (balls[i].y - 90) / 140)), n = Self.chance(i, beat)
            balls[i].vx += (70 * low + 22) * k * (n > 0.32 ? 1 : -1) * (0.5 + n)
            balls[i].vy -= (50 + 95 * Self.chance(i + 7, beat) * low) * k
        }
    }

    /// 手前のいちばん下の真ん中の1つが穴へ抜ける。上は崩れて埋まる
    mutating func pullOut() {
        func depth(_ b: Ball) -> Double { b.y - abs(b.x - 130) * 0.8 }
        guard let i = balls.indices.filter({ !balls[$0].back && !balls[$0].out }).max(by: { depth(balls[$0]) < depth(balls[$1]) }) else { return }
        balls[i].out = true
        balls[i].vy = 60
        wake()
    }

    /// 抜けた1つを上から戻す
    mutating func refill() {
        for i in balls.indices where balls[i].out {
            balls[i] = Ball(x: 130, y: 70, turn: balls[i].turn, back: false, color: balls[i].color, tilt: balls[i].tilt)
            wake()
        }
    }

    /// 見えない間に止まる所まで進める
    mutating func settle() {
        for _ in 0..<600 where moving { tick() }
        stop()
    }

    /// 経った秒だけ進める（遅れても一度に進むのは 0.05 秒まで）
    mutating func advance(_ seconds: Double) {
        spare += min(0.05, max(0, seconds))
        while spare >= Self.step {
            spare -= Self.step
            if moving { tick() }
        }
    }

    private mutating func stop() {
        moving = false
        for i in balls.indices { balls[i].vx = 0; balls[i].vy = 0 }
    }

    private mutating func tick() {
        let h = Self.step, r = Self.radius, before = balls
        for i in balls.indices {
            balls[i].vy += 1000 * h
            balls[i].x += balls[i].vx * h
            balls[i].y += balls[i].vy * h
            balls[i].touching = false
        }
        for _ in 0..<7 {
            for a in balls.indices where !balls[a].out {
                for b in balls.indices.dropFirst(a + 1) where balls[b].back == balls[a].back && !balls[b].out {
                    let dx = balls[b].x - balls[a].x, dy = balls[b].y - balls[a].y
                    let d = max((dx * dx + dy * dy).squareRoot(), 0.001)
                    guard d < 2 * r else { continue }
                    let push = (2 * r - d) / 2 / d
                    balls[a].x -= dx * push; balls[a].y -= dy * push
                    balls[b].x += dx * push; balls[b].y += dy * push
                    balls[a].touching = true; balls[b].touching = true
                }
                let cx = balls[a].x - 130, cy = balls[a].y - 130
                let d = (cx * cx + cy * cy).squareRoot(), limit = (balls[a].back ? Self.reach.back : Self.reach.front) - r
                if d > limit {
                    balls[a].x = 130 + cx / d * limit; balls[a].y = 130 + cy / d * limit
                    balls[a].touching = true
                }
                if balls[a].y > Self.floor - r { balls[a].y = Self.floor - r; balls[a].touching = true }
            }
        }
        var fastest = 0.0
        for i in balls.indices {
            if balls[i].out, balls[i].y > 330 { balls[i].y = 330; balls[i].vy = 0; continue }
            let touching = balls[i].touching
            balls[i].vx = (balls[i].x - before[i].x) / h * (touching ? 0.965 : 0.999)
            balls[i].vy = (balls[i].y - before[i].y) / h * (touching ? 0.975 : 0.999)
            let speed = (balls[i].vx * balls[i].vx + balls[i].vy * balls[i].vy).squareRoot()
            if speed > 3 { balls[i].turn += balls[i].vx * h / r * 180 / .pi * (touching ? 1 : 0.5) }
            fastest = max(fastest, speed)
        }
        calm = fastest < 16 ? calm + h : 0
        if calm > 0.35 { stop() }
    }
}
