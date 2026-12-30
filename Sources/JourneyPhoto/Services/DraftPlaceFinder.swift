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
    static let limit: Double = 20
    /// AI の答えを待つ上限（秒・`PhotoPlaceService.timeout` より長く）
    static let aiLimit: Double = 40
    /// 頼めなかった写真を探し直すまでの、いちばん短い間（秒）
    static let retryDelay: Double = 120
    /// 端末の中を調べ切れない回がこれだけ続いたら、iPhone の中では分からない写真として AI に見せる（許した人だけ）
    static let missLimit = 2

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
    /// 休みが明けるまでの秒数（許していない、上限で休んでいるなら nil）
    var aiWait: () -> Double? = { PhotoPlaceAI.shared.wait }

    /// 写真への許可の段（試験は差し替える）
    var libraryAccess: () -> StoryCameraRules.LibraryAccess = { PhotoLibrary.access }

    private let library: DraftLibrary
    private let defaults: UserDefaults
    private let directory: URL?
    private var userId: String?
    private var inBackground = false
    private var window: BackgroundWindow?
    private var work: Task<Void, Never>?
    private var generation = 0
    private var again = false
    /// 端末の中を最後まで調べられなかった回数（写真ごと）
    private var misses: [String: Int] = [:]
    /// もう試した写真。読み切れなかった（圏外、時間切れ）、答えを書けなかった写真を、続けて何度も試さない。
    /// 前面に戻ったら、また試す
    private var tried = Set<String>()
    /// AI に頼めなかった写真があるか。休みが明けたら続きを探す
    private var isOwed = false
    private var retry: Task<Void, Never>?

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
        misses = [:]
        wake(after: PreviewSession.showsPlaceCandidates ? 1 : Self.launchDelay)
    }

    func becameActive() {
        inBackground = false
        window?.end()
        window = nil
        tried = []
        wake(after: Self.returnDelay)
    }

    /// 写真を AI に見せることを許した、電波が戻った、休みが明けた。見つかっていない写真の続きを探す
    func lookAgain() {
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
        guard isOwed, let wait = aiWait() else { return }
        isOwed = false
        retry?.cancel()
        retry = Task { [weak self] in
            await self?.sleep(max(wait + 1, Self.retryDelay))
            if !Task.isCancelled { self?.lookAgain() }
        }
    }

    private func stop() {
        generation += 1
        retry?.cancel()
        isOwed = false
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

    /// 撮影地がまだ見つかっていなくて、AI にも見せていない写真が、その人の下書きにあるか（`ids` を渡せばその下書きだけ）。
    /// 許しを聞く意味があるかを `DraftPlaceOffer` が見る
    func hasPhotosForAI(of owner: String, in ids: [String]? = nil) -> Bool {
        guard owner == userId, !owner.isEmpty else { return false }
        return (ids ?? store(UUID().uuidString).entryIds(for: owner)).contains { id in
            unfound(in: id, owner: owner).contains { !$0.askedAI }
        }
    }

    /// その下書きの、まだ探していない1枚
    private func next(in id: String, owner: String) -> UploadDraftStore.Item? {
        unfound(in: id, owner: owner).first { photo in
            // 端末の中では無かった写真は、AI に頼めるときだけ
            !(photo.item.key.map(tried.contains) ?? true) && (!photo.isSearched || canAskAI())
        }?.item
    }

    /// その下書きの、撮影地がまだ見つかっていない写真（`isSearched`: 端末の中は最後まで調べて、無かった。`askedAI`: AI にも見せてあり、
    /// 写真への許可が広がったので、端末の中だけをもう一度探す）。
    /// 消す待ちの下書きと、送っている投稿の元の下書きは触らない
    private func unfound(in id: String, owner: String) -> [(item: UploadDraftStore.Item, isSearched: Bool, askedAI: Bool)] {
        guard UploadLocationPreference(defaults: defaults).attachesLocation(userId: owner),
              !library.hidden.contains(id), !library.heldDraftIds().contains(id) else { return [] }
        let store = store(id)
        guard let draft = store.draft(for: owner) else { return [] }
        let records = store.places(for: owner)?.read() ?? [:]
        let access = libraryAccess()
        return DraftPlaceStore.searchItems(of: draft).compactMap { item in
            guard let key = item.key, store.hasImage(item) else { return nil }
            let askedAI = records[key]?.askedAI == true
            guard let record = records[key], record.settledPlaces(for: access) != nil else { return (item, false, askedAI) }
            return record.isUnanswered && !askedAI ? (item, true, false) : nil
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
        let breadth = libraryAccess().breadth
        let device = await AsyncTimeout.firstWithin(seconds: Self.limit) {
            await search.find(for: target, in: [target] + others, attaches: true)
        }
        guard !Task.isCancelled, userId == owner else { return }
        var outcome = device ?? .init(found: [], isComplete: false)
        if !outcome.isComplete {
            // 最後まで調べられた回だけ残す（途中までの答えで確定すると、残りを二度と探さない）。1回目は少し待ってもう一度試し、
            // 続けて調べ切れない写真は、止まったままにせず AI に見せる
            let count = misses[key, default: 0] + 1
            misses[key] = count
            if count < Self.missLimit { isOwed = true }
            guard count >= Self.missLimit, PlaceCandidates.isUnanswered(outcome.found) else { return }
        }
        // その日の所しか無い写真も、答えが無かったと数える
        let isUnanswered = PlaceCandidates.isUnanswered(outcome.found)
        if isUnanswered, records[key]?.askedAI == true {
            // 許可が広がって探し直した写真。AI にはもう見せてあるので、見せ直さない
            guard outcome.isComplete else { return }
        } else if isUnanswered {
            // 送る直前にも、下書きが残っていて、撮影地が空のままかを確かめる
            let answer = await AsyncTimeout.firstWithin(seconds: Self.aiLimit) {
                await search.askAI(for: target, in: [target] + others) { [weak self] in self?.waiting(key, in: id, owner: owner) != nil }
            }
            guard !Task.isCancelled else { return }
            if case .found(let found) = answer {
                outcome = .init(found: PlaceCandidates.merged(outcome.found, found), askedAI: true, missedDay: outcome.missedDay)
            } else {
                guard outcome.isComplete else { return }
                isOwed = true
            }
        }
        // 探している間に消えた、保存し直した、撮影地が入った下書きには書かない
        guard let latest = waiting(key, in: id, owner: owner) else { return }
        let keys = Set(latest.items.compactMap(\.key))
        var next = places.read().filter { keys.contains($0.key) }
        next[key, default: .init()].places = outcome.found.map(DraftPlaceStore.Place.init)
        outcome.libraryBreadth = breadth
        next[key]?.libraryBreadth = outcome.breadthToKeep == 0 ? nil : outcome.breadthToKeep
        if outcome.askedAI { next[key]?.askedAI = true }
        places.write(next)
        if !outcome.found.isEmpty { library.noteChanged() }
    }

    /// まだ探してよい写真か（下書きが残っていて、撮影地が空）。よければ今の下書き
    private func waiting(_ key: String, in id: String, owner: String) -> UploadDraftStore.Draft? {
        guard userId == owner, UploadLocationPreference(defaults: defaults).attachesLocation(userId: owner),
              !library.hidden.contains(id), let latest = store(id).draft(for: owner),
              DraftPlaceStore.searchItems(of: latest).contains(where: { $0.key == key }) else { return nil }
        return latest
    }

    private static func photo(_ item: UploadDraftStore.Item, data: Data, hint: PhotoPlaceHint?) -> PendingPhoto {
        var prepared = ImagePreparer.Prepared(data: data, fileName: item.fileName, contentType: item.contentType, exif: item.exif,
                                              coords: item.coords, takenOn: item.takenOn)
        prepared.placeHint = hint
        return PendingPhoto(prepared: prepared)
    }
}
