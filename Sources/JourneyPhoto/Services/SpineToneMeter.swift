import Foundation
import ImageIO
import Vision

/// 写真集の背の写真を測る（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」）。
///
/// 表紙を読んだときに**1回だけ**呼ぶ（控えは `TripBookshelf.ToneMemo`・呼ぶのは `BookCoverCache.loadArt`）。描くたびには呼ばない。
/// - 主役の横の位置: 投稿した写真は持ち主が選んだ寄せ先（`gridCrop`）を渡す。端末の写真は Vision の注目点
///   （`VNGenerateAttentionBasedSaliencyImageRequest`・端末の中だけ・費用0円・写真をどこにも送らない）
/// - 明るさ: 写真を高さ 32 画素に縮めて描き、背の形に切り出した所の、字が載る行（上 42% と下 30%）の平均
/// - 本の頭の色: 切り出した所のいちばん上の2行の平均
///
/// 画像は作らない（画素を読むだけ）。主スレッドの外で呼ぶ（`OffMain.run`）
enum SpineToneMeter {

    /// 測る絵の高さ（画素）。明るさの平均だけなので小さくてよい
    static let sampleHeight = 32

    /// 主スレッドの外へ渡す箱（CGImage は描き終えた変わらない絵）
    struct Input: @unchecked Sendable {
        let image: CGImage
        /// 投稿した写真の主役の横の位置。nil なら Vision で探す（端末の写真）
        let focusX: Double?
    }

    static func measure(_ input: Input) -> TripBookshelf.SpineTone? {
        let image = input.image
        guard image.width > 0, image.height > 0 else { return nil }
        let focus = input.focusX ?? salientFocusX(image)
        let height = sampleHeight
        let width = max(1, Int((Double(image.width) / Double(image.height) * Double(height)).rounded()))
        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        let drew: Bool = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: Double(width), height: Double(height)))
            return true
        }
        guard drew else { return nil }
        let strip = TripBookshelf.measuredStrip(imageWidth: Double(image.width), imageHeight: Double(image.height), focusX: focus)
        let first = min(width - 1, max(0, Int((strip.x * Double(width)).rounded(.down))))
        let last = min(width - 1, max(first, Int(((strip.x + strip.width) * Double(width)).rounded(.up)) - 1))
        // 行 0 が上（ビットマップの入れ物は上の行から並ぶ）
        var rows: [Double] = []
        var edge = (red: 0.0, green: 0.0, blue: 0.0, count: 0.0)
        for y in 0..<height {
            var sum = 0.0
            for x in first...last {
                let i = y * bytesPerRow + x * 4
                let r = Double(bytes[i]), g = Double(bytes[i + 1]), b = Double(bytes[i + 2])
                sum += TripBookshelf.brightness(red: r, green: g, blue: b)
                if y < 2 { edge = (edge.red + r, edge.green + g, edge.blue + b, edge.count + 1) }
            }
            rows.append(sum / Double(last - first + 1))
        }
        let n = max(1, edge.count)
        func channel(_ v: Double) -> UInt32 { UInt32(min(255, max(0, (v / n).rounded()))) }
        return TripBookshelf.SpineTone(brightness: TripBookshelf.textBandBrightness(rows: rows), focusX: focus,
                                       edgeColor: channel(edge.red) << 16 | channel(edge.green) << 8 | channel(edge.blue))
    }

    /// Vision の注目点から主役の横の位置。読めなければ真ん中
    static func salientFocusX(_ image: CGImage) -> Double {
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil,
              let objects = request.results?.first?.salientObjects else { return 0.5 }
        return TripBookshelf.focusX(salient: objects.map { (x: Double($0.boundingBox.minX), width: Double($0.boundingBox.width)) })
    }
}
