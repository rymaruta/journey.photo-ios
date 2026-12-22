import SwiftUI
import Photos
import UIKit

/// 構図を重ねて撮るカメラの「前にこの近くで撮った自分の写真」（決まりは `AgainShot`・2026-12-22）。
///
/// 候補と、選んでいる1枚と、重ねる絵の読み込みだけを持つ。重ね方（濃さ、反転、動かす指、回す）は
/// カメラの今ある参考写真の道をそのまま使う（`ComposeGuideView.showReference`）
@MainActor
final class AgainPhotoModel: ObservableObject {

    @Published private(set) var candidates: [AgainShot.Candidate] = []
    @Published private(set) var index = 0
    /// 重ねる絵を読んでいる写真の id
    @Published private(set) var loadingId: String?
    /// カメラの参考写真として読んである1枚（別の写真を選んだら nil）
    @Published private(set) var overlaid: AgainShot.Candidate?

    /// 絵の読み込みの上限（秒・iCloud にしか無い写真を落とす間）。試験でだけ差し替える
    var loadTimeout: Double = 30
    /// 重ねる絵を読む口。試験でだけ差し替える
    var readImage: @Sendable (String) async -> UIImage? = { await AgainPhotoModel.read($0) }
    private var task: Task<Void, Never>?

    /// 札に出している1枚
    var current: AgainShot.Candidate? {
        candidates.isEmpty ? nil : candidates[ComposeGuide.normalized(index, count: candidates.count)]
    }

    /// 札の1枚が、参考写真として読んである1枚か
    var currentIsOverlaid: Bool { overlaid != nil && overlaid?.id == current?.id }

    /// 選んだ候補を受ける。**一度出したら替えない**（見ている札や選んだ1枚が、途中で別の写真に替わらない）
    func adopt(_ found: [AgainShot.Candidate]) {
        guard candidates.isEmpty else { return }
        candidates = found
        index = 0
    }

    /// 札を左右に払った・読み上げで送った。替わったら true
    func move(to next: Int) -> Bool {
        let next = ComposeGuide.normalized(next, count: candidates.count)
        guard !candidates.isEmpty, next != index else { return false }
        cancelLoading()
        index = next
        return true
    }

    /// 札の1枚の、重ねる絵を読む。読めたら（読めなければ nil で）1回だけ知らせる。読んでいる最中の同じ写真は受けない
    func load(_ done: @escaping @MainActor (UIImage?) -> Void) {
        guard let target = current, loadingId != target.id else { return }
        task?.cancel()
        loadingId = target.id
        let read = readImage
        let seconds = loadTimeout
        task = Task { [weak self] in
            let image = await AsyncTimeout.firstWithin(seconds: seconds) { () async -> UIImage? in
                await read(target.id)
            }
            guard let self, !Task.isCancelled, self.loadingId == target.id else { return }
            self.loadingId = nil
            if image != nil { self.overlaid = target }
            done(image)
        }
    }

    func cancelLoading() {
        task?.cancel()
        task = nil
        loadingId = nil
    }

    /// 参考写真が別の写真に替わった（写真ライブラリから選んだ）
    func release() {
        cancelLoading()
        overlaid = nil
    }

    nonisolated private static func read(_ id: String) async -> UIImage? {
        guard let data = await PhotoLibrary.imageData(for: id) else { return nil }
        return await Task.detached(priority: .userInitiated) { ReferencePhotoLoader.previewImage(from: data) }.value
    }
}

/// 候補を探す見えない部品（カメラの裏に置く）。写真と位置の**許可がもうある人だけ**探し、尋ねない。
/// 読み終えた要約が無い（許可が無い、ログインしていない、初めての読みの途中）ときは何もしない
struct AgainPhotoFeed: View {

    let model: AgainPhotoModel
    @StateObject private var location = CurrentLocation()
    @ObservedObject private var shelf = DeviceTripShelfStore.shared

    /// 探し直すきっかけ（位置が取れた・要約を読み終えた）
    private struct Key: Equatable {
        let state: CurrentLocation.State
        let ready: Bool
    }

    var body: some View {
        Color.clear
            .onAppear {
                if PhotoLibrary.canRead(PhotoLibrary.status) { location.locateIfAllowed() }
            }
            .task(id: Key(state: location.state, ready: shelf.hasCompleted)) { await find() }
    }

    private func find() async {
        guard model.candidates.isEmpty, case .located(let lat, let lng) = location.state,
              PhotoLibrary.canRead(PhotoLibrary.status), let shots = shelf.preloadedShots else { return }
        let here = Photo.Coords(lat: lat, lng: lng)
        let accuracy = location.accuracy
        // 数万枚を見るので画面の処理の外で
        let found = await Task.detached(priority: .userInitiated) {
            AgainShot.candidates(shots, at: here, accuracy: accuracy, now: Date())
        }.value
        guard !Task.isCancelled else { return }
        model.adopt(found)
    }
}
