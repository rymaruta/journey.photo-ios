import SwiftUI
import UIKit
#if canImport(SafariServices)
import SafariServices
#endif

/// 使い方（Web の `/help`）。目次の入口は **設定 → ヘルプと規約 → 使い方 の1か所だけ**（`HelpEntryTests` が見張る）。
/// 長い説明を縮めた画面に限り、その機能の頁を「くわしく ›」（`MoreInfoLink`）から開く。
///
/// **アプリの中の Safari（`SFSafariViewController`）で開く。** 読み終えたら「閉じる」で設定に戻れる
enum HelpLink {
    static var url: URL { AppConfig.siteBaseURL.appendingPathComponent("help") }
    /// 機能ごとの頁（Web の `/help/<slug>`・`lib/data/helpPages.ts` の slug）。画面の「くわしく ›」から開く（`MoreInfoLink`）
    static func url(page: String) -> URL { url.appendingPathComponent(page) }
    static var title: String { L("使い方", "How to use") }
    /// 言い切る形に
    static var detail: String { L("機能ごとに、絵で短く説明します", "Short guides with pictures") }
}

/// アプリの中の Safari の窓。「閉じる」で呼び手の `fullScreenCover` を閉じる。
/// Linux の模型（Shims）には SafariServices が無いので、中身だけを分ける（型は1つ）
struct InAppSafariView: View {
    let url: URL

    var body: some View {
        #if canImport(SafariServices)
        SafariController(url: url)
        #else
        EmptyView()
        #endif
    }
}

#if canImport(SafariServices)
private struct SafariController: UIViewControllerRepresentable {

    let url: URL

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        // 帯は黒、押せる字は真鍮（黒い地の上だけ・板 DesignSystem）
        controller.preferredBarTintColor = .black
        controller.preferredControlTintColor = UIColor(WebTheme.accent)
        controller.dismissButtonStyle = .close
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(dismiss: { dismiss() })
    }

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        private let dismiss: () -> Void

        init(dismiss: @escaping () -> Void) {
            self.dismiss = dismiss
        }

        func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            dismiss()
        }
    }
}
#endif
