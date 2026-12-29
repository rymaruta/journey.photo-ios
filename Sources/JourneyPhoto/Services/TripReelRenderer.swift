import Foundation
#if !os(Linux)
import UIKit
import AVFoundation
import ImageIO
#endif

/// 旅の縦の動画（`TripReel`）を mp4 に書き出す（2026-12-13 判断・次のおすすめ6案の案2）。
///
/// 1コマずつ CoreGraphics で描いて `AVAssetWriter` に渡す（H.264・1080×1920・30コマ/秒・15秒・音なし）。
/// 字と写真は旅をストーリーにの絵と同じ部品で描く（`TravelStoryRenderer` の明朝・字・写真の読み方）。
/// 真鍮は黒の地の上だけ（地図の線と点、終わりの一文）。写真の上の字は白。
///
/// **EXIF の位置は残らない**（写真を描き直して動画にするので、元の付帯情報を引き継がない）。
/// 重いので画面の処理の外で呼ぶ（`TripReelView`）。取り消されたら書きかけのファイルを消す
enum TripReelRenderer {

    enum Failure: Error, Equatable {
        /// この端末では作れない（Linux の模型）
        case unavailable
        /// 写真が足りない（読めなかった）
        case photos
        /// 書き出しに失敗した
        case writer
    }

    /// 一時ファイルの名前の頭（残った物は `TempFileSweep` が片づける）
    static let temporaryPrefix = "trip-reel-"

