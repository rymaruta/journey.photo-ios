import Foundation

/// 本を開く動き（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」）。
///
/// 離すと、背の所から表紙が手前に大きくなり（0.2 秒）、最初の見開きに替わる（0.2 秒）。そこから一冊の頁へ広がる
/// （iOS 18 の拡大の移り変わり）。**動かすのは位置・大きさ・透明度だけ**。前の引き出し・回転・めくり・はずみ（約 0.55 秒）はやめた。
/// 閉じる: 一冊の頁が見開きへ縮む → 見開きが表紙に替わる（0.16 秒）→ 表紙が背の所へ小さくなる（0.2 秒）
/// 動きを減らす設定では、表紙と見開きの動きを飛ばし、離すとすぐ一冊の頁を開く（`TripBookshelf.opensAtOnce`）
enum TripBookMotion {
    /// 表紙が手前に大きくなる長さ（はじめ速く、ゆっくり止まる）
    static let coverGrowDuration = 0.2
    /// 見開きに替わり始める時刻と長さ。見開きは 96% の大きさから
    static let spreadAt = 0.2
    static let spreadDuration = 0.2
    static let spreadFromScale = 0.96
    /// 見開きの間、棚の上に重ねる暗さ（黒の濃さ）
    static let dim = 0.8
    /// 一冊の頁へ移る時刻（ここまでが開く動き）
    static let openTotal = 0.4
    /// 一冊の頁が広がり切る（押しを受け始め、軽く振動する）までの長さ
    static let settleDuration = 0.24
    /// 閉じる: 見開きが表紙に替わる長さ、表紙が背の所へ小さくなる長さ
    static let spreadBackDuration = 0.16
    static let coverShrinkDuration = 0.2
    static var closeTotal: Double { spreadBackDuration + coverShrinkDuration }
    /// 表紙（縦 4:3）と見開き（2頁）の大きさ
    static let coverWidth: Double = 150
    static let coverHeight: Double = 200
    static var spreadWidth: Double { coverWidth * 2 }
    /// 見開きの真ん中: 見えている所の高さのこの割合（中央より少し上）
    static let stageCenterRatio = 0.45
    /// 見開きが見えている所の上下に残す余白
    static let stageMargin = 24.0
    /// 開くときの表紙の絵の長い辺の画素。横長の写真で短い辺 512 になり、高さ 200pt の表紙と見開き（3 倍の画面で 600 画素）を
    /// ほぼ粗く見せず、一冊の頁が広がる間の表紙（`TripBookCoverPhoto`）にもそのまま使える大きさ。
    /// **押さえたとき・ずらしたとき・押したときに読むだけ**で、背には持たない（背は `TripBookshelf.spineArtSize` の細い絵）。
    /// 離したら読み終えるのを待たずに動き始め、届くまでは背の細い絵（無ければ月の色）で描き、届いたら重ねて替える
    static let coverPixels = 768
    /// 背の絵を作る仕事の時間の上限（秒）。過ぎたら待たずに次の背へ（その背は月の色の無地のまま）
    static let spineLoadDeadline = 5.0
    /// 見開きの小さな写真の画素
    static let thumbPixels = 256
    /// 白い本の見開きの枠の写真の画素（横 140pt・3 倍の画面で 420 画素）
    static let planThumbPixels = 480

    /// 見開きの真ん中の高さ（棚の座標）。見えている所の中で、見開きが上下にはみ出さない所に置く
    static func stageCenterY(visibleHeight: Double, shelfTopInScroll: Double, bookHeight: Double = coverHeight) -> Double {
        let half = bookHeight / 2
        let lower = stageMargin + half
        let upper = max(lower, visibleHeight - stageMargin - half)
        let inVisible = min(max(visibleHeight * stageCenterRatio, lower), upper)
        return inVisible - shelfTopInScroll
    }

    /// 背の所の表紙の大きさ（背の高さに合わせて縮める）
    static func shelvedScale(spineHeight: Double) -> Double {
        max(0.1, min(1, spineHeight / coverHeight))
    }
}
