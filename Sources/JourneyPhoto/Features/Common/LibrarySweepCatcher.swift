import SwiftUI
#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

/// 長押しした写真の控え（`LibrarySweep.Held`）。マスのボタンと指の受け手が同じ物を見る。変わっても描き直さない
@MainActor
final class LibrarySweepHold {
    private var held: LibrarySweep.Held?

    func began(_ id: String) { held = LibrarySweep.Held(id: id, endedAt: nil) }
    func ended() { held?.endedAt = ProcessInfo.processInfo.systemUptime }
    func swallows(_ id: String) -> Bool { held?.swallows(id, now: ProcessInfo.processInfo.systemUptime) ?? false }
}

/// 写真の一覧（`LibraryGrid`）の升目の裏に置き、**長押ししてなぞる指**を受ける見えない部品。決まりは `LibrarySweep`。
///
/// 縦の送り（`UIScrollView`）に UIKit の長押しを1本足す（`SpineSlideCatcher`、`DetailPullCatcher` と同じ形）。
/// SwiftUI の長押しと払いを重ねると、縦の送りを奪うか、送りが先に始まって取り消される:
/// - 長押しと決まるまでは何もしない。先に動いた指は、縦の送りと、投稿とストーリーの払いのもの
/// - 長押しが始まったら、その指では一覧を送らない。選ぶ形になるので、投稿とストーリーも替わらない（`CreateFlow.canSwitch`）
/// - 読み上げの人は受けない。今の「選択」と1枚ずつの押し方のまま
struct LibrarySweepCatcher: View {
    let items: [StoryLibraryRules.Item]
    let marked: [String]
    let limit: Int
    let columns: Int
    /// 先頭の、写真でないマスの数（カメラ、構図）
    let lead: Int
    let isEnabled: Bool
    let hold: LibrarySweepHold
    /// 印が変わった（選んだ順）
    let onMarks: ([String]) -> Void

    var body: some View {
        #if os(iOS)
        LibrarySweepHost(handlers: self)
        #else
        Color.clear
        #endif
    }
}

#if os(iOS)
/// マスのボタンなど、ほかの指の操作に止められない長押し（`SpineHoldRecognizer` と同じ理由。何もしないと始まらないことがある）。
/// 送りや払いのパンが先に始まったときだけは譲る
final class LibraryHoldRecognizer: UILongPressGestureRecognizer {
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        preventingGestureRecognizer is UIPanGestureRecognizer
    }
}

struct LibrarySweepHost: UIViewRepresentable {

    let handlers: LibrarySweepCatcher

