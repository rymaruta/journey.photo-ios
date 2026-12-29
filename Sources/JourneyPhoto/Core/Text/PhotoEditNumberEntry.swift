import Foundation

/// つまみの数字を押して、直接入れる計算（**純**・2026-12-29）。画面は `PhotoEditSliderRow`
enum PhotoEditNumberEntry {

    /// 打った字 → つまみの値。刻みに丸め、幅に収める。数として読めなければ nil（値を変えない）。
    /// 日本語の入力のままの全角の数字、いろいろな形のマイナス、度の記号も読む
    static func value(from text: String, range: ClosedRange<Double>, step: Double) -> Double? {
        var plain = ""
        for character in text {
            switch character {
            case "−", "－", "ー", "ｰ", "–", "—", "-": plain.append("-")
            case "＋", "+": plain.append("+")
            case "．", "。", "，", ",", ".": plain.append(".")
            case " ", "　", "°", "度": continue
            default:
                guard let digit = character.wholeNumberValue, (0...9).contains(digit) else { return nil }
                plain.append(String(digit))
            }
        }
        guard let number = Double(plain), number.isFinite else { return nil }
        // 1 / 0.1 は割り切れるので、割ってから戻すと端数が残らない（0.1 × 3 ＝ 0.30000000000000004）
        let steps = (1 / step).rounded()
        let value = PhotoRecipe.clamp((number * steps).rounded() / steps, range)
        return value == 0 ? 0 : value
    }

    /// 入れられる幅の案内
    static func hint(range: ClosedRange<Double>) -> String {
        func text(_ value: Double) -> String { value < 0 ? "−\(Int(-value))" : "\(Int(value))" }
        return L("\(text(range.lowerBound))から\(text(range.upperBound))までの数を入れてください",
                 "Enter a number from \(text(range.lowerBound)) to \(text(range.upperBound)).")
    }
}
