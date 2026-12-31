import SwiftUI

/// 元に戻せる操作（知らせの「元に戻す」が押したら流す）
enum AdminUndo: Equatable {
    case setPublished([String], Bool)
    case setFeatured([String], Bool)
    /// 確認済みを外す（この端末の中だけ）
    case unreview([String])
    /// 削除の取りやめ（送る前の8秒だけ）
    case cancelDelete(String)
}

/// 管理画面（トップ、写真の確認、1枚の画面）が共有する写真の一覧と操作。
///
/// 2026-12-18 判断: 一覧は管理トップが1回だけ読み、写真の確認と1枚の画面は同じ値を見る。
/// `GET /admin/photos` は全件を返す重い口なので、一覧と1枚の画面は同じ model を使い回し、開くたびには読まない
/// （管理トップを開いたときの1回と、引いて更新・「もう一度」でだけ読む）。操作の最中に返った読み込みは捨てる。
/// 押した瞬間に画面を替え（楽観的な更新）、失敗したらその行だけ戻して「もう一度」を出す。
/// 非公開・おすすめ・確認済みは8秒、削除は確認のあと送る前の8秒だけ、知らせの「元に戻す」で戻せる
@MainActor
final class AdminPhotosModel: ObservableObject {

    enum Phase: Equatable {
        case loading
        case loaded(AdminPhotoBook)
        /// 読めなかった（圏外・サーバーの失敗）。文は画面にそのまま出す
        case failed(String)
        /// 権限が無い（サーバーが 403 / 404）。**中身は何も出さない**
        case unavailable
    }

    /// 操作の失敗。画面は文と「もう一度」を出す
    struct Failure: Equatable, Identifiable {
        enum Action: Equatable { case setPublished(Bool), setFeatured(Bool), delete }
        let id: String
        let action: Action
        let message: String
    }

    /// 画面が知らせに出す一言（出したら `takeNotice` で空にする）
    struct Notice: Equatable {
        let id = UUID()
        let text: String
        /// 読み直しの失敗など（成功の知らせと見た目を分ける）
        var isFailure = false
        var undo: AdminUndo?
        /// 失敗のときの「もう一度」（一覧の払う操作、まとめて、削除の送りでも、知らせで出す）
        var retry: Failure?
        /// 出す秒数（戻せる操作は 8 秒、削除の待ちは 5 秒）
        var seconds: TimeInterval = AdminPhotosModel.undoSeconds
    }

    nonisolated static let pageSize = 60
    nonisolated static let undoSeconds: TimeInterval = 8
    /// 削除を送るまでの待ち（元に戻すの8秒とそろえる）
    nonisolated static let deleteWait: TimeInterval = undoSeconds

