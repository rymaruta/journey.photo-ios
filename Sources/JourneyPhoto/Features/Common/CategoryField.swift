import SwiftUI

/// カテゴリを選ぶ欄。投稿（`UploadView`）と編集（`EditPhotoView`）で使う。
///
/// **一覧に無い語のための入力も残す。** Web 側（`app/user/upload/page.tsx`）も
/// 「カテゴリ（一覧に無い語はここに）」を併せて置いている。選択肢に無い主題を
/// 撮る人を、チップの7つに閉じ込めない。
struct CategoryField: View {

    @Binding var category: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("カテゴリ", "Category"))
                .font(.caption)
                .foregroundStyle(WebTheme.text2)
            FlowLayout(spacing: FormChip.spacing, lineSpacing: FormChip.lineSpacing) {
                ForEach(CategoryChoices.all, id: \.self) { choice in
                    chip(choice)
                }
            }
            JPTextField(L("カテゴリ（一覧に無い語はここに）", "Category (something else)"), text: $category)
                .textInputAutocapitalization(.never)
                .font(.callout)
        }
    }

    private func chip(_ choice: String) -> some View {
        let chosen = CategoryChoices.isChosen(current: category, choice: choice)
        return Button {
            category = CategoryChoices.toggle(current: category, choice: choice)
        } label: {
            FormChipLabel(title: choice, chosen: chosen)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(chosen ? WebTheme.accent : WebTheme.muted)
                // 見た目 32・当たり 44（`FormChip`・タグの札と同じ形）
                .formChipFace(chosen: chosen)
        }
        .buttonStyle(.borderless)
        // **押せる状態を読み上げに載せる。** 見た目の色だけだと、
        // VoiceOver では選んだかどうかが分からない
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
