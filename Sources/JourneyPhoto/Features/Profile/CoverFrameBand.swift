import SwiftUI

/// カバーが無いときの**自分のマイページだけ**の額縁（#304・板 52 MyPageCoverFrame・2026-10-18）。
///
/// 帯の場所に真鍮の細い縁（1pt・黒地の上なので真鍮）と明朝の「ここにあなたの1枚」。灰色の塗りは置かない・
/// 責める言い方をしない。押すとプロフィールの編集へ進み、カバーを選ぶシートがすぐ開く（`ProfileEditView.opensCover`）。**人のページには出さない**（黒のまま・板 31）
struct CoverFrameBand: View {

    /// 高さはカバーと同じ（カバーを入れたときに下の並びが跳ねない）・左右 12・角 14（板 52）
    nonisolated static let height: CGFloat = ProfileCover.height

    var body: some View {
        NavigationLink { ProfileEditView(opensCover: true) } label: {
            VStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.system(size: 22, weight: .light))
                    .accessibilityHidden(true)
                Text(L("ここにあなたの1枚", "Your photo goes here"))
                    .font(JPFont.display(17, relativeTo: .headline))
                Text(L("押すと、あなたの写真から選べます", "Tap to choose from your photos"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
            .foregroundStyle(WebTheme.accent)
            .padding(.top, 55)
            .frame(maxWidth: .infinity, alignment: .top)
            .frame(height: Self.height, alignment: .top)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.m)
                .strokeBorder(WebTheme.accent.opacity(0.8), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("カバーを選ぶ。ここにあなたの1枚", "Choose a cover. Your photo goes here"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("mypage.coverFrame")
    }
}

/// 額縁を出すか（#304・2026-10-18 見直し）。**HEAD が「無い」と答えたときだけ**（nil＝分からない・true＝在るなら出さない）
enum CoverFrameRule {
    static func shows(exists: Bool?) -> Bool { exists == false }
}
