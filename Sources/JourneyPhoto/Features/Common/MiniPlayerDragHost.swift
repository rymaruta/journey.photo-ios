import SwiftUI
#if os(iOS)
import UIKit
// パンの子クラスで指の知らせ（`touchesMoved` など）を上書きする
import UIKit.UIGestureRecognizerSubclass

/// 全体の再生器（`MiniPlayerBar`）を指で動かす器。
///
/// 2026-12-10 判断（owner 1.4.8「まだ音楽のところ滑らかに移動ができてない」・2回目の直し）:
/// 1.4.8 までは SwiftUI の `DragGesture` が指の知らせのたびに `@State` の量を書き、再生器の `body`・`GeometryReader`・
/// 置き場所（`.position`）・指の受け口・読み上げの枠を毎フレーム組み直していた。指に付いて動く間の仕事が、
/// 指の知らせ1回ごとに SwiftUI の描き直しの1周になる形そのものが、引いている間のカクつきのもと。
/// **引いている間は SwiftUI に何も知らせない。** 指は UIKit のパン（`UIPanGestureRecognizer` の子 `MiniPlayerPan`）で受け、
/// 描く層（`carrier`）の `transform` だけを替える（中身の絵・字の影は描き直さない）。SwiftUI へ知らせるのは:
/// - 持ち上げた・下ろした（影の出入り）: 1回の引きで2回
/// - 離したあとの置き場所（`MiniPlayerPlacementStore.spot`）: 1回。SwiftUI が器を新しい所へ動かしたら
///   （`update`）、見えている所を変えずに、そこからばねで寄せる（`MiniPlayerDrag.handoff`）
///
/// 見た目と決まりは前のまま: 置き場所の計算（`MiniPlayerPlacement`）、始まりの距離 12pt、縮み 0.96 と影（0.18 秒）、
/// 離した速さを初速にした寄せ、下へ払うと画面の外へ送ってから止める（払った曲だけ）、掴んだ合図の軽い震え、
/// 「動きを減らす」なら縮めず動かさない、読み上げの移動の操作（中身の `accessibilityAction`）
struct MiniPlayerDragHost: UIViewRepresentable {

    let face: MiniPlayerFloatingFace
    let layout: MiniPlayerDragLayout

    func makeUIView(context: Context) -> MiniPlayerDragView {
        MiniPlayerDragView(face: face, layout: layout)
    }

    func updateUIView(_ view: MiniPlayerDragView, context: Context) {
        view.update(face: face, layout: layout)
    }

    /// 幅は外の `.frame(width:)`、高さは中身に合わせる（文字の大きさで変わる）
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MiniPlayerDragView, context: Context) -> CGSize? {
        uiView.fittingSize(width: proposal.width ?? layout.barSize.width)
    }
}

/// `MiniPlayerDragHost` の UIKit の部分。大きさは再生器と同じ（SwiftUI が置いた所に置く）
final class MiniPlayerDragView: UIView {

    /// 指に付いて動く層。位置のずれ（`transform` の平行移動）だけを替える
    private let carrier = UIView()
    /// 中身（SwiftUI）。持ち上げの縮みはこの層の `transform`
    private let host: UIHostingController<MiniPlayerFloatingFace>
    private var face: MiniPlayerFloatingFace
    private var layout: MiniPlayerDragLayout
    /// 引いている間の量と、離したときの行き先（画面を持たない・単体テストあり）
    private var drag = MiniPlayerDrag()
    /// 離した指の速さ（pt／秒）。置き場所を書いて SwiftUI が器を動かしたとき（`update`）に、寄せるばねの初速にする
    private var releaseVelocity: CGSize?
    /// 下へ払って外へ送っている間（送り終えたら止める）
    private var dismissing = false
    /// 払った時の曲（送っている間に次の曲が始まっていたら、そちらは止めない・`MiniPlayerBar.stopsAfterDismiss`）
    private var flungSong: Photo.Song?
    /// 動き始めた瞬間の軽い震え（掴んだ合図）
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    /// UI テストの事実取りの見えない要素（`MiniPlayerDragProbe`・Debug で頼まれたときだけ）
    private var probe: UIView?

