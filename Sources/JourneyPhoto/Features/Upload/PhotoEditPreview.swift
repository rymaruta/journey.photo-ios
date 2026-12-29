import SwiftUI
import UIKit

/// 編集画面の見本を描く（Core Image・`PhotoRenderer`）。
///
/// - **画面に合う大きさに縮めて読む**（`PhotoRenderer.previewPixelSize`。原本をそのまま Core Image に渡さない）。
///   枠の大きさが取れるまでは読み始めない（`PhotoEditLoadSteps`）
/// - **描くのは画面の処理の外。** つまみを動かしている間も画面は止まらない
/// - **最新だけを描く**（`LatestOnlyQueue`）。描いている間に来た値は最後の1つだけ残し、途中の値は捨てる
/// - 画面用の写真と元の写真（無編集）を**先に出す**——長押しで即座に出すため、持っておく
/// - フィルムの見本は**その後で**、読んだ写真を縮めたものに強さ 1 で当てて1枚ずつ描く
///   （原本をもう一度デコードしない）。開いている組から先に描く（`PhotoFilmShelf.nextToDraw`）。
///   画面を閉じたら（`stop`）残りは描かない
/// - 写真を拡大している間だけ、大きめの絵（長い辺 `largePixels`）で描く。等倍に戻したら捨てる
@MainActor
final class PhotoEditPreview: ObservableObject {

    /// 「なし」の見本の鍵（画面の処理の外の描画からも読む）
    nonisolated static let noneKey = ""
    /// 拡大している間の絵の長い辺（画素）。細部は見え、メモリは1枚 20MB ほどで収まる
    nonisolated static let largePixels = 2400

    @Published private(set) var edited: UIImage?
    @Published private(set) var before: UIImage?
    @Published private(set) var thumbs: [String: UIImage] = [:]
    /// この写真の「おまかせ」（読み終えてから1回だけ決める。決まるまで nil）
    @Published private(set) var autoLook: PhotoLook?
    /// 光の分布。`showsLight` の間だけ数える（まだなら nil）
    @Published private(set) var light: PhotoLightGraph?
    @Published private(set) var failed = false
    /// 編集後の絵を描けなかった（描けた絵がまだ無い間だけ立てる・`PhotoEditScreen.photoShown`）
    @Published private(set) var renderFailed = false
    /// 読んだ写真の大きさ（画素・向きを直した後）。切り抜きの枠の比を決める（`PhotoEditScreen.imageSize`）
    @Published private(set) var pixelSize: PhotoEditScreen.PixelSize?

    /// 光の分布を数えるか（「くわしく」のときだけ）
    var showsLight = false {
        didSet { if showsLight, !oldValue { redraw() } }
    }
    /// 白く飛んだ所と黒くつぶれた所を、見本に色で示すか（`PhotoClipMarks`。書き出しには入らない）
    var marksClipping = false {
        didSet { if marksClipping != oldValue { redraw() } }
    }
    /// 開いている組と自分のフィルム（見本を描く順）
    private var shelf = PhotoFilmShelf.recommended
    private var ownFilms: [OwnPhotoFilm] = []

    /// 読んだ写真（`PhotoRenderer.Loaded` は Core Image の画像を持つ。描くときは読むだけ）
    private final class Box: @unchecked Sendable {
        let loaded: PhotoRenderer.Loaded
        init(_ loaded: PhotoRenderer.Loaded) { self.loaded = loaded }
        var longSide: CGFloat { max(loaded.image.extent.width, loaded.image.extent.height) }
    }

    private var box: Box?
    /// 見本用に縮めたもの
    private var small: Box?
    /// 拡大している間の大きめの写真と、画面用の「編集前」（等倍に戻したときに使う）
    private var large: Box?
    private var plainBefore: UIImage?
    private var enlarging: Task<Void, Never>?
    private var enlargeSteps = PhotoEnlargeSteps()
    private var source: (@Sendable () -> Data)?
    /// 読み込みの順番（純・`PhotoEditLoadSteps`）
    private var steps = PhotoEditLoadSteps()
    /// 写真を読んで見本を描く仕事。画面を閉じたら取り消す
    private var loading: Task<Void, Never>?
    private var queue = LatestOnlyQueue<PhotoEditScreen.PreviewJob>()
    /// いちばん新しい値（読み終わる前に来た値も。大きさを替えたときに描き直す）
    private var latest: PhotoEditScreen.PreviewJob?

