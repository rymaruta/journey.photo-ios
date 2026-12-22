import SwiftUI

/// 日程の画面の題（2026-12-21 判断: あとから直せるようにした。前は作るときに決めた題のまま直す道が無かった）。
/// 押すと欄が開く。題の後ろの小さな鉛筆が「押せる」の印。決まり（空なら前の題のまま・長さ）は `TripPlanText.renamed`
struct TripTitleButton: View {
    /// 今の題（空なら「無題のプラン」と見せる）
    let title: String
    let save: (String) -> Void

    @State private var editing = false
    @State private var text = ""

    /// 字の上下に足す当たり（題の1行は 34pt ほど。見た目の並びは変えずに当たりを 44pt にする）
    private static let reach: CGFloat = 6

    var body: some View {
        Button {
            text = title
            editing = true
        } label: {
            shownTitle
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Self.reach)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -Self.reach)
        .accessibilityLabel(TripPlan.displayTitle(title))
        .accessibilityHint(L("題を直す", "Edit title"))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("tripPlan.title")
        .alert(L("題を直す", "Edit title"), isPresented: $editing) {
            TextField(L("旅行プランの題", "Trip title"), text: $text)
            Button(Labels.Common.save) { save(text) }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(L("\(TripPlanService.titleMax)字まで。空のときは前の題のままです",
                   "Up to \(TripPlanService.titleMax) characters. Leave empty to keep the current title."))
        }
    }

    /// 題と鉛筆を1つの字にする（長い題が折り返しても、鉛筆は最後の字の後ろに付く）
    private var shownTitle: Text {
        Text(TripPlan.displayTitle(title) + "\u{00A0}")
            .font(JPFont.screenTitle)
            .foregroundStyle(WebTheme.foreground)
            + Text(Image(systemName: "pencil"))
            .font(JPFont.footnote)
            .foregroundStyle(WebTheme.text3)
    }
}