    init(face: MiniPlayerFloatingFace, layout: MiniPlayerDragLayout) {
        self.face = face
        self.layout = layout
        host = UIHostingController(rootView: face)
        super.init(frame: .zero)
        backgroundColor = .clear
        carrier.backgroundColor = .clear
        host.view.backgroundColor = .clear
        // 再生器は安全領域の内側に置く。中身に安全領域やキーボードの余白を足させない
        host.safeAreaRegions = []
        addSubview(carrier)
        carrier.addSubview(host.view)
        let pan = MiniPlayerPan(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        carrier.addGestureRecognizer(pan)
        if MiniPlayerDragProbe.isOn {
            let probe = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
            probe.isUserInteractionEnabled = false
            probe.isAccessibilityElement = true
            probe.accessibilityIdentifier = MiniPlayerDragProbe.identifier
            probe.accessibilityValue = "none"
            addSubview(probe)
            self.probe = probe
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 置き方

    override func layoutSubviews() {
        super.layoutSubviews()
        // `transform` を持つ層は `frame` でなく `bounds` と `center` で置く
        carrier.bounds = CGRect(origin: .zero, size: bounds.size)
        carrier.center = CGPoint(x: bounds.midX, y: bounds.midY)
        host.view.bounds = carrier.bounds
        host.view.center = CGPoint(x: carrier.bounds.midX, y: carrier.bounds.midY)
    }

    /// 中身の高さ（幅を決めて測る）
    func fittingSize(width: CGFloat) -> CGSize {
        let fit = host.sizeThatFits(in: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        return CGSize(width: width, height: fit.height)
    }

    /// 窓に載った・外れたときに、中身の画面を親の画面の子にする（中身の出入りの知らせと環境を正しく受けるため）
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            if host.parent != nil {
                host.willMove(toParent: nil)
                host.removeFromParent()
            }
            return
        }
        // 引いている間、描く層は器の枠の外へ出る。器を包む SwiftUI の入れ物で切らない（既定で切らないが、念のため）
        superview?.clipsToBounds = false
        guard host.parent == nil, let parent = nearestController else { return }
        parent.addChild(host)
        host.didMove(toParent: parent)
    }

    private var nearestController: UIViewController? {
        var responder: UIResponder? = next
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }

    /// 寄せる動きが付いているか（払って外へ送っている間は数えない・そのときは触れない）
    private var settling: Bool {
        !dismissing && !(carrier.layer.animationKeys() ?? []).isEmpty
    }

    /// 寄っている最中に見えているバー（器の枠の外にもいる）に触れたか
    private func touchesMovingBar(_ point: CGPoint) -> Bool {
        MiniPlayerDrag.touchesMovingBar(point, presentedFrame: carrier.layer.presentation()?.frame, animating: settling)
    }

    /// 寄っている最中は、見えているバーの所も器の中として受ける
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || touchesMovingBar(point)
    }

    /// 寄っている最中に見えているバーに触れたら、掴み直せるよう指の受け口（`carrier`）へ渡す。
    /// 再生器の外（引いている間の、元の置き場所の空いた所）は下の画面へ通す
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if isUserInteractionEnabled, carrier.isUserInteractionEnabled, touchesMovingBar(point) { return carrier }
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    /// SwiftUI から（曲・置き場所・高さが変わったときだけ。引いている間は呼ばれない）
    func update(face next: MiniPlayerFloatingFace, layout nextLayout: MiniPlayerDragLayout) {
        // 曲が替わったら、払って外へ送っていた途中を捨てる（2026-12-10 判断・確かめ役の指摘）。
        // 送っている間に曲が自然に終わって次の曲が始まると、次の曲のバーが画面の外に残る
        if dismissing, next.song != face.song { cancelDismiss() }
        // 持ち上げ中かは、この器が決める
        var shown = next
        shown.lifted = face.lifted
        if shown != face {
            face = shown
            host.rootView = shown
        }
        let old = layout
        layout = nextLayout
        // 置き場所が変わった（離したあと・読み上げの「上へ移す」など）。器は新しい所へ動いたので、
        // 見えている所を変えずに、そこから寄せる。高さ・枠の大きさだけが変わったときは前と同じく置き直すだけ
        guard old.spot != nextLayout.spot, !dismissing, !drag.engaged else { return }
        let from = MiniPlayerDrag.handoff(shown: shownOffset, oldBase: old.base, newBase: nextLayout.base)
        let travel = CGSize(width: -from.width, height: -from.height)
        let velocity = releaseVelocity.map { MiniPlayerPlacement.springVelocity(fingerVelocity: $0, travel: travel) } ?? 0
        releaseVelocity = nil
        settle(from: from, velocity: velocity)
    }

    // MARK: - 指

    @objc private func panned(_ pan: MiniPlayerPan) {
        guard !dismissing else { return }
        switch pan.state {
        case .began:
            // 寄っている最中に掴み直したら、見えている所から続ける（元の所へ飛ばない）
            let carried = shownOffset
            carrier.layer.removeAllAnimations()
            carrier.transform = CGAffineTransform(translationX: carried.width, y: carried.height)
            drag.begin(carried: carried)
            MiniPlayerDragProbe.reset()
            feedback.prepare()
            follow(pan)
        case .changed:
            follow(pan)
        case .ended:
            finish(pan, cancelled: false)
        case .cancelled, .failed:
            // 取り消された（電話が来た等）ときは今の置き場所へ戻す
            finish(pan, cancelled: true)
        default:
            break
        }
    }

    /// 指に付いて動く。**描く層の位置だけ**（SwiftUI の値は書かない）
    private func follow(_ pan: MiniPlayerPan) {
        // 量は触れた所から、窓の座標で測る（パンが始まった所からでなく。動く物の座標でも測らない）
        guard let translation = pan.translationFromTouch else { return }
        switch drag.change(translation: translation) {
        case .wait:
            break
        case .lift(let offset):
            setLifted(true)
            carrier.transform = CGAffineTransform(translationX: offset.width, y: offset.height)
        case .move(let offset):
            carrier.transform = CGAffineTransform(translationX: offset.width, y: offset.height)
        }
    }

    private func finish(_ pan: MiniPlayerPan, cancelled: Bool) {
        let speed = pan.velocity(in: nil)
        let fingerVelocity = CGSize(width: speed.x, height: speed.y)
        let outcome = drag.release(spot: layout.spot, velocity: fingerVelocity, container: layout.container,
                                   barSize: layout.barSize, cancelled: cancelled)
        let fingerUpdates = drag.fingerUpdates
        drag = MiniPlayerDrag()
        setLifted(false)
        switch outcome {
        case .dismiss(let target, let velocity):
            dismiss(to: target, velocity: velocity)
        case .place(let spot, let from, let velocity):
            if spot == layout.spot {
                // 置き場所は同じ（SwiftUI は器を動かさない）。見えている所から寄せる
                settle(from: from, velocity: velocity)
            } else {
                // 置き場所を書く。SwiftUI が器を新しい所へ動かしたとき（`update`）に、見えている所から寄せる
                releaseVelocity = fingerVelocity
                MiniPlayerPlacementStore.shared.spot = spot
            }
        }
        probe?.accessibilityValue = MiniPlayerDragProbe.summary(fingerUpdates: fingerUpdates)
    }

    // MARK: - 動き

    /// いま見えているずれ（寄っている最中なら途中の所）。動きが付いているときだけ `presentation` を読む
    private var shownOffset: CGSize {
        let model = carrier.transform
        let presented = carrier.layer.presentation()?.affineTransform()
        return MiniPlayerDrag.visibleOffset(model: CGSize(width: model.tx, height: model.ty),
                                            presented: presented.map { CGSize(width: $0.tx, height: $0.ty) },
                                            animating: !(carrier.layer.animationKeys() ?? []).isEmpty)
    }

    /// 持ち上げる・下ろす。影は中身（SwiftUI）に1回だけ知らせ、縮みはこの器の層で付ける。「動きを減らす」なら縮めない
    private func setLifted(_ lifted: Bool) {
        guard face.lifted != lifted else { return }
        face.lifted = lifted
        host.rootView = face
        if lifted { feedback.impactOccurred() }
        let scale: CGFloat = lifted && !face.reduceMotion ? MiniPlayerBar.liftedScale : 1
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        guard !face.reduceMotion else {
            host.view.transform = transform
            return
        }
        UIView.animate(withDuration: MiniPlayerBar.liftDuration, delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
            MainActor.assumeIsolated { self.host.view.transform = transform }
        }
    }

    /// `from`（置いた所の中心から見たずれ）から置いた所へ、離した速さを初速にして寄せる
    private func settle(from offset: CGSize, velocity: Double) {
        carrier.layer.removeAllAnimations()
        carrier.transform = CGAffineTransform(translationX: offset.width, y: offset.height)
        guard offset != .zero else { return }
        guard !face.reduceMotion else {
            carrier.transform = .identity
            return
        }
        UIView.animate(withDuration: MiniPlayerBar.settleDuration, delay: 0,
                       usingSpringWithDamping: CGFloat(MiniPlayerBar.settleDamping),
                       initialSpringVelocity: CGFloat(velocity),
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            MainActor.assumeIsolated { self.carrier.transform = .identity }
        }
    }

    /// 下へ払って消す。停止ボタンと同じ結果。払った向きのまま画面の外まで送ってから止める。置き場所は覚えたまま
    private func dismiss(to target: CGSize, velocity: Double) {
        let player = MusicPreviewPlayer.shared
        guard !face.reduceMotion else {
            // 「動きを減らす」: 動かさずに止める（器ごと消える）
            player.stop()
            return
        }
        flungSong = player.playingSong
        dismissing = true
        carrier.isUserInteractionEnabled = false
        UIView.animate(withDuration: MiniPlayerBar.settleDuration, delay: 0,
                       usingSpringWithDamping: CGFloat(MiniPlayerBar.settleDamping),
                       initialSpringVelocity: CGFloat(velocity),
                       options: [.beginFromCurrentState]) {
            MainActor.assumeIsolated {
                self.carrier.transform = CGAffineTransform(translationX: target.width, y: target.height)
            }
        } completion: { _ in
            MainActor.assumeIsolated { self.finishDismiss() }
        }
    }

    private func finishDismiss() {
        guard dismissing else { return }
        dismissing = false
        carrier.isUserInteractionEnabled = true
        let player = MusicPreviewPlayer.shared
        let flung = flungSong
        flungSong = nil
        if MiniPlayerBar.stopsAfterDismiss(flung: flung, playingNow: player.playingSong) {
            // 止めると器ごと消える。位置は戻さない（戻すと、消える前に元の場所へ一瞬出る）
            player.stop()
            return
        }
        // 送っている間に次の曲が始まっていた: 覚えた置き場所に出し直す
        carrier.transform = .identity
    }

    /// 送っている途中で曲が替わった。送りをやめて覚えた置き場所に戻す
    private func cancelDismiss() {
        dismissing = false
        flungSong = nil
        carrier.layer.removeAllAnimations()
        carrier.transform = .identity
        carrier.isUserInteractionEnabled = true
    }
}

/// 始まりの距離（12pt）まで動くまで指を受け取らないパン（2026-12-10 判断・確かめ役の指摘）。
/// UIKit のパンはおよそ 10pt で始まり、始まると中の停止ボタン・Apple Music のリンクの押しを取り消す
/// （`cancelsTouchesInView`）。届くまでは `touchesMoved` をパンに渡さないので、少しずれて押してもボタンが効く。
/// 届いたら渡す（量は触れた所から測るので、届いた所から指に付いて動く）
final class MiniPlayerPan: UIPanGestureRecognizer {

    /// 触れた所（窓の座標）
    private var start: CGPoint?

    /// 触れた所からの量（窓の座標）。始まりの距離の間に渡さなかった分も含む（届いた所から指に付いて動く）
    var translationFromTouch: CGSize? {
        guard let start else { return nil }
        let point = location(in: nil)
        return CGSize(width: point.x - start.x, height: point.y - start.y)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, start == nil { start = touches.first?.location(in: nil) }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, let start, let point = touches.first?.location(in: nil),
           !MiniPlayerDrag.startsPan(from: start, to: point) {
            return
        }
        super.touchesMoved(touches, with: event)
    }

    override func reset() {
        super.reset()
        start = nil
    }
}
#endif
