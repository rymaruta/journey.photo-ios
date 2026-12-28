import SwiftUI

/// ホームの先頭の旅行プランの札のうち、日付のあるプランが無い日の札（2026-12-11 owner 承認・札 #875 の3）。
///
/// 形は今週のお題の札（`WeeklyThemeCard`）と同じ: 地 #0E0E0F・白 8% の縁・角 16・眉は真鍮＋消える線・題は明朝・
/// 説明は text-2 の 12。ボタンは写真のある画面の主ボタン＝白（お題の「参加する」と同じ見た目 36）。
/// 2026-12-28 判断: ボタンは字の右に置き、背をほかの札（96）にそろえる（前は説明の下で 130 を超え、下の写真を押し下げていた）。
/// 説明は2行まで。字を大きくして右に並ばないときは、前と同じくボタンを下へ送る。
/// **札全体が1つのボタン**（押す回数 1）。読み上げも1つ
struct HomePlanEntryCard: View {

    let entry: HomeTopCard.PlanEntry
    /// ホームの上段で横にめくる並びの中か（`HomeTopCardView`）。並びの中では外の余白を持たず、高さいっぱいに伸びる
    var inCarousel = false
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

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
        Group {
            if stacks {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    texts(face).viewTypeBoundary()
                    button(face.action).viewTypeBoundary()
                }
            } else {
                HStack(spacing: JPSpace.xs) {
                    texts(face).viewTypeBoundary()
                    button(face.action).viewTypeBoundary()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardFrame(inCarousel: inCarousel)
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.l))
    }

    /// 眉、題、説明
    private func texts(_ face: (title: String, line: String, action: String)) -> some View {
        VStack(alignment: .leading, spacing: HomeTopCardView.lineSpacing) {
            JPEyebrowLine(HomePlanEntryText.eyebrow, spoken: HomePlanEntryText.eyebrowSpoken)
            Text(face.title)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(face.line)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func button(_ title: String) -> some View {
        Text(title)
            .jpCapsuleFace(font: JPOutlineSize.inline.font, text: WebTheme.accentText,
                           fill: JPPillStyle.main(onPhoto: true).fill, border: Color.clear, fullWidth: false,
                           minHeight: JPOutlineSize.inline.height, textInset: JPSpace.s)
            .fixedSize()
    }

    /// ボタンを字の下へ送るか（右に並べると題と説明が入らない字の大きさ）
    private var stacks: Bool { Self.stacks(typeSize) }

    nonisolated static func stacks(_ size: DynamicTypeSize) -> Bool { size > .xLarge }

    /// 骨組み（眉・題・説明・ボタン）。読み終えた札と同じ背にして、読み終えても下が動かないようにする
    private var skeleton: some View {
        Group {
            if stacks {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    textBones
                    buttonBone
                }
            } else {
                HStack(spacing: JPSpace.xs) {
                    textBones
                    Spacer(minLength: 0)
                    buttonBone
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardFrame(inCarousel: inCarousel)
    }

    private var textBones: some View {
        VStack(alignment: .leading, spacing: HomeTopCardView.lineSpacing) {
            JPTextBone(font: JPFont.eyebrow, width: 90)
            JPTextBone(font: JPFont.rowTitle, width: 140)
            JPTextBone(font: JPFont.caption, width: 150)
            JPTextBone(font: JPFont.caption, width: 90)
        }
    }

    private var buttonBone: some View {
        Capsule().fill(WebTheme.surface4).frame(width: 130, height: JPOutlineSize.inline.height)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomePlanEntryCard
        typealias D = ViewTypeDepth
        return [
            ("HomePlanEntryCard.body", V.Body.self),
            ("HomePlanEntryCard.content", D.type { (v: V, s: String) in v.content((title: s, line: s, action: s)) }),
            ("HomePlanEntryCard.texts", D.type { (v: V, s: String) in v.texts((title: s, line: s, action: s)) }),
            ("HomePlanEntryCard.button", D.type { (v: V, s: String) in v.button(s) }),
            ("HomePlanEntryCard.skeleton", D.type { (v: V) in v.skeleton }),
        ]
    }

}

private extension View {
    /// 今週のお題の札と同じ余白・背・地・角（`WeeklyThemeCard.body` の後ろ半分）
    func cardFrame(inCarousel: Bool) -> some View {
        self
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, HomeTopCardView.verticalInset)
            .frame(maxWidth: .infinity, minHeight: HomeTopCardView.cardHeight,
                   maxHeight: inCarousel ? CGFloat.infinity : nil, alignment: .leading)
            .jpCardFace()
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
            .padding(.horizontal, inCarousel ? 0 : JPSpace.gutter)
    }
}
