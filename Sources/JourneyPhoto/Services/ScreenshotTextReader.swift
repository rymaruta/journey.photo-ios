import Foundation
import ImageIO
import UIKit

/// 選んだスクショの字を読む（「スクショから見つける」・2026-12-22）。**端末の中だけで読み、画像も字もどこにも送らない**。
/// 字を読む所は道の駅のスタンプと同じ `ImageTextReader`。重いので `MichiReadRunner.run` の中で呼ぶ
enum ScreenshotTextReader {

    /// 読む画像の長い辺（画素）。縦長のスクショは、これより小さいと地図や写真の下の小さな字が潰れる
    static let readPixels = 2560
    /// 画面に並べる小さな絵の長い辺（画素。112pt の3倍）
    static let thumbPixels = 336

    struct Page: Sendable {
        let lines: [ImageTextLine]
        let thumbnail: UIImage?
    }

    /// 1枚を読む。画像として読めなければ nil。字が無ければ `lines` が空
    static func read(_ data: Data, deadline: MichiReadDeadline) -> Page? {
        guard !deadline.isOver,
              let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = ImagePreparer.downsampledImage(source: source, maxPixelSize: readPixels),
              let lines = try? ImageTextReader.lines(in: image, deadline: deadline), !deadline.isOver else { return nil }
        let thumbnail = ImagePreparer.downsampledImage(source: source, maxPixelSize: thumbPixels).map { UIImage(cgImage: $0) }
        return Page(lines: lines, thumbnail: thumbnail)
    }
}
