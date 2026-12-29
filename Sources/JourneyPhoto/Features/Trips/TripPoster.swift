import Foundation
import Combine

/// 見直しの画面から、投稿の画面を通らずに旅を投稿する係（2026-12-28）。
///
/// 写真を読んで整えるのも、送るのも、投稿の画面と同じモデルと係（`UploadViewModel`・`PostUploadCenter`）。ここは
/// その2つをつなぎ、読み込みの進みと、読めなかったときの一言だけを持つ
@MainActor
final class TripPoster: ObservableObject {

    /// 写真を読み込んでいる間の進み（読んでいなければ nil）
    @Published private(set) var progress: (done: Int, total: Int)?
    /// うまくいかなかったときの一言
    @Published private(set) var message: String?

    var isWorking: Bool { progress != nil }

    /// 町の名前を待つ上限（秒）
    static let placeWait: Double = 3

    enum Outcome: Equatable {
        /// 送り始めた（画面を閉じてよい）
        case started
        /// 何枚か読めなかった（その写真を外して、もう一度押せる）
        case unreadable(Set<String>)
        /// 1枚も読めない、または受けられなかった（`message`）
        case failed
    }

    private var model: UploadViewModel?
    /// 閉じた（`stop`）。画面が閉じきる前に写真の読み込みや地名の待ちが終わっても、送り始めない
    private var isStopped = false

    /// - Parameter make: モデルの作り方（試験は差し替える）
    func post(_ plan: TripPostPlan, userId: String?, center: PostUploadCenter = .shared,
              make: () -> UploadViewModel) async -> Outcome {
        guard progress == nil else { return .failed }
        message = nil
        isStopped = false
        progress = (0, plan.shotIds.count)
        defer {
            progress = nil
            self.model = nil
        }
        let model = make()
        self.model = model
        model.useLocationOwner(userId)
        model.draftOwner = userId
        // 送信の控えの置き場（送っている途中でアプリが終わっても、写真とひとことを失わない）
        if model.drafts == nil { model.drafts = UploadDraftStore(slot: .entry(UUID().uuidString)) }
        model.onLoadProgress = { [weak self] in self?.progress = ($0.done, $0.total) }
        let loaded = await model.loadTrip(plan)
        // 読んでいる間に画面を閉じた
        guard !Task.isCancelled, !isStopped else { return .failed }
        guard loaded else {
            message = DevelopPhotos.unreadable
            return .failed
        }
        let missing = Set(model.unreadableLibraryIds)
        guard missing.isEmpty else {
            message = TripAlbumDraft.droppedLine(missing.count)
            return .unreadable(missing)
        }
        await model.waitForPlaceNames(seconds: Self.placeWait)
        guard !Task.isCancelled, !isStopped else { return .failed }
        guard center.start(model) else {
            message = PostUploadOutcome.failedText
            return .failed
        }
        return .started
    }

    /// 「閉じる」を押した: 読み込みをやめる。まだ送り始めていなければ、もう送らない
    func stop() {
        isStopped = true
        model?.stopLoading()
    }

    /// もう投稿の途中か下書きにある写真（`held`・`TripDraftShelf.heldShotIds`）を選んでいたら知らせて返す（呼ぶ側が外す）。
    /// 札が下りる前に開いていた見直しや「1年前」から来ても、同じ写真を二度上げない
    func alreadyHeld(_ plan: TripPostPlan, held: Set<String>) -> Set<String> {
        let taken = held.intersection(plan.shotIds)
        if !taken.isEmpty { message = TripAlbumDraft.heldLine(taken.count) }
        return taken
    }

    func clearMessage() {
        if message != nil { message = nil }
    }
}
