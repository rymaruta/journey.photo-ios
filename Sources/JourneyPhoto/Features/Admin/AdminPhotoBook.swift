import Foundation

/// 管理画面の写真の一覧（管理 API の `GET /admin/photos` の答え）と、その絞り込み・数え方。
/// サーバーの並び（新しい順）のまま持つ。画面の状態（確認の位置・壊れた写真の印）は `AdminFilterContext` で渡す

/// 絞り込みと数え方に要る、画面の側の状態
struct AdminFilterContext {
    var now = Date()
    var calendar = Calendar.current
    var review: AdminReviewState
    /// 画像が読めなかった写真の ID（一覧に出して読み込めなかったものだけ・記憶は画面を閉じるまで）
    var broken: Set<String> = []
    /// 取りやめ待ちを含む、消す予定の写真（一覧から外す）
    var deleting: Set<String> = []
}

struct AdminPhotoBook: Equatable {
    var rows: [AdminPhotoRow]
    /// 形が読めず落とした行の数（黙って捨てない）
    let dropped: Int
    /// その人の初めての投稿の写真の ID（`firstPosts`）。**読み込んだときに1回だけ数える**
    /// （あとで消しても動かさない。1枚目を消したら2枚目が「初めて」になる、とはしない）
    let firstPostIds: Set<String>

    init(photos: [Photo], dropped: Int = 0) {
        // サーバーは新しい順で返すが、決まりごとにしない。ISO 8601 は文字の順が時刻の順
        self.rows = photos.map(AdminPhotoRow.init).sorted { ($0.photo.createdAt ?? "") > ($1.photo.createdAt ?? "") }
        self.dropped = dropped
        self.firstPostIds = Self.firstPosts(rows)
    }

    /// 人ごとの、いちばん古い投稿の写真。下書きや公開範囲を絞った写真も数える（それが先なら、初めてではない）。
    /// 何枚かを1つにまとめた投稿は、その全部。持ち主か投稿の時刻が分からない写真がある人は、決められないので出さない。
    /// サーバーに残っている写真だけで数えるので、前の写真を全部消した人の次の投稿も「初めて」になる
    static func firstPosts(_ rows: [AdminPhotoRow]) -> Set<String> {
        var byOwner: [String: [AdminPhotoRow]] = [:]
        for row in rows {
            guard let owner = PhotoOwnership.ownerId(of: row.photo) else { continue }
            byOwner[owner, default: []].append(row)
        }
        var ids = Set<String>()
        for posts in byOwner.values {
            let dates = posts.compactMap(\.createdDate)
            guard dates.count == posts.count, let oldest = dates.min() else { continue }
            let first = posts.filter { $0.createdDate == oldest }
            let groups = Set(first.compactMap(\.photo.groupId).filter { !$0.isEmpty })
            ids.formUnion(first.map(\.id))
            ids.formUnion(posts.filter { $0.photo.groupId.map(groups.contains) ?? false }.map(\.id))
        }
        return ids
    }

    func rows(for filter: AdminPhotoFilter, _ context: AdminFilterContext) -> [AdminPhotoRow] {
        rows.filter { !context.deleting.contains($0.id) && filter.matches($0, context) }
    }

    func count(for filter: AdminPhotoFilter, _ context: AdminFilterContext) -> Int {
        rows.reduce(0) { $0 + (!context.deleting.contains($1.id) && filter.matches($1, context) ? 1 : 0) }
    }

    /// 管理トップの数。**今日**は端末の暦の日で数える
    func summary(_ context: AdminFilterContext) -> AdminSummary {
        AdminSummary(published: count(for: .latest, context), today: count(for: .today, context),
                     drafts: count(for: .drafts, context), featured: count(for: .featured, context),
                     pending: count(for: .pending, context), staleDrafts: count(for: .staleDrafts, context))
    }

    mutating func update(_ id: String, _ change: (inout AdminPhotoRow) -> Void) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        change(&rows[index])
    }

    /// 自分の写真に印を付ける（確認待ちに入れない）
    mutating func markOwn(_ me: String?) {
        for index in rows.indices { rows[index].isOwn = PhotoOwnership.isMine(photo: rows[index].photo, me: me) }
    }

    mutating func remove(_ id: String) { rows.removeAll { $0.id == id } }
}

/// 一覧の1行。**公開の状態とおすすめは、操作のあとにその場で書き換える**（`Photo` は読むだけの型）。
/// 全件の読み直しは、テーブルを最後まで読むので重い
struct AdminPhotoRow: Identifiable, Equatable {
    let photo: Photo
    private(set) var published: Bool
    var featured: Bool
    /// 運営が非公開にした印。付いている間、投稿した人は公開に戻せない
    private(set) var hiddenByAdmin: Bool
    /// おすすめを付けた日（サーバーの `featuredAt`）。2026-12-16 より前に付けた印には無い。
    /// 付けた操作のあとは、読み直さなくてもその時刻を入れる（「記録がありません」と見せない）
    var featuredDate: Date?
    /// 自分（いま入っている運営）の写真か（`AdminPhotoBook.markOwn`）
    var isOwn = false
    /// 探す文字（題、場所、タグ、投稿した人を小文字で1つに）。読み込んだときに1回だけ作る
    let searchText: String

