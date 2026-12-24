import SwiftUI

/// 押した操作の失敗の帯。**押したボタンのすぐ下に置き、その場で「もう一度」を押せる**（2026-12-23 判断、札 #1055）。
///
/// 前は人のページのフォローの失敗を、離れた所（札の行の下）に赤い字1行で出していて、気づきにくく、やり直しも無かった。
/// 読み込みの失敗は `JPStateBand`、消したあとの「元に戻す」は `JPUndoBar`。
/// 色だけで伝えない（丸に「!」の印と、何ができなかったかの文）。送っている間も帯は残し、下の中身を動かさない
struct JPFailureBand: View {
    /// 何ができなかったか（「フォローできませんでした」）
    let title: String
    /// わけ（圏外、ログイン切れ、サーバーの断り）。無ければ出さない
    var reason: String?
    /// 送り直している最中（「もう一度」を止める）
    var isBusy = false
    let identifier: String
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 18))
                .foregroundStyle(WebTheme.danger)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text)
                if let reason {
                    Text(reason)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: retry) {
                Text(L("もう一度", "Try again"))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .padding(.horizontal, JPSpace.xs)
                    .webTappable(width: false)
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .opacity(isBusy ? 0.4 : 1)
            .accessibilityIdentifier("\(identifier).retry")
        }
        .padding(.leading, 14)
        .padding(.trailing, JPSpace.xxs)
        .padding(.vertical, JPSpace.xxs)
        .background(WebTheme.danger.opacity(DeleteAccountText.warningFillOpacity),
                    in: RoundedRectangle(cornerRadius: JPRadius.field))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.field)
            .strokeBorder(WebTheme.danger.opacity(DeleteAccountText.warningBorderOpacity), lineWidth: JPStroke.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}
