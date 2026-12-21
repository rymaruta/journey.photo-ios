import SwiftUI

/// 自分のストーリーの写真の下の方（足元の上）に置く「投稿として残す」（2026-12-21 owner 承認・最高の案 43b）。
///
/// ストーリーは24時間で消える。いい写真がストーリーにだけ出て消えないように、撮影地とひとことが入った
/// 投稿の画面（`EditPhotoView` の `posting`）を開く。公開するかはその画面で本人が決める。
/// 出す条件は `StoryPhotoLink.offersPost`（動画・人の1本・もう残した1本・ハイライトには出さない）。
///
/// 形は「写真を見る」（`sharedPhotoButton`）と同じガラスの丸い札。**写真の上なので字と絵は白**（真鍮は写真の上で沈む）
struct StoryKeepPostButton: View {

    /// 残している最中（サーバーに写真を作ってもらっている間）。二度押しで2回送らない
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy {
                    ProgressView()
                        .tint(.white)
                        .controlSize(.small)
                } else {
                    // 写真に＋（板 43b の絵）
                    Image(systemName: "photo.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHidden(true)
                }
                Text(StoryPhotoLink.postButtonTitle)
                    .font(.subheadline.weight(.semibold))
            }
            .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: WebTheme.minTapTarget)
            .jpGlass(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        // 字の大きさに上限を置いた写真の上の字。長押しで大きく見せる（「写真を見る」と同じ）
        .accessibilityShowsLargeContentViewer()
        .accessibilityHint(L("撮影地とひとことが入った投稿の画面を開きます",
                             "Opens a post with the place and caption filled in"))
        .accessibilityIdentifier("story.viewer.keepPost")
    }
}
