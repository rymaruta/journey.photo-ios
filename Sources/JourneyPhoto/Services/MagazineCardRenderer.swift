#if !os(Linux)
import UIKit
import CoreImage

/// 共有の絵「雑誌」を描く（寸法・置き方・字の中身と置き場・暗がりの濃さは `MagazineCard`）。ストーリーと投稿の両方から呼ぶ。
///
/// - 全面に敷く（切れる量 8% 以下）: 写真で覆い、題を上か下の静かな端に。字の側から黒をなだらかに敷く
/// - それ以外: 余白をぼかした同じ写真（黒 32〜60%）で埋め、写真を切らずに置き、字はすべて余白に（写真の上に字を載せない）
/// - 字は白と、不透明の灰（`MagazineCard.Ink`）に、ぼかした影を2枚（`MagazineCard.Shadow`）。
///   真鍮は使わない（写真・ぼかした写真の上・板「黒塗りの真鍮」）。区切りに「・」を使わない
///
/// ぼかした写真の明るさを描きながら読むので、`UIGraphicsImageRenderer` ではなく自前の sRGB のビットマップに描く（上下を返して UIKit の座標）。
/// 書き出しは描き直した画素だけなので、元の写真の EXIF（位置）は引き継がない。倍率は 1
enum MagazineCardRenderer {
    typealias M = MagazineCard
    typealias R = SignatureShareCardRenderer

    /// sRGB 0〜255 → 線形（WCAG の式・`ShareCardSafeArea.luminance` と同じ）
    static let linear: [Double] = (0..<256).map { value in
        let c = Double(value) / 255
        return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func luminance(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Double {
        0.2126 * linear[Int(r)] + 0.7152 * linear[Int(g)] + 0.0722 * linear[Int(b)]
    }

    // MARK: - 描く

    /// 1枚の JPEG を描く
    static func render(photo: UIImage, texts: M.Texts, frame: M.Frame) -> Data? {
        let width = Int(M.width), height = Int(frame.height)
        guard photo.size.width > 0, photo.size.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // UIKit の座標（左上が原点）にそろえる
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: 1, y: -1)
        cg.interpolationQuality = .high
        UIGraphicsPushContext(cg)
        defer { UIGraphicsPopContext() }
        let canvas = CGRect(x: 0, y: 0, width: M.width, height: frame.height)

        // 同梱の明朝に無い字が題にあれば、題の全部の行を同じ書体にする（行で書体が分かれないように、題の全体で選ぶ）
        func font(_ text: String, _ face: ShareCardLine.Face, _ size: CGFloat) -> UIFont {
            let part = text.hasSuffix("…") ? String(text.dropLast()) : text
            let source = texts.title.flatMap { $0.contains(part) ? $0 + text : nil } ?? text
            return R.font(face, size, for: source)
        }
        func measure(_ text: String, _ face: ShareCardLine.Face, _ size: CGFloat) -> CGFloat {
            ceil((text as NSString).size(withAttributes: [.font: font(text, face, size)]).width)
        }

        let aspect = photo.size.width / photo.size.height
        let full = M.isFullBleed(aspect: aspect, in: frame)
        let head = M.headTexts(texts, full: full, in: frame, measure: measure)
        var layout = M.layout(aspect: aspect, in: frame, head: head.metrics, hasExif: texts.hasExif)

        // 地と写真
        UIColor.black.setFill()
        cg.fill(canvas)
        if !layout.full {
            let scale = max(M.width / photo.size.width, frame.height / photo.size.height) * M.Backdrop.overscan
            let w = photo.size.width * scale, h = photo.size.height * scale
            if let soft = softened(photo, size: CGSize(width: w, height: h)) {
                UIImage(cgImage: soft).draw(in: CGRect(x: (M.width - w) / 2, y: (frame.height - h) / 2, width: w, height: h))
            }
            UIColor(white: 0, alpha: CGFloat(M.Backdrop.dim(brightest: brightest(cg)))).setFill()
            cg.fill(canvas)
        }
        photo.draw(in: layout.photo)

        // 全面のときだけ、上と下の端の静かなほうに題（利用者は選ばない）を置き、字の側を暗くする
        let lines: [M.Line]
        if layout.full {
            let grid = M.LumaGrid(values: lumaGrid(photo), photo: layout.photo)
            let edge = M.quieterEdge(grid, head: head.metrics, textWidth: textWidth(head, measure: measure), in: frame)
            layout = M.layout(aspect: aspect, in: frame, head: head.metrics, hasExif: texts.hasExif, edge: edge)
            lines = M.lines(texts, head: head, layout: layout, measure: measure)
            for shade in M.shades(grid, layout: layout, head: head.metrics, lines: lines, in: frame) {
                let start: CGFloat = shade.edge == .top ? 0 : frame.height
                R.drawShade(cg, from: start, to: shade.edge == .top ? shade.reach : frame.height - shade.reach, stops: shade.stops)
            }
        } else {
            lines = M.lines(texts, head: head, layout: layout, measure: measure)
        }

        // 字の影。点検の「部品を描かない絵」にも同じ影を置く（影は地の一部）
        for layer in M.Shadow.layers {
            for item in lines {
                drawShadow(item.line, font: font(item.line.text, item.line.face, item.line.size), layer: layer, cg: cg)
            }
        }
        // 帯の細い線（飾り）と字
        if let rule = M.rule(lines, layout: layout), ShareCardProbe.drawsContent {
            UIColor(white: 1, alpha: CGFloat(M.Ink.rule)).setFill()
            cg.fill(rule)
        }
        for item in lines {
            let line = item.line, gray = CGFloat(item.ink)
            let color = UIColor(red: gray, green: gray, blue: gray, alpha: 1)
            guard ShareCardProbe.note(.text, line.text, rect: line.box, color: color, fontSize: line.size,
                                      truncated: line.truncated) else { continue }
            R.drawGlyphs(line, font: font(line.text, line.face, line.size), color: color)
        }

        guard let image = cg.makeImage() else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.93)
    }

