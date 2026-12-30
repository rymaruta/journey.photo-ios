import SwiftUI

/// **顔の周りの、本人が選んだプロフィールの色の細い輪**（マイページ・人のページの見出しの顔・検索の人の行）。
/// Web（`lib/utils/profileColorRing.ts`）も同じ決まり。
///
/// - **ストーリーの輪がある人は、ストーリーの輪だけ**（`StoryAvatar` の `plain` の側にだけ付ける）。押すと開く合図を隠さない
/// - **形を変える**: ストーリーの輪は「線 → 黒いすき間 → 写真」、色の輪は**写真の縁に直に**描く1本の線（回さない・一色）
/// - **黒い地で見えにくい色（`ThemeColor.isHardToSeeOnBlack`）は出さない**（「見た」のストーリーの輪と同じ形になる）。
///   編集画面の一言（`ThemeColor.ringHiddenNotice`）と同じ線引き（`ThemeColor.isHiddenFromRing`）
/// - **真鍮に近い色（`ThemeColor.isNearBrass`）も出さない**（未見のストーリーの輪と見分けがつかない）
enum ProfileColorRing {

    /// 輪の太さ（ストーリーの輪の線と同じ 2pt）
    static let width: CGFloat = StoryRingMetrics.stroke

    /// 保存してある色から、輪に出す色（小文字の `#rrggbb`）を決める。`nil` は出さない
    /// （「なし」・読めない値・黒い地で見えにくい色・真鍮に近い色）
    static func color(_ themeColor: String?) -> String? {
        guard let value = themeColor?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              ThemeColor.isValid(value), !ThemeColor.isHiddenFromRing(value) else { return nil }
        return value
    }

    /// 画面に出す色。UI テストだけ、見本の利用者は `-JPPreviewThemeColor` の色（`none` は「なし」）、
    /// ほかの人は `-JPPreviewOthersThemeColor` の色にする（画面写真で輪を撮り、値まで確かめるため）
    @MainActor static func shownColor(_ themeColor: String?, userId: String?) -> String? {
        if let userId, userId == PreviewSession.userId {
            if PreviewSession.themeColorCleared { return nil }
            if let override = PreviewSession.themeColorOverride { return override }
        } else if userId != nil, let override = PreviewSession.othersThemeColorOverride {
            return override
        }
        return themeColor
    }
}

extension View {
    /// 顔（丸く切った写真）の縁に、プロフィールの色の輪を重ねる。出さない色なら何もしない。
    /// 読み上げには出さない（飾り。色は名前や操作を伝えない）。
    /// `probe` は UI テストだけの見えない要素の名前（ページごとに分け、隣のタブに残った顔を拾わない）
    @ViewBuilder
    func profileColorRing(_ themeColor: String?, probe: String) -> some View {
        let hex = ProfileColorRing.color(themeColor)
        Group {
            if let hex, let color = Color(hex: hex) {
                overlay {
                    Circle()
                        .strokeBorder(color, lineWidth: ProfileColorRing.width)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            } else {
                self
            }
        }
        // UI テストのときだけ: 輪が出ているか・どの色か（色は画面の木から取れないので値で出す）
        .overlay(alignment: .topLeading) {
            LayoutProbe(identifier: probe, value: hex ?? "none")
        }
    }
}
