import SwiftUI

// MARK: - 写真の無い観光スポットへの誘いの札（2026-11-29・集客の計画の案3・`FirstPhotoInvite`）

extension View {
    /// 誘いの札の右上の「⋯」（「この観光スポットは出さない」）と、右下の「載せる」。友達の行きたい場所の札
    /// （`friendWishActions`）と同じ形——どちらも札のボタンの**外**に重ねる（中に入れると、押した所でどちらが動くかが決まらない）。
    /// 写真を読めなかった（iCloud から落とせなかった）ときは、札の3行目で知らせて札は残す（`HomeTopCardView.openInvite`）
    func firstPhotoInviteActions(inCarousel: Bool, preparing: Bool,
                                 post: @escaping () -> Void, mute: @escaping () -> Void) -> some View {
        self
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button(FirstPhotoInvite.muteTitle, action: mute)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text2)
                        .padding(.trailing, JPSpace.s)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L("この札のメニュー", "Card menu"))
                .accessibilityIdentifier("home.firstPhoto.menu")
                .padding(.trailing, inCarousel ? 0 : JPSpace.gutter)
            }
            .overlay(alignment: .bottomTrailing) {
                Button(action: post) {
                    // 行の中の小ボタン（見た目 36・当たり 44・線 白 14%）。札は黒地なので白の字。読んでいる間は丸
                    Group {
                        if preparing {
                            ProgressView().tint(WebTheme.text)
                        } else {
                            Text(FirstPhotoInvite.postLabel)
                        }
                    }
                    .jpOutlineButton(.inline)
                }
                .buttonStyle(.plain)
                .disabled(preparing)
                .accessibilityHint(FirstPhotoInvite.hint)
                .accessibilityIdentifier("home.firstPhoto.post")
                .padding(.trailing, (inCarousel ? 0 : JPSpace.gutter) + JPSpace.xs)
            }
    }
}
