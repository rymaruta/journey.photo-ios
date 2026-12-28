import SwiftUI

// 選んだ写真を読んでいる間の部品（投稿の画面とストーリーを作る画面で同じ物）。言葉は `UploadSubmitBar`

/// 「写真を読み込んでいます（2/5）」の1行
struct PhotoLoadingRow: View {
    let progress: UploadViewModel.LoadProgress?
    let fromCloud: Bool
    /// 写真の上に重ねるか（字を白にする）
    var onPhoto = false

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().tint(WebTheme.foreground)
            Text(UploadSubmitBar.loadingText(progress: progress, fromCloud: fromCloud))
                .font(JPFont.footnote)
                .foregroundStyle(onPhoto ? .white : WebTheme.text2)
        }
    }
}

/// 「残りの読み込みをやめる」。写真の上や、写真が透けるぼかしの上にも置くので、真鍮にせず線の丸ボタン
struct StopLoadingButton: View {
    /// 読み上げの補足（読めた写真があるときだけ）
    let hint: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(UploadSubmitBar.stopLoadingTitle).jpPillButton(.outline)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
        .accessibilityIdentifier(identifier)
    }
}
