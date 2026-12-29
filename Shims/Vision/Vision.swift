// Vision の模型（Linux で型検査するためだけのもの）。写真の字を読む（`ImageTextReader`。道の駅のスタンプとスクショから見つける）が
// 使う口の**形**だけを置く。どれも何も読まない（答えは空）。名前と形は本物の Vision と同じ
import Foundation
import ImageIO

open class VNRequest {
    public init() {}
    /// 使うモデルの版（本物と同じ）
    public var revision: Int = 1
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
    public init(cgImage: CGImage, orientation: CGImagePropertyOrientation, options: [VNImageOption: Any] = [:]) {}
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

// MARK: - 似た写真を束ねる（`SimilarShotReader`・2026-12-22）

/// 写真の見た目の特徴の頼み（本物は `VNImageBasedRequest` の子）
public final class VNGenerateImageFeaturePrintRequest: VNRequest {
    public var imageCropAndScaleOption: VNImageCropAndScaleOption = .centerCrop
    public var results: [VNFeaturePrintObservation]? { nil }
    public override init() {}
}

/// iOS 17 からの版（本物と同じ名前の定数）
public let VNGenerateImageFeaturePrintRequestRevision2: Int = 2

public enum VNImageCropAndScaleOption: UInt { case centerCrop = 0, scaleFit, scaleFill }

/// 見た目の特徴。2枚の遠さを `outDistance` に書く（小さいほど似ている・本物と同じ形）
public final class VNFeaturePrintObservation {
    public func computeDistance(_ outDistance: UnsafeMutablePointer<Float>, to featurePrint: VNFeaturePrintObservation) throws {}
}

/// 顔の写り具合の頼み（本物は `VNImageBasedRequest` の子）
public final class VNDetectFaceCaptureQualityRequest: VNRequest {
    public var results: [VNFaceObservation]? { nil }
    public override init() {}
}

/// 見つけた顔。`faceCaptureQuality` は 0〜1（大きいほどよく写っている）。`boundingBox` は 0〜1 で左下が原点（本物と同じ）
public final class VNFaceObservation {
    public var boundingBox: CGRect { .zero }
    public var faceCaptureQuality: Float? { nil }
}

// MARK: - 人の切り抜き（写真の編集の「範囲」・`PhotoRenderer+Regions.swift`・2026-12-29）

/// 人の所だけを白く塗った絵の頼み（本物は `VNStatefulRequest` の子）
public final class VNGeneratePersonSegmentationRequest: VNRequest {
    public enum QualityLevel: UInt { case accurate = 0, balanced, fast }
    public var qualityLevel: QualityLevel = .accurate
    public var outputPixelFormat: OSType = 0
    public var results: [VNPixelBufferObservation]? { nil }
    public override init() {}
}

public final class VNPixelBufferObservation {
    public var pixelBuffer: CVPixelBuffer { CVPixelBuffer() }
}

// CoreVideo（本物の Vision は CoreVideo も見せる）
public typealias OSType = UInt32
public final class CVPixelBuffer {}
public struct CVPixelBufferLockFlags: OptionSet {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
    public static let readOnly = CVPixelBufferLockFlags(rawValue: 1)
}
public let kCVPixelFormatType_OneComponent8: OSType = 0x4C30_3038
@discardableResult public func CVPixelBufferLockBaseAddress(_ buffer: CVPixelBuffer, _ flags: CVPixelBufferLockFlags) -> Int32 { 0 }
@discardableResult public func CVPixelBufferUnlockBaseAddress(_ buffer: CVPixelBuffer, _ flags: CVPixelBufferLockFlags) -> Int32 { 0 }
public func CVPixelBufferGetBaseAddress(_ buffer: CVPixelBuffer) -> UnsafeMutableRawPointer? { nil }
public func CVPixelBufferGetWidth(_ buffer: CVPixelBuffer) -> Int { 0 }
public func CVPixelBufferGetHeight(_ buffer: CVPixelBuffer) -> Int { 0 }
public func CVPixelBufferGetBytesPerRow(_ buffer: CVPixelBuffer) -> Int { 0 }
