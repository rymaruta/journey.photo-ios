import Foundation

// 羅針盤の硬貨とカプセルの機械の動き（札 #716・2026-11-23 owner 採用の案の頁の「詳しく」の時間と曲線）。
// 動きは「経った秒 → 位置・向き・透明度」の純粋な関数にして、画面は `TimelineView` で読むだけにする
// （SwiftUI を読まない層なので Linux でテストできる。動かすのは位置、向き、透明度、大きさだけで、影とぼかしは動かさない）。

/// CSS の `cubic-bezier(x1, y1, x2, y2)` と同じ曲線（案の頁の曲線をそのまま写す）
struct TrunkBezier: Equatable {
    let x1: Double, y1: Double, x2: Double, y2: Double

    init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        self.x1 = x1; self.y1 = y1; self.x2 = x2; self.y2 = y2
    }

    static let linear = TrunkBezier(0, 0, 1, 1)
    static let ease = TrunkBezier(0.25, 0.1, 0.25, 1)
    static let easeOut = TrunkBezier(0, 0, 0.58, 1)
    static let easeIn = TrunkBezier(0.42, 0, 1, 1)
    static let easeInOut = TrunkBezier(0.42, 0, 0.58, 1)

    private static func coord(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
    }

    /// 進み x（0〜1）での値。行き過ぎる曲線（y が 1 を越える）もそのまま返す
    func value(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        // x(t) = x を二分法で解く（単調なので 30 回で十分）
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<30 {
            t = (lo + hi) / 2
            if Self.coord(t, x1, x2) < x { lo = t } else { hi = t }
        }
        return Self.coord(t, y1, y2)
    }
}

/// キーフレーム（CSS の `@keyframes` と同じく、区間ごとに曲線をかける）
struct TrunkKeyframes: Equatable {
    struct Key: Equatable {
        /// 0〜1 の位置
        let at: Double
        let value: Double
        /// この位置から次の位置までの曲線
        var curve: TrunkBezier = .ease
    }

    let keys: [Key]

    init(_ keys: [Key]) { self.keys = keys.sorted { $0.at < $1.at } }

    /// 同じ曲線を区間ごとにかける
    init(_ pairs: [(Double, Double)], curve: TrunkBezier) {
        self.init(pairs.map { Key(at: $0.0, value: $0.1, curve: curve) })
    }

    /// 進み p（0〜1）での値
    func value(_ p: Double) -> Double {
        guard let first = keys.first, let last = keys.last else { return 0 }
        if p <= first.at { return first.value }
        if p >= last.at { return last.value }
        for i in 0..<(keys.count - 1) where p <= keys[i + 1].at {
            let a = keys[i], b = keys[i + 1]
            let span = b.at - a.at
            guard span > 0 else { return b.value }
            return a.value + (b.value - a.value) * a.curve.value((p - a.at) / span)
        }
        return last.value
    }
}

/// 動きの時間と曲線（案の頁の値）
enum TrunkMotion {

    // MARK: 羅針盤の針（手に取ったとき・もらったとき）

    /// 針が揺れて北で止まる（1.15 秒・-38、22、-12、6、-2、0 度・cubic-bezier(.2,.7,.3,1)）
    static let needleSeconds = 1.15
    static let needle = TrunkKeyframes([(0, -38), (0.2, 22), (0.4, -12), (0.6, 6), (0.8, -2), (1, 0)],
                                       curve: TrunkBezier(0.2, 0.7, 0.3, 1))

    static func needleAngle(elapsed: Double) -> Double {
        needle.value(elapsed / needleSeconds)
    }

    /// 縁の光（24 本の弧を 0.04 秒ずつ遅らせて点ける・1本 0.95 秒。18% で 0.9、70% で 0）
    static let rimLightSeconds = 0.95
    static let rimLightDelay = 0.04
    static let rimLight = TrunkKeyframes([(0, 0), (0.18, 0.9), (0.7, 0), (1, 0)], curve: .easeOut)

    static func rimLightOpacity(arc i: Int, elapsed: Double) -> Double {
        let t = elapsed - Double(i) * rimLightDelay
        guard t > 0 else { return 0 }
        return rimLight.value(t / rimLightSeconds)
    }

    /// 針と縁の光が終わるまで（24 本目の弧が消えるまで）
    static var pickUpSeconds: Double { max(needleSeconds, 23 * rimLightDelay + rimLightSeconds) }

    /// 大きい絵の傾く光沢（7 秒で左右に・rotateY ±24°、rotateX 6 → -4）
    static let tiltSeconds = 7.0

    // MARK: 硬貨をもらう（届いた画面の札・案「投稿して硬貨をもらう瞬間」）

