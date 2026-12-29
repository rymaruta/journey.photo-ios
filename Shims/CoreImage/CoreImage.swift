// Core Image の模型（Linux で型検査するためだけのもの）。写真の編集（`PhotoRenderer`）が
// 使う口の**形**だけを置く。どれも何もしない（フィルターは作れず、描いても nil）。
//
// `#if canImport(CoreImage)` で描く側を丸ごと外さずに模型を足したのは、ほかの SDK と
// 同じく**描く側のコードも型検査したい**から（綴り違い・引数ラベル・型の取り違えは
// ここで捕まる）。外すと、Mac のワークフローまで1行も検査されない
import ImageIO
import Foundation

public final class CIImage {
    public init(cgImage: CGImage) {}
    /// 画素の並びから作る（1行目が絵の上。`colorSpace` が nil なら色を直さない・範囲の濃さの絵）
    public init(bitmapData data: Data, bytesPerRow: Int, size: CGSize, format: CIFormat, colorSpace: CGColorSpace?) {}
    public var extent: CGRect { .zero }
    public func cropped(to rect: CGRect) -> CIImage { self }
    /// 縁の画素を外へ伸ばす（縁でぼかしが透明を拾わないように・本物と同じ）
    public func clampedToExtent() -> CIImage { self }
    /// 引き伸ばすときに隣の画素とならさない（粒子・`PhotoRenderer`）
    public func samplingNearest() -> CIImage { self }
    /// 形を変える（写真の編集の回転・切り抜き `PhotoRenderer`・2026-12-14）
    public func transformed(by matrix: CGAffineTransform) -> CIImage { self }
}

/// CoreGraphics の変形（本物と同じ6つの数）。Linux の Foundation には無いのでここに置く
public struct CGAffineTransform: Equatable {
    public var a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat
    public init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) {
        self.a = a; self.b = b; self.c = c; self.d = d; self.tx = tx; self.ty = ty
    }
    public init(translationX tx: CGFloat, y ty: CGFloat) { self.init(a: 1, b: 0, c: 0, d: 1, tx: tx, ty: ty) }
    public init(scaleX sx: CGFloat, y sy: CGFloat) { self.init(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0) }
}

/// 本物は `NSObject` の子で、引数は KVC（`setValue(_:forKey:)`）で渡す
open class CIFilter {
    public init?(name: String) { return nil }
    open func setValue(_ value: Any?, forKey key: String) {}
    open var outputImage: CIImage? { nil }
    open var inputKeys: [String] { [] }
}

public final class CIVector {
    public init(x: CGFloat, y: CGFloat) {}
    public init(x: CGFloat, y: CGFloat, z: CGFloat, w: CGFloat) {}
}

/// 色（sRGB の 0…1）
public final class CIColor {
    public init(red: CGFloat, green: CGFloat, blue: CGFloat) {}
}

public struct CIFormat: Equatable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let RGBA8 = CIFormat(rawValue: 0)
    public static let RGBAf = CIFormat(rawValue: 1)
}

public struct CIContextOption: Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let workingColorSpace = CIContextOption(rawValue: "working_color_space")
}

public final class CIContext {
    public init() {}
    public init(options: [CIContextOption: Any]?) {}
    public func createCGImage(_ image: CIImage, from fromRect: CGRect,
                              format: CIFormat, colorSpace: CGColorSpace?) -> CGImage? { nil }
    /// 絵にせず、画素を数で読む（写真の編集の「白い所を選ぶ」）
    public func render(_ image: CIImage, toBitmap data: UnsafeMutableRawPointer, rowBytes: Int, bounds: CGRect,
                       format: CIFormat, colorSpace: CGColorSpace?) {}
    /// 既定の形で描く（プロフィールの QR `ProfileQRImage`・2026-11-12）
    public func createCGImage(_ image: CIImage, from fromRect: CGRect) -> CGImage? { nil }
}

public let kCIInputImageKey = "inputImage"
public let kCIInputBackgroundImageKey = "inputBackgroundImage"
