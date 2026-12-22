import SwiftUI

/// 映像の左上の小さな札「2年前のここ」（模型 Trv5New・2026-12-22）。前に近くで撮った自分の写真の小さい絵と日付。
///
/// 押すとその写真が薄く重なり、もう一度押すと隠れる。何枚かあれば横に払って選ぶ（下の点が枚数）。
/// 候補が無ければ何も描かない。写真の上なので字は白（真鍮は使わない）
struct AgainPhotoBadge: View {

    @ObservedObject var model: AgainPhotoModel
    /// 札の写真を、いま映像に重ねて見せているか
    let shown: Bool
    let onTap: () -> Void
    /// 送る先の番号
    let onMove: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let thumb: CGFloat = 44

    var body: some View {
        ZStack(alignment: .leading) {
            if let candidate = model.current {
                // 上の余白は札と一緒に（札が無いときに、下の AE/AF ロックの札を動かさない）
                card(candidate).padding(.top, JPSpace.s).transition(.opacity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: model.current)
    }

    private func card(_ candidate: AgainShot.Candidate) -> some View {
        HStack(spacing: 10) {
            thumbnail(candidate)
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.title)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.foreground)
                Text(candidate.day)
                    .font(JPFont.caption.monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.85))
                if model.candidates.count > 1 { dots.padding(.top, 2) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .padding(.leading, 8)
        .padding(.trailing, 14)
        // 重ねている間は縁を明るくする（色だけでなく読み上げの値でも伝える）
        .jpGlass(in: RoundedRectangle(cornerRadius: JPRadius.l), border: shown ? 0.6 : 0.10)
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.l))
        .onTapGesture { onTap() }
        .gesture(DragGesture(minimumDistance: 12).onEnded { value in
            onMove(ComposeGuide.swiped(index: model.index, count: model.candidates.count,
                                       translationWidth: Double(value.translation.width),
                                       threshold: AgainShot.swipeThreshold))
        })
        .modifier(AgainBadgeSpeech(candidate: candidate, shown: shown, index: model.index,
                                   count: model.candidates.count, onTap: onTap, onMove: onMove))
    }

    private func thumbnail(_ candidate: AgainShot.Candidate) -> some View {
        LibraryShotImage(id: candidate.id, side: Self.thumb)
            .frame(width: Self.thumb, height: Self.thumb)
            .overlay {
                if model.loadingId == candidate.id {
                    ZStack {
                        Color.black.opacity(0.45)
                        ProgressView().tint(WebTheme.foreground)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
    }

    private var dots: some View {
        HStack(spacing: 5) {
            ForEach(Array(model.candidates.enumerated()), id: \.element.id) { offset, _ in
                Circle()
                    .fill(Color.white.opacity(offset == model.index ? 1 : 0.4))
                    .frame(width: 5, height: 5)
            }
        }
    }
}

/// 札の読み上げ（1つのボタンとして読む。何枚かあれば上下に払って送れる）
private struct AgainBadgeSpeech: ViewModifier {
    let candidate: AgainShot.Candidate
    let shown: Bool
    let index: Int
    let count: Int
    let onTap: () -> Void
    let onMove: (Int) -> Void

    func body(content: Content) -> some View {
        let spoken = content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AgainShot.spoken(candidate))
            .accessibilityValue(AgainShot.spokenValue(shown: shown, index: index, count: count))
            .accessibilityHint(shown ? L("重ねた写真を隠します", "Hides the overlaid photo")
                                     : L("この写真を薄く重ねます", "Overlays this photo"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
            .accessibilityIdentifier("composeGuide.again")
        if count > 1 {
            spoken.accessibilityAdjustableAction { direction in
                onMove(direction == .increment ? ComposeGuide.next(after: index, count: count)
                                               : ComposeGuide.previous(before: index, count: count))
            }
        } else {
            spoken
        }
    }
}
