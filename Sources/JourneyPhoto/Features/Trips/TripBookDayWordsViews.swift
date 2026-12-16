import SwiftUI

/// 旅の一冊の日の見出しの下に置く「その日のことば」（デザインの頁24 案4・板 `P24BookDayWords`）。
///
/// 形は5つ: 読み込み中（骨組み）→ 何も無い（点線の札のボタン）→ 下書きしている → 下書き（まだ残していない）→ 残した文。
/// 読めなかったときは「もう一度」を**最初の日だけ**に出す（日の数だけ同じ失敗の行を並べない）。
/// **自分の一冊だけ**に置く（`TripBookView.isMine`）
struct TripBookDayWordsRow: View {
    let day: TripBook.Day
    /// 一冊の最初の日か（読めなかったときの行を出すのはこの日だけ）
    let isFirstDay: Bool
    @ObservedObject var model: DayWordsModel
    /// サーバーとの口（「このまま残す」と「もう一度」で使う）
    let backend: DayWordsModel.Backend
    /// 編集のシートを開く（初めの文を渡す）
    let edit: (String) -> Void

    private var key: String { DayWords.key(day) }
    private var input: DayWords.Input {
        DayWords.input(dayNumber: day.number, dayPlace: day.place, photos: day.photos, time: TripStyle.pageTime)
    }
    /// 下書きのボタンを出すか。端末の AI が使えて、渡す材料があり、この日の下書きに失敗していないとき
    private var canDraft: Bool {
        OnDeviceAI.isAvailable && !input.isEmpty && !model.draftFailed.contains(key)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch model.phase {
            case .loading:
                RoundedRectangle(cornerRadius: JPRadius.m)
                    .fill(WebTheme.surface4)
                    .frame(height: Self.buttonHeight)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("読み込み中", "Loading"))
            case .failed:
                if isFirstDay { failed }
            case .ready:
                ready
            }
        }
        .padding(.bottom, model.phase == .failed && !isFirstDay ? 0 : JPSpace.m)
    }

    static let buttonHeight: CGFloat = 56

    // MARK: - 形

    @ViewBuilder
    private var ready: some View {
        if let text = model.words[key] {
            kept(text)
        } else if let draft = model.drafts[key] {
            draftCard(draft)
        } else if model.drafting.contains(key) {
            DayWordsWriting()
        } else {
            startButton
        }
    }

    /// 何も無い日: 点線の札のボタン。端末の AI が使えれば「下書き」、使えなければ「書く」
    private var startButton: some View {
        let drafts = canDraft && model.blocked == nil
        let title = drafts ? L("この日のことばを下書き", "Draft words for this day")
                           : L("この日のことばを書く", "Write words for this day")
        let caption: String = {
            if drafts { return L("写真の題と場所と時刻から、この iPhone の中で書きます",
                                 "Written on this iPhone from your photo titles, places and times") }
            if let block = model.blocked { return model.quota.line(block) }
            if model.draftFailed.contains(key) { return L("下書きを作れませんでした。自分で書けます",
                                                          "Couldn't make a draft. You can write it yourself.") }
            return L("2〜3行で、この日のことを残せます", "Keep a few lines about this day")
        }()
        return Button {
            if drafts {
                let dayKey = key, input = input
                Task { await model.draft(day: dayKey, input: input) }
            } else {
                edit("")
            }
        } label: {
            HStack(spacing: JPSpace.s) {
                Image(systemName: "pencil")
                    .font(.body.weight(.medium))
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text)
                    Text(caption)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, JPSpace.s)
            .frame(maxWidth: .infinity, minHeight: Self.buttonHeight, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.m)
                .strokeBorder(WebTheme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(drafts ? "trips.dayWords.\(day.number).draft" : "trips.dayWords.\(day.number).write")
    }

    /// 下書き（まだ残していない）。残す、直して残す、やめる
    private func draftCard(_ draft: String) -> some View {
        let saving = model.saving.contains(key)
        return VStack(alignment: .leading, spacing: JPSpace.s) {
            Text(L("下書き（まだ残していません）", "Draft (not kept yet)"))
                .font(JPFont.eyebrow)
                .foregroundStyle(WebTheme.accent)
            Text(draft)
                .font(JPFont.body)
                .lineSpacing(6)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("trips.dayWords.\(day.number).draftText")
            if let error = model.saveErrors[key] {
                Text(error)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: JPSpace.xs) { draftButtons(draft, saving: saving) }
                VStack(alignment: .leading, spacing: JPSpace.xs) { draftButtons(draft, saving: saving) }
            }
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.accent.opacity(0.5), lineWidth: 1))
    }

    @ViewBuilder
    private func draftButtons(_ draft: String, saving: Bool) -> some View {
        Button {
            let dayKey = key, backend = backend
            Task { await model.save(day: dayKey, text: draft, backend: backend) }
        } label: {
            ZStack {
                Text(L("このまま残す", "Keep as is")).opacity(saving ? 0 : 1)
                if saving { ProgressView().tint(WebTheme.accentText) }
            }
            .padding(.horizontal, JPSpace.m)
            .jpPillButton(.accent, height: JPHeight.secondaryButton)
            .fixedSize()
        }
        .buttonStyle(.plain)
        .disabled(saving)
        .accessibilityValue(saving ? L("残しています", "Saving") : "")
        .accessibilityIdentifier("trips.dayWords.\(day.number).keep")
        Button { edit(draft) } label: {
            Text(L("直して残す", "Edit and keep"))
                .jpOutlineButton()
        }
        .buttonStyle(.plain)
        .disabled(saving)
        .accessibilityIdentifier("trips.dayWords.\(day.number).editDraft")
        Button { model.dropDraft(day: key) } label: {
            Text(L("やめる", "Dismiss"))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .frame(minHeight: WebTheme.minTapTarget)
                .padding(.horizontal, JPSpace.xs)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(saving)
        .accessibilityIdentifier("trips.dayWords.\(day.number).dismiss")
    }

    /// 残した文。右の鉛筆で直す
    private func kept(_ text: String) -> some View {
        HStack(alignment: .top, spacing: JPSpace.xs) {
            Text(text)
                .font(JPFont.body)
                .lineSpacing(6)
                .foregroundStyle(WebTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, JPSpace.s)
                .accessibilityIdentifier("trips.dayWords.\(day.number).text")
            Button { edit(text) } label: {
                Image(systemName: "pencil")
                    .font(.body)
                    .foregroundStyle(WebTheme.text2)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("ことばを直す", "Edit words"))
            .accessibilityIdentifier("trips.dayWords.\(day.number).edit")
        }
    }

    /// 読めなかった（「まだありません」の形にしない・CLAUDE.md「よく出る指摘」）
    private var failed: some View {
        HStack(spacing: JPSpace.s) {
            Text(L("ことばを読めませんでした", "Couldn't load your words"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
            Spacer(minLength: 0)
            Button {
                let backend = backend
                Task { await model.load(backend) }
            } label: {
                Text(Labels.Common.retry).jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("trips.dayWords.\(day.number).retry")
        }
        .frame(minHeight: Self.buttonHeight)
    }
}

/// 下書きしている間（真鍮の3本の棒が順に伸び縮みする。動きを減らす設定では止める）
private struct DayWordsWriting: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    var body: some View {
        HStack(spacing: JPSpace.s) {
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .fill(WebTheme.accent)
                        .frame(width: 3, height: on ? 14 : 6)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.5).repeatForever().delay(Double(i) * 0.15),
                                   value: on)
                }
            }
            .frame(width: 20, height: 16)
            .accessibilityHidden(true)
            Text(L("下書きしています", "Drafting"))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, JPSpace.m)
        .frame(maxWidth: .infinity, minHeight: TripBookDayWordsRow.buttonHeight, alignment: .leading)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .accessibilityElement(children: .combine)
        .onAppear { on = true }
    }
}

