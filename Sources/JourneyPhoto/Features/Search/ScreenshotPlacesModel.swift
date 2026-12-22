import PhotosUI
import SwiftUI
import UIKit

/// 「スクショから見つける」の状態。読む（端末の中だけ）→ 名前の表に当てる → 選んで入れる（2026-12-22）。
///
/// 画面を離れたら読むのを止め、戻ったら続きの1枚から読む。読み終えた字は、観光スポットの一覧が読めなかったときの
/// 「もう一度」でも読み直さない
@MainActor
final class ScreenshotPlacesModel: ObservableObject {

    enum Phase: Equatable {
        case start
        case reading(current: Int, total: Int)
        case matching
        /// 1枚も画像として読めなかった
        case unreadable
        /// 観光スポットの一覧が読めなかった
        case spotsFailed
        case results
    }

    enum Source {
        case photos([PhotosPickerItem])
        case text(String)
    }

    /// もう入っている場所（`Found.id`）と、あと何か所選べるか
    typealias Capacity = (taken: Set<String>, room: Int)

    /// 1度に選べる枚数
    static let shotLimit = 10
    /// 1枚を読む上限（秒）。過ぎたらその1枚はあきらめて次へ
    static let readLimit: TimeInterval = 15
    /// 1枚を写真アプリから受け取るのを待つ上限（投稿の `pickedLoadTimeout` と同じ）
    static let loadLimit: TimeInterval = 60

    @Published private(set) var phase: Phase = .start
    /// 選んだ画像の小さな絵。まだ読んでいない・読めなかった画像は nil
    @Published private(set) var thumbnails: [UIImage?] = []
    @Published private(set) var result = ScreenshotPlaces.Result()
    /// 選んでいる場所（`Found.id`）
    @Published private(set) var selected: Set<String> = []
    /// この画面で行きたい場所に入れた場所
    @Published private(set) var added: Set<String> = []
    @Published private(set) var isSending = false
    /// 直前に入れられなかった数
    @Published private(set) var failure: String?
    private(set) var unreadableCount = 0

    private var source: Source?
    /// 読み終えた字（1枚に1つ・読めなかった画像は空）
    private var pages: [[ImageTextLine]] = []
    private var capacity: @MainActor ([ScreenshotPlaces.Found]) -> Capacity = { _ in ([], .max) }
    private var work: Task<Void, Never>?
    private var catalogLoad: Task<ScreenshotPlaceCatalog?, Never>?

    var isWorking: Bool {
        switch phase {
        case .reading, .matching: return true
        case .start, .unreadable, .spotsFailed, .results: return false
        }
    }

    // MARK: - 読む

    /// 名前の表を先に用意する（選んでいる間に済ませて、読み終えてから待たせない）
    func prepare(environment: AppEnvironment) async {
        _ = await catalog(environment: environment)
    }

    func begin(_ source: Source, environment: AppEnvironment,
               capacity: @escaping @MainActor ([ScreenshotPlaces.Found]) -> Capacity) {
        self.source = source
        self.capacity = capacity
        result = ScreenshotPlaces.Result()
        selected = []
        added = []
        failure = nil
        reread(environment: environment)
    }

    /// 選んだ画像をはじめから読み直す（「もう一度」）
    func reread(environment: AppEnvironment) {
        pages = []
        unreadableCount = 0
        thumbnails = []
        if case .photos(let items)? = source { thumbnails = Array(repeating: nil, count: items.count) }
        run(environment: environment)
    }

    /// 観光スポットの一覧を読み直して、もう一度当てる（読み終えた字はそのまま）
    func rematch(environment: AppEnvironment) { run(environment: environment) }

    /// 画面に戻った。離れたときに止めた分だけ、続きの1枚から
    func resume(environment: AppEnvironment) {
        guard work?.isCancelled == true else { return }
        if isWorking {
            run(environment: environment)
        } else if phase == .results {
            work = Task { await loadPhotos(environment: environment) }
        }
    }

    /// 画面を離れた
    func stop() { work?.cancel() }

    private func run(environment: AppEnvironment) {
        guard let source else { return }
        work?.cancel()
        phase = firstPhase(source)
        work = Task {
            await read(source)
            guard !Task.isCancelled, phase != .unreadable else { return }
            await match(environment: environment)
            guard !Task.isCancelled else { return }
            await loadPhotos(environment: environment)
        }
    }

    private func firstPhase(_ source: Source) -> Phase {
        guard case .photos(let items) = source, pages.count < items.count else { return .matching }
        return .reading(current: pages.count + 1, total: items.count)
    }

