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

    /// 見比べる用意を待つ上限（秒）
    static let prepareLimit: Double = PlacePartsCenter.loadLimit + 15

    /// 代表写真と見比べられるか（部品がそろっている・`PlacePartsCenter`。試験は差し替える）
    var canCompare: () -> Bool = { PlacePartsCenter.shared.isReady }
    /// 見比べる用意をする。できなければ false
    var prepareCompare: () async -> Bool = { await PlacePartsCenter.shared.currentMatcher() != nil }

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
    /// 見比べ直しができなかった回数（写真ごと）。読めない写真を、前面に戻るたびに試さない
    private var compareMisses: [String: Int] = [:]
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
        compareMisses = [:]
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
        guard ids.contains(where: { hasWork(in: $0, owner: owner) }), let search = makeSearch?() else { return true }
        for id in ids {
            while hasWork(in: id, owner: owner) {
                guard await waitUntilQuiet() else { return false }
                // 待っている間に消えた、直した下書きは選び直す
                if let item = next(in: id, owner: owner) {
                    await find(item, in: id, owner: owner, search: search)
                } else if let item = comparable(in: id, owner: owner) {
                    await compareAgain(item, in: id, owner: owner, search: search)
                } else { break }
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
        return (ids ?? store(UUID().uuidString).entryIds(for: owner)).contains { !unfound(in: $0, owner: owner).isEmpty }
    }

    /// その下書きの、まだ探していない1枚
    private func next(in id: String, owner: String) -> UploadDraftStore.Item? {
        unfound(in: id, owner: owner).first { photo in
            // 端末の中では無かった写真は、AI に頼めるときだけ
            !(photo.item.key.map(tried.contains) ?? true) && (!photo.isSearched || canAskAI())
        }?.item
    }

    private func hasWork(in id: String, owner: String) -> Bool {
        next(in: id, owner: owner) != nil || comparable(in: id, owner: owner) != nil
    }

    /// 部品が届く前に AI の答えが来ていて、まだ見比べていない1枚。前の版の控えには国が無いので、入らない
    private func comparable(in id: String, owner: String) -> UploadDraftStore.Item? {
        guard canCompare() else { return nil }
        return openItems(in: id, owner: owner).first { item, record in
            guard let key = item.key, !tried.contains(key), compareMisses[key, default: 0] < Self.missLimit, let record, record.askedAI == true,
                  let answer = record.answer, answer.isCompared != true else { return false }
            // 写真の字や、同じ頃の写真から見つけた場所は、点で落とさない
            return (record.places ?? []).allSatisfy { $0.source == PlaceCandidate.Source.ai.rawValue }
        }?.item
    }

    /// その下書きの、撮影地がまだ見つかっていない写真（`isSearched`: 端末の中は最後まで調べて、無かった）
    private func unfound(in id: String, owner: String) -> [(item: UploadDraftStore.Item, isSearched: Bool)] {
        openItems(in: id, owner: owner).compactMap { item, record in
            guard let places = record?.places else { return (item, false) }
            return places.isEmpty && record?.askedAI != true ? (item, true) : nil
        }
    }

    /// その下書きの、撮影地を探してよい写真と、その控え。
    /// 消す待ちの下書きと、送っている投稿の元の下書きは触らない
    private func openItems(in id: String, owner: String) -> [(item: UploadDraftStore.Item, record: DraftPlaceStore.Record?)] {
        guard UploadLocationPreference(defaults: defaults).attachesLocation(userId: owner),
              !library.hidden.contains(id), !library.heldDraftIds().contains(id) else { return [] }
        let store = store(id)
        guard let draft = store.draft(for: owner) else { return [] }
        let records = store.places(for: owner)?.read() ?? [:]
        return DraftPlaceStore.searchItems(of: draft).compactMap { item in
            guard let key = item.key, store.hasImage(item) else { return nil }
            return (item, records[key])
        }
    }

    private func find(_ item: UploadDraftStore.Item, in id: String, owner: String, search: PlaceCandidateSearch) async {
        guard let key = item.key, let places = store(id).places(for: owner) else { return }
        tried.insert(key)
        guard let (target, others) = await photos(of: item, in: id, owner: owner) else { return }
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
            guard count >= Self.missLimit, outcome.found.isEmpty else { return }
        }
        if outcome.found.isEmpty {
            // 送る直前にも、下書きが残っていて、撮影地が空のままかを確かめる
            let answer = await AsyncTimeout.firstWithin(seconds: Self.aiLimit) {
                await search.askAI(for: target, in: [target] + others) { [weak self] in self?.waiting(key, in: id, owner: owner) != nil }
            }
            guard !Task.isCancelled else { return }
            if case .found(let found, let said) = answer { outcome = .init(found: found, askedAI: true, answer: said) } else {
                guard outcome.isComplete else { return }
                isOwed = true
            }
        }
        // 探している間に消えた、保存し直した、撮影地が入った下書きには書かない
        guard let latest = waiting(key, in: id, owner: owner) else { return }
        let keys = Set(latest.items.compactMap(\.key))
        var next = places.read().filter { keys.contains($0.key) }
        next[key, default: .init()].places = outcome.found.map(DraftPlaceStore.Place.init)
        if outcome.askedAI { next[key]?.askedAI = true }
        next[key]?.answer = outcome.answer
        places.write(next)
        if !outcome.found.isEmpty { library.noteChanged() }
    }

    /// AI の答えの来ている写真を、端末の中で見比べ直す。**AI には送らない。** 見比べられたら、その1回で終わり。
    /// できなかった回（時間切れ、止められた、写真を読めない）は印を付けず、次に前面へ戻ったときに試す
    private func compareAgain(_ item: UploadDraftStore.Item, in id: String, owner: String, search: PlaceCandidateSearch) async {
        guard let key = item.key, let places = store(id).places(for: owner), let record = places.read()[key], let answer = record.answer else { return }
        tried.insert(key)
        guard await AsyncTimeout.firstWithin(seconds: Self.prepareLimit, { await self.prepareCompare() }) == true, !Task.isCancelled, let (target, others) = await photos(of: item, in: id, owner: owner) else { return }
        let outcome = await AsyncTimeout.firstWithin(seconds: Self.limit) {
            await search.compareAgain(record.places ?? [], answer: answer, for: target, in: [target] + others)
        }
        guard !Task.isCancelled else { return }
        guard let outcome, outcome.answer?.isCompared == true else {
            compareMisses[key, default: 0] += 1
            return
        }
        guard waiting(key, in: id, owner: owner) != nil else { return }
        var next = places.read()
        guard next[key] == record else { return }
        next[key]?.answer?.isCompared = true
        next[key]?.places = outcome.found.map(DraftPlaceStore.Place.init)
        places.write(next)
        if next[key]?.places != record.places { library.noteChanged() }
    }

    /// 探す1枚（画像を読む）と、同じ下書きのほかの写真（位置と時刻だけを使うので、画像は読まない）
    private func photos(of item: UploadDraftStore.Item, in id: String, owner: String) async -> (PendingPhoto, [PendingPhoto])? {
        let store = store(id)
        guard let draft = store.draft(for: owner), let records = store.places(for: owner)?.read() else { return nil }
        let url = store.imageURL(item)
        let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
        guard let data, !Task.isCancelled else { return nil }
        let others = UploadDraftStore.restorable(draft).items.filter { $0.key != item.key }.map { other in
            Self.photo(other, data: Data(), hint: other.key.flatMap { records[$0]?.hint })
        }
        return (Self.photo(item, data: data, hint: item.key.flatMap { records[$0]?.hint }), others)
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
