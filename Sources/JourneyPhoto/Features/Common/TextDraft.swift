import SwiftUI

/// 打ちかけの文の箱（2026-12-13・軽量化）。**画面は箱を見張らずに持ち（`@State`）、欄の部品だけが `@ObservedObject` で見張る。**
/// 文を画面の `@State var draft: String` に持つと、1字打つたびに（変換の途中の字も）画面全体を描き直していた。
/// 使う所: 「AI に頼む」の下の欄、1対1とグループの会話の欄（写真詳細のコメントは同じ形の `CommentDraft`）。
/// `onEdit` は文が変わったときに1回呼ぶ（画面を描き直さずに、覚える・失敗の知らせを消すなどをする）
@MainActor
final class TextDraft: ObservableObject {
    @Published var text = "" {
        didSet { if text != oldValue { onEdit?(text) } }
    }
    var onEdit: ((String) -> Void)?
}

/// 打ちかけの文で中身が変わる小さな部品（文を見るのはこの部品だけで、画面全体は描き直さない）
struct TextDraftReader<Content: View>: View {
    @ObservedObject var draft: TextDraft
    @ViewBuilder let content: (String) -> Content

    var body: some View { content(draft.text) }
}
