import Foundation

/// 影、中間、明るい所のそれぞれに足す色（**純**・2026-12-29・くわしくの「影と光の色」）。
///
/// - 色は色の輪の上の1点で持つ（色相と強さ）。釣り合い（`balance`）は、影と明るい所の分かれ目をずらす
///   （＋で明るい所の色が、−で影の色が広がる）
/// - **明るさは変えない。** 足すのは、その色から同じ明るさの灰色を引いた分だけ（`offset`）
/// - 描くのは色の表（`PhotoColorLUT`）。読み書きは `PhotoCurves` と同じく投げない
struct PhotoColorGrading: Equatable {

    enum Tone: String, CaseIterable, Identifiable, Equatable {
        case shadows, midtones, highlights

        var id: String { rawValue }

        var label: String {
            switch self {
            case .shadows: return L("影", "Shadows")
            case .midtones: return L("中間", "Midtones")
            case .highlights: return L("明るい所", "Highlights")
            }
        }
    }

    /// 色の輪の上の1点。`hue` は度（0…360 未満）、`amount` は強さ（0…1・真ん中が 0）
    struct Tint: Equatable {
        var hue: Double = 0
        var amount: Double = 0

        static let zero = Tint()

        var isZero: Bool { amount == 0 }
        /// 輪の真ん中からの位置（半径 1・右が 0 度・時計回り。画面の輪と同じ向き）
        var x: Double { amount * cos(hue * .pi / 180) }
        var y: Double { amount * sin(hue * .pi / 180) }

        init(hue: Double = 0, amount: Double = 0) {
            self.hue = hue
            self.amount = amount
        }

        /// 真ん中からの位置から。輪の外は縁に収める
        init(x: Double, y: Double) {
            guard x.isFinite, y.isFinite else { return }
            hue = atan2(y, x) * 180 / .pi
            amount = (x * x + y * y).squareRoot()
            self = sanitized
        }

        /// 幅に収めたもの。強さが 0 なら色相も 0（同じ「色なし」が2通りにならない）
        var sanitized: Tint {
            let a = PhotoRecipe.clamp(amount, PhotoRecipe.strengthRange)
            guard a > 0, hue.isFinite else { return .zero }
            let h = hue.truncatingRemainder(dividingBy: 360)
            return Tint(hue: h < 0 ? h + 360 : h, amount: a)
        }
    }

    private(set) var tints: [Tone: Tint] = [:]
    /// 影と明るい所の釣り合い（−1…+1）
    var balance: Double = 0

    static let identity = PhotoColorGrading()

    /// 絵を変えないか（釣り合いだけを動かしても、色が無ければ絵は変わらない）
    var isIdentity: Bool { tints.values.allSatisfy(\.isZero) }

    subscript(tone: Tone) -> Tint {
        get { tints[tone] ?? .zero }
        set {
            let value = newValue.sanitized
            tints[tone] = value.isZero ? nil : value
        }
    }

    var sanitized: PhotoColorGrading {
        var next = PhotoColorGrading()
        for (tone, tint) in tints { next[tone] = tint }
        next.balance = PhotoRecipe.clamp(balance, PhotoRecipe.unitRange)
        return next
    }

    /// 強さで薄める（色相は変えない）
    func scaled(by strength: Double) -> PhotoColorGrading {
        var next = PhotoColorGrading()
        for (tone, tint) in tints { next[tone] = Tint(hue: tint.hue, amount: tint.amount * strength) }
        next.balance = balance * strength
        return next
    }

    /// 上に重ねる。色は輪の上の動きとして足す（反対の色どうしは打ち消し合う）
    func adding(_ other: PhotoColorGrading) -> PhotoColorGrading {
        var next = self
        for (tone, tint) in other.tints {
            let base = self[tone]
            // 片方だけなら計算を通さない（三角関数の丸めで、同じ色が別の値にならない）
            next[tone] = base.isZero ? tint : Tint(x: base.x + tint.x, y: base.y + tint.y)
        }
        next.balance = balance + other.balance
        return next.sanitized
    }

    // MARK: - 色の計算（ガンマありの 0…1）

    /// いちばん強い所で足す量
    static let reach = 0.42
    /// 釣り合いの端で、分かれ目がずれる明るさ
    static let balanceShift = 0.4

    private static func luma(_ c: (Double, Double, Double)) -> Double { 0.3 * c.0 + 0.59 * c.1 + 0.11 * c.2 }

    /// 明るさ `y` での、影、中間、明るい所の重み
    static func weights(luma y: Double, balance: Double) -> (shadows: Double, midtones: Double, highlights: Double) {
        let c = min(max(y + balance * balanceShift, 0), 1)
        return ((1 - c) * (1 - c), 1 - abs(2 * c - 1), c * c)
    }

    /// 足す色（明るさの合計は 0）
    private static func offset(_ tint: Tint) -> (Double, Double, Double) {
        let rgb = PhotoColorLUT.rgbFromHSV(tint.hue, 1, 1)
        let y = luma(rgb), k = tint.amount * reach
        return ((rgb.0 - y) * k, (rgb.1 - y) * k, (rgb.2 - y) * k)
    }

    /// 色の表を作る間に使う形（3.6 万色ぶん、足す色を求め直さない）
    struct Painter {
        private let shadows, midtones, highlights: (Double, Double, Double)
        private let balance: Double

