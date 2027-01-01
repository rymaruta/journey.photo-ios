import SwiftUI

/// 自分の写真の下の「目の印 128人が閲覧」（`PhotoViews`）。いいねとコメントの段のすぐ下に置く。
///
/// 押せないので、上の段の白い印とは分けて、小さい灰色の字にする。
/// **場所は先に取り、読めないときも詰めない**（読み終えたときに題が上下に動かない）
struct PhotoViewCountLine: View {
    let photoId: String

    @EnvironmentObject private var environment: AppEnvironment
    /// どの写真で読んだ数か（隣へ送った直後に、前の写真の数を出さない）
    @State private var loaded: (photoId: String, count: Int)?

    private var count: Int? { loaded?.photoId == photoId ? loaded?.count : nil }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "eye")
                .font(.footnote)
            Text(PhotoViews.label(count ?? 0))
                .font(JPFont.footnote)
        }
        .foregroundStyle(WebTheme.text3)
        .opacity(count == nil ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PhotoViews.label(count ?? 0))
        .accessibilityIdentifier("photo.viewCount")
        .accessibilityHidden(count == nil)
        // 上の段は当たり 44 で、印の下に余白がある。段の間の 8 を詰める
        .padding(.top, -JPSpace.xs)
        .task(id: photoId) {
            guard loaded?.photoId != photoId,
                  let read = await environment.social.viewCount(photoId: photoId), !Task.isCancelled else { return }
            loaded = (photoId, read)
        }
    }
}

/// 見えている間、その写真を見たことを数える（`PhotoViewRecorder`）。写真か人が替わったら数え直す
private struct PhotoViewRecording: ViewModifier {
    let photo: Photo

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore

    func body(content: Content) -> some View {
        content.task(id: "\(auth.state)|\(photo.id)") {
            // ログインしているか分かるまでは送らない（会員を、ログインしていない人としてもう1人数えない）
            guard !auth.isResolving, !auth.isSignedOutUncertain else { return }
            await environment.photoViews.watch(photo, viewerId: auth.userId)
        }
    }
}

extension View {
    func recordsPhotoView(_ photo: Photo) -> some View { modifier(PhotoViewRecording(photo: photo)) }
}
