import Foundation

/// 管理 API の `GET /photos`（未認証で読め、DynamoDB を直に返す）で、公開一覧を**いまの中身**に置き換える。
/// 静的な `photos.json` は**サイトを建てた時点**のもので、いいねの数も、新しい写真も古い（`read`、`list`）。
///
/// - 答えが**空でない配列**なら、その並びで置き換える（同じ id は生の行が正・Web の `usePhotos` と同じ）
/// - 失敗、空、配列でない答えなら、`photos.json` のまま（一覧は出る）
enum LiveLikes {

    /// `GET /photos` の答えを読んだもの。**1回の要求から、数と行の両方を作る**（二重に叩かない）
    struct Snapshot {
        /// `id → likes`（`counts(from:)`）
        let counts: [String: Int]
        /// 答えの行の id。**答えの並び**（サーバーが `createdAt` の新しい順に並べている）
        let ids: [String]
        /// 写真として読めた行（`LenientPhotoList`）
        let photos: [String: Photo]
    }

    /// 答えを読む。**読めなければ nil**（＝置き換えない・数も写さない）。
    ///
    /// 行は `LenientPhotoList`（`photos.json` と同じ緩い読み方）で読む。写真として読めない行（`src` が無いなど）でも id
    /// と数は残す——`list` がその id を`photos.json` の行で埋める（1行の型違いで、在る写真を一覧から消さない）
    static func read(_ data: Data) -> Snapshot? {
        // 🔴 本文は**1回だけ**解析する(2026-11-07)。`Row` が1行ずつ「id・likes・audience」と「写真」を同じ復号の中で
        // 読む
        guard let rows = try? JSONDecoder.api.decode([Row].self, from: data) else { return nil }
        var counts: [String: Int] = [:]
        var ids: [String] = []
        var seen = Set<String>()
        var decoded: [Photo] = []
        for row in rows {
            if let photo = row.photo { decoded.append(photo) }
            guard let id = row.id, !id.isEmpty else { continue }
            counts[id] = row.likes
            guard seen.insert(id).inserted else { continue }
            // 公開範囲を絞った行は**id ごと**一覧に入れない（`isRestrictedRow`）
            if row.restricted { continue }
            ids.append(id)
        }
        let photos = Dictionary(decoded.filter { !isRestrictedRow($0.audience) }.map { ($0.id, $0) },
                                uniquingKeysWith: { first, _ in first })
        return Snapshot(counts: counts, ids: ids, photos: photos)
    }

    /// `GET /photos` の1行。**復号を絶対に失敗させない形**（`LenientPhotoList.Row` と同じ理由）。
    /// 緩い読み方は以前の `JSONSerialization` 版と同じ: id は文字列だけ、`likes` は数（真偽は 1/0）以外・無ければ 0、
    /// `audience` は null か無ければ絞っていない・文字列は空白を除いて空でなければ絞った行・それ以外の型も絞った行
    private struct Row: Decodable {
        let id: String?
        let likes: Int
        let restricted: Bool
        let photo: Photo?

        private enum Keys: String, CodingKey { case id, likes, audience }

        init(from decoder: Decoder) throws {
            photo = try? Photo(from: decoder)
            guard let c = try? decoder.container(keyedBy: Keys.self) else {
                id = nil; likes = 0; restricted = false
                return
            }
            id = try? c.decode(String.self, forKey: .id)
            if let n = try? c.decode(Int.self, forKey: .likes) {
                likes = max(0, n)
            } else if let d = try? c.decode(Double.self, forKey: .likes), d.isFinite {
                likes = Int(max(0, min(d, 9e15)))
            } else if let b = try? c.decode(Bool.self, forKey: .likes) {
                likes = b ? 1 : 0
            } else {
                likes = 0
            }
            if !c.contains(.audience) || ((try? c.decodeNil(forKey: .audience)) ?? false) {
                restricted = false
            } else if let text = try? c.decode(String.self, forKey: .audience) {
                restricted = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            } else {
                restricted = true
            }
        }
    }