    /// 枠の大きさが来るたびに呼ぶ。**始めるのは1回だけ**（大きさが 0 の回は何もしない）
    func start(source: @escaping @Sendable () -> Data, box size: CGSize, scale: Double, thumbPoints: Double,
               current: PhotoEditScreen.PreviewJob, shelf: PhotoFilmShelf, own: [OwnPhotoFilm]) {
        if latest == nil { latest = current }
        guard let pixels = steps.sized(box: size, scale: scale) else { return }
        let run = steps.run
        failed = false
        self.source = source
        self.shelf = shelf
        ownFilms = own
        // 見本は正方形を埋める（fill）。2:1 の写真でも短い辺が足りるよう倍を読む
        let thumbPixels = Int((thumbPoints * scale * 2).rounded(.up))
        loading?.cancel()
        loading = Task { [weak self] in
            // 1. 画面用の写真と、長押しで出す「編集前」（元の写真・無編集。`PhotoEditScreen.Press` の注記）
            let first = await Self.load(source, pixels: pixels)
            guard let self, !Task.isCancelled else { return }
            guard self.steps.photoLoaded(first != nil, run: run), let first else {
                if self.steps.phase == .failed { self.failed = true }
                return
            }
            self.box = first.0
            self.before = first.1
            self.plainBefore = first.1
            let extent = first.0.loaded.image.extent
            self.pixelSize = .init(width: Double(extent.width), height: Double(extent.height))
            self.redraw()
            // 読み終える前に広げていたら、ここで大きめの絵を読む
            self.loadLarge()
            // 2. 「おまかせ」を決め、フィルムの見本を描く。どちらも読んだ写真から（デコードし直さない）
            let loaded = first.0
            let ready = await Task.detached(priority: .utility) {
                (PhotoRenderer.shared.autoLook(for: loaded.loaded),
                 Box(PhotoRenderer.downscaled(loaded.loaded, maxPixelSize: thumbPixels)))
            }.value
            guard !Task.isCancelled, self.steps.acceptsThumb(run: run) else { return }
            self.autoLook = ready.0
            self.small = ready.1
            await self.drawThumbs(run: run)
        }
    }

    /// 画面を閉じた。読み込み・見本の残りを取り消す
    func stop() {
        steps.disappeared()
        loading?.cancel()
        loading = nil
        showsLarge(false)
    }