// MARK: - 編集

/// 編集のシートで直す1日（`sheet(item:)` の印）
struct DayWordsEdit: Identifiable, Equatable {
    let day: String
    let dayNumber: Int
    let text: String
    /// もう残してある日か（「ことばを消す」を出す）
    let isKept: Bool
    var id: String { day }
}

/// その日のことばを書く、直す。残すとサーバーへ（空にして残すと消える）
struct DayWordsEditorSheet: View {
    let edit: DayWordsEdit
    @ObservedObject var model: DayWordsModel
    let backend: DayWordsModel.Backend

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var confirmDelete = false
    @State private var confirmClose = false
    @FocusState private var focused: Bool

    init(edit: DayWordsEdit, model: DayWordsModel, backend: DayWordsModel.Backend) {
        self.edit = edit
        self.model = model
        self.backend = backend
        _text = State(initialValue: edit.text)
    }

    private var saving: Bool { model.saving.contains(edit.day) }
    private var fits: Bool { DayWords.fits(text) }
    private var isEmpty: Bool { DayWords.clean(text).isEmpty }
    /// 閉じるときに確かめるか（打ちかけの文を、払うだけ、閉じるだけで失わない）
    private var leave: UnsavedLeave {
        UnsavedLeave.decide(hasChanges: DayWords.clean(text) != DayWords.clean(edit.text), isSaving: saving)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                JPTextField(L("この日のことを2〜3行で", "A few lines about this day"), text: $text, axis: .vertical)
                    .lineLimit(4...10)
                    .focused($focused)
                    .padding(JPSpace.m)
                    .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.field))
                    .overlay(RoundedRectangle(cornerRadius: JPRadius.field)
                        .strokeBorder(WebTheme.outline, lineWidth: JPStroke.hairline))
                    .accessibilityIdentifier("trips.dayWords.field")
                HStack {
                    if let error = model.saveErrors[edit.day] {
                        Text(error)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.danger)
                    }
                    Spacer(minLength: 0)
                    Text(DayWords.counter(text))
                        .font(JPFont.meta)
                        .foregroundStyle(fits ? WebTheme.text3 : WebTheme.danger)
                        .accessibilityLabel(L("\(DayWords.serverCount(DayWords.clean(text)))字、\(DayWords.maxChars)字まで",
                                              "\(DayWords.serverCount(DayWords.clean(text))) of \(DayWords.maxChars) characters"))
                }
                Button { Task { await keep() } } label: {
                    ZStack {
                        Text(L("残す", "Keep")).opacity(saving ? 0 : 1)
                        if saving { ProgressView().tint(WebTheme.accentText) }
                    }
                    .frame(maxWidth: .infinity)
                    .jpPillButton(.accent)
                }
                .buttonStyle(.plain)
                .disabled(saving || !fits || (isEmpty && !edit.isKept))
                .accessibilityIdentifier("trips.dayWords.save")
                if edit.isKept {
                    Button { confirmDelete = true } label: {
                        Text(L("ことばを消す", "Delete words"))
                            .font(JPFont.body)
                            .foregroundStyle(WebTheme.danger)
                            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    .accessibilityIdentifier("trips.dayWords.delete")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.top, JPSpace.s)
            .background(WebTheme.background)
            .jpSheetHeader(L("\(edit.dayNumber)日目のことば", "Day \(edit.dayNumber)"),
                           closeAction: { if leave == .confirm { confirmClose = true } else { dismiss() } },
                           closeIdentifier: "trips.dayWords.close",
                           closeDisabled: saving)
            .unsavedCloseGuard(leave, isPresented: $confirmClose,
                               title: L("書いた文を残しますか", "Keep what you wrote?"),
                               canSave: fits && !isEmpty,
                               saveTitle: L("残して閉じる", "Keep and close"),
                               discardTitle: L("保存せずに閉じる", "Close without saving"),
                               message: L("閉じると、書いた文は消えます", "If you close, what you wrote will be lost."),
                               onSave: { Task { await keep() } },
                               onDiscard: { dismiss() })
        }
        .jpSheetDetents([.medium, .large])
        .onAppear {
            model.clearError(day: edit.day)
            focused = true
        }
        .confirmationDialog(L("この日のことばを消しますか", "Delete the words for this day?"),
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(Labels.Common.delete, role: .destructive) { Task { await keep(deleting: true) } }
            Button(Labels.Common.cancel, role: .cancel) {}
        }
    }

    /// 残す（消すときは空で送る）。残せたら閉じる。残せなければ文はそのまま
    private func keep(deleting: Bool = false) async {
        if await model.save(day: edit.day, text: deleting ? "" : text, backend: backend) {
            dismiss()
        }
    }
}
