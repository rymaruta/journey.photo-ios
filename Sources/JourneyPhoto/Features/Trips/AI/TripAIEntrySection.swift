import SwiftUI

/// 旅行プランの一覧のいちばん上。札を1回押すと、すぐ日程の画面が開いて1日目から埋まる。
/// 札は行きたい場所と季節の案内から決まった手順で出す（AI は使わない・回数0）。
/// 「自分で頼む」は行き先・日数・好みの3つの札を埋めた形で開く。「＋ 自分で選んで作る」は今の作る流れ
struct TripAIEntrySection: View {
    let cards: TripAIEntryCards
    /// 残りの回数の行に出す値（`TripAIRemainingBand`）。nil なら行を出さない
    let remaining: TripAIService.Usage?
    let start: (TripAIAsk) -> Void
    let ask: () -> Void
    let pickYourself: () -> Void
    /// カードを作り直す（台帳を読めなかったとき）
    let retry: () -> Void

    /// 骨組みを見せ始めたか（場所は初めから取り、灰色は `JPLoadingState` と同じだけ待ってから）
    @State private var boneShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            JPEyebrowLine(L("AI で作る", "Make with AI"))
            if let remaining {
                Text(TripAIText.remainingLine(remaining: remaining.remaining, resetsOn: remaining.resetsOn))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .padding(.horizontal, JPSpace.s)
                    .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                    .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("tripAI.remaining")
            }
            if cards != .ready([]) { cardArea.viewTypeBoundary() }
            Button(action: ask) {
                Label(L("自分で頼む", "Ask in your own words"), systemImage: "sparkles")
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.accent)
                    .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tripAI.ask")
            Button(action: pickYourself) {
                Label(L("自分で選んで作る", "Pick places yourself"), systemImage: "plus")
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.foreground)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .overlay(alignment: .bottom) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("trips.create")
        }
    }

    /// カードの場所。作っている間と読めなかったときも、出るはずの枚数と同じ高さ（下の一覧を動かさない・2026-12-27）
    @ViewBuilder
    private var cardArea: some View {
        switch cards {
        case .loading(let count):
            bones(count).viewTypeBoundary()
                .opacity(boneShown ? 1 : 0)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("読み込み中", "Loading"))
                .task {
                    try? await Task.sleep(for: JPLoadingState.revealDelay)
                    boneShown = true
                }
        case .failed(let count):
            ZStack {
                bones(count).viewTypeBoundary().hidden()
                failedRow.viewTypeBoundary()
            }
        case .ready(let suggestions):
            VStack(spacing: JPSpace.xs) {
                ForEach(suggestions) { s in
                    Button { start(s.ask) } label: { card(s).viewTypeBoundary() }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("\(s.title)、\(s.subtitle)。AI で作る", "\(s.title), \(s.subtitle). Make with AI"))
                        .accessibilityIdentifier("tripAI.suggestion")
                }
            }
        }
    }

    private var failedRow: some View {
        HStack(spacing: JPSpace.s) {
            Text(L("おすすめを読み込めませんでした", "Couldn't load suggestions"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: retry) {
                Text(JPStateBand.retryTitle)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tripAI.retry")
        }
    }

    /// カードと同じ形の骨組み（字の大きさの設定が変わっても同じ高さになるよう、見本の字で高さを取る）
    private func bones(_ count: Int) -> some View {
        VStack(spacing: JPSpace.xs) {
            ForEach(0..<count, id: \.self) { _ in boneCard.viewTypeBoundary() }
        }
    }

    private var boneCard: some View {
        cardRow {
            RoundedRectangle(cornerRadius: JPRadius.s).fill(WebTheme.surface4)
                .frame(width: Self.photoSide, height: Self.photoSide)
        } title: {
            bone(L("金沢　1泊2日", "Kanazawa  2 days"), JPFont.rowTitle)
        } subtitle: {
            bone(L("冬の案内がある所", "Places with winter notes"), JPFont.caption)
        }
    }

    private func bone(_ sample: String, _ font: Font) -> some View {
        Text(sample).font(font).lineLimit(1).hidden()
            .overlay { RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).padding(.vertical, 3) }
    }

    /// 写真の束の大きさ（板 52・角 10）
    private static let photoSide: CGFloat = 52

    private func card(_ s: TripAISuggestion) -> some View {
        cardRow(makes: true) {
            SpotPhotoFrame(spots: s.photoSpots, side: Self.photoSide, corner: JPRadius.s, symbol: "flag")
        } title: {
            Text(s.title).font(JPFont.rowTitle).foregroundStyle(WebTheme.foreground)
        } subtitle: {
            // 骨組みと同じ1行に収める。長ければ短い文に替え、それでも入らない大きな字のときだけ字を縮める
            ViewThatFits(in: .horizontal) {
                ForEach([s.subtitle] + s.shorterSubtitles, id: \.self) { line in
                    Text(line).font(JPFont.caption).foregroundStyle(WebTheme.text2)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
    }

    /// カードの形（写真の束、題は明朝 17、下に1行、右に真鍮の「作る」）。`makes` が false なら「作る」は場所だけ取る
    private func cardRow<P: View, T: View, S: View>(makes: Bool = false, @ViewBuilder photo: () -> P,
                                                    @ViewBuilder title: () -> T, @ViewBuilder subtitle: () -> S) -> some View {
        HStack(spacing: JPSpace.s) {
            photo()
            VStack(alignment: .leading, spacing: 2) {
                title()
                subtitle()
            }
            Spacer(minLength: 0)
            Text(L("作る", "Make"))
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.accentText)
                .padding(.horizontal, JPSpace.s)
                .frame(minHeight: 36)
                .background(WebTheme.accentFill, in: Capsule())
                .opacity(makes ? 1 : 0)
        }
        .padding(10)
        .frame(minHeight: 72)
        .jpCardFace()
        .contentShape(RoundedRectangle(cornerRadius: JPRadius.l))
    }
}

extension TripAIEntrySection {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TripAIEntrySection
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("cardArea", D.type { (v: V) in v.cardArea }),
            ("failedRow", D.type { (v: V) in v.failedRow }),
            ("bones", D.type { (v: V, a: Int) in v.bones(a) }),
            ("boneCard", D.type { (v: V) in v.boneCard }),
            ("card", D.type { (v: V, a: TripAISuggestion) in v.card(a) }),
        ]
    }
}
