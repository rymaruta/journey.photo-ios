import SwiftUI

/// 全画面の角の丸いガラスのボタン（何も渡さなければ「閉じる」の ×）。
/// 当たりは角の側へ 60pt 四方まで広げる（見た目は 44 のまま・`CornerTapArea`）。余白と識別子は置く側が付ける
struct GlassCornerButton: View {
    var symbol = "xmark"
    let corner: CornerTapArea.Corner
    var label = Labels.Common.close
    var font: Font = .system(size: 17, weight: .semibold)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(font)
                .foregroundStyle(Color.white)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .jpGlass(in: Circle())
                .cornerTapArea(corner)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
