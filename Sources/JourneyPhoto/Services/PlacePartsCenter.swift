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
/// - 小分けに落とし、届いた分は端末に残す。途中で切れたら、次に前面へ戻ったときに続きから
/// - サーバーの失敗と、中身の合わない物は、しばらく置いてからやり直す。それまで撮影地の候補は AI の答えのまま
/// - 許しを取り消したら使わず、置いた物も消す。設定から削除した人には、もう一度許すまで落とし直さない
/// - モデルは、使い終わって少し経つか、メモリが足りなくなったら放す。作れなければ、その起動の間は試さない。
///   画面を見ている間の読み込みで2回続けてアプリが落ちたモデルも、もう読み込まない（許し直すか削除すると、やり直す）
/// - 置き場を触る仕事は1列に並べる（`enqueue`）。**前に並んだ仕事しか待たない**ので、待ち合って止まることが無い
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
        /// 1つの、その範囲だけを受け取る（nil は全部）
        var fetch: @Sendable (URL, Range<Int>?) async throws -> Data = { try await PlacePartsCenter.download($0, $1) }
        /// 写真を AI に見せることを許していて、位置を載せる人か
        var isAllowed: () -> Bool = { PhotoPlaceAI.shared.isOn }
        var person: () -> String? = { AIServerConsent.currentUserId }
        /// 落としてよい回線か
        var isUnmetered: () -> Bool
        /// 画面を見ている間か（裏で終わらされた回を、モデルのせいにしない）
        var isActive: () -> Bool = { UIApplication.shared.applicationState == .active }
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
    /// 1回に受け取る大きさ。切れたときに捨てるのは、いちばん多くてこの分だけ
    static let piece = 1_000_000
    /// 1つも受け取れずに切れたあと、次に試すまで（秒）。遅い回線で、同じ所を何度も受け取っては捨てない
    static let stallAfter: TimeInterval = 30 * 60
    /// サーバーや置き場の失敗のあと、次に試すまで（秒）。少しでも進んで切れた回は、待たずに続きから
    static let retryAfter: TimeInterval = 6 * 3600
    /// そろったあと、新しい物があるか見に行くまで。最後まで届いて中身が違ったときも、何度も落とさないようにこれだけ置く（秒）
    static let checkAfter: TimeInterval = 3 * 86_400
    /// 使い終わってから放すまで（秒）
    static let idle: Double = 60
    /// 読み込みを待つ上限（秒）。過ぎても読み込みは続き、終わったら次から使う
    static let loadLimit: TimeInterval = 60
    /// 落とす物とは別に残しておく空き
    static let spareSpace: Int64 = 300_000_000
    /// 読み込みの途中でアプリが落ちてよい回数
    static let trialLimit = 2

    nonisolated static let refusedKey = "place.parts.refused"
    /// 失敗のあと、次に試してよい時刻
    nonisolated static let nextKey = "place.parts.next"
    /// そろっているとき、次に目録を見に行く時刻。部品が端末に無ければ見ない（機種を替えると、部品は控えから戻らない）
    nonisolated static let checkKey = "place.parts.check"
    nonisolated static let trialKey = "place.parts.trial"

    private var sources: Sources?
    private var installed: PlacePartsManifest?
    /// モデルを作れなかった（時間切れは入れない）
    private var hasFailed = false
    /// 読み込みが上限を過ぎても終わっていない
    private var isSlow = false
    private var matcher: PlaceMatcher?
    private var loading: Task<PlaceMatcher?, Never>?
    private var idleTimer: Task<Void, Never>?
    /// 起動のときに置き場を読む仕事
    private var opening: Task<Void, Never>?
    /// いちばん後ろに並んだ仕事
    private var last: Task<Void, Never>?
    /// 並んでいる仕事の数
    private var pending = 0
    /// 少し待ってから落とす
    private var delay: Task<Void, Never>?
    private var fetching: Task<Void, Never>?
    /// 落としている間に、また見に行くように頼まれた
    private var again = false
    /// 今の回で、受け取り始めたか、1つでも届いたか
    private var hasAsked = false, hasReceived = false
    private let watches = Locked<[NSObjectProtocol]>([])

    init() {}

    deinit { for watch in watches.value { NotificationCenter.default.removeObserver(watch) } }

    /// 起動のときに1回。呼ばなければ何も動かない（UI テスト）
    func start(_ sources: Sources) {
        guard self.sources == nil else { return }
        self.sources = sources
        watch(UIApplication.didReceiveMemoryWarningNotification) { $0.release() }
        // 裏に回ったあとに終わったのは、モデルのせいではない
        watch(UIApplication.willResignActiveNotification) { if $0.loading != nil { $0.forgetTrials() } }
        opening = enqueue { center in
            let found = await OffMain.run { [store = sources.store] in store.installed() }
            guard let found else { return }
            center.use(found)
            sources.onReady()
        }
    }

    /// 知らせは主スレッドで届く
    private func watch(_ name: Notification.Name, _ act: @escaping @MainActor (PlacePartsCenter) -> Void) {
        let made = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }
        watches.withLock { $0.append(made) }
    }

    /// 置き場を触る仕事を後ろに並べる。🔴 `body` の中で、並んでいる仕事（`last`、`fetching`）を待たない
    @discardableResult
    private func enqueue(_ body: @escaping @MainActor (PlacePartsCenter) async -> Void) -> Task<Void, Never> {
        let before = last
        pending += 1
        let job = Task {
            await before?.value
            await body(self)
            self.pending -= 1
        }
        last = job
        return job
    }

    private func use(_ manifest: PlacePartsManifest?) {
        guard manifest != installed else { return }
        installed = manifest
        hasFailed = false
        size = manifest?.bytes ?? 0
        release()
    }

    // MARK: - 貸し出す

    /// 見比べられるか（部品がそろっていて、許していて、この起動でモデルを作れなかったことが無い）
    var isReady: Bool { sources?.isAllowed() == true && installed != nil && !hasFailed && !isSlow }

    /// 見比べる係。用意できなければ nil。読み込みは見比べの列で1回だけ走り、待つのをやめても続く
    func currentMatcher() async -> PlaceMatcher? {
        await opening?.value
        guard isReady, let sources, let installed else { return nil }
        if let matcher {
            keepForAWhile()
            return matcher
        }
        let job = loading ?? Task {
            let made = await self.load(installed, sources)
            self.loading = nil
            // 待ち切れなかった分は、次から使う
            if self.isSlow {
                self.isSlow = false
                if made != nil { sources.onReady() }
            }
            return made
        }
        loading = job
        let made = await AsyncTimeout.firstWithin(seconds: loadLimit) { Optional(await job.value) }
        if made == nil, loading != nil, !Task.isCancelled { isSlow = true }
        return isReady ? made ?? nil : nil
    }

    /// 読み込みを待つ秒数と、1回に受け取る大きさ（試験は小さくする）
    var loadLimit = PlacePartsCenter.loadLimit
    var piece = PlacePartsCenter.piece

    private func load(_ manifest: PlacePartsManifest, _ sources: Sources) async -> PlaceMatcher? {
        // 読み込みの途中でアプリが落ちると、数が残る。同じモデルで何度も落とさない
        let trials = (sources.defaults.dictionary(forKey: Self.trialKey) as? [String: Int])?[manifest.model.path] ?? 0
        guard trials < Self.trialLimit else {
            hasFailed = true
            return nil
        }
        if sources.isActive() { sources.defaults.set([manifest.model.path: trials + 1], forKey: Self.trialKey) }
        // 上限は付けない（アプリが止まっていた間も時間に数えられ、できた係まで捨てる）。待つ側に付ける
        let made = await withCheckedContinuation { continuation in
            PlaceMatcher.line.async { [store = sources.store, make = sources.makeMatcher] in continuation.resume(returning: make(store, manifest)) }
        }
        forgetTrials()
        guard installed == manifest else { return nil }
        guard let made else {
            hasFailed = true
            dropIfBroken(manifest, sources)
            return nil
        }
        matcher = made
        keepForAWhile()
        return made
    }

    /// 中身が壊れていたら消して、しばらくしてから落とし直す
    private func dropIfBroken(_ manifest: PlacePartsManifest, _ sources: Sources) {
        enqueue { center in
            let store = sources.store
            let (isIntact, found) = await OffMain.run { (store.isIntact(manifest), store.installed()) }
            guard center.installed == manifest else { return }
            // 端末にはもう別の版がそろっている（それを消さずに使う）
            if let found, found != manifest {
                center.use(found)
                return
            }
            guard !isIntact else { return }
            center.use(nil)
            center.wait(Self.retryAfter, sources)
            await OffMain.run { store.removeAll() }
        }
    }

    private func forgetTrials() { sources?.defaults.removeObject(forKey: Self.trialKey) }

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
        guard fetching == nil else {
            again = true
            return
        }
        guard delay == nil, mayFetch, let sources else { return }
        delay = Task { [weak self] in
            await sources.sleep(Self.startDelay)
            guard !Task.isCancelled, let self else { return }
            self.delay = nil
            self.fetch(sources)
        }
    }

    private func fetch(_ sources: Sources) {
        again = false
        fetching = enqueue { center in
            guard !Task.isCancelled else { return }
            let isCut = await center.run(sources)
            guard !Task.isCancelled else { return }
            center.fetching = nil
            // 裏で止まって切れた回は、前面に戻った合図が先に来ている
            if isCut, center.again { center.wake() }
        }
    }

    /// 落としている、これから落とす、置き場を触っている（試験で見る）
    var isWorking: Bool { pending > 0 || delay != nil }

    private var mayFetch: Bool {
        guard let sources, sources.isAllowed(), sources.isUnmetered(), let refusal, !sources.defaults.bool(forKey: refusal) else { return false }
        let now = sources.now().timeIntervalSince1970
        return now >= sources.defaults.double(forKey: Self.nextKey)
            && (installed == nil || now >= sources.defaults.double(forKey: Self.checkKey))
    }

    /// この人が設定から削除した印の鍵
    private var refusal: String? { PerUserFlag.key(base: Self.refusedKey, userId: sources?.person()) }

    private func wait(_ seconds: TimeInterval, _ sources: Sources, for key: String = nextKey) {
        sources.defaults.set(sources.now().timeIntervalSince1970 + seconds, forKey: key)
    }

    /// 回線が変わった、許しが消えた
    private struct Stopped: Error {}

    /// - Returns: 途中で切れたか（続きから落とせる）
    private func run(_ sources: Sources) async -> Bool {
        guard mayFetch else { return false }
        let window = BackgroundWindow(name: "place-parts")
        defer { window.end() }
        (hasAsked, hasReceived) = (false, false)
        do {
            let list = try await sources.fetch(sources.base.appendingPathComponent(PlacePartsManifest.name), nil)
            let manifest = try JSONDecoder().decode(PlacePartsManifest.self, from: list)
            let store = sources.store, space = sources.freeSpace
            guard manifest.isUsable else {
                wait(Self.retryAfter, sources)
                return false
            }
            let missing = await OffMain.run {
                store.dropStale(manifest)
                return store.missing(manifest)
            }
            let need = Int64(missing.reduce(0) { $0 + $1.bytes })
            if need > 0, let free = await OffMain.run(space), free < need * 2 + Self.spareSpace {
                wait(Self.retryAfter, sources)
                return false
            }
            for file in missing { try await fetch(file, sources) }
            try stopIfNeeded(sources)
            if manifest != installed {
                try await OffMain.run { Result { try store.install(manifest) } }.get()
                // 置けたら回線は見ない（端末には新しい版しか無い。ここでやめると、無い版を使おうとする）
                guard !Task.isCancelled, sources.isAllowed() else { throw Stopped() }
                use(manifest)
                sources.onReady()
            }
            wait(Self.checkAfter, sources, for: Self.checkKey)
            return false
        } catch PlacePartsStore.Failure.broken {
            wait(Self.checkAfter, sources)
            return false
        } catch is DecodingError {
            wait(Self.retryAfter, sources)
            return false
        } catch URLError.badServerResponse {
            wait(Self.retryAfter, sources)
            return false
        } catch where error is Stopped || error is URLError || error is CancellationError {
            if hasAsked, !hasReceived, !Task.isCancelled { wait(Self.stallAfter, sources) }
            return true
        } catch {
            // 端末に書けない、移せない
            if !Task.isCancelled { wait(Self.retryAfter, sources) }
            return false
        }
    }

    private func stopIfNeeded(_ sources: Sources) throws {
        if Task.isCancelled || !sources.isAllowed() || !sources.isUnmetered() { throw Stopped() }
    }

    /// 1つを、届いている所の続きから小分けに落とす
    private func fetch(_ file: PlacePartsManifest.File, _ sources: Sources) async throws {
        let store = sources.store, url = sources.base.appendingPathComponent(file.path)
        var received = await OffMain.run { store.received(file) }
        while received < file.bytes {
            try stopIfNeeded(sources)
            hasAsked = true
            let range = received..<min(received + piece, file.bytes)
            let data = try await sources.fetch(url, range)
            // 範囲を無視して全部を返した答えも、捨てずに使う
            let isWhole = data.count == file.bytes
            guard isWhole || data.count == range.count else { throw URLError(.badServerResponse) }
            let start = isWhole ? 0 : received
            try await OffMain.run { Result { try store.append(data, to: file, at: start) } }.get()
            received = start + data.count
            hasReceived = true
        }
        try await OffMain.run { Result { try store.finish(file) } }.get()
    }

    // MARK: - 許しと削除

    /// 写真を AI に見せることを許した。前に削除した人の分も、もう一度落とす。作れなかったモデルも、もう一度試す
    func allowed() {
        guard let sources else { return }
        if let refusal { sources.defaults.removeObject(forKey: refusal) }
        sources.defaults.removeObject(forKey: Self.nextKey)
        hasFailed = false
        forgetTrials()
        wake()
    }

    /// 許しを取り消した、退会した。使わず、置いた物も消す
    func disallowed() {
        guard let store = sources?.store else { return }
        delay?.cancel()
        delay = nil
        fetching?.cancel()
        fetching = nil
        again = false
        use(nil)
        forgetTrials()
        enqueue { center in
            // 並んでいる間に読み終えた目録も使わない
            center.use(nil)
            await OffMain.run { store.removeAll() }
        }
    }

    /// 設定から削除した。もう一度許すまで落とし直さない
    func removeByUser() {
        if let refusal { sources?.defaults.set(true, forKey: refusal) }
        disallowed()
    }

    /// 退会した人の印を消す
    nonisolated static func removeData(for userId: String, defaults: UserDefaults) {
        if let key = PerUserFlag.key(base: refusedKey, userId: userId) { defaults.removeObject(forKey: key) }
    }

    // MARK: - 通信

    nonisolated private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 5 * 60
        configuration.allowsCellularAccess = false
        #if canImport(Darwin)
        // 落としている途中で回線が替わったときも、ここで止まる
        configuration.allowsExpensiveNetworkAccess = false
        configuration.allowsConstrainedNetworkAccess = false
        #endif
        return URLSession(configuration: StoreDemo.guarded(configuration))
    }()

    /// 小分けに受け取る（一時フォルダには何も残らない）
    nonisolated static func download(_ url: URL, _ range: Range<Int>?) async throws -> Data {
        var request = URLRequest(url: url)
        // 縮めた物の途中からは受け取れない
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let range { request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range") }
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 || (status == 206 && range != nil) else {
            throw URLError(.badServerResponse)
        }
        return data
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