    /// ラベルが貼りついてから硬貨が落ち始めるまで
    static let coinAfterLabel = 0.25
    /// 硬貨が札に落ちる長さ
    static let coinFallSeconds = 0.62
    /// 落ちる硬貨の描く大きさ（札の 14pt へ 0.35 倍で縮む）
    static let coinFallSize = 40.0
    static let coinFallY = TrunkKeyframes([(0, -170), (0.78, 4), (1, 0)], curve: TrunkBezier(0.35, 0, 0.3, 1))
    static let coinFallScale = TrunkKeyframes([(0, 1), (0.78, 0.38), (1, 0.35)], curve: TrunkBezier(0.35, 0, 0.3, 1))
    static let coinFallOpacity = TrunkKeyframes([(0, 0), (0.12, 1), (1, 1)], curve: .linear)
    /// 回りながら落ちる（横の縮みで表と裏を見せる）
    static let coinFlip = TrunkKeyframes([(0, 1), (0.2, 0.1), (0.4, 1), (0.6, 0.1), (0.8, 1), (1, 1)], curve: .linear)
    /// 札が少しふくらむ（0.28 秒・45% で 1.07 倍）
    static let chipBumpSeconds = 0.28
    static let chipBump = TrunkKeyframes([(0, 1), (0.45, 1.07), (1, 1)], curve: .ease)

    // MARK: カプセルの機械

    /// 硬貨が口へ飛びながら横を向き（0.27 秒）、口の中へ落ちる（0.15 秒）
    static let coinFlySeconds = 0.27
    static let coinSinkSeconds = 0.15
    static var coinSeconds: Double { coinFlySeconds + coinSinkSeconds }
    private static let coinLift = TrunkBezier(0.35, 0.6, 0.3, 1), coinSink = TrunkBezier(0.55, 0, 0.9, 0.6)

    /// 口へ飛ぶ硬貨。`along` は道のり（0〜1）、`side` は左へふくらむ幅、`width` は横の縮み（1 は正面、細いほど横向き）
    static func coinFly(elapsed: Double) -> (along: Double, side: Double, width: Double) {
        let p = clamp(elapsed / coinFlySeconds), t = clamp((p - 0.45) / 0.55)
        return (coinLift.value(p), -10 * sin(p * .pi), cos(t * t * 82 * .pi / 180))
    }

    /// 口の中を落ちた深さ（まだ飛んでいる間と、落ち切ったあとは nil）
    static func coinSink(elapsed: Double) -> Double? {
        let p = (elapsed - coinFlySeconds) / coinSinkSeconds
        return p < 0 || p >= 1 ? nil : 32 * coinSink.value(p)
    }

    /// 目盛り1つぶんの秒（自分で1周）。重く動き出し、中ほどは軽く、最後の歯がいちばん重い。計 0.862 秒
    static let toothSeconds = [0.095, 0.08, 0.068, 0.06, 0.055, 0.055, 0.055, 0.058, 0.064, 0.074, 0.088, 0.11]
    /// 歯の間をじわりと進み（30% まで、半分の時間）、残りを跳ぶ
    static let toothCreep = 0.3
    static let toothCreepCurve = TrunkBezier(0.4, 0, 0.9, 0.7)
    static let toothSnapCurve = TrunkBezier(0.2, 0.9, 0.3, 1.35)
    /// 指で回したときに跳ぶ秒
    static let detentSnapSeconds = 0.06
    /// 歯の重さ（触覚の強さ 0.35 → 0.80。中の山を押す強さもここから）
    static func toothWeight(_ i: Int) -> Double { 0.35 + 0.45 * pow(Double(i) / 11, 1.6) }

    /// 途中で離したときに 0° へ戻る
    static let springBackSeconds = 0.45
    static let springBackCurve = TrunkBezier(0.3, 1.35, 0.5, 1)
    /// 回せないときに触ると小さく揺れる（向きと、そこまでの秒）
    static let wiggle: [(angle: Double, seconds: Double)] = [(-9, 0.09), (7, 0.126), (0, 0.144)]
    /// 1周したところで 8° 行き過ぎて、かみ合って戻る
    static let windUpOvershoot = 8.0
    static let windUpOutSeconds = 0.1
    static let windUpBackSeconds = 0.17
    static let windUpBackCurve = TrunkBezier(0.3, 1.4, 0.5, 1)

    /// カプセルが取り出し口に出る: 機械の中を転がり（0.07 秒）、左上から落ちて（0.26 秒）、弾み、転がって止まる
    static let chuteSeconds = 0.07
    static let landsAt = 0.26
    static let dropSeconds = 1.05
    static let restTurn = -14.0

