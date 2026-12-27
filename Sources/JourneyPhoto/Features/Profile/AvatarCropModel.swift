import SwiftUI
import UIKit
import Combine

/// アイコンを選ぶ画面の、選んだ写真の読み込みと切り抜きの位置（2026-12-27 判断、札 #1099）。
///
/// 前は、候補を押すと印だけ先に移り、読めなくても前の写真のまま「完了」できた。
/// 決められるのは、いま印の付いている写真を読めたときだけ（`ready`）。続けて押したら前の読み込みを取り消し、最後の1枚だけを出す
@MainActor
final class AvatarCropModel: ObservableObject {

    enum Source: Equatable {
        case photo(String)
        /// 端末の写真から選んだ1枚
        case device
    }

    enum Phase: Equatable { case idle, loading, ready, failed }

    /// 印の付いている写真
    @Published private(set) var selected: Source?
    @Published private(set) var phase: Phase = .idle
    /// 丸に出している絵。読んでいる間は前の絵を薄く残し、読めなければ消す
    @Published private(set) var image: UIImage?
    /// 大きさと位置（写真が替わったら元に戻す）
    @Published var zoom: Double = 1
    @Published var offset: CGSize = .zero
    private(set) var zoomBase: Double = 1
    private(set) var offsetBase: CGSize = .zero

    /// 決めてよい絵（印の付いた写真を読めたときだけ）。動かせるのもこの間だけ
    var ready: UIImage? { phase == .ready ? image : nil }

    typealias Fetch = @MainActor () async throws -> Data
    private let prepare: @Sendable (Data) async throws -> UIImage
    private var task: Task<Void, Never>?
    /// 最後に押した1枚の番号（遅れて届いた前の写真を出さない）
    private var serial = 0
    /// 「もう一度」でやり直す取り方
    private var lastFetch: Fetch?

    init(prepare: @escaping @Sendable (Data) async throws -> UIImage = AvatarCropModel.prepareImage) {
        self.prepare = prepare
    }

    deinit { task?.cancel() }

    /// 位置情報を落とした JPEG にしてから扱う（端末から選ぶ流れと同じ `ImagePreparer`）
    nonisolated static func prepareImage(_ data: Data) async throws -> UIImage {
        let prepared = try await Task.detached(priority: .userInitiated) {
            try ImagePreparer.prepare(data: data, fileName: "profile").data
        }.value
        guard let image = UIImage(data: prepared) else { throw ProfileImageFromPhoto.Failure.unreadable }
        return image
    }

    /// 選ぶ。**同じ写真をもう一度押しても、読み直したり位置を戻したりしない**（読めなかったときだけ読み直す）
    func select(_ photo: Photo) {
        let source = Source.photo(photo.id)
        guard source != selected || phase == .failed else { return }
        let url = photo.detailImageURL
        pick(source) {
            guard let url else { throw ProfileImageFromPhoto.Failure.unreadable }
            return try await ProfileImageFromPhoto.download(url)
        }
    }

    func pick(_ source: Source, fetch: @escaping Fetch) {
        selected = source
        lastFetch = fetch
        load(fetch)
    }

    func retry() {
        guard phase == .failed, let lastFetch else { return }
        load(lastFetch)
    }

    private func load(_ fetch: @escaping Fetch) {
        task?.cancel()
        serial += 1
        let mine = serial
        phase = .loading
        task = Task { [weak self, prepare] in
            let loaded: UIImage?
            do {
                loaded = try await prepare(try await fetch())
            } catch {
                loaded = nil
            }
            self?.finish(loaded, serial: mine)
        }
    }

    private func finish(_ loaded: UIImage?, serial mine: Int) {
        guard mine == serial else { return }
        image = loaded
        phase = loaded == nil ? .failed : .ready
        zoom = 1
        zoomBase = 1
        offset = .zero
        offsetBase = .zero
    }

    // MARK: 動かす

    func drag(by translation: CGSize, side: Double) {
        guard let ready else { return }
        offset = AvatarCropMath.clamp(offset: CGSize(width: offsetBase.width + translation.width,
                                                     height: offsetBase.height + translation.height),
                                      zoom: zoom, image: ready.size, side: side)
    }

    func magnify(by scale: Double, side: Double) {
        guard let ready else { return }
        zoom = min(AvatarCropMath.maxZoom, max(1, zoomBase * scale))
        offset = AvatarCropMath.clamp(offset: offset, zoom: zoom, image: ready.size, side: side)
    }

    /// 指を離した（つまんでいる途中なら、大きさの元は変えない）
    func endDrag() { offsetBase = offset }

    func endMagnify() {
        zoomBase = zoom
        offsetBase = offset
    }
}