    /// 次のコマを受け取れるようになるまで待つ。**書き出しが止まっていたら待たずに失敗にする**（裏へ回った間に OS が止めた、
    /// 空きが足りない）。止まった書き出しは受け取れるように戻らないので、待つと「動画を作っています」のまま終わらない
    static func waitForRoom(isReady: () -> Bool, isWriting: () -> Bool) async throws {
        while !isReady() {
            guard isWriting() else { throw Failure.writer }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    #if os(Linux)
    static func render(_ plan: TripReel.Plan, photos: [Data?], name: String,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        throw Failure.unavailable
    }
    #else
    /// - Parameters:
    ///   - photos: `plan.shots` と同じ順の写真（読めなかった写真は nil。その写真は飛ばす）
    ///   - name: 一時ファイルの名前（旅ごとに同じ名前を上書きする。端末に溜めない）
    static func render(_ plan: TripReel.Plan, photos: [Data?], name: String,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        var shots: [TripReel.Plan.Shot] = []
        var images: [UIImage] = []
        for (shot, data) in zip(plan.shots, photos) {
            guard let data, let image = decode(data) else { continue }
            shots.append(shot)
            images.append(image)
        }
        guard shots.count >= TripReel.minimumPhotos else { throw Failure.photos }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(temporaryPrefix)\(safe(name)).mp4")
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: TripReel.width,
            AVVideoHeightKey: TripReel.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 8_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: TripReel.width,
            kCVPixelBufferHeightKey as String: TripReel.height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        guard writer.canAdd(input) else { throw Failure.writer }
        writer.add(input)
        guard writer.startWriting() else { throw Failure.writer }
        writer.startSession(atSourceTime: .zero)

        let scene = Scene(plan: plan, shots: shots, images: images)
        let count = TripReel.frameCount
        do {
            for frame in 0..<count {
                try Task.checkCancellation()
                try await waitForRoom(isReady: { input.isReadyForMoreMediaData }, isWriting: { writer.status == .writing })
                guard let pool = adaptor.pixelBufferPool else { throw Failure.writer }
                var made: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                guard let buffer = made else { throw Failure.writer }
                let time = Double(frame) / Double(TripReel.fps)
                guard draw(scene, at: time, into: buffer),
                      adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame),
                                                                           timescale: CMTimeScale(TripReel.fps)))
                else { throw Failure.writer }
                progress(Double(frame + 1) / Double(count))
            }
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: url)
            throw Failure.writer
        }
        return url
    }

    // MARK: - 読む

    /// 写真を縮めて読む（1コマごとに描き直すので、1080 の絵に要る大きさまで・向きは直す）
    static func decode(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2100,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        return image.size.width > 0 && image.size.height > 0 ? image : nil
    }

    private static func safe(_ name: String) -> String {
        String(name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }.prefix(60))
    }

    // MARK: - 描く

    private struct Scene {
        let plan: TripReel.Plan
        let shots: [TripReel.Plan.Shot]
        let images: [UIImage]
        let segments: [TripReel.Segment]
        let endImages: [UIImage]

        init(plan: TripReel.Plan, shots: [TripReel.Plan.Shot], images: [UIImage]) {
            self.plan = plan
            self.shots = shots
            self.images = images
            segments = TripReel.timeline(photoCount: shots.count, hasMap: !plan.stops.isEmpty)
            endImages = TravelStory.filmPicks(images)
        }
    }

    private static let canvas = CGSize(width: TripReel.width, height: TripReel.height)
    private static let margin: CGFloat = 96
    /// 地図の地（板 ReelMake の `#0f1416`）
    private static let mapGround = UIColor(red: 0x0F / 255, green: 0x14 / 255, blue: 0x16 / 255, alpha: 1)
    private static var brass: UIColor { SignatureShareCardRenderer.brass }

    /// 1コマを描く。UIKit と同じ向き（左上が原点）にしてから描く
    private static func draw(_ scene: Scene, at time: Double, into buffer: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let cg = CGContext(data: CVPixelBufferGetBaseAddress(buffer),
                                 width: TripReel.width, height: TripReel.height, bitsPerComponent: 8,
                                 bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                 space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
                                     | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return false }
        cg.translateBy(x: 0, y: canvas.height)
        cg.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(cg)
        defer { UIGraphicsPopContext() }

        cg.setFillColor(UIColor.black.cgColor)
        cg.fill(CGRect(origin: .zero, size: canvas))
        guard let position = TripReel.position(at: time, in: scene.segments) else { return true }
        let index = position.index, progress = position.progress
        let segment = scene.segments[index]
        let alpha = TripReel.fadeIn(index: index, segment: segment, at: time)
        if alpha < 1 {
            // 前の場面の終わりの上に重ねる
            drawScene(scene, segment: scene.segments[index - 1], progress: 1, cg)
            cg.saveGState()
            cg.setAlpha(alpha)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
            drawScene(scene, segment: segment, progress: progress, cg)
            cg.endTransparencyLayer()
            cg.restoreGState()
        } else {
            drawScene(scene, segment: segment, progress: progress, cg)
        }
        return true
    }

    private static func drawScene(_ scene: Scene, segment: TripReel.Segment, progress: Double, _ cg: CGContext) {
        switch segment.scene {
        case .map: drawMap(scene.plan, progress: progress, cg)
        case .photo(let index): drawPhoto(scene.images[index], shot: scene.shots[index], progress: progress, cg)
        case .end: drawEnd(scene.plan, images: scene.endImages, cg)
        }
    }

    /// 地図の線: 暗い地に、真鍮の線で点を順につなぐ。点に着いたら地名を出す
    private static func drawMap(_ plan: TripReel.Plan, progress: Double, _ cg: CGContext) {
        cg.setFillColor(mapGround.cgColor)
        cg.fill(CGRect(origin: .zero, size: canvas))
        let width = canvas.width - margin * 2
        TravelStoryRenderer.text(plan.eyebrow, font: TravelStoryRenderer.sans(32, .semibold, digits: true),
                                 color: brass, kern: 0.08, at: CGPoint(x: margin, y: 236), maxWidth: width)
        TravelStoryRenderer.text(plan.title, font: TravelStoryRenderer.mincho(84), color: .white,
                                 at: CGPoint(x: margin, y: 292), maxWidth: width)

        let points = TripReel.mapPoints(count: plan.stops.count).map {
            CGPoint(x: $0.x * canvas.width, y: $0.y * canvas.height)
        }
        let drawn = TripReel.drawnSegments(progress: progress, stops: points.count)
        if points.count > 1 {
            let line = UIBezierPath()
            line.move(to: points[0])
            for index in 1..<points.count {
                let reach = drawn - Double(index - 1)
                guard reach > 0 else { break }
                let from = points[index - 1], to = points[index]
                let t = CGFloat(min(1, reach))
                line.addLine(to: CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            }
            brass.setStroke()
            line.lineWidth = 6
            line.lineCapStyle = .round
            line.lineJoinStyle = .round
            line.stroke()
        }
        for (index, point) in points.enumerated() {
            // 点に着いてから 0.35 区間で地名を出す
            let shown = CGFloat(min(1, max(0, (drawn - Double(index) + 0.35) / 0.35)))
            let dot = CGRect(x: point.x - 15, y: point.y - 15, width: 30, height: 30)
            cg.setFillColor(mapGround.cgColor)
            cg.fillEllipse(in: dot)
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.3).cgColor)
            cg.setLineWidth(3)
            cg.strokeEllipse(in: dot.insetBy(dx: 1.5, dy: 1.5))
            guard shown > 0 else { continue }
            cg.setFillColor(brass.withAlphaComponent(shown).cgColor)
            cg.fillEllipse(in: dot)
            let font = TravelStoryRenderer.sans(40, .semibold)
            let left = point.x < canvas.width / 2
            let room = left ? point.x - 36 - 72 : canvas.width - point.x - 36 - 72
            let originX = left ? 72 : point.x + 36
            TravelStoryRenderer.text(plan.stops[index], font: font, color: UIColor.white.withAlphaComponent(shown),
                                     at: CGPoint(x: originX, y: point.y - font.lineHeight / 2), maxWidth: room,
                                     align: left ? .right : .left)
        }
    }

    /// 写真: 枠いっぱいに敷いて、ゆっくり寄せる。下を暗くして日と場所を白で
    private static func drawPhoto(_ image: UIImage, shot: TripReel.Plan.Shot, progress: Double, _ cg: CGContext) {
        let zoom = CGFloat(TripReel.zoom(progress: progress))
        let size = CGSize(width: canvas.width * zoom, height: canvas.height * zoom)
        let rect = CGRect(x: (canvas.width - size.width) / 2, y: (canvas.height - size.height) / 2,
                          width: size.width, height: size.height)
        cg.saveGState()
        cg.clip(to: CGRect(origin: .zero, size: canvas))
        TravelStoryRenderer.fill(image, in: rect, cg)
        cg.restoreGState()
        TravelStoryRenderer.shade(cg, from: canvas.height * 0.55, to: canvas.height, alpha0: 0, alpha1: 0.72)
        let width = canvas.width - margin * 2
        TravelStoryRenderer.text(TripReel.dayLabel(shot.day), font: TravelStoryRenderer.sans(32, .semibold, digits: true),
                                 color: UIColor.white.withAlphaComponent(0.78), kern: 0.08,
                                 at: CGPoint(x: margin, y: canvas.height - 330), maxWidth: width)
        if !shot.place.isEmpty {
            TravelStoryRenderer.text(shot.place, font: TravelStoryRenderer.mincho(80), color: .white,
                                     at: CGPoint(x: margin, y: canvas.height - 280), maxWidth: width)
        }
    }

    /// 終わり: 黒地に写真を3枚、題、一文（真鍮）
    private static func drawEnd(_ plan: TripReel.Plan, images: [UIImage], _ cg: CGContext) {
        let gap: CGFloat = 24
        let count = CGFloat(max(1, images.count))
        let tileWidth = min(264, (canvas.width - margin * 2 - gap * (count - 1)) / count)
        let tileHeight = tileWidth * 4 / 3
        let rowWidth = tileWidth * count + gap * (count - 1)
        var x = (canvas.width - rowWidth) / 2
        for image in images {
            let rect = CGRect(x: x, y: 560, width: tileWidth, height: tileHeight)
            cg.saveGState()
            cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 12).cgPath)
            cg.clip()
            TravelStoryRenderer.fill(image, in: rect, cg)
            cg.restoreGState()
            x += tileWidth + gap
        }
        let width = canvas.width - margin * 2
        TravelStoryRenderer.text(plan.title, font: TravelStoryRenderer.mincho(72), color: .white,
                                 at: CGPoint(x: margin, y: 560 + tileHeight + 96), maxWidth: width, align: .center)
        TravelStoryRenderer.text(TripReel.endNote, font: TravelStoryRenderer.sans(34, .medium), color: brass,
                                 at: CGPoint(x: margin, y: 560 + tileHeight + 212), maxWidth: width, align: .center)
    }
    #endif
}
