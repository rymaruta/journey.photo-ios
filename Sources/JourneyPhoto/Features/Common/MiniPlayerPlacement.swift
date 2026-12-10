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
    /// 動き始めるまでに指が進む距離（pt）。**長押しは要らない。普通に引けば動く。**
    /// 2026-10-28 判断（owner 実機で動かせなかった）: #395 は 0.2 秒の長押しのあとに引く形にしたが、owner は普通に引いて
    /// 動かせなかった（長押しが済む前に指が動くと長押しが外れる）。再生器の上から始めたスクロールで誤って動く件は、
    /// 始まりの距離を標準（10）より少し大きい 12 にして軽減する。停止ボタンのタップは 12pt 動かないので引きにならず、そのまま効く
    static let dragStartDistance: CGFloat = 12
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

/// 指で引いている間の量と、離したときの行き先（画面を持たない・単体テスト用）。
///
/// 2026-12-10 判断（owner 1.4.8「まだ音楽のところ滑らかに移動ができてない」・2回目の直し）:
/// 1.4.8 までは SwiftUI の `DragGesture` で `@State` の量を毎フレーム書き、再生器の `body`・`GeometryReader`・
/// 置き場所（`.position`）・読み上げの枠・指の受け口を毎フレーム組み直していた。1回目（1.4.8）は中身を別の型に分けたが、
/// 指に付いて動く間の組み直しそのものは残り、実機で滑らかにならなかった。
/// **引いている間は SwiftUI に何も知らせない。** 指の量は UIKit のパンで受け、描く層の位置（`transform`）だけを動かす
/// （`MiniPlayerDragHost`）。SwiftUI へ知らせるのは、持ち上げた・下ろした（影の出入り。縮みは UIKit の層で付ける）と、
/// 離したあとの置き場所だけ。この型は「どの指の知らせで何をするか」を決める。描く層を動かす命令（`Step.move`）は SwiftUI の値を書かない
struct MiniPlayerDrag: Equatable {

    /// 指の知らせ1回で行うこと
    enum Step: Equatable {
        /// まだ始まりの距離（`MiniPlayerPlacement.dragStartDistance`）に届かない。何もしない
        case wait
        /// 届いた。持ち上げて（影は SwiftUI へ1回だけ知らせる・縮みは UIKit の層）、このずれに置く
        case lift(CGSize)
        /// 指に付いて動く。描く層の位置だけを替える（SwiftUI へは知らせない）
        case move(CGSize)
    }

    /// 離したときの行き先
    enum Release: Equatable {
        /// 置き場所へ寄せる。`from` は寄せる先の中心から見た、いま見えている所のずれ。`velocity` はばねの初速
        case place(MiniPlayerPlacement.Spot, from: CGSize, velocity: Double)
        /// 下へ払って消す。`to` は置いた所の中心から見た送り先のずれ
        case dismiss(to: CGSize, velocity: Double)
    }

    /// 掴んだときに、寄る途中で残っていたずれ（寄っている最中に掴み直した）
    private(set) var carried: CGSize = .zero
    /// 始まりの距離を越えて、指に付いて動いているか
    private(set) var engaged = false
    /// いまのずれ（置いた所の中心から）
    private(set) var offset: CGSize = .zero
    /// 指の位置を受けた回数（UI テストの事実取り `MiniPlayerDragProbe`）
    private(set) var fingerUpdates = 0

    /// 指が触れて動き出した。`carried` は、そのとき見えていたずれ（寄る途中なら途中の所）
    mutating func begin(carried: CGSize) {
        self = MiniPlayerDrag()
        self.carried = carried
        offset = carried
    }

    /// 指が動いた。`translation` は触れた所からの量
    mutating func change(translation: CGSize) -> Step {
        fingerUpdates += 1
        let next = CGSize(width: carried.width + translation.width, height: carried.height + translation.height)
        guard engaged else {
            guard (translation.width * translation.width + translation.height * translation.height).squareRoot()
                    >= MiniPlayerPlacement.dragStartDistance else { return .wait }
            engaged = true
            offset = next
            return .lift(next)
        }
        offset = next
        return .move(next)
    }

