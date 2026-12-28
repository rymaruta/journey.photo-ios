import Foundation
import SwiftUI

/// ストーリーに選んだ写真と動画を、選んだ順に1件ずつ読んで整える係（2026-12-29・1.7.5）。
///
/// 1件の読み込みが返らないと、読めた写真があっても最長60秒「載せる」が押せず、何枚目かも、やめる口も出なかった。
/// 投稿（`UploadViewModel.stopLoading`）と同じく、進みを出し、残りをやめられるようにする。
/// 写真選びの1件でも一覧のマスでも、同じ `load` を通る
@MainActor
final class StoryPickLoader: ObservableObject {

    /// 選んだ1件の読み方
    struct Source<Item: Sendable> {
        let isVideo: @MainActor (Item) -> Bool
        /// 2つ目は、iCloud から落とし始めたときに呼ぶ
        let readPhoto: @MainActor (Item, @escaping @Sendable () -> Void) async throws -> Data?
        let importVideo: @MainActor (Item) async throws -> StoryVideoPipeline.Imported
        var willRead: @MainActor (Item) -> Void = { _ in }
    }

    /// 並びに足せる形になった1件
    enum Loaded {
        case photo(ImagePreparer.Prepared)
        case video(StoryVideoPipeline.Imported, poster: ImagePreparer.Prepared)
    }

    struct Failure: Error {
        /// 理由が分かっているときの文（動画の断り、整えられない写真）。無ければ枚数で言う
        var message: String?
        var isVideo = false
    }

    /// 1回の `load` の結果
    struct Outcome: Equatable {
        let total: Int
        var placed = 0
        var failed = 0
        var stopped = false
        /// 動画の断り（写真と同じ一言にせず理由を言う・札 #500）と、整えられなかった写真の理由
        var videoMessage: String?
        var photoMessage: String?

        /// 知らせに出す文。**やめた回は「読み込めませんでした」と言わない**（失敗ではなく、本人がやめた）
        func message(hasShots: Bool) -> String? {
            if stopped {
                guard placed < total else { return nil }
                return hasShots ? UploadSubmitBar.notLoadedMessage(total - placed) : UploadSubmitBar.stoppedMessage
            }
            if let videoMessage { return videoMessage }
            guard failed > 0 else { return nil }
            guard failed == total else { return L("\(failed)枚を読み込めませんでした", "Couldn't load \(failed) of them") }
            return photoMessage ?? L("写真を読み込めませんでした", "Couldn't load the photos")
        }
    }

    /// 走っている読み込み（回の番号と、止める口）。やめた回は先にここから外し、遅れて届いた結果を捨てる
    @Published private var runs: [UUID: () -> Void] = [:]
    @Published private(set) var progress: UploadViewModel.LoadProgress?
    @Published private(set) var fromCloud = false
    var running: Int { runs.count }
    /// 進みと「やめる」を出すか。**読み始めて少したってから**（すぐ読めた回に、一瞬だけ出て並びを動かさない）
    @Published private(set) var showsProgress = false
    /// 出すまでの間。試験でだけ差し替える
    var progressDelay: Duration = .milliseconds(500)

    /// 読むのと整えるのを、それぞれ待つ上限（秒）
    var timeout = StorySimpleRules.pickLoadTimeout
    /// 整える（縮小、EXIF の書き直し）。試験でだけ差し替える
    var prepareData: @Sendable (Data) throws -> ImagePreparer.Prepared = { try ImagePreparer.prepare(data: $0, fileName: "story") }

    /// 順に読み、整えたものから `place` に渡す。前の読み込みが残っていれば、枚数を足して進みを1つにする
    func load<Item: Sendable>(_ items: [Item], from source: Source<Item>,
                              place: @escaping @MainActor (Loaded) -> Void) async -> Outcome {
        guard !items.isEmpty else { return Outcome(total: 0) }
        let id = UUID()
        progress = .init(done: progress?.done ?? 0, total: (progress?.total ?? 0) + items.count)
        let task = Task { await run(items, id: id, from: source, place: place) }
        runs[id] = { task.cancel() }
        if !showsProgress {
            Task { [weak self, progressDelay] in
                try? await Task.sleep(for: progressDelay)
                if let self, self.runs[id] != nil { self.showsProgress = true }
            }
        }
        return await task.value
    }

    /// 残りの読み込みをやめる。並んだ分は残る。**カメラで撮った1枚を整えているのは止めない**（`prepared` を直に呼ぶ道）
    func stop() {
        guard !runs.isEmpty else { return }
        PerfRecorder.shared.step("story.pick.stop")
        let cancels = Array(runs.values)
        runs = [:]
        settle()
        cancels.forEach { $0() }
    }

