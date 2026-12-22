import Foundation

/// 押して出た物（削除の確かめの札、暦、知らせから来たコメントなど）を、送れる画面の**見える所**へ送る量の決まり。
///
/// 使う所: `View.jpRevealsWhenShown()`（出たら自分を見える所へ送る）と `ArrivalCommentPin`（知らせから来たコメントを留める）。
/// 座標はどれも同じ向き（窓の中の y）。2026-12-22 に `ArrivalPinRule` から移した
enum ScrollRevealRule {
    /// 見える所の端と、出た物の間に空ける量（pt）
    static let margin: Double = 16

    /// 見える所の下端。送りの枠の下端から下の余白（下の帯やタブ）を引いた所と、キーボードの上端の、高い方
    static func visibleBottom(frameBottom: Double, insetBottom: Double, keyboardTop: Double?) -> Double {
        min(frameBottom - insetBottom, keyboardTop ?? .greatestFiniteMagnitude)
    }

    /// 送りの量に足す量（正で中身を上へ送る）。見える所に余白ごと収まっていれば 0（動かさない）。
    /// 見える高さより高ければ、下端ではなく頭を見せる
    static func shift(rowTop: Double, rowBottom: Double, visibleTop: Double, visibleBottom: Double,
                      margin: Double = ScrollRevealRule.margin) -> Double {
        let top = visibleTop + margin
        let bottom = visibleBottom - margin
        if rowTop >= top, rowBottom <= bottom { return 0 }
        // 上に外れた行は頭を上端へ（いちばん少ない動き）。下に外れた行は下端を下端へ、ただし頭が上に外れるなら頭を上端へ
        guard rowTop >= top else { return rowTop - top }
        return min(rowBottom - bottom, rowTop - top)
    }

    /// 送れる範囲に収める（上は上の余白の分まで、下は中身の終わり＋下の余白まで）
    static func clamp(offset: Double, insetTop: Double, insetBottom: Double,
                      contentHeight: Double, viewportHeight: Double) -> Double {
        let lowest = -insetTop
        let highest = max(lowest, contentHeight + insetBottom - viewportHeight)
        return min(max(offset, lowest), highest)
    }

    /// 2回目の確かめをしてよいか。1回目に送った所（`sentTo`）から動いていたら、利用者が送ったので触らない
    static func mayAdjust(offset: Double, sentTo: Double?) -> Bool {
        guard let sentTo else { return true }
        return abs(offset - sentTo) <= 1
    }
}
