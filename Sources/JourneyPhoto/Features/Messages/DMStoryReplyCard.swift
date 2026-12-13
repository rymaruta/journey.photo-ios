import SwiftUI

/// ストーリーへの返信の引用札（2026-11-10・2026-11-11 案C）。2026-12-11（札 #875）に `DMConversationView` から分けた
/// （見た目と動きは変えていない）。押すとストーリーを開く（`onOpen` にストーリーの id）
struct DMStoryReplyCard: View {
    let message: DMMessage
    /// 札の見せ方に使う時刻（開いている間に期限が来たら会話の画面が進める）
    let now: Date
    let peerName: String
    /// ストーリーを開いている最中（二度押しで重ねない）
    let opening: Bool
    let onOpen: (String) -> Void

    /// ストーリーへの返信の引用札（画面案「会話」: 止め絵＋「[名前] さんのストーリー」＋「タップでストーリーを見る」、
    /// 終わっていれば破線の枠＋「ストーリーは終了しました」）。札の中身が分からない通（古い通・口が古い）は
    /// 枠だけ出し、「終了」とは言い切らない（`DMStoryCardState`）
    var body: some View {
        let state = DMStoryCardState.of(message, now: now)
        if let storyId = state.liveStoryId {
            Button { onOpen(storyId) } label: { storyCardFace(message, state: state) }
                .buttonStyle(.plain)
                .disabled(opening)
                .accessibilityHint(L("ストーリーを開きます", "Opens the story"))
                .accessibilityIdentifier("dm.storyCard.live")
        } else {
            storyCardFace(message, state: state)
        }
    }

    /// 2026-11-11 案C: 眉ラベル（黒地の上なので真鍮）の下に、写真を 104×138（角 14）で大きく。写真の上の名前は白。
    /// 終わった・分からないは破線の枠（終わったときだけ「ストーリーは終了しました」）
    private func storyCardFace(_ message: DMMessage, state: DMStoryCardState) -> some View {
        let owner = message.mine ? peerName : L("あなた", "You")
        return VStack(alignment: message.mine ? .trailing : .leading, spacing: 6) {
            Text(eyebrow: L("ストーリーへの返信", "STORY REPLY"))
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
            storyThumb(state, owner: owner)
                .frame(width: DMLook.storyThumbWidth,
                       height: state.liveStoryId != nil ? DMLook.storyThumbHeight : 72)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .frame(maxWidth: .infinity, alignment: message.mine ? .trailing : .leading)
        .padding(.top, JPSpace.xxs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DMText.storyCardSpoken(owner: owner, mine: message.mine, state: state))
    }

    /// 札の絵（見られる写真は止め絵＋下に持ち主の名前（白）・動画は再生の印・終わった／分からないは破線の枠）
    @ViewBuilder
    private func storyThumb(_ state: DMStoryCardState, owner: String) -> some View {
        switch state {
        case .live(_, let image, _):
            ZStack(alignment: .bottomLeading) {
                if let image {
                    // 原寸（1920px・縮めた版はサーバーに無い）を 104×138pt の札に。札の大きさまで縮めて読む（2026-12-13）
                    DownsampledRemoteImage(url: image, contentMode: .fill,
                                           assumedRatioLimit: StoryThumbnailSize.assumedRatioLimit,
                                           appearAnimation: .easeOut(duration: 0.15))
                } else {
                    WebTheme.surface4
                    Image(systemName: "play.fill")
                        .font(JPFont.headline)
                        .foregroundStyle(WebTheme.foreground)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                Text(owner)
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                    .padding(JPSpace.xs)
            }
        case .ended:
            RoundedRectangle(cornerRadius: JPRadius.m)
                .strokeBorder(WebTheme.outline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .overlay(
                    Text(DMText.storyEnded)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .multilineTextAlignment(.center)
                        .padding(6)
                        .accessibilityIdentifier("dm.storyCard.ended")
                )
        case .unknown, .none:
            RoundedRectangle(cornerRadius: JPRadius.m)
                .strokeBorder(WebTheme.outline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .overlay(Image(systemName: "circle.dashed").font(JPFont.footnote).foregroundStyle(WebTheme.text3))
        }
    }
}
