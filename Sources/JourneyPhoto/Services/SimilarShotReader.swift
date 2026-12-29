import Foundation
import ImageIO
import Photos
import UIKit
import Vision

/// 似た写真を束ねるために、旅の写真を読む（`SimilarShots`・2026-12-22）。
///
/// **端末の中だけ・通信なし・費用0円。** 小さな縮小の絵を Apple の Vision に渡し、見た目の特徴（似ているか）と
/// 顔の写り具合を受け取る。iCloud にしか無い写真は落とさず、端末に在る縮小だけを読む。
///
/// 重くしない:
/// - 近い時間に別の1枚がある写真だけを読む（`SimilarShots.candidates`・最大 `photoLimit` 枚）
/// - 顔は、束になった写真だけを読む
/// - `seconds` 秒を超えたらやめる。見た目を読み終えていなければ nil（呼ぶ側は今までの選び方のまま）
/// - 画面の処理の外の専用の列で（`offPool`）、`workers` 枚ずつ。画面を離れたら（呼んだ Task が取り消されたら）次の1枚へ進まない
///
/// 続けて撮ったばかりの写真（まだ端末の写真に入っていない）も、画像データから同じ読み方をする（`read(burst:)`）
enum SimilarShotReader {

    static let photoLimit = 200
    static let seconds: TimeInterval = 8
    private static let workers = 3
    /// 見た目とぶれを読む縮小の長い辺（画素）。顔は小さく写るので少し大きく
    private static let lookPixels: CGFloat = 512
    private static let facePixels: CGFloat = 768
    /// ぶれを比べる絵の長い辺。これより小さい縮小しか無い写真は、引き伸ばすとぶれて見えるので比べない
    private static let grayPixels = 320
    /// 顔として数える高さ（絵の高さに対する割合）。遠くの通りがかりの人は数えない
    private static let faceHeight: CGFloat = 0.06

    static func read(_ shots: [LibraryShot]) async -> SimilarShots.Reading? {
        if shots.contains(where: { DevelopPreview.isSample($0.id) }) { return DevelopPreview.similarReading(shots) }
        let job = Task.detached(priority: .userInitiated) { await work(shots) }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
    }

    private static func work(_ shots: [LibraryShot]) async -> SimilarShots.Reading? {
        let targets = SimilarShots.candidates(shots, limit: photoLimit)
        guard !targets.isEmpty else { return SimilarShots.Reading() }
        let deadline = Date().addingTimeInterval(seconds)
        // 1枚も読めないとき（絵が端末に無い・Vision が動かない）は「似た写真は無い」と決めつけない
        guard let looks = await readAll(targets.map(\.id), until: deadline, { await look($0, until: deadline) }),
              !looks.isEmpty else { return nil }
        var reading = SimilarShots.Reading(sharpness: looks.compactMapValues(\.sharpness))
        reading.groups = SimilarShots.groups(targets) { a, b in
            guard let a = looks[a], let b = looks[b] else { return nil }
            return distance(a.print, b.print)
        }
        // 時間が足りなければ、ぶれだけで1枚を選ぶ（顔は束の全部を読めたときだけ使う・`SimilarShots.best`）
        let grouped = reading.groups.flatMap { $0 }
        if let found = await readAll(grouped, until: deadline, { await faces($0, until: deadline) }) { reading.faces = found }
        return Task.isCancelled ? nil : reading
    }

