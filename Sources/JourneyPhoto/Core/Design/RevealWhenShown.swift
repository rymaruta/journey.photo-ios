import SwiftUI
#if os(iOS)
import UIKit
#endif

// **押して出た物を、見える所まで送る**（2026-12-22 owner「旅行プラン削除するとき見切れてる」）。
//
// 一番下の「削除」を押すと確かめの札が画面の外に開き、「削除する」が半分切れていた。送れる画面の中に物を出すときは、
// 次のどちらかを付ける。どちらも「視差効果を減らす」の設定では滑らせない。
//
// - `jpRevealsWhenShown()`: 出た物そのものに付ける（札、暦など）。画面の側の用意は要らない。`JPDeleteConfirm` には初めから付いている
// - `jpScrolls(to:whenShown:)`: 押す所から離れた所に出る失敗の文に、画面の `ScrollView`、`List`、`Form` の側へ付ける。
//   `List` と `Form` は画面の外の行を組まないので、行に付ける上の形では動かない

extension View {
    /// 画面に出たとき、自分ぜんたいが見える所まで、いちばん近い送りの枠を動かす。もう見えていれば動かさない。
    /// 下の帯、タブ、キーボードの裏も「見えていない」と数える
    /// - Parameter margin: 見える所の端との間（pt）。面のある札の中身に付けるときは、札の余白の分を足す
    func jpRevealsWhenShown(margin: Double = ScrollRevealRule.margin) -> some View {
        modifier(RevealWhenShown(margin: margin))
    }

    /// `text` が出たら、`id` を付けた行（`.id(…)`）まで送る。失敗の文が押した所から離れているときに使う
    func jpScrolls(to id: String, whenShown text: String?) -> some View {
        modifier(ScrollsWhenShown(id: id, text: text))
    }
}

private struct ScrollsWhenShown: ViewModifier {
    let id: String
    let text: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: text) { _, shown in
                guard shown != nil else { return }
                Task { @MainActor in
                    // 行が並びに入ってから送る
                    try? await Task.sleep(nanoseconds: 60_000_000)
                    // 真ん中へ合わせる（上のバーにも、下に固定した帯にも隠れない。端の行は送れる所まで）
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }
}

private struct RevealWhenShown: ViewModifier {
    let margin: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        #if os(iOS)
        content.background {
            RevealMarkerHost(margin: margin, animated: !reduceMotion)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        #else
        content
        #endif
    }
}

#if os(iOS)
/// 出た物の裏に敷く、見えない目印（同じ大きさ）。窓に載ったときに1度だけ送る
private struct RevealMarkerHost: UIViewRepresentable {
    let margin: Double
    let animated: Bool

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.backgroundColor = .clear
        marker.isUserInteractionEnabled = false
        updateUIView(marker, context: context)
        return marker
    }

    func updateUIView(_ marker: Marker, context: Context) {
        marker.margin = margin
        marker.animated = animated
    }

    final class Marker: UIView {
        var margin = ScrollRevealRule.margin
        var animated = true
        private var started = false
        private var sentTo: Double?

        /// 1回目は並びが組み上がってから、2回目は送りの動き（約 0.3 秒）のあと。
        /// 暦のように高さが後から決まる物や、送る間に出入りしたキーボードの分を2回目で合わせる
        private static let waits: [UInt64] = [60_000_000, 450_000_000]

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // 先の画面から戻ったときにも呼ばれるので、送るのは初めの1度だけ
            guard let window, !started else { return }
            started = true
            // キーボードの位置は、頼んでおいた次の組み立てから分かる
            _ = window.keyboardLayoutGuide
            Task { @MainActor [weak self] in
                for wait in Self.waits {
                    try? await Task.sleep(nanoseconds: wait)
                    guard let self, self.reveal() else { return }
                }
            }
        }

        /// 見える所まで送る。もう触らない（利用者が送り始めた、画面から外れた）なら false
        private func reveal() -> Bool {
            guard let window, let scroll = UIScrollView.jpEnclosing(self) else { return false }
            if scroll.isTracking || scroll.isDragging || scroll.isDecelerating { return false }
            guard ScrollRevealRule.mayAdjust(offset: Double(scroll.contentOffset.y), sentTo: sentTo) else { return false }
            let frame = scroll.convert(scroll.bounds, to: nil)
            let inset = scroll.adjustedContentInset
            let keyboard = window.keyboardLayoutGuide.layoutFrame
            let rect = convert(bounds, to: nil)
            let delta = ScrollRevealRule.shift(
                rowTop: Double(rect.minY), rowBottom: Double(rect.maxY),
                visibleTop: Double(frame.minY + inset.top),
                visibleBottom: ScrollRevealRule.visibleBottom(frameBottom: Double(frame.maxY), insetBottom: Double(inset.bottom),
                                                              keyboardTop: keyboard.minY > 0 ? Double(keyboard.minY) : nil),
                margin: margin)
            let target = ScrollRevealRule.clamp(offset: Double(scroll.contentOffset.y) + delta,
                                                insetTop: Double(inset.top), insetBottom: Double(inset.bottom),
                                                contentHeight: Double(scroll.contentSize.height),
                                                viewportHeight: Double(scroll.bounds.height))
            guard abs(target - Double(scroll.contentOffset.y)) > 0.5 else { return true }
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: animated)
            sentTo = target
            return true
        }
    }
}

extension UIScrollView {
    /// いちばん近い祖先の送りの枠
    static func jpEnclosing(_ view: UIView) -> UIScrollView? {
        var current = view.superview
        while let candidate = current, !(candidate is UIScrollView) { current = candidate.superview }
        return current as? UIScrollView
    }
}
#endif
