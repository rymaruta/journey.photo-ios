import Foundation
import CoreImage

/// 1つのフィルターでは描けない段（2026-12-29・くわしくの「細かい所」）: 色のノイズと、平らな所を避けるシャープ。
/// 並びと数値は `PhotoRecipePlan` が決める。
///
/// **半径はどれも写真の長い辺に対する割合**（`PhotoRecipePlan.pixelScale`）。見本と書き出しで同じ所に同じだけ効く
extension PhotoRenderer {

    /// 目で見た明るさの重み（ガンマありの値に掛ける）
    private static let lumaWeights: (Double, Double, Double) = (0.3, 0.59, 0.11)

    /// 色のノイズを落とす。**明るさはそのまま、色だけをならす。**
    /// ならすと色が大きく変わる所（物の色の境目）は元のまま残し、隣へ色がにじまないようにする
    static func reducingColorNoise(of image: CIImage, step: PhotoRecipePlan.Step) -> CIImage {
        guard case .number(let amount)? = step.parameters["amount"],
              case .number(let radius)? = step.parameters["radius"],
              let eye = filtered("CILinearToSRGBToneCurve", image),
              let blurred = blurred(eye, radius: radius) else { return image }
        let w = lumaWeights
        // 元の明るさ ＋（ならした絵 − ならした絵の明るさ）。半々に混ぜて足すので、先に2倍しておく
        let light = matrix(eye, red: (2 * w.0, 2 * w.1, 2 * w.2), green: (2 * w.0, 2 * w.1, 2 * w.2),
                           blue: (2 * w.0, 2 * w.1, 2 * w.2))
        let color = matrix(blurred, red: (2 - 2 * w.0, -2 * w.1, -2 * w.2), green: (-2 * w.0, 2 - 2 * w.1, -2 * w.2),
                           blue: (-2 * w.0, -2 * w.1, 2 - 2 * w.2))
        let half = matrix(eye, red: (0, 0, 0), green: (0, 0, 0), blue: (0, 0, 0), bias: 0.5)
        guard let light, let color, let half, let smooth = mixed(light, over: color, mask: half),
              let moved = difference(smooth, eye) else { return image }
        // 色の動きが小さい所ほど強く。赤、緑、青の動きの合計が `edge` を超えたら元のまま
        let edge = 0.3, k = -amount / edge
        guard let keep = matrix(moved, red: (k, k, k), green: (k, k, k), blue: (k, k, k), bias: amount).flatMap(clamped),
              let mixed = mixed(smooth, over: eye, mask: keep),
              let output = filtered("CISRGBToneCurveToLinear", mixed) else { return image }
        return output.cropped(to: image.extent)
    }

    /// 平らな所（空、肌など）を避けるシャープ。細かい明暗の差がある所だけを強くし、
    /// 避ける量（`masking`）を上げるほど、平らな所のざらつきを拾わない
    static func sharpeningEdges(of image: CIImage, step: PhotoRecipePlan.Step) -> CIImage {
        guard case .number(let masking)? = step.parameters["masking"],
              case .number(let scale)? = step.parameters["scale"],
              let filter = CIFilter(name: "CISharpenLuminance") else { return image }
        filter.setValue(image, forKey: kCIInputImageKey)
        for key in ["inputSharpness", "inputRadius"] {
            if case .number(let value)? = step.parameters[key] { filter.setValue(value, forKey: key) }
        }
        guard let sharp = filter.outputImage else { return image }
        // 1点ずつのざらつきをならした絵と、大きくならした絵の差。境目では大きく、平らな所では小さい
        guard let eye = filtered("CILinearToSRGBToneCurve", image),
              let fine = blurred(eye, radius: 1 * scale), let coarse = blurred(eye, radius: 4 * scale),
              let detail = difference(fine, coarse) else { return sharp }
        let low = 0.015, high = 0.05, w = lumaWeights, k = 1 / (high - low)
        let row = (w.0 * k, w.1 * k, w.2 * k)
        guard let edges = matrix(detail, red: row, green: row, blue: row, bias: -low * k).flatMap(clamped),
              // 避ける量 0 で全体、1 で境目だけ
              let mask = matrix(edges, red: (masking, 0, 0), green: (masking, 0, 0), blue: (masking, 0, 0), bias: 1 - masking),
              let output = mixed(sharp, over: image, mask: mask) else { return sharp }
        return output.cropped(to: image.extent)
    }

    // MARK: - 小さな部品（範囲の濃さの絵 `PhotoRenderer+Regions.swift` でも使う）

    private static func filtered(_ name: String, _ image: CIImage) -> CIImage? {
        guard let filter = CIFilter(name: name) else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        return filter.outputImage
    }

    static func blurred(_ image: CIImage, radius: Double) -> CIImage? {
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: "inputRadius")
        return filter.outputImage
    }

    private static func clamped(_ image: CIImage) -> CIImage? { filtered("CIColorClamp", image) }

    /// 2枚の差（大きさ）
    private static func difference(_ a: CIImage, _ b: CIImage) -> CIImage? {
        guard let filter = CIFilter(name: "CIDifferenceBlendMode") else { return nil }
        filter.setValue(a, forKey: kCIInputImageKey)
        filter.setValue(b, forKey: kCIInputBackgroundImageKey)
        return filter.outputImage
    }

    /// `mask` の明るい所に `top`、暗い所に `bottom` を出す
    static func mixed(_ top: CIImage, over bottom: CIImage, mask: CIImage) -> CIImage? {
        guard let filter = CIFilter(name: "CIBlendWithMask") else { return nil }
        filter.setValue(top, forKey: kCIInputImageKey)
        filter.setValue(bottom, forKey: kCIInputBackgroundImageKey)
        filter.setValue(mask, forKey: "inputMaskImage")
        return filter.outputImage
    }

    /// 赤、緑、青を混ぜ直す（各行は、元の赤、緑、青に掛ける数）。透明度はいつも 1
    static func matrix(_ image: CIImage, red: (Double, Double, Double), green: (Double, Double, Double),
                               blue: (Double, Double, Double), bias: Double = 0) -> CIImage? {
        guard let filter = CIFilter(name: "CIColorMatrix") else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        for (key, row) in [("inputRVector", red), ("inputGVector", green), ("inputBVector", blue)] {
            filter.setValue(CIVector(x: CGFloat(row.0), y: CGFloat(row.1), z: CGFloat(row.2), w: 0), forKey: key)
        }
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputAVector")
        filter.setValue(CIVector(x: CGFloat(bias), y: CGFloat(bias), z: CGFloat(bias), w: 1), forKey: "inputBiasVector")
        return filter.outputImage
    }
}