        init(_ grading: PhotoColorGrading) {
            shadows = offset(grading[.shadows])
            midtones = offset(grading[.midtones])
            highlights = offset(grading[.highlights])
            balance = grading.balance
        }

        func paint(_ rgb: (Double, Double, Double)) -> (Double, Double, Double) {
            let w = weights(luma: luma(rgb), balance: balance)
            func channel(_ value: Double, _ dark: Double, _ middle: Double, _ bright: Double) -> Double {
                min(max(value + dark * w.shadows + middle * w.midtones + bright * w.highlights, 0), 1)
            }
            return (channel(rgb.0, shadows.0, midtones.0, highlights.0),
                    channel(rgb.1, shadows.1, midtones.1, highlights.1),
                    channel(rgb.2, shadows.2, midtones.2, highlights.2))
        }
    }
}

extension PhotoColorGrading: Codable {
    private static let balanceKey = DynamicKey("balance")

    /// 変えてある所だけを `{"shadows": [色相, 強さ], "balance": [釣り合い]}` の形で書く
    func encode(to encoder: Encoder) throws {
        let s = sanitized
        var c = encoder.container(keyedBy: DynamicKey.self)
        for tone in Tone.allCases where !s[tone].isZero {
            try c.encode([s[tone].hue, s[tone].amount], forKey: DynamicKey(tone.rawValue))
        }
        if s.balance != 0 { try c.encode([s.balance], forKey: Self.balanceKey) }
    }

    init(from decoder: Decoder) throws {
        self = .identity
        guard let c = try? decoder.container(keyedBy: DynamicKey.self) else { return }
        func values(_ key: DynamicKey, count: Int) -> [Double]? {
            guard let read = try? c.decodeIfPresent([Double].self, forKey: key), read.count == count else { return nil }
            return read
        }
        for tone in Tone.allCases {
            if let v = values(DynamicKey(tone.rawValue), count: 2) { self[tone] = Tint(hue: v[0], amount: v[1]) }
        }
        balance = PhotoRecipe.clamp(values(Self.balanceKey, count: 1)?[0] ?? 0, PhotoRecipe.unitRange)
    }

    /// 書いた形として正しいか（`PhotoLook` は、壊れた値があれば見た目ごと外すので、読む前に確かめる）
    static func isWellFormed(_ raw: [String: [Double]]) -> Bool {
        raw.allSatisfy { key, values in values.count == (key == balanceKey.stringValue ? 1 : 2) }
    }
}

/// 色の輪を指で動かす計算（**純**）。つまみ（`PhotoEditSliderDrag`）と同じく、点は指の所へ跳ばず、動いた分だけ動く。
/// 輪は小さく指で隠れるので、指より少しゆっくり動かす。軽く押したときだけ、押した所の色にする
enum PhotoColorWheel {
    /// 指の動きに対する点の動き
    static let gain = 0.6
    /// 真ん中に吸い付く範囲（強さ）
    static let snap = 0.04
    /// 読み上げの上下の1回で動く強さ
    static let amountStep = 0.05

    /// `start` から指が `dx`、`dy`（pt・下が＋）動いた後の色。`radius` は輪の半径（pt）
    static func dragged(from start: PhotoColorGrading.Tint, dx: Double, dy: Double, radius: Double) -> PhotoColorGrading.Tint {
        guard radius > 0 else { return start }
        return settled(x: start.x + dx * gain / radius, y: start.y + dy * gain / radius)
    }

    /// 輪の真ん中から `x`、`y`（pt）の所を押したときの色
    static func tapped(x: Double, y: Double, radius: Double) -> PhotoColorGrading.Tint {
        guard radius > 0 else { return .zero }
        return settled(x: x / radius, y: y / radius)
    }

    private static func settled(x: Double, y: Double) -> PhotoColorGrading.Tint {
        let raw = PhotoColorGrading.Tint(x: x, y: y)
        guard raw.amount >= snap else { return .zero }
        // 読み上げる値と描く値をそろえる（色相は1度、強さは 1/100 ごと）
        return PhotoColorGrading.Tint(hue: raw.hue.rounded(), amount: (raw.amount * 100).rounded() / 100).sanitized
    }

    // MARK: - 読み上げ

    /// いちばん近い色の名前と強さ
    static func spoken(_ tint: PhotoColorGrading.Tint) -> String {
        guard !tint.isZero else { return L("色なし", "No color") }
        func distance(_ band: PhotoColorBand) -> Double {
            let d = abs(band.hue - tint.hue)
            return min(d, 360 - d)
        }
        let band = PhotoColorBand.allCases.min { distance($0) < distance($1) } ?? .red
        return L("\(band.label)、強さ\(Int((tint.amount * 100).rounded()))",
                 "\(band.label), strength \(Int((tint.amount * 100).rounded()))")
    }

    /// 強さだけを1つ動かす
    static func nudged(_ tint: PhotoColorGrading.Tint, up: Bool) -> PhotoColorGrading.Tint {
        let amount = ((tint.amount + (up ? amountStep : -amountStep)) * 100).rounded() / 100
        return PhotoColorGrading.Tint(hue: tint.hue, amount: amount).sanitized
    }

    /// 色を名前で選ぶ。まだ色が無ければ、見て分かる強さから
    static func named(_ band: PhotoColorBand, from tint: PhotoColorGrading.Tint) -> PhotoColorGrading.Tint {
        PhotoColorGrading.Tint(hue: band.hue, amount: tint.isZero ? 0.3 : tint.amount)
    }
}
