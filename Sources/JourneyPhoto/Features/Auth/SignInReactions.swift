import Foundation

/// ホームの写真と写真の全画面で、ログインしていない人が押したいいね・保存の続き（2026-12-22 判断）。
///
/// 写真の詳細は自分の画面で1枚の状態を読み終えてから続きを済ませる（`PhotoDetailView.runAfterSignIn`）。
/// ホームの札と全画面は1枚ずつの状態を読まないので、**ログインした人のいいね・保存の一覧を合わせ終えた所**
/// （`AccountListSync`・`JourneyPhotoApp`）で済ませる。札はログインのあとの読み直しで作り直されることがあるので、
/// 続きは画面の外のここに持つ（アプリを終えたら忘れる）。
///
/// 決まりは `SignInFollowUp` と同じ: 付けるだけで外さない・読み終わるまで待つ。
/// 続きは**ログインした人と組で**覚え、別の人の回には渡さない
@MainActor
final class SignInReactions {

    static let shared = SignInReactions()

    typealias Perform = @MainActor (_ followUp: SignInFollowUp, _ me: String) async -> Void

    private var waiting: (followUp: SignInFollowUp, me: String)?
    /// 一覧を合わせ終えた人と、続きの済ませ方
    private var ready: (me: String, perform: Perform)?

    /// ログインできた（`signInPrompt` の `onSignedIn`）
    @discardableResult
    func handOver(_ followUp: SignInFollowUp, me: String?) -> Task<Void, Never>? {
        guard let me else { return nil }
        waiting = (followUp, me)
        return runIfReady()
    }

    /// `me` のいいね・保存の一覧を合わせ終えた（取れなかった回も呼ぶ。送るのは「付ける」だけなので外れることは無い）
    @discardableResult
    func listsRead(for me: String, perform: @escaping Perform) -> Task<Void, Never>? {
        ready = (me, perform)
        // 前の人の続きは渡さない
        if waiting?.me != me { waiting = nil }
        return runIfReady()
    }

    /// ログアウトした。続きも「読み終えた」も捨てる（次に入った人は、その人の一覧を読み終えるまで待つ）
    func signedOut() {
        waiting = nil
        ready = nil
    }

    private func runIfReady() -> Task<Void, Never>? {
        guard let next = waiting, let ready, ready.me == next.me else { return nil }
        waiting = nil
        return Task { await ready.perform(next.followUp, next.me) }
    }

    // MARK: - 済ませる

    /// 続きを1つ済ませる。もう付いていれば何も送らない。消えた写真などで断られたら、先に灯した印を戻して知らせる
    static func perform(_ followUp: SignInFollowUp, me: String, favorites: FavoritesStore, savedPhotos: SavedPhotosStore,
                        likeCounts: LikeCountStore, toasts: ToastCenter,
                        like: (String) async throws -> SocialService.LikeResult,
                        save: (String) async throws -> Void) async {
        switch followUp {
        case .like(let photoId):
            guard step(followUp, photoId: photoId, me: me, owner: favorites.owner,
                       liked: favorites.contains(photoId)) == .run,
                  likeCounts.beginSending(photoId) else { return }
            defer { likeCounts.endSending(photoId) }
            favorites.set(photoId, favorite: true)
            await HomeLikeGate.send(photoId, wasLiked: false, owner: me, favorites: favorites,
                                    likeCounts: likeCounts, toasts: toasts) { try await like(photoId) }
        case .save(let photoId):
            guard step(followUp, photoId: photoId, me: me, owner: savedPhotos.owner,
                       saved: savedPhotos.contains(photoId)) == .run else { return }
            // ホームの札には保存の印が無いので、済んだことを知らせる
            if await sendSave(photoId, owner: me, store: savedPhotos, toasts: toasts, request: save) {
                toasts.show(PhotoLift.doneMessage(.save, faceName: nil))
            }
        case .follow:
            // フォローは押した画面が自分で済ませる（写真の詳細・人のページ）
            return
        }
    }

    private static func step(_ followUp: SignInFollowUp, photoId: String, me: String, owner: String?,
                             liked: Bool = false, saved: Bool = false) -> SignInFollowUp.Step {
        SignInFollowUp.step(followUp, me: me, currentPhotoId: photoId, reactionsReadyFor: owner,
                            liked: liked, saved: saved, ownerId: nil, isFollowing: nil, followLookupFailed: false)
    }

    /// 保存を送る。先に印を付け、届かなければ戻して知らせる（読み上げの「保存」と同じ道・`PhotoLiftOverlay`）
    @discardableResult
    static func sendSave(_ photoId: String, owner: String?, store: SavedPhotosStore, toasts: ToastCenter,
                         request: (String) async throws -> Void) async -> Bool {
        store.set(photoId, saved: true, for: owner)
        do {
            try await request(photoId)
            return true
        } catch {
            store.set(photoId, saved: false, for: owner)
            toasts.show((error as? LocalizedError)?.errorDescription ?? L("保存できませんでした", "Couldn't save"),
                        kind: .failure)
            return false
        }
    }
}