    /// 落ちるカプセルの、止まる所からのずれと向き
    static func drop(elapsed: Double) -> (x: Double, y: Double, turn: Double) {
        let s = elapsed - landsAt
        var x = -15.0, y = 0.0
        if s < 0 {
            let p = clamp(elapsed / landsAt)
            y = -62 * (1 - p * p)
        } else if elapsed >= dropSeconds {
            x = 0
        } else {
            x = -15 * exp(-5 * s) * (cos(8.5 * s) + 0.588 * sin(8.5 * s))
            if s < 0.2 { y = -40 * (s / 0.2) * (1 - s / 0.2) } else if s < 0.31 { let p = (s - 0.2) / 0.11; y = -10.4 * p * (1 - p) }
        }
        return (x, y - x * x * 0.012, x / 20 * 180 / .pi + restTurn)
    }

    /// 取り出し口のふたの開き（度）。閉じたまま受け、当たると揺れて止まる
    static func flap(sinceLanding s: Double) -> Double {
        func swing(_ kick: Double, _ t: Double) -> Double { t <= 0 ? 0 : kick / 19.435 * exp(-6.5 * t) * sin(19.435 * t) }
        return swing(260, s) + swing(60, s - 0.2)
    }
    /// ふたの縦の縮み（上端を軸に開く）
    static func flapScale(degrees: Double) -> Double { max(0.1, 1 - abs(sin(degrees * .pi / 180)) * 0.92) }

    /// 開いたときに1度だけ、ガラスを光が通る
    static let sweepSeconds = 3.2
    static let sweepDelay = 0.5

    static func clamp(_ v: Double) -> Double { min(1, max(0, v)) }

    // MARK: 手元へ来る、割れる、付く

    /// 開けるときの姿。舞台は 390×360、閉じたカプセル（直径 120）の中心は (195, 160)
    struct OpenPose: Equatable {
        /// 取り出し口（0）から手元（1）まで。位置と大きさは別の曲線
        var travel = 1.0, grow = 1.0
        /// 手に取った瞬間の沈み
        var dip = 0.0
        /// 押されてつぶれる割合、継ぎ目のすき間、半分の離れ具合（0〜1）、部品の出（1 を少し越える）
        var squash = 0.0, gap = 0.0, open = 0.0, rise = 0.0
        /// 継ぎ目の光、部品の後ろの光
        var seam = 0.0, glow = 0.0

        /// 上の半分は左へ弧を描いて床に伏せ、下の半分は右の床へすべる（中心の位置と向き）
        var top: (x: Double, y: Double, turn: Double) {
            let arc = sin(.pi * open)
            return (195 - 103 * open, 160 + 130 * open * open - 52 * arc - gap, -20 * arc - 3 * open)
        }
        var bottom: (x: Double, y: Double, turn: Double) {
            (195 + 105 * open * open * (1.6 - 0.6 * open), 160 + 98 * open * (1.25 - 0.25 * open) + gap * 0.4, 9 * open)
        }
        var halfScale: Double { 1 - 0.26 * open }
        var partScale: Double { 0.36 + 0.64 * rise }
        var partY: Double { 18 * (1 - rise) }
    }

    /// 手に取ってから割れるまで（音と触覚はこの瞬間）、部品が止まるまで（触覚）、姿が終わるまで
    static let popAt = 0.6
    static let seatAt = 0.97
    static let openSeconds = 1.27

    static func open(elapsed t: Double) -> OpenPose {
        let out = TrunkBezier.easeOut
        let p = clamp(t / 0.44), apart = clamp((t - 0.67) / 0.5), press = out.value((t - 0.51) / 0.09), split = out.value((t - popAt) / 0.07)
        return OpenPose(travel: TrunkBezier(0.45, 0, 0.15, 1).value(p), grow: TrunkBezier(0.3, 0, 0.2, 1).value(p),
                        dip: p < 0.42 ? 10 * sin(.pi * min(1, p * 2.4)) : 0,
                        squash: -0.028 * press * (1 - split), gap: 7 * split * (1 - apart),
                        open: TrunkBezier(0.3, 0.1, 0.35, 1).value(apart),
                        rise: TrunkBezier(0.2, 0.75, 0.25, 1.12).value(apart * 1.15),
                        seam: t < popAt ? 0 : t < 0.67 ? 1 : 0.9 * (1 - out.value((t - 0.67) / 0.28)),
                        glow: out.value((t - 0.67) / 0.6))
    }

    /// 部品がトランクの付く所へ飛ぶ（道のり 0〜1 と、上へふくらむ高さ）
    static let attachSeconds = 0.46
    static func attach(elapsed: Double) -> (along: Double, lift: Double) {
        let p = TrunkBezier.easeInOut.value(elapsed / attachSeconds)
        return (p, -34 * sin(.pi * p))
    }

    // MARK: 開けた画面

