import Foundation
// `ObservableObject` と `@Published` は Combine のもの（`MusicPreviewPlayer` と同じく明示する）
import Combine

/// 全体の再生器（`MiniPlayerBar`）の置き場所。**指で動かせる**
/// （2026-10-28 owner「再生中の音楽自由に動かせるといいね」）。
///
/// 2026-10-28 判断:
/// - 動かしたら、離した所から**左右どちらか近い端へ寄せて止める**。速く払ったら払った向きの端
///   （勢いを足した行き着く先 `predictedEndTranslation` で決める）
/// - 縦は**離した所**。ただし上の見出し・下のタブバーに重ならない範囲に収める
/// - **下へ素早く払って、行き着く先が範囲の下より再生器1つ分以上外なら、止めて消す**（停止ボタンと同じ結果）
/// - 置き場所は端（左・右）と縦の割合（0 = いちばん下・1 = いちばん上）で覚える。割合にするのは、
///   画面を回したり大きさが変わったりしても範囲の中に残るように
///
/// 計算は画面を持たない（単体テスト用）。座標は再生器を置く枠（安全領域の内側）の中のもの
enum MiniPlayerPlacement {

    enum Side: Equatable { case leading, trailing }

    /// 覚える置き場所
    struct Spot: Equatable {
        var side: Side
        /// 0 = 範囲のいちばん下・1 = いちばん上
        var height: CGFloat

        /// 初めは右下（前の全幅のバーと同じ、タブバーのすぐ上）
        static let initial = Spot(side: .trailing, height: 0)
    }

    /// 離したときの結果
    enum Outcome: Equatable {
        case place(Spot)
        /// 下へ払って外へ出した。止めて消す
        case dismiss
    }

    /// 画面の左右の端からの間
    static let margin: CGFloat = 12
    /// 再生器の幅の上限。**全幅だと左右へ寄せられない**ので細くする（曲名がおよそ9字入る幅）
    static let maxWidth: CGFloat = 280
    /// 上の見出し（ロゴ・探す・お知らせ・メニューの帯）と、その下の1段（探すの入力欄など）の高さ。ここには重ねない。
    /// 2026-10-28 判断: 見出しだけ（52）では、いちばん上に置くと探すの入力欄にかぶる（確かめ役の指摘）。
    /// 探すは見出しの下に大きな題「探す」と入力欄が続き、入力欄の下端は安全領域の上から 154pt
    /// （run 736・iPhone 17 Pro Max の実測。112 では入力欄にかぶった）。10pt 空けて 164 にした。
    /// 画面写真 `10m-探す（再生器・いちばん上）` と、その UI テストの位置の確かめで見る
    static let topReserved: CGFloat = 164
    /// 下のタブバーの高さ（前の `padding(.bottom, 56)` と同じ）。ここには重ねない
    static let bottomReserved: CGFloat = 56
    /// 「速く払った」とみなす、勢いで先へ進む量（pt）。これより小さい動きでは消さない。
    /// 2026-10-28 判断: 60 では下へ引き下ろしただけで止まった（確かめ役の指摘）。はっきり払ったときだけにする
    static let flingDistance: CGFloat = 160
    /// 読み上げの「上へ移す／下へ移す」の1回の量（範囲の割合）
    static let accessibilityStep: CGFloat = 1.0 / 3.0

    /// 再生器の幅
    static func barWidth(container: CGSize) -> CGFloat {
        max(0, min(maxWidth, container.width - margin * 2))
    }

    /// 中心の y が動ける範囲（上の見出しの下〜タブバーの上）。狭すぎる枠ではいちばん下に揃える
    static func verticalRange(container: CGSize, barHeight: CGFloat) -> ClosedRange<CGFloat> {
        let bottom = container.height - bottomReserved - barHeight / 2
        let top = topReserved + barHeight / 2
        return min(top, bottom)...bottom
    }

    /// 端に寄せたときの中心の x
    static func centerX(side: Side, container: CGSize, barWidth: CGFloat) -> CGFloat {
        switch side {
        case .leading: return margin + barWidth / 2
        case .trailing: return container.width - margin - barWidth / 2
        }
    }

    /// 置き場所の中心
    static func center(of spot: Spot, container: CGSize, barSize: CGSize) -> CGPoint {
        let range = verticalRange(container: container, barHeight: barSize.height)
        let height = min(1, max(0, spot.height))
        let y = range.upperBound - height * (range.upperBound - range.lowerBound)
        return CGPoint(x: centerX(side: spot.side, container: container, barWidth: barSize.width), y: y)
    }

    /// 中心の y を範囲に収めて、割合にする
    static func height(forCenterY y: CGFloat, container: CGSize, barHeight: CGFloat) -> CGFloat {
        let range = verticalRange(container: container, barHeight: barHeight)
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        let clamped = min(range.upperBound, max(range.lowerBound, y))
        return (range.upperBound - clamped) / span
    }

    /// 指を離したときの行き先。`translation` は動かした量、`predicted` は勢いを足した行き着く先までの量
    static func settle(from spot: Spot, translation: CGSize, predicted: CGSize,
                       container: CGSize, barSize: CGSize) -> Outcome {
        let start = center(of: spot, container: container, barSize: barSize)
        let range = verticalRange(container: container, barHeight: barSize.height)
        // 下へ払って外へ出した: 指を離した所そのものが範囲の下端より再生器半分以上タブバー側に出ていて、
        // 勢いで下へ進む量が十分・縦の動きが主・行き着く先が範囲の下より再生器1つ分外。
        // **範囲の中で離したら、勢いがあっても止めない**（引き下ろしただけで止まらないように）
        let releasedOut = start.y + translation.height > range.upperBound + barSize.height / 2
        let flungDown = predicted.height - translation.height >= flingDistance
        let mostlyDown = predicted.height > abs(predicted.width)
        let projectedY = start.y + predicted.height
        if releasedOut && flungDown && mostlyDown && projectedY > range.upperBound + barSize.height {
            return .dismiss
        }
        // 左右は勢いを足した行き着く先で（速く払った向きの端へ）
        let projectedX = start.x + predicted.width
        let side: Side = projectedX < container.width / 2 ? .leading : .trailing
        // 縦は離した所
        let releasedY = start.y + translation.height
        return .place(Spot(side: side,
                           height: height(forCenterY: releasedY, container: container, barHeight: barSize.height)))
    }

