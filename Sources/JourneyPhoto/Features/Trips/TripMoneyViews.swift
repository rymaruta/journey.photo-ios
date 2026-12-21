import SwiftUI

/// 旅行プランのお金のメモ（2026-12-13・次のおすすめ6案の案4・札 #896・板「PlanMoney」の模型）。
///
/// 仲間と共有したプランの「日程 | 会話 | お金のメモ」の3つめ。使ったお金の一覧、合計と1人あたり、精算するならの送り方。
/// **お金は動かさない**（メモだけ。決まりは `TripMoney`）。行を押すと直す・消す。仲間の誰でも書ける（サーバーが確かめる）
struct TripMoneyPane: View {
    let planId: String
    let me: String?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var connectivity: Connectivity

    @State private var book = TripMoney.Book()
    @State private var phase: Phase = .loading
    @State private var editing: TripMoneyEditTarget?

    enum Phase: Equatable { case loading, loaded, failed }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                switch phase {
                case .loading:
                    JPLoadingState(kind: .rows)
                case .failed:
                    ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection) {
                        Task { await reload() }
                    }
                case .loaded:
                    content
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.xl)
        }
        .accessibilityIdentifier("tripMoney.pane")
        .task(id: planId) { await reload() }
        .sheet(item: $editing) { target in
            TripMoneyEditSheet(planId: planId, target: target, book: book, me: me) { next in book = next }
        }
    }

    @ViewBuilder
    private var content: some View {
        if book.items.isEmpty {
            Text(L("宿代やごはん代など、誰がいくら出したかを書いておくと、1人あたりと精算の仕方がすぐ分かります。",
                   "Note who paid for the stay, meals and more to see the per-person amount and how to settle up."))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, JPSpace.s)
        } else {
            VStack(spacing: 0) {
                ForEach(book.items) { item in
                    row(item)
                    if item.id != book.items.last?.id {
                        Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                    }
                }
            }
        }
        addButton
        if !book.items.isEmpty { summary }
    }

    private func row(_ item: TripMoney.Expense) -> some View {
        Button {
            editing = .edit(item)
        } label: {
            HStack(alignment: .center, spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(2)
                    Text(TripMoney.paidLine(item.paidBy, book: book, me: me))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
                Spacer(minLength: JPSpace.xs)
                amount(item.amount, size: 17)
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(L("押すと直せます", "Tap to edit"))
        .accessibilityIdentifier("tripMoney.row")
    }

    /// 「34,200円」（数字は等幅、円は小さく）
    private func amount(_ value: Int, size: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(TripMoney.yen(value)).font(JPFont.number(size, weight: .semibold, relativeTo: .body))
            Text(L("円", "yen")).font(JPFont.caption)
        }
        .foregroundStyle(WebTheme.foreground)
    }

    private var addButton: some View {
        Button {
            editing = .add
        } label: {
            Label(L("使ったお金を足す", "Add an expense"), systemImage: "plus")
                .font(JPFont.footnote.weight(.semibold))
                .jpOutlineButton(.regular, tone: .plain, fullWidth: true)
        }
        .buttonStyle(.plain)
        .disabled(connectivity.isOffline || book.items.count >= TripMoney.itemsMax)
        .accessibilityIdentifier("tripMoney.add")
    }

    /// 合計と1人あたり、精算するなら
    private var summary: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            if let per = TripMoney.perPerson(book) {
                Text(TripMoney.totalLine(people: book.members.count, total: TripMoney.total(book)))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                amount(per, size: 28)
            }
            let transfers = TripMoney.settlements(book)
            if !transfers.isEmpty {
                // 眉ラベルは黒地の上なので真鍮（owner の好み）
                Text(eyebrow: L("精算するなら", "To settle up"))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    .padding(.top, JPSpace.xs)
                ForEach(Array(transfers.enumerated()), id: \.offset) { _, transfer in
                    HStack {
                        Text(TripMoney.transferLine(transfer, book: book, me: me))
                            .font(JPFont.body)
                            .foregroundStyle(WebTheme.foreground)
                            .lineLimit(2)
                        Spacer(minLength: JPSpace.xs)
                        Text(TripMoney.yen(transfer.amount) + L("円", " yen"))
                            .font(JPFont.number(15, weight: .medium, relativeTo: .body))
                            .foregroundStyle(WebTheme.foreground)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: JPRadius.m))
        .accessibilityIdentifier("tripMoney.summary")
    }

    private func reload() async {
        do {
            book = try await environment.tripShare.expenses(planId: planId)
            phase = .loaded
        } catch {
            if Task.isCancelled { return }
            if phase != .loaded { phase = .failed }
        }
    }
}

