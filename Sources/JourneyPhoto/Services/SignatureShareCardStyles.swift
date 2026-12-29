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

    /// 撮影情報の字（カメラ・レンズ・撮影値）。空の項目は空文字
    static func exifValues(_ credit: Credit) -> (camera: String, lens: String, exposure: String) {
        let camera = credit.camera?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lens = credit.lens?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let exposure = [credit.aperture, credit.exposure, credit.iso.map { "ISO\($0)" }]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "  ")
        return (camera, lens, exposure)
    }

    /// 地名を1行にしたもの（「滋賀県 高島市」）。市区町村の括弧は外す。無ければ空文字
    static func placeOneLine(_ credit: Credit) -> String {
        let lines = credit.placeLines
        guard let first = lines.first else { return "" }
        guard lines.count > 1 else { return first }
        return first + " " + lines[1].trimmingCharacters(in: CharacterSet(charactersIn: "（）()"))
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

    /// 撮影者の名前と印（認証・Pro・初期・章）を1行に。名前は幅に入るまで縮める（`draw` と同じ）
    static func drawNameLine(_ credit: Credit, at origin: CGPoint, maxWidth: CGFloat,
                                     size: CGFloat, color: UIColor, palette: MarkPalette = .onBlack) {
        let name = credit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let markCount = (credit.verified ? 1 : 0) + (credit.proStyle == nil ? 0 : 1)
            + (credit.early ? 1 : 0) + ((credit.badge.map { BadgeCatalog.isKnown($0.key) } ?? false) ? 1 : 0)
        let markWidth = CGFloat(markCount * 30 + (credit.proStyle == .plate ? 16 : 0))
        let nameWidth = max(120, maxWidth - markWidth - (markCount > 0 ? 5 : 0))
        draw(name, at: origin, maxWidth: nameWidth, size: size, color: color, bold: true)
        guard markCount > 0 else { return }
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        var fitted = font
        while fitted.pointSize > max(16, size * 0.72),
              (name as NSString).size(withAttributes: [.font: fitted]).width > nameWidth {
            fitted = UIFont(descriptor: font.fontDescriptor, size: max(max(16, size * 0.72), fitted.pointSize - 1))
        }
        let actual = min(nameWidth, ceil((name as NSString).size(withAttributes: [.font: fitted]).width))
        drawNameMarks(credit, at: CGPoint(x: origin.x + actual + 5, y: origin.y + (fitted.lineHeight - 27) / 2),
                      palette: palette)
    }

    /// 撮影情報の1行（カメラ・レンズ・撮影値を空白2つで）
    static func exifLine(_ credit: Credit) -> String {
        let exif = exifValues(credit)
        return [exif.camera, exif.lens, exif.exposure].filter { !$0.isEmpty }.joined(separator: "\u{2003}")
    }

    /// ロゴのマークと字（右揃え）。字の大文字の高さの中心を centerY に置く
    static func drawWordmarkRight(right: CGFloat, centerY: CGFloat, size: CGFloat, color: UIColor) {
        let base = UIFont.systemFont(ofSize: size, weight: .regular)
        let font = base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? base
        let text = "Journey Photo"
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        let mark = size * 1.15
        let top = centerY - (font.ascender - font.capHeight / 2)
        draw(text, at: CGPoint(x: right - width, y: top), maxWidth: width, size: size, color: color, serif: true)
        let markRect = CGRect(x: right - width - 12 - mark, y: centerY - mark / 2, width: mark, height: mark)
        if ShareCardProbe.note(.logo, "BrandMark", rect: markRect, color: color),
           let image = UIImage(named: "BrandMark")?.withRenderingMode(.alwaysTemplate) {
            image.withTintColor(color).draw(in: markRect)
        }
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

    /// SF の等幅数字の1行（撮影値）。幅に入るまで縮める
    static func drawMono(_ value: String, at origin: CGPoint, maxWidth: CGFloat, size: CGFloat,
                         minimumSize: CGFloat, color: UIColor) {
        func font(_ s: CGFloat) -> UIFont { UIFont.monospacedDigitSystemFont(ofSize: s, weight: .semibold) }
        var fitted = size
        while fitted > minimumSize, (value as NSString).size(withAttributes: [.font: font(fitted)]).width > maxWidth {
            fitted -= 1
        }
        let fittedFont = font(fitted)
        let full = ceil((value as NSString).size(withAttributes: [.font: fittedFont]).width)
        guard ShareCardProbe.note(.text, value, rect: CGRect(x: origin.x, y: origin.y, width: min(full, maxWidth),
                                                              height: fittedFont.lineHeight),
                                  color: color, fontSize: fitted, truncated: full > maxWidth) else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        (value as NSString).draw(in: CGRect(x: origin.x, y: origin.y, width: maxWidth, height: fittedFont.lineHeight * 1.1),
                                 withAttributes: [.font: fittedFont, .foregroundColor: color, .paragraphStyle: paragraph])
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

            let lines = credit.placeLines
            if let first = lines.first {
                drawFittedSerif(first, at: CGPoint(x: P.contentLeft, y: layout.placeTop), maxWidth: P.contentWidth,
                                size: P.placeFontSize, minimumSize: P.placeMinimumFontSize, color: ink)
            }
            if lines.count > 1 {
                let sub = lines[1].trimmingCharacters(in: CharacterSet(charactersIn: "（）()"))
                draw(sub, at: CGPoint(x: P.contentLeft, y: layout.subPlaceTop), maxWidth: P.contentWidth,
                     size: P.subFontSize, color: paperSecondary, bold: true)
            }
            drawNameLine(credit, at: CGPoint(x: P.contentLeft, y: layout.authorTop),
                         maxWidth: P.leftColumnWidth, size: P.nameFontSize, color: ink, palette: .onPaper)
            let info = exifLine(credit)
            if !info.isEmpty {
                draw(info, at: CGPoint(x: P.contentLeft, y: layout.infoTop), maxWidth: P.leftColumnWidth,
                     size: P.infoFontSize, color: paperSecondary)
            }
            // 右: ロゴの字（撮影者の行）と Web の住所（撮影情報の行）
            let nameLine = UIFont.systemFont(ofSize: P.nameFontSize, weight: .semibold).lineHeight
            drawWordmarkRight(right: P.contentRight, centerY: layout.authorTop + nameLine / 2, size: 28, color: ink)
            draw(ShareCardMap.Layout.siteAddress, at: CGPoint(x: P.contentRight - P.brandColumnWidth, y: layout.infoTop),
                 maxWidth: P.brandColumnWidth, size: P.infoFontSize, color: paperSecondary, alignment: .right)
        }
    }

    // MARK: - フィルム

    /// フィルムの地（黒より少し明るい暖かい墨）
    static let filmBase = UIColor(red: 24/255, green: 22/255, blue: 20/255, alpha: 1)

    /// 撮影値の1行（絞り、シャッター、ISO を全角の空きで）
    static func heroExposure(_ credit: Credit) -> String {
        [credit.aperture, credit.exposure, credit.iso.map { "ISO \($0)" }]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\u{2003}")
    }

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
            drawPhotoFill(photo, in: layout.photoRect, context: cg)

            let place = placeOneLine(credit)
            let hero = heroExposure(credit)
            if hero.isEmpty {
                // 撮影値が無いときは、撮影地を主役の行に大きく
                if !place.isEmpty {
                    drawFittedSerif(place, at: CGPoint(x: F.contentLeft, y: layout.heroTop), maxWidth: F.leftColumnWidth,
                                    size: F.heroFontSize, minimumSize: F.heroMinimumFontSize, color: .white)
                }
            } else {
                if !place.isEmpty {
                    drawFittedSerif(place, at: CGPoint(x: F.contentLeft, y: layout.placeTop), maxWidth: F.leftColumnWidth,
                                    size: F.placeFontSize, minimumSize: F.placeMinimumFontSize, color: .white)
                }
                drawMono(hero, at: CGPoint(x: F.contentLeft, y: layout.heroTop), maxWidth: F.contentWidth,
                         size: F.heroFontSize, minimumSize: F.heroMinimumFontSize, color: .white)
            }
            let exif = exifValues(credit)
            let gear = [exif.camera, exif.lens].filter { !$0.isEmpty }.joined(separator: "\u{2003}")
            if !gear.isEmpty {
                draw(gear, at: CGPoint(x: F.contentLeft, y: layout.gearTop), maxWidth: F.leftColumnWidth,
                     size: F.gearFontSize, color: secondary)
            }
            drawNameLine(credit, at: CGPoint(x: F.contentLeft, y: layout.authorTop), maxWidth: F.leftColumnWidth,
                         size: F.nameFontSize, color: .white)
            // 右: ロゴの字（撮影地の行）と Web の住所（撮影者の行・黒地の上なので真鍮）
            drawWordmarkRight(right: F.contentRight, centerY: layout.placeTop + 22, size: 26, color: .white)
            draw(ShareCardMap.Layout.siteAddress, at: CGPoint(x: F.contentRight - F.brandColumnWidth, y: layout.authorTop + 2),
                 maxWidth: F.brandColumnWidth, size: F.addressFontSize, color: brass, alignment: .right)
        }
    }
}
#endif