    func makeCoordinator() -> Coordinator { Coordinator(handlers: handlers) }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.backgroundColor = .clear
        probe.isUserInteractionEnabled = false
        probe.coordinator = context.coordinator
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        context.coordinator.handlers = handlers
        context.coordinator.attach(to: probe)
    }

    static func dismantleUIView(_ probe: Probe, coordinator: Coordinator) {
        coordinator.detach()
    }

    /// 升目と同じ大きさの見えない板（指の下のマスを数えるため）
    final class Probe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: self)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        var handlers: LibrarySweepCatcher
        private weak var probe: UIView?
        private weak var host: UIScrollView?
        private var sweep: LibrarySweep?
        /// いちばん最後に渡した印（変わったときだけ渡す）
        private var sent: [String] = []
        /// 指の場所（窓の座標）と、なぞり始めてからのいちばん上と下
        private var finger: CGPoint = .zero
        private var highest: CGFloat = 0
        private var lowest: CGFloat = 0
        /// 長押しした高さ（窓の座標）と、触れた写真（写真の外に触れたら nil）
        private var start: CGFloat = 0
        private var touched: String?
        /// 端で一覧を送る時計（端に指がある間だけ動く。この箱をつかむので、終わりに必ず止める）
        private var link: CADisplayLink?

        private lazy var press: LibraryHoldRecognizer = {
            let press = LibraryHoldRecognizer(target: self, action: #selector(pressed(_:)))
            press.minimumPressDuration = LibrarySweep.holdSeconds
            press.delegate = self
            return press
        }()

        init(handlers: LibrarySweepCatcher) {
            self.handlers = handlers
            super.init()
        }

        /// いちばん近い祖先の `UIScrollView`（一覧の縦の送り）に付ける
        func attach(to probe: UIView) {
            self.probe = probe
            guard probe.window != nil else { detach(); return }
            var view = probe.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            guard let scroll = view as? UIScrollView else { detach(); return }
            guard scroll !== host || press.view !== scroll else { return }
            detach()
            scroll.addGestureRecognizer(press)
            host = scroll
        }

        func detach() {
            finish()
            press.view?.removeGestureRecognizer(press)
            host = nil
        }

        @objc private func pressed(_ recognizer: LibraryHoldRecognizer) {
            switch recognizer.state {
            case .began: begin(recognizer)
            case .changed:
                finger = recognizer.location(in: nil)
                highest = min(highest, finger.y)
                lowest = max(lowest, finger.y)
                follow()
                updateLink()
            case .ended:
                finger = recognizer.location(in: nil)
                follow()
                finish()
            case .cancelled, .failed: finish()
            default: break
            }
        }

        private func begin(_ recognizer: LibraryHoldRecognizer) {
            guard let touched, let index = item(at: recognizer.location(in: probe)),
                  let started = LibrarySweep(at: index, items: handlers.items, marked: handlers.marked,
                                             limit: handlers.limit) else { return }
            // この指では、もう一覧を送らせない（入れ直すと、次の指からはいつもどおり送れる）
            host?.panGestureRecognizer.isEnabled = false
            host?.panGestureRecognizer.isEnabled = true
            finger = recognizer.location(in: nil)
            start = finger.y
            highest = finger.y
            lowest = finger.y
            sweep = started
            handlers.hold.began(touched)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            send(started.marks)
        }

        /// 指の下の写真までの印にする。並びが途中で変わったら（写真が増えた、読み込みが始まった）そこでやめる
        private func follow() {
            guard var next = sweep, let probe else { return }
            guard handlers.isEnabled, handlers.items == next.items else { finish(); return }
            var reach = finger
            if let shown = shownFrame {
                reach.y = CGFloat(LibrarySweep.visible(y: Double(finger.y), start: Double(start),
                                                       top: Double(shown.minY), bottom: Double(shown.maxY - 1)))
            }
            let point = probe.convert(reach, from: nil)
            guard let index = cells(probe).nearest(x: Double(point.x), y: Double(point.y)), index != next.current else { return }
            next.move(to: index)
            sweep = next
            let marks = next.marks
            if marks != sent { send(marks) }
        }

        private func send(_ marks: [String]) {
            sent = marks
            handlers.onMarks(marks)
        }

        private func finish() {
            link?.invalidate()
            link = nil
            guard sweep != nil else { return }
            sweep = nil
            handlers.hold.ended()
        }

        private func cells(_ probe: UIView) -> LibrarySweep.Cells {
            LibrarySweep.Cells(width: Double(probe.bounds.width), height: Double(probe.bounds.height),
                               columns: handlers.columns, spacing: Double(WebTheme.gridSpacing),
                               lead: handlers.lead, count: handlers.items.count)
        }

        /// 升目の中の点の下の写真
        private func item(at point: CGPoint) -> Int? {
            guard let probe else { return nil }
            return cells(probe).item(x: Double(point.x), y: Double(point.y))
        }

        // MARK: 端で送る

        /// 見えている一覧の枠（窓の座標）
        private var shownFrame: CGRect? {
            guard let host, let superview = host.superview else { return nil }
            return superview.convert(host.frame, to: nil).inset(by: host.adjustedContentInset)
        }

        /// いまの指の場所で送る速さ（送らないなら 0）
        private var velocity: Double {
            guard let sweep, let shown = shownFrame else { return 0 }
            let top = shown.minY
            let speed = LibrarySweep.edgeVelocity(y: Double(finger.y - top),
                                                  height: Double(shown.height),
                                                  highest: Double(highest - top), lowest: Double(lowest - top))
            return speed != 0 && sweep.canScroll(speed) ? speed : 0
        }

        private func updateLink() {
            guard velocity != 0 else {
                link?.invalidate()
                link = nil
                return
            }
            guard link == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        @objc private func tick(_ link: CADisplayLink) {
            guard let host else { finish(); return }
            // 止まりのあとでまとめて飛ばないように、1回に進むのは 0.05 秒ぶんまで
            let step = CGFloat(velocity * min(link.targetTimestamp - link.timestamp, 0.05))
            let top = -host.adjustedContentInset.top
            let bottom = max(top, host.contentSize.height - host.bounds.height + host.adjustedContentInset.bottom)
            let y = min(max(host.contentOffset.y + step, top), bottom)
            guard y != host.contentOffset.y else { updateLink(); return }
            host.contentOffset.y = y
            follow()
            updateLink()
        }

        // MARK: 受ける指

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard handlers.isEnabled, host?.isDecelerating != true else { return false }   // 流れている一覧を止めた指
            guard !UIAccessibility.isVoiceOverRunning, !UIAccessibility.isSwitchControlRunning else { return false }
            if gestureRecognizer.numberOfTouches == 0 {   // 2本目の指では替えない
                touched = item(at: touch.location(in: probe)).map { handlers.items[$0].id }
            }
            return true
        }

        /// 写真の上で押したときだけ（カメラのマスや、空いた所では始めない）
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            handlers.isEnabled && touched != nil && item(at: gestureRecognizer.location(in: probe)) != nil
        }
    }
}
#endif
