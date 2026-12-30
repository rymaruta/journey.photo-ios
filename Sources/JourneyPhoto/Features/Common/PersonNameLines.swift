import SwiftUI

/// 人の一覧の行の名前: 1行目に表示名、2行目に「@ユーザー名」。
/// 既定は折り返す。ブロックした人だけ1行で切る（`lineLimit: 1`）。
/// **2行目は出せる行だけ**（`FollowUser.handle`）
struct PersonNameLines: View {
    let user: FollowUser
    var lineLimit: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(user.displayName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(lineLimit)
            if let handle = user.handle {
                Text(handle)
                    .font(.caption)
                    .foregroundStyle(WebTheme.faint)
                    .lineLimit(lineLimit)
            }
        }
    }
}
