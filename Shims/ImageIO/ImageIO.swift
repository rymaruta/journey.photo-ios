// ImageIO / CoreGraphics の模型。**EXIF を落とす関所**（`ImagePreparer`）を
// 型検査するために要る。
import Foundation

public typealias CFString = String
public typealias CFDictionary = NSDictionary
public typealias CFData = NSData
public typealias CFMutableData = NSMutableData

public final class CGImageSource {}
public final class CGImageDestination {}
public final class CGImage {
    /// **本物には無い。** Linux の試験で「何かの画像」を渡すためだけのもの
    /// （試験の側も `#if !canImport(Darwin)` の中でしか使わない）
    public init() {}
    public var width: Int { 0 }
    public var height: Int { 0 }
    /// 写真の編集の書き出しが、元の色空間（Display P3 か）を見るのに使う
    public var colorSpace: CGColorSpace? { nil }
    /// 一部を切り出す（道の駅のスタンプの切り抜き・本物と同じ）
    public func cropping(to rect: CGRect) -> CGImage? { nil }
}

// MARK: - 画素を読むための最小限（CoreGraphics。本物にある口だけ）

public final class CGColorSpace {
    init() {}
    /// 名前で作る（本物と同じ形）。写真の編集の書き出し（`PhotoRenderer`）が使う
    public init?(name: CFString) { return nil }
    public var name: CFString? { nil }
    public static let sRGB: CFString = "kCGColorSpaceSRGB"
    public static let displayP3: CFString = "kCGColorSpaceDisplayP3"
    public static let extendedLinearSRGB: CFString = "kCGColorSpaceExtendedLinearSRGB"
    public static let extendedLinearDisplayP3: CFString = "kCGColorSpaceExtendedLinearDisplayP3"
}
public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { CGColorSpace() }
/// 明るさだけの色空間（本物と同じ・似た写真のぶれの見積もり）
public func CGColorSpaceCreateDeviceGray() -> CGColorSpace { CGColorSpace() }

public struct CGBitmapInfo: OptionSet {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let byteOrder32Big = CGBitmapInfo(rawValue: 1 << 0)
}

public enum CGImageAlphaInfo: UInt32 {
    case none = 0
    case premultipliedLast = 1
    case noneSkipLast = 6
}

public final class CGContext {
    /// 自前の入れ物に描く版（代表色を数えるのに使う）
    public init?(data: UnsafeMutableRawPointer?, width: Int, height: Int,
                 bitsPerComponent: Int, bytesPerRow: Int,
                 space: CGColorSpace, bitmapInfo: UInt32) { return nil }
    public func draw(_ image: CGImage, in rect: CGRect) {}
    /// 描いた画素を絵にする（本物と同じ・旅の本棚の背の細い絵）
    public func makeImage() -> CGImage? { nil }
    /// 描いた画素の入れ物（本物と同じ。`data: nil` で作った文脈の画素を読む）
    public var data: UnsafeMutableRawPointer? { nil }
    public var bytesPerRow: Int { 0 }
}

public func CGImageSourceCreateWithData(_ data: CFData, _ options: CFDictionary?) -> CGImageSource? { nil }
public func CGImageSourceGetCount(_ source: CGImageSource) -> Int { 0 }
public func CGImageSourceCopyPropertiesAtIndex(_ source: CGImageSource, _ index: Int,
                                               _ options: CFDictionary?) -> CFDictionary? { nil }
/// XMP を含む撮影情報（本物と同じ名前・形）。模型は読めない（nil）
public final class CGImageMetadata {}
public final class CGImageMetadataTag {}
public func CGImageSourceCopyMetadataAtIndex(_ isrc: CGImageSource, _ index: Int,
                                             _ options: CFDictionary?) -> CGImageMetadata? { nil }
public func CGImageMetadataCopyTagWithPath(_ metadata: CGImageMetadata, _ parent: CGImageMetadataTag?,
                                           _ path: CFString) -> CGImageMetadataTag? { nil }
