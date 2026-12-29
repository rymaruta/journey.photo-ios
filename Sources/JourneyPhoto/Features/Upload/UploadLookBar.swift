import SwiftUI

/// 写真の帯の下の「ほかの N 枚も同じ色にする」と「元に戻す」（2026-12-22・`LookSpread`）。
/// 色を直した直後と、編集画面でほかの写真に貼った後だけ出す（`UploadViewModel.lookBar`）
struct UploadLookBar: View {
    @ObservedObject var model: UploadViewModel

    var body: some View {
        switch model.lookBar {
        case nil:
            EmptyView()
        case .offer(let count):
            Button { model.spreadLook() } label: {
                HStack(spacing: JPSpace.xs) {
                    Image(systemName: "paintbrush")
                        .accessibilityHidden(true)
                    Text(LookSpread.offerTitle(count))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(JPFont.body.weight(.semibold))
                .foregroundStyle(WebTheme.accent)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .padding(.horizontal, JPSpace.s)
                .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("切り抜きと、自分で色を直した写真は変わりません",
                                 "Crops and photos you've already edited stay as they are"))
            .accessibilityIdentifier("upload.spreadLook")
        case .done(let count):
            done(LookSpread.doneTitle(count))
        case .pasted(let count):
            done(LookSpread.pastedTitle(count))
        }
    }

    private func done(_ title: String) -> some View {
        HStack(spacing: JPSpace.xs) {
            Image(systemName: "checkmark")
                .foregroundStyle(WebTheme.accent)
                .accessibilityHidden(true)
            Text(title)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.undoLookSpread() } label: {
                Text(LookSpread.undoTitle)
                    .fontWeight(.semibold)
                    .foregroundStyle(WebTheme.accent)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("upload.undoLook")
        }
        .font(JPFont.body)
        .padding(.horizontal, JPSpace.s)
        .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
    }
}
