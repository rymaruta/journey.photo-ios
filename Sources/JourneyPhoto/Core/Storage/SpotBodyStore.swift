import Foundation

/// 一度読めた観光スポットの本文を、端末に残す（2026-12-26）。アプリを閉じたあとも、圏外で見どころ、時間、料金、行き方を読める。
///
/// - 1か所1ファイル（`Caches/spot-bodies/<slug>.json`）。中身は**サイトに公開している本文そのもの**で、誰が読んだかは書かない。
///   ログアウトでは消さず、退会で全部消す（`AccountLocalData`。何を開いた端末かが分かるため）
/// - 最近読めた `limit` 件まで。1件が `maxBytes` を超えたら残さない
/// - 読めない・別の場所の中身は、見つけた時に消して「無い」とする
///
/// 出してよい時（圏外、電波が弱い時だけ）と消す時（404）を決めるのは `SpotBodyLoader`。
/// Pro の「圏外で開ける旅」（`OfflineTripStore`）は、地図の画像、写真、メモを旅ごとに先に保存する別の物
struct SpotBodyStore: Sendable {

    /// 残す件数。2026-12-26 に測った本文は1件 7.5KB ほどで、200件で約1.5MB
    static let limit = 200
    /// 1件の上限（200件そろっても 20MB を超えない）
    static let maxBytes = 100_000

    let directory: URL
    private let limit: Int
    private let write: @Sendable (Data, URL) throws -> Void

    /// - Parameter write: ファイルへの書き方（試験で「容量が足りない回」を作る）
    init(directory: URL? = nil, limit: Int = SpotBodyStore.limit,
         write: @escaping @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) {
        self.directory = directory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("spot-bodies", isDirectory: true)
        self.limit = limit
        self.write = write
    }

    /// `slug` は呼ぶ側が綴りを確かめたもの（`OfficialSpotService.isSafeKey`）
    private func file(_ slug: String) -> URL { directory.appendingPathComponent("\(slug).json") }

    /// 読めた本文の中身を残す。大きすぎる・書けない回は**前の中身も消す**（残すと、直す前の文を出し続ける）。
    /// 何も言わない（控えが取れないだけで、頁は出ている）
    func save(_ data: Data, slug: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard data.count <= Self.maxBytes, (try? write(data, file(slug))) != nil else {
            remove(slug)
            return
        }
        trim(keeping: file(slug).lastPathComponent)
    }

    func load(_ slug: String) -> SpotBody? {
        guard let data = try? Data(contentsOf: file(slug)) else { return nil }
        guard let body = try? JSONDecoder.api.decode(SpotBody.self, from: data), body.slug == slug else {
            remove(slug)
            return nil
        }
        return body
    }

    func remove(_ slug: String) {
        try? FileManager.default.removeItem(at: file(slug))
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// 古く書いたものから消して `limit` 件にする。いま書いた1件は消さない（端末の時計が戻っていても）
    private func trim(keeping kept: String) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey]), files.count > limit else { return }
        let old = files.filter { $0.lastPathComponent != kept }
            .map { (url: $0, at: (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
            .sorted { $0.at < $1.at }
        for item in old.prefix(files.count - limit) { try? FileManager.default.removeItem(at: item.url) }
    }
}