    /// 公開範囲を絞った行か。**サーバーの `isRestricted`（`api/src/photos.ts`）と同じ線**——空でない
    /// 文字列、または null 以外の値なら絞った行とみなす（知らない値も隠す側に倒す）。
    ///
    /// `GET /photos` は絞った行を返さない（Scan の `attribute_not_exists(audience)`）が、念のため端末でも落とす。
    /// 限定公開は `GET /feed/restricted` から `RestrictedFeed.merge` が別に重ねる——生の行で混ざると、見てよい人の判定
    /// （サーバーの `isVisiblePhoto`）を通らずに出てしまう
    static func isRestrictedRow(_ audience: Any?) -> Bool {
        switch audience {
        case nil, is NSNull: return false
        case let text as String: return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: return true
        }
    }

    /// 一覧の元。**Web の `usePhotos` と同じ決まり**。
    ///
    /// - `live` が無い・行が0件 → `photos.json`（数も写さない＝今までどおり）
    /// - それ以外 → **答えの並びで置き換える。** 同じ id は生の行が正。生の行が写真として
    ///   読めなかった id だけ `photos.json` の行で埋める。答えに無い `photos.json` の行は
    ///   出さない（サーバーで消した・非公開にした写真。Web も置き換えで消えている）
    /// - 数といまの時刻（`asOf`）は、置き換えた一覧の全部に写す（`apply`）
    ///
    /// 絞り込み（公開範囲・ブロック・通報・消した写真・`published`）はここでは掛けない。
    /// 呼ぶ側（`PublicGalleryService.merged`）が、合わせた後に必ず通す
    static func list(live: Snapshot?, asOf: Date, static staticPhotos: [Photo]) -> [Photo] {
        guard let live, !live.ids.isEmpty else { return staticPhotos }
        let staticById = Dictionary(staticPhotos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let replaced = live.ids.compactMap { live.photos[$0] ?? staticById[$0] }
            .filter { !isRestrictedRow($0.audience) }
        // 1行も写真にできなかった答え（形の変わった答えなど）で一覧を空にしない。数だけ写す
        guard !replaced.isEmpty else { return apply(live.counts, asOf: asOf, to: staticPhotos) }
        return apply(live.counts, asOf: asOf, to: replaced)
    }

    /// 応答から `id → likes` を作る。**読めなければ nil**（＝上書きしない）。
    ///
    /// 行ごとに緩く読む。1行が壊れているだけで全部の数を捨てない。`likes` を持たない行は 0 とみなす——API は DynamoDB の
    /// 行をそのまま返すので、**一度もいいねされていない写真は `likes` を持たない**。読み飛ばすと、静的 JSON に残った
    /// 古い数（取り消されたぶん）が出続ける。
    static func counts(from data: Data) -> [String: Int]? {
        read(data)?.counts
    }

    /// 数を写す。**`counts` に無い写真は触らない**（公開範囲を絞った写真は `GET /photos` に載らない。そちらは
    ///  `GET /feed/restricted` がいまの数を持ってくる——時刻は`PublicGalleryService.restrictedPhotos` が付ける）。
    ///
    /// - Parameter asOf: いまの数を取りに行った時刻。写した写真に付ける
    ///   （`LikeCountStore` の答えとどちらが新しいかを比べるため）
    static func apply(_ counts: [String: Int], asOf: Date, to photos: [Photo]) -> [Photo] {
        guard !counts.isEmpty else { return photos }
        return photos.map { photo in
            guard let live = counts[photo.id] else { return photo }
            var copy = photo
            copy.likes = live
            copy.likesAsOf = asOf
            return copy
        }
    }

    /// 土台にする数。**新しい方**を使う。
    ///
    /// - `stored`: 押した回にサーバーが答えた数（`LikeCountStore`）
    /// - 一覧の数: `photo.likes`（`likesAsOf` がその時刻。nil は静的 JSON）
    ///
    /// 🔴 **`likesAsOf` は「要求を出した時刻」で、「データの時点」ではない。** `GET /photos` は10秒の控えを持ち、書いた直後の Scan は古い値を
    /// 返しうる。だから一覧を勝たせるのは、答えより `serverStaleness` 以上あとに取りに行った数だけ
    static func base(for photo: Photo, stored: LikeCountStore.Entry?) -> Int? {
        guard let stored else { return photo.likes }
        if readSupersedes(readAt: photo.likesAsOf, answeredAt: stored.at) {
            return photo.likes
        }
        return stored.count
    }

    /// 読んだ数（と自分のいいね）が、押した回の答えより新しいとみなせるか。
    ///
    /// **読んだのが答えから `serverStaleness` 以上あとのときだけ真。** 読み取りは結果整合で控えも挟む（上の説明）ので、
    /// 押した直後に読むと押す前の数・印が返る。一覧の数（`base`）と詳細画面の読み込み（`PhotoDetailViewModel.load`）で
    /// 同じ判断を使う
    ///
    /// - Parameters:
    ///   - readAt: 読みに行った時刻。nil（静的 JSON など時刻が分からない）は負け
    ///   - answeredAt: 押した回の答えの時刻。nil（押していない）なら読んだ方が勝つ
    static func readSupersedes(readAt: Date?, answeredAt: Date?) -> Bool {
        guard let answeredAt else { return true }
        guard let readAt else { return false }
        return readAt >= answeredAt.addingTimeInterval(serverStaleness)
    }

    /// 端末の控え（`FavoritesStore` のハート）で、画面のハートを書き換えてよいか。
    ///
    /// **サーバーで確かめたハートは、それより新しい押した答え（`LikeCountStore.Entry.at`）の
    /// ときだけ控えで書き換える。** 確かめていなければ控えを出す（圏外で開いた回の白を避ける）。
    /// 2026-10-03: 大きく見る画面を閉じた後の `.task` が、確かめた♥を控えの白で上書きしていた
    ///
    /// - Parameters:
    ///   - confirmedAt: 今の1枚のハートをサーバーで確かめた時刻。nil なら確かめていない
    ///   - answeredAt: 控えに入った押した答えの時刻。nil なら答えは無い
    static func storedLikedWins(confirmedAt: Date?, answeredAt: Date?) -> Bool {
        guard let confirmedAt else { return true }
        guard let answeredAt else { return false }
        return answeredAt > confirmedAt
    }

    /// サーバーの数が遅れうる幅。Lambda の控え（10秒）に、DynamoDB の「あとで揃う」読み方と端末・サーバーの時計のずれの
    /// 余裕を足す。**API 側の控えを延ばしたら、ここも延ばすこと**
    static let serverStaleness: TimeInterval = 30

    /// カードに出す数。
    ///
    /// - `base`: サーバーが答えた数（`LikeCountStore`）、無ければ一覧の数（`apply` 済みならいまの数）
    /// - `pendingDelta`: **押して答えを待っている間だけ**の +1 / −1
    ///
    /// 一覧の数には**自分のいいねが既に入っている**ので、押したことのある写真は1つ多く出ていた。
    static func displayCount(base: Int?, pendingDelta: Int) -> Int {
        max(0, (base ?? 0) + pendingDelta)
    }

    /// ダブルタップ（付けるだけ）が届かなかったときの状態＝**押す前の値**。
    ///
    /// 以前は無条件に「外した」にしていたので、元からいいね済みの写真で送りに失敗すると、端末の控えでは外れた
    /// 扱いになった（ハートのほうは前から押す前の値に戻している）
    static func likedAfterFailedDoubleTap(wasLiked: Bool) -> Bool {
        wasLiked
    }
}
