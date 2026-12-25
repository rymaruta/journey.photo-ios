import SwiftUI

/// **送った旅行プランの札**（2026-12-25・札 #877。1対1の会話の「＋」から送ったプラン）。
///
/// 写真の札（`DMPhotoCard`）と同じ置き方（自分の通は右・相手の通は左・上に 2pt の間）で、形は観光スポットの札
/// （`DMSpotCard`）に合わせる: 地は surface-1（`WebTheme.card`）・角 16・白 8% の細い縁・幅 240。
/// 並び: 左に旗の印（surface-4 の地に真鍮・56 角 10。トレイの旅行プランの行と同じ）→ 真鍮の眉「旅行プラン」→
/// 明朝 18 の題（2行まで）→ 日付の行（13）→ か所の行（12）→ 右端に「›」。**札ぜんたいが押せる**（押すとプランの画面）。
/// 出すのは題・期間・か所の数だけ（場所の名前などプランの中身は載せない）。
///
/// 見られない（消した・仲間でない・外された）は破線の枠と「このプランは見られなくなりました」（写真の「写真は表示できません」と同じ形）。
/// 札なし（`DMTripPlanCardState.none`）は何も出さない（文字の1通のまま出す）
struct DMTripPlanCard: View {
    let state: DMTripPlanCardState
    let mine: Bool
    /// 押せるか。送っている最中・送れなかった自分の1通は押せない（`DMOutgoingRow`）
    var enabled = true
    /// プランを開いている最中（二度押しで重ねない）
    var opening = false
    let onOpen: (DMTripPlanQuote) -> Void

    static let width: CGFloat = 240
    /// 左の旗の印（トレイの行の写真と同じ 56・角 10）
    static let thumb: CGFloat = DMLook.attachThumb

    var body: some View {
        switch state {
        case .none:
            EmptyView()
        case .live(let quote):
            placed { live(quote) }
        case .gone:
            placed { DMGoneCard(text: DMTripPlanText.goneText, systemImage: "flag", identifier: "dm.tripPlanCard.gone") }
        }
    }

    private func placed<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .padding(.top, JPSpace.xxs)
    }

    private func live(_ quote: DMTripPlanQuote) -> some View {
        Button { onOpen(quote) } label: {
            HStack(alignment: .center, spacing: JPSpace.s) {
                Image(systemName: "flag")
                    .font(.title3)
                    .foregroundStyle(WebTheme.accent)
                    .frame(width: Self.thumb, height: Self.thumb)
                    .background(WebTheme.surface4, in: RoundedRectangle(cornerRadius: JPRadius.s))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(eyebrow: DMTripPlanText.eyebrow)
                        .jpEyebrow()
                        .foregroundStyle(WebTheme.accent)
                    Text(quote.title ?? "")
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(DMTripPlanText.periodLine(quote))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(2)
                    if let places = DMTripPlanText.placesLine(quote) {
                        Text(places)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // プランを探している間は「›」を小さな読み込みの印に替える（押せないのは今のまま）
                Group {
                    if opening {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(JPFont.caption.weight(.semibold))
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(JPSpace.s)
            .frame(width: Self.width, alignment: .leading)
            .frame(minHeight: WebTheme.minTapTarget)
            .background(WebTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.l).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.l))
            .opacity(opening ? 0.6 : 1)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || opening)
        .accessibilityLabel(DMTripPlanText.spoken(quote, mine: mine))
        .accessibilityHint(DMTripPlanText.openHint)
        .accessibilityIdentifier("dm.tripPlanCard.live")
    }
}