    @Published private(set) var phase: Phase = .loading { didSet { rebuild() } }
    @Published private(set) var filter: AdminPhotoFilter = .pending { didSet { rebuild() } }
    /// 探す文字（題、場所、タグ、投稿した人）。読み込んだ一覧を端末の中で絞る（通信は増えない）
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            shownCount = Self.pageSize
            scheduleSearch()
        }
    }
    /// 「投稿の推移」で押した日（その日の初め）。ある間は、公開の写真のうちその日の投稿だけを出す。
    /// 札を選ぶと外れる（`select`）
    @Published private(set) var day: Date? { didSet { rebuild() } }
    @Published private(set) var review: AdminReviewState { didSet { rebuild() } }
    @Published private(set) var log: AdminActionLog
    /// 画像が読めなかった写真（一覧に出したものだけ）
    @Published private(set) var broken: Set<String> = [] { didSet { rebuild() } }
    /// 消す予定の写真（送る前の8秒。一覧から外して見せる）
    @Published private(set) var deleting: Set<String> = [] { didSet { rebuild() } }
    /// 削除の確認を出している写真（取り消せないので、押してすぐには消さない）
    @Published private(set) var pendingDelete: AdminPhotoRow?
    /// 公開に戻す確認を出している写真（持ち主が非公開にしていた写真かもしれないので確かめる）
    @Published private(set) var pendingRepublish: AdminPhotoRow?
    /// まとめて非公開にする確認（件数が多いときだけ）
    @Published private(set) var pendingBulkHide: [String]?
    @Published private(set) var isSelecting = false
    @Published private(set) var selection: Set<String> = []
    /// 操作中の写真（二度押しを止める）
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var failure: Failure?
    @Published private(set) var notice: Notice?
    /// 触覚の合図の数（操作が成功した・失敗した回数。画面が `sensoryFeedback` の trigger に使う）
    @Published private(set) var successTick = 0
    @Published private(set) var failureTick = 0
    /// 一覧に出している行の数（続きは下まで来たら足す）
    @Published private(set) var shownCount = AdminPhotosModel.pageSize

    /// 通信の絞り。いちばん新しい読み込みだけが答えを書く
    private var loadToken = 0
    private var deleteTasks: [String: Task<Void, Never>] = [:]
    /// 操作の最中に返って捨てた読み込みがあった（操作が済んだら読み直す）
    private var needsReload = false
    private var searchTask: Task<Void, Never>?

    /// 描くたびには数えない。読み込み・操作・札・探す文字が変わったときだけ作り直す（`rebuild`）
    private struct Derived {
        var rows: [AdminPhotoRow] = []
        var rowIndex: [String: Int] = [:]
        var listed: [String: Int] = [:]
        var counts: [AdminPhotoFilter: Int] = [:]
        var summary: AdminSummary?
        var trend: AdminPostTrend?
    }
    private var derived = Derived()
    /// 探す文字をまだ反映していない間の、前の探す文字（反映したもの）
    private var appliedQuery = ""

    private let service: any AdminPhotoServing
    private let store: AdminDeviceStore
    /// 自分の id（自分の写真は確認待ちに入れない）
    private let me: String?
    private let now: () -> Date
    private let deleteDelay: Duration

    init(service: any AdminPhotoServing, store: AdminDeviceStore = AdminDeviceStore(userId: nil),
         me: String? = nil, now: @escaping () -> Date = Date.init, deleteWait: Duration = .seconds(AdminPhotosModel.deleteWait)) {
        self.service = service
        self.store = store
        self.me = me
        self.now = now
        self.deleteDelay = deleteWait
        let review = store.review(now: now())
        self.review = review
        self.log = store.log()
        store.save(review)   // 初めての端末は位置を決めて残す（開くたびに動かさない）
        rebuild()
    }

    var book: AdminPhotoBook? {
        if case .loaded(let book) = phase { return book }
        return nil
    }

    var context: AdminFilterContext {
        AdminFilterContext(now: now(), review: review, broken: broken, deleting: deleting)
    }

    func row(_ id: String) -> AdminPhotoRow? {
        guard let index = derived.rowIndex[id], case .loaded(let book) = phase, book.rows.indices.contains(index) else { return nil }
        return book.rows[index]
    }

    func isPending(_ row: AdminPhotoRow) -> Bool { review.isPending(row) }

    /// その人の初めての投稿か（1枚の画面が印を出す）
    func isFirstPost(_ id: String) -> Bool { book?.firstPostIds.contains(id) ?? false }

    var summary: AdminSummary? { derived.summary }

    /// 直近14日の日ごとの公開の投稿数。読めていないときは nil（0 にしない）
    var trend: AdminPostTrend? { derived.trend }

    /// 札と探す文字で絞った全部の行（続きの分も含む）
    func allRows() -> [AdminPhotoRow] { derived.rows }

    /// 札の数（探す文字は見ない）
    func count(_ filter: AdminPhotoFilter) -> Int { derived.counts[filter] ?? 0 }

    /// 今の一覧に出ているか
    func isListed(_ id: String) -> Bool { derived.listed[id] != nil }

    /// 作り直す。**読み込み・操作・札・探す文字が変わったときだけ**（`didSet` から）
    private func rebuild() {
        guard case .loaded(let book) = phase else { derived = Derived(); return }
        let context = self.context
        var next = Derived()
        for (index, row) in book.rows.enumerated() { next.rowIndex[row.id] = index }
        for filter in AdminPhotoFilter.allCases { next.counts[filter] = book.count(for: filter, context) }
        next.summary = book.summary(context)
        next.trend = AdminPostTrend(book: book, context: context)
        var rows = book.rows(for: filter, context)
        if let day { rows = rows.filter { $0.createdDate.map { context.calendar.isDate($0, inSameDayAs: day) } ?? false } }
        next.rows = appliedQuery.isEmpty ? rows : rows.filter { $0.matches(query: appliedQuery) }
        for (index, row) in next.rows.enumerated() { next.listed[row.id] = index }
        derived = next
    }

    /// 探す文字が変わったら、前の作り直しを取り消して、少し待ってから作り直す（打つたびに全件を絞らない）。
    /// 空にしたときはすぐ戻す
    private func scheduleSearch() {
        searchTask?.cancel()
        if query.isEmpty {
            appliedQuery = ""
            rebuild()
            return
        }
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self else { return }
            self.appliedQuery = self.query
            self.rebuild()
        }
    }

    /// 探す文字の反映を待つ（試験用）
    func flushSearch() async { await searchTask?.value }

    // MARK: - 読み込み

    /// 読む。**最初の1回だけ**骨組みを出し、読み直しの間は今の一覧を見せたままにする
    func load(force: Bool = false) async {
        if !force, case .loaded = phase { return }
        loadToken += 1
        let token = loadToken
        if book == nil { phase = .loading }
        do {
            var book = try await service.list()
            book.markOwn(me)
            // 操作の最中に返った一覧は古い（行が戻る・巻き戻しを上書きする）ので捨てる
            guard token == loadToken else { return }
            // 操作の最中に返った一覧は古い（行が戻る・巻き戻しを上書きする）ので捨てて、操作が済んでから読み直す
            guard busy.isEmpty else { needsReload = true; return }
            phase = .loaded(book)
            var next = review
            next.compact(book.rows)
            if next != review { review = next; store.save(next) }
        } catch is CancellationError {
            return
        } catch {
            guard token == loadToken, busy.isEmpty else { return }
            if AdminAccess.isUnavailable(error) {
                phase = .unavailable
            } else if case .loaded = phase {
                // 読み直しに失敗しても、見えている一覧は消さない
                post(AdminAccess.failureMessage(error), isFailure: true)
            } else {
                phase = .failed(AdminAccess.failureMessage(error))
            }
        }
    }

    // MARK: - 一覧の見え方

    /// 札を替える。続きの数は最初に戻す（別の札を途中から見せない）
    func select(_ filter: AdminPhotoFilter) {
        if day != nil { day = nil }
        guard filter != self.filter else { return }
        self.filter = filter
        shownCount = Self.pageSize
    }

    /// 「投稿の推移」の1日を開く。公開の写真（新着）のうち、その日の投稿だけの一覧にする
    func focus(day: Date) {
        shownCount = Self.pageSize
        query = ""
        let start = context.calendar.startOfDay(for: day)
        if filter != .latest { filter = .latest }
        self.day = start
    }

    /// その日だけの絞りを外す
    func clearDay() {
        guard day != nil else { return }
        shownCount = Self.pageSize
        day = nil
    }

    /// いま出す行と、続きがあるか
    func visibleRows() -> (rows: [AdminPhotoRow], hasMore: Bool) {
        (Array(derived.rows.prefix(shownCount)), derived.rows.count > shownCount)
    }

    /// 一覧の終わりまで来たら続きを足す
    func showMore() { shownCount += Self.pageSize }

    /// 今の一覧で、前（-1）・次（1）の写真。1枚の画面から続けて進める
    func neighbor(of id: String, step: Int) -> String? {
        guard let index = derived.listed[id], derived.rows.indices.contains(index + step) else { return nil }
        return derived.rows[index + step].id
    }

    /// 画像が読めたか（一覧の写真が教える）。読めなかった写真は「画像が読めない」の札に入る
    func noteImage(_ id: String, loaded: Bool) {
        if loaded { if broken.contains(id) { broken.remove(id) } } else if !broken.contains(id) { broken.insert(id) }
    }

    // MARK: - 知らせ

    func takeNotice() -> Notice? {
        defer { notice = nil }
        return notice
    }

    /// 知らせを出す。**削除の待ち（8秒の「元に戻す」）の間は、ほかの成功の知らせで置き換えない**
    /// （置き換えると、取りやめる手立てが消える）。失敗の知らせはいつでも出す
    private func post(_ text: String, isFailure: Bool = false, undo: AdminUndo? = nil, retry: Failure? = nil,
                      seconds: TimeInterval = AdminPhotosModel.undoSeconds) {
        if !isFailure, !deleteTasks.isEmpty, !isCancelDelete(undo) { return }
        notice = Notice(text: text, isFailure: isFailure, undo: undo, retry: retry, seconds: seconds)
    }

    private func isCancelDelete(_ undo: AdminUndo?) -> Bool {
        if case .cancelDelete? = undo { return true }
        return false
    }

    private func record(_ kind: AdminLogEntry.Kind, _ ids: [String]) {
        log.add(kind, ids: ids, at: now())
        store.save(log)
    }

    func clearLog() {
        log.clear()
        store.save(log)
    }

    // MARK: - 確認済み（この端末の中だけ）

    func markReviewed(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        review.markReviewed(ids)
        store.save(review)
        record(.reviewed, ids)
        successTick += 1
        post(ids.count > 1 ? L("\(ids.count)枚を確認済みにしました", "Reviewed \(Plural.count(ids.count, "photo"))") : L("確認済みにしました", "Reviewed"),
             undo: .unreview(ids))
    }

    // MARK: - 非公開・おすすめ

    /// 公開を切り替える。もう非公開で印の無い写真に `false` を送ると、公開に戻さず運営の印だけが付く。
    /// 🔴 本人が隠した物かもしれない写真（`mayBeHiddenByOwner`）では「元に戻す」を出さない
    /// ——公開に戻したあとなら運営の印が付いて本人が公開できなくなり、印を付けたあとなら公開になる
    func setPublished(_ id: String, _ published: Bool) async {
        let mayBeHiddenByOwner = row(id)?.mayBeHiddenByOwner == true
        guard let page = await sendPublished(id, published) else { return }
        record(published ? .republished : .hidden, [id])
        successTick += 1
        let text = published ? L("公開に戻しました", "Published again")
            : mayBeHiddenByOwner ? AdminPhotoText.hiddenByOperator
            : page.notice(L("非公開にしました", "Made private"))
        post(text, undo: mayBeHiddenByOwner ? nil : .setPublished([id], !published))
    }

    func setFeatured(_ id: String, _ featured: Bool) async {
        guard await sendFeatured(id, featured) != nil else { return }
        record(featured ? .featured : .unfeatured, [id])
        successTick += 1
        post(featured ? L("おすすめに出しました", "Added to featured") : L("おすすめから外しました", "Removed from featured"),
             undo: .setFeatured([id], !featured))
    }

    private func sendPublished(_ id: String, _ published: Bool) async -> AdminStaticPage? {
        await perform(id, .setPublished(published)) {
            try await self.service.setPublished(id, published)
        } apply: { book in
            // 下書きに戻した写真のおすすめは、サーバーでは残る（公開に戻すと出る）。印は触らない
            book.update(id) { $0.setPublished(published) }
        }
    }

    private func sendFeatured(_ id: String, _ featured: Bool) async -> AdminStaticPage? {
        await perform(id, .setFeatured(featured)) {
            try await self.service.setFeatured(id, featured)
        } apply: { book in
            // 付けた日はサーバーが書く。読み直すまでは今の時刻を入れる（外したら消す）
            let at = self.now()
            book.update(id) {
                if $0.featured != featured { $0.featuredDate = featured ? at : nil }
                $0.featured = featured
            }
        }
    }

    // MARK: - 元に戻す

    /// 知らせの「元に戻す」。全部戻せたら true
    @discardableResult
    func undo(_ undo: AdminUndo) async -> Bool {
        switch undo {
        case .unreview(let ids):
            review.unmark(ids)
            store.save(review)
            // 引いて更新で位置が進んだあとは、外しても確認待ちに戻らない。戻せなかったら失敗として扱う
            return ids.allSatisfy { id in row(id).map(isPending) ?? false }
        case .cancelDelete(let id):
            guard let task = deleteTasks.removeValue(forKey: id) else { return false }
            task.cancel()
            deleting.remove(id)
            return true
        case .setPublished(let ids, let value):
            var all = true
            for id in ids {
                if await sendPublished(id, value) == nil { all = false }
            }
            if all { record(value ? .republished : .hidden, ids) }
            return all
        case .setFeatured(let ids, let value):
            var all = true
            for id in ids {
                if await sendFeatured(id, value) == nil { all = false }
            }
            if all { record(value ? .featured : .unfeatured, ids) }
            return all
        }
    }

    // MARK: - 公開に戻す（確認つき）

    func requestRepublish(_ id: String) { pendingRepublish = row(id) }

    func cancelRepublish() { pendingRepublish = nil }

    /// 確認の「公開に戻す」。**押した時点の ID を受け取る**（確認の窓は押すと閉じて `pendingRepublish` が先に空になる）
    func confirmRepublish(_ id: String) async {
        pendingRepublish = nil
        await setPublished(id, true)
    }

    // MARK: - 削除（確認つき・送る前に8秒）

    /// 削除ボタン。**ここでは消さない**（確認を出すだけ）
    func requestDelete(_ id: String) { pendingDelete = row(id) }

    /// 確認の「キャンセル」。何も送らない
    func cancelDelete() { pendingDelete = nil }

    /// 確認の「削除」。**押した時点の ID を受け取る**（確認の窓は押すと閉じて `pendingDelete` が先に空になる）。
    /// すぐには送らず、一覧から外して8秒待つ。待つ間は知らせの「元に戻す」で取りやめられる。受け付けたら true
    @discardableResult
    func confirmDelete(_ id: String) async -> Bool {
        pendingDelete = nil
        guard row(id) != nil, deleteTasks[id] == nil, !busy.contains(id) else { return false }
        deleting.insert(id)
        post(L("削除します。8秒後に送ります", "Deleting in 8 seconds"), undo: .cancelDelete(id), seconds: Self.deleteWait)
        deleteTasks[id] = Task { [weak self, delay = deleteDelay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.deleteTasks[id] = nil
            // 先に待ちを外してから送る（「削除しました」の知らせは出せるように）
            let sent = await self.deletePhoto(id)
            if !sent { self.deleting.remove(id) }
        }
        return true
    }

    /// 管理画面を閉じたとき、送る前の削除を**すべて取りやめる**。
    /// 「元に戻す」の知らせは画面と一緒に消えるので、閉じたあとに黙って消えるより、取りやめる方が安全
    /// （確認は済んでいても、取りやめられる画面が無い状態で消さない）。取りやめた数を返す
    @discardableResult
    func cancelWaitingDeletes() -> Int {
        let ids = Array(deleteTasks.keys)
        for id in ids { deleteTasks.removeValue(forKey: id)?.cancel() }
        deleting.subtract(ids)
        return ids.count
    }

    /// 待っている削除が全部済むまで待つ（試験用）
    func flushDeletes() async {
        for task in Array(deleteTasks.values) { await task.value }
    }

    /// 失敗のあとの「もう一度」（削除は確認を済ませた後なので、待たずにそのまま送る）
    func retry(_ failure: Failure) async {
        switch failure.action {
        case .setPublished(let value): await setPublished(failure.id, value)
        case .setFeatured(let value): await setFeatured(failure.id, value)
        case .delete: await deletePhoto(failure.id)
        }
    }

    func clearFailure() { failure = nil }

    @discardableResult
    private func deletePhoto(_ id: String) async -> Bool {
        guard !busy.contains(id) else { return false }
        busy.insert(id)
        loadToken += 1
        defer { busy.remove(id); loadToken += 1; reloadIfNeeded() }
        failure = nil
        do {
            let page = try await service.delete(id)
            mutate { $0.remove(id) }
            deleting.remove(id)
            record(.deleted, [id])
            post(page.notice(L("削除しました", "Deleted")))
            successTick += 1
            return true
        } catch is CancellationError {
            return false
        } catch {
            report(id, .delete, error)
            return false
        }
    }

    // MARK: - 選んでまとめて

    func beginSelecting() { isSelecting = true; selection = [] }

    func endSelecting() { isSelecting = false; selection = []; pendingBulkHide = nil }

    func toggleSelection(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    /// 選んだ写真の ID（一覧の並びのまま）
    var selectedIds: [String] { allRows().map(\.id).filter { selection.contains($0) } }

    func bulkReview() {
        let ids = selectedIds.filter { id in row(id).map(isPending) ?? false }
        markReviewed(ids)
        endSelecting()
    }

    func bulkFeature() async {
        let ids = selectedIds.filter { id in row(id).map { $0.isPublic && !$0.featured } ?? false }
        endSelecting()
        var done: [String] = []
        for id in ids {
            if await sendFeatured(id, true) != nil { done.append(id) }
        }
        guard !done.isEmpty else { return }
        record(.featured, done)
        successTick += 1
        post(L("\(done.count)枚をおすすめに出しました", "Featured \(Plural.count(done.count, "photo"))"), undo: .setFeatured(done, false))
    }

    /// 非公開にする。**確認を先に出す**（枚数が何枚でも）
    func requestBulkHide() {
        let ids = selectedIds.filter { id in row(id)?.isPublic ?? false }
        guard !ids.isEmpty else { return }
        pendingBulkHide = ids   // 1枚でも、確認を先に出す（まとめての操作は押し間違いが広く効く）
    }

    func cancelBulkHide() { pendingBulkHide = nil }

    /// 確認の「非公開にする」。**押した時点の ID を受け取る**
    func confirmBulkHide(_ ids: [String]) async {
        pendingBulkHide = nil
        endSelecting()
        var done: [String] = []
        for id in ids {
            if await sendPublished(id, false) != nil { done.append(id) }
        }
        guard !done.isEmpty else { return }
        record(.hidden, done)
        successTick += 1
        post(L("\(done.count)枚を非公開にしました", "Made \(Plural.count(done.count, "photo")) private"), undo: .setPublished(done, true))
    }

    // MARK: - 共通

    /// 押した瞬間に画面を替え（楽観的な更新）、送る。失敗したらその行だけ元に戻して「もう一度」を出す。
    /// 送れたら答え（個別ページの印）を返す
    private func perform(_ id: String, _ action: Failure.Action,
                         call: () async throws -> AdminStaticPage,
                         apply: (inout AdminPhotoBook) -> Void) async -> AdminStaticPage? {
        guard !busy.contains(id), let before = row(id) else { return nil }
        busy.insert(id)
        loadToken += 1   // 走っている読み込みの答えは古くなる
        defer { busy.remove(id); loadToken += 1; reloadIfNeeded() }
        failure = nil
        mutate(apply)
        do {
            return try await call()
        } catch is CancellationError {
            mutate { $0.update(id) { $0 = before } }
            return nil
        } catch {
            mutate { $0.update(id) { $0 = before } }
            report(id, action, error)
            return nil
        }
    }

    /// 操作の最中に捨てた読み込みがあったら、操作がすべて済んだところで読み直す
    private func reloadIfNeeded() {
        guard needsReload, busy.isEmpty else { return }
        needsReload = false
        Task { await load(force: true) }
    }

    private func mutate(_ change: (inout AdminPhotoBook) -> Void) {
        guard case .loaded(var book) = phase else { return }
        change(&book)
        phase = .loaded(book)
    }

    /// 失敗の扱い: 権限が無ければ画面ごと「使えません」へ。写真がもう無ければ一覧から外す。ほかは文と「もう一度」
    private func report(_ id: String, _ action: Failure.Action, _ error: Error) {
        if case .server(403, _)? = error as? APIError {
            phase = .unavailable
        } else if SocialService.isNotFound(error) {
            mutate { $0.remove(id) }
            deleting.remove(id)
            post(L("この写真はもうありません", "This photo no longer exists"))
        } else {
            deleting.remove(id)
            let failure = Failure(id: id, action: action, message: AdminAccess.failureMessage(error))
            self.failure = failure
            failureTick += 1
            // 一覧の払う操作・まとめて・削除の送りは、詳細の画面に居ない。失敗は「もう一度」つきの知らせで出す
            post(failure.message, isFailure: true, retry: failure)
        }
    }
}
