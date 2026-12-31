import SwiftUI

// 投稿（`UploadView` の「詳しい設定」）と写真の編集（`EditPhotoView`）で同じ設定の行
// （公開範囲、親しい友達を選ぶ、カテゴリ）。曲の行は `SongChoiceRow`。2026-12-28 に `UploadView` から出した

/// 公開範囲の行の選択肢（板: 全体・フォロワー・親しい友達・非公開の4択）
struct PostVisibilityChoice: Equatable, Identifiable {
    let published: Bool
    /// 選ぶ公開範囲。nil は「公開範囲は今のまま」（非公開と、知らない公開範囲の写真の「公開」）
    let audience: Audience?

    static let hidden = PostVisibilityChoice(published: false, audience: nil)

    var id: String { published ? "open.\(audience?.rawValue ?? "asIs")" : "hidden" }

    var label: String {
        guard published else { return L("非公開", "Private") }
        return audience?.label ?? L("公開", "Public")
    }

    var systemImage: String { published ? (audience?.systemImage ?? "globe") : "lock" }

    /// 並べる選択肢。**知らない公開範囲の写真（`audienceKnown` が false）では範囲を選ばせない**——
    /// サーバーが選択肢を増やした直後に、古いアプリが意図しない範囲へ広げてしまう。公開と非公開だけにする
    static func all(audienceKnown: Bool) -> [PostVisibilityChoice] {
        (audienceKnown ? Audience.allCases.map { PostVisibilityChoice(published: true, audience: $0) }
                       : [PostVisibilityChoice(published: true, audience: nil)]) + [hidden]
    }

    /// いま選んでいるもの
    static func current(published: Bool, audience: Audience, audienceKnown: Bool) -> PostVisibilityChoice {
        published ? PostVisibilityChoice(published: true, audience: audienceKnown ? audience : nil) : hidden
    }
}

/// 運営が非公開にした写真で、公開範囲の代わりに出す1行（2026-12-30）。押すと問い合わせのメール（設定の「問い合わせ」と同じ）
private struct HiddenByOperatorRow: View {
    var body: some View {
        if let contact = LegalConsent.contactURL {
            Link(destination: contact) { label(external: true) }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityHint(L("メールを開きます", "Opens email"))
        } else {
            label(external: false)
        }
    }

    private func label(external: Bool) -> some View {
        JPRowLabel(title: APIError.hiddenByAdminText(), systemImage: "lock",
                   detail: external ? L("メールで送ります", "Opens email") : nil, chevron: false, external: external)
    }
}

/// 公開範囲の1行。押すとメニューから選ぶ
struct PostVisibilityRow: View {

    let published: Bool
    let audience: Audience
    var audienceKnown = true
    var title = L("公開範囲", "Visibility")
    /// 運営が非公開にした写真（選ばせず、理由の1行に替える）
    var hiddenByOperator = false
    let onChoose: (PostVisibilityChoice) -> Void

    var body: some View {
        if hiddenByOperator { HiddenByOperatorRow() } else { menu }
    }

    private var menu: some View {
        let current = PostVisibilityChoice.current(published: published, audience: audience, audienceKnown: audienceKnown)
        return Menu {
            ForEach(PostVisibilityChoice.all(audienceKnown: audienceKnown)) { choice in
                Button { onChoose(choice) } label: {
                    PostChoiceLabel(title: choice.label, selected: choice == current)
                }
            }
        } label: {
            JPRowLabel(title: title, systemImage: current.systemImage, value: current.label)
        }
        .buttonStyle(JPRowButtonStyle())
    }
}

/// メニューの1項目（選んでいるものに印）
struct PostChoiceLabel: View {
    let title: String
    let selected: Bool

    var body: some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }
}

/// 公開範囲が「親しい友達」のときに出す、選びに行く行。**選ぶ先が空なら誰にも見えない**ので、口を公開範囲の下に置く
struct PostCloseFriendsRow: View {
    /// 選ぶ画面をシートで出す画面（写真の編集・`EditPhotoSheet`）が渡す。nil なら先の画面へ進む（投稿）
    var onOpen: (() -> Void)? = nil

    var body: some View {
        PostChoiceRow(onOpen: onOpen, title: L("親しい友達を選ぶ", "Pick close friends"), systemImage: "star") {
            CloseFriendsView()
        }
    }
}

/// カテゴリの1行。押すと選ぶ画面（`PostCategoryPage`）が開く
struct PostCategoryRow: View {

    @Binding var category: String
    /// `PostCloseFriendsRow.onOpen` と同じ
    var onOpen: (() -> Void)? = nil

    var body: some View {
        PostChoiceRow(onOpen: onOpen, title: L("カテゴリ", "Category"), systemImage: "square.grid.2x2",
                      value: category.isEmpty ? L("選ぶ", "Choose") : category) {
            PostCategoryPage(category: $category)
        }
    }
}

/// 選ぶ画面を開く行。`onOpen` があれば押したことだけを知らせ、無ければ先の画面へ進む
private struct PostChoiceRow<Page: View>: View {
    let onOpen: (() -> Void)?
    let title: String
    let systemImage: String
    var value: String? = nil
    @ViewBuilder let page: () -> Page

    var body: some View {
        if let onOpen {
            Button(action: onOpen) { label }
                .buttonStyle(JPRowButtonStyle())
        } else {
            NavigationLink { page() } label: { label }
                .buttonStyle(JPRowButtonStyle())
        }
    }

    private var label: some View { JPRowLabel(title: title, systemImage: systemImage, value: value) }
}

/// カテゴリを選ぶ画面
struct PostCategoryPage: View {
    @Binding var category: String

    var body: some View {
        ScrollView {
            CategoryField(category: $category).padding(16)
        }
        .webScreen()
        .navigationTitle(L("カテゴリ", "Category"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
