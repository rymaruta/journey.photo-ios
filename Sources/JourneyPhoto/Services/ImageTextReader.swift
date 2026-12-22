import Foundation
import ImageIO
import Vision

/// 画像の中の読めた1行。`box` は 0〜1 で、左上が原点
struct ImageTextLine: Equatable, Sendable {
    /// 読みの候補（よい順）
    var texts: [String]
    var box: CGRect
}

/// 画像の中の字を読む（Apple の Vision・**端末の中だけ**・費用0円・画像も字もどこにも送らない）。
///
/// 道の駅のスタンプ（`MichiStampReader`）と「スクショから見つける」（`ScreenshotTextReader`）が同じここを通る
/// （2026-12-22 判断: 頼みの作り方と座標の直し方の写しを作らない）。同期で重いので、呼ぶ側が専用の列で、
/// 時間を区切って呼ぶ（`MichiReadRunner.run`）
enum ImageTextReader {

    /// 字を読む。日本語を先に、ローマ字の印も読めるよう英語も。読みたいのは固有の名前なので、言葉の直しはしない
    static func lines(in image: CGImage, deadline: MichiReadDeadline? = nil) throws -> [ImageTextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP", "en-US"]
        request.usesLanguageCorrection = false
        // 上限を過ぎたら、読んでいる途中でも取り消す（Vision の頼みは別の糸から取り消せる）
        deadline?.onCancel { request.cancel() }
        guard deadline?.isOver != true else { return [] }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { observation in
            let texts = observation.topCandidates(3).map(\.string).filter { !$0.isEmpty }
            guard !texts.isEmpty else { return nil }
            // Vision は左下が原点。左上が原点に直す
            let b = observation.boundingBox
            return ImageTextLine(texts: texts, box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height))
        }
    }
}