    /// 全画面が下から出たあと、カプセルが割れ始めるまで
    static let openDelay = 0.4
    /// 半分2つが離れる・部品が 0.6 倍から出る
    static let splitSeconds = 0.46
    static let partFrom = 0.6
    /// 段階で出る文（眉 0.3・見出し 0.4・線 0.45・一行 0.5・札 0.55・ボタン 0.65 秒遅れて 0.5 秒で）
    static let stageDelays: [Double] = [0.3, 0.4, 0.45, 0.5, 0.55, 0.65]
    static let stageSeconds = 0.5
    /// 出た物の文が順に出る曲線（ふたと同じ形）
    static let stageCurve = TrunkBezier(0.2, 0.8, 0.2, 1)
    static let stageRise = 12.0
    /// 衝撃の輪（0.7 秒・0.3 倍 → 3.4 倍、0.9 → 0）
    static let shockSeconds = 0.7
    static func shock(elapsed: Double) -> (scale: Double, opacity: Double) {
        let p = TrunkBezier.easeOut.value(min(1, max(0, elapsed / shockSeconds)))
        return (0.3 + 3.1 * p, elapsed >= shockSeconds || elapsed < 0 ? 0 : 0.9 * (1 - p))
    }
    /// きらめき（2.6 秒で一回り・遅れは1つずつ）
    static let twinkleSeconds = 2.6
    static func twinkle(elapsed: Double, delay: Double) -> (scale: Double, opacity: Double, rotation: Double) {
        let t = elapsed - delay
        guard t > 0 else { return (0.3, 0, 0) }
        let p = t.truncatingRemainder(dividingBy: twinkleSeconds) / twinkleSeconds
        // 0 → 50% → 100% を ease-in-out で行って戻る
        let half = p < 0.5 ? TrunkBezier.easeInOut.value(p * 2) : TrunkBezier.easeInOut.value((1 - p) * 2)
        return (0.3 + 0.7 * half, half, 45 * half)
    }
    /// 部品の揺れ（3.6 秒で 6pt 上下）
    static let bobSeconds = 3.6
    static let bobHeight = 6.0
    static func bob(elapsed: Double) -> Double {
        let p = elapsed.truncatingRemainder(dividingBy: bobSeconds) / bobSeconds
        let half = p < 0.5 ? TrunkBezier.easeInOut.value(p * 2) : TrunkBezier.easeInOut.value((1 - p) * 2)
        return -bobHeight * half
    }
    /// 光の放射（20 秒で一回り）
    static let raysSeconds = 20.0
}

/// 開けた画面の時計（確かめ役の指摘 2026-11-23: 画面全体を毎コマ作り直していた）。
/// 時計で動かすのは舞台（`stage`）だけ。割れる、輪、までの一度きりの動きは毎コマ（`nil`）、
/// 出そろったら回り続ける物（光の筋、きらめき、揺れ）だけを 30 コマ毎秒にする。文は時計ではなく段で出す
enum TrunkOpenClock {
    /// 回り続ける物のコマの間（秒）
    static let loopInterval = 1.0 / 30
    /// 部品が出始める時刻
    static var partAt: Double { TrunkMotion.openDelay + 0.12 }
    /// 一度きりの動きが全部終わる時刻（これより後は回り続ける物だけ）。
    /// 2026-11-29 判断（札 #763）: かけらの切れ端が飛ぶ動きをやめたので、持っている部品でも同じ時刻
    static var settleAt: Double {
        let split = TrunkMotion.openDelay + TrunkMotion.splitSeconds
        let part = partAt + TrunkMotion.splitSeconds
        let shock = partAt + TrunkMotion.shockSeconds
        return max(split, part, shock)
    }

    /// 時計のコマの間（nil は毎コマ）。出そろったら 30 コマ毎秒
    static func frameInterval(settled: Bool) -> Double? { settled ? loopInterval : nil }

    /// 時計を止めるか（動きを減らす設定・まだ始めていない・画面に出ていない）
    static func paused(started: Bool, visible: Bool) -> Bool { !started || !visible }
}

extension TrunkCrank {
    /// ハンドルの引っかかり。指の角度 `raw`（0〜360）から見せる角度を決める: 歯の間は指の 40% までしか進まず、
    /// `jump` を越えると次の目盛りへ跳ぶ（はじめと終わりの歯が重い）。360 で1周
    static func detent(raw: Double) -> Double {
        if raw >= goal { return goal }
        guard raw > 0 else { return 0 }
        let k = floor(raw / tickStep), t = raw / tickStep - k, j = jump(tooth: Int(k))
        return tickStep * (k + (t < j ? 0.4 * pow(t / j, 0.8) : 1))
    }

    /// 次の目盛りへ跳ぶ位置（歯の間の割合）
    static func jump(tooth: Int) -> Double { tooth == 0 ? 0.8 : tooth >= 10 ? 0.84 : 0.7 }

    /// 点いている目盛りの数（0〜12・見せる角度から）
    var litTicks: Int { min(12, Int(floor(angle / Self.tickStep + 1e-6))) }
}