/// 足すか、直すか
enum TripMoneyEditTarget: Identifiable, Equatable {
    case add
    case edit(TripMoney.Expense)

    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let item): return item.id
        }
    }
}

/// 使ったお金を足す、直すシート（何に、いくら、出した人）
struct TripMoneyEditSheet: View {
    let target: TripMoneyEditTarget
    let book: TripMoney.Book
    let me: String?
    let onSaved: (TripMoney.Book) -> Void
    let planId: String

    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var amountText: String
    @State private var paidBy: String?
    @State private var working = false
    @State private var error: String?
    @State private var confirmingDelete = false
    /// 打ちかけのまま閉じるときの確かめ（`unsavedCloseGuard`）
    @State private var confirmClose = false

    init(planId: String, target: TripMoneyEditTarget, book: TripMoney.Book, me: String?,
         onSaved: @escaping (TripMoney.Book) -> Void) {
        self.planId = planId
        self.target = target
        self.book = book
        self.me = me
        self.onSaved = onSaved
        switch target {
        case .add:
            _title = State(initialValue: "")
            _amountText = State(initialValue: "")
            _paidBy = State(initialValue: me)
        case .edit(let item):
            _title = State(initialValue: item.title)
            _amountText = State(initialValue: String(item.amount))
            _paidBy = State(initialValue: item.paidBy)
        }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var amount: Int? { TripMoney.parseAmount(amountText) }
    private var canSave: Bool {
        !working && !trimmedTitle.isEmpty && PostLimits.length(trimmedTitle) <= TripMoney.titleMax && amount != nil && paidBy != nil
    }

    /// 金額の欄の下の一言。**打った金額が受け付けられないときだけ**出す（空の間は出さない）。
    /// 2026-12-21 判断（細かい直し 23）: 0円や1,000万円を超える額で「足す」が黙って薄くなり、理由が分からなかった。
    /// 上限はサーバーと同じ `TripMoney.amountMax`（1,000万円）
    nonisolated static func amountHint(_ text: String) -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, TripMoney.parseAmount(text) == nil else { return nil }
        return L("1円から1,000万円まで", "From ¥1 up to ¥10,000,000")
    }

    /// 打ちかけがあるか（閉じる前に確かめる）。足すときは何か打ったら、直すときは開いた時から変えたら
    nonisolated static func hasChanges(target: TripMoneyEditTarget, title: String, amountText: String, paidBy: String?) -> Bool {
        switch target {
        case .add:
            return !(title + amountText).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .edit(let item):
            return title != item.title || amountText != String(item.amount) || paidBy != item.paidBy
        }
    }

    private var leave: UnsavedLeave {
        UnsavedLeave.decide(hasChanges: Self.hasChanges(target: target, title: title, amountText: amountText, paidBy: paidBy),
                            isSaving: working)
    }