    /// 題と撮影地の行の、広いほうの幅
    private static func textWidth(_ head: M.HeadTexts, measure: ShareCardLine.Measure) -> CGFloat {
        let title = head.title.map { fitted in
            fitted.lines.map { ShareCardLine.width($0, .mincho, fitted.size, kern: M.Title.kern, measure: measure) }.max() ?? 0
        } ?? 0
        return max(title, ((head.date ?? head.place)?.maxX ?? M.margin) - M.margin)
    }

    /// 影だけを描く。字そのものは絵の外（左へ 4000）に描き、影だけを右へ 4000 ずらして字の所に落とす
    static let shadowShift: CGFloat = 4000

    private static func drawShadow(_ line: ShareCardLine, font: UIFont, layer: (sigma: CGFloat, alpha: Double, dy: CGFloat),
                                   cg: CGContext) {
        cg.saveGState()
        // CoreGraphics のぼかしの値は標準偏差の2倍。ずらしはビットマップの向き（上が正）
        cg.setShadow(offset: CGSize(width: shadowShift, height: -layer.dy), blur: layer.sigma * 2,
                     color: UIColor(white: 0, alpha: CGFloat(layer.alpha)).cgColor)
        R.drawGlyphs(line, font: font, color: .black, dx: -shadowShift)
        cg.restoreGState()
    }

    // MARK: - 明るさ

    /// いま描いてある絵の、いちばん明るい所の相対輝度（8 画素おき・明るい方から 0.5%）
    private static func brightest(_ cg: CGContext) -> Double {
        guard let raw = cg.data else { return 1 }
        let bytes = raw.bindMemory(to: UInt8.self, capacity: cg.bytesPerRow * cg.height)
        var values: [Double] = []
        values.reserveCapacity(cg.width * cg.height / 64 + 1)
        for y in stride(from: 0, to: cg.height, by: 8) {
            for x in stride(from: 0, to: cg.width, by: 8) {
                let i = y * cg.bytesPerRow + x * 4
                values.append(luminance(bytes[i], bytes[i + 1], bytes[i + 2]))
            }
        }
        values.sort()
        return values.isEmpty ? 1 : values[min(values.count - 1, Int(Double(values.count) * 0.995))]
    }

    /// 写真を 64×64 に縮めた相対輝度（`MagazineCard.LumaGrid`）
    private static func lumaGrid(_ photo: UIImage) -> [Double] {
        let raw = R.samplePixels(photo, side: M.LumaGrid.side)
        return stride(from: 0, to: raw.count, by: 4).map { luminance(raw[$0], raw[$0 + 1], raw[$0 + 2]) }
    }

    /// ぼかした写真。地の大きさ（`size`）の 4 分の 1 に縮め、ガウスのぼかし（σ = 地の幅の 3%）をかける（端は伸ばして暗くしない）
    static func softened(_ photo: UIImage, size: CGSize) -> CGImage? {
        let small = CGSize(width: max(2, (size.width * M.Backdrop.workScale).rounded()),
                           height: max(2, (size.height * M.Backdrop.workScale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let base = UIGraphicsImageRenderer(size: small, format: format).image { _ in
            photo.draw(in: CGRect(origin: .zero, size: small))
        }
        guard let cg = base.cgImage else { return nil }
        let input = CIImage(cgImage: cg)
        let blurred = input.clampedToExtent()
            .applyingGaussianBlur(sigma: Double(small.width * M.Backdrop.sigmaFraction))
            .cropped(to: input.extent)
        return blurContext.createCGImage(blurred, from: input.extent)
    }

    /// ぼかしに使う CoreImage の描き手（作るのが重いので1つを使い回す）
    static let blurContext = CIContext()
}
#endif
