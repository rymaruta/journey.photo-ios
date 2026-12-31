import SwiftUI

/// フォローの札の見た目（行の中の小ボタン）。写真の詳細の作者の行と、ホームの「おすすめの人」で同じ形。
/// 色は人の頁の見出しのボタン（`ProfileFollowButtonLabel`）と同じ。高さは見た目 36・当たり 44。
///
/// `confirmsUnfollow`: 押すと外す確認が出る所では、フォロー中の右に下向きの印。押したときの動きと文言は呼ぶ側が持つ
struct FollowPill: View {

    let title: String
    let isFollowing: Bool
    var confirmsUnfollow = false

    var body: some View {
        HStack(spacing: JPSpace.xxs + 1) {
            Text(title)
                .lineLimit(1)
            if isFollowing && confirmsUnfollow {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .font(JPOutlineSize.inline.font)
        .foregroundStyle(isFollowing ? WebTheme.foreground : WebTheme.accentText)
        .padding(.horizontal, 14)
        .frame(minWidth: WebTheme.minTapTarget, minHeight: JPOutlineSize.inline.height)
        .background(isFollowing ? Color.clear : WebTheme.accentBackground, in: Capsule())
        .overlay(Capsule().strokeBorder(isFollowing ? WebTheme.line : Color.clear, lineWidth: JPStroke.hairline))
        .padding(.vertical, JPOutlineSize.inline.tapSlack)
        .contentShape(Rectangle())
    }
}
