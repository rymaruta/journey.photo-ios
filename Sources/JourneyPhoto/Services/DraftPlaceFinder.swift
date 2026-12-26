import Foundation

/// 投稿の下書きに入っている写真の撮影地を、裏で1枚ずつ探しておく係（2026-12-26 owner 採用）。
///
/// - 動くのは、アプリを開いていて、上に画面（投稿、カメラなど）が出ていず、投稿を送っていないとき。起動の直後は待つ。
///   裏に回ったら、OS がくれる短い猶予の間だけ続け、残りは次に開いたとき
/// - 読むのは端末の下書きの写真と記録だけで、**下書きの記録には書かない**（答えは `DraftPlaceStore`）
/// - 探している間に下書きが消えた、撮影地が入った、人が替わったら、答えを捨てる
/// - 通知は送らない
@MainActor
final class DraftPlaceFinder {

    static let shared = DraftPlaceFinder()

    /// 起動、前面に戻った、下書きに保存した、のあとに待つ秒数
    static let launchDelay: Double = 15
    static let returnDelay: Double = 6
    static let savedDelay: Double = 3
    /// 1枚の上限（秒）
    static let limit: Double = 40

    /// 探す係を作る口（起動のときに渡す。無ければ動かない）
    var makeSearch: (() -> PlaceCandidateSearch)?
    /// 画面が落ち着いているか（試験は差し替える）
    var isQuiet: () -> Bool = {
        !ModalProbe.isPresenting() && !PostUploadCenter.shared.isBusy && !StoryUploadCenter.shared.isBusy
    }
    /// 待つ口（試験は差し替える）
    var sleep: (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }

    /// AI に頼めるか（試験は差し替える）
    var canAskAI: () -> Bool = { PhotoPlaceAI.shared.canAsk }

    private let library: DraftLibrary
    private let defaults: UserDefaults
    private let directory: URL?
    private var userId: String?
    private var inBackground = false
    private var window: BackgroundWindow?
    private var work: Task<Void, Never>?
    private var generation = 0
    private var again = false
    /// もう試した写真。読み切れなかった（圏外、時間切れ）、答えを書けなかった写真を、続けて何度も試さない。
    /// 前面に戻ったら、また試す
    private var tried = Set<String>()

    init(library: DraftLibrary? = nil, defaults: UserDefaults = .standard, directory: URL? = nil) {
        self.library = library ?? DraftLibrary.shared
        self.defaults = defaults
        self.directory = directory
    }

    var isRunning: Bool { work != nil }

    func userChanged(to id: String?) {
        guard id != userId else { return }
        stop()
        userId = id
        tried = []
        wake(after: PreviewSession.showsPlaceCandidates ? 1 : Self.launchDelay)
    }

    func becameActive() {
        inBackground = false
        window?.end()
        window = nil
        tried = []
        wake(after: Self.returnDelay)
    }

    /// 写真を AI に見せることを許した。端末の中で見つからなかった写真の続きを探す
    func allowedAI() {
        tried = []
        wake(after: Self.returnDelay)
    }

    func enteredBackground() {
        inBackground = true
        if work != nil, window == nil { window = BackgroundWindow(name: "draft-places") }
    }

    /// 探す物があるか見に行く。動いている間に呼ばれたら、終わってからもう一度見る
    func wake(after delay: Double) {
        guard makeSearch != nil, let userId, !userId.isEmpty else { return }
        again = true
        guard work == nil else { return }
        generation += 1
        let mine = generation
        work = Task { [weak self] in
            await self?.sleep(delay)
            while let self, !Task.isCancelled, self.again {
                self.again = false
                guard await self.pass(for: userId) else { break }
            }
            self?.finished(mine)
        }
    }

    private func finished(_ mine: Int) {
        guard mine == generation else { return }
        work = nil
        window?.end()
        window = nil
    }

    private func stop() {
        generation += 1
        work?.cancel()
        work = nil
        again = false
        window?.end()
        window = nil
    }

    // MARK: - 1周

