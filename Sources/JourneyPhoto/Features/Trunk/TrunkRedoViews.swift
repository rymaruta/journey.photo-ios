import SwiftUI

// 作り直しの候補とボタン（札 #706・2026-11-23 owner 承認）。**届いた画面と手持ちの画面で同じ部品を使う**
// （画面ごとに見た目を割らない）。目印は `idPrefix`（`trunk.arrived` / `trunk.pocket`）＋ `.candidate` などで付ける。
//
// 2026-12-29 判断（板 LabelArrived・TrunkPocket）: ボタンを見出しの右の小さい線のボタンに移し、下の帯を低くした。
//
// - 見出しの行: 「図柄の候補」と一行。右に「作り直す　あと N 回」。一行は、作る前は「作り直すと、ここに候補が並びます」、
//   作ったあとは「押すと、前の図柄に戻せます」。使い切った、圏外、届かなかったときは、その一言に替わる
//   （届かなかった回は回数が減らない。ボタンは「もう一度作り直す」）
// - 候補: 最初の1枚と、作り直した1回目〜3回目の4つの枠。空いた枠は「あと何回作れるか」を形で見せる。
//   押すとその場でサーバーへ（`reroll/choose`）
struct TrunkRedoSection: View {
    @ObservedObject var model: TrunkViewModel
    let label: TrunkLabel
    let offline: Bool
    /// 作り直しを頼んでいる最中（次の枠に回る印を出す）
    @Binding var rolling: Bool
    /// 作り直しが届かなかった
    @Binding var failed: Bool
    /// 「作り直す」を出すか（好きなデザインで作れる回は、主ボタンがそちらなので候補だけ）
    var showsButton = true
    let idPrefix: String

    /// 見出しの側に最低でも残す幅（一言が1行に約10字）。文字の大きさの設定に合わせて伸びる
    @ScaledMetric(relativeTo: .caption) private var headingRoom: CGFloat = 120

    var body: some View {
        let step = TrunkText.redoStep(model.state, label: label)
        if step != .hidden {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                // 横に並べるのは、ボタンの左に `headingRoom` が残るときだけ。残らなければボタンを字の下へ回す
                // （大きな文字で、見出しと一言が1行2字に潰れていた）。幅の理想を決めておき、`ViewThatFits` に選ばせる
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: JPSpace.xs) {
                        heading(step).frame(idealWidth: headingRoom)
                        button(step)
                    }
                    .frame(minHeight: WebTheme.minTapTarget)
                    VStack(alignment: .leading, spacing: JPSpace.xs) { heading(step); button(step) }
                }
                slots
            }
        }
    }

    private func heading(_ step: TrunkText.RedoStep) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("図柄の候補", "Design options"))
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.muted)
            hint(step)
                .font(JPFont.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func hint(_ step: TrunkText.RedoStep) -> some View {
        if step == .usedUp {
            Text(TrunkText.redoUsedUp)
                .foregroundStyle(TrunkStyle.faint)
                .accessibilityIdentifier("\(idPrefix).redoUsedUp")
        } else if offline {
            Text(TrunkText.redoOffline)
                .foregroundStyle(TrunkStyle.faint)
                .accessibilityIdentifier("\(idPrefix).redoOffline")
        } else if failed, !model.lastWriteRefused {
            // 届かなかった（断りではない）: 同じ回を送り直すので、回数は減らない
            Text(TrunkText.redoFailed)
                .foregroundStyle(WebTheme.danger)
                .accessibilityIdentifier("\(idPrefix).redoFailed")
        } else {
            Text(TrunkText.candidatesHint(rerolls: label.rerolls))
                .foregroundStyle(TrunkStyle.faint)
                .accessibilityIdentifier("\(idPrefix).candidatesHint")
        }
    }

    @ViewBuilder
    private func button(_ step: TrunkText.RedoStep) -> some View {
        if showsButton, case .ready(let left) = step {
            Button { Task { await redo() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "dice")
                        .accessibilityHidden(true)
                    Text(TrunkText.redoTitle(left: left, again: failed))
                }
                .jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(model.busy || rolling || offline)
            .opacity(offline ? 0.4 : 1)
            .accessibilityLabel(TrunkText.redoAccessibility(left: left))
            .accessibilityIdentifier("\(idPrefix).reroll")
        }
    }

    /// 4つの枠（幅は等分、高さ 60、下に名前）
    private var slots: some View {
        let choices = label.choices
        return HStack(alignment: .top, spacing: JPSpace.xs) {
            ForEach(0...TrunkLabel.rerollMax, id: \.self) { index in
                if index < choices.count {
                    candidate(choices[index], index: index)
                } else {
                    emptySlot(index, spinning: rolling && index == choices.count)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    nonisolated static let slotHeight: CGFloat = 60

    private func candidate(_ seed: Int, index: Int) -> some View {
        let on = seed == label.seed
        return Button {
            Task { await model.choose(label.id, seed: seed) }
        } label: {
            VStack(spacing: JPSpace.xxs) {
                TrunkLabelThumb(label: label.withSeed(seed), maxWidth: 58, maxHeight: 44, rot: 0)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.slotHeight)
                    .trunkCard(radius: JPRadius.s)
                    .overlay {
                        if on { RoundedRectangle(cornerRadius: JPRadius.s).strokeBorder(WebTheme.accent, lineWidth: 2) }
                    }
                caption(index, on: on)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.busy)
        .accessibilityLabel(TrunkText.candidateAccessibility(index))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("\(idPrefix).candidate")
    }

    private func emptySlot(_ index: Int, spinning: Bool) -> some View {
        VStack(spacing: JPSpace.xxs) {
            RoundedRectangle(cornerRadius: JPRadius.s)
                .strokeBorder(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(maxWidth: .infinity)
                .frame(height: Self.slotHeight)
                .overlay {
                    if spinning {
                        ProgressView().tint(WebTheme.accent)
                    } else {
                        Text("\(index)")
                            .font(JPFont.number(JPTypeScale.footnote, weight: .regular, relativeTo: .footnote))
                            .foregroundStyle(TrunkStyle.faint)
                    }
                }
            caption(index, on: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TrunkText.candidateEmptyAccessibility(index))
    }

    private func caption(_ index: Int, on: Bool) -> some View {
        Text(TrunkText.candidateCaption(index))
            .font(JPFont.caption.weight(on ? .semibold : .regular))
            .foregroundStyle(on ? WebTheme.accent : TrunkStyle.faint)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// 作り直す（何回目かを添えてサーバーへ）。届かなければボタンを「もう一度作り直す」にする
    private func redo() async {
        rolling = true
        failed = false
        let done = await model.reroll(label.id)
        rolling = false
        failed = !done
    }
}
