#if !os(Linux)
import UIKit
import CoreImage
import CoreLocation

/// SNS 共有カードの描く部品と、プリント・フィルムの型。寸法は `ShareCardMap` の `PrintLayout` / `FilmLayout`。
///
/// 決まり（板「黒塗りの真鍮」）:
/// - 真鍮は黒い地の上だけ。プリントは白い紙（白 94% `#F0F0F0`）に墨の字
/// - 写真の上に黒い面を重ねない・字を置かない（2026-11-06 owner「写真の雰囲気を壊している」）
/// - 区切りに「・」を使わない（撮影値・機材は全角の空き）
extension SignatureShareCardRenderer {
    // MARK: - 部品

    /// 縦のグラデーション（黒・上から下）。`stops` は 0〜1 の位置と黒の濃さ。範囲の外には描かない
    static func drawShade(_ cg: CGContext, from y0: CGFloat, to y1: CGFloat,
                          stops: [(location: CGFloat, alpha: CGFloat)]) {
        let colors = stops.map { UIColor.black.withAlphaComponent($0.alpha).cgColor } as CFArray
        let locations = stops.map { $0.location }
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors, locations: locations) else { return }
        cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [])
    }

    /// 地に敷く、ぼかした写真（旅をストーリーに・写真を紹介するストーリーの地で使い回す）。
    /// 長い辺を `longEdge` px に縮めてからぼかす（重くしない）。`radiusFraction` は縮めた写真の**高さ**に対するぼかしの半径。
    /// `saturation` は彩度（1 で元のまま）。作れなければ nil（呼ぶ側が元の写真か小さな写真で代える）
    static func blurredBackdrop(_ image: UIImage, longEdge: CGFloat, radiusFraction: Double,
                                saturation: Double) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let input = CIImage(cgImage: cg)
        let scale = min(1, longEdge / max(input.extent.width, input.extent.height))
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let radius = radiusFraction * Double(small.extent.height)
        guard let blur = CIFilter(name: "CIGaussianBlur"), let color = CIFilter(name: "CIColorControls") else { return nil }
        blur.setValue(small.clampedToExtent(), forKey: kCIInputImageKey)
        blur.setValue(max(4, radius), forKey: kCIInputRadiusKey)
        color.setValue(blur.outputImage, forKey: kCIInputImageKey)
        color.setValue(saturation, forKey: kCIInputSaturationKey)
        guard let output = color.outputImage?.cropped(to: small.extent),
              let result = CIContext(options: nil).createCGImage(output, from: small.extent) else { return nil }
        return UIImage(cgImage: result)
    }

    /// 写真を、縦横比を保って枠いっぱいに敷く（はみ出しは枠で切る）
    static func drawPhotoFill(_ photo: UIImage, in rect: CGRect, context cg: CGContext) {
        let scale = max(rect.width / photo.size.width, rect.height / photo.size.height)
        cg.saveGState()
        cg.clip(to: rect)
        photo.draw(in: CGRect(x: rect.midX - photo.size.width * scale / 2,
                              y: rect.midY - photo.size.height * scale / 2,
                              width: photo.size.width * scale, height: photo.size.height * scale))
        cg.restoreGState()
    }

    static let paper = UIColor(red: 240/255, green: 240/255, blue: 240/255, alpha: 1)
    static let ink = UIColor(red: 7/255, green: 9/255, blue: 10/255, alpha: 1)
    /// 紙の上の副文（白 94% の上で 5.9:1）
    static let paperSecondary = UIColor(white: 0.36, alpha: 1)

    static func canvas(_ size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    /// 写真の平均の色（sRGB 0〜255）。16×16 に縮めて平均する
    static func averageColor(_ photo: UIImage) -> (red: Double, green: Double, blue: Double) {
        let side = 16
        let buffer = samplePixels(photo, side: side)
        guard !buffer.isEmpty else { return (0, 0, 0) }
        var red = 0.0, green = 0.0, blue = 0.0
        for index in stride(from: 0, to: buffer.count, by: 4) {
            red += Double(buffer[index])
            green += Double(buffer[index + 1])
            blue += Double(buffer[index + 2])
        }
        let count = Double(side * side)
        return (red / count, green / count, blue / count)
    }

    /// 写真を `side`×`side` に縮めた画素（R G B 詰め物の4バイトずつ・sRGB）。描けなければ空。
    /// 平均の色（ストーリーの暦）と、写真の色の5色（`PhotoColorCardRenderer`）で使う
    static func samplePixels(_ photo: UIImage, side: Int) -> [UInt8] {
        guard let image = photo.cgImage, side > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? buffer : []
    }

    // MARK: - プリント

    /// プリント型。白い紙に白いフチの写真、下の広いフチに明朝の撮影地・市区町村・撮影者・撮影情報（墨と灰）
    static func renderPrint(photo: UIImage, credit: Credit, ratio: Ratio) -> Data? {
        typealias P = ShareCardMap.PrintLayout
        let layout = P(ratio: ratio)
        let size = CGSize(width: P.width, height: layout.height)
        return canvas(size).jpegData(withCompressionQuality: 0.93) { context in
            let cg = context.cgContext
            paper.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            drawPhotoFill(photo, in: layout.photoRect, context: cg)
            // 写真の縁に墨 8% の髪線（紙と明るい写真の境を見せる）
            cg.setStrokeColor(ink.withAlphaComponent(0.08).cgColor)
            cg.setLineWidth(1)
            cg.stroke(layout.photoRect.insetBy(dx: 0.5, dy: 0.5))

            let plan = layout.plan(credit, measure: measure)
            if let place = plan.place { draw(place, color: ink) }
            if let sub = plan.sub { draw(sub, color: paperSecondary) }
            draw(plan.name, of: credit, color: ink, palette: .onPaper)
            if let info = plan.info { draw(info, color: paperSecondary) }
            draw(plan.wordmark, color: ink)
            draw(plan.address, color: paperSecondary)
        }
    }

    // MARK: - フィルム

    /// フィルムの地（黒より少し明るい暖かい墨）
    static let filmBase = UIColor(red: 31/255, green: 28/255, blue: 25/255, alpha: 1)

    /// フィルム型。左右の端まで渡したフィルムの地に送り穴と写真。下に撮影地（明朝）、撮影値（等幅数字・主役）、機材、撮影者
    static func renderFilm(photo: UIImage, credit: Credit, ratio: Ratio) -> Data? {
        typealias F = ShareCardMap.FilmLayout
        let layout = F(ratio: ratio)
        let size = CGSize(width: F.width, height: layout.height)
        return canvas(size).jpegData(withCompressionQuality: 0.93) { context in
            let cg = context.cgContext
            UIColor.black.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            filmBase.setFill()
            cg.fill(layout.stripRect)
            UIColor.black.setFill()
            for hole in layout.holeRects {
                UIBezierPath(roundedRect: hole, cornerRadius: 5).fill()
            }
            drawPhotoFill(photo, in: layout.photoRect(aspect: photo.size.width / photo.size.height), context: cg)

            let plan = layout.plan(credit, measure: measure)
            if let place = plan.place { draw(place, color: .white) }
            if let hero = plan.hero { draw(hero, color: .white) }
            if let gear = plan.gear { draw(gear, color: secondary) }
            draw(plan.name, of: credit, color: .white)
            draw(plan.wordmark, color: .white)
            draw(plan.address, color: brass)
        }
    }
}
#endif
