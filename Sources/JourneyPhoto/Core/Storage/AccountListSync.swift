import Foundation

/// 端末に控えを持つ一覧（ブロック・保存・いいね・行きたい場所）を、サーバーに合わせる係。
///
/// **起動・ログインの直後と、裏から戻ったとき（前の同期から30分以上）の両方がここを通る。** 前は起動の1回だけで、
/// アプリを開いたまま使い続けると、Web や別の端末でブロックした相手がこの端末では見え続けた。
///
/// - **ブロックを最初に**合わせる（ブロックした相手が見える窓をいちばん短くする・審査 1.2）
/// - **1本ずつ順に**取る（本番の Lambda は同時に10本しか走れない）
/// - 押した分を一覧で消さないのは控えの側の印（`LocalEdits`）。取りに行く前に `marks` で取る
@MainActor
final class AccountListSync {

    /// 裏から戻ったときに取り直す間
    nonisolated static let interval: TimeInterval = 30 * 60
    /// 使っている途中の同期で「まだサーバーに書かれていないかもしれない」と見る間（`LocalEdits.mark(keepingSince:)`）
    nonisolated static let recentEdits: TimeInterval = 60

    /// 合わせる控え
    struct Stores {
        let hidden: ModerationStore
        let saved: SavedPhotosStore
        let favorites: FavoritesStore
        let wishlist: WishlistStore
    }

    /// 取りに行く前の印
    struct Marks {
        let blocks: ModerationStore.BlockFetch
        let saves: LocalEdits.Mark
        let likes: LocalEdits.Mark
        let wishes: LocalEdits.Mark
    }

    /// サーバーの口
    struct Server {
        let blocks: () async throws -> [String]
        let saves: () async throws -> [String]
        let likes: () async throws -> [String]
        /// 行きたい場所は端末にしか無い分も送る（`WishlistSync.sync`）。一覧を取れたら true
        let wishes: (LocalEdits.Mark) async -> Bool
    }

    /// **最初の await の前に呼ぶ。** 使っている途中の同期では `keepingSince` に少し前の時刻を渡す
    static func marks(of stores: Stores, keepingSince since: Date? = nil) -> Marks {
        Marks(blocks: stores.hidden.beginBlockFetch(keepingSince: since),
              saves: stores.saved.syncMark(keepingSince: since),
              likes: stores.favorites.syncMark(keepingSince: since),
              wishes: stores.wishlist.syncMark(keepingSince: since))
    }

    /// 全部取れた最後の同期（誰の・始めた時刻）
    private var last: (owner: String, at: Date)?
    private var running = 0

    /// 裏から戻ったこの人の控えを取り直すか。同期の最中は始めない。**前の同期が途中で落ちていたら待たずに取り直す**
    func isDue(owner: String, now: Date = Date()) -> Bool {
        guard running == 0 else { return false }
        guard let last, last.owner == owner else { return true }
        return now.timeIntervalSince(last.at) >= Self.interval
    }

    /// 順に合わせる。**取れた一覧だけ入れ替える**（取れなかった回に空で上書きしない）
    ///
    /// - Parameters:
    ///   - isCurrent: いまもその人がログインしているか。**待つたびに見る**（返ってくる間に人が替わったら書かない）
    ///   - blocksApplied: ブロックを入れ替えた（公開一覧の側へ「見せない」を渡す）
    ///   - beforeWishes: 行きたい場所の前に**必ず1回**呼ぶ（起動ではここで少し待つ）。false なら続けない
    func run(owner: String, marks: Marks, stores: Stores, server: Server, now: Date = Date(),
             isCurrent: () -> Bool, blocksApplied: () async -> Void,
             beforeWishes: () async -> Bool = { true }) async {
        running += 1
        defer { running -= 1 }
        var complete = true

        func fetch(_ load: () async throws -> [String]) async -> [String]? {
            guard !Task.isCancelled, isCurrent() else { complete = false; return nil }
            let ids = try? await load()
            // **いまのログインとも照らす。** 控えはまだ前の人を指していることがある
            // （退会で控えを消した直後、取り消される前に続きが戻る回）
            guard let ids, !Task.isCancelled, isCurrent() else { complete = false; return nil }
            return ids
        }

        if let ids = await fetch(server.blocks) {
            stores.hidden.replaceBlocked(with: ids, for: owner, fetch: marks.blocks)
            await blocksApplied()
        }
        if let ids = await fetch(server.saves) {
            stores.saved.replace(with: ids, for: owner, since: marks.saves)
        }
        // **足すのではなく入れ替える。** 保存といいねが同じ入れ物を使っていた頃の端末に、
        // 保存しただけの写真の id が残っている（足すだけだと出続ける）
        if let ids = await fetch(server.likes) {
            stores.favorites.replace(with: ids, for: owner, since: marks.likes)
        }
        guard await beforeWishes(), !Task.isCancelled, isCurrent() else { return }
        guard await server.wishes(marks.wishes), complete, isCurrent() else { return }
        last = (owner, now)
    }
}
