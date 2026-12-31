import SwiftUI

/// 管理トップのいちばん上の「今日やること」。**有る物だけ**を札で並べ、何も無ければ1行だけ（2026-12-30）。
/// 全部がそろうまでは骨組みを1枚（下の数を何度も押し下げない）。読めなかったものは名前と「もう一度」を出す
struct AdminTodoSection: View {

    @ObservedObject var model: AdminPhotosModel
    @ObservedObject var todo: AdminTodoModel
    let open: (AdminTodoItem) -> Void

    var body: some View {
        let board = AdminTodoItem.board(phase: model.phase, summary: model.summary, todo: todo)
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(eyebrow: AdminText.todayHeader)
                .font(JPFont.eyebrow)
                .foregroundStyle(WebTheme.accent)
                .padding(.horizontal, JPSpace.xxs)
                .accessibilityAddTraits(.isHeader)
            if let board {
                ForEach(board.items, id: \.identifier) { item in
                    AdminTodoCard(item: item) { open(item) }
                }
                if board.isAllClear {
                    line(AdminTodoText.allClear, id: "admin.todo.none")
                } else if board.items.isEmpty, board.unreadable > 0 {
                    line(AdminText.unreadablePhotos(board.unreadable), id: "admin.todo.unreadable")
                }
                if !board.failed.isEmpty { failedRow(board.failed) }
            } else {
                skeleton
            }
        }
    }

    /// 札が1枚も無いときの1行
    private func line(_ text: String, id: String) -> some View {
        Text(text)
            .font(JPFont.footnote)
            .foregroundStyle(WebTheme.text2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, JPSpace.s)
            .padding(.horizontal, JPSpace.m)
            .frame(maxWidth: .infinity, minHeight: AdminTodoCard.minHeight, alignment: .leading)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
            .accessibilityIdentifier(id)
    }

    private var skeleton: some View {
        HStack(spacing: JPSpace.s) {
            RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: 40, height: 28)
            RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: 140, height: 14)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, JPSpace.m)
        .frame(maxWidth: .infinity, minHeight: AdminTodoCard.minHeight)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "loading"))
        // どこで待っているか（見本の管理者の UI テストだけ。落ちたときの文に出す）
        .accessibilityValue(PreviewSession.admin ? "reports=\(todo.reports) feedback=\(todo.feedback) ai=\(todo.ai)" : "")
        .accessibilityIdentifier("admin.todo.loading")
    }

    private func failedRow(_ names: [String]) -> some View {
        HStack(spacing: JPSpace.s) {
            Text(AdminTodoText.failed(names))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { Task { await todo.retry() } } label: {
                Text(todo.isRetrying ? AdminInboxText.loadingMore : AdminInboxText.tryAgain).jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .disabled(todo.isRetrying)
            .accessibilityIdentifier("admin.todo.retry")
        }
        .padding(.horizontal, JPSpace.xxs)
    }
}

/// 「今日やること」の札。左の太い線は真鍮（急ぎでない札は髪線の色）。数は大きく、押すとその一覧へ
private struct AdminTodoCard: View {

    static let minHeight: CGFloat = 64

    let item: AdminTodoItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                Text(item.number)
                    .font(JPFont.figureLarge)
                    .foregroundStyle(item.isKnown ? WebTheme.text : WebTheme.text3)
                    // 大きな字でも「83%」「50+」を途中で折らない（折るのは右の文）
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(item.title)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text)
                    Text(item.detail)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: JPSpace.xs)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, JPSpace.s)
            .padding(.leading, JPSpace.m + 4)
            .padding(.trailing, JPSpace.m)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight, alignment: .leading)
            .background(WebTheme.card)
            .overlay(alignment: .leading) {
                Rectangle().fill(item.isCalm ? WebTheme.line : WebTheme.accent).frame(width: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title)、\(item.spokenNumber)、\(item.detail)")
        // 子を畳む（`.ignore`）とボタンの印が落ちる（`DMSpotCard` の注記と同じ）。印を付け直す
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(L("一覧を開きます", "Opens the list"))
        .accessibilityIdentifier(item.identifier)
    }
}
