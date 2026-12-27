import Combine
import Foundation
import UIKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 撮影地を探す部品（`PlacePartsStore`）を裏で落とし、見比べる係（`PlaceMatcher`）を貸し出す（2026-12-27）。
///
/// - 落とすのは、写真を AI に見せることを許した人の iPhone で、Wi-Fi のときに裏で1回だけ（使った分だけ払う回線と、節約では落とさない）。
///   画面は待たせず、知らせも出さない。写真は送らない
/// - 失敗した、途中で切れた、中身の合わない物は使わず、しばらく置いてからやり直す。それまで撮影地の候補は AI の答えのまま
/// - 許しを取り消したら使わず、置いた物も消す。設定から削除した人には、もう一度許すまで落とし直さない
/// - モデルは、使い終わって少し経つか、メモリが足りなくなったら放す。読み込めなければ、その起動の間は試さない。
///   読み込みの途中で2回続けてアプリが終わったモデルも、もう読み込まない
@MainActor
final class PlacePartsCenter: ObservableObject {

    static let shared = PlacePartsCenter()

    /// 端末に置いてある大きさ（無ければ 0）。設定の行に出す
    @Published private(set) var size = 0

    /// 外から借りる口（試験は差し替える）
    @MainActor struct Sources {
        /// 目録のある場所
        var base: URL
        var store = PlacePartsStore.standard
        var defaults = UserDefaults.standard
        /// 1つを落として、渡した先のファイルに書く
        var fetch: @Sendable (URL, URL) async throws -> Void = { try await PlacePartsCenter.download($0, to: $1) }
        /// 写真を AI に見せることを許していて、位置を載せる人か
        var isAllowed: () -> Bool = { PhotoPlaceAI.shared.isOn }
        var person: () -> String? = { AIServerConsent.currentUserId }
        /// 落としてよい回線か
        var isUnmetered: () -> Bool
        /// 端末の空き（分からなければ nil）
        var freeSpace: @Sendable () -> Int64? = { DeviceSpace.free() }
        var makeMatcher: @Sendable (PlacePartsStore, PlacePartsManifest) -> PlaceMatcher? = { $0.matcher($1) }
        var now: () -> Date = Date.init
        var sleep: (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
        /// 部品がそろった（前に探した写真を見比べ直す）
        var onReady: () -> Void = {}
    }

    /// 起動、前面に戻った、許した、のあとに待つ秒数
    static let startDelay: Double = 20
    /// うまくいかなかったあと、次に試すまで（秒）
    static let retryAfter: TimeInterval = 6 * 3600
    /// そろったあと、新しい物があるか見に行くまで（秒）
    static let checkAfter: TimeInterval = 3 * 86_400
    /// 使い終わってから放すまで（秒）
    static let idle: Double = 60
    /// 読み込みを待つ上限（秒）
    static let loadLimit: TimeInterval = 60
    /// 落とす物とは別に残しておく空き
    static let spareSpace: Int64 = 300_000_000
    /// 読み込みの途中でアプリが終わってよい回数
    static let trialLimit = 2

    nonisolated static let refusedKey = "place.parts.refused"
    nonisolated static let nextKey = "place.parts.next"
    nonisolated static let trialKey = "place.parts.trial"

    private var sources: Sources?
    private var installed: PlacePartsManifest?
    private var hasFailed = false
    private var matcher: PlaceMatcher?
    private var loading: Task<PlaceMatcher?, Never>?
    private var idleTimer: Task<Void, Never>?
    private var work: Task<Void, Never>?
    /// 置き場を読む、消す仕事。落とす前に終わるのを待つ
    private var upkeep: Task<Void, Never>?
    private let memoryWatch = Locked<NSObjectProtocol?>(nil)

    init() {}

    deinit { if let watch = memoryWatch.value { NotificationCenter.default.removeObserver(watch) } }

