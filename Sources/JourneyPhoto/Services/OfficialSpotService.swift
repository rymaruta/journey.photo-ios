import Foundation

// Linux では URLSession が別モジュールに居る（`PublicGalleryService` と同じ理由）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 撮影スポットの索引（`app/data/spots.json`）。
///
/// **API ではなく、静的サイトに置かれた JSON を読む。** Web の
/// `content/spots.json`（人が持つ台帳）から、Next のルートハンドラが
/// アプリ向けの薄い索引を書き出し、サイト直下に配る。写真の一覧
/// （`PublicGalleryService`）と同じ4段で読む:
///
///     控え（60秒） → 通信 → 圏外なら前回のぶん → 読めなければ前回のぶん
///
/// **電波が弱い回は、通信を待ち切らずに前回のぶんを先に出す**（`slowWait`・2026-12-26）。通信は裏で続け、
/// 終われば端末の控えに入るので、新しい行は次に読む時から出る。開いている画面の行は途中で入れ替えない
/// （ホームと「探す」は一度読んだ索引を持ち続けるので、アプリを開き直した時に新しくなる）。
/// 前回の索引に載っていないだけでは「無い」と決めない（`lookUp`・`readIndex(waitsForLatest:)`）。
///
/// 違いは**取れなくても写真の機能を止めない**こと。本番は Web の変更が
/// `main` に入るまでこの URL が 404 で、そのあいだ地図はスポットのピンを
/// 出さないだけ——呼ぶ側（`PhotoMapViewModel`）は `try?` で受ける。
///
/// **404 だけは控えに落とさない。** 404 は「索引を下げた」なので、空を返して
/// 控えも消す（下げたものを圏外で出し続けない）。5xx（サーバーの都合）と
/// 圏外は控えがあればそれを出す。
///
/// **スポットのための API は足していない**（`AppConfig.publicSpotsURL` の注記）。
///
/// ## 分けた置き場（2026-10-07）
///
/// 数千〜数万件に増やすため、Web は**軽い索引**（`spot-feed/index.json`・全件）と**区分ごとの詳細**
/// （`spot-feed/<区分>.json`・行は `spots.json` と同じ）に分けて配る。古い `spots.json` は
/// 2026-10-07 の行で固定。このサービスは**索引を先に読み**、詳細は要る区分だけ後から重ねる
/// （`withDetails`・詳細の和が小さいうちは全区分）。分けた置き場が無い Web なら `spots.json` に戻る。
/// 設計は photo-gallery の `docs/spot-feed-sharding.md`
actor OfficialSpotService {

    private let url: URL
    private let session: URLSession
    private let snapshot: SpotSnapshotStore
    /// 索引の要求を出す**直前**に待つ口。**本番は nil**（何もしない）。
    /// 試験が「索引が遅い回」を作るのに使う（`PublicGalleryService` の
    /// `beforeLiveRequest` と同じ理由）
    private let beforeRequest: (@Sendable () async -> Void)?
    /// 撮影スポットの本文を読む係（`fetchBody`）
    nonisolated let bodyLoader: SpotBodyLoader
    /// 前回の控えがあるとき、通信をここまで待つ（秒）。過ぎたら控えを先に返す
    private let slowWait: TimeInterval
    static let slowWait: TimeInterval = 3

    /// 分けた置き場の索引（`spot-feed/index.json`）。**nil なら古い置き場だけを読む**（`splitFeed`）
    private let feedIndexURL: URL?
    /// 分けた置き場の控えの名前の頭（`<頭>-index.json`・`<頭>-<区分>.json`）
    private let feedSnapshotPrefix: String
    /// 詳細の和（索引の `shards[].bytes` の和）がこれ以下なら、索引のあと**全区分を読む**
    let detailPrefetchBudget: Int
    /// 区分の要求を出す**直前**に待つ口。**本番は nil**。試験が「区分を読んでいる途中」を作るのに使う
    /// （`beforeRequest` と同じ理由）
    private let beforeShardRequest: (@Sendable () async -> Void)?

    /// - Parameters:
    ///   - splitFeed: 分けた置き場（`url` の隣の `spot-feed/index.json`・本番は
    ///     `app/data/spot-feed/index.json`）を先に読むか。false なら古い置き場だけ（試験用）
    init(url: URL = AppConfig.publicSpotsURL,
         session: URLSession? = nil,
         snapshot: SpotSnapshotStore = SpotSnapshotStore(),
         beforeRequest: (@Sendable () async -> Void)? = nil,
         bodyLifetime: TimeInterval = OfficialSpotService.cacheLifetime,
         missingBodyLifetime: TimeInterval = OfficialSpotService.cacheLifetime * 10,
         bodyStore: SpotBodyStore = SpotBodyStore(),
         slowWait: TimeInterval = OfficialSpotService.slowWait,
         splitFeed: Bool = true,
         feedSnapshotPrefix: String = "spot-feed",
         detailPrefetchBudget: Int = OfficialSpotService.detailPrefetchBudget,
         beforeShardRequest: (@Sendable () async -> Void)? = nil) {
        self.beforeShardRequest = beforeShardRequest
        self.url = url
        self.feedIndexURL = splitFeed
            ? url.deletingLastPathComponent().appendingPathComponent("spot-feed").appendingPathComponent("index.json")
            : nil
        self.feedSnapshotPrefix = feedSnapshotPrefix
        self.detailPrefetchBudget = detailPrefetchBudget
        self.snapshot = snapshot
        self.beforeRequest = beforeRequest
        self.slowWait = slowWait
        let used: URLSession
        if let session {
            used = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = APIClient.requestTimeout
            // 索引は `public, max-age=3600` で配られるが、端末側の控えは
            // 自分で持つ（`snapshot` と版の印）ので、URLSession には溜めさせない
            // （要求の側でも付けている——`ConditionalGet.plainRequest`）
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            used = URLSession(configuration: StoreDemo.guarded(config))
        }
        self.session = used
        self.bodyLoader = SpotBodyLoader(directory: url.deletingLastPathComponent().appendingPathComponent("spots"),
                                         session: used, store: bodyStore, lifetime: bodyLifetime,
                                         missingLifetime: missingBodyLifetime, slowWait: slowWait,
                                         beforeRequest: beforeRequest)
    }

    /// 直前に取れた索引と、その時刻。**短い間だけ使い回す**
    /// （地図を開くたびに 1,400件を落とし直さない）
    private var cached: [OfficialSpot]?
    private var cachedAt: Date?
    /// `cached` が前回の分か（通信できずに控えか、固定された古い置き場に倒れた回）
    private var cachedIsPrevious = false
    static let cacheLifetime: TimeInterval = 60

    /// 読み終えた索引を覚える。**遅れて失敗した読み込みで、先に読めた新しい索引を上書きしない**
    /// （引き下げ更新が先に終わり、前から走っていた通信があとで時間切れになった回）
    private func remember(_ read: IndexRead) {
        if read.isPrevious, freshCache != nil, !cachedIsPrevious { return }
        cached = read.rows
        cachedAt = Date()
        cachedIsPrevious = read.isPrevious
    }

    private var freshCache: [OfficialSpot]? {
        guard let cached, let cachedAt,
              Date().timeIntervalSince(cachedAt) < Self.cacheLifetime else { return nil }
        return cached
    }

    /// - Parameter force: 控えを無視して取り直す（引き下げ更新）。
    ///
    /// **分けた置き場（`spot-feed/index.json`・2026-10-07）を先に読む。** 返す行は索引の行で、
    /// 読めている区分の詳細を重ねたもの（`withLoadedDetails`）。詳細の和が小さいうち
    /// （`detailPrefetchBudget` 以下）は全区分をここで読む——画面の見え方は古い置き場と同じ。
    /// 超えたら、要る画面が `withDetails` で要る区分だけ読む。
    ///
    /// **分けた置き場が無い（404）・知らない版・読めず控えも無い**ときは、今までどおり
    /// 古い置き場（`spots.json`）を読む（新しい置き場をまだ出していない Web）
    ///
    /// **同時に来た呼び出しは1本にまとめる**（2026-12-13・軽量化）。起動直後のホームでは、上の札・今日のクイズ・
    /// 行きたい場所の札・友だちの札がほぼ同時に呼び、60秒の控え（`freshCache`）が空のうちは、それぞれが約 1.1MB の
    /// 索引を取りに行って解析し直していた（actor でも `await` の間に次の呼び出しが入る）。走っている取得があれば、
    /// それを待つだけにする（公開一覧の `staticInFlight` と同じ形）。返す行は同じ。`force` は待たずに取り直す
    ///
    /// **始めてから `slowWait` 秒を過ぎても終わらず、端末に前回の索引があれば、それを返す**（2026-12-26）。
    /// 通信は止めない。60秒の控え（`cached`）には入れない。前回の索引が無い回と `force` は、今までどおり待つ
    func fetchIndex(force: Bool = false) async throws -> [OfficialSpot] {
        try await readIndex(force: force).rows
    }

    /// 読んだ索引と、それが前回の分か
    struct IndexRead: Sendable {
        let rows: [OfficialSpot]
        /// 通信できない・待ち切れないので、端末に残っている前回の分を返した。**載っていないことを「無い」と決めない**
        let isPrevious: Bool

        /// 行きたい場所の観光スポットが全部載っているか
        func covers(wishlist keys: Set<String>) -> Bool {
            // 壊れた鍵（`SPOT-`）はどの索引にも載らないので数えない
            let wanted = Set(keys.compactMap(SavedSpotKey.slug(fromOfficial:)).filter { !$0.isEmpty })
            return wanted.isEmpty || wanted.isSubset(of: Set(rows.map(\.slug)))
        }

        /// プランの観光スポットが全部載っているか
        func covers(spotIds: Set<String>) -> Bool {
            spotIds.isEmpty || spotIds.isSubset(of: Set(rows.map(\.spotId)))
        }
    }

    /// `fetchIndex` と同じ読み方で、前回の分かも返す。
    /// - Parameter waitsForLatest: 走っている通信があればそれに乗り、`slowWait` で切り上げずに終わりまで待つ
    ///   （`force` と違い、読んだばかりなら取り直さない）。答えを残す・「無い」と決める所だけに使う
    func readIndex(force: Bool = false, waitsForLatest: Bool = false) async throws -> IndexRead {
        if !force, let fresh = freshCache, !(waitsForLatest && cachedIsPrevious) {
            return IndexRead(rows: withLoadedDetails(fresh), isPrevious: cachedIsPrevious)
        }
        let running: Running<IndexRead>
        if !force, let current = indexInFlight {
            running = current.running
        } else {
            indexSeq += 1
            let seq = indexSeq
            running = Running(task: Task { try await self.loadIndex(seq: seq, force: force) })
            indexInFlight = (seq, running)
        }
        do {
            if !force, !waitsForLatest {
                if let result = await running.result(within: slowWait) { return try result.get() }
                if !Task.isCancelled, let rows = snapshotRows() {
                    // 詳細も端末にある分だけ重ねる（通信しない）
                    await loadShards(Set(shardTable.keys), network: false)
                    return IndexRead(rows: withLoadedDetails(rows), isPrevious: true)
                }
            }
            return try await running.task.valueReleasingOnCancel()
        } catch is CancellationError {
            // 待っていた側が取り消された（取得は続き、終われば控えに入る）。手元の控えがあれば出す
            if let cached { return IndexRead(rows: withLoadedDetails(cached), isPrevious: true) }
            throw APIError.unreachable
        }
    }

    /// 前回の索引で足りる（要る所が全部載っている）ならすぐ返し、**足りない時だけ**続けている通信の終わりまで待つ。
    /// 最新を読めなければ前回の分を返す
    func fetchIndex(ifPrevious isEnough: @Sendable (IndexRead) -> Bool) async throws -> [OfficialSpot] {
        let read = try await readIndex()
        guard read.isPrevious, !isEnough(read) else { return read.rows }
        return ((try? await readIndex(waitsForLatest: true)) ?? read).rows
    }

    /// いまの索引だけ。通信の終わりまで待ち、前回の分しか読めなければ nil（答えがプランなどに残る所に使う）
    func latestIndex() async -> [OfficialSpot]? {
        guard let read = try? await readIndex(waitsForLatest: true), !read.isPrevious else { return nil }
        return read.rows
    }

    /// 1か所を引いた結果
    enum SpotLookup: Sendable {
        /// 見つかった行と、それの載っている索引
        case found(OfficialSpot, index: [OfficialSpot])
        /// いまの索引に無い（消えた・名前が変わった）
        case absent
        /// 分からない（読めない・前回の索引にしか当たれない）
        case unknown
    }

    /// 1か所を索引から引く。**前回の索引に無ければ、走っている通信の終わりまで待って引き直す**
    /// （控えのあとに公開された所を「見つかりません」と言わない）
    func lookUp(_ matches: @Sendable (OfficialSpot) -> Bool) async -> SpotLookup {
        guard var read = try? await readIndex() else { return .unknown }
        if read.isPrevious, !read.rows.contains(where: matches) {
            guard let latest = try? await readIndex(waitsForLatest: true) else { return .unknown }
            read = latest
        }
        if let spot = read.rows.first(where: matches) { return .found(spot, index: read.rows) }
        return read.isPrevious ? .unknown : .absent
    }

    /// 走っている索引の取得（`fetchIndex` がまとめる）。番号は始めた順
    private var indexInFlight: (seq: Int, running: Running<IndexRead>)?
    private var indexSeq = 0

    /// 走っている分けた置き場の索引の通信。`fetchIndex` と `fetchIndexRows` で1本（電波が弱いとき、同じ約1MB を2本取らない）
    private var feedInFlight: (seq: Int, running: Running<FeedRead>)?

    private func startFeed(_ indexURL: URL, force: Bool) -> Running<FeedRead> {
        if !force, let feedInFlight { return feedInFlight.running }
        indexSeq += 1
        let seq = indexSeq
        let running = Running<FeedRead>(task: Task {
            await self.beforeRequest?()
            let read = await self.fetchFeedIndex(indexURL)
            if self.feedInFlight?.seq == seq { self.feedInFlight = nil }
            return read
        })
        feedInFlight = (seq, running)
        return running
    }

    /// 端末に残っている前回の索引の行（通信しない）。無ければ nil。
    ///
    /// 走っている通信が先に同じ索引を持っていれば持ち直さない（`adopt` は指紋の無い詳細を捨てるので、
    /// 圏外で出している前回の写真まで外れる）
    private func snapshotRows() -> [OfficialSpot]? {
        guard feedIndexURL != nil, let parsed = snapshotIndex(feedIndexStore) else { return nil }
        return shardTable == parsed.table ? parsed.rows : adopt(parsed)
    }

    private var feedIndexStore: SpotSnapshotStore { SpotSnapshotStore(fileName: "\(feedSnapshotPrefix)-index.json") }

    private func loadIndex(seq: Int, force: Bool) async throws -> IndexRead {
        defer { if indexInFlight?.seq == seq { indexInFlight = nil } }
        guard let feedIndexURL else {
            await beforeRequest?()
            resetFeedState()
            return try await fetchLegacyIndex(isPrevious: false)
        }
        let feed = try await startFeed(feedIndexURL, force: force).task.value
        guard case .read(let read) = feed else {
            resetFeedState()
            return try await fetchLegacyIndex(isPrevious: feed.failed)
        }
        await loadShards(Set(shardTable.keys), network: totalDetailBytes <= detailPrefetchBudget)
        // 🔴 **区分を読み終えてから控える**（2026-10-07 のレビュー）。先に控えると、読んでいる間に
        // 来た別の呼び出しが60秒の控えから「索引だけの行」を受け取り、写真・季節の文が欠けた画面になる
        remember(read)
        return IndexRead(rows: withLoadedDetails(read.rows), isPrevious: read.isPrevious)
    }

    /// **索引の行だけ**（名前・別名・座標・地域）。区分の詳細は待たない。
    ///
    /// 送る前の判断（`PlaceCoordsRule`・撮影地が写真の近くのスポットを指すか）に使う。`fetchIndex` は
    /// 詳細の和が小さいうちは全区分を読み終えるまで返らないので、遅い通信では索引が手元にあるのに
    /// 待ちの上限（2秒）を過ぎて「索引なし」に倒れ、近くのスポットを書いた写真の座標を落としていた
    /// （2026-10-09 のレビュー）。**60秒の控えには置かない**——置くと、地図などが詳細の無い行を受け取る。
    /// 取れなければ nil（呼ぶ側は「分からない」として扱う）。電波が弱い回に前回の索引を先に返すのは `fetchIndex` と同じ。
    ///
    /// `waitsForLatest`: 載っていないことで何かを消す所（写真の位置のピン）が使う。通信の終わりまで待ち、
    /// 🔴 **前回の分しか読めなければ nil**（前回の索引に無いだけでピンを消すと、サーバーの座標が戻せない）
    func fetchIndexRows(waitsForLatest: Bool = false) async -> [OfficialSpot]? {
        if let fresh = freshCache, !(waitsForLatest && cachedIsPrevious) { return withLoadedDetails(fresh) }
        var feedFailed = false
        if let feedIndexURL {
            let running = startFeed(feedIndexURL, force: false)
            if !waitsForLatest, await running.result(within: slowWait) == nil, let rows = snapshotRows() {
                return withLoadedDetails(rows)
            }
            guard let feed = try? await running.task.valueReleasingOnCancel() else { return nil }
            if case .read(let read) = feed {
                return waitsForLatest && read.isPrevious ? nil : withLoadedDetails(read.rows)
            }
            feedFailed = feed.failed
        }
        // 分けた置き場が使えない Web。古い置き場は1ファイルに全部（`fetchIndex` と同じ道）
        resetFeedState()
        guard let read = try? await fetchLegacyIndex(isPrevious: feedFailed) else { return nil }
        return waitsForLatest && read.isPrevious ? nil : read.rows
    }

    /// 古い置き場（`spots.json`・1ファイルに全部）。**2026-10-07 の行で固定**されている。
    /// - Parameter isPrevious: 分けた置き場があるのに読めなかった回。固定の行に無いだけでは「無い」と言えない
    private func fetchLegacyIndex(isPrevious: Bool) async throws -> IndexRead {
        func keep(_ rows: [OfficialSpot]) -> IndexRead {
            let read = IndexRead(rows: rows, isPrevious: isPrevious)
            remember(read)
            return read
        }
        func fromSnapshot() -> IndexRead? {
            snapshot.load().map { IndexRead(rows: $0, isPrevious: true) }
        }
        let data: Data
        let response: URLResponse
        do {
            try RequestCancellation.throwIfCancelled()
            // **条件付きで取る**（`ConditionalGet`・写真の一覧と同じ部品）。
            // 変わっていなければ 304 で、端末の控えを使う
            let snapshot = self.snapshot
            let outcome = try await ConditionalGet.fetch(url, session: session, validators: snapshot.validators) {
                snapshot.load()
            }
            switch outcome {
            case .notModified(let spots):
                return keep(spots)
            case .fetched(let body, let reply):
                (data, response) = (body, reply)
            }
        } catch {
            // **圏外なら前回のぶんを出す。** 出せなければそのとき初めて諦める
            if let previous = fromSnapshot() { return previous }
            throw APIError.unreachable
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.decoding("HTTP 応答ではありません")
        }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 404 {
                // 索引が無い＝下げた。古い控えを出さず、控えも消す。
                // 60秒は「無い」を覚える（地図を開くたびに叩き直さない）
                snapshot.clear()
                return keep([])
            }
            if let previous = fromSnapshot() { return previous }
            throw APIError.server(status: http.statusCode, message: "")
        }
        // **200 の HTML は読もうとする前に退ける。** キャプティブポータル
        // （ホテル・空港の Wi-Fi）は JSON の要求にも 200 でログイン画面を返す。
        // 中身の復号で弾けることが多いが、種別が言っているなら先に信じる
        // ——控えに落とすと、次から圏外でその HTML が「索引」として出る
        if Self.isHTML(http) {
            DevLog.print("[spots] 索引の応答が HTML でした（キャプティブポータルの可能性）")
            if let previous = fromSnapshot() { return previous }
            throw APIError.decoding("索引の応答が HTML でした")
        }
        do {
            let list = try JSONDecoder.api.decode(LenientOfficialSpotList.self, from: data)
            if list.dropped > 0 {
                // 黙って捨てない。**どの行が出ていないのか**を追えるように
                DevLog.print("[spots] 読めなかった・重複した索引の行を\(list.dropped)件落としました")
            }
            let spots = list.spots
            // **読めたものだけを控える。** 1件も読めなかった回も控えない
            // ——前回の良い控えを空で上書きしない（本当に0件なら dropped も0）
            if !spots.isEmpty || list.dropped == 0 {
                snapshot.save(data, validator: HTTPValidator(response: http))
            } else {
                // 控えていない中身の印を残さない（`PublicGalleryService` と同じ）
                snapshot.validators.clear()
            }
            return keep(spots)
        } catch {
            if let previous = fromSnapshot() { return previous }
            throw APIError.decoding(String(describing: error))
        }
    }

    // MARK: - 分けた置き場（`/app/data/spot-feed/`・2026-10-07）

    /// 詳細の和の既定の上限。2026-10-07 の公開 1,079件で詳細の和は約 0.9MB（古い `spots.json` と同じ量）。
    /// これを超えるまでは全区分を読み、画面の見え方を今と変えない
    static let detailPrefetchBudget = 1_500_000

    /// 索引の区分の表（鍵 → 大きさ・指紋）
    struct ShardInfo: Equatable, Sendable {
        let bytes: Int
        /// 区分のファイルの指紋（`ValidatorStore.fingerprint` と同じ式）。合う控えなら取りに行かない
        let hash: String?
    }

    /// 読めた索引（`ConditionalGet` で控えから読むときも同じ形）
    struct ParsedFeedIndex: Sendable {
        let rows: [OfficialSpot]
        let table: [String: ShardInfo]
        let aliases: [String: [String]]
        /// `spotId` → 区分（今の索引の）
        let shardOf: [String: String]
        let dropped: Int
    }

    /// 索引の読み方の結果
    enum FeedIndexDecoding: Sendable {
        case ok(ParsedFeedIndex)
        /// 知らない版（`v`）。**古い置き場に戻る**
        case unknownVersion
        /// 読めない中身
        case broken
    }

    /// 分けた置き場が言う版。形を互換なしに変えたら Web が上げる
    static let feedVersion = 1

    private var shardTable: [String: ShardInfo] = [:]
    /// 読めた区分の詳細（`spotId` → 行）と、そのとき索引が言っていた指紋
    private var details: [String: (rows: [String: OfficialSpot], hash: String?)] = [:]
    /// 走っている区分の読み込み（区分ごとに1本）
    private var shardLoads: [String: Task<ShardDownload, Never>] = [:]
    /// 取れなかった区分を叩き直さない時刻
    private var shardRetryAt: [String: Date] = [:]
    /// 索引の別名（slug → 別名）。分けた置き場を読めた回だけ
    private var indexAliases: [String: [String]]?
    /// `spotId` → 区分。**今の索引から引く**——画面が持っている行の `shard` は読んだ時点のもので、
    /// サーバーが区分を割り直したあとは古い（2026-10-07 のレビュー）
    private var shardOf: [String: String] = [:]

    /// 行の今の区分（今の索引に無ければ行が持つもの）
    private func currentShard(_ row: OfficialSpot) -> String? {
        shardOf[row.spotId] ?? row.shard
    }

    private var totalDetailBytes: Int { shardTable.values.reduce(0) { $0 + $1.bytes } }

    private func resetFeedState() {
        shardTable = [:]
        details = [:]
        indexAliases = nil
        shardOf = [:]
    }

    /// 分けた置き場の読み方の結果。`.read` 以外は古い置き場へ
    private enum FeedRead: Sendable {
        case read(IndexRead)
        /// 分けた置き場が無い（404）・知らない版
        case unavailable
        /// 通信できない・壊れた中身で、端末の控えも無い
        case failed

        var failed: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    /// 索引を読む
    private func fetchFeedIndex(_ indexURL: URL) async -> FeedRead {
        let store = feedIndexStore
        func fromSnapshot() -> FeedRead {
            guard let parsed = snapshotIndex(store) else { return .failed }
            return .read(IndexRead(rows: adopt(parsed), isPrevious: true))
        }
        func latest(_ parsed: ParsedFeedIndex) -> FeedRead {
            .read(IndexRead(rows: adopt(parsed), isPrevious: false))
        }
        do {
            try RequestCancellation.throwIfCancelled()
            let outcome: ConditionalGet.Outcome<ParsedFeedIndex> = try await ConditionalGet.fetch(
                indexURL, session: session, validators: store.validators
            ) { () -> ParsedFeedIndex? in
                // 304（変わっていない）。**同じ中身をもう解析していれば、それを使う**（`snapshotIndex`）
                await self.snapshotIndex(store)
            }
            switch outcome {
            case .notModified(let parsed):
                return latest(parsed)
            case .fetched(let data, let response):
                guard let http = response as? HTTPURLResponse else { return fromSnapshot() }
                if http.statusCode == 404 {
                    // 分けた置き場が無い（まだ出していない・下げた）。控えを出し続けない
                    store.clear()
                    parsedIndex = nil
                    return .unavailable
                }
                guard (200..<300).contains(http.statusCode), !Self.isHTML(http) else { return fromSnapshot() }
                switch decodeIndex(data) {
                case .ok(let parsed):
                    if parsed.dropped > 0 {
                        DevLog.print("[spots] 読めなかった・重複した索引の行・区分を\(parsed.dropped)件落としました")
                    }
                    // 読めた索引だけを控える（1件も読めず何か捨てた回は `.broken` で、ここに来ない）。
                    // 解析した結果も、控えた中身の指紋つきで持つ（次の 304・圏外で解析し直さない）
                    store.save(data, validator: HTTPValidator(response: http))
                    parsedIndex = (ValidatorStore.fingerprint(data), parsed)
                    return latest(parsed)
                case .unknownVersion:
                    // このアプリが知らない形。**古い置き場に戻る**（控えた古い版も出さない）
                    DevLog.print("[spots] 分けた置き場の索引が知らない版でした。古い置き場を読みます")
                    store.clear()
                    parsedIndex = nil
                    return .unavailable
                case .broken:
                    // 壊れた索引は控えない（解析した結果も持たない・`parsedIndex` は前回の良い控えのまま）。
                    // **前回の良い控え**か、無ければ古い置き場へ
                    DevLog.print("[spots] 分けた置き場の索引が読めませんでした")
                    store.validators.clear()
                    return fromSnapshot()
                }
            }
        } catch {
            // 圏外。控えがあればそれ、無ければ古い置き場（その控え）へ
            return fromSnapshot()
        }
    }

    /// 最後に解析した索引と、**その元の中身の指紋**（`ValidatorStore.fingerprint`・2026-10-31 判断・札 #429 アプリ 3）。
    ///
    /// 索引は約 1.1MB・2,853件（2026-10-31）で、解析が重い。60秒の控えを過ぎるたび（地図・ホームの段を開くたび）に
    /// サーバーが「変わっていない（304）」と答えても、端末の控えを読み直して解析し直していた。
    /// **端末の控えの中身の指紋がこれと同じなら、解析し直さずにこれを使う**（`snapshotIndex`）。
    /// 指紋で照らすので、別の入れ物が控えを書き替えた回は解析し直す。持つのは**読めた索引（`.ok`）だけ**
    /// ——壊れた索引・知らない版は持たない（控えないのと同じ決まり）
    private var parsedIndex: (fingerprint: String, parsed: ParsedFeedIndex)?

    /// 索引を解析した回数（試験が「304・圏外で解析し直していない」を見る）
    private(set) var feedIndexDecodeCount = 0

    private func decodeIndex(_ data: Data) -> FeedIndexDecoding {
        feedIndexDecodeCount += 1
        return Self.decodeFeedIndex(data)
    }

    /// 端末の控えの索引。**同じ中身をもう解析していれば、解析し直さない**。読めなければ nil
    private func snapshotIndex(_ store: SpotSnapshotStore) -> ParsedFeedIndex? {
        guard let data = store.loadData() else { return nil }
        let fingerprint = ValidatorStore.fingerprint(data)
        if let parsedIndex, parsedIndex.fingerprint == fingerprint { return parsedIndex.parsed }
        guard case .ok(let parsed) = decodeIndex(data) else { return nil }
        parsedIndex = (fingerprint, parsed)
        return parsed
    }

    /// 読めた索引を持つ。**指紋の変わった区分の詳細は捨てる**（下げた写真・直した文を出し続けない）
    private func adopt(_ parsed: ParsedFeedIndex) -> [OfficialSpot] {
        shardTable = parsed.table
        indexAliases = parsed.aliases
        shardOf = parsed.shardOf
        details = details.filter { key, value in
            guard let info = parsed.table[key] else { return false }
            return value.hash != nil && value.hash == info.hash
        }
        return parsed.rows
    }

    /// 索引の JSON を読む（純関数・試験からも呼ぶ）。行は区分ごとにまとまっている
    static func decodeFeedIndex(_ data: Data) -> FeedIndexDecoding {
        // 解析の区間（`PerfSignpost`・2026-10-31 札 #429。中身は変えない）
        let signpost = PerfSignpost.begin(.spotIndexDecode)
        defer { PerfSignpost.end(signpost) }
        struct Shard: Decodable {
            let key: String
            let bytes: Int?
            let hash: String?
            let spots: LenientOfficialSpotList
        }
        /// 🔴 **1回で読む**（2026-10-31 判断・札 #429 アプリ 3）。前は版（`v`）だけを読む復号と、全体を読む復号の
        /// 2回で、約 1.1MB の JSON を2度解析していた。版を先に見て、**知っている版のときだけ区分を読む**
        /// （知らない版は形が違ってもよい——区分が読めなくても `.unknownVersion` で古い置き場へ。前と同じ）
        struct File: Decodable {
            let v: Int
            /// 知っている版で、読めた区分。読めなければ nil（`.broken`）
            let shards: [Lenient<Shard>]?
            enum CodingKeys: String, CodingKey { case v, shards }
            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                v = try container.decode(Int.self, forKey: .v)
                shards = v == OfficialSpotService.feedVersion
                    ? try? container.decode([Lenient<Shard>].self, forKey: .shards)
                    : nil
            }
        }
        guard let file = try? JSONDecoder.api.decode(File.self, from: data) else { return .broken }
        guard file.v == feedVersion else { return .unknownVersion }
        guard let shards = file.shards else { return .broken }
        // 読めずに捨てた区分（形の違う区分）も数える。中の行の数は分からないので1件と数える
        let brokenShards = shards.filter { $0.value == nil }.count
        var rows: [OfficialSpot] = []
        var table: [String: ShardInfo] = [:]
        var aliases: [String: [String]] = [:]
        var seen = Set<String>()
        var shardOf: [String: String] = [:]
        var dropped = brokenShards
        for shard in shards.compactMap(\.value) {
            // 区分の鍵はパスに混ぜる。綴りが違えば区分ごと落とす（行も地図に出さない）
            guard isSafeKey(shard.key), table[shard.key] == nil else {
                dropped += shard.spots.spots.count + shard.spots.dropped
                continue
            }
            table[shard.key] = ShardInfo(bytes: max(0, shard.bytes ?? 0), hash: shard.hash)
            dropped += shard.spots.dropped
            for var row in shard.spots.spots {
                // 区分をまたいだ同じ `spotId` も先勝ち（`LenientOfficialSpotList` と同じ理由）
                guard seen.insert(row.spotId).inserted else { dropped += 1; continue }
                row.shard = shard.key
                row.isIndexOnly = true
                shardOf[row.spotId] = shard.key
                if let names = row.aliases?.value, !names.isEmpty { aliases[row.slug] = names }
                rows.append(row)
            }
        }
        // 🔴 **1件も読めず、何か捨てた索引は壊れている**（2026-10-07 のレビュー）。`.ok` の空で返すと、
        // 地図からスポットが全部消え、その空を控えて圏外でも出し続けた
        if rows.isEmpty && dropped > 0 { return .broken }
        return .ok(ParsedFeedIndex(rows: rows, table: table, aliases: aliases, shardOf: shardOf, dropped: dropped))
    }

    /// 区分の鍵として使ってよい綴り（`[a-z0-9-]`・空でない）
    static func isSafeKey(_ key: String) -> Bool {
        !key.isEmpty && key.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
    }

    /// 索引の行に、読めている区分の詳細を重ねる（通信しない）
    private func withLoadedDetails(_ rows: [OfficialSpot]) -> [OfficialSpot] {
        guard !details.isEmpty else { return rows }
        return rows.map { row in
            guard row.isIndexOnly, let key = currentShard(row), let detail = details[key]?.rows[row.spotId] else { return row }
            var merged = row.merged(with: detail)
            merged.shard = key
            return merged
        }
    }

    /// **渡した行（`spots`）に、`needed` の行の区分の詳細を読んで重ねて返す。**
    ///
    /// 写真・概要・季節/時間帯の文・時刻帯が要る画面（開いた場所・地図に見えているピン・
    /// ホームの札と段・行きたい場所・旅行プラン）が、**出す行だけ**を `needed` に渡す。
    /// 詳細を重ね済みの行・古い置き場の行は何もしない。取れなかった区分の行は索引のまま返す
    /// （投げない——写真や文が出ないだけ）
    func withDetails(_ spots: [OfficialSpot], for needed: [OfficialSpot]) async -> [OfficialSpot] {
        await withDetails(spots, for: needed, urgent: true)
    }

    /// `urgent`: 画面が直接頼んだ回。枠を待つ列で、待つのをやめることがある「AI に聞く」の分より先に読む
    private func withDetails(_ spots: [OfficialSpot], for needed: [OfficialSpot], urgent: Bool) async -> [OfficialSpot] {
        guard needed.contains(where: \.isIndexOnly) else { return withLoadedDetails(spots) }
        // 区分の表が無い（このサービスでまだ索引を読んでいない）なら先に読む
        if shardTable.isEmpty { _ = try? await fetchIndex() }
        let keys = Set(needed.filter(\.isIndexOnly).compactMap { currentShard($0) })
        await loadShards(keys, network: true, urgent: urgent)
        return withLoadedDetails(spots)
    }

    /// 上と同じ。ただし `seconds` 秒までしか待たない（過ぎたら、届いた区分だけを重ねて返す。読み込みは続いて控えに入る）
    func withDetails(_ spots: [OfficialSpot], for needed: [OfficialSpot], within seconds: Double) async -> [OfficialSpot] {
        let load = Task<Void, Error> { _ = await self.withDetails([], for: needed, urgent: false) }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await load.valueReleasingOnCancel() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)) }
            await group.next()
            group.cancelAll()
        }
        return withLoadedDetails(spots)
    }

    /// 区分を読む。`network` が false なら端末の控え（指紋が合うもの）だけ
    private func loadShards(_ keys: Set<String>, network: Bool, urgent: Bool = false) async {
        // 頼むのは全部。通信は `takeShardSlot` が同時に6つまでにそろえる
        let wanted = keys.filter { key in
            guard let info = shardTable[key] else { return false }
            guard let loaded = details[key] else { return true }
            return loaded.hash == nil || loaded.hash != info.hash
        }
        guard !wanted.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for key in wanted {
                group.addTask { await self.loadShard(key, network: network, urgent: urgent) }
            }
        }
    }

    /// 区分のファイルの取れ方
    enum ShardDownload: Sendable {
        case fetched(Data)
        /// 404（割り直して無くなった区分）
        case missing
        /// 圏外・5xx・HTML
        case failed
    }

    /// 区分を同時に取りに行く数の上限。2026-12-23 判断: 本番の配信は同時に動かせる数が小さく、133 区分を同時に取ると 82 が 503 になった。
    /// 失敗した区分は60秒読み直さないので、「AI に聞く」がその間、案内の文の無いまま答えていた。どの画面が頼んでも合わせてこの数
    static let maxShardRequests = 6
    /// 取れなかった区分（圏外、5xx、HTML）を読み直すまでの間（秒）。読み直すのは1回だけ
    static let shardRetryDelay = 1.0

    private var shardRequests = 0
    private var shardQueue: [(key: String, turn: CheckedContinuation<Void, Never>)] = []
    /// 画面が直接頼んだ、読み込み中の区分。先に並んでいた「AI に聞く」の分（最大47区分）より先に枠を渡す
    /// （2026-12-23 判断: 電波が弱いと、開いた1か所の写真と概要が数分出なかった）
    private var urgentShards: Set<String> = []

    /// 枠が空くまで待つ（画面が直接頼んだ区分が先。その中は頼んだ順）
    private func takeShardSlot(_ key: String) async {
        if shardRequests < Self.maxShardRequests {
            shardRequests += 1
            return
        }
        await withCheckedContinuation { shardQueue.append((key, $0)) }
    }

    /// 枠を返す。待っている区分があれば、数を減らさずにそのまま渡す
    private func giveShardSlot() {
        guard !shardQueue.isEmpty else { shardRequests -= 1; return }
        // 並んだ後で画面が頼んだ区分もあるので、渡すときに見る
        shardQueue.remove(at: shardQueue.firstIndex { urgentShards.contains($0.key) } ?? 0).turn.resume()
    }

    /// 区分のファイルを取る。取れなければ、枠を返して少し待ち、1回だけ取り直す。404 は取り直さない
    private func downloadShard(_ key: String, _ shardURL: URL) async -> ShardDownload {
        let first = await requestShard(key, shardURL)
        guard case .failed = first else { return first }
        try? await Task.sleep(for: .seconds(Self.shardRetryDelay))
        return await requestShard(key, shardURL)
    }

    private func requestShard(_ key: String, _ shardURL: URL) async -> ShardDownload {
        await takeShardSlot(key)
        defer { giveShardSlot() }
        await beforeShardRequest?()
        let request = URLRequest(url: shardURL, cachePolicy: .reloadIgnoringLocalCacheData)
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return .failed }
        if http.statusCode == 404 { return .missing }
        guard (200..<300).contains(http.statusCode), !Self.isHTML(http) else { return .failed }
        return .fetched(data)
    }

    private func shardSnapshot(_ key: String) -> SpotSnapshotStore {
        SpotSnapshotStore(fileName: "\(feedSnapshotPrefix)-\(key).json")
    }

    private func loadShard(_ key: String, network: Bool, urgent: Bool) async {
        guard let info = shardTable[key], Self.isSafeKey(key) else { return }
        let store = shardSnapshot(key)
        // 1) 端末の控えの指紋が索引と同じなら、それを使う（**通信しない**）
        if let hash = info.hash, let data = store.loadData(), ValidatorStore.fingerprint(data) == hash,
           let rows = Self.decodeShard(data) {
            details[key] = (rows, hash)
            return
        }
        guard network else { return }
        if let retry = shardRetryAt[key], Date() < retry { return }
        if urgent { urgentShards.insert(key) }
        let load: Task<ShardDownload, Never>
        if let running = shardLoads[key] {
            load = running
        } else {
            // 🔴 **読み込みは区分ごとに1本に寄せ、呼んだ側の取り消しを受けない**（`fetchAliases` と同じ理由）
            let shardURL = (feedIndexURL ?? url).deletingLastPathComponent().appendingPathComponent("\(key).json")
            load = Task { await self.downloadShard(key, shardURL) }
            shardLoads[key] = load
        }
        let result = await load.value
        shardLoads[key] = nil
        urgentShards.remove(key)
        // 待っている間に索引が替わり、区分が無くなった・別の回が読み終えた
        guard let current = shardTable[key] else { return }
        if let loaded = details[key], loaded.hash != nil, loaded.hash == current.hash { return }
        switch result {
        case .fetched(let data):
            guard let rows = Self.decodeShard(data) else {
                DevLog.print("[spots] 区分が読めませんでした: \(key)")
                shardRetryAt[key] = Date().addingTimeInterval(Self.cacheLifetime)
                useStaleShard(key, store: store)
                return
            }
            // 指紋が索引と合わなくても（CDN の入れ替わりの途中）、配られたものを出す。
            // 覚える指紋は索引のもの——次に索引が替わるまで取り直さない
            store.save(data, validator: nil)
            details[key] = (rows, current.hash)
            shardRetryAt[key] = nil
        case .missing:
            store.clear()
            details[key] = nil
            shardRetryAt[key] = Date().addingTimeInterval(Self.cacheLifetime)
        case .failed:
            shardRetryAt[key] = Date().addingTimeInterval(Self.cacheLifetime)
            useStaleShard(key, store: store)
        }
    }

    /// 取れなかった区分は、**指紋の合わない前回の控えでも出す**（圏外で地図の写真が消えない）。
    /// 印は付けない（次の機会に取り直す）
    private func useStaleShard(_ key: String, store: SpotSnapshotStore) {
        guard details[key] == nil, let data = store.loadData(), let rows = Self.decodeShard(data) else { return }
        details[key] = (rows, nil)
    }

    /// 区分の JSON（行は `spots.json` と同じ形）→ `spotId` → 行。読めなければ nil
    static func decodeShard(_ data: Data) -> [String: OfficialSpot]? {
        guard let list = try? JSONDecoder.api.decode(LenientOfficialSpotList.self, from: data) else { return nil }
        if list.dropped > 0 {
            DevLog.print("[spots] 読めなかった・重複した区分の行を\(list.dropped)件落としました")
        }
        return Dictionary(list.spots.map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - 本文（`/app/data/spots/<slug>.json`・2026-09-27）

    /// 撮影スポットの本文。索引の隣の `spots/<slug>.json`（決まりは `SpotBodyLoader`）
    func fetchBody(slug: String, refresh: Bool = false) async -> SpotBodyFetch {
        await bodyLoader.fetch(slug: slug, refresh: refresh)
    }

    /// 前に読めた本文（`.previous`）を先に出した頁が、続けている通信の答えを受け取る（`SpotBodyLoader.finished`）
    func finishedBody(slug: String) async -> SpotBodyFetch? {
        await bodyLoader.finished(slug: slug)
    }

    // MARK: - 写真の自動の結び（`spot-photo-links.json`・`spot-match.json`・2026-10-31・#425）

    /// 写真 id → 撮影スポット id の表（Web が静的な生成で結んだもの・`SpotPhotoLinks`）。
    /// **索引と同じ読み方**（控え 60秒 → 条件付きの通信 → 圏外・5xx・HTML・壊れた中身は前回の控え →
    /// 404 は控えも消して空）。読めなければ空の表（`spotId` だけで引く・写真の機能は止めない）。
    /// この端末で本人が外した・戻した分（`noteSpotAuto`）を重ねて返す
    func fetchPhotoLinks() async -> SpotPhotoLinks { await readPhotoLinks().table }

    /// 上と同じ読み方で、**表を読めたか**も返す（2026-12-27 札 #1099）。圏外や 5xx で前の控えも無い回は `isKnown` が false
    /// ——空の表と同じに扱うと、写真のある観光スポットで「まだ写真がありません」と言ってしまう。404（表を下げた）は読めた扱い。
    /// `retry` は「もう一度」を押した回: 読めなかった控え（60秒）を飛ばして通信する
    func readPhotoLinks(retry: Bool = false) async -> (table: SpotPhotoLinks, isKnown: Bool) {
        let file = await readSmallFile("spot-photo-links.json", retry: retry) { SpotPhotoLinks.decode($0) != nil }
        let table = file.data.flatMap(SpotPhotoLinks.decode) ?? .empty
        return (table.with(autoOverrides), file != .unread)
    }

    /// 投稿画面が候補を選ぶ索引（`SpotMatcher`・約 400KB・圧縮して配られる）。読めなければ nil
    /// （自動では選ばない。投稿はできて、あとで静的な生成が同じ決まりで結ぶ）
    func fetchMatchIndex() async -> SpotMatchIndex? {
        if let hit = matchIndexCache, hit.until > Date() { return hit.index }
        let data = await fetchSmallFile("spot-match.json") { SpotMatchIndex.decode($0) != nil }
        let index = data.flatMap(SpotMatchIndex.decode)
        // 読み直しは索引と同じ長さだけ空ける（同じ画面で開き直すたびに 400KB を読み直さない）
        matchIndexCache = (index, Date().addingTimeInterval(Self.cacheLifetime))
        return index
    }

    private var matchIndexCache: (index: SpotMatchIndex?, until: Date)?

    /// この端末で本人が外した（`.off`）・戻した（`.on`）写真。**サイトの作り直しで表と写真の印が
    /// 追いつくまでの数分**、写真の詳細・撮影スポットの頁・地図の数を先に合わせる。端末には残さない
    private var autoOverrides: [String: SpotPhotoLinks.Override] = [:]

    /// 本人が写真の詳細で外した・戻したことを覚える（`PUT /photos/{id}` が通ったあと）
    func noteSpotAuto(photoId: String, _ override: SpotPhotoLinks.Override) {
        autoOverrides[photoId] = override
    }

    /// 小さな静的 JSON を読んだ結果
    private enum SmallFile: Equatable, Sendable {
        case loaded(Data)
        /// 置いていない（404）
        case missing
        /// 読めなかった（圏外、5xx、壊れた中身）。前の控えも無い
        case unread

        var data: Data? {
            if case .loaded(let data) = self { return data }
            return nil
        }
    }

    /// 小さな静的 JSON の読み終えた結果と、使い回せる時刻
    private var smallFiles: [String: (file: SmallFile, until: Date)] = [:]
    /// 走っている読み込み（名前ごとに1本だけ・呼んだ側の取り消しを受けない・`fetchAliases` と同じ理由）
    private var smallLoads: [String: Running<SmallFile>] = [:]

    /// 索引の隣の小さな JSON を読む。`isValid` を通った中身だけを控え、返す。
    /// 電波が弱い回に前回の控えを先に返すのは索引と同じ（地図のピンは、索引と写真の結びの表がそろってから出る）
    private func fetchSmallFile(_ name: String, isValid: @escaping @Sendable (Data) -> Bool) async -> Data? {
        await readSmallFile(name, isValid: isValid).data
    }

    private func readSmallFile(_ name: String, retry: Bool = false,
                               isValid: @escaping @Sendable (Data) -> Bool) async -> SmallFile {
        if let hit = smallFiles[name], hit.until > Date(), !(retry && hit.file == .unread) { return hit.file }
        let store = SpotSnapshotStore(fileName: "\(feedSnapshotPrefix)-\(name)")
        let running: Running<SmallFile>
        if let current = smallLoads[name] {
            running = current
        } else {
            let fileURL = url.deletingLastPathComponent().appendingPathComponent(name)
            running = Running(task: Task {
                await self.beforeRequest?()
                let file = await Self.loadSmallFile(fileURL, store: store, session: self.session, isValid: isValid)
                self.smallLoads[name] = nil
                self.smallFiles[name] = (file, Date().addingTimeInterval(Self.cacheLifetime))
                return file
            })
            smallLoads[name] = running
        }
        if let result = await running.result(within: slowWait) { return (try? result.get()) ?? .unread }
        // 待っている間に読み終えていれば、それが正（404 で下げたものを控えから出さない）
        if smallLoads[name] == nil, let hit = smallFiles[name], hit.until > Date() { return hit.file }
        if let previous = store.loadData(), isValid(previous) { return .loaded(previous) }
        return (try? await running.task.value) ?? .unread
    }

    /// 読み方は古い置き場（`fetchLegacyIndex`）と同じ:
    ///   - 304 → 控え ／ 200 で読める → 控えて返す
    ///   - 404 → 控えも消して `.missing`（下げたものを圏外で出し続けない）
    ///   - 5xx・HTML（キャプティブポータル）・壊れた中身・圏外 → 前回の控え（無ければ `.unread`）
    private static func loadSmallFile(_ fileURL: URL, store: SpotSnapshotStore, session: URLSession,
                                      isValid: @escaping @Sendable (Data) -> Bool) async -> SmallFile {
        let previousData: @Sendable () -> Data? = { store.loadData().flatMap { isValid($0) ? $0 : nil } }
        let previous: () -> SmallFile = { previousData().map(SmallFile.loaded) ?? .unread }
        do {
            let outcome: ConditionalGet.Outcome<Data> = try await ConditionalGet.fetch(
                fileURL, session: session, validators: store.validators
            ) { previousData() }
            switch outcome {
            case .notModified(let data):
                return .loaded(data)
            case .fetched(let data, let response):
                guard let http = response as? HTTPURLResponse else { return previous() }
                if http.statusCode == 404 {
                    store.clear()
                    return .missing
                }
                guard (200..<300).contains(http.statusCode), !isHTML(http) else { return previous() }
                guard isValid(data) else {
                    DevLog.print("[spots] \(fileURL.lastPathComponent) が読めませんでした")
                    // 控えていない中身の印を残さない（`fetchLegacyIndex` と同じ）
                    store.validators.clear()
                    return previous()
                }
                store.save(data, validator: HTTPValidator(response: http))
                return .loaded(data)
            }
        } catch {
            return previous()
        }
    }

    // MARK: - 別名（`/app/data/spot-search.json`・2026-09-30）

    /// 別名の控え（slug → 別名）と、取れた／取れなかった時刻。
    private var aliasCache: (map: [String: [String]], until: Date)?
    /// 別名を使い回す長さ。台帳の別名はめったに変わらない
    static let aliasLifetime: TimeInterval = 600
    /// 取れなかったときに叩き直さない長さ
    static let aliasRetryAfter: TimeInterval = 60

    /// 撮影スポットの別名（slug → 別名の一覧）。**Web の「さがす」が読む名前だけの索引**
    /// （`spot-search.json`・`lib/data/spotSearchFeed.ts`）を読む。索引（`spots.json`）には載っていない。
    ///
    /// **取れなければ空**（投げない）。別名は当たりを良くするおまけで、無くても名前・読みで引ける。
    /// 圏外・404・HTML・壊れた中身はどれも空（前に取れていればそれを使う）
    func fetchAliases() async -> [String: [String]] {
        // 分けた置き場の索引は別名を持つ（2026-10-07）。読めていれば `spot-search.json` は読まない
        if let indexAliases { return indexAliases }
        if let hit = aliasCache, Date() < hit.until { return hit.map }
        // 🔴 **読み込みは1本に寄せ、呼んだ側の取り消しを受けない。** 「さがす」は打つたびに
        // 呼ぶ側（`.task(id: query)`）が取り消されるので、取り消しを失敗と数えて空を1分控え、
        // その間は別名が一切当たらなかった。並んだ呼び出しが別々に叩き、遅れた失敗が先の成功を
        // 古い値で上書きすることもあった（47b7180 のレビュー）
        if aliasLoad == nil {
            let aliasURL = url.deletingLastPathComponent().appendingPathComponent("spot-search.json")
            let session = self.session
            aliasLoad = Task {
                guard let (data, response) = try? await session.data(from: aliasURL),
                      let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode), !Self.isHTML(http) else { return nil }
                return Self.aliases(from: data)
            }
        }
        let loaded = await aliasLoad?.value
        aliasLoad = nil
        // 待っている間に別の呼び出しが控えを書いていたら、それを使う
        if let hit = aliasCache, Date() < hit.until { return hit.map }
        if let map = loaded.flatMap({ $0 }) {
            aliasCache = (map, Date().addingTimeInterval(Self.aliasLifetime))
            return map
        }
        let previous = aliasCache?.map ?? [:]
        aliasCache = (previous, Date().addingTimeInterval(Self.aliasRetryAfter))
        return previous
    }

    /// 走っている別名の読み込み（1本だけ）
    private var aliasLoad: Task<[String: [String]]?, Never>?

    /// `spot-search.json` の行（`{ s: slug, n: 名前, a?: 別名[] }` ほか）から slug → 別名。
    /// 読めなければ nil。**読めない行・空の別名は落とす**（行ごと・中身ごと捨てない）
    static func aliases(from data: Data) -> [String: [String]]? {
        struct Row: Decodable { let s: String; let a: [String]? }
        guard let rows = try? JSONDecoder().decode([Lenient<Row>].self, from: data) else { return nil }
        var map: [String: [String]] = [:]
        for row in rows.compactMap(\.value) {
            let names = (row.a ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !row.s.isEmpty, !names.isEmpty { map[row.s] = names }
        }
        return map
    }

    /// `Content-Type` が `text/html` か。鍵の大小は見ない（サーバーによって違う）
    static func isHTML(_ response: HTTPURLResponse) -> Bool {
        for (key, value) in response.allHeaderFields {
            guard let name = key as? String, name.lowercased() == "content-type",
                  let type = value as? String else { continue }
            return type.lowercased().hasPrefix("text/html")
        }
        return false
    }
}