    /// 続けて撮った写真を読む（`BurstShooting`）。みな1つの束とわかっているので、似ているかは読まず、ぶれと顔だけ。
    /// 読めなければ nil（呼ぶ側は1枚目を見せたまま）
    static func read(burst shots: [String: ComposeShot]) async -> SimilarShots.Reading? {
        let job = Task.detached(priority: .userInitiated) { () -> SimilarShots.Reading? in
            let ids = shots.keys.sorted()
            let deadline = Date().addingTimeInterval(seconds)
            guard let sharp = await readAll(ids, until: deadline, { id in
                await offPool(until: deadline) { _ in shots[id]?.image(pixels: Int(lookPixels))?.cgImage.flatMap(sharpness) }
            }), !sharp.isEmpty else { return nil }
            var reading = SimilarShots.Reading(sharpness: sharp)
            let found = await readAll(ids, until: deadline) { id in
                await offPool(until: deadline) { time in shots[id]?.image(pixels: Int(facePixels)).flatMap { faces(in: $0, time) } }
            }
            if let found { reading.faces = found }
            return Task.isCancelled ? nil : reading
        }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
    }

    /// `workers` 枚ずつ読む。時間切れ・取り消しなら nil
    private static func readAll<T: Sendable>(_ ids: [String], until deadline: Date,
                                          _ read: @escaping @Sendable (String) async -> T?) async -> [String: T]? {
        await withTaskGroup(of: (id: String, value: T?).self, returning: [String: T]?.self) { group in
            var waiting = ids.makeIterator()
            var found: [String: T] = [:]
            for _ in 0..<workers {
                guard let id = waiting.next() else { break }
                group.addTask { (id, await read(id)) }
            }
            while let done = await group.next() {
                found[done.id] = done.value
                guard !Task.isCancelled, Date() < deadline else {
                    group.cancelAll()
                    return nil
                }
                if let id = waiting.next() { group.addTask { (id, await read(id)) } }
            }
            return found
        }
    }

    /// 1枚の重い読み取り（同期）を、並行処理の共有の糸とは別の列で走らせる（2026-12-25）。共有の糸は CPU の数しか無く、
    /// `workers` 枚で占めると、ほかの画面の仕事まで待たせる（`MichiReadRunner` の注記と同じ）。`deadline` を過ぎたら途中でもやめる
    private static func offPool<T: Sendable>(until deadline: Date,
                                             _ work: @escaping @Sendable (MichiReadDeadline) -> T?) async -> T? {
        await MichiReadRunner.run(limit: max(0, deadline.timeIntervalSinceNow), qos: .utility, work)
    }

    // MARK: - 1枚を読む

    /// 見た目の特徴とぶれ。特徴は作ったあと変わらない読むだけの値なので、糸をまたいで渡してよい
    private struct Look: @unchecked Sendable {
        let print: VNFeaturePrintObservation
        let sharpness: Double?
    }

    private static func look(_ id: String, until deadline: Date) async -> Look? {
        guard let image = await thumbnail(id, pixels: lookPixels) else { return nil }
        return await offPool(until: deadline) { look(in: image, $0) }
    }

    private static func look(in image: UIImage, _ time: MichiReadDeadline) -> Look? {
        guard let pixels = image.cgImage else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        // 版2（iOS 17 から）の距離は 0〜2。`SimilarShots` の上限はこの版の数なので、版を決めておく
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        // 端に写った物も見る（真ん中だけを切り取らない）
        request.imageCropAndScaleOption = .scaleFill
        guard perform(request, on: image, pixels, time), let print = request.results?.first else { return nil }
        return Look(print: print, sharpness: sharpness(pixels))
    }

    private static func faces(_ id: String, until deadline: Date) async -> SimilarShots.Faces? {
        guard let image = await thumbnail(id, pixels: facePixels) else { return nil }
        return await offPool(until: deadline) { faces(in: image, $0) }
    }

    private static func faces(in image: UIImage, _ time: MichiReadDeadline) -> SimilarShots.Faces? {
        guard let pixels = image.cgImage else { return nil }
        let request = VNDetectFaceCaptureQualityRequest()
        guard perform(request, on: image, pixels, time) else { return nil }
        let grades = (request.results ?? []).filter { $0.boundingBox.height >= faceHeight }.map { Double($0.faceCaptureQuality ?? 0) }
        return SimilarShots.Faces(count: grades.count, lowest: grades.min() ?? 0)
    }

