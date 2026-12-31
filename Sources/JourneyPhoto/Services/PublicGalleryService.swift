import Foundation

// Linux では URLSession が別モジュールに居る。**iOS では何も起きない**が、
// これがないと Linux 上で `swift build` / `swift test` ができない
// （Xcode の無い環境で型検査できる唯一の層なので、そこを塞がない）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 公開写真の一覧。
///
/// **API ではなく、静的サイトに置かれたスナップショットを読む。**
/// api-user に公開フィードの口が無いため（公開で叩けるのは
/// `/profile/{userId}`・`/users/search`・いいね数・コメント取得だけ）、
/// `scripts/deploy-static-site.js` がサイト直下に配っている
/// `app/data/photos.json` を取得する。
///
/// 割り切っている点:
/// - **静的 JSON は最新とは限らない。** 反映はサイト再ビルド待ちで、2026-10 時点では
///   作り直しが見送られ定期ビルドも止まっている。だから**管理 API の `GET /photos`
///   （DynamoDB を直に読む・未認証）が取れたら、一覧をその答えで置き換える**
///   （Web の `usePhotos` と同じ・`LiveLikes.list`・2026-10-16 判断）。取れなければ静的 JSON
/// - **ページングが無い。** 全件が要る画面（おすすめ・カテゴリ・タグ・検索・地図など）は
///   今もこちら。ホームの「新着」は `GET /feed` のページ読み（`PublicFeedService`・
///   2026-10-03）に移した。仕上げ（限定公開・ブロック）は `presentFeed` が同じ道で掛ける
actor PublicGalleryService {

    private let url: URL
    private let session: URLSession
    private let snapshot: PhotoSnapshotStore

    /// 自分で編集して保存した写真の新しい行（`PhotoEditLedger`）。**出すところで重ねる**
    /// ——一覧は建て直しまで古い静的 JSON なので、重ねないとホーム・探す・地図から
    /// 開き直した写真が編集前に戻って見えた。詳細の画面も同じ控えを引く（主スレッドから
    /// 同期で読むので actor の外に置く）
    nonisolated let edits: PhotoEditLedger

    /// 投稿したばかりの写真（`PostedPhotos.Ledger`・2026-10-16）。**出すところで重ねる**——一覧の控え
    /// （`cacheLifetime`）の間、新しい投稿が探す・地図・ホームのおすすめに出なかった
    nonisolated let posted: PostedPhotos.Ledger
    /// この端末から送った写真の寸法（`PhotoSizeLedger`）。出すところで、寸法の無い行に入れる
    nonisolated let sizes: PhotoSizeLedger

    /// 見せない相手と、見せない写真。
    ///
    /// **公開一覧は静的な JSON なので、サーバー側では絞れない。**
    /// `GET /stories` はブロックを両向きに落として返すが、`photos.json` は
    /// ビルド時に焼いた全員ぶん。ブロックした相手の写真がそのまま出ると、
    /// 「ブロックしたのに見える」になる（審査 1.2 で見られるところでもある）。
    /// だから**出すところで落とす**。
    ///
    /// 自分で消した・非公開にした写真（`ModerationSnapshot.gone`）も同じ道で落とす
    /// ——この JSON は建て直しまで古く、控え（`cached`・`snapshot`）も残るので、
    /// 消した写真が一覧に出続け、押すと 404 の写真が開いていた。
    private var hiding = ModerationSnapshot()

    /// **写しを丸ごと受け取る。** 集合を1つずつ渡す形だと、足した集合（`gone`）を
    /// 渡し忘れた呼び出しが、黙って空で上書きする
    func setHidden(_ hiding: ModerationSnapshot) {
        self.hiding = hiding
    }

    /// 公開範囲を絞った写真の取り方。**ログインしている間だけ入る**
    /// （`JourneyPhotoApp` が入れ替える）。
    ///
    /// ここに置く理由は `setHidden` と同じ——**出すところで足せば、
    /// 一覧・検索・地図・近くの写真・お気に入りの全部に一度に効く**。
    /// 画面ごとに `restrictedFeed()` を呼んで回ると、必ずどこかが漏れる。
    private var restrictedLoader: (@Sendable () async throws -> [Photo])?

    func setRestrictedLoader(_ loader: (@Sendable () async throws -> [Photo])?) {
        // 🔴 **前の人が編集した写真の控えを、口の差し替えと同じ手番で捨てる。**
        // 差し替えの後（画面の側）で捨てていた頃は、その間に始まった読み直しが
        // `merged` まで進むと、前の人の編集後の姿が次の人の一覧に重なった。
        // ここ（actor の上）で捨てれば、この後の `merged` は必ず空の控えで重ねる
        edits.clear()
        // 投稿したばかりの写真の控えも捨てる（2026-10-16）。残すと、前の人が非公開にした・消した写真が
        // 次の人の一覧に最大60秒重なる（`PostedPhotos.Ledger`）
        posted.clear()
        sizes.clear()
        restrictedLoader = loader
        // ログインし直した人に、前の人ぶんを見せない
        restrictedCache = nil
        restrictedCachedAt = nil
        restrictedEpoch += 1
        for watcher in epochWatchers.values { watcher.yield(restrictedEpoch) }
    }

    /// 読み出し口を入れ替えた回数。**手元に一覧を持ち続ける画面が、
    /// 前の人の読み出し口で読んだ一覧を持ったままか**を見分けるのに使う
    private(set) var restrictedEpoch = 0
    private var epochWatchers: [UUID: AsyncStream<Int>.Continuation] = [:]

    /// 読み出し口が入れ替わるたびに、その回数を流す。**今の回数から始める**
    /// ——画面を開き直したときに、離れていた間の入れ替えを取りこぼさない。
    ///
    /// 探すは一度読んだら読み直さない作りで、ログアウトや別の人のログインの
    /// あとも、前の人の「フォロワーのみ」「親しい友達」の写真が残っていた。
    /// 入れ替えた**後**に流すので、読み直しが前の人の読み出し口を通らない
    func restrictedChanges() -> AsyncStream<Int> {
        let (stream, continuation) = AsyncStream<Int>.makeStream()
        let id = UUID()
        epochWatchers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeWatcher(id) }
        }
        continuation.yield(restrictedEpoch)
        return stream
    }

    /// 前の人の読み出し口が外れるまで待つ（もう外れていればすぐ返る）。
    /// ログアウトの知らせと口の差し替えの順は決まっていないので、ホームを作り直す前に待つ
    /// ——待たないと、作り直したホームが前の人の口の控えを読み、前の人あての写真が一瞬並びうる
    func previousRestrictedLoaderGone() async {
        let start = restrictedEpoch
        for await epoch in restrictedChanges() where restrictedLoader == nil || epoch != start { return }
    }

    private func removeWatcher(_ id: UUID) {
        epochWatchers[id] = nil
    }

    private var restrictedCache: [Photo]?
    private var restrictedCachedAt: Date?

    /// **割れた署名つき画像の URL を持つ限定公開の控えを「古い」にする**（2026-10-18・札 #294）。
    ///
    /// 控えの URL は期限つき（10〜15分）で、控えの寿命（60秒）より長いが、画面が一覧を持ち続けると
    /// 期限を過ぎる。古いにすれば、次の読み直し（`force` なし）が限定公開だけを取り直す
    /// ——ページ・位置・全件（`photos.json`）の控えはそのまま。読み出し口の回（`restrictedEpoch`）は
    /// 進めない（人は替わっていない）。
    ///
    /// 🔴 **控えの中身は捨てない**（時刻だけ消す）。捨てると、取り直しが失敗した回（圏外など）に
    /// 絞った写真が一覧から消える。`restrictedPhotos` は失敗したら前の控えを返すので、
    /// 中身を残しておけば「割れた絵のまま残る」で済む（次の合図でまた取り直す）
    /// - Returns: 控えにその URL があったか
    @discardableResult
    func expireRestricted(containing url: URL) -> Bool {
        guard let restrictedCache, restrictedCache.containsImageURL(url) else { return false }
        restrictedCachedAt = nil
        return true
    }

    /// フォローした・外した（2026-12-21）: 「フォロワーのみ」の写真の見え方が変わったので、限定公開の控えを「古い」にする。
    /// 中身は捨てない（取り直しに失敗した回に、ほかの人の絞った写真まで消えない・上と同じ）。
    /// いま読んでいる途中の答えは変わる前のものかもしれないので、控えに書かせない（`restrictedTurn`）
    func expireRestricted() {
        restrictedCachedAt = nil
        restrictedTurn += 1
    }

    /// 限定公開の見え方が変わった回数（`expireRestricted()`）
    private var restrictedTurn = 0

    /// 絞られたぶんを取る。**失敗しても公開一覧は出す。**
    /// ここで投げると、絞った写真が1枚も無い大多数の人まで
    /// 「読み込めませんでした」になる。
    /// - Returns: 写真と、**それを読んだ読み出し口の回**（`restrictedEpoch`）。
    ///   回は返す直前に確かめた値——読んでいる間に替わったら今の口で読み直すので、
    ///   返る回は中身と必ず揃う。呼ぶ側はこれで「誰の一覧か」を見分ける
    private func restrictedPhotos(force: Bool) async -> (photos: [Photo], epoch: Int) {
        guard let restrictedLoader else { return ([], restrictedEpoch) }
        if !force, let restrictedCache, let restrictedCachedAt,
           Date().timeIntervalSince(restrictedCachedAt) < Self.cacheLifetime {
            return (restrictedCache, restrictedEpoch)
        }
        let startedAt = Date()
        let epoch = restrictedEpoch
        let turn = restrictedTurn
        // **catch の中で await しない**（Xcode 26.3 の SILGen が落ちた形に近い）。
        // 結果を外へ持ち出してから分ける
        let loaded: Result<[Photo], Error>
        do {
            loaded = .success(try await restrictedLoader())
        } catch {
            loaded = .failure(error)
        }
        switch loaded {
        case .success(let raw):
            // **いまの数の時刻を付ける。** この口は DynamoDB から直に来るので
            // 数は新しい。付けないと、押した答え（`LikeCountStore`）が
            // 永久に勝ち、他の人のいいねが引き下げ更新でも出ない
            let photos = raw.map { photo -> Photo in
                var stamped = photo
                stamped.likesAsOf = startedAt
                return stamped
            }
            // 🔴 **読んでいる間に読み出し口が替わったら、控えに書かない。**
            // 書くと、ログアウトした後に前の人ぶんが60秒出続ける。
            // 空で返しもしない——返した一覧を持ち続ける画面（ホーム）で、
            // 次の読み直しまで限定公開の写真が欠けたままになる。今の口で読み直す
            guard epoch == restrictedEpoch else { return await restrictedPhotos(force: true) }
            if turn == restrictedTurn {
                restrictedCache = photos
                restrictedCachedAt = Date()
            }
            return (photos, epoch)
        case .failure(let error):
            DevLog.print("[gallery] 公開範囲を絞った写真を取れませんでした: \(error)")
            // 直前に取れていたぶんは出す（圏外で消える方が驚かれる）
            guard epoch == restrictedEpoch else { return await restrictedPhotos(force: true) }
            return (restrictedCache ?? [], epoch)
        }
    }

    /// **いまの一覧**（行といいねの数）を取る口（管理 API の `GET /photos`）。nil なら叩かない。
    ///
    /// **既定は nil。** 本物の口は `AppEnvironment` が `AppConfig.livePhotosURL`
    /// を渡す——既定に置くと、設定を入れていない試験がここで落ちる
    private let liveURL: URL?
    /// 最後に読めた答え（`LiveLikes.read`）。**1回の要求から、一覧の行といまの数の両方を使う**。
    /// 取れなかった回は前に読めた答えを持ち続ける（静的 JSON より新しい）
    private var liveSnapshot: LiveLikes.Snapshot?
    /// `liveSnapshot` を**取りに行った時刻**（写した写真の `likesAsOf` になる）
    private var liveCountsAsOf: Date?
    private var liveCounts: [String: Int]? { liveSnapshot?.counts }
    /// 端末に控えた生の答え（`liveStore`）。**この起動で取れた答えが無いときだけ**読む（`liveFailed`）
    private var storedLiveSnapshot: LiveLikes.Snapshot?
    /// 一覧に使う生の答え。この起動で取れた答えがあればそれ。無ければ、**静的 JSON も端末の控えから
    /// 出た回（本当にどちらも読めなかった回）だけ**生の控え（2026-10-16 判断）。
    ///
    /// 2026-10-30 判断: 「端末の控えから出たか」は**その呼び手が受け取った一覧ごと**に渡す（`StaticList`）。
    /// 前は actor に1つの印（`staticFromDevice`）を置いていて、同時に走る別の取得が印を書き換えると、
    /// 圏外で端末の控えを受け取った呼び手に生の控えが重ならないことがあった
    private func liveForList(fromDevice: Bool) -> LiveLikes.Snapshot? {
        liveSnapshot ?? (fromDevice ? storedLiveSnapshot : nil)
    }
    /// 一覧に重ねる生の答えが古くないか。取り直しに失敗している間は、前に読めた答えで一覧を作っている
    private var liveIsCurrent: Bool { liveSnapshot == nil || !liveLastFailed }
    /// 取りに行っている最中の要求。**同時に来た呼び出しはこれを待つ**
    /// （待たずに返すと、その画面だけ静的 JSON の古い数で出て、
    ///  控えの間は取り直さない）
    private var liveInFlight: Task<Void, Never>?
    /// **最後に取りに行った時刻**（取れたかどうかは問わない）。
    /// 取れた時刻で見ると、失敗した後は控えがある間も呼ぶたびに
    /// 叩き直し、一覧を最大 `liveTimeout` ずつ待たせる
    private var liveAttemptedAt: Date?
    /// 最後の取得が**失敗したか**（時間切れ・圏外・500・壊れた答え）。失敗した回は控えの寿命を
    /// `liveRetryAfterFailure` に縮める（`refreshLiveCounts`）
    private var liveLastFailed = false

    /// 失敗した後に取り直すまでの間。
    ///
    /// 2026-10-16 判断: 4秒（`liveTimeout`）で諦めた回は、成功と同じ60秒の控えにすると最大60秒
    /// 止まった `photos.json` の一覧のまま（新しい写真が出ない）。「裏で要求を続け、届いたら画面に
    /// 読み直させる」（`restrictedChanges` のような通知）は画面ごとに受け口が要り漏れやすいので、
    /// **失敗した回だけ控えを短くする**方を採る。次にどの画面が一覧を読んでも10秒後なら取り直す。
    /// 叩き直しの間隔は10秒より詰めない（失敗が続く間、呼ぶたびに最大4秒待たせない）
    let liveRetryAfterFailure: TimeInterval

    /// 生の答え（`GET /photos` の本文）の端末の控え。**圏外では静的 JSON の控えより先に使う**
    /// （`loadLiveCounts`）。名前は静的 JSON の控えから作る（`PhotoSnapshotStore.liveCompanion`）
    private let liveStore: PhotoSnapshotStore

    /// いまの数を待つ上限。**一覧を出すのをこれ以上遅らせない**
    /// （Lambda の起き抜けは数秒かかる。間に合わなければ静的 JSON の数で出す）
    static let liveTimeout: TimeInterval = 4

    /// いまの数の要求を出す**直前**に待つ口。**本番は nil**（何もしない）。
    /// 試験が「取りに行っている最中」を作るのに使う——遅さを `URLProtocol`
    /// の応答で作ると、Linux の Foundation では別スレッドから `client` を
    /// 叩いてまれに落ちる
    private let beforeLiveRequest: (@Sendable () async -> Void)?

    /// 一覧の要求を出す**直前**に待つ口。**本番は nil**。試験が「取りに行っている最中」を
    /// 作るのに使う（`beforeLiveRequest` と同じ理由で、遅さを `URLProtocol` で作らない）
    private let beforeStaticRequest: (@Sendable () async -> Void)?

    init(url: URL = AppConfig.publicPhotosURL,
         liveURL: URL? = nil,
         session: URLSession? = nil,
         snapshot: PhotoSnapshotStore = PhotoSnapshotStore(),
         edits: PhotoEditLedger = PhotoEditLedger(),
         posted: PostedPhotos.Ledger = .shared,
         sizes: PhotoSizeLedger = .shared,
         beforeLiveRequest: (@Sendable () async -> Void)? = nil,
         beforeStaticRequest: (@Sendable () async -> Void)? = nil,
         liveRetryAfterFailure: TimeInterval = 10) {
        self.url = url
        self.liveRetryAfterFailure = liveRetryAfterFailure
        self.liveStore = snapshot.liveCompanion
        self.beforeStaticRequest = beforeStaticRequest
        self.edits = edits
        self.posted = posted
        self.sizes = sizes
        self.liveURL = liveURL
        self.snapshot = snapshot
        self.beforeLiveRequest = beforeLiveRequest
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = APIClient.requestTimeout
            // 一覧 JSON はサイト側が no-store で配っている（HTML と同じ扱い）。
            // 端末側でも溜めない
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: StoreDemo.guarded(config))
        }
    }

    /// 直前に取れた一覧と、その時刻。**短い間だけ使い回す。**
    ///
    /// この口は**画面を開くたびに全員が叩く**——一覧・検索・地図・
    /// お気に入り・タグ・お知らせ、そして写真を1枚開くたびに
    /// 「この近くで撮られた写真」（`PhotoDetailView`）まで。サイト側は一覧 JSON を
    /// `no-store` で配っている（HTML と同じ扱い）ので、**毎回まるごと
    /// 落とし直していた**。写真をぽんぽん開くだけで往復が積み上がる。
    ///
    /// 絞り込み（`visible`）は返すときに掛けるので、控えを使い回しても
    /// ブロックの反映は遅れない。
    private var cached: [Photo]?
    private var cachedAt: Date?
    static let cacheLifetime: TimeInterval = 60

    private var freshCache: [Photo]? {
        guard let cached, let cachedAt,
              Date().timeIntervalSince(cachedAt) < Self.cacheLifetime else { return nil }
        return cached
    }

    /// - Parameter force: 控えを無視して取り直す。**引き下げ更新はこちら**
    ///   ——利用者が自分で引いたのに古いものを出さない。
    func fetchPhotos(force: Bool = false) async throws -> [Photo] {
        try await fetchPhotosTagged(force: force).photos
    }

    /// `fetchPhotos` と同じ。**どの読み出し口の回で作った一覧か**も返す。
    /// 手元に一覧を持ち続ける画面が、人の切り替えの前に読んだ一覧を
    /// 切り替えの後に書き込まないために使う（探す）。
    /// `confirmed` は**網で確かめた一覧か**（端末の控えで代えた回は false）。載っていない写真を
    /// 「無い」と決めてよいかを見る（すれちがい帳）
    func fetchPhotosTagged(force: Bool = false) async throws -> (photos: [Photo], epoch: Int, confirmed: Bool) {
        if !force, let fresh = freshCache {
            await refreshLiveCounts(force: false)
            // `cached` に入るのは網から読めた一覧だけ（端末の控えからは入れない）
            let (photos, epoch) = await merged(fresh, fromDevice: false, force: force)
            return (photos, epoch, liveIsCurrent)
        }
        // **いまの一覧（`GET /photos`）は、静的 JSON と同時に取りに行く**
        // （順に待つと、起き抜けの Lambda のぶん一覧が遅れる）
        async let live: Void = refreshLiveCounts(force: force)
        // **catch の中で await しない**（Xcode 26.3 の SILGen）。結果を外へ持ち出してから分ける
        let loaded: Result<StaticList, Error>
        do {
            loaded = .success(try await fetchStaticList(force: force))
        } catch {
            loaded = .failure(error)
        }
        await live
        switch loaded {
        case .success(let list):
            let (photos, epoch) = await merged(list.photos, fromDevice: list.fromDevice, force: force)
            return (photos, epoch, list.confirmed && liveIsCurrent)
        case .failure(let error):
            // 2026-10-16 判断: 静的 JSON が取れなくても（端末の控えも無い）、いまの一覧が
            // 取れていればそれで出す。どちらも無ければ今までどおり投げる。
            // 網からも端末の控えからも読めなかった回なので、生の控えを使ってよい
            guard !LiveLikes.list(live: liveForList(fromDevice: true), asOf: .distantPast, static: []).isEmpty else { throw error }
            let (photos, epoch) = await merged([], fromDevice: true, force: force)
            return (photos, epoch, false)
        }
    }

    /// 静的 JSON を取る。**圏外・壊れた応答なら前回の控え**。
    ///
    /// **条件付きで取る**（`ConditionalGet`・2026-10-02）。控えに前回の `ETag` が
    /// あれば `If-None-Match` を付け、変わっていなければ 304（本文なし）で
    /// 控えの中身を使う。60秒の控え（`freshCache`）の判断はその手前のまま
    ///
    /// **同時の取得は1本にまとめる**（docs/QUALITY_2026-10-03.md の P2）。起動直後はホーム・探す・
    /// 地図・お知らせが同じ一覧を同時に取りに来て、同じ JSON を何本も落としていた。
    ///
    /// 2026-10-07 判断: 前回まとめなかったのは「取り消しの挙動が変わる」ため——呼び手の
    /// `Task` の中で取ると、最初の呼び手（たとえば閉じた画面）が取り消されたとき、相乗りした
    /// ほかの呼び手の取得まで止まる。だから取得は**どの呼び手にも属さない `Task`** で走らせ
    /// （いいねの数の `liveInFlight` と同じ）、呼び手は `valueReleasingOnCancel` で待つ。
    /// 取り消された呼び手は**待ちだけ**を外し、今までどおり端末の控え（無ければ unreachable）で
    /// 戻る。取得は続き、ほかの呼び手と `cached` に届く。
    /// 引き下げ更新（`force`）は途中の取得に相乗りしない——引く前に始まった取得で済ませない
    /// （`refreshLiveCounts` と同じ約束）。新しい取得を始め、以後の呼び手はそちらに乗る
    ///
    /// **もう取り消されている呼び手は、新しい取得を始めない**（`RequestCancellation` の約束・
    /// `testCancelledGalleryFetchDoesNotReachTheNetwork`）。取得はどの呼び手にも属さないので、
    /// 始めてしまうと誰も待たない要求が出る。途中の取得に乗るのは構わない（もう出ている）
    private func fetchStaticList(force: Bool) async throws -> StaticList {
        let task: Task<StaticList, Error>
        if !force, let inFlight = staticInFlight {
            task = inFlight.task
        } else {
            guard !Task.isCancelled else { return try cancelledStaticList() }
            staticSeq += 1
            let seq = staticSeq
            task = Task { try await self.loadStaticList(seq: seq) }
            staticInFlight = (seq, task)
        }
        do {
            return try await task.valueReleasingOnCancel()
        } catch is CancellationError {
            // 待っていた側が取り消された（取得は続いている）
            return try cancelledStaticList()
        }
    }

    /// 取り消された呼び手の戻り方。**まとめる前と同じ**——圏外と同じ道（端末の控え、無ければ unreachable）
    private func cancelledStaticList() throws -> StaticList {
        if let list = deviceStaticList() { return list }
        throw APIError.unreachable
    }

    /// 静的 JSON の一覧と、**それが端末の控えから出た（網から読めなかった）か**。
    /// 2026-10-16 判断: 生の控え（`storedLiveSnapshot`）を使うのは `fromDevice` の回だけ
    /// （`liveForList`）。網から新しく取れた静的 JSON に、いつのものか分からない生の控えを勝たせない。
    /// 2026-10-30 判断: 印は actor に1つ置かず、呼び手が受け取る一覧ごとに持つ（`liveForList` の注記）
    struct StaticList: Sendable {
        let photos: [Photo]
        let fromDevice: Bool
        /// この取得が網から答えを受け取ったか。`fromDevice` とは別——この起動で前に網から書いた控えは
        /// `fromDevice` が false でも、今の一覧とは限らない（数時間前のことがある）
        let confirmed: Bool
    }

    /// 端末の控え（静的 JSON）を出す。**端末の控えから出た印を付ける**——ただし、この口が網から
    /// 読んで控えを書いた（または 304 で今の中身と確かめた）後なら、中身は網のものなので付けない
    /// （`snapshotFromNetwork`）
    private func deviceStaticList() -> StaticList? {
        snapshot.load().map { StaticList(photos: $0, fromDevice: !snapshotFromNetwork, confirmed: false) }
    }

    /// 端末の控えの中身を、**この口が網から確かめたか**（200 で書いた・304 で今の中身と確かめた）。
    ///
    /// 2026-10-30 判断: 古い取得が 200 で控えを書いた直後に引き下げ更新が圏外・5xx で落ちると、
    /// 控えの中身は網から取れたばかりなのに「端末の控えから出た」になり、いいねの数の取得も
    /// 落ちていると、いつのものか分からない生の控え（`storedLiveSnapshot`）が重なっていた
    /// （2026-10-16「網から取れた一覧に古い控えを勝たせない」から外れる）。
    /// `staticWrittenSeq > 0` で見ないのは、空の応答（1件も読めなかった回）は `cached` だけ書いて
    /// 控えは前のまま残すため——その控えは網で確かめていない
    private var snapshotFromNetwork = false

    /// 取りに行っている最中の一覧。**同時に来た呼び出しはこれを待つ**（`fetchStaticList`）
    private var staticInFlight: (seq: Int, task: Task<StaticList, Error>)?
    /// 取得ごとに1つ増える番号（始めた順）
    private var staticSeq = 0
    /// `cached`・端末の控え・ETag に**最後に結果を書いた取得の番号**。
    ///
    /// 2026-10-30 判断: 書いてよいのは「自分より新しい取得が、まだ結果を書いていない」とき
    /// （`seq > staticWrittenSeq`）。引き下げ更新（`force`）が後から始めた取得が先に書いたあとで、
    /// 古い取得の応答が遅れて届いても巻き戻さない。逆に、古い取得が先に成功し、あとの取得が
    /// 圏外・5xx・壊れた応答で失敗したときは、失敗は何も書かないので、古い成功がそのまま残る
    private var staticWrittenSeq = 0

    /// 自分の結果を書いてよいか（書くなら、書いた印を付ける）
    private func claimWrite(_ seq: Int) -> Bool {
        guard seq > staticWrittenSeq else { return false }
        staticWrittenSeq = seq
        return true
    }

    /// 網から読めなかった回（圏外・HTTP でない・2xx でない・読めない本文）。**何も書かず**、
    /// 端末の控えを返す（印は `deviceStaticList`——この口が網から書いた控えなら網のもの扱い）。控えも無ければ `failure` を投げる。
    /// どの取得でも同じ（古くても新しくても、失敗は共有の控えを変えない）
    private func fallbackStaticList(_ failure: Error) throws -> StaticList {
        if let list = deviceStaticList() { return list }
        throw failure
    }

    /// 一覧を1回取る本体。**「取得中」の印はここで消す**——自分の印のときだけ
    /// （引き下げ更新が後から始めた取得の印を、先に終わった古い取得が消さない）。
    /// 印を立てるのは `fetchStaticList` で、この本体はそのあとにしか actor の上で走らない
    private func loadStaticList(seq: Int) async throws -> StaticList {
        defer { if staticInFlight?.seq == seq { staticInFlight = nil } }
        await beforeStaticRequest?()
        let data: Data
        let response: URLResponse
        do {
            try RequestCancellation.throwIfCancelled()
            // 304 のときは**端末の控え**を読む。手元の一覧（`cached`）は使わない
            // ——このサービスは画面ごとに別に作られることがあり（`GalleryViewModel` の既定）、
            // 印と控えのファイルは共有なので、別の口が新しい回を書いた後に
            // 自分の古い一覧を「変わっていない」として出してしまう
            let snapshot = self.snapshot
            let outcome = try await ConditionalGet.fetch(url, session: session, validators: snapshot.validators) {
                snapshot.load()
            }
            switch outcome {
            case .notModified(let photos):
                // 304 は網で「変わっていない」と確かめた回（端末の控えだが今の中身）。
                // 自分より新しい取得がもう書いていれば、`cached` は触らない（`staticWrittenSeq`）
                if claimWrite(seq) {
                    snapshotFromNetwork = true
                    cached = photos
                    cachedAt = Date()
                }
                return StaticList(photos: photos, fromDevice: false, confirmed: true)
            case .fetched(let body, let reply):
                (data, response) = (body, reply)
            }
        } catch {
            // **圏外なら前回のぶんを出す。** 出せなければそのとき初めて諦める
            return try fallbackStaticList(APIError.unreachable)
        }
        guard let http = response as? HTTPURLResponse else {
            // HTTP でない応答は控えに戻さず投げる（今までどおり）。何も書かない。
            // 投げた回は呼び手（`fetchPhotosTagged`）が「網から読めなかった」として生の控えを使う
            throw APIError.decoding("HTTP 応答ではありません")
        }
        guard (200..<300).contains(http.statusCode) else {
            return try fallbackStaticList(APIError.server(status: http.statusCode, message: ""))
        }
        do {
            let list = try JSONDecoder.api.decode(LenientPhotoList.self, from: data)
            if list.dropped > 0 {
                // 黙って捨てない。**どの写真が出ていないのか**を追えるように
                DevLog.print("[gallery] 読めなかった写真の行を\(list.dropped)件落としました")
            }
            let photos = list.photos
            // 自分より新しい取得がもう書いていれば、呼び手には返すが何も書かない（`staticWrittenSeq`）
            if claimWrite(seq) {
                // **読めたものだけを控える。** 壊れた応答（キャプティブポータルの
                // ログイン HTML など）を控えると、次から圏外でそれが出る。
                // 1件も読めなかった回も控えない——**前回の良い控えを空で上書き
                // しない**（写真が本当に0枚なら dropped も0なので控える）
                if !photos.isEmpty || list.dropped == 0 {
                    snapshot.save(data, validator: HTTPValidator(response: http))
                    snapshotFromNetwork = true
                } else {
                    // 控えていない中身の印を残さない（前の回の印で 304 を受けると、
                    // 今回とは違う控えを「変わっていない」として出す）
                    snapshot.validators.clear()
                }
                cached = photos
                cachedAt = Date()
            }
            return StaticList(photos: photos, fromDevice: false, confirmed: true)
        } catch {
            return try fallbackStaticList(APIError.decoding(String(describing: error)))
        }
    }

    /// 公開一覧に、絞られたぶんを足してから絞り込む。
    ///
    /// **`visible` は最後に通す**——ブロックした相手の「フォロワーのみ」の
    /// 写真も落とすため。サーバー側（`restrictedFeed.ts`）でも落としているが、
    /// 端末にしか無い「通報した写真」はここでしか落とせない。
    ///
    /// **一覧の元はここで決める**（`LiveLikes.list`・2026-10-16 判断）。`GET /photos` が取れていれば
    /// その行で置き換え（同じ id は生の行が正・いいねもいまの数）、取れていなければ静的 JSON のまま。
    /// 生の行も静的 JSON の行も、**このあとの絞り込み（限定公開の重ね・編集・`visible`）を必ず通る**。
    ///
    /// **自分で編集した写真は編集後の行を重ねる**（`edits`）。限定の行を足した**後**に重ねる
    /// ——限定の行は今の行なので、たいてい追いついていて控えが捨てられる。
    /// `visible` より前に重ねる（編集で非公開にした写真を落とすため）
    /// - Parameter fromDevice: `photos` が端末の控えから出たか（`StaticList.fromDevice`）
    private func merged(_ photos: [Photo], fromDevice: Bool, force: Bool) async -> (photos: [Photo], epoch: Int) {
        // 投稿したばかりの公開写真を先に重ねる（読んだ一覧に在れば読んだ行を採る・`PostedPhotos.overlayPublic`）
        let counted = PostedPhotos.overlayPublic(
            loaded: LiveLikes.list(live: liveForList(fromDevice: fromDevice), asOf: liveCountsAsOf ?? .distantPast, static: photos),
            posted: posted.photos())
        let (extra, epoch) = await restrictedPhotos(force: force)
        if extra.isEmpty { return (visible(edits.apply(to: sizes.apply(to: counted))), epoch) }
        return (visible(edits.apply(to: sizes.apply(to: RestrictedFeed.merge(publicPhotos: counted, restricted: extra)))), epoch)
    }

    /// **ページで読んだ公開写真**（`GET /feed`・`PublicFeedService`）を、`merged` と同じ
    /// 仕上げで出せる形にする（2026-10-03）。
    ///
    /// いいねのいまの数・絞ったぶん（読んだ範囲だけ・`RestrictedFeed.mergeLoaded`）・
    /// 自分の編集・ブロックと消した写真の絞り（`visible`）を、`merged` と同じ順で通す。
    /// **`/feed` は今の行を返すが、端末にしか無い「通報した写真」はここでしか落とせない**。
    /// 通信はしない（絞ったぶんは控えが古ければ読み直す）
    ///
    /// - Parameter loadsRestricted: false なら限定公開は**手元の控えだけ**で重ねる（読みに行かない）。
    ///   全件（`fetchPhotos`）と同時に走る1ページ目で使う——両方が読みに行くと、起動時に
    ///   `/feed/restricted` を2度読む。全件が読み終えたら呼ぶ側が掛け直す
    func presentFeed(_ raw: [Photo], reachedEnd: Bool, loadsRestricted: Bool = true) async -> [Photo] {
        let counted = LiveLikes.apply(liveCounts ?? [:], asOf: liveCountsAsOf ?? .distantPast, to: raw)
        let extra: [Photo]
        if loadsRestricted {
            extra = await restrictedPhotos(force: false).photos
        } else {
            extra = restrictedLoader == nil ? [] : (restrictedCache ?? [])
        }
        let mixed = RestrictedFeed.mergeLoaded(publicPhotos: counted, restricted: extra, reachedEnd: reachedEnd)
        return visible(edits.apply(to: sizes.apply(to: mixed)))
    }

    /// いまの一覧（行といいねの数）を取り直す。**失敗しても何も投げない**
    /// ——直前に取れた答えか、静的 JSON のまま出す。
    private func refreshLiveCounts(force: Bool) async {
        guard let liveURL else { return }
        // 2026-10-16 判断: **失敗の後の取り直しは待たない**（引き下げ更新を除く）。手元に出せる一覧
        // （この起動の生の答え・生の控え・静的 JSON）があるなら、取り直しは裏で走らせて今の答えで返す
        // ——失敗が続く間、10秒ごとに画面を最大 `liveTimeout`（4秒）待たせない。届いた答えは次の
        // 読み込みで効く。何も無い起動直後と引き下げ更新は今までどおり待つ
        let inBackground = !force && liveLastFailed
            && (liveSnapshot != nil || storedLiveSnapshot != nil || cached != nil)
        if let liveInFlight {
            if inBackground { return }
            await liveInFlight.value
            // **引き下げ更新は、途中の要求の結果で済ませない。**
            // 最大 `liveTimeout` 前に始まった要求で、失敗していることもある
            guard force else { return }
            // 待っている間に別の呼び出しが取り直し始めていたら、それを待つ
            if let restarted = self.liveInFlight {
                await restarted.value
                return
            }
        }
        if !force, let liveAttemptedAt,
           Date().timeIntervalSince(liveAttemptedAt) < (liveLastFailed ? liveRetryAfterFailure : Self.cacheLifetime) {
            return
        }
        let startedAt = Date()
        liveAttemptedAt = startedAt
        // **呼んだ側の取り消しに巻き込まない**（巻き込まれると、控えの間は
        // 取り直さないので、別の画面まで古い数のままになる）
        let task = Task { await self.loadLiveCounts(from: liveURL, startedAt: startedAt) }
        liveInFlight = task
        if inBackground { return }
        await task.value
    }

    /// 🔴 **「取得中」の印は、ここ（要求の中）で消す。** 始めた呼び出し元が
    /// 戻ったときに消すと、待っていた引き下げ更新の方が先に再開した場合に
    /// **終わった要求**を「始め直された要求」と見分けられず、自分では
    /// 取りに行かずに返っていた（Swift は後から待った方を先に起こすらしく、
    /// 手元の再現では毎回そうなった）。印を立てるのは `refreshLiveCounts`
    /// で、この本体はそのあとにしか actor の上で走らないので、消すのは
    /// 必ずこの要求の印
    private func loadLiveCounts(from liveURL: URL, startedAt: Date) async {
        defer { liveInFlight = nil }
        var request = URLRequest(url: liveURL)
        request.timeoutInterval = Self.liveTimeout
        await beforeLiveRequest?()
        do {
            try RequestCancellation.throwIfCancelled()
            let (data, response) = try await session.cancellableData(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let snapshot = LiveLikes.read(data) else { return liveFailed() }
            liveSnapshot = snapshot
            liveCountsAsOf = startedAt
            liveLastFailed = false
            // 行のある答えだけを控える（空の答えで前の良い控えを潰さない・`LiveLikes.list` は空なら静的）
            if !snapshot.ids.isEmpty { liveStore.save(data) }
        } catch {
            DevLog.print("[gallery] いまの一覧（GET /photos）を取れませんでした: \(error)")
            liveFailed()
        }
    }

    /// 取れなかった回。控えを短くし（`liveRetryAfterFailure`）、**この起動でまだ1度も取れていなければ
    /// 端末の生の控えを読んでおく**。使うのは静的 JSON も端末の控えから出た回だけ（`liveForList`）。
    ///
    /// 2026-10-16 判断: 圏外で起動すると静的 JSON の控え（止まった 9/28 の一覧）だけになり、
    /// 前に見えていた新しい写真が消えていた。生の控えの時刻は分からないので、いいねの数の時刻
    /// （`liveCountsAsOf`）は付けない（押した回の答えに勝たせない）。この起動で取れた答えがあれば、
    /// そちらの方が新しいので控えで上書きしない
    private func liveFailed() {
        liveLastFailed = true
        guard liveSnapshot == nil, storedLiveSnapshot == nil, let data = liveStore.loadData(),
              let stored = LiveLikes.read(data), !stored.ids.isEmpty else { return }
        storedLiveSnapshot = stored
    }

    /// 公開 JSON にも `GET /photos` にも非公開の写真は載らない（サーバーが `published`・
    /// `story`・`audience` で落とす）が、`published` が明示的に false の行が混ざっても出さない（二重の守り）。
    /// あわせて、ブロックした相手と、自分が通報した・消した・非公開にした写真を落とす。
    ///
    /// **日常の写真も落とす**（2026-12-31）。日常へ移した直後は、作り直す前の一覧にまだ旅として載っていて、
    /// 手元の控え（`edits`）が日常の姿を重ねる
    private func visible(_ photos: [Photo]) -> [Photo] {
        hiding.visible(photos.filter { $0.published != false && !$0.isDaily })
    }
}
