import Foundation

/// 写真の編集のつまみを、指で横に動かす計算（**純**・2026-12-29）。画面は `PhotoEditSliderRow`。
///
/// - **行のどこから動かしてもよい。** つまみは指の所へ跳ばず、動いた分だけ動く（触れただけでは値が変わらない）
/// - **ゆっくり動かすと細かく動く。** −100…+100 を 150pt ほどの幅に置くので、指に1対1で付けると 1pt で1つ以上進み、
///   狙った数で止めにくい。速く動かせば1対1で端まで届く
struct PhotoEditSliderDrag: Equatable {

    /// これより遅い指（pt/秒）では `slowGain`、`fullSpeed` より速い指では 1対1。間はなめらかにつなぐ
    static let slowSpeed = 20.0
    static let fullSpeed = 160.0
    static let slowGain = 0.35

    let range: ClosedRange<Double>
    /// 値の刻み（つまみは 1、傾きは 0.1）
    let step: Double
    /// 刻みに丸める前の位置（細かい動きを捨てずにためる）
    private var position: Double

    init(value: Double, range: ClosedRange<Double>, step: Double = 1) {
        self.range = range
        self.step = step
        position = PhotoRecipe.clamp(value, range)
    }

    /// 今の値（刻みに丸めたもの）
    var value: Double {
        let v = PhotoRecipe.clamp((position / step).rounded() * step, range)
        return v == 0 ? 0 : v
    }

    /// 指が `dx`（pt）動いた。`speed` は横の速さ（pt/秒）、`width` はつまみの動ける幅（pt）
    mutating func move(dx: Double, speed: Double, width: Double) {
        guard dx.isFinite, width > 0 else { return }
        let span = range.upperBound - range.lowerBound
        position = PhotoRecipe.clamp(position + dx * Self.gain(speed: speed) / width * span, range)
    }

    static func gain(speed: Double) -> Double {
        guard speed.isFinite else { return 1 }
        let t = min(max((abs(speed) - slowSpeed) / (fullSpeed - slowSpeed), 0), 1)
        return slowGain + (1 - slowGain) * t
    }

    /// 0 に来たか、0 を通り過ぎたか（軽い手ごたえを返す）
    static func meetsZero(from old: Double, to new: Double) -> Bool {
        old != 0 && (new == 0 || (old < 0) != (new < 0))
    }

    /// 読み上げの上下の1回で動く量。幅の 1/40（−100…+100 で 5、強さで 2.5 → 3）を刻みに丸める
    static func accessibilityStep(range: ClosedRange<Double>, step: Double) -> Double {
        max(step, ((range.upperBound - range.lowerBound) / 40 / step).rounded() * step)
    }
}
