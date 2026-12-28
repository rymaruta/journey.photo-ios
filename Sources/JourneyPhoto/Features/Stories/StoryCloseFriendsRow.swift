import SwiftUI

/// 親しい友達の人数を読む係（作る画面が持ち、「誰に見せる？」のシートと「載せる」の両方が見る）
@MainActor
final class StoryCloseFriendsModel: ObservableObject {

    @Published private(set) var count: StoryCloseFriendsCount = .checking
    /// 後から始めた読み込みが勝つ（古い答えで新しい人数を上書きしない）
    private var round = 0

    /// 誰の人数か。人が替わったら、前の人の人数を出さない
    private var owner: String?

    /// - Parameter clearing: 前の人数を消してから読む（選び直して戻った・「もう一度」）。
    ///   ふだんは前の人数を出したまま読み直す（開くたびに行がちらつかない）
    func load(for userId: String?, clearing: Bool = false, fetch: () async throws -> [String]) async {
        round += 1
        let mine = round
        if clearing || count == .failed || owner != userId { count = .checking }
        owner = userId
        do {
            let ids = try await fetch()
            guard mine == round else { return }
            count = .known(Set(ids).count)
        } catch {
            // 画面を閉じて取り消した回は「読めなかった」にしない（次に開いたとき読み直す）
            guard mine == round, !Task.isCancelled else { return }
            count = .failed
        }
    }
}

/// 「親しい友達」を選んだときに下に出る行。人数と「変更」。0人なら選んでもらい、読めなければ「—」と「もう一度」。
/// どの状態でも字は2段のまま（読み終えたときに行の高さが変わらない）
struct StoryCloseFriendsRow: View {

    let count: StoryCloseFriendsCount
    let onRetry: () -> Void
    let onEdit: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // 大きな文字: ボタンを字の下へ
                VStack(alignment: .leading, spacing: 4) {
                    summary
                    buttons
                }
            } else {
                HStack(spacing: 12) {
                    summary
                    buttons
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: JPRowStyle.rowMinHeight, alignment: .leading)
    }

    private var summary: some View {
        HStack(spacing: 12) {
            CloseFriendMark()
                .accessibilityHidden(true)
            JPRowText(title: count.title, detail: count.detail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("story.audience.count")
    }

    private var buttons: some View {
        HStack(spacing: 4) {
            if count == .failed {
                button(L("もう一度", "Try again"), action: onRetry)
                    .accessibilityHint(L("親しい友達の人数を読み直します", "Loads the number of close friends again"))
                    .accessibilityIdentifier("story.audience.retry")
            }
            button(count.editTitle, action: onEdit)
                .accessibilityHint(L("親しい友達を選ぶ画面を開きます", "Opens the close friends list"))
                .accessibilityIdentifier("story.audience.edit")
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // 黒い札の上なので真鍮
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WebTheme.accent)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 6)
                .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 見る画面の「★ 親しい友達」（自分の1本と、親しい友達として見る人の両方）。
/// 写真の上なので白（真鍮は黒い地の上だけ）。色だけにせず、★ と字で言う
struct StoryCloseFriendsMark: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .accessibilityHidden(true)
            Text(StoryAudience.closeFriends.label)
                .lineLimit(1)
        }
        .font(JPFont.caption)
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("story.viewer.closeFriends")
    }
}
