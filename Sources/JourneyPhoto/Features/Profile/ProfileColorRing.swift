import SwiftUI

/// **顔の周りの、本人が選んだプロフィールの色の細い輪**（マイページ・人のページの見出しの顔）。
///
/// 2026-11-29 判断（owner「推奨で」）: 選んだ色がアプリのどこにも出ず、Web のユーザー検索の輪だけに出ていた。
/// 2026-09-26 に出さないことにした理由は「板に無い」と「マイページと人のページで割れていた」。
/// Web では 2026-10-15 に、回るオーロラの輪（色のグラデーション）を「未見のストーリーの合図と紛れる」としてやめた。
/// 今回はこの3つを次の形で避ける:
///
/// - **ストーリーの輪がある人は、ストーリーの輪だけ**（`StoryAvatar` の `plain` の側にだけ付ける）。
///   2つの輪を重ねない。押すと開く合図（真鍮・白 22%）を色の輪が隠さない
/// - **形を変える**: ストーリーの輪は「線 2pt → 黒いすき間 3pt → 写真」で、本数の切れ目がある。
///   色の輪は**写真の縁に直に**描く1本の線（すき間なし・切れ目なし・回さない・一色）。
///   真鍮に近い色や白っぽい色を選んだ人でも、すき間が無いのでストーリーの輪には見えない
/// - **マイページも人のページも同じ部品**（ここ1か所）。Web の人のページ（`UserProfileClient`）も同じ形
///
/// 黒い地で見えにくい色（`ThemeColor.isHardToSeeOnBlack`）は、色は変えずに外側へ白 35% の 1pt の線を添える
/// （色の輪の外 1pt。輪の太さは 2pt のまま）。色を明るく寄せると、選んだ色と違って見える（2026-10-16 判断と同じ）
enum ProfileColorRing {

    /// 輪の太さ
    static let width: CGFloat = 2
    /// 見えにくい色に添える線の太さと濃さ
    static let outlineWidth: CGFloat = 1
    static let outlineOpacity: Double = 0.35

    /// 出す輪の形。`nil` は出さない（「なし」・読めない値）
    struct Look: Equatable {
        /// 小文字の `#rrggbb`
        let hex: String
        /// 黒い地で見えにくい色か（外に白い線を添える）
        let outlined: Bool
    }

    /// 保存してある色から、出す輪の形を決める
    static func look(_ themeColor: String?) -> Look? {
        guard let value = themeColor?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              ThemeColor.isValid(value) else { return nil }
        return Look(hex: value, outlined: ThemeColor.isHardToSeeOnBlack(value))
    }

    /// 画面に出す色。見本の利用者（UI テスト）は `-JPPreviewThemeColor` の色にする（画面写真で輪を撮るため）
    @MainActor static func shownColor(_ themeColor: String?, userId: String?) -> String? {
        if let userId, userId == PreviewSession.userId, let override = PreviewSession.themeColorOverride {
            return override
        }
        return themeColor
    }
}

extension View {
    /// 顔（丸く切った写真）の縁に、プロフィールの色の輪を重ねる。色が無ければ何もしない。
    /// 読み上げには出さない（飾り。色は名前や操作を伝えない）
    @ViewBuilder
    func profileColorRing(_ themeColor: String?) -> some View {
        if let look = ProfileColorRing.look(themeColor), let color = Color(hex: look.hex) {
            overlay {
                ZStack {
                    Circle()
                        .strokeBorder(color, lineWidth: ProfileColorRing.width)
                        .padding(look.outlined ? ProfileColorRing.outlineWidth : 0)
                    if look.outlined {
                        Circle()
                            .strokeBorder(Color.white.opacity(ProfileColorRing.outlineOpacity),
                                          lineWidth: ProfileColorRing.outlineWidth)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            // UI テストのときだけ: 輪が出ているか・どの形か（色は画面の木から取れないので値で出す）
            .overlay(alignment: .topLeading) {
                LayoutProbe(identifier: "profile.colorRing",
                            value: "hex=\(look.hex) outlined=\(look.outlined ? "yes" : "no")")
            }
        } else {
            self
        }
    }
}
