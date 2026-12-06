import Foundation
import ImageIO
import UIKit
import Vision

/// 写真の中の道の駅のスタンプを読む（札 #829・2026-12-06 判断）。
///
/// **端末の中だけで読む**（Apple の Vision の字の読み取り・費用0円・写真をどこにも送らない）。
/// 読んだ字から駅を決めるのは `MichiStampMatcher`（Linux の試験で確かめる）。ここは画像を読み、字を読み、切り出すだけ。
/// - 読むのは長い辺 2048 画素に縮めた画像（向きは焼き込む・HDR は SDR に）。スタンプの字が十分に読める大きさ
/// - 切り出した絵と縮めた写真は、`ImagePreparer` と同じ関所（EXIF・位置を落とす）を通した JPEG
/// - 重いので、呼ぶ側が画面の処理の外（`Task.detached`）で呼ぶ
enum MichiStampReader {

    /// 読む画像の長い辺（画素）
    static let readPixels = 2048

    /// 1枚を読んだ答え
    struct Result: Sendable {
        let finds: [MichiStampFind]
        /// スタンプごとの切り抜き（`finds` と同じ並び）。切れなければ nil（写真のまま枠に入れる）
        let stamps: [Data?]
        /// 撮った写真の縮めたもの（開いた画面で大きく出す）
        let photo: Data?
    }

    /// 写真のデータを読む。画像として読めなければ nil
    static func read(_ data: Data, near: [Photo.Coords], day: String?, stations: MichiStations) -> Result? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = ImagePreparer.downsampledImage(source: source, maxPixelSize: readPixels) else { return nil }
        let lines = (try? recognize(image)) ?? []
        let finds = MichiStampMatcher.find(lines: lines, stations: stations, near: near, day: day)
        guard !finds.isEmpty else { return Result(finds: [], stamps: [], photo: nil) }
        let size = CGSize(width: image.width, height: image.height)
        let stamps = finds.map { find in
            crop(image, rect: MichiStampMatcher.cropRect(find.box, imageSize: size), side: MichiStampStore.stampPixels)
        }
        let photo = ImagePreparer.downsampledImage(source: source, maxPixelSize: Int(MichiStampStore.photoPixels))
            .flatMap { try? ImagePreparer.encodeStripped($0) }
        return Result(finds: finds, stamps: stamps, photo: photo)
    }

    /// 字を読む。日本語を先に、ローマ字の印も読めるよう英語も。駅の名前は固有の名前なので、言葉の直しはしない
    static func recognize(_ image: CGImage) throws -> [MichiOCRLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { observation in
            let texts = observation.topCandidates(3).map(\.string).filter { !$0.isEmpty }
            guard !texts.isEmpty else { return nil }
            // Vision は左下が原点。左上が原点に直す
            let b = observation.boundingBox
            return MichiOCRLine(texts: texts, box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height))
        }
    }

    /// 四角を切り出し、一辺 `side` 以下に縮めて JPEG にする
    static func crop(_ image: CGImage, rect: CGRect, side: CGFloat) -> Data? {
        guard rect.width > 0, let cropped = image.cropping(to: rect) else { return nil }
        let length = min(side, rect.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scaled = UIGraphicsImageRenderer(size: CGSize(width: length, height: length), format: format).image { _ in
            UIImage(cgImage: cropped).draw(in: CGRect(x: 0, y: 0, width: length, height: length))
        }
        return scaled.cgImage.flatMap { try? ImagePreparer.encodeStripped($0) }
    }

    /// 写真全体を、真ん中の正方形で切った絵（スタンプの所が分からないときの枠の絵）
    static func centerSquare(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = ImagePreparer.downsampledImage(source: source, maxPixelSize: readPixels) else { return nil }
        let side = CGFloat(min(image.width, image.height))
        let rect = CGRect(x: (CGFloat(image.width) - side) / 2, y: (CGFloat(image.height) - side) / 2, width: side, height: side)
        return crop(image, rect: rect.integral, side: MichiStampStore.stampPixels)
    }

    /// 写真を縮めた JPEG（関所を通したもの）
    static func downsized(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = ImagePreparer.downsampledImage(source: source, maxPixelSize: Int(MichiStampStore.photoPixels))
        else { return nil }
        return try? ImagePreparer.encodeStripped(image)
    }
}