    private static func perform(_ request: VNRequest, on image: UIImage, _ pixels: CGImage, _ time: MichiReadDeadline) -> Bool {
        time.onCancel { request.cancel() }
        guard !time.isOver else { return false }
        let handler = VNImageRequestHandler(cgImage: pixels, orientation: orientation(image.imageOrientation), options: [:])
        return (try? handler.perform([request])) != nil
    }

    private static func distance(_ a: VNFeaturePrintObservation, _ b: VNFeaturePrintObservation) -> Double? {
        var far: Float = 0
        guard (try? a.computeDistance(&far, to: b)) != nil else { return nil }
        return Double(far)
    }

    /// 明るさだけの同じ大きさの絵に描き直して、はっきりしている度合いを量る
    private static func sharpness(_ image: CGImage) -> Double? {
        let long = max(image.width, image.height)
        guard long >= grayPixels else { return nil }
        let width = max(1, image.width * grayPixels / long), height = max(1, image.height * grayPixels / long)
        // 入れ物は文脈に持たせる（`data: nil`・`SpineToneMeter` と同じ）
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let raw = context.data else { return nil }
        let bytesPerRow = context.bytesPerRow
        let bytes = raw.bindMemory(to: UInt8.self, capacity: bytesPerRow * height)
        var gray: [UInt8] = []
        gray.reserveCapacity(width * height)
        for y in 0..<height {
            gray.append(contentsOf: UnsafeBufferPointer(start: UnsafePointer(bytes + y * bytesPerRow), count: width))
        }
        return SimilarShots.sharpness(gray: gray, width: width, height: height)
    }

    /// 端末に在る縮小の絵（iCloud から落とさない）。求める大きさが端末に無ければ、在るいちばん近い物
    private static func thumbnail(_ id: String, pixels: CGFloat) async -> UIImage? {
        guard !Task.isCancelled,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        if let image = await request(asset, pixels: pixels, mode: .highQualityFormat) { return image }
        return await request(asset, pixels: pixels, mode: .fastFormat)
    }

    private static func request(_ asset: PHAsset, pixels: CGFloat,
                                mode: PHImageRequestOptionsDeliveryMode) async -> UIImage? {
        let options = PHImageRequestOptions()
        // どちらの形も結果は1回だけ届く（`.opportunistic` は2回）
        options.deliveryMode = mode
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: pixels, height: pixels),
                                                  contentMode: .aspectFit, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    /// 向きの言い方を Vision の側へ直す（値の並びが違う）
    private static func orientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

/// 読んだ結果の控え（アプリを開いている間・直近の6つの旅）。同じ旅を開き直したら、待たずに束を出す
@MainActor
final class SimilarShotStore {

    static let shared = SimilarShotStore()

    private let memo = TripBookshelf.LimitedMemo<SimilarShots.Reading>(limit: 6)
    /// 読んでいる最中の旅。ホームの札が読んでいる間に見直しの画面を開いても、同じ写真を二重に読まない
    private var running: [String: Task<SimilarShots.Reading?, Never>] = [:]

    /// もう読んである結果（読みには行かない）
    func kept(for trip: LibraryTrip) -> SimilarShots.Reading? { memo.value(for: SimilarShots.memoKey(trip)) }

    /// 読めなかった・間に合わなかったら nil（控えない。次に開いたときにもう一度読む）。
    /// 途中で画面を離れても最後まで読んで控える（長くて `SimilarShotReader.seconds` 秒）
    func reading(for trip: LibraryTrip) async -> SimilarShots.Reading? {
        let key = SimilarShots.memoKey(trip)
        if let kept = memo.value(for: key) { return kept }
        let job = running[key] ?? Task { await SimilarShotReader.read(trip.shots) }
        running[key] = job
        let made = await job.value
        running[key] = nil
        if let made { memo.store(made, for: key) }
        return made
    }
}