    /// 写真を縮めて読み、無編集の絵も描く（画面の処理の外で）。読めなければ nil。
    /// 呼んだ仕事が取り消されたら、次の重い所（読む、描く）の前で抜ける
    private nonisolated static func load(_ source: @escaping @Sendable () -> Data, pixels: Int) async -> (Box, UIImage?)? {
        let work = Task.detached(priority: .userInitiated) { () -> (Box, UIImage?)? in
            guard !Task.isCancelled, let full = PhotoRenderer.load(data: source(), maxPixelSize: pixels),
                  !Task.isCancelled else { return nil }
            return (Box(full), PhotoRenderer.shared.preview(.identity, loaded: full).map { UIImage(cgImage: $0) })
        }
        // `detached` には外側の取り消しが伝わらないので、渡す
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    // MARK: - フィルムの見本

    /// 開いている組が替わった、自分のフィルムが増えた・減った。描いていない見本があれば、開いている組から先に描く
    func shows(_ shelf: PhotoFilmShelf, own: [OwnPhotoFilm]) {
        self.shelf = shelf
        ownFilms = own
        guard steps.moreThumbs() else { return }
        let run = steps.run
        loading = Task { [weak self] in await self?.drawThumbs(run: run) }
    }

    /// 1枚ずつ描いて出す。次の1枚は毎回決め直す（途中で組を替えたら、その組を先に）
    private func drawThumbs(run: Int) async {
        var skipped = Set<String>()
        while let small, let item = PhotoFilmShelf.nextToDraw(opening: shelf, own: ownFilms, done: skipped.union(thumbs.keys)) {
            guard let recipe = item.thumbRecipe(auto: autoLook) else {
                skipped.insert(item.id)
                continue
            }
            let image = await Task.detached(priority: .utility) {
                PhotoRenderer.shared.preview(recipe, loaded: small.loaded).map { UIImage(cgImage: $0) }
            }.value
            guard !Task.isCancelled, steps.acceptsThumb(run: run) else { return }
            if let image { thumbs[item.id] = image } else { skipped.insert(item.id) }
        }
        steps.thumbsDrawn(run: run)
    }

    // MARK: - 拡大

    /// 指を離したときに拡大しているか（`true`）・等倍か。拡大している間は大きめの絵で描き、戻したら捨てる。
    /// 元がそれより小さい写真では替えない（細部が増えない）。始める順番は `PhotoEnlargeSteps`（同時に1本だけ）
    func showsLarge(_ on: Bool) {
        enlargeSteps.want(on)
        guard on else {
            enlarging?.cancel()
            guard large != nil else { return }
            large = nil
            before = plainBefore
            redraw()
            return
        }
        loadLarge()
    }

    private func loadLarge() {
        guard let box, let source,
              enlargeSteps.begins(ready: box.longSide < CGFloat(Self.largePixels)) else { return }
        enlarging = Task { [weak self] in
            let next = await Self.load(source, pixels: Self.largePixels)
            guard let self else { return }
            self.enlarging = nil
            let larger = next.map { $0.0.longSide > box.longSide } ?? false
            switch self.enlargeSteps.finished(larger: larger, cancelled: Task.isCancelled) {
            case .use:
                guard let next else { return }
                self.large = next.0
                self.before = next.1 ?? self.plainBefore
                self.redraw()
            case .again: self.loadLarge()
            case .discard: break
            }
        }
    }

    // MARK: - 白い所を選ぶ

    /// 写真の `point`（見えている写真の割合・左上が原点）が灰色になる色温度と色かぶり。合わせられなければ nil
    func whiteBalance(at point: CGPoint, geometry: PhotoGeometry) async -> PhotoWhiteBalance.Answer? {
        guard let box else { return nil }
        return await Task.detached(priority: .userInitiated) {
            PhotoRenderer.shared.whiteBalance(at: point, geometry: geometry, loaded: box.loaded)
        }.value
    }

    // MARK: - 範囲を探す

    /// 元の写真から人か空を探す
    func findRegion(_ kind: PhotoRegion.Kind) async -> PhotoRegionSearch {
        guard let box else { return .failed }
        return await Task.detached(priority: .userInitiated) {
            PhotoRenderer.shared.findRegion(kind, in: box.loaded)
        }.value
    }

    // MARK: - 編集後の絵

    /// 描いてほしい値。描いている最中なら最新だけを待たせる
    func request(_ next: PhotoEditScreen.PreviewJob) {
        latest = next
        guard box != nil else { return }
        if let job = queue.submit(next) { run(job) }
    }

    /// 同じ値を描き直す（写真を読み終えた、大きさを替えた、光の分布を出した）
    private func redraw() {
        if let latest { request(latest) }
    }

    private func run(_ job: PhotoEditScreen.PreviewJob) {
        guard let box = large ?? box else { return }
        // 色で示している間は、印も光の分布も出さない（示した色を数えてしまう。消したときに描き直す）
        let counts = showsLight && job.tint == nil, marks = marksClipping && job.tint == nil
        Task { [weak self] in
            let drawn = await Task.detached(priority: .userInitiated) { () -> (UIImage, PhotoLightGraph?)? in
                PhotoRenderer.shared.preview(job.recipe, loaded: box.loaded, tint: job.tint).map { image in
                    (UIImage(cgImage: marks ? PhotoRenderer.markingClipped(image) ?? image : image),
                     counts ? PhotoRenderer.lightStats(of: image)?.graph() : nil)
                }
            }.value
            guard let self else { return }
            // 描き終えた絵は出してよい（表示中の絵より新しい）。待っていた最新があれば続けて描く
            if let drawn {
                self.edited = drawn.0
                self.renderFailed = false
                if let light = drawn.1 { self.light = light }
            } else if self.edited == nil {
                // 最初の絵を描けなかった。スピナーを回し続けない（元の写真に添えて知らせる）
                self.renderFailed = true
            }
            if let next = self.queue.finish() { self.run(next) }
        }
    }
}
