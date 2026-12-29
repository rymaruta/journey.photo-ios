import Foundation

/// 写真の「色の見た目」1つ（**純**・2026-12-29）。フィルム（`PhotoPreset`）、「おまかせ」（`PhotoAutoLook`）、
/// 「自分のフィルム」（`OwnPhotoFilm`）の中身と、レシピを解いた結果（`PhotoRecipePlan.resolve`）に使う。
///
/// - 項目と幅はレシピのつまみ（`PhotoRecipe`）と同じ。切り抜きと回転は写真ごとの物なので持たない
/// - 明るさの曲線は2本ある。`curve` はフィルムの曲線、`curves.master` は利用者がトーンカーブで引いた線。
///   **1本にまとめない**: 白レベルなどのずれは2本の間に足す（`PhotoRecipePlan.steps`）ので、まとめると
///   「今の色を残す」の前と後で、端の色が変わる
/// - 読むときに壊れた値があれば**投げる**（`PhotoRecipe` は投げない）。色が一部だけ欠けた見た目で描くより、
///   呼ぶ側がその見た目ごと外す（`PhotoRecipe.PresetChoice`・`OwnFilmStore`）
struct PhotoLook: Equatable {
    var exposure: Double = 0
    var contrast: Double = 0
    var saturation: Double = 0
    var temperature: Double = 0
    var highlights: Double = 0
    var shadows: Double = 0
    var curve: PhotoToneCurve = .identity
    var tint: Double = 0
    var vibrance: Double = 0
    var whites: Double = 0
    var blacks: Double = 0
    var clarity: Double = 0
    var dehaze: Double = 0
    var vignette: Double = 0
    var grain: Double = 0
    var sharpness: Double = 0
    var noiseReduction: Double = 0
    var curves: PhotoCurves = .identity
    var mixer: PhotoColorMixer = .identity
    // 2026-12-29 に足した細かい所と、影と光の色
    var vignetteSpread: Double = 0
    var grainSize: Double = 0
    var sharpenRadius: Double = 0
    var sharpenMasking: Double = 0
    var colorNoise: Double = 0
    var grading: PhotoColorGrading = .identity

    static let identity = PhotoLook()

    /// 幅に収めると何も変えないか。親の項目が 0 の「粒の大きさ」などと、色の無い釣り合いは、絵を変えない
    var isIdentity: Bool {
        var s = sanitized
        for item in Self.helpers { s[keyPath: item.path] = 0 }
        if s.grading.isIdentity { s.grading = .identity }
        return s == .identity
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case exposure, contrast, saturation, temperature, highlights, shadows
        case tint, vibrance, whites, blacks, clarity, dehaze, vignette, grain, sharpness, noiseReduction
        case curve, curves, mixer, grading
        case vignetteSpread, grainSize, sharpenRadius, sharpenMasking, colorNoise
    }

    private typealias NumberItem = (key: CodingKeys, path: WritableKeyPath<PhotoLook, Double>, range: ClosedRange<Double>)

    /// 親の項目の効き方だけを決める項目（`PhotoRecipe.helperKeys` と同じ）
    private static var helpers: [NumberItem] { [
        (.vignetteSpread, \.vignetteSpread, PhotoRecipe.unitRange),
        (.grainSize, \.grainSize, PhotoRecipe.unitRange),
        (.sharpenRadius, \.sharpenRadius, PhotoRecipe.unitRange),
        (.sharpenMasking, \.sharpenMasking, PhotoRecipe.strengthRange),
    ] }

    /// 数の項目（鍵、場所、幅）。足し算、薄め方、読み書きを1か所で回す
    private static var numbers: [NumberItem] {
        let unit = PhotoRecipe.unitRange, positive = PhotoRecipe.strengthRange
        return [
            (.exposure, \.exposure, PhotoRecipe.exposureRange),
            (.contrast, \.contrast, unit), (.saturation, \.saturation, unit), (.temperature, \.temperature, unit),
            (.highlights, \.highlights, unit), (.shadows, \.shadows, unit), (.tint, \.tint, unit),
            (.vibrance, \.vibrance, unit), (.whites, \.whites, unit), (.blacks, \.blacks, unit),
            (.clarity, \.clarity, unit), (.dehaze, \.dehaze, unit), (.vignette, \.vignette, unit),
            (.grain, \.grain, positive), (.sharpness, \.sharpness, positive),
            (.noiseReduction, \.noiseReduction, positive), (.colorNoise, \.colorNoise, positive),
        ] + helpers
    }