public func CGImageSourceCreateThumbnailAtIndex(_ source: CGImageSource, _ index: Int,
                                                _ options: CFDictionary?) -> CGImage? { nil }
public func CGImageDestinationCreateWithData(_ data: CFMutableData, _ type: CFString,
                                             _ count: Int, _ options: CFDictionary?) -> CGImageDestination? { nil }
public func CGImageDestinationAddImage(_ destination: CGImageDestination, _ image: CGImage,
                                       _ properties: CFDictionary?) {}
public func CGImageDestinationFinalize(_ destination: CGImageDestination) -> Bool { false }

// 読み書きに使う鍵。**名前が本物と一致していることが要**——ここが違うと
// 実機で「いつも nil」になり、EXIF が落ちたように見えて落ちていない
public let kCGImageSourceCreateThumbnailFromImageAlways: CFString = "kCGImageSourceCreateThumbnailFromImageAlways"
public let kCGImageSourceCreateThumbnailWithTransform: CFString = "kCGImageSourceCreateThumbnailWithTransform"
public let kCGImageSourceThumbnailMaxPixelSize: CFString = "kCGImageSourceThumbnailMaxPixelSize"
/// HDR を SDR に直して読む（iOS 17+。本物と同じ名前）
public let kCGImageSourceDecodeRequest: CFString = "kCGImageSourceDecodeRequest"
public let kCGImageSourceDecodeToSDR: CFString = "kCGImageSourceDecodeToSDR"
public let kCGImageDestinationLossyCompressionQuality: CFString = "kCGImageDestinationLossyCompressionQuality"
public let kCGImagePropertyExifDictionary: CFString = "{Exif}"
public let kCGImagePropertyPixelWidth: CFString = "PixelWidth"
public let kCGImagePropertyOrientation: CFString = "Orientation"
public let kCGImagePropertyPixelHeight: CFString = "PixelHeight"
public let kCGImagePropertyGPSDictionary: CFString = "{GPS}"
public let kCGImagePropertyTIFFDictionary: CFString = "{TIFF}"
public let kCGImagePropertyTIFFMake: CFString = "Make"
public let kCGImagePropertyTIFFModel: CFString = "Model"
public let kCGImagePropertyTIFFSoftware: CFString = "Software"
public let kCGImagePropertyExifLensModel: CFString = "LensModel"
public let kCGImagePropertyExifFNumber: CFString = "FNumber"
public let kCGImagePropertyExifExposureTime: CFString = "ExposureTime"
public let kCGImagePropertyExifISOSpeedRatings: CFString = "ISOSpeedRatings"
public let kCGImagePropertyExifFocalLength: CFString = "FocalLength"
public let kCGImagePropertyExifDateTimeOriginal: CFString = "DateTimeOriginal"
/// 撮影日時の時差（`+09:00`・iOS 13〜）
public let kCGImagePropertyExifOffsetTimeOriginal: CFString = "OffsetTimeOriginal"
public let kCGImagePropertyExifBodySerialNumber: CFString = "BodySerialNumber"
public let kCGImagePropertyExifLensSerialNumber: CFString = "LensSerialNumber"
public let kCGImagePropertyGPSLatitude: CFString = "Latitude"
public let kCGImagePropertyGPSLongitude: CFString = "Longitude"
public let kCGImagePropertyGPSLatitudeRef: CFString = "LatitudeRef"
public let kCGImagePropertyGPSLongitudeRef: CFString = "LongitudeRef"

/// 画像の向き（本物と同じ名前・値）。`PHImageManager.requestImageDataAndOrientation`
/// の結果に付いてくる。アプリは使わず読み捨てる（向きは `ImagePreparer` が EXIF から直す）
public enum CGImagePropertyOrientation: UInt32 {
    case up = 1, upMirrored, down, downMirrored, leftMirrored, right, rightMirrored, left
}