    init(_ photo: Photo) {
        self.photo = photo
        self.published = photo.published != false
        self.featured = photo.featured == true
        self.hiddenByAdmin = photo.isHiddenByAdmin
        self.featuredDate = photo.featured == true ? photo.featuredAt.flatMap(ServerDate.parse) : nil
        self.createdDate = photo.createdAt.flatMap(ServerDate.parse)
        self.touchedDate = (photo.updatedAt ?? photo.createdAt).flatMap(ServerDate.parse)
        self.searchText = ([photo.displayTitle, photo.location ?? "", photo.displayName ?? ""] + (photo.tags ?? []))
            .joined(separator: " ").lowercased()
    }

    var id: String { photo.id }

    /// 公開範囲を絞った写真（フォロワーだけ・親しい友達だけ）。**管理画面の一覧には出さない**
    var isRestricted: Bool { !(photo.audience ?? "").isEmpty }
    /// みんなに公開されている写真（下書きでも、範囲を絞った写真でもない）
    var isPublic: Bool { published && !isRestricted }

    /// 印の無い、ほかの人の非公開の写真。**投稿した人が自分で隠した物かもしれない**（サーバーでは見分けられない）
    var mayBeHiddenByOwner: Bool { !published && !hiddenByAdmin && !isOwn }

    /// 公開を切り替えたあとの姿。サーバー（`hiddenByAdmin.ts`）と同じく、ほかの人の写真を非公開にすると印が付き、公開で消える
    mutating func setPublished(_ value: Bool) {
        published = value
        hiddenByAdmin = !value && (hiddenByAdmin || !isOwn)
    }

    /// 投稿の時刻と、最後にさわった時刻。**読み込んだときに1回だけ読む**（描くたび・数えるたびに文字から読み直さない）
    let createdDate: Date?
    let touchedDate: Date?

    /// 持ち主が2週間以上さわっていない下書き（`updatedAt`、無ければ `createdAt` から数える）
    func isStaleDraft(now: Date) -> Bool {
        guard !published, !hiddenByAdmin, !isRestricted, let touched = touchedDate else { return false }
        return now.timeIntervalSince(touched) >= Double(AdminPhotoFilter.staleDraftDays) * 86_400
    }

    /// 探す文字に、すべての語（空白で区切る）が含まれるか。空なら全部通す
    func matches(query: String) -> Bool {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace })
        return words.allSatisfy { searchText.contains($0) }
    }
}

/// 一覧の絞り込み
enum AdminPhotoFilter: CaseIterable, Equatable {
    case pending, latest, today, drafts, staleDrafts, featured, broken

    /// 古い下書きの目安（日）
    static let staleDraftDays = 14

    /// いつも出す札。残りは数がある間だけ出す
    static let always: [AdminPhotoFilter] = [.pending, .latest, .today, .drafts, .featured]

    var title: String {
        switch self {
        case .pending: return L("確認待ち", "To review")
        case .latest: return L("新着", "Latest")
        case .today: return L("今日", "Today")
        case .drafts: return L("非公開", "Private")
        case .staleDrafts: return L("古い下書き", "Old drafts")
        case .featured: return L("おすすめ", "Featured")
        case .broken: return L("画像が読めない", "Broken images")
        }
    }

    /// 札ごとの「空」の文
    var emptyText: String {
        switch self {
        case .pending: return L("確認待ちはありません", "Nothing to review")
        case .latest: return L("公開の写真はまだありません", "No public photos yet")
        case .today: return L("今日の投稿はまだありません", "No posts today")
        case .drafts: return L("非公開の写真はありません", "No private photos")
        case .staleDrafts: return L("古い下書きはありません", "No old drafts")
        case .featured: return L("おすすめに出している写真はありません", "No featured photos")
        case .broken: return L("画像が読めない写真は見つかっていません", "No broken images found")
        }
    }

    /// 新着は公開の写真、`drafts` は非公開の写真（本人の非公開と下書き、運営の非公開）、おすすめは公開で印のある写真。
    /// **公開範囲を絞った写真はどこにも出さない**（フォロワーや親しい友達にだけ見せている写真を、運営の一覧に並べない）
    func matches(_ row: AdminPhotoRow, _ context: AdminFilterContext) -> Bool {
        switch self {
        case .pending: return context.review.isPending(row)
        case .latest: return row.isPublic
        case .today:
            guard row.isPublic, let date = row.createdDate else { return false }
            return context.calendar.isDate(date, inSameDayAs: context.now)
        case .drafts: return !row.published && !row.isRestricted
        case .staleDrafts: return row.isStaleDraft(now: context.now)
        case .featured: return row.isPublic && row.featured
        case .broken: return !row.isRestricted && context.broken.contains(row.id)
        }
    }
}

/// 管理トップの数
struct AdminSummary: Equatable {
    let published: Int
    let today: Int
    let drafts: Int
    let featured: Int
    let pending: Int
    let staleDrafts: Int
}
