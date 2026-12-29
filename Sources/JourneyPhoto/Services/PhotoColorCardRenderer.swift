#if !os(Linux)
import UIKit

/// 共有の絵「写真の色」を描く（寸法・色の取り方・字は `PhotoColorCard`）。ストーリーと投稿の両方から呼ぶ。
///
/// 地は写真から取った淡い色、字は写真から取った濃い色（どちらも `PhotoColorCard.tone`・字と地の明暗の比 7:1 以上）。
/// 写真は切らずに置き、上には何も重ねない。真鍮は使わない（黒い地ではない・板「黒塗りの真鍮」）。
/// 区切りに「・」を使わない（県と市は空白、日付は位置で分ける）。
///
/// 書き出しは `UIGraphicsImageRenderer` で描き直すので、元の写真の EXIF（位置）は引き継がない。倍率は 1。
enum PhotoColorCardRenderer {
    typealias C = PhotoColorCard

    /// 写真の地と字の色（64×64 に縮めた画素から・`SignatureShareCardRenderer.samplePixels`）
    static func tone(_ photo: UIImage) -> C.Tone {
        let raw = SignatureShareCardRenderer.samplePixels(photo, side: C.sampleSide)
        let pixels = stride(from: 0, to: raw.count, by: 4).map {
            C.RGB(Double(raw[$0]), Double(raw[$0 + 1]), Double(raw[$0 + 2]))
        }
        return C.tone(pixels: pixels)
    }

    static func color(_ c: C.RGB) -> UIColor {
        UIColor(red: c.red / 255, green: c.green / 255, blue: c.blue / 255, alpha: 1)
    }

    /// 1枚の JPEG を描く
    static func render(photo: UIImage, texts: C.Texts, frame: C.Frame) -> Data {
        let size = CGSize(width: C.width, height: frame.height)
        let colors = tone(photo)
        let aspect = photo.size.height > 0 ? photo.size.width / photo.size.height : 1
        let placement = C.place(aspect: aspect, in: frame)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.93) { context in
            color(colors.ground).setFill()
            context.cgContext.fill(CGRect(origin: .zero, size: size))
            // 写真は縦横比のまま枠に入れる（枠の縦横比が写真と同じなので切れない）
            photo.draw(in: placement.photo)
            let ink = color(colors.ink)
            let plan = C.plan(texts, in: placement.text, measure: SignatureShareCardRenderer.measure)
            for line in [plan.place, plan.region, plan.date].compactMap({ $0 }) { SignatureShareCardRenderer.draw(line, color: ink) }
            SignatureShareCardRenderer.draw(plan.wordmark, color: ink)
        }
    }
}
#endif
