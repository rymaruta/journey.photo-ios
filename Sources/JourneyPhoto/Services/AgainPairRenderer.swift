import UIKit

/// あの日と今日を左右に並べ、年月を小さく入れた1枚を描く（寸法は `AgainPair.layout`・2026-12-22）。
///
/// 渡すのは縮めた写真（長い辺 1920 まで・`ReferencePhotoLoader`）。描き直すので、元の写真の位置などは引き継がない。
/// **画面の処理の外で**呼ぶ
enum AgainPairRenderer {

    static func jpeg(before: UIImage, after: UIImage, labels: (before: String, after: String)) -> Data? {
        #if os(Linux)
        return nil
        #else
        guard before.size.width > 0, before.size.height > 0, after.size.width > 0, after.size.height > 0 else { return nil }
        let layout = AgainPair.layout(afterAspect: Double(after.size.width / after.size.height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: layout.canvas, format: format).jpegData(withCompressionQuality: 0.92) { context in
            UIColor.black.setFill()
            context.cgContext.fill(CGRect(origin: .zero, size: layout.canvas))
            draw(before, label: labels.before, in: layout.before, context: context.cgContext)
            draw(after, label: labels.after, in: layout.after, context: context.cgContext)
        }
        #endif
    }

    #if !os(Linux)
    private static func draw(_ photo: UIImage, label: String, in cell: CGRect, context: CGContext) {
        context.saveGState()
        context.clip(to: cell)
        photo.draw(in: AgainPair.place(imageAspect: Double(photo.size.width / photo.size.height), in: cell))
        context.restoreGState()
        // 左下に年月（写真の上なので、黒の札に白の字）
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 34, weight: .semibold), .foregroundColor: UIColor.white,
        ]
        let size = (label as NSString).size(withAttributes: attributes)
        let plate = CGRect(x: cell.minX + 28, y: cell.maxY - 28 - size.height - 20,
                           width: size.width + 40, height: size.height + 20)
        UIColor.black.withAlphaComponent(0.55).setFill()
        UIBezierPath(roundedRect: plate, cornerRadius: plate.height / 2).fill()
        (label as NSString).draw(at: CGPoint(x: plate.minX + 20, y: plate.minY + 10), withAttributes: attributes)
    }
    #endif
}
