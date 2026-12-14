import SwiftUI
import UIKit

/// 編集画面の見本を描く（Core Image・`PhotoRenderer`）。
///
/// - **画面に合う大きさに縮めて読む**（`PhotoRenderer.previewPixelSize`。原本をそのまま Core Image に渡さない）。
///   枠の大きさが取れるまでは読み始めない（`PhotoEditLoadSteps`）
/// - **描くのは画面の処理の外。** つまみを動かしている間も画面は止まらない
/// - **最新だけを描く**（`LatestOnlyQueue`）。描いている間に来た値は最後の1つだけ残し、途中の値は捨てる
/// - 画面用の写真と元の写真（無編集）を**先に出す**——長押しで即座に出すため、持っておく
/// - プリセットの見本（64pt）は**その後で**、読んだ写真を縮めたものに強さ 1 で当てて1枚ずつ描く
///   （原本をもう一度デコードしない）。画面を閉じたら（`stop`）残りは描かない
@MainActor
final class PhotoEditPreview: ObservableObject {

    /// 「なし」の見本の鍵（画面の処理の外の描画からも読む）
    nonisolated static let noneKey = ""

    @Published private(set) var edited: UIImage?
    @Published private(set) var before: UIImage?
    @Published private(set) var thumbs: [String: UIImage] = [:]
    @Published private(set) var failed = false
    /// 編集後の絵を描けなかった（描けた絵がまだ無い間だけ立てる・`PhotoEditScreen.photoShown`）
    @Published private(set) var renderFailed = false
    /// 読んだ写真の大きさ（画素・向きを直した後）。切り抜きの枠の比を決める（`PhotoEditScreen.imageSize`）
    @Published private(set) var pixelSize: PhotoEditScreen.PixelSize?

    /// 読んだ写真（`PhotoRenderer.Loaded` は Core Image の画像を持つ。描くときは読むだけ）
    private final class Box: @unchecked Sendable {
        let loaded: PhotoRenderer.Loaded
        init(_ loaded: PhotoRenderer.Loaded) { self.loaded = loaded }
    }

    private var box: Box?
    /// 読み込みの順番（純・`PhotoEditLoadSteps`）
    private var steps = PhotoEditLoadSteps()
    /// 写真を読んで見本を描く仕事。画面を閉じたら取り消す
    private var loading: Task<Void, Never>?
    private var queue = LatestOnlyQueue<PhotoRecipe>()
    /// 読み終わる前に来た最新の値
    private var waiting: PhotoRecipe?

    /// 枠の大きさが来るたびに呼ぶ。**始めるのは1回だけ**（大きさが 0 の回は何もしない）
    func start(source: @escaping @Sendable () -> Data, box size: CGSize, scale: Double, thumbPoints: Double,
               current: PhotoRecipe) {
        if waiting == nil, box == nil { waiting = current }
        guard let pixels = steps.sized(box: size, scale: scale) else { return }
        let run = steps.run
        failed = false
        // 見本は 64pt の正方形を埋める（fill）。2:1 の写真でも短い辺が足りるよう倍を読む
        let thumbPixels = Int((thumbPoints * scale * 2).rounded(.up))
        loading?.cancel()
        loading = Task { [weak self] in
            // 1. 画面用の写真と、長押しで出す「編集前」（元の写真・無編集。`PhotoEditScreen.Press` の注記）
            let first = await Task.detached(priority: .userInitiated) { () -> (Box, UIImage?)? in
                guard let full = PhotoRenderer.load(data: source(), maxPixelSize: pixels) else { return nil }
                return (Box(full), PhotoRenderer.shared.preview(.identity, loaded: full).map { UIImage(cgImage: $0) })
            }.value
            guard let self, !Task.isCancelled else { return }
            guard self.steps.photoLoaded(first != nil, run: run), let first else {
                if self.steps.phase == .failed { self.failed = true }
                return
            }
            self.box = first.0
            self.before = first.1
            let extent = first.0.loaded.image.extent
            self.pixelSize = .init(width: Double(extent.width), height: Double(extent.height))
            if let waiting = self.waiting {
                self.waiting = nil
                self.request(waiting)
            }
            // 2. プリセットの見本。読んだ写真を縮めて（デコードし直さない）、1枚ずつ描いて出す
            let loaded = first.0
            let small = await Task.detached(priority: .utility) {
                Box(PhotoRenderer.downscaled(loaded.loaded, maxPixelSize: thumbPixels))
            }.value
            for key in PhotoEditLoadSteps.thumbOrder {
                guard !Task.isCancelled, self.steps.acceptsThumb(run: run) else { return }
                let recipe = key == Self.noneKey ? PhotoRecipe.identity
                                                 : PhotoRecipe(preset: .init(id: key, strength: 1))
                let image = await Task.detached(priority: .utility) {
                    PhotoRenderer.shared.preview(recipe, loaded: small.loaded).map { UIImage(cgImage: $0) }
                }.value
                guard !Task.isCancelled, self.steps.acceptsThumb(run: run) else { return }
                if let image { self.thumbs[key] = image }
            }
            self.steps.thumbsDrawn(run: run)
        }
    }

    /// 画面を閉じた。読み込み・見本の残りを取り消す
    func stop() {
        steps.disappeared()
        loading?.cancel()
        loading = nil
    }

    /// 描いてほしい値。描いている最中なら最新だけを待たせる
    func request(_ recipe: PhotoRecipe) {
        guard box != nil else {
            waiting = recipe
            return
        }
        if let job = queue.submit(recipe) { run(job) }
    }

    private func run(_ recipe: PhotoRecipe) {
        guard let box else { return }
        Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) {
                PhotoRenderer.shared.preview(recipe, loaded: box.loaded).map { UIImage(cgImage: $0) }
            }.value
            guard let self else { return }
            // 描き終えた絵は出してよい（表示中の絵より新しい）。待っていた最新があれば続けて描く
            if let image {
                self.edited = image
                self.renderFailed = false
            } else if self.edited == nil {
                // 最初の絵を描けなかった。スピナーを回し続けない（元の写真に添えて知らせる）
                self.renderFailed = true
            }
            if let next = self.queue.finish() { self.run(next) }
        }
    }
}