    /// 幅に収めたもの。NaN・無限大は 0
    var sanitized: PhotoLook {
        var next = self
        for item in Self.numbers { next[keyPath: item.path] = PhotoRecipe.clamp(self[keyPath: item.path], item.range) }
        next.mixer = mixer.sanitized
        next.grading = grading.sanitized
        return next
    }

    /// 強さで薄める（全項目を無変更との線形補間）
    func scaled(by strength: Double) -> PhotoLook {
        let s = PhotoRecipe.clamp(strength, PhotoRecipe.strengthRange)
        var next = self
        for item in Self.numbers { next[keyPath: item.path] = self[keyPath: item.path] * s }
        next.curve = curve.scaled(by: s)
        next.curves = curves.scaled(by: s)
        next.mixer = mixer.scaled(by: s)
        next.grading = grading.scaled(by: s)
        return next
    }

    /// 上に重ねる（項目ごとに足し、幅に収める）
    func adding(_ other: PhotoLook) -> PhotoLook {
        var next = self
        for item in Self.numbers { next[keyPath: item.path] = self[keyPath: item.path] + other[keyPath: item.path] }
        next.curve = curve.stacked(with: other.curve)
        next.curves = curves.adding(other.curves)
        next.mixer = mixer.adding(other.mixer)
        next.grading = grading.adding(other.grading)
        return next.sanitized
    }
}

extension PhotoLook: Codable {

    /// 変えてある項目だけを、幅に収めて書く
    func encode(to encoder: Encoder) throws {
        let s = sanitized
        var c = encoder.container(keyedBy: CodingKeys.self)
        for item in Self.numbers where s[keyPath: item.path] != 0 { try c.encode(s[keyPath: item.path], forKey: item.key) }
        if !s.curve.isIdentity { try c.encode(s.curve.ys, forKey: .curve) }
        if !s.curves.isIdentity { try c.encode(s.curves, forKey: .curves) }
        if !s.mixer.isIdentity { try c.encode(s.mixer, forKey: .mixer) }
        if s.grading != .identity { try c.encode(s.grading, forKey: .grading) }
    }

    /// 無い鍵は無変更、知らない鍵は読み飛ばす。**在るのに型や数が違えば投げる**
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var next = PhotoLook()
        for item in Self.numbers {
            if let value = try c.decodeIfPresent(Double.self, forKey: item.key) { next[keyPath: item.path] = value }
        }
        func broken(_ key: CodingKeys) -> DecodingError {
            .dataCorruptedError(forKey: key, in: c, debugDescription: "値の数が違う")
        }
        if let ys = try c.decodeIfPresent([Double].self, forKey: .curve) {
            guard ys.count == PhotoToneCurve.xs.count else { throw broken(.curve) }
            next.curve = PhotoToneCurve(ys: ys)
        }
        // 曲線と色ごとの型そのものは投げずに読む（`PhotoCurves`・`PhotoColorMixer`）ので、先に形を確かめる
        if let raw = try c.decodeIfPresent([String: [Double]].self, forKey: .curves) {
            guard raw.values.allSatisfy({ $0.count == PhotoToneCurve.xs.count }) else { throw broken(.curves) }
            next.curves = try c.decode(PhotoCurves.self, forKey: .curves)
        }
        if let raw = try c.decodeIfPresent([String: [Double]].self, forKey: .mixer) {
            guard raw.values.allSatisfy({ $0.count == 3 }) else { throw broken(.mixer) }
            next.mixer = try c.decode(PhotoColorMixer.self, forKey: .mixer)
        }
        if let raw = try c.decodeIfPresent([String: [Double]].self, forKey: .grading) {
            guard PhotoColorGrading.isWellFormed(raw) else { throw broken(.grading) }
            next.grading = try c.decode(PhotoColorGrading.self, forKey: .grading)
        }
        self = next.sanitized
    }
}