    /// 画面の処理の外で整える。**返らない1枚で読み込み中のまま止まらないよう、読むのと同じ上限を付ける。**
    /// カメラで撮った物（`isCapture`）には付けない。選び直せないので、時間切れで捨てない
    func prepared(_ data: Data, isCapture: Bool = false) async -> Result<ImagePreparer.Prepared, Failure> {
        let prepare = prepareData
        let work: @Sendable () async -> Result<ImagePreparer.Prepared, Error>? = {
            await Task.detached(priority: .userInitiated) { Result { try prepare(data) } }.value
        }
        let result = isCapture ? await work() : await AsyncTimeout.firstWithin(seconds: timeout, work)
        switch result {
        case .success(let value)?: return .success(value)
        case .failure(let error)?: return .failure(Failure(message: (error as? LocalizedError)?.errorDescription))
        case nil: return .failure(Failure())
        }
    }

    // MARK: - 中身

    private func run<Item: Sendable>(_ items: [Item], id: UUID, from source: Source<Item>,
                                     place: @MainActor (Loaded) -> Void) async -> Outcome {
        var outcome = Outcome(total: items.count)
        for (index, item) in items.enumerated() where runs[id] != nil {
            source.willRead(item)
            // どの段で止まったかの記録（UI テストのときだけ・`PerfRecorder.step`）
            let step: (String) -> Void = { name in PerfRecorder.shared.step("story.pick\(index + 1)/\(items.count).\(name)") }
            step("read>")
            let result = source.isVideo(item)
                ? await video(item, from: source, step: step) : await photo(item, id: id, from: source, step: step)
            // やめたあとに届いた分は足さない
            guard runs[id] != nil else {
                if case .success(.video(let imported, _)) = result { StoryVideoPipeline.discard(imported.clip) }
                break
            }
            switch result {
            case .success(let loaded):
                place(loaded)
                outcome.placed += 1
            case .failure(let failure):
                outcome.failed += 1
                if failure.isVideo { outcome.videoMessage = failure.message } else { outcome.photoMessage = failure.message }
            }
            progress?.done += 1
        }
        outcome.stopped = runs.removeValue(forKey: id) == nil
        if runs.isEmpty { settle() }
        return outcome
    }

    private func settle() {
        progress = nil
        fromCloud = false
        showsProgress = false
    }

    private func photo<Item: Sendable>(_ item: Item, id: UUID, from source: Source<Item>,
                                       step: (String) -> Void) async -> Result<Loaded, Failure> {
        // PhotoKit の進み具合の口は、別の糸から何度も呼ばれる。印を立てるのは1回だけ
        let told = Locked(false)
        let onDownload: @Sendable () -> Void = { [weak self] in
            let first = told.withLock { sent -> Bool in
                defer { sent = true }
                return !sent
            }
            guard first else { return }
            Task { @MainActor in
                guard let self, self.runs[id] != nil else { return }
                self.fromCloud = true
            }
        }
        let data: Data? = await AsyncTimeout.firstWithin(seconds: timeout) { () async -> Data? in
            try? await source.readPhoto(item, onDownload)
        }
        step(data == nil ? "read-none" : "read<")
        guard let data else { return .failure(Failure()) }
        let result = await prepared(data)
        step("prep<")
        return result.map { .photo($0) }
    }

    /// 取り込みの答えを預ける箱。待つのをやめたあとに届いた動画の一時ファイルを、残さず片づける
    @MainActor
    private final class ImportBox {
        var imported: StoryVideoPipeline.Imported?
        var abandoned = false
    }

    private func video<Item: Sendable>(_ item: Item, from source: Source<Item>,
                                       step: (String) -> Void) async -> Result<Loaded, Failure> {
        let box = ImportBox()
        let result: Result<Bool, Error>? = await AsyncTimeout.firstWithin(seconds: timeout) { () async -> Result<Bool, Error>? in
            do {
                let imported = try await source.importVideo(item)
                if box.abandoned {
                    StoryVideoPipeline.discard(imported.clip)
                } else {
                    box.imported = imported
                }
                return .success(true)
            } catch {
                return .failure(error)
            }
        }
        step(result == nil ? "read-none" : "read<")
        func problem(_ problem: StoryVideoRules.Problem) -> Result<Loaded, Failure> {
            .failure(Failure(message: problem.message, isVideo: true))
        }
        if case .failure(let error)? = result {
            return problem((error as? StoryVideoRules.Problem) ?? .importFailed)
        }
        guard result != nil, let imported = box.imported else {
            box.abandoned = true
            StoryVideoPipeline.discard(box.imported?.clip)
            return problem(.importTimedOut)
        }
        let poster = await prepared(imported.posterJPEG)
        step("prep<")
        guard case .success(let prepared) = poster else {
            StoryVideoPipeline.discard(imported.clip)
            return problem(.importFailed)
        }
        return .success(.video(imported, poster: prepared))
    }
}
