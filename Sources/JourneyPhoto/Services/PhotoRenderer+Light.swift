import Foundation
import CoreImage
import ImageIO

/// 光の分布の印と、白い所を選ぶ計算（2026-12-29）。どれも画面の処理の外で呼ぶ
extension PhotoRenderer {

    /// 白く飛んだ所を赤、黒くつぶれた所を青に塗った絵（`PhotoClipMarks`）。作れなければ nil
    static func markingClipped(_ image: CGImage) -> CGImage? {
        guard image.width > 0, image.height > 0, let space = image.colorSpace else { return nil }
        let row = image.width * 4
        var bytes = [UInt8](repeating: 0, count: row * image.height)
        func canvas(_ raw: UnsafeMutableRawBufferPointer) -> CGContext? {
            CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                      bytesPerRow: row, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        let drew = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = canvas(raw) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: Double(image.width), height: Double(image.height)))
            return true
        }
        guard drew else { return nil }
        PhotoClipMarks.paint(&bytes)
        return bytes.withUnsafeMutableBytes { canvas($0)?.makeImage() }
    }

    /// 写真の `point`（切り抜いた後の割合・左上が原点）が灰色になる色温度と色かぶり。
    /// 見るのは**色を直す前**の写真（形だけ当てたもの）の、その周りの平均（長い辺の 1%）
    func whiteBalance(at point: CGPoint, geometry: PhotoGeometry, loaded: Loaded) -> PhotoWhiteBalance.Answer? {
        let image = apply(PhotoRecipe(geometry: geometry), to: loaded.image)
        let frame = image.extent
        let side = max(3, max(frame.width, frame.height) * 0.01)
        // Core Image は左下が原点
        let middle = CGPoint(x: frame.minX + frame.width * point.x, y: frame.maxY - frame.height * point.y)
        let area = CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side).intersection(frame)
        guard !area.isEmpty, let filter = CIFilter(name: "CIAreaAverage"),
              let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: area.minX, y: area.minY, z: area.width, w: area.height), forKey: "inputExtent")
        guard let color = filter.outputImage else { return nil }
        return PhotoWhiteBalance.solve { temperature, tint in
            let output = self.apply(PhotoRecipe(temperature: temperature, tint: tint), to: color)
            var pixel = [Float](repeating: 0, count: 4)
            self.context.render(output, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                format: .RGBAf, colorSpace: space)
            return (Double(pixel[0]), Double(pixel[1]), Double(pixel[2]))
        }
    }
}
