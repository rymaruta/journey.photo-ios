import Foundation

/// 写真を見たことを1回だけ送る（`PhotoViews`）。画面は `recordsPhotoView` で呼ぶ。
///
/// 送れなくても何も出さない。控えに残さないので、次に開いたときにまた送る
@MainActor
final class PhotoViewRecorder {

    private let social: SocialService
    private let sent: SentPhotoViews
    private let wait: @Sendable (TimeInterval) async throws -> Void
    /// 圏外か（`JourneyPhotoApp` がつなぐ）。圏外では送らない
    var isOffline: () -> Bool = { false }
    /// 送っている最中の「人と写真」。詳細と大きく見る画面が同時に送らない
    private var sending: Set<String> = []

    init(social: SocialService, sent: SentPhotoViews = SentPhotoViews(),
         wait: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }) {
        self.social = social
        self.sent = sent
        self.wait = wait
    }

    /// 見始めたら呼ぶ（`viewerId` はログインしていなければ nil）。`watchSeconds` より前に離れたら（取り消されたら）送らない
    func watch(_ photo: Photo, viewerId: String?) async {
        let viewer = viewerId ?? SentPhotoViews.guest
        guard PhotoViews.counts(photo, viewerId: viewerId), !sent.contains(photo.id, for: viewer) else { return }
        do { try await wait(PhotoViews.watchSeconds) } catch { return }
        let key = "\(viewer)|\(photo.id)"
        guard !Task.isCancelled, !isOffline(), !sent.contains(photo.id, for: viewer),
              sending.insert(key).inserted else { return }
        // 送り始めたら、画面を離れても最後まで送る
        await Task { [social, sent] in
            do {
                try await social.recordView(photoId: photo.id, signedIn: viewerId != nil)
                sent.mark(photo.id, for: viewer)
            } catch {}
        }.value
        sending.remove(key)
    }
}
