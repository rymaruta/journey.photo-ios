import Foundation
import ImageIO
import Vision

/// 写真集の背の絵を作って測る（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」）。
///
/// 表紙を読んだときに**1回だけ**呼ぶ（呼ぶのは `BookCoverCache.loadSpineArt`。控えは `TripBookshelf.LimitedMemo`）。描くたびには呼ばない。
/// - 主役の横の位置: 投稿した写真は持ち主が選んだ寄せ先（`gridCrop`）を渡す。端末の写真は Vision の注目点だけを使う
///   （`VNGenerateAttentionBasedSaliencyImageRequest`・端末の中だけ・費用0円・写真をどこにも送らない）
/// - 背の絵: 主役を真ん中にして背の形（`TripBookshelf.spineArtSize`）に切り、縮めた細い絵（約 0.4MB）。背はこれだけを持つ
/// - 明るさ: その細い絵の行ごとの平均（`TripBookshelf.toneRows` 行）。字の載る所は題の長さで決まるので行のまま返す
/// - 本の頭の色: 細い絵のいちばん上の2行の平均
///
/// 画素を読み、背の絵を描くだけ（保存も共有もしない）。主スレッドの外で呼ぶ（`OffMain.run`）
enum SpineToneMeter {

    /// 主スレッドの外へ渡す箱（CGImage は描き終えた変わらない絵）
    struct Input: @unchecked Sendable {
        let image: CGImage
        /// 投稿した写真の主役の横の位置。nil なら Vision で探す（端末の写真）
        let focusX: Double?
        /// 前に測った値（控えに在れば Vision も明るさも測り直さない。背の絵だけ作り直す）
        let known: TripBookshelf.SpineTone?
    }

    struct Output: @unchecked Sendable {
        let strip: CGImage
        let tone: TripBookshelf.SpineTone
    }

    static func make(_ input: Input) -> Output? {
        let image = input.image
        guard image.width > 0, image.height > 0 else { return nil }
        let focus = input.known?.focusX ?? input.focusX ?? salientFocusX(image)
        let width = TripBookshelf.spineArtSize.width, height = TripBookshelf.spineArtSize.height
        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        let strip: CGImage? = bytes.withUnsafeMutableBytes { raw -> CGImage? in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            let iw = Double(image.width), ih = Double(image.height)
            let scale = max(Double(width) / iw, Double(height) / ih)
            let x = TripBookshelf.cropOffset(imageWidth: iw, imageHeight: ih, boxWidth: Double(width), boxHeight: Double(height),
                                             focusX: focus)
            let drawnHeight = ih * scale
            context.draw(image, in: CGRect(x: x, y: (Double(height) - drawnHeight) / 2, width: iw * scale, height: drawnHeight))
            return context.makeImage()
        }
        guard let strip else { return nil }
        if let known = input.known { return Output(strip: strip, tone: known) }
        // 行 0 が上（ビットマップの入れ物は上の行から並ぶ）
        var pixelRows: [Double] = []
        pixelRows.reserveCapacity(height)
        var edge = (red: 0.0, green: 0.0, blue: 0.0)
        for y in 0..<height {
            var sum = 0.0
            for x in 0..<width {
                let i = y * bytesPerRow + x * 4
                let r = Double(bytes[i]), g = Double(bytes[i + 1]), b = Double(bytes[i + 2])
                sum += TripBookshelf.brightness(red: r, green: g, blue: b)
                if y < 2 { edge = (edge.red + r, edge.green + g, edge.blue + b) }
            }
            pixelRows.append(sum / Double(width))
        }
        let n = Double(width * 2)
        func channel(_ v: Double) -> UInt32 { UInt32(min(255, max(0, (v / n).rounded()))) }
        let tone = TripBookshelf.SpineTone(rows: TripBookshelf.toneRows(from: pixelRows), focusX: focus,
                                           edgeColor: channel(edge.red) << 16 | channel(edge.green) << 8 | channel(edge.blue))
        return Output(strip: strip, tone: tone)
    }

    /// Vision の注目点から主役の横の位置（注目点だけ。顔は別に探さない）。読めなければ真ん中
    static func salientFocusX(_ image: CGImage) -> Double {
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil,
              let objects = request.results?.first?.salientObjects else { return 0.5 }
        return TripBookshelf.focusX(salient: objects.map { (x: Double($0.boundingBox.minX), width: Double($0.boundingBox.width)) })
    }
}