    /// 払って消すとき、枠の下端からさらに外へ送る量（pt）。枠は安全領域の内側なので、下のホームの線の帯（34pt）より
    /// 大きくして、画面の外まで出し切ってから止める（2026-12-10 判断）
    static let offscreenSlack: CGFloat = 60
    /// ばねの初速の上限（動く距離に対する割合／秒）。動く距離が短いときに初速が跳ね上がって行き過ぎないように。
    /// 硬さ 0.35 秒・弾み 0.2 のばねで、10 でも行き過ぎは動く距離の 3% ほど（2026-12-10 の手元の計算）
    static let maxSpringVelocity: Double = 10

    /// 指を離した速さ（pt／秒）を、ばねの初速（動く距離に対する割合／秒）に換える。
    /// 2026-12-10 判断（owner 1.4.7「動きが不自然」）: 前は初速 0 のばねで、払った勢いが一度止まってから寄り始めた。
    /// 指の速さを動く向き（`travel`）へ映した分だけ引き継ぐ。逆向きに払っていたら 0（戻ってくる揺れを出さない）。
    /// ほとんど動かないときも 0（割合が跳ね上がる）
    static func springVelocity(fingerVelocity: CGSize, travel: CGSize) -> Double {
        let lengthSquared = travel.width * travel.width + travel.height * travel.height
        guard lengthSquared >= 1 else { return 0 }
        let along = (fingerVelocity.width * travel.width + fingerVelocity.height * travel.height) / lengthSquared
        return min(maxSpringVelocity, max(0, Double(along)))
    }

    /// 下へ払って消すときの行き先（動かした量）。離した所から**払った向きのまま**（`predicted` − `translation`）進め、
    /// 再生器の上端が枠の下端より `offscreenSlack` 外へ出る所まで送る（2026-12-10 判断）。
    /// 前は動き無しで元の場所へ戻してから止めていたので、バーが元の場所へ飛んでから消えて見えた
    static func dismissTranslation(from spot: Spot, translation: CGSize, predicted: CGSize,
                                   container: CGSize, barSize: CGSize) -> CGSize {
        let start = center(of: spot, container: container, barSize: barSize)
        // 払った向き。下へ進まない向き（消す決まりでは来ない）は真下にする
        var direction = CGSize(width: predicted.width - translation.width,
                               height: predicted.height - translation.height)
        if direction.height <= 0 { direction = CGSize(width: 0, height: 1) }
        let releasedY = start.y + translation.height
        let goalY = container.height + offscreenSlack + barSize.height / 2
        let scale = max(0, goalY - releasedY) / direction.height
        return CGSize(width: translation.width + direction.width * scale,
                      height: translation.height + direction.height * scale)
    }

    /// 画面の下に置いた欄（探すの欄・2026-11-25 判断・人間工学の案 4）を、再生器の上へ積む量（pt）。
    /// 欄と再生器の置いた所（画面全体の座標）が重なるときだけ、欄の下端が再生器の上端より `stackGap` 上に来るだけ持ち上げる。
    /// 再生器が無い・重ならない（指で上へ動かした）なら 0。欄の位置は**持ち上げる前**の所で渡す（持ち上げた所で測ると揺れる）
    static func clearance(field: CGRect, player: CGRect?) -> CGFloat {
        guard let player, !player.isEmpty, !field.isEmpty else { return 0 }
        let overlapsX = player.minX < field.maxX && player.maxX > field.minX
        let overlapsY = player.minY < field.maxY && player.maxY > field.minY
        guard overlapsX, overlapsY else { return 0 }
        return max(0, field.maxY - player.minY + stackGap)
    }

    /// 積んだときの欄と再生器の間
    static let stackGap: CGFloat = 8

    /// 読み上げの「上へ移す」「下へ移す」
    static func moved(_ spot: Spot, up: Bool) -> Spot {
        var next = spot
        next.height = min(1, max(0, spot.height + (up ? accessibilityStep : -accessibilityStep)))
        return next
    }

    /// 読み上げの「左の端へ」「右の端へ」。高さは変えない
    static func moved(_ spot: Spot, to side: Side) -> Spot {
        var next = spot
        next.side = side
        return next
    }
}

/// 置き場所を**再生の間（アプリを閉じるまで）**覚える。保存はしない（2026-10-28 判断: 次に開いたら右下から）。
/// `MusicPreviewPlayer` と同じく**メインアクタに置く**（2026-11-25 判断・Swift 6。画面の初期値もメインアクタの上で作られる）
@MainActor
final class MiniPlayerPlacementStore: ObservableObject {
    static let shared = MiniPlayerPlacementStore()
    @Published var spot = MiniPlayerPlacement.Spot.initial
    /// 全体の再生器を置いた所（画面全体の座標・引いている間の動きは入れない）。出ていないときは nil。
    /// 画面の下に欄を置いた画面（探す）が、重ならないよう欄を上へ積むのに読む（`MiniPlayerPlacement.clearance`）
    @Published var restingFrame: CGRect?
    private init() {}
}