    /// 起動のときに1回。呼ばなければ何も動かない（UI テスト）
    func start(_ sources: Sources) {
        guard self.sources == nil else { return }
        self.sources = sources
        // 知らせは主スレッドで届く
        memoryWatch.value = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil,
                                                                   queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.release() }
        }
        upkeep = Task { [weak self] in
            let found = await OffMain.run { [store = sources.store] in store.installed() }
            guard let self, let found, !Task.isCancelled else { return }
            self.use(found)
            sources.onReady()
        }
    }

    private func use(_ manifest: PlacePartsManifest?) {
        guard manifest != installed else { return }
        installed = manifest
        size = manifest?.bytes ?? 0
        release()
    }

    // MARK: - 貸し出す

    /// 見比べられるか（部品がそろっていて、許していて、この起動で読み込みに失敗していない）
    var isReady: Bool { sources?.isAllowed() == true && installed != nil && !hasFailed }

    /// 見比べる係。用意できなければ nil。読み込みは見比べの列で1回だけ走り、待つのをやめても続く
    func currentMatcher() async -> PlaceMatcher? {
        await upkeep?.value
        guard isReady, let sources, let installed else { return nil }
        if let matcher {
            keepForAWhile()
            return matcher
        }
        let job = loading ?? Task {
            let made = await self.load(installed, sources)
            self.loading = nil
            return made
        }
        loading = job
        let made = await job.value
        return isReady ? made : nil
    }

    private func load(_ manifest: PlacePartsManifest, _ sources: Sources) async -> PlaceMatcher? {
        // 読み込みの途中でアプリが終わると、数が残る。同じモデルで何度も終わらせない
        let trials = (sources.defaults.dictionary(forKey: Self.trialKey) as? [String: Int])?[manifest.model.path] ?? 0
        guard trials < Self.trialLimit else {
            hasFailed = true
            return nil
        }
        sources.defaults.set([manifest.model.path: trials + 1], forKey: Self.trialKey)
        let made = await MichiReadRunner.run(limit: Self.loadLimit, on: PlaceMatcher.line) { [store = sources.store, make = sources.makeMatcher] _ in
            make(store, manifest)
        }
        sources.defaults.removeObject(forKey: Self.trialKey)
        guard installed == manifest else { return nil }
        guard let made else {
            hasFailed = true
            // 中身が壊れていたら消して、次の機会に落とし直す
            upkeep = Task {
                let isBroken = await OffMain.run { [store = sources.store] in !store.isIntact(manifest) }
                guard isBroken, self.installed == manifest else { return }
                self.removeAll(after: nil)
                await self.upkeep?.value
            }
            return nil
        }
        matcher = made
        keepForAWhile()
        return made
    }

    private func keepForAWhile() {
        idleTimer?.cancel()
        guard let sources else { return }
        idleTimer = Task { [weak self] in
            await sources.sleep(Self.idle)
            if !Task.isCancelled { self?.release() }
        }
    }

    /// モデルと表をメモリから放す（計算の最中の1枚は、終わるまで持っている）
    private func release() {
        idleTimer?.cancel()
        idleTimer = nil
        guard let old = matcher else { return }
        matcher = nil
        // 片づけも画面の外で
        Task.detached(priority: .utility) { withExtendedLifetime(old) {} }
    }

    /// メモリに持っているか（試験で見る）
    var isLoaded: Bool { matcher != nil }

    // MARK: - 落とす

    /// 落とす物があるか、少し待ってから見に行く。前面に戻った、回線が変わったときにも呼ぶ
    func wake() {
        guard work == nil, mayFetch, let sources else { return }
        work = Task { [weak self] in
            await sources.sleep(Self.startDelay)
            await self?.upkeep?.value
            if !Task.isCancelled { await self?.run(sources) }
            if !Task.isCancelled { self?.work = nil }
        }
    }

    /// 落としている、これから落とす（試験で見る）
    var isWorking: Bool { work != nil }

    private var mayFetch: Bool {
        guard let sources, sources.isAllowed(), sources.isUnmetered(), let refusal, !sources.defaults.bool(forKey: refusal) else { return false }
        return sources.now().timeIntervalSince1970 >= sources.defaults.double(forKey: Self.nextKey)
    }

    /// この人が設定から削除した印の鍵
    private var refusal: String? { PerUserFlag.key(base: Self.refusedKey, userId: sources?.person()) }

    private func wait(_ seconds: TimeInterval, _ sources: Sources) {
        sources.defaults.set(sources.now().timeIntervalSince1970 + seconds, forKey: Self.nextKey)
    }

    private func run(_ sources: Sources) async {
        guard mayFetch else { return }
        // 始める前に決める（途中でアプリが終わっても、開くたびに落とさない）
        wait(Self.retryAfter, sources)
        let window = BackgroundWindow(name: "place-parts")
        defer { window.end() }
        do {
            let manifest = try await latest(sources)
            guard manifest.isUsable, !Task.isCancelled else { return }
            let store = sources.store, space = sources.freeSpace
            let missing = await OffMain.run { store.missing(manifest) }
            let need = Int64(missing.reduce(0) { $0 + $1.bytes })
            if need > 0, let free = await OffMain.run(space), free < need * 2 + Self.spareSpace { return }
            for file in missing {
                guard !Task.isCancelled, sources.isAllowed(), sources.isUnmetered() else { return }
                let place = Self.temporary()
                defer { try? FileManager.default.removeItem(at: place) }
                try await sources.fetch(sources.base.appendingPathComponent(file.path), place)
                try await OffMain.run { Result { try store.accept(place, as: file) } }.get()
            }
            guard !Task.isCancelled, sources.isAllowed() else { return }
            if manifest != installed {
                try await OffMain.run { Result { try store.install(manifest) } }.get()
                guard !Task.isCancelled else { return }
                use(manifest)
                sources.onReady()
            }
            wait(Self.checkAfter, sources)
        } catch {
            // 使わずに、間を置いてやり直す。確かめ終えた物は `incoming` に残っている
        }
    }

    private func latest(_ sources: Sources) async throws -> PlacePartsManifest {
        let place = Self.temporary()
        defer { try? FileManager.default.removeItem(at: place) }
        try await sources.fetch(sources.base.appendingPathComponent(PlacePartsManifest.name), place)
        return try await OffMain.run { Result { try JSONDecoder().decode(PlacePartsManifest.self, from: Data(contentsOf: place)) } }.get()
    }

    private static func temporary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("place-part-\(UUID().uuidString)")
    }

    // MARK: - 許しと削除

    /// 写真を AI に見せることを許した。前に削除した人の分も、もう一度落とす
    func allowed() {
        guard let sources else { return }
        if let refusal { sources.defaults.removeObject(forKey: refusal) }
        sources.defaults.removeObject(forKey: Self.nextKey)
        wake()
    }

    /// 許しを取り消した、退会した。使わず、置いた物も消す
    func disallowed() { removeAll(after: upkeep) }

    /// 設定から削除した。もう一度許すまで落とし直さない
    func removeByUser() {
        if let refusal { sources?.defaults.set(true, forKey: refusal) }
        removeAll(after: upkeep)
    }

    private func removeAll(after before: Task<Void, Never>?) {
        guard let store = sources?.store else { return }
        let running = work
        running?.cancel()
        work = nil
        use(nil)
        upkeep = Task {
            await before?.value
            await running?.value
            // 待つ間に読み終えた目録も使わない
            self.use(nil)
            await OffMain.run { store.removeAll() }
        }
    }

    /// 退会した人の印を消す
    nonisolated static func removeData(for userId: String, defaults: UserDefaults) {
        if let key = PerUserFlag.key(base: refusedKey, userId: userId) { defaults.removeObject(forKey: key) }
    }

    // MARK: - 通信

    nonisolated private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 15 * 60
        configuration.allowsCellularAccess = false
        #if canImport(Darwin)
        // 落としている途中で回線が替わったときも、ここで止まる
        configuration.allowsExpensiveNetworkAccess = false
        configuration.allowsConstrainedNetworkAccess = false
        #endif
        return URLSession(configuration: StoreDemo.guarded(configuration))
    }()

    /// ファイルに落とす（中身をメモリに持たない）
    nonisolated static func download(_ url: URL, to place: URL) async throws {
        let (file, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try FileManager.default.moveItem(at: file, to: place)
    }
}

/// iPhone の空き（設定アプリの「iPhone ストレージ」に近い数え方）
enum DeviceSpace {
    /// 読めなければ nil
    ///
    /// **理由の申告が要る API**。`PrivacyInfo.xcprivacy` に 85F4.1（本人に見せる・`OfflineSavedView`）と
    /// E174.1（書く前に足りるか確かめる・`PlacePartsCenter`）で申告してある。ほかの使い方をするなら理由を足すこと
    static func free() -> Int64? {
        #if os(Linux)
        return nil
        #else
        let home = URL(fileURLWithPath: NSHomeDirectory())
        return (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
        #endif
    }
}