    /// 選べる払った人（今の仲間。直す行が抜けた人の払いなら、その人も残す）
    private var payers: [(id: String, name: String)] {
        var list = book.members.map { (id: $0.userId, name: TripMoney.payerName($0.userId, book: book, me: me)) }
        if case .edit(let item) = target, !list.contains(where: { $0.id == item.paidBy }) {
            list.append((id: item.paidBy, name: TripMoney.payerName(item.paidBy, book: book, me: me)))
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: JPSpace.m) {
                    JPField(L("何に", "For")) {
                        JPTextField(L("例: 宿（2泊）", "e.g. Hotel (2 nights)"), text: $title)
                    }
                    // 40字の手前で残りを出す（黙って打てなくならない・2026-12-21 細かい直し 23）
                    RemainingCount(text: title, limit: TripMoney.titleMax)
                    JPField(L("いくら（円）", "Amount (yen)")) {
                        JPTextField(L("例: 12800", "e.g. 12800"), text: $amountText)
                            .keyboardType(.numberPad)
                    }
                    if let hint = Self.amountHint(amountText) {
                        Text(hint)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.danger)
                            .accessibilityIdentifier("tripMoney.amountHint")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        JPFieldTitle(L("出した人", "Paid by"))
                        // 選んでいる人は真鍮の線と字（黒地の上・旅の日付の候補と同じ形）
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: JPSpace.xs) {
                                ForEach(payers, id: \.id) { payer in
                                    let on = paidBy == payer.id
                                    Button { paidBy = payer.id } label: {
                                        Text(payer.name)
                                            .font(JPFont.footnote.weight(.semibold))
                                            .foregroundStyle(on ? WebTheme.accent : WebTheme.foreground)
                                            .lineLimit(1)
                                            .padding(.horizontal, JPSpace.s)
                                            .frame(minHeight: WebTheme.minTapTarget)
                                            .overlay(Capsule().strokeBorder(on ? WebTheme.accent : WebTheme.outline,
                                                                            lineWidth: JPStroke.hairline))
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(on ? .isSelected : [])
                                    .accessibilityIdentifier("tripMoney.payer")
                                }
                            }
                        }
                    }
                    if let error {
                        Text(error).font(JPFont.footnote).foregroundStyle(WebTheme.danger)
                    }
                    if case .edit = target {
                        Button {
                            confirmingDelete = true
                        } label: {
                            Text(L("このメモを削除", "Delete this item"))
                                .font(JPFont.body)
                                .foregroundStyle(WebTheme.danger)
                                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(working)
                        .accessibilityIdentifier("tripMoney.delete")
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.xs)
                .padding(.bottom, JPSpace.l)
            }
            .webScreen()
            .navigationTitle(isAdding ? L("使ったお金を足す", "Add an expense") : L("使ったお金を直す", "Edit expense"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // 打ちかけがあれば「保存せずに閉じる」を確かめる（下へ払っても同じ・`unsavedCloseGuard`）
                    SheetCloseButton(action: { if leave == .confirm { confirmClose = true } else { dismiss() } })
                        .disabled(working)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await save() }
                } label: {
                    Text(isAdding ? L("足す", "Add") : L("保存", "Save")).jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .opacity(canSave ? 1 : TripStyle.disabledOpacity)
                .accessibilityIdentifier("tripMoney.save")
                .jpBottomBar()
            }
            .confirmationDialog(L("このメモを削除しますか？", "Delete this item?"), isPresented: $confirmingDelete,
                                titleVisibility: .visible) {
                Button(L("削除", "Delete"), role: .destructive) { Task { await remove() } }
                Button(Labels.Common.cancel, role: .cancel) {}
            }
        }
        .unsavedCloseGuard(leave, isPresented: $confirmClose,
                           title: L("書いた内容を残しますか？", "Keep what you wrote?"),
                           canSave: canSave,
                           saveTitle: isAdding ? L("足して閉じる", "Add and close") : L("保存して閉じる", "Save and close"),
                           discardTitle: L("保存せずに閉じる", "Close without saving"),
                           message: L("保存せずに閉じると、書いた内容は残りません。", "If you close without saving, what you wrote will be lost."),
                           onSave: { Task { await save() } },
                           onDiscard: { dismiss() })
        // 40字で止める。2026-12-21 判断: サーバー（`t.length`）と同じ UTF-16 で数え、入れようとした字のほうを削る
        // （`PostLimits.limited`）。前は字の数で数えて末尾を切っていたので、貼った文の終わりが黙って消え、
        // 絵文字を入れるとサーバーに断られることがあった
        .onChange(of: title) { old, new in
            let kept = PostLimits.limited(old: old, new: new, limit: TripMoney.titleMax)
            if kept != new { title = kept }
        }
    }

    private var isAdding: Bool { target == .add }

    private func save() async {
        guard canSave, let amount, let paidBy else { return }
        working = true
        error = nil
        defer { working = false }
        do {
            let next: TripMoney.Book
            switch target {
            case .add:
                next = try await environment.tripShare.addExpense(planId: planId, title: trimmedTitle, amount: amount,
                                                                  paidBy: paidBy == me ? nil : paidBy)
            case .edit(let item):
                next = try await environment.tripShare.editExpense(planId: planId, expenseId: item.id,
                                                                   title: trimmedTitle, amount: amount, paidBy: paidBy)
            }
            onSaved(next)
            dismiss()
        } catch {
            // 書いた文は欄に残す
            self.error = (error as? LocalizedError)?.errorDescription ?? L("保存できませんでした。もう一度お試しください。",
                                                                           "Couldn't save. Please try again.")
        }
    }

    private func remove() async {
        guard case .edit(let item) = target else { return }
        working = true
        error = nil
        defer { working = false }
        do {
            onSaved(try await environment.tripShare.deleteExpense(planId: planId, expenseId: item.id))
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? L("削除できませんでした。もう一度お試しください。",
                                                                           "Couldn't delete. Please try again.")
        }
    }
}
