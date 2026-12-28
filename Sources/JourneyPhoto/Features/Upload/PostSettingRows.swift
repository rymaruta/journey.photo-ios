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

/// 公開範囲の1行。押すとメニューから選ぶ
struct PostVisibilityRow: View {

    let published: Bool
    let audience: Audience
    var audienceKnown = true
    let onChoose: (PostVisibilityChoice) -> Void

    var body: some View {
        let current = PostVisibilityChoice.current(published: published, audience: audience, audienceKnown: audienceKnown)
        Menu {
            ForEach(PostVisibilityChoice.all(audienceKnown: audienceKnown)) { choice in
                Button { onChoose(choice) } label: {
                    PostChoiceLabel(title: choice.label, selected: choice == current)
                }
            }
        } label: {
            JPRowLabel(title: L("公開範囲", "Visibility"), systemImage: current.systemImage, value: current.label)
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
    var body: some View {
        NavigationLink { CloseFriendsView() } label: {
            JPRowLabel(title: L("親しい友達を選ぶ", "Pick close friends"), systemImage: "star")
        }
        .buttonStyle(JPRowButtonStyle())
    }
}

/// カテゴリの1行。押すと選ぶ画面（`CategoryField`）へ進む
struct PostCategoryRow: View {

    @Binding var category: String
    /// 選ぶ画面を下へ払ったときの扱い。**進んだ先では、元の画面の「閉じる前の確かめ」が効かない**ので、
    /// 直した欄を黙って失う画面（写真の編集）は渡す。nil なら何も付けない（投稿は下書きに残る）
    var swipe: SheetSwipe? = nil

    var body: some View {
        NavigationLink {
            if let swipe {
                page.sheetSwipeGuard(swipe)
            } else {
                page
            }
        } label: {
            JPRowLabel(title: L("カテゴリ", "Category"), systemImage: "square.grid.2x2",
                       value: category.isEmpty ? L("選ぶ", "Choose") : category)
        }
        .buttonStyle(JPRowButtonStyle())
    }

    private var page: some View {
        ScrollView {
            CategoryField(category: $category).padding(16)
        }
        .webScreen()
        .navigationTitle(L("カテゴリ", "Category"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
