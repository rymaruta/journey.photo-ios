import SwiftUI

/// 管理画面（トップ、写真の確認、1枚の画面）が共有する写真の一覧と操作。
///
/// 2026-12-18 判断: 一覧は管理トップが1回だけ読み、写真の確認と1枚の画面は同じ値を見る。
/// `GET /admin/photos` は全件を返す重い口なので、一覧と1枚の画面は同じ model を使い回し、開くたびには読まない
/// （管理トップを開いたときの1回と、引いて更新・「もう一度」でだけ読む）。操作の最中に返った読み込みは捨てる
/// 非公開・おすすめ・削除は、成功したらその場で一覧を書き換える（読み直さない）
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

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var filter: AdminPhotoFilter = .latest
    /// 削除の確認を出している写真（取り消せないので、押してすぐには消さない）
    @Published private(set) var pendingDelete: AdminPhotoRow?
    /// 公開に戻す確認を出している写真（持ち主が非公開にしていた写真かもしれないので確かめる）
    @Published private(set) var pendingRepublish: AdminPhotoRow?
    /// 操作中の写真（二度押しを止める）
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var failure: Failure?
    /// 直前の操作の結果（画面が知らせに出す・出したら `takeNotice` で空にする）
    @Published private(set) var notice: Notice?

    struct Notice: Equatable {
        let text: String
        /// 読み直しの失敗など（成功の知らせと見た目を分ける）
        var isFailure = false
    }
    /// 触覚の合図の数（操作が成功した・失敗した回数。画面が `sensoryFeedback` の trigger に使う）
    @Published private(set) var successTick = 0
    @Published private(set) var failureTick = 0
    /// 一覧に出している行の数（続きは下まで来たら足す）
    @Published private(set) var shownCount = AdminPhotosModel.pageSize
    static let pageSize = 60
    /// 通信の絞り。いちばん新しい読み込みだけが答えを書く
    private var loadToken = 0

    private let service: any AdminPhotoServing

    init(service: any AdminPhotoServing) {
        self.service = service
    }

    var book: AdminPhotoBook? {
        if case .loaded(let book) = phase { return book }
        return nil
    }

    func row(_ id: String) -> AdminPhotoRow? { book?.rows.first { $0.id == id } }

    // MARK: - 読み込み

    /// 読む。**最初の1回だけ**骨組みを出し、読み直しの間は今の一覧を見せたままにする
    func load(force: Bool = false) async {
        if !force, case .loaded = phase { return }
        loadToken += 1
        let token = loadToken
        if book == nil { phase = .loading }
        do {
            let book = try await service.list()
            // 操作の最中に返った一覧は古い（行が戻る・巻き戻しを上書きする）ので捨てる
            guard token == loadToken, busy.isEmpty else { return }
            phase = .loaded(book)
        } catch is CancellationError {
            return
        } catch {
            guard token == loadToken, busy.isEmpty else { return }
            if AdminAccess.isUnavailable(error) {
                phase = .unavailable
            } else if case .loaded = phase {
                // 読み直しに失敗しても、見えている一覧は消さない
                notice = Notice(text: AdminAccess.failureMessage(error), isFailure: true)
            } else {
                phase = .failed(AdminAccess.failureMessage(error))
            }
        }
    }

    /// 札を替える。続きの数は最初に戻す（別の札を途中から見せない）
    func select(_ filter: AdminPhotoFilter) {
        guard filter != self.filter else { return }
        self.filter = filter
        shownCount = Self.pageSize
    }

    /// いま出す行と、続きがあるか
    func visibleRows() -> (rows: [AdminPhotoRow], hasMore: Bool) {
        guard let book else { return ([], false) }
        let all = book.rows(for: filter)
        return (Array(all.prefix(shownCount)), all.count > shownCount)
    }

    /// 一覧の終わりまで来たら続きを足す
    func showMore() { shownCount += Self.pageSize }

    func takeNotice() -> Notice? {
        defer { notice = nil }
        return notice
    }

    // MARK: - 非公開・おすすめ

    func setPublished(_ id: String, _ published: Bool) async {
        await perform(id, .setPublished(published)) {
            try await self.service.setPublished(id, published)
        } apply: { book in
            book.update(id) { row in
                row.published = published
                // 下書きに戻した写真のおすすめは、サーバーでは残る（公開に戻すと出る）。印は触らない
            }
        } done: { page in
            published ? L("公開に戻しました", "Published again") : page.notice(L("非公開にしました", "Made private"))
        }
    }

    func setFeatured(_ id: String, _ featured: Bool) async {
        await perform(id, .setFeatured(featured)) {
            try await self.service.setFeatured(id, featured)
        } apply: { book in
            book.update(id) { $0.featured = featured }
        } done: { page in
            featured ? L("おすすめに出しました", "Added to featured") : L("おすすめから外しました", "Removed from featured")
        }
    }

    // MARK: - 公開に戻す（確認つき）

    func requestRepublish(_ id: String) {
        pendingRepublish = row(id)
    }

    func cancelRepublish() { pendingRepublish = nil }

    /// 確認の「公開に戻す」。**押した時点の ID を受け取る**（確認の窓は押すと閉じて `pendingRepublish` が先に空になる）
    func confirmRepublish(_ id: String) async {
        pendingRepublish = nil
        await setPublished(id, true)
    }

    // MARK: - 削除（確認つき）

    /// 削除ボタン。**ここでは消さない**（確認を出すだけ）
    func requestDelete(_ id: String) {
        pendingDelete = row(id)
    }

    /// 確認の「キャンセル」。何も送らない
    func cancelDelete() { pendingDelete = nil }

    /// 確認の「削除」。消せたら true（画面は一覧へ戻る）。
    /// **押した時点の ID を受け取る**（確認の窓は押すと閉じて `pendingDelete` が先に空になるので、そこからは読まない）
    @discardableResult
    func confirmDelete(_ id: String) async -> Bool {
        pendingDelete = nil
        return await deletePhoto(id)
    }

    /// 失敗のあとの「もう一度」（削除は確認を済ませた後なので、そのまま送る）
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
        defer { busy.remove(id); loadToken += 1 }
        failure = nil
        do {
            let page = try await service.delete(id)
            mutate { $0.remove(id) }
            notice = Notice(text: page.notice(L("削除しました", "Deleted")))
            successTick += 1
            return true
        } catch is CancellationError {
            return false
        } catch {
            report(id, .delete, error)
            return false
        }
    }

    // MARK: - 共通

    /// 押した瞬間に画面を替え（楽観的な更新）、送る。失敗したらその行だけ元に戻して「もう一度」を出す
    private func perform(_ id: String, _ action: Failure.Action,
                         call: () async throws -> AdminStaticPage,
                         apply: (inout AdminPhotoBook) -> Void,
                         done: (AdminStaticPage) -> String) async {
        guard !busy.contains(id), let before = row(id) else { return }
        busy.insert(id)
        loadToken += 1   // 走っている読み込みの答えは古くなる
        defer { busy.remove(id); loadToken += 1 }
        failure = nil
        mutate(apply)
        do {
            let page = try await call()
            notice = Notice(text: done(page))
            successTick += 1
        } catch is CancellationError {
            mutate { $0.update(id) { $0 = before } }
        } catch {
            mutate { $0.update(id) { $0 = before } }
            report(id, action, error)
        }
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
            notice = Notice(text: L("この写真はもうありません", "This photo no longer exists"))
        } else {
            failure = Failure(id: id, action: action, message: AdminAccess.failureMessage(error))
            failureTick += 1
        }
    }
}
