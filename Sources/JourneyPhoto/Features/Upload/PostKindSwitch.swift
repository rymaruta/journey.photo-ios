import SwiftUI

/// 投稿の画面の上の「旅 日常」（2026-12-31 owner・見本 daily）。いつも旅から始まる。
/// 幅 164、当たり 44、滑る地は高さ 32。選んだ側は真鍮の太字
struct PostKindSwitch: View {
    @ObservedObject var model: UploadViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 164
    private static let inset: CGFloat = 3
    private static let thumbHeight: CGFloat = 32

    var body: some View {
        HStack(spacing: 0) {
            side(L("旅", "Trips"), daily: false, identifier: "upload.kind.trip")
            side(L("日常", "Daily"), daily: true, identifier: "upload.kind.daily")
        }
        .background(alignment: model.isDaily ? .trailing : .leading) {
            RoundedRectangle(cornerRadius: 9)
                .fill(WebTheme.surface8)
                .shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
                .frame(width: Self.width / 2 - Self.inset, height: Self.thumbHeight)
                .padding(.horizontal, Self.inset)
        }
        .background {
            RoundedRectangle(cornerRadius: JPRadius.field).fill(WebTheme.surface).padding(.vertical, Self.inset)
        }
        .frame(width: Self.width)
        .animation(reduceMotion ? nil : ProfileTabMotion.animation(reduceMotion: false), value: model.isDaily)
        .opacity(model.kindLocked ? UploadSubmitBar.disabledOpacity : 1)
        .disabled(model.kindLocked)
        // 見出しのバーに置くので、字は上限で止めて長押しで大きく見せる
        .dynamicTypeSize(...PostPreviewSheet.tabTypeLimit)
        .accessibilityShowsLargeContentViewer()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("旅か日常か", "Trips or Daily"))
    }

    private func side(_ title: String, daily: Bool, identifier: String) -> some View {
        let chosen = model.isDaily == daily
        return Button { model.chooseKind(daily: daily) } label: {
            Text(title)
                .font(JPFont.footnote.weight(chosen ? .semibold : .regular))
                .foregroundStyle(chosen ? WebTheme.accent : WebTheme.text2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}