    private func store(_ id: String) -> UploadDraftStore {
        UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(id))
    }

    /// 下書きを1件ずつ見る。続けられなくなったら false
    private func pass(for owner: String) async -> Bool {
        let ids = store(UUID().uuidString).entryIds(for: owner).sorted()
        guard ids.contains(where: { next(in: $0, owner: owner) != nil }), let search = makeSearch?() else { return true }
        for id in ids {
            while next(in: id, owner: owner) != nil {
                guard await waitUntilQuiet() else { return false }
                // 待っている間に消えた、直した下書きは選び直す
                guard let item = next(in: id, owner: owner) else { break }
                await find(item, in: id, owner: owner, search: search)
                await sleep(1)
                if Task.isCancelled { return false }
            }
        }
        return true
    }

    private func waitUntilQuiet() async -> Bool {
        while !Task.isCancelled {
            if inBackground { return window?.isHolding == true && !PostUploadCenter.shared.isBusy }
            if isQuiet() { return true }
            await sleep(3)
        }
        return false
    }

    /// その下書きの、まだ探していない1枚。消す待ちの下書きと、送っている投稿の元の下書きは触らない
    private func next(in id: String, owner: String) -> UploadDraftStore.Item? {
        guard UploadLocationPreference(defaults: defaults).attachesLocation(userId: owner),
              !library.hidden.contains(id), !library.heldDraftIds().contains(id) else { return nil }
        let store = store(id)
        guard let draft = store.draft(for: owner) else { return nil }
        let records = store.places(for: owner)?.read() ?? [:]
        return DraftPlaceStore.searchItems(of: draft).first { item in
            guard let key = item.key, !tried.contains(key) else { return false }
            if let places = records[key]?.places {
                // 端末の中では無かった写真を、AI にはまだ見せていない
                guard places.isEmpty, records[key]?.askedAI != true, canAskAI() else { return false }
            }
            return store.hasImage(item)
        }
    }

    private func find(_ item: UploadDraftStore.Item, in id: String, owner: String, search: PlaceCandidateSearch) async {
        let store = store(id)
        guard let key = item.key, let draft = store.draft(for: owner), let places = store.places(for: owner) else { return }
        tried.insert(key)
        let records = places.read()
        let url = store.imageURL(item)
        let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
        guard let data, !Task.isCancelled else { return }
        let target = Self.photo(item, data: data, hint: records[key]?.hint)
        // 同じ下書きのほかの写真は、位置と時刻だけを使う（画像は読まない）
        let others = UploadDraftStore.restorable(draft).items.filter { $0.key != key }.map { other in
            Self.photo(other, data: Data(), hint: other.key.flatMap { records[$0]?.hint })
        }
        let outcome = await AsyncTimeout.firstWithin(seconds: Self.limit) {
            await search.find(for: target, in: [target] + others, attaches: true)
        }
        guard !Task.isCancelled, userId == owner else { return }
        // 最後まで調べられた回だけ残す（途中までの答えで確定すると、残りを二度と探さない）
        guard let outcome, outcome.isComplete else { return }
        // 探している間に消えた、保存し直した、撮影地が入った下書きには書かない
        guard !library.hidden.contains(id), let latest = store.draft(for: owner),
              DraftPlaceStore.searchItems(of: latest).contains(where: { $0.key == key }) else { return }
        let keys = Set(latest.items.compactMap(\.key))
        var next = places.read().filter { keys.contains($0.key) }
        next[key, default: .init()].places = outcome.found.map(DraftPlaceStore.Place.init)
        if outcome.askedAI { next[key]?.askedAI = true }
        places.write(next)
        if !outcome.found.isEmpty { library.noteChanged() }
    }

    private static func photo(_ item: UploadDraftStore.Item, data: Data, hint: PhotoPlaceHint?) -> PendingPhoto {
        var prepared = ImagePreparer.Prepared(data: data, fileName: item.fileName, contentType: item.contentType, exif: nil,
                                              coords: item.coords, takenOn: item.takenOn)
        prepared.placeHint = hint
        return PendingPhoto(prepared: prepared)
    }
}
