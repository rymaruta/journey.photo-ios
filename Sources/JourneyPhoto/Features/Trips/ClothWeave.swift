import SwiftUI
import UIKit

/// 布の織り目の小さな絵（2026-12-04 判断・案A「布装」・`BookCloth`）。**アプリで1回だけ作って控える**（描くたびに作らない）。
/// 64 画素の正方形を 2 倍の絵（32pt）にして、糸1本を 1pt に見せる。明暗は `TripBookshelf.weave`。
/// 写真は描かない（白と黒の点だけ）。背の数だけ敷き詰めても、絵はこの1枚を使い回す
@MainActor
enum ClothWeave {
    /// 作った回数（試験・1回のはず）
    private(set) static var madeCount = 0

    static let tile: UIImage = make()

    private static func make() -> UIImage {
        madeCount += 1
        let side = TripBookshelf.weaveTile
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let point = 1.0 / Double(format.scale)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: Double(side) * point, height: Double(side) * point),
                                               format: format)
        return renderer.image { context in
            for y in 0..<side {
                for x in 0..<side {
                    let v = TripBookshelf.weave(x: x, y: y)
                    guard v != 0 else { continue }
                    UIColor(white: v > 0 ? 1 : 0, alpha: abs(v) * TripBookshelf.weaveOpacity).setFill()
                    context.fill(CGRect(x: Double(x) * point, y: Double(y) * point, width: point, height: point))
                }
            }
        }
    }
}