    private func read(_ source: Source) async {
        switch source {
        case .text(let text):
            pages = [ScreenshotPlaces.lines(from: text)]
        case .photos(let items):
            while pages.count < items.count {
                let at = pages.count
                phase = .reading(current: at + 1, total: items.count)
                // iCloud にしか無い画像は返らないことがある。投稿の写真と同じ上限で「読めなかった」に回す
                let data = await AsyncTimeout.firstWithin(seconds: Self.loadLimit) {
                    try? await items[at].loadTransferable(type: Data.self)
                }
                guard !Task.isCancelled else { return }
                var page: ScreenshotTextReader.Page?
                if let data {
                    page = await MichiReadRunner.run(limit: Self.readLimit, qos: .userInitiated) { deadline in
                        ScreenshotTextReader.read(data, deadline: deadline)
                    }
                }
                guard !Task.isCancelled else { return }
                pages.append(page?.lines ?? [])
                if thumbnails.indices.contains(at) { thumbnails[at] = page?.thumbnail }
                if page == nil { unreadableCount += 1 }
            }
            if unreadableCount == items.count { phase = .unreadable }
        }
    }

    // MARK: - 当てる

    private func match(environment: AppEnvironment) async {
        phase = .matching
        let names = await catalog(environment: environment)
        guard !Task.isCancelled else { return }
        guard let names else {
            phase = .spotsFailed
            return
        }
        let read = pages
        let found = await OffMain.run { ScreenshotPlaces.find(pages: read, in: names) }
        guard !Task.isCancelled else { return }
        let limits = capacity(found.found)
        result = found
        selected = ScreenshotPlaces.initialSelection(found.found, taken: limits.taken, room: limits.room)
        phase = .results
    }

    /// 名前の表。読み込みは1本に寄せ、読めなかった回は次に読み直す
    private func catalog(environment: AppEnvironment) async -> ScreenshotPlaceCatalog? {
        if let catalogLoad { return await catalogLoad.value }
        let load = Task { () -> ScreenshotPlaceCatalog? in
            guard let index = try? await environment.spots.fetchIndex(), !index.isEmpty else { return nil }
            let aliases = await environment.spots.fetchAliases()
            return await OffMain.run { ScreenshotPlaceCatalog(index: index, aliases: aliases) }
        }
        catalogLoad = load
        let made = await load.value
        if made == nil { catalogLoad = nil }
        return made
    }

    /// 見つかった場所の写真（索引の行は写真を持たない）。読めなければ印のまま
    private func loadPhotos(environment: AppEnvironment) async {
        let needs = SpotDetailNeeds.indexOnly(result.found.map(\.spot))
        guard !needs.isEmpty else { return }
        let detailed = await environment.spots.withDetails(needs, for: needs)
        guard !Task.isCancelled else { return }
        let byId = Dictionary(detailed.map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
        var next = result
        for i in next.found.indices {
            if let spot = byId[next.found[i].id] { next.found[i].spot = spot }
        }
        result = next
    }

    // MARK: - 選ぶ、入れる

    var picked: [ScreenshotPlaces.Found] { result.found.filter { selected.contains($0.id) } }

    /// 選ぶ・外す。`room` か所を越えては選ばない。選べたか外せたら true
    @discardableResult
    func toggle(_ item: ScreenshotPlaces.Found, room: Int) -> Bool {
        failure = nil
        if selected.contains(item.id) {
            selected.remove(item.id)
            return true
        }
        guard selected.count < room else { return false }
        selected.insert(item.id)
        return true
    }

    /// 選んだ場所を行きたい場所に入れる。入れられなかった所は選んだまま残る。入れられた数を返す
    func addToWishlist(store: WishlistStore, service: SavedSpotService) async -> Int {
        guard !isSending else { return 0 }
        let sending = picked
        isSending = true
        failure = nil
        defer { isSending = false }
        let batch = await WishlistSync.addAll(sending.map(\.wishKey), store: store, service: service)
        let done = Set(batch.added)
        let ids = sending.filter { done.contains($0.wishKey) }.map(\.id)
        added.formUnion(ids)
        selected.subtract(ids)
        if batch.removing > 0 {
            // いっぱいのときは、もう一度押しても入らない。外す数を伝える（ほかの画面と同じ文）
            failure = WishlistSync.notice(for: .full(removing: batch.removing))?.text
        } else if !batch.failed.isEmpty {
            failure = ScreenshotPlacesText.failed(count: batch.failed.count)
        }
        return ids.count
    }
}
