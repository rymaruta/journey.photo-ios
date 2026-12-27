import CoreML
import CoreVideo
import Foundation
import ImageIO

/// 写真を特徴（数の並び）にする係の本物（2026-12-27）。落としてある Core ML のモデルを使い、端末の中だけで計算する。
///
/// - 作るのも `feature` も重い。**見比べの列（`PlaceMatcher.line`）の中だけで**使う。1枚ずつ流れるので、重なって走らない
/// - 計算は CPU と Neural Engine だけ（裏に回ったときに GPU は使えない）
/// - 縮め方は、特徴の表を確かめたときと同じ（長い辺 512 で読み、切らずに 224×224 の sRGB に潰す）
/// - 持っているあいだメモリを使う。放すのは持ち主（`PlacePartsCenter`）
final class PhotoFeatureModel: PlaceFeatureExtractor, @unchecked Sendable {

    enum Failure: Error { case unreadable, noAnswer }

    static let side = 224
    private static let readPixels = 512

    let version: String
    private let model: MLModel

    /// 読み込んで、何も描かない絵を1枚流してみる。答えの数が `outputs` と違えば投げる
    init(_ url: URL, version: String, outputs: Int) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        model = try MLModel(contentsOf: url, configuration: configuration)
        self.version = version
        guard try answer(Self.square(nil)).count == outputs else { throw Failure.noAnswer }
    }

    func feature(of photo: Data) throws -> [Float] {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = ImagePreparer.downsampledImage(source: source, maxPixelSize: Self.readPixels) else { throw Failure.unreadable }
        return try answer(Self.square(image))
    }

    private func answer(_ picture: CVPixelBuffer) throws -> [Float] {
        let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: picture)])
        guard let values = try model.prediction(from: input).featureValue(for: "embedding")?.multiArrayValue else { throw Failure.noAnswer }
        return (0..<values.count).map { values[$0].floatValue }
    }

    /// 正方形に潰した絵（nil は何も描かない絵）
    private static func square(_ image: CGImage?) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferCGBitmapContextCompatibilityKey: true,
                             kCVPixelBufferIOSurfacePropertiesKey: [String: String]()] as [CFString: Any] as CFDictionary, &made)
        guard let made, let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw Failure.unreadable }
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(made), width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw Failure.unreadable }
        if let image {
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return made
    }
}
