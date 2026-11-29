import SwiftUI

/// 行った県マップの下の帯（直前の変更の「取り消す」・上限の知らせ）。
///
/// 🔴 画面（`VisitedMapScreen`）の下に重ねるだけだと、県の札（シート）が開いている間は札の下に隠れ、
/// 札の ＋ を押しても「取り消す」が見えなかった。**札の中にも同じ帯を重ねる**
/// （札が開いている間は画面側の帯を出さない）。
/// 祝いが出ている間は帯を出さない（祝いの札が下に出る。戻すのは右上の「ひとつ戻す」）
///
/// 2026-11-29 判断（札 #763）: 押した県の小さな帯（2026-11-10 の案 A）はなくした。県を押すと札が開く
struct VisitedBottomBar: View {

    @ObservedObject var model: VisitedMapModel

    var body: some View {
        if let toast = model.toast, model.celebration == nil {
            HStack(spacing: JPSpace.xs) {
                Text(toast.message)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.foreground)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 読み上げは本当の数（「3+ 回」を「3 たす」と読ませない・2026-11-21 判断）
                    .accessibilityLabel(toast.spoken ?? toast.message)
                if toast.offersUndo {
                    barButton(VisitedMapText.undo, id: "visitedMap.undo") { model.undo() }
                }
            }
            .modifier(BarFace())
            .padding(.horizontal, JPSpace.m)
            .padding(.bottom, JPSpace.m)
            .accessibilityElement(children: .contain)
        }
    }

    private func barButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.accent)
                // 札の中（下の高さのシートは 0.9636 倍に縮めて描く）でも 44pt を割らない大きさ。地図の画面の帯もそろえる
                .frame(minWidth: VisitedPrefectureCard.tapTarget, minHeight: VisitedPrefectureCard.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    /// 帯の地（トーストの板: 角 14・縁は白 12%）
    private struct BarFace: ViewModifier {
        func body(content: Content) -> some View {
            content
                .padding(.leading, JPSpace.s)
                .padding(.trailing, JPSpace.xxs)
                .frame(minHeight: 48)
                .background(WebTheme.surface5, in: RoundedRectangle(cornerRadius: JPRadius.m))
                .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.border, lineWidth: JPStroke.hairline))
        }
    }
}
