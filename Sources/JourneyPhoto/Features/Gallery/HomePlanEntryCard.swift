import SwiftUI

/// ホームの先頭の旅行プランの札のうち、日付のあるプランが無い日の札（2026-12-11 owner 承認・札 #875 の3）。
///
/// 形は今週のお題の札（`WeeklyThemeCard`）と同じ: 地 #0E0E0F・白 8% の縁・角 16・眉は真鍮＋消える線・題は明朝・
/// 説明は text-2 の 12。ボタンは写真のある画面の主ボタン＝白（お題の「参加する」と同じ見た目 36）。
/// 題とボタンを1行に並べると「行きたい場所 6か所」が切れるので、ボタンは説明の下の行に置く（案の模型と同じ縦の並び）。
/// **札全体が1つのボタン**（押す回数 1）。読み上げも1つ
struct HomePlanEntryCard: View {

    let entry: HomeTopCard.PlanEntry
    /// ホームの上段で横にめくる並びの中か（`HomeTopCardView`）。並びの中では外の余白を持たず、高さいっぱいに伸びる
    var inCarousel = false
    let action: () -> Void

    var body: some View {
        Group {
            if let face = HomePlanEntryText.face(entry) {
                Button(action: action) {
                    content(face).viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(HomePlanEntryText.spoken(entry))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("home.planEntry")
            } else {
                skeleton.viewTypeBoundary()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(HomePlanEntryText.spoken(entry))
                    .accessibilityIdentifier("home.planEntry.loading")
            }
        }
    }

    private func content(_ face: (title: String, line: String, action: String)) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            JPEyebrowLine(HomePlanEntryText.eyebrow, spoken: HomePlanEntryText.eyebrowSpoken)
            Text(face.title)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.text)
                .lineLimit(1)
            Text(face.line)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .lineLimit(1)
            HStack(spacing: JPSpace.xxs) {
                Text(face.action)
                Image(systemName: "arrow.right")
                    .font(.caption.weight(.bold))
            }
            .viewTypeBoundary()
            .jpCapsuleFace(font: JPOutlineSize.inline.font, text: WebTheme.accentText,
                           fill: JPPillStyle.main(onPhoto: true).fill, border: Color.clear, fullWidth: false,
                           minHeight: JPOutlineSize.inline.height, textInset: WeeklyThemeCard.joinInset)
            .fixedSize()
            .padding(.top, JPSpace.xxs)
        }
        .viewTypeBoundary()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardFrame(inCarousel: inCarousel)
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.l))
    }

    /// 骨組み（眉・題・説明・ボタンの4本）。読み終えた札と同じ背にして、読み終えても下が動かないようにする
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            bone(width: 90, height: 11)
            bone(width: 170, height: 22).padding(.top, JPSpace.xxs)
            bone(width: 200, height: 12).padding(.top, JPSpace.xxs)
            bone(width: 150, height: JPOutlineSize.inline.height, radius: JPOutlineSize.inline.height / 2)
                .padding(.top, JPSpace.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardFrame(inCarousel: inCarousel)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomePlanEntryCard
        typealias D = ViewTypeDepth
        return [
            ("HomePlanEntryCard.body", V.Body.self),
            ("HomePlanEntryCard.content", D.type { (v: V, s: String) in v.content((title: s, line: s, action: s)) }),
            ("HomePlanEntryCard.skeleton", D.type { (v: V) in v.skeleton }),
        ]
    }

    private func bone(width: CGFloat, height: CGFloat, radius: CGFloat = JPRadius.xs) -> some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(WebTheme.surface4)
            .frame(width: width, height: height)
    }
}

private extension View {
    /// 今週のお題の札と同じ余白・背・地・角（`WeeklyThemeCard.body` の後ろ半分）
    func cardFrame(inCarousel: Bool) -> some View {
        self
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, JPSpace.s)
            .frame(maxWidth: .infinity, minHeight: HomeTopCardView.cardHeight,
                   maxHeight: inCarousel ? CGFloat.infinity : nil, alignment: .topLeading)
            .jpCardFace()
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
            .padding(.horizontal, inCarousel ? 0 : JPSpace.gutter)
    }
}
