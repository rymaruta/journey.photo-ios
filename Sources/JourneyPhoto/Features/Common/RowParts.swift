import SwiftUI

/// 行の右の「進む」の矢印（飾り。読み上げは行の側が言う）
struct RowChevron: View {
    var font: Font = .footnote.weight(.semibold)
    var color: Color = WebTheme.text3

    var body: some View {
        Image(systemName: "chevron.right")
            .font(font)
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

extension View {
    /// 行の区切りの細い線
    func hairline(_ edge: VerticalAlignment) -> some View {
        overlay(alignment: Alignment(horizontal: .center, vertical: edge)) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
    }

    /// 上のバーの中央を空けておく（題は中身の見出しに出し、2か所に出さない）
    func emptyBarTitle() -> some View {
        toolbar {
            ToolbarItem(placement: .principal) {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
        }
    }
}
