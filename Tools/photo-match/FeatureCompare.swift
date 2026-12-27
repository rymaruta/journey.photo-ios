// 写真の特徴を2つの作り方（Core ML の TinyCLIP・Apple の feature print 版2）で書き出す、測りだけの台本。アプリには入らない。
//   swiftc -O FeatureCompare.swift -o compare
//   ./compare probe <画像の置き場> <一覧.json> <.mlmodelc> <出力の置き場>   少ない枚数で、計算の置き場ごとの時間と値
//   ./compare bulk  <画像の置き場> <一覧.json> <.mlmodelc> <出力の置き場>   全部を1枚ずつ
// 一覧は [[鍵, 相対パス], …]
import CoreGraphics
import CoreML
import Foundation
import ImageIO
import Vision

struct Failure: Error, CustomStringConvertible { let description: String }

let args = CommandLine.arguments
let mode = args[1]
let root = URL(fileURLWithPath: args[2])
let list = try JSONDecoder().decode([[String]].self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
let modelURL = URL(fileURLWithPath: args[4])
let out = URL(fileURLWithPath: args[5])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

/// 長い辺 512 に縮めて読む（アプリと同じ読み方）
func picture(_ url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 512] as [CFString: Any] as CFDictionary)
    else { throw Failure(description: "読めない写真") }
    return image
}

/// 224×224 に潰した sRGB
func square(_ image: CGImage) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    CVPixelBufferCreate(nil, 224, 224, kCVPixelFormatType_32BGRA,
                        [kCVPixelBufferCGBitmapContextCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [String: String]()] as [CFString: Any] as CFDictionary, &made)
    guard let buffer = made else { throw Failure(description: "置き場を作れない") }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: 224, height: 224, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { throw Failure(description: "描く場を作れない") }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: 224, height: 224))
    return buffer
}

func tiny(_ model: MLModel, _ buffer: CVPixelBuffer) throws -> [Float] {
    let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: buffer)])
    guard let vector = try model.prediction(from: input).featureValue(for: "embedding")?.multiArrayValue else { throw Failure(description: "答えが無い") }
    return (0..<vector.count).map { vector[$0].floatValue }
}

func featurePrint(_ image: CGImage, cpu: Bool) throws -> [Float] {
    let request = VNGenerateImageFeaturePrintRequest()
    request.revision = VNGenerateImageFeaturePrintRequestRevision2
    request.imageCropAndScaleOption = .scaleFill
    if cpu {
        for (stage, devices) in try request.supportedComputeStageDevices {
            for device in devices { if case .cpu = device { request.setComputeDevice(device, for: stage) } }
        }
    }
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    guard let found = request.results?.first as? VNFeaturePrintObservation, found.elementType == .float else { throw Failure(description: "feature print の答えが無い") }
    return found.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
}

var times: [String: [Double]] = [:]
func timed<T>(_ name: String, _ work: () throws -> T) rethrows -> T {
    let start = Date()
    defer { times[name, default: []].append(Date().timeIntervalSince(start)) }
    return try work()
}
func load(_ units: MLComputeUnits, _ name: String) throws -> MLModel {
    let config = MLModelConfiguration()
    config.computeUnits = units
    return try timed("load-" + name) { try MLModel(contentsOf: modelURL, configuration: config) }
}
var files: [String: Data] = [:]
var keys: [String: [String]] = [:]
var errors: [String: String] = [:]
func keep(_ name: String, _ key: String, _ values: [Float]) {
    files[name, default: Data()].append(values.withUnsafeBytes { Data($0) })
    keys[name, default: []].append(key)
}
func attempt(_ name: String, _ key: String, _ work: () throws -> [Float]) {
    do { keep(name, key, try timed(name, work)) } catch { errors["\(name) \(key)"] = "\(error)" }
}
func save() throws {
    for (name, data) in files { try data.write(to: out.appendingPathComponent("\(name).f32")) }
    try JSONEncoder().encode(keys).write(to: out.appendingPathComponent("keys.json"))
    try JSONEncoder().encode(times).write(to: out.appendingPathComponent("times.json"))
    try JSONEncoder().encode(errors).write(to: out.appendingPathComponent("errors.json"))
}

if mode == "probe" {
    for device in MLComputeDevice.allComputeDevices { print("計算の置き場", device) }
    let probe = VNGenerateImageFeaturePrintRequest()
    print("feature print の版", VNGenerateImageFeaturePrintRequest.supportedRevisions.map { $0 }, "既定", probe.revision)
    let models: [(String, MLModel)] = [("cpu", try load(.cpuOnly, "cpu")), ("cpuane", try load(.cpuAndNeuralEngine, "cpuane"))]
    for row in list {
        try autoreleasepool {
            let image = try timed("read") { try picture(root.appendingPathComponent(row[1])) }
            let buffer = try timed("square") { try square(image) }
            for (name, model) in models { attempt("tiny-" + name, row[0]) { try tiny(model, buffer) } }
            attempt("fp2-default", row[0]) { try featurePrint(image, cpu: false) }
            attempt("fp2-cpu", row[0]) { try featurePrint(image, cpu: true) }
        }
    }
} else {
    let model = try load(.cpuAndNeuralEngine, "cpuane")
    let cpu = args.count > 6 && args[6] == "cpu"
    for (index, row) in list.enumerated() {
        autoreleasepool {
            do {
                let image = try timed("read") { try picture(root.appendingPathComponent(row[1])) }
                let buffer = try timed("square") { try square(image) }
                attempt("tiny", row[0]) { try tiny(model, buffer) }
                attempt("fp2", row[0]) { try featurePrint(image, cpu: cpu) }
            } catch { errors[row[0]] = "\(error)" }
        }
        if index % 1000 == 999 { print(index + 1, list.count, Date()); try save() }
    }
}
try save()
for (name, values) in times.sorted(by: { $0.key < $1.key }) {
    let sorted = values.sorted()
    print(name, "枚", values.count, "中央 ms", (sorted[values.count / 2] * 10000).rounded() / 10, "95% ms", (sorted[min(values.count - 1, values.count * 95 / 100)] * 10000).rounded() / 10,
          "最初 ms", (values[0] * 10000).rounded() / 10)
}
for (name, data) in files { print(name, "1枚の数", data.count / 4 / max(1, keys[name]!.count), "枚", keys[name]!.count) }
print("失敗", errors.count, errors.prefix(3))
if errors.count > list.count / 20 { exit(1) }
