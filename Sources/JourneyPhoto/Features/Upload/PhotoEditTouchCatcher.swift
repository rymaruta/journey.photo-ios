import SwiftUI
#if os(iOS)
import UIKit
#endif

/// 編集中の写真の上で指を受ける見えない部品（2026-12-29・SPEC「拡大」）。
///
/// - **1本指の長押し**（`PhotoEditScreen.holdDelay`）で元の写真、離したら戻す。**2本目の指が触れたら長押しは取り消す**
/// - **2本指**で広げる・動かす（指の真ん中の下が動かない・`ZoomPan.step`）、**2回押し**で等倍に戻す（`allowsZoom` のときだけ）
///
/// - **1回押し**は、白い所を選んでいる間だけ受ける（`onTap`・枠の左上からの位置）。その間は2回押しを受けない
///
/// SwiftUI のジェスチャーは2本指の移動を取れず、長押しと広げる指の順も決めにくいので、UIKit の指で受ける
struct PhotoEditTouchCatcher: View {
    let allowsZoom: Bool
    let onHold: (Bool) -> Void
    /// 倍率、指の真ん中（枠の中心から）、動いた量。どれも前の回からの分
    let onZoom: (Double, CGSize, CGSize) -> Void
    let onZoomEnd: () -> Void
    let onDoubleTap: () -> Void
    var onTap: ((CGPoint) -> Void)?

    var body: some View {
        #if os(iOS)
        PhotoEditTouchHost(handlers: self)
        #else
        Color.clear
        #endif
    }
}

#if os(iOS)
struct PhotoEditTouchHost: UIViewRepresentable {
    let handlers: PhotoEditTouchCatcher

    func makeCoordinator() -> Coordinator { Coordinator(handlers) }

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        let coordinator = context.coordinator
        for recognizer in coordinator.all { view.addGestureRecognizer(recognizer) }
        view.onSecondFinger = { [weak coordinator] in coordinator?.cancelHold() }
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        context.coordinator.handlers = handlers
        let coordinator = context.coordinator
        for recognizer in coordinator.zooming { recognizer.isEnabled = handlers.allowsZoom }
        if handlers.onTap != nil { coordinator.doubleTap.isEnabled = false }
        coordinator.tap.isEnabled = handlers.onTap != nil
    }

    /// 2本目の指が触れたことを知らせる
    final class TouchView: UIView {
        var onSecondFinger: (() -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesBegan(touches, with: event)
            if (event?.touches(for: self)?.count ?? 0) > 1 { onSecondFinger?() }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var handlers: PhotoEditTouchCatcher

        init(_ handlers: PhotoEditTouchCatcher) { self.handlers = handlers }

        private lazy var hold: UILongPressGestureRecognizer = {
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = PhotoEditScreen.holdDelay
            // 指が少しずれても比べられる
            hold.allowableMovement = 40
            // 長押しのあとも、2本目の指が触れたことを `TouchView` に届ける
            hold.cancelsTouchesInView = false
            hold.delegate = self
            return hold
        }()

        private lazy var pinch: UIPinchGestureRecognizer = {
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
            pinch.cancelsTouchesInView = false
            pinch.delegate = self
            return pinch
        }()

        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.minimumNumberOfTouches = 2
            pan.maximumNumberOfTouches = 2
            pan.cancelsTouchesInView = false
            pan.delegate = self
            return pan
        }()

        fileprivate lazy var doubleTap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
            tap.numberOfTapsRequired = 2
            tap.cancelsTouchesInView = false
            tap.delegate = self
            return tap
        }()

        fileprivate lazy var tap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            return tap
        }()

        var zooming: [UIGestureRecognizer] { [pinch, pan, doubleTap] }
        var all: [UIGestureRecognizer] { [hold, tap] + zooming }

        /// いまの長押しを取り消す（受け付けを切って戻すと、系統が `.cancelled` を送る）
        func cancelHold() {
            hold.isEnabled = false
            hold.isEnabled = true
        }

        @objc private func held(_ hold: UILongPressGestureRecognizer) {
            switch hold.state {
            case .began: handlers.onHold(true)
            case .ended, .cancelled, .failed: handlers.onHold(false)
            default: break
            }
        }

        @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
            switch pinch.state {
            case .began, .changed:
                guard let view = pinch.view, pinch.numberOfTouches > 1 else { return }
                let at = pinch.location(in: view)
                handlers.onZoom(Double(pinch.scale),
                                CGSize(width: at.x - view.bounds.midX, height: at.y - view.bounds.midY), .zero)
                pinch.scale = 1
            case .ended, .cancelled, .failed: handlers.onZoomEnd()
            default: break
            }
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began, .changed:
                let moved = pan.translation(in: pan.view)
                pan.setTranslation(.zero, in: pan.view)
                handlers.onZoom(1, .zero, CGSize(width: moved.x, height: moved.y))
            case .ended, .cancelled, .failed: handlers.onZoomEnd()
            default: break
            }
        }

        @objc private func tappedTwice() { handlers.onDoubleTap() }

        @objc private func tapped(_ tap: UITapGestureRecognizer) { handlers.onTap?(tap.location(in: tap.view)) }

        /// 広げるのと動かすのは一緒に受ける。長押しの途中で2本目の指が触れたときも、長押しをやめてそのまま広げられる
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            [hold, pinch, pan].contains(gestureRecognizer) && [hold, pinch, pan].contains(other)
        }
    }
}
#endif