    /// 離した（取り消しは `velocity` 0 で、始まらなかったときと同じく今の置き場所へ戻す）。
    /// 行き先の決まりは `MiniPlayerPlacement.settle`。勢いの見込みは UIKit の送りの止まり方（`PhotoDetailPull.projectionSeconds`）
    func release(spot: MiniPlayerPlacement.Spot, velocity: CGSize, container: CGSize, barSize: CGSize,
                 cancelled: Bool = false) -> Release {
        let start = MiniPlayerPlacement.center(of: spot, container: container, barSize: barSize)
        guard engaged, !cancelled else {
            return .place(spot, from: offset, velocity: 0)
        }
        let seconds = CGFloat(PhotoDetailPull.projectionSeconds)
        let predicted = CGSize(width: offset.width + velocity.width * seconds,
                               height: offset.height + velocity.height * seconds)
        switch MiniPlayerPlacement.settle(from: spot, translation: offset, predicted: predicted,
                                          container: container, barSize: barSize) {
        case .dismiss:
            let target = MiniPlayerPlacement.dismissTranslation(from: spot, translation: offset, predicted: predicted,
                                                                container: container, barSize: barSize)
            let travel = CGSize(width: target.width - offset.width, height: target.height - offset.height)
            return .dismiss(to: target,
                            velocity: MiniPlayerPlacement.springVelocity(fingerVelocity: velocity, travel: travel))
        case .place(let next):
            let landing = MiniPlayerPlacement.center(of: next, container: container, barSize: barSize)
            let from = CGSize(width: start.x + offset.width - landing.x, height: start.y + offset.height - landing.y)
            let travel = CGSize(width: -from.width, height: -from.height)
            return .place(next, from: from,
                          velocity: MiniPlayerPlacement.springVelocity(fingerVelocity: velocity, travel: travel))
        }
    }

    /// 指の受け口（パン）を始めてよいか。触れた所から始まりの距離（`MiniPlayerPlacement.dragStartDistance`）まで動いたら。
    /// 2026-12-10 判断（確かめ役の指摘）: UIKit のパンは 12pt より手前（およそ 10pt）で始まり、始まると中の停止ボタン・
    /// Apple Music のリンクの押しを取り消す。届くまではパンに指を渡さない（`MiniPlayerPan`）。少しずれて押しても止まる
    static func startsPan(from start: CGPoint, to point: CGPoint) -> Bool {
        let dx = point.x - start.x, dy = point.y - start.y
        return (dx * dx + dy * dy).squareRoot() >= MiniPlayerPlacement.dragStartDistance
    }

    /// いま見えているずれ。**動きが付いている間だけ**画面に出ている途中の値（`presentation`）を読み、
    /// それ以外は層の値を読む（動いていない層の `presentation` は1こま前の値のことがある・確かめ役の指摘）
    static func visibleOffset(model: CGSize, presented: CGSize?, animating: Bool) -> CGSize {
        guard animating, let presented else { return model }
        return presented
    }

    /// 寄っている最中のバーに触れたか。動きが付いている間は、見えている枠（`presentation` の枠）で判定する
    /// （層の値は行き先なので、見えているバーを掴めない・確かめ役の指摘）。動いていなければ判定しない（ふつうの当たり）
    static func touchesMovingBar(_ point: CGPoint, presentedFrame: CGRect?, animating: Bool) -> Bool {
        guard animating, let presentedFrame else { return false }
        return presentedFrame.contains(point)
    }

    /// SwiftUI が置き場所を動かした（離したあとの寄せ・読み上げの「上へ移す」など）とき、見えている所を変えずに
    /// 寄せ始めるずれ。`shown` はいま見えているずれ、`oldBase`・`newBase` は動かす前と後の中心
    static func handoff(shown: CGSize, oldBase: CGPoint, newBase: CGPoint) -> CGSize {
        CGSize(width: shown.width + oldBase.x - newBase.x, height: shown.height + oldBase.y - newBase.y)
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
