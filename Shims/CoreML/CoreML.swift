// CoreML の模型（Linux で型検査するためだけのもの）。写真を特徴にする係（`PhotoFeatureModel`）が使う口の形だけを置く。
// 読み込みはいつも失敗する。名前と形は本物と同じ
import CoreVideo
import Foundation

public enum MLComputeUnits: Int { case cpuOnly, cpuAndGPU, all, cpuAndNeuralEngine }
public final class MLModelConfiguration {
    public init() {}
    public var computeUnits: MLComputeUnits = .all
}
public final class MLMultiArray {
    public var count: Int { 0 }
    public subscript(index: Int) -> NSNumber { 0 }
}
public final class MLFeatureValue {
    public init(pixelBuffer: CVPixelBuffer) {}
    public var multiArrayValue: MLMultiArray? { nil }
}
public protocol MLFeatureProvider {
    func featureValue(for featureName: String) -> MLFeatureValue?
}
public final class MLDictionaryFeatureProvider: MLFeatureProvider {
    public init(dictionary: [String: Any]) throws {}
    public func featureValue(for featureName: String) -> MLFeatureValue? { nil }
}
public final class MLModel {
    public init(contentsOf url: URL, configuration: MLModelConfiguration) throws { throw CocoaError(.featureUnsupported) }
    public func prediction(from input: MLFeatureProvider) throws -> MLFeatureProvider { throw CocoaError(.featureUnsupported) }
}
