import SwiftUI
import PhotosUI

/// プロフィールの編集で、上の見本のカバーを押したときに下から出るシート（2026-12-15 判断）。
///
/// 前はカバーの候補（`CoverPickRow`）が編集画面の上にいつも並び、帯の上にも「ほかの写真から」「位置を調整」の
/// ガラスの札が2つ乗っていた。変えるのはたまにだけなのに、開くたびに画面の上半分を使い、名前や紹介文が下へ押されていた
/// （owner「編集ボタン押した後の画面もっとシンプルかつわかりやすく」）。
/// 選び方はここに1つにまとめた。押す回数は 1 → 2（見本の帯を押す → 写真を選ぶ）。
///
/// 選んだら閉じ、閉じ終わってから編集の側が位置を合わせる画面を開く（`ProfileEditView` の `.sheet(onDismiss:)`）。
/// シートが閉じる途中に全画面の画面を重ねると、出ないことがあるため
struct CoverPickSheet: View {

    /// シートで選んだこと。閉じたあとに編集の側が行う
    enum Choice {
        /// 自分の投稿から（取り直して位置を合わせる）
        case photo(Photo)
        /// 端末の写真から
        case device(PhotosPickerItem)
        /// この編集で選んだ写真の位置を合わせ直す
        case adjust
    }

    let photos: DMAttach.Load<Photo>
    /// 写真を読めなかったときの「もう一度」
    let onRetry: () -> Void
    @Binding var sort: CoverCandidates.Sort
    let selectedId: String?
    /// この編集の間に選んだ写真があるか（あれば「位置を調整」を出す）
    let canAdjust: Bool
    let onChoose: (Choice) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.tabMovesReachable) private var tabMovesReachable
    @State private var deviceItem: PhotosPickerItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.l) {
                CoverPickRow(photos: photos, onRetry: onRetry, sort: $sort, selectedId: selectedId, disabled: false,
                             onPick: { choose(.photo($0)) },
                             onPost: TabRouter.shared.postAction(reachable: tabMovesReachable) { dismiss() })
                VStack(spacing: 0) {
                    PhotosPicker(selection: $deviceItem, matching: .images) {
                        CoverSheetRow(title: L("端末の写真から選ぶ", "Choose from your device"), systemImage: "photo.on.rectangle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profileEdit.coverDevice")
                    if canAdjust {
                        Button { choose(.adjust) } label: {
                            CoverSheetRow(title: L("位置を調整", "Adjust position"), systemImage: "crop")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("profileEdit.coverAdjust")
                    }
                }
                Text(L("選んだあと、帯に映す範囲を合わせられます。ほかの人に見えるのは「保存する」のあとです。",
                       "After choosing, you can set what shows in the band. Others see it after you save."))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.bottom, JPSpace.xl)
        }
        .background(WebTheme.sheet)
        .webScreen()
        .jpSheetHeader(L("カバー", "Cover"), closeIdentifier: "profileEdit.coverClose", background: WebTheme.sheet)
        .jpSheetDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: deviceItem) { _, item in
            guard let item else { return }
            choose(.device(item))
        }
        .accessibilityIdentifier("profileEdit.coverSheet")
    }

    private func choose(_ choice: Choice) {
        onChoose(choice)
        dismiss()
    }
}

/// シートの中の1行（左に真鍮の線の印・右に矢印）。
/// `PhotosPicker` の見出しはメインアクタの外で作られるので、形はこの型の body で組む（`jpGlass` などを閉包に書かない）
private struct CoverSheetRow: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: JPSpace.s) {
            Image(systemName: systemImage)
                .font(.system(size: 17))
                .foregroundStyle(WebTheme.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.35))
                .accessibilityHidden(true)
        }
        .frame(minHeight: JPHeight.row)
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .contentShape(Rectangle())
    }
}
