#if !os(Linux)
import XCTest
import CoreGraphics

/// 試験で絵の画素を読むための RGBA の箱（8bit・premultipliedLast・DeviceRGB・上の行から）。
/// 2026-12-07 判断（#852）: `CGContext(data: &rgba…)` で渡した番地は、`CGContext(...)` を呼んでいる間しか
/// 保証されない（あとの `draw` は保証の外の所へ書く）。箱は `withUnsafeMutableBytes` の中で作り、
/// 描き終えるまでその中で使う。画素を読む試験は、この形だけを使う
enum RGBAPixels {
    /// width×height の箱を作り、その箱へ描く `CGContext` を `body` に渡す。描き終えた画素を返す
    static func draw(width: Int, height: Int, _ body: (CGContext) throws -> Void) throws -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        try rgba.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height,
                                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            try body(context)
            context.flush()
        }
        return rgba
    }

    /// 絵の全部の画素
    static func of(_ image: CGImage) throws -> [UInt8] {
        try draw(width: image.width, height: image.height) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
    }

    /// 絵の1点（x, y は上の行から）の [R, G, B, A]
    static func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [UInt8] {
        try of(XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))))
    }
}
#endif
