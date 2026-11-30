import SwiftUI
#if os(iOS)
import UIKit
#endif

/// 知らせから来たコメントを、**入力欄（「〇〇さんに返信中」の行を含む）より上の見える所に留める**（札 #541・案 B4）。
///
/// 2026-11-30 判断（Mac の回 1973・main d3f8599 の `testCommentNoticeOpensReply` の数）:
/// 返信の欄とキーボードは出ていたが、返信先のコメントは y=1006〜1024（画面の高さ 956）で、入力欄の帯の上端 505 より下に
/// 隠れていた。絵では写真が上端のまま（送れていない）。回 1466（11-18）では同じ流れでコメントが y=736 まで来ていたので、
/// 着いたときの `scrollTo(…, anchor: 上から 3 割)` は届いていた。そのあと足した「キーボードが出終わったら
/// `scrollTo(…, anchor: .bottom)`」（6412f3a）で、上端まで戻っていた。`.bottom` は送りの枠の下端に合わせるが、
/// その枠にはキーボードと入力欄の帯の分が入っていない（下端が画面の外の側にある）ので、コメントの下端が枠の下端より上＝
/// 「もう見えている」として送りを 0 に寄せていた、と読んだ（1024 の下端・956 の画面と合う）。
///
/// そこで、**位置の比べは SwiftUI の目印（anchor）に頼らず、実際の位置で行う**:
/// コメントの行の窓の中の枠と、入力欄の帯の上端（`composerTop`）・送りの枠の見える下端（`adjustedContentInset` を引いた所）の
/// 低い方を比べ、はみ出した分だけ `UIScrollView` の送りの量を動かす（`ArrivalPinRule`）。キーボードが出る動き・
/// 上の段（近くの写真など）が後から読み込まれて押し下げる動きにも付いていけるよう、着いてから `ArrivalPinRule.duration` 秒の間
/// 画面の刻みごとに確かめる。指で送り始めたらすぐやめる（利用者の送りと取り合わない）
enum ArrivalPinRule {
    /// 見える所の端とコメントの間に空ける量（pt）
    static let margin: Double = 12
    /// 着いてから確かめ続ける秒数（キーボードの出る動き 約 0.4 秒と、上の段の後からの読み込みを待つ）
    static let duration: Double = 4
    /// 上のバー（戻る・「…」）の高さ。上の安全域の下にこの分を足した所を見える上端とする
    static let barHeight: Double = 44

    /// 送りの量に足す量（正で中身を上へ送る）。行が見える所（上端 `visibleTop`・下端 `visibleBottom`、
    /// どれも同じ向きの座標）に余白ごと収まっていれば 0。行が見える高さより高ければ、行の頭を見せる
    static func shift(rowTop: Double, rowBottom: Double, visibleTop: Double, visibleBottom: Double) -> Double {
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
}

/// 留める仕事を持つ箱。**画面の `@StateObject` に置く**（`PhotoDetailPullHolder` と同じく、何も知らせない＝
/// 値が変わっても画面の `body` を描き直さない）。画面の刻み（`CADisplayLink`）の受け手になるので `NSObject`
@MainActor
final class ArrivalCommentPin: NSObject, ObservableObject {
    /// 入力欄の帯の上端（窓の中の y）。画面が `onGeometryChange` で入れる
    var composerTop: Double?

    #if os(iOS)
    fileprivate weak var row: UIView?
    private var link: CADisplayLink?
    private var startedAt: CFTimeInterval = 0
    private var settlingUntil: CFTimeInterval = 0
    #endif

    /// 着いた: ここから `ArrivalPinRule.duration` 秒の間、行を見える所に留める
    func start() {
        #if os(iOS)
        link?.invalidate()
        startedAt = CACurrentMediaTime()
        settlingUntil = 0
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        #endif
    }

    func stop() {
        #if os(iOS)
        link?.invalidate()
        link = nil
        #endif
    }

    #if os(iOS)
    @objc private func tick() {
        let now = CACurrentMediaTime()
        guard now - startedAt < ArrivalPinRule.duration else { return stop() }
        guard let row, let window = row.window, let scroll = Self.enclosingScroll(of: row) else { return }
        // 指で送り始めたら、利用者の送りを優先してやめる
        if scroll.isTracking || scroll.isDragging { return stop() }
        // 前に動かした送りが終わるまでは待つ（動いている途中の位置で比べ直さない）
        guard now >= settlingUntil else { return }
        let visible = scroll.convert(scroll.bounds, to: nil)
        let inset = scroll.adjustedContentInset
        var visibleBottom = Double(visible.maxY - inset.bottom)
        if let composerTop { visibleBottom = min(visibleBottom, composerTop) }
        let visibleTop = max(Double(visible.minY + inset.top), Double(window.safeAreaInsets.top) + ArrivalPinRule.barHeight)
        let rect = row.convert(row.bounds, to: nil)
        let delta = ArrivalPinRule.shift(rowTop: Double(rect.minY), rowBottom: Double(rect.maxY),
                                         visibleTop: visibleTop, visibleBottom: visibleBottom)
        guard abs(delta) > 0.5 else { return }
        let target = ArrivalPinRule.clamp(offset: Double(scroll.contentOffset.y) + delta,
                                          insetTop: Double(inset.top), insetBottom: Double(inset.bottom),
                                          contentHeight: Double(scroll.contentSize.height),
                                          viewportHeight: Double(scroll.bounds.height))
        guard abs(target - Double(scroll.contentOffset.y)) > 0.5 else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: true)
        settlingUntil = now + 0.35
    }

    /// いちばん近い祖先の縦の送り（写真の詳細の `ScrollView`）
    fileprivate static func enclosingScroll(of view: UIView) -> UIScrollView? {
        var current = view.superview
        while let candidate = current, !(candidate is UIScrollView) { current = candidate.superview }
        return current as? UIScrollView
    }
    #endif
}

/// 留めるコメントの行の裏に置く、見えない目印（押せない）。窓に載ったら箱に自分を渡す
struct ArrivalPinAnchor: View {
    let pin: ArrivalCommentPin

    var body: some View {
        #if os(iOS)
        ArrivalPinAnchorHost(pin: pin)
        #else
        Color.clear
        #endif
    }
}

#if os(iOS)
private struct ArrivalPinAnchorHost: UIViewRepresentable {
    let pin: ArrivalCommentPin

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.backgroundColor = .clear
        marker.isUserInteractionEnabled = false
        marker.pin = pin
        return marker
    }

    func updateUIView(_ marker: Marker, context: Context) {
        marker.pin = pin
        if marker.window != nil { pin.row = marker }
    }

    final class Marker: UIView {
        weak var pin: ArrivalCommentPin?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { pin?.row = self }
        }
    }
}
#endif
