import Foundation
import UIKit

/// 今年の旅をストーリーと端末の写真に出す絵（1080×1920 の JPEG・2026-12-12 案「次のおすすめ6案」の1）。
///
/// 上から: 眉（真鍮・黒地の上）→ いちばんいいねの集まった1枚（角丸・字を重ねない）→ 明朝の見出し2行 →
/// 写真、旅、行った県の数 → 季節ごとの1枚。**写真の上に字を置かない**（写真の上は白だけ、の決まりに当たらない形）。
/// 描き直すので、元の写真の位置や撮影情報は残らない（`TravelStoryRenderer` と同じ）。
/// 使う写真は自分の、全体に公開した写真だけ（`YearRecap.isShareable`）
enum YearRecapStoryCard {

    static let canvas = CGSize(width: 1080, height: 1920)

    /// 描く字（画面と同じ言葉）
    struct Lines: Equatable, Sendable {
        let eyebrow: String
        let headline0: String
        let headline1: String
        let stats: [YearRecap.Stat]
        let seasonLabels: [String]

        init(_ summary: YearRecap.Summary) {
            eyebrow = summary.eyebrow
            (headline0, headline1) = summary.headline
            stats = summary.stats
            seasonLabels = summary.seasons.map(\.season.label)
        }
    }

    /// - Parameters:
    ///   - best: いちばんいいねの集まった1枚（無ければ季節の最後の1枚）の本体。読めなければ写真の枠を描かない
    ///   - seasons: 季節ごとの1枚の本体（`lines.seasonLabels` と同じ順・読めなかった季節は nil）
    static func render(_ lines: Lines, best: Data?, seasons: [Data?]) -> Data? {
        #if os(Linux)
        return nil
        #else
        let renderer = UIGraphicsImageRenderer(size: canvas, format: TravelStoryRenderer.format(opaque: true))
        return renderer.jpegData(withCompressionQuality: 0.9) { context in
            let cg = context.cgContext
            UIColor.black.setFill()
            cg.fill(CGRect(origin: .zero, size: canvas))
            let left: CGFloat = 72
            let width = canvas.width - left * 2
            let muted = UIColor(white: 1, alpha: 0.62)

            TravelStoryRenderer.text(lines.eyebrow, font: TravelStoryRenderer.sans(40, .semibold),
                                     color: SignatureShareCardRenderer.brass, kern: 0.04,
                                     at: CGPoint(x: left, y: 120), maxWidth: width)

            if let data = best, let image = TravelStoryRenderer.decode(data) {
                rounded(CGRect(x: left, y: 200, width: width, height: 700), radius: 32, cg) {
                    TravelStoryRenderer.fill(image, in: CGRect(x: left, y: 200, width: width, height: 700), cg)
                }
            }

            let title = TravelStoryRenderer.mincho(66)
            TravelStoryRenderer.text(lines.headline0, font: title, color: .white, at: CGPoint(x: left, y: 950), maxWidth: width)
            TravelStoryRenderer.text(lines.headline1, font: title, color: .white, at: CGPoint(x: left, y: 1040), maxWidth: width)

            let column = width / CGFloat(max(lines.stats.count, 1))
            for (index, stat) in lines.stats.enumerated() {
                let x = left + column * CGFloat(index)
                let drawn = TravelStoryRenderer.text(stat.value, font: TravelStoryRenderer.sans(76, .semibold, digits: true),
                                                     color: .white, at: CGPoint(x: x, y: 1180), maxWidth: column - 16)
                TravelStoryRenderer.text(stat.unit, font: TravelStoryRenderer.sans(34), color: muted,
                                         at: CGPoint(x: x + drawn.width + 8, y: 1214), maxWidth: max(column - drawn.width - 24, 40))
                TravelStoryRenderer.text(stat.label, font: TravelStoryRenderer.sans(34), color: muted,
                                         at: CGPoint(x: x, y: 1280), maxWidth: column - 16)
            }

            let count = lines.seasonLabels.count
            guard count > 0 else { return }
            let gap: CGFloat = 16
            let side = (width - gap * CGFloat(count - 1)) / CGFloat(count)
            let thumbWidth = min(side, (width - gap * 3) / 4)
            for (index, label) in lines.seasonLabels.enumerated() {
                let x = left + (thumbWidth + gap) * CGFloat(index)
                let rect = CGRect(x: x, y: 1400, width: thumbWidth, height: 300)
                if index < seasons.count, let data = seasons[index], let image = TravelStoryRenderer.decode(data) {
                    rounded(rect, radius: 20, cg) { TravelStoryRenderer.fill(image, in: rect, cg) }
                } else {
                    cg.setFillColor(UIColor(white: 1, alpha: 0.08).cgColor)
                    cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 20).cgPath)
                    cg.fillPath()
                }
                TravelStoryRenderer.text(label, font: TravelStoryRenderer.sans(34), color: muted,
                                         at: CGPoint(x: x, y: 1720), maxWidth: thumbWidth, align: .center)
            }
        }
        #endif
    }

    #if !os(Linux)
    private static func rounded(_ rect: CGRect, radius: CGFloat, _ cg: CGContext, _ draw: () -> Void) {
        cg.saveGState()
        cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath)
        cg.clip()
        draw()
        cg.restoreGState()
    }
    #endif
}
