import SwiftUI
import UIKit

/// 共有の画面（`UIActivityViewController`）。`ShareLink` はボタンでしか開けないので、
/// 投稿が終わった時点で自分から開くとき（`ThreadsShare`）に使う。閉じると呼び手の
/// `.sheet` が閉じる（共有した・やめた、のどちらでも）
struct ShareSheet: UIViewControllerRepresentable {

    /// 渡す画像（JPEG などのデータ）と、添える文
    let images: [Data]
    let text: String

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIActivityViewController {
        // **文はクリップボードにも置く。** 共有の画面から文を受け取らないアプリがある
        // （Instagram・Facebook は写真だけ入る）。そのときも貼り付ければ同じ文が載る。
        // **この端末だけ・10分で消える**（ほかの端末へ同期させない・ずっと残さない）。
        // コピーしたことは呼び手の画面の説明（「文はコピーされます」）で伝えている
        if !text.isEmpty {
            UIPasteboard.general.setItems([["public.utf8-plain-text": text]],
                                          options: [.localOnly: true,
                                                    .expirationDate: Date().addingTimeInterval(600)])
        }
        // **空の文は渡さない**（2026-11-12・確かめ役）。空の文字列も1つの項目として数えられ、
        // 受け取る側（メモ・メールなど）に空の本文が付く。絵だけを渡す画面（`TravelStorySheet`）がある
        var items: [Any] = images.compactMap { UIImage(data: $0) }
        if !text.isEmpty { items.append(text) }
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in dismiss() }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// ページのリンクだけを渡す共有の画面。読み上げの操作のように、`ShareLink` のボタンを押せない所で使う。
/// 🔴 受け取るのは URL だけ（画像を渡す口を作らない）。クリップボードには触らない
struct LinkShareSheet: UIViewControllerRepresentable {

    let url: URL

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in dismiss() }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
