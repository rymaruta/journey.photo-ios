import SwiftUI

/// **顔の周りの、本人が選んだプロフィールの色の細い輪**（マイページ・人のページの見出しの顔・検索の人の行）。
///
/// 2026-11-29 判断（owner「推奨で」）: 選んだ色がアプリのどこにも出ず、Web のユーザー検索の輪だけに出ていた。
/// 2026-09-26 に出さないことにした理由は「板に無い」と「マイページと人のページで割れていた」。
/// Web では 2026-10-15 に、回るオーロラの輪（色のグラデーション）を「未見のストーリーの合図と紛れる」としてやめた。
/// 今回はこれを次の形で避ける（板の MyPage・UserProfile に書いた・2026-11-30）:
///
/// - **ストーリーの輪がある人は、ストーリーの輪だけ**（`StoryAvatar` の `plain` の側にだけ付ける）。
///   2つの輪を重ねない。押すと開く合図（真鍮・白 22%）を色の輪が隠さない
/// - **形を変える**: ストーリーの輪は「線 2pt → 黒いすき間 3pt → 写真」。
///   色の輪は**写真の縁に直に**描く1本の線（すき間なし・切れ目なし・回さない・一色）
/// - **黒い地で見えにくい色（`ThemeColor.isHardToSeeOnBlack`）は出さない。** 暗い色の線は黒いすき間に見え、
///   外に白い線を添えると「見た」のストーリーの輪（白 22% → 黒いすき間 → 写真）と同じ形になる（確かめ役の指摘・2026-11-29）。
///   編集画面の色の欄の下の一言（`ThemeColor.ringHiddenNotice`）と同じ線引き（`ThemeColor.isHiddenFromRing`）
/// - **真鍮に近い色（`ThemeColor.isNearBrass`）も出さない。** 72pt の顔で撮ったら、すき間の有無だけでは
///   未見のストーリーの輪（真鍮）と見分けがつかなかった（Mac run 1946・2026-11-29）
/// - **マイページも人のページも検索の人の行（結果と候補）も同じ部品**（ここ1か所・検索は 2026-12-06・札 #772）。
///   Web（`lib/utils/profileColorRing.ts`）も同じ決まり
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
