import Foundation

// Linux では URLSession が別モジュールに居る（`PublicGalleryService` と同じ理由）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 撮影スポットの本文（`/app/data/spots/<slug>.json`・`SpotBody`）を読む係。画面は `OfficialSpotService.fetchBody` から呼ぶ。
///
/// すぐ返るときは、いつも新しい本文を出す。**圏外と電波が弱い時だけ**、一度読めた本文を端末から出す
/// （2026-12-26 判断。前は「端末に書き残さない」で、アプリが終わると圏外では読めなかった）。
///
/// 🔴 **下げた頁と直す前の文を出し続けない:**
/// - 前に読み込んだ本文は `.previous` で返し、画面が「前に読み込んだ内容です」と添える
/// - 404（下げた）なら控えも消す。読めた回は毎回書き替える
/// - 待ち切れずに控えを出した回も通信は続け、答えを控えに入れる。開いている頁も、届いたら替える（`finished`）
actor SpotBodyLoader {

    private let directory: URL
    private let session: URLSession
    private let store: SpotBodyStore
    /// 取れた本文を使い回す長さ。**短く**（下書きに戻した・文を直した場所の古い本文を出し続けない）
    let lifetime: TimeInterval
    /// 「無い（404）」を覚える長さ。こちらは長くてよい（無いものを開くたびに叩かない）。
    /// 読めない中身は 404 と違い一時的なことがあるので、`lifetime` で覚える
    let missingLifetime: TimeInterval
    private let slowWait: TimeInterval
    /// 要求の直前に待つ口。**本番は nil**（`OfficialSpotService.beforeRequest`）
    private let beforeRequest: (@Sendable () async -> Void)?

    init(directory: URL, session: URLSession, store: SpotBodyStore, lifetime: TimeInterval, missingLifetime: TimeInterval,
         slowWait: TimeInterval, beforeRequest: (@Sendable () async -> Void)?) {
        self.directory = directory
        self.session = session
        self.store = store
        self.lifetime = lifetime
        self.missingLifetime = missingLifetime
        self.slowWait = slowWait
        self.beforeRequest = beforeRequest
    }

    /// 答えの控え。**開くたびに叩き直さない**。`until` を過ぎたら取り直す（本文・無い・読めない で長さが違う）
    private var memo: [String: (result: SpotBodyFetch, until: Date)] = [:]
    /// 走っている読み込み（場所ごとに1本・呼んだ側の取り消しを受けない）
    private var loads: [String: Running<SpotBodyFetch>] = [:]

    private func fresh(_ slug: String) -> SpotBodyFetch? {
        guard let hit = memo[slug], Date() < hit.until else { return nil }
        return hit.result
    }

    /// 投げない。
    ///
    /// - `.loaded`: いま取れた本文
    /// - `.previous`: 通信できない・`slowWait` 秒待っても返らないので、前に読めた本文
    /// - `.missing`: 本文が無い（まだ本番に無い 404・綴りがおかしい slug・中身の slug が違う）
    /// - `.failed`: 読めなかった（圏外・5xx・HTML・壊れた中身）うえ、前に読めた本文も無い
    ///
    /// 2026-12-21 判断: 「無い」と「読めなかった」を分けて返す。観光スポットの頁が、読めなかった回に
    /// 本文の節を黙って消さず「もう一度」を出せるように（無い回は今までどおり何も出さない）。
    /// `refresh` は控えを飛ばして取り直し、答えが出るまで待つ（「もう一度」を押した回）。
    /// 綴りが `[a-z0-9-]` でない slug は叩かない（パスに混ぜない）
    func fetch(slug: String, refresh: Bool) async -> SpotBodyFetch {
        guard OfficialSpotService.isSafeKey(slug) else { return .missing }
        if !refresh, let hit = fresh(slug) { return hit }
        let running: Running<SpotBodyFetch>
        if let current = loads[slug] {
            running = current
        } else {
            running = Running(task: Task {
                let result = await self.load(slug)
                self.loads[slug] = nil
                return result
            })
            loads[slug] = running
        }
        if !refresh {
            if let result = await running.result(within: slowWait) { return (try? result.get()) ?? fallback(slug) }
            // 待っている間に答えが出ていれば、それが正
            if let hit = fresh(slug) { return hit }
            if let body = previous(slug) { return .previous(body) }
        }
        return (try? await running.task.valueReleasingOnCancel()) ?? fallback(slug)
    }

    /// `.previous` を返したあとも続けている通信の答え。**頁に映してよいもの（新しい本文・下げた）だけ**を返す。
    /// 続けている通信が無い（圏外など）・読めなかった回は nil＝前の本文のまま
    func finished(slug: String) async -> SpotBodyFetch? {
        let result = loads[slug] == nil ? fresh(slug) : try? await loads[slug]?.task.valueReleasingOnCancel()
        switch result {
        case .loaded, .missing: return result
        case .previous, .failed, nil: return nil
        }
    }

    private func load(_ slug: String) async -> SpotBodyFetch {
        await beforeRequest?()
        // 端末の HTTP の控えは使わない（`max-age` で配られるので、使うと下げた頁が残る）
        let request = URLRequest(url: directory.appendingPathComponent("\(slug).json"),
                                 cachePolicy: .reloadIgnoringLocalCacheData)
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return fallback(slug) }
        // 無い（下書きに戻した・まだ出ていない）。**古い本文を出さない**
        if http.statusCode == 404 { return forget(slug, for: missingLifetime) }
        guard (200..<300).contains(http.statusCode), !OfficialSpotService.isHTML(http) else { return fallback(slug) }
        guard let body = try? JSONDecoder.api.decode(SpotBody.self, from: data) else {
            DevLog.print("[spots] 本文が読めませんでした: \(slug)")
            // 読めない本文で前回のぶんを出し続けない。覚えるのは**本文と同じ短さ**——
            // 開くたびに取り直さないが、`text/html` を名乗らないログイン画面（キャプティブ
            // ポータル）を掴んだ回を10分引きずらない。端末の控えは残す（ログイン画面は下げた印ではない）
            memo[slug] = (.failed, Date().addingTimeInterval(lifetime))
            return .failed
        }
        // 別の場所の本文は出さない（この場所の本文は無いものとして扱う）
        guard body.slug == slug else { return forget(slug, for: lifetime) }
        store.save(data, slug: slug)
        memo[slug] = (.loaded(body), Date().addingTimeInterval(lifetime))
        return .loaded(body)
    }

    private func forget(_ slug: String, for seconds: TimeInterval) -> SpotBodyFetch {
        store.remove(slug)
        memo[slug] = (.missing, Date().addingTimeInterval(seconds))
        return .missing
    }

    /// 通信できなかった回に返すもの。「無い」と分かっている所は「無い」のまま
    private func fallback(_ slug: String) -> SpotBodyFetch {
        if memo[slug]?.result == .missing { return .missing }
        return previous(slug).map(SpotBodyFetch.previous) ?? .failed
    }

    /// 前に読めた本文（このアプリが動いている間の分、無ければ端末の分）
    private func previous(_ slug: String) -> SpotBody? {
        switch memo[slug]?.result {
        case .loaded(let body), .previous(let body): return body
        case .missing: return nil
        case .failed, nil: return store.load(slug)
        }
    }
}

/// 撮影スポットの本文を取りに行った結果（`SpotBodyLoader.fetch`）。
/// 2026-12-21 判断: 「無い」と「読めなかった」を呼び手が分けられるようにした
enum SpotBodyFetch: Equatable, Sendable {
    /// いま取れた本文
    case loaded(SpotBody)
    /// 前に読めた本文（圏外・電波が弱い）。頁は「前に読み込んだ内容です」と添える
    case previous(SpotBody)
    /// 本文が無い（404 など）。画面は本文の節を出さない
    case missing
    /// 読めなかった（圏外・5xx・壊れた中身）。画面は「もう一度」を出す
    case failed

    /// 出せる本文（無い・読めなかったは nil）
    var body: SpotBody? {
        switch self {
        case .loaded(let body), .previous(let body): return body
        case .missing, .failed: return nil
        }
    }

    /// 「前に読み込んだ内容です」を添えるか。**その本文から出す節がある時だけ**（断りの1行だけを残さない）
    var showsPreviousNote: Bool {
        guard case .previous(let body) = self else { return false }
        return body.hasContent || body.visit != nil || !body.samples.isEmpty || body.officialWebsite != nil
    }
}
