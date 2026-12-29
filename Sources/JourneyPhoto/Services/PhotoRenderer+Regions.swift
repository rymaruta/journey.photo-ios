import Foundation
import CoreImage
import Vision

/// 一部分だけ直す範囲を描く（2026-12-29・くわしくの「範囲」）。範囲の決まりは `PhotoRegion`（純）。
///
/// **濃さの絵は、切り抜く前の元の写真の上で作り、写真と同じ変形に通す**（`apply`）。
/// だから切り抜き、回転、左右反転を後から変えても、範囲は写真の同じ所に付いてくる
extension PhotoRenderer {

    /// 範囲の濃さ（白が効く所）。`extent` は元の写真の枠。どこまでも続く絵を返すので、使う側が切る
    static func regionMask(_ region: PhotoRegion, extent: CGRect) -> CIImage? {
        let mask: CIImage?
        switch region.kind {
        case .linear, .radial: mask = shapeMask(region, extent: extent)
        case .person, .sky: mask = matteMask(region, extent: extent)
        }
        guard let mask, region.inverted else { return mask }
        return matrix(mask, red: (-1, 0, 0), green: (0, -1, 0), blue: (0, 0, -1), bias: 1)
    }

    /// まっすぐと丸。どの大きさの絵でも同じ形になるよう、画素ではなく式で描く
    private static func shapeMask(_ region: PhotoRegion, extent: CGRect) -> CIImage? {
        let long = Double(max(extent.width, extent.height))
        // Core Image は左下が原点
        let x = Double(extent.minX) + region.x * Double(extent.width)
        let y = Double(extent.maxY) - region.y * Double(extent.height)
        guard let filter = CIFilter(name: region.kind == .linear ? "CILinearGradient" : "CIRadialGradient") else { return nil }
        if region.kind == .linear {
            let half = region.band * long / 2, dx = cos(region.angle) * half, dy = -sin(region.angle) * half
            filter.setValue(CIVector(x: CGFloat(x + dx), y: CGFloat(y + dy)), forKey: "inputPoint0")
            filter.setValue(CIVector(x: CGFloat(x - dx), y: CGFloat(y - dy)), forKey: "inputPoint1")
        } else {
            filter.setValue(CIVector(x: CGFloat(x), y: CGFloat(y)), forKey: "inputCenter")
            filter.setValue(region.innerRadius * long, forKey: "inputRadius0")
            filter.setValue(region.radius * long, forKey: "inputRadius1")
        }
        filter.setValue(CIColor(red: 1, green: 1, blue: 1), forKey: "inputColor0")
        filter.setValue(CIColor(red: 0, green: 0, blue: 0), forKey: "inputColor1")
        // 境目の始まりと終わりで折れて見えないように、S 字でならす（3x² − 2x³）
        guard let line = filter.outputImage, let smooth = CIFilter(name: "CIColorPolynomial") else { return filter.outputImage }
        smooth.setValue(line, forKey: kCIInputImageKey)
        for key in ["inputRedCoefficients", "inputGreenCoefficients", "inputBlueCoefficients"] {
            smooth.setValue(CIVector(x: 0, y: 0, z: 3, w: -2), forKey: key)
        }
        return smooth.outputImage
    }

    /// 人と空の切り抜きの絵を、元の写真の大きさに引き伸ばす
    private static func matteMask(_ region: PhotoRegion, extent: CGRect) -> CIImage? {
        guard let matte = region.matte, let bytes = matte.bytes else { return nil }
        var pixels = [UInt8](repeating: 255, count: bytes.count * 4)
        for (i, value) in bytes.enumerated() { (pixels[i * 4], pixels[i * 4 + 1], pixels[i * 4 + 2]) = (value, value, value) }
        // 色空間なし（nil）: 値をそのまま濃さに使う。1行目が絵の上
        let small = CIImage(bitmapData: Data(pixels), bytesPerRow: matte.width * 4,
                            size: CGSize(width: matte.width, height: matte.height), format: .RGBA8, colorSpace: nil)
        let mask = small.clampedToExtent()
            .transformed(by: CGAffineTransform(a: extent.width / CGFloat(matte.width), b: 0, c: 0,
                                               d: extent.height / CGFloat(matte.height), tx: extent.minX, ty: extent.minY))
        let soft = region.softness * Double(max(extent.width, extent.height))
        return soft > 0 ? blurred(mask, radius: soft) : mask
    }

    /// 選んでいる範囲を薄い赤で示す（見本だけ。書き出しには入らない）
    static func tinting(_ image: CIImage, mask: CIImage) -> CIImage {
        guard let color = CIFilter(name: "CIConstantColorGenerator") else { return image }
        color.setValue(CIColor(red: 0.95, green: 0.25, blue: 0.2), forKey: "inputColor")
        let share = 0.45
        guard let red = color.outputImage,
              let light = matrix(mask, red: (share, 0, 0), green: (share, 0, 0), blue: (share, 0, 0)) else { return image }
        return mixed(red, over: image, mask: light) ?? image
    }

    // MARK: - 人と空を探す（画面の処理の外で呼ぶ。端末の中だけで計算し、写真を外へ送らない）

    /// `loaded` は**元の写真**（切り抜きと色を当てる前）。答えは元の写真全体に対する絵
    func findRegion(_ kind: PhotoRegion.Kind, in loaded: Loaded) -> PhotoRegionSearch {
        switch kind {
        case .sky:
            let small = Self.downscaled(loaded, maxPixelSize: PhotoSkyFinder.sampleSize)
            guard let image = preview(.identity, loaded: small),
                  let found = Self.pixels(of: image, maxPixelSize: PhotoSkyFinder.sampleSize) else { return .failed }
            return .sky(rgba: found.rgba, width: found.width, height: found.height)
        case .person: return findPeople(in: loaded)
        case .linear, .radial: return .failed
        }
    }

    /// 人の切り抜きに渡す絵の長い辺
    private static let personSampleSize = 1024

    private func findPeople(in loaded: Loaded) -> PhotoRegionSearch {
        let small = Self.downscaled(loaded, maxPixelSize: Self.personSampleSize)
        guard let image = preview(.identity, loaded: small) else { return .failed }
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            return .failed
        }
        guard let buffer = request.results?.first?.pixelBuffer else { return .notFound }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return .failed }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        let gray = [UInt8](UnsafeRawBufferPointer(start: base, count: row * height))
        return .person(gray: gray, width: width, height: height, bytesPerRow: row, photo: (Double(image.width), Double(image.height)))
    }
}
