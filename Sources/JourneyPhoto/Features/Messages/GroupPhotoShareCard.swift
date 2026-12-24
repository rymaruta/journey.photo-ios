import SwiftUI

/// グループの写真の格子の上の札「同じ日に撮ったあなたの写真が 24枚あります」（`GroupPhotoShare`・2026-12-22・板 Tz1New）。
/// 写真の無い黒い地の上なので、主ボタンは真鍮
struct GroupPhotoShareCard: View {

    let trip: LibraryTrip
    let step: GroupPhotoShareModel.Step
    /// 写真の一部だけを許可している（どこから見つけたかを添える）
    let limited: Bool
    let onChoose: () -> Void
    let onRetry: () -> Void
    let onClose: () -> Void

    private static let thumbSide: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text(eyebrow: GroupPhotoShare.eyebrow(trip))
                    .foregroundStyle(WebTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                OfferCloseButton(label: GroupPhotoShare.closeLabel, identifier: "group.share.close", action: onClose)
            }
            Text(GroupPhotoShare.line(trip))
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("group.share.line")
            thumbs
            if step == .failed {
                note(DevelopPhotos.unreadable, color: WebTheme.text2)
            } else if limited {
                note(DevelopTrips.cardDetail(limited: true), color: WebTheme.text3)
            }
            button
        }
        .offerCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("group.share")
    }

    private func note(_ text: String, color: Color) -> some View {
        Text(text)
            .font(JPFont.caption)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 写真4枚と「＋20」。狭い画面では、はみ出さずに小さくなる
    private var thumbs: some View {
        HStack(spacing: 6) {
            ForEach(GroupPhotoShare.thumbs(trip), id: \.self) { id in
                tile { LibraryShotImage(id: id, side: Self.thumbSide) }
            }
            if let more = GroupPhotoShare.more(trip) {
                tile {
                    WebTheme.surface4.overlay {
                        Text(more)
                            .font(JPFont.mono(13, relativeTo: .footnote))
                            .foregroundStyle(WebTheme.text2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 4)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 枚数は上の一行が読む
        .accessibilityHidden(true)
    }

    private func tile<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: Self.thumbSide)
            .overlay { content() }
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
    }

    private var button: some View {
        Button(action: step == .failed ? onRetry : onChoose) {
            HStack(spacing: 8) {
                if step == .loading { ProgressView().tint(WebTheme.accentText) }
                Text(title)
            }
            .jpPillButton(.accent)
        }
        .buttonStyle(.plain)
        .disabled(step == .loading)
        .accessibilityIdentifier("group.share.choose")
    }

    private var title: String {
        switch step {
        case .ready: return GroupPhotoShare.choose
        case .loading: return GroupPhotoShare.preparing
        case .failed: return Labels.Common.retry
        }
    }
}
