// Vision の模型（Linux で型検査するためだけのもの）。写真の字を読む（`ImageTextReader`。道の駅のスタンプとスクショから見つける）が
// 使う口の**形**だけを置く。どれも何も読まない（答えは空）。名前と形は本物の Vision と同じ
import Foundation
import ImageIO

open class VNRequest {
    public init() {}
    /// 走っている頼みを取り消す（本物と同じ）
    public func cancel() {}
}

/// 字を読む頼み（本物は `VNImageBasedRequest` の子）
public final class VNRecognizeTextRequest: VNRequest {
    public enum RecognitionLevel { case fast, accurate }
    public var recognitionLevel: RecognitionLevel = .accurate
    public var recognitionLanguages: [String] = []
    public var usesLanguageCorrection = true
    /// 読む字の最小の高さ（画像の高さに対する割合）
    public var minimumTextHeight: Float = 0
    public var results: [VNRecognizedTextObservation]? { nil }
    public override init() {}
}

/// 読めた1行。`boundingBox` は 0〜1 で、**左下が原点**（本物と同じ）
public final class VNRecognizedTextObservation {
    public var boundingBox: CGRect { .zero }
    public func topCandidates(_ maxCandidateCount: Int) -> [VNRecognizedText] { [] }
}

public final class VNRecognizedText {
    public var string: String { "" }
    public var confidence: Float { 0 }
}

public struct VNImageOption: Hashable, RawRepresentable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

public final class VNImageRequestHandler {
    public init(cgImage: CGImage, options: [VNImageOption: Any] = [:]) {}
    public func perform(_ requests: [VNRequest]) throws {}
}

// MARK: - 注目点（旅の本棚の写真集の背・端末の写真の主役を真ん中に寄せる・2026-12-08）

/// 写真の中で目が行く所を探す頼み（本物は `VNImageBasedRequest` の子）
public final class VNGenerateAttentionBasedSaliencyImageRequest: VNRequest {
    public var results: [VNSaliencyImageObservation]? { nil }
    public override init() {}
}

/// 目が行く所の答え。`salientObjects` の四角は 0〜1 で、**左下が原点**（本物と同じ）
public final class VNSaliencyImageObservation {
    public var salientObjects: [VNRectangleObservation]? { nil }
}

public final class VNRectangleObservation {
    public var boundingBox: CGRect { .zero }
}
