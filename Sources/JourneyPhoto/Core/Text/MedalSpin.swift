import Foundation

/// メダルの回り方（2026-12-22 owner「リアルすぎてちょっと気持ち悪い」「少し重い」「自然さが必要」）。
///
/// - 勝手に回り続けない。払うと回り、だんだん遅くなって、**表か裏の正面で静かに止まる**
/// - 止まり方は1つの式（臨界のばね）だけ。離した所から止まるまで速さが途切れず、**行きすぎて戻ることが無い**
/// - 止まったら `isResting` が立つ。画面はそこで描画の刻みを止める
///
/// サポーター証とトランクの動き（`SpinMotion`・`MedalCoinCoordinator` の `.card` と `.box`）は変えていない。
/// 画面に依らない計算だけなので、Linux の `swift test` で確かめる
struct MedalSpin: Equatable {

    /// 横の回り（ラジアン・0 が表の正面、π が裏の正面）と、縦の傾き
    private(set) var yaw: Double
    private(set) var pitch: Double = 0
    /// 横の回りの速さ（ラジアン/秒）
    private(set) var velocity: Double = 0
    private(set) var dragging = false
    /// 止まる先の正面。nil は指が触れている間だけ
    private(set) var goal: Double?
    /// 止まる先へ寄るばねの強さ（1/秒）
    private var stiffness = MedalSpin.settle

    /// 開いたときの向き。少し斜めから正面へ回って止まる（回せる物だと分かる）
    static let openingYaw = -0.9
    /// 指で傾けられる幅
    static let pitchLimit = 0.4
    /// 払いの速さの上限（ラジアン/秒）
    static let velocityLimit = 9.0
    /// 空気の抵抗だけで止まるとしたときの、速さの落ち方（1/秒）。止まる先を決めるのに使う
    static let friction = 1.5
    /// 正面へ寄るばねの強さ
    static let settle = 3.4
    /// 押して裏返すとき
    static let flipStiffness = 4.6
    /// これより速く払ったら、次の面まで送る（遅い払いは、いちばん近い面へ戻る）
    static let flick = 1.2
    /// 急に止めない: 残りの距離がこの割合（速さ ÷ 距離）より短ければ、その次の面で止める
    static let hardestBrake = 5.0

    init(yaw: Double = MedalSpin.openingYaw) {
        self.yaw = yaw
        goal = SpinMotion.nearestFace(yaw)
    }

    /// 止まっているか（描き直しも刻みも要らない）
    var isResting: Bool { !dragging && velocity == 0 && pitch == 0 && yaw == goal }

    mutating func grab() {
        dragging = true
        velocity = 0
        goal = nil
    }

    mutating func drag(dx: Double, dy: Double, width: Double) {
        guard dragging else { return }
        yaw += SpinMotion.yawDelta(dx: dx, width: width)
        pitch = min(Self.pitchLimit, max(-Self.pitchLimit, pitch + dy / max(1, width) * 1.1))
    }

    /// 指を離した。`vx` は指の速さ（pt/秒）。「視差効果を減らす」では惰性を付けず、近い面へ
    mutating func release(vx: Double, width: Double, reduceMotion: Bool) {
        dragging = false
        guard !reduceMotion else {
            velocity = 0
            goal = SpinMotion.nearestFace(yaw)
            return
        }
        let raw = SpinMotion.yawDelta(dx: vx, width: width)
        velocity = min(Self.velocityLimit, max(-Self.velocityLimit, raw))
        var target = SpinMotion.nearestFace(yaw + velocity / Self.friction)
        let direction: Double = velocity < 0 ? -1 : 1
        if abs(velocity) > Self.flick {
            while (target - yaw) * direction < abs(velocity) / Self.hardestBrake { target += direction * .pi }
        }
        goal = target
        stiffness = Self.stiffness(distance: target - yaw, velocity: velocity)
    }

    /// 裏返す（押したとき・読み上げの操作）。いまの向きから半周先の正面へ
    mutating func flip() {
        dragging = false
        velocity = 0
        goal = SpinMotion.flipTarget(from: goal ?? yaw)
        stiffness = Self.flipStiffness
    }

    /// ばねの強さ。**正面へ向かう速さ ÷ 残りの距離 を下回らせない**と、臨界のばねは行きすぎない。
    /// その2倍までなら、止まるまで一度も速くならない（回転の多い払いは、これで長く自然に減速する）
    static func stiffness(distance: Double, velocity: Double) -> Double {
        guard distance != 0 else { return settle }
        let pace = velocity / distance
        guard pace > 0 else { return settle }
        return max(pace, min(settle, max(2 * pace, 2.6)))
    }

    /// `dt` 秒進める。式を解いた形で進めるので、コマの間隔が変わっても同じ所で止まる
    mutating func step(_ dt: Double, reduceMotion: Bool) {
        guard dt > 0, !dragging, let goal else { return }
        if reduceMotion {
            yaw = goal
            velocity = 0
            pitch = 0
            return
        }
        let offset = yaw - goal, slope = velocity + stiffness * offset, fade = exp(-stiffness * dt)
        yaw = goal + (offset + slope * dt) * fade
        velocity = (velocity - stiffness * slope * dt) * fade
        pitch *= exp(-dt * 3.2)
        // 目に見えない差になったら、正面ちょうどに置いて止める
        if abs(yaw - goal) < 0.0012, abs(velocity) < 0.01 {
            yaw = goal
            velocity = 0
        }
        if abs(pitch) < 0.001 { pitch = 0 }
    }
}
