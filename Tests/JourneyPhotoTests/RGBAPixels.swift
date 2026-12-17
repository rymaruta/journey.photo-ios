#if !os(Linux)
import XCTest
import CoreGraphics
import UIKit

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

    /// 同じ絵の画素を何度も読むときの入れ物（2026-12-17 判断・札 #610）。`pixel` は1点ごとに 1×1 の箱を作る
    /// （1回 約 25 マイクロ秒、地図の枠を 2 画素おきに見て 1 つの試験で 5〜6 万回 = 約 1.5 秒は、`testFadeStyleRendersAllRatios` の
    /// 4.3 秒（run 979 の job のログ）から割った見積もり。実測ではない）。絵が替わるまで、全部の画素を1回だけ読んで使い回す。
    /// 返す数は `pixel` と同じ（絵の全部を描いた箱の、その点）
    /// 絵の外の点を読もうとした（その1本の試験だけが失敗する）
    struct OutOfRange: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }

    final class Reader {
        private var image: CGImage?
        private var width = 0
        private var rgba: [UInt8] = []

        func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [UInt8] {
            if self.image !== image {
                rgba = try RGBAPixels.of(image)
                width = image.width
                self.image = image
            }
            // 範囲の外は、元の `pixel`（`XCTUnwrap(image.cropping(...))`）と同じく、その1本だけが失敗する形で投げる
            let height = rgba.count / (width * 4)
            guard x >= 0, x < width, y >= 0, y < height else {
                throw OutOfRange(message: "(\(x), \(y)) は \(width)×\(height) の絵の外")
            }
            let i = (y * width + x) * 4
            return Array(rgba[i..<i + 4])
        }
    }
}

extension UIGraphicsImageRendererFormat {
    /// 試験の見本の写真・絵を作る形（1 点 = 1 画素）。`UIGraphicsImageRenderer(size:)` だけだと、シミュレーターの画面の倍率（3）で
    /// 作るので、1600×1200 の見本が 4800×3600（約 1,700 万画素）になる。共有カードの点検は 1 本で 26 回それを読み込み、
    /// 12000×3000 の見本まであった（2026-12-17 判断・札 #879・#610）。試験が見たいのは見本の大きさ（点）なので、倍率は 1 にする
    static var unitScale: UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return format
    }
}
#endif
