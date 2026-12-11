import SwiftUI

/// フォローの札の見た目（行の中の小ボタン）。写真の詳細の作者の行と、ホームの「おすすめの人」で同じ形。
///
/// 2026-12-11 判断（owner の答え・CLAUDE.md「画面ごとに見た目を割らない」）: **形は人の頁の見出しのボタン
/// （`ProfileFollowButtonLabel`）にそろえた。** まだなら白 94% の塗りに墨の字、フォロー中は透明の地に白 14% の線
/// （`WebTheme.line`）と白の字。前はフォロー中が白 12% の灰の塗りで、人の頁・フォロー一覧（線）と割れていた。
/// 高さだけは板の「行の中の小ボタン」: **見た目 36・13pt Semibold・当たり 44**（人の頁の 40 は見出しのボタンの決まり）。
///
/// `confirmsUnfollow`: 押すと外す確認が出る所（写真の詳細）では、フォロー中の右に下向きの印（人の頁と同じ手がかり）。
/// 押すとすぐ外れる所（ホームのおすすめ）では出さない。押したときの動きと文言は呼ぶ側が持つ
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
