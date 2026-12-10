import SwiftUI
#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

/// 浮いている背（`SpineSlideCatcher` が書き、背の枠 `BookSpineSlot` だけが見張る）。
/// **棚の `@State` に置かない**——ずらすたびに棚ぜんぶを作り直さない（`BookSpineHider` と同じ考え・2026-11-24 の軽くした開閉）
@MainActor
final class SpineLifter: ObservableObject {
    @Published private(set) var liftedId: String?
    /// ずらして別の背に替わった回数（軽い振動の合図・`SpineSlideFeedback`）
    @Published private(set) var switches = 0

    func lift(_ id: String?) {
        if liftedId != id { liftedId = id }
    }

    func switched() { switches &+= 1 }
}

/// UI テストの事実取りだけ（`-JPPreviewPullProbe YES`）: 押さえの始まり・ずらし始め・離した時刻（指が触れてからの ms）・
/// 動いた量・取り消しの回数・開くと決めたか。見えない要素 `trips.slide.probe` の値に出す（Mac の回 1798 で外れたあとの事実取り）
@MainActor
final class SpineSlideProbe: ObservableObject {
    static let shared = SpineSlideProbe()
    static let identifier = "trips.slide.probe"
    @Published var value = TripBookshelf.probeLine(began: nil, moved: nil, ended: nil, travelled: 0, cancels: 0,
                                                   opened: nil, decided: nil)
    var down: Double = 0
    var began: Double?, moved: Double?, ended: Double?
    var travelled = 0.0, cancels = 0
    var opened: Int?, decided: Bool?
    /// 押さえの部品が指を受けた回数・始まらずに終わった回数・すぐ押しの部品が受けた回数・ほかに同じ指を見た身振りの型（Mac の回 1814 の事実取り）
    var received = 0, failed = 0, tapped = 0
    var others: [String] = []
    /// 押さえた背・ずらした先（段の中の番号）・開こうとした本・止めた理由・開く先に入った本・受けなかった指（Mac run 2226）
    var lifted: Int?, target: Int?
    var opening: String?, blocked: String?, presented: String?
    var skipped = 0, liftBlocked = 0
    /// 押していた秒（指の時刻の差）と、本を開く段階（背 → 表紙 → 見開き → 頁・`BookStageModel`）（Mac run 2228）
    var pressed: Double?, stage: String?
    /// 押さえの始まり方（timer: 時計が鳴った・move: 指が動いた所で）と、長押しのメニューが出た時刻（指が触れてからの秒）（Mac run 2239）
    var beganBy: String?, menuAt: Double?
    /// 前と次の一冊が何を待っているか（`TripBookReading.NeighborHandoff.waiting`・2026-12-10 実機の「前の一冊が反応しない」）
    var handoff: String?
    /// 終わりの所の押しが届いた回数（「棚に戻る」・前と次の一冊・閉じ始めたあとで捨てた押し。Mac run 2273）
    var backTaps = 0, openTaps = 0, droppedTaps = 0

    func touchDown(_ time: Double) {
        down = time
        began = nil; moved = nil; ended = nil; travelled = 0; opened = nil; decided = nil
        lifted = nil; target = nil; opening = nil; blocked = nil; pressed = nil; beganBy = nil; menuAt = nil
        received += 1
        publish()
    }

    /// 棚の側から書く（`-JPPreviewPullProbe` のときだけ）
    static func note(_ change: (SpineSlideProbe) -> Void) {
        guard PreviewSession.pullProbe else { return }
        change(shared)
        shared.publish()
    }

    func publish() {
        value = TripBookshelf.probeLine(began: began, moved: moved, ended: ended, travelled: travelled, cancels: cancels,
                                        opened: opened, decided: decided, received: received, failed: failed,
                                        tapped: tapped, others: others, lifted: lifted, target: target, opening: opening,
                                        blocked: blocked, presented: presented, skipped: skipped, liftBlocked: liftBlocked,
                                        pressed: pressed, stage: stage, beganBy: beganBy, menuAt: menuAt, handoff: handoff,
                                        links: "back\(backTaps),open\(openTaps),dropped\(droppedTaps)")
    }
}

/// 本棚の事実取りの見えない要素（`-JPPreviewPullProbe YES` のときだけ・**1つの要素**）。
///
/// 2026-12-09 判断（Mac run 2230・2231）: 前は棚の `.background` に2つ置いていた。棚の中なので、一冊の頁へ移ると棚と一緒に画面の木から
/// 消え、開いたあとに値を読む試験が止まった（run 2231）。写真の詳細の `detail.pull.probe` と同じく**画面の根**（`RootView` の `.overlay`）に
/// 置き、押す道の値（`SpineSlideProbe`）と組んだ背の数（`ShelfBuildProbe`）を1行に並べる。重ねない、大きさ 0 にしない、lazy な入れ物の外
struct ShelfProbeView: View {
    @ObservedObject var slide = SpineSlideProbe.shared
    @ObservedObject var build = ShelfBuildProbe.shared

    var body: some View {
        Text(" ")
            .font(.system(size: 1))
            .frame(width: 2, height: 2)
            .allowsHitTesting(false)
            .accessibilityIdentifier(SpineSlideProbe.identifier)
            .accessibilityValue(slide.value + ";" + TripBookshelf.buildProbeLine(alive: build.alive, built: build.built, arts: build.arts,
                                                                                 stall: build.stall, books: build.booksMs,
                                                                                 trail: build.trail.joined(separator: ","),
                                                                                 wood: build.wood))
    }
}

/// ずらして替わった時の軽い振動（2026-11-25 判断・案 3）。見張るのはこの小さな子だけ
struct SpineSlideFeedback: View {
    @ObservedObject var lifter: SpineLifter

    var body: some View {
        Color.clear
            .sensoryFeedback(.selection, trigger: lifter.switches)
            .accessibilityHidden(true)
    }
}

/// 1段の背の上の指を受ける見えない部品（2026-11-25 判断・人間工学の案 3・決まりは `TripBookshelf` の「押して・ずらして・離して」）。
///
/// 縦の送り（`UIScrollView`）に UIKit の指を2本足す（`DetailPullCatcher`・`ProfileSwipeCatcher` と同じ形。枠の中で始まった指だけ）:
/// - **押さえる**（`UILongPressGestureRecognizer`・`holdSeconds`・動いてよいのは `holdSlop`）: 背が浮き、ずらすと替わり、離すと開く。
///   押さえている間は縦の送りと札の横の払いを止める（同じ縦の送りに付いたパンは、こちらが「始めない」と決まってから動く）
/// - **すぐ押して離す**（`UITapGestureRecognizer`・押さえるが始まらなかった時だけ）: 押した背が開く
///
/// 長押しのメニュー（表紙だけ見る）は SwiftUI の `contextMenu` のまま。メニューが出ると指が取り消されるので、何も開かない
struct SpineSlideCatcher: View {
    /// 段の背ごとの押せる幅（左から・`TripBookshelf.hitWidth`）
    var slots: [Double]
    /// 押さえていられるか（本が開く・閉じる動きの最中は受けない）
    var isEnabled: Bool
    /// 浮いている背が替わった（nil は外した・離した）
    var onLift: (Int?) -> Void
    /// ずらして別の背に替わった（軽い振動）
    var onSwitch: () -> Void
    /// 開く（すぐ押して離した・押さえて離した）
    var onOpen: (Int) -> Void

    var body: some View {
        #if os(iOS)
        SpineSlideHost(handlers: self)
        #else
        Color.clear
        #endif
    }
}

#if os(iOS)
/// 押さえの身振り（2026-11-25 判断・Mac の回 1814）。`UILongPressGestureRecognizer` は、背の上の 1.2 秒の押しでも一度も始まらなかった
/// （probe: began=-・長押しのメニューも出ない）。同じ指を見るほかの身振り（SwiftUI の長押しのメニューなど）に止められていた。
/// **自分で時計を持ち、ほかの身振りに止められない**（`canBePrevented(by:)` が偽）形にした。決まりは `TripBookshelf.holdBegins`
final class SpineHoldRecognizer: UIGestureRecognizer {
    private var start: CGPoint = .zero
    private(set) var travelled: Double = 0
    private var timer: Timer?
    /// 指が触れた時刻と離した時刻（`UITouch.timestamp`・処理した時刻ではない）。次の指が触れるまで残す
    /// （すぐ押しの部品 `tap` は、この部品が「始まらない」と決まった後に動くので、`reset` で消すと読めない）
    private(set) var downStamp: TimeInterval = 0
    private(set) var upStamp: TimeInterval?
    /// 始まらずに終わった（送り・払いの指、すぐ離した指）
    var onFail: (() -> Void)?
    /// どう始まったか（timer・move。事実取り）
    private(set) var beganBy: String?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touches.count == 1, let touch = touches.first, numberOfTouches <= 1 else {
            fail(); return
        }
        start = touch.location(in: nil)
        downStamp = touch.timestamp
        upStamp = nil
        beganBy = nil
        travelled = 0
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TripBookshelf.holdSeconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.timerFired() }
        }
    }

    private func timerFired() {
        guard state == .possible else { return }
        // 触れた時刻（指の時刻）からの秒で見る（`UITouch.timestamp` と同じ時計）
        if TripBookshelf.holdBegins(elapsed: ProcessInfo.processInfo.systemUptime - downStamp, travelled: travelled) {
            beganBy = "timer"
            state = .began
        }
    }

    /// 押さえが始まった所（画面の座標）。時計より先に指が動いて始まったときも、触れた所の背から浮かせる
    var startPoint: CGPoint { start }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        let here = touch.location(in: nil)
        travelled = max(travelled, Double(hypot(here.x - start.x, here.y - start.y)))
        switch state {
        case .possible:
            // 始まりも指の時刻で決める（時計が遅れても、触れてから 0.28 秒たっていれば始める・Mac run 2233）
            switch TripBookshelf.holdStep(elapsed: touch.timestamp - downStamp, travelled: travelled) {
            case .begin:
                timer?.invalidate()
                timer = nil
                beganBy = "move"
                state = .began
            case .fail:
                fail()
            case .wait:
                break
            }
        case .began, .changed:
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        upStamp = touches.first?.timestamp
        switch state {
        case .began, .changed: state = .ended
        default: fail()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        upStamp = touches.first?.timestamp
        switch state {
        case .began, .changed: state = .cancelled
        default: fail()
        }
    }

    private func fail() {
        if state == .possible {
            onFail?()
            state = .failed
        }
    }

    override func reset() {
        super.reset()
        timer?.invalidate()
        timer = nil
        travelled = 0
    }

    /// 押していた秒（指の時刻の差・`TripBookshelf.pressedSeconds`）
    var pressedSeconds: Double {
        TripBookshelf.pressedSeconds(down: downStamp, up: upStamp, now: ProcessInfo.processInfo.systemUptime)
    }

    /// ほかの身振り（長押しのメニュー・SwiftUI の押し）に止められない。縦の送り・札の横の払いとの順は、受け手の決まり（delegate）で決める
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

struct SpineSlideHost: UIViewRepresentable {

    let handlers: SpineSlideCatcher

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.backgroundColor = .clear
        probe.isUserInteractionEnabled = false
        probe.coordinator = context.coordinator
        context.coordinator.handlers = handlers
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        context.coordinator.handlers = handlers
        context.coordinator.attach(to: probe)
    }

    static func dismantleUIView(_ probe: Probe, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Probe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: self)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        var handlers: SpineSlideCatcher?
        private weak var probe: UIView?
        private weak var host: UIScrollView?
        private var slide = TripBookshelf.Slide(start: nil)
        /// 押さえ始めた所（縦にどれだけ動いたかを見る）
        private var holdStart: CGPoint = .zero
        /// 押さえ始めてから動いた量の最大（長押しのメニューに譲るかを見る・`yieldsToMenu`）
        private var travelled: Double = 0
        /// 指が触れた時刻（事実取りの起点だけ。開くかは指の時刻の差 `hold.pressedSeconds` で決める）
        private var touchDownTime: CFTimeInterval = 0

        private lazy var hold: SpineHoldRecognizer = {
            let hold = SpineHoldRecognizer(target: self, action: #selector(handleHold(_:)))
            // SwiftUI の中身（長押しのメニュー）への指は止めない
            hold.cancelsTouchesInView = false
            hold.delaysTouchesEnded = false
            hold.delegate = self
            hold.onFail = { [weak self] in self?.note { $0.failed += 1 } }
            return hold
        }()

        private lazy var tap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            // 押さえるが始まらなかった時だけ（押さえて離した指を、もう1回の「押した」に数えない）
            tap.require(toFail: hold)
            return tap
        }()

        /// いちばん近い祖先の `UIScrollView`（マイページ・人のページの縦の送り）に付ける
        func attach(to probe: UIView) {
            self.probe = probe
            guard probe.window != nil else { detach(); return }
            var view = probe.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            guard let scroll = view as? UIScrollView else { detach(); return }
            guard scroll !== host || hold.view !== scroll else { return }
            detach()
            scroll.addGestureRecognizer(hold)
            scroll.addGestureRecognizer(tap)
            host = scroll
        }

        func detach() {
            if hold.state == .began || hold.state == .changed { reset() }
            hold.view?.removeGestureRecognizer(hold)
            tap.view?.removeGestureRecognizer(tap)
            host = nil
        }

        private func target(_ recognizer: UIGestureRecognizer) -> Int? {
            target(atWindow: recognizer.location(in: nil))
        }

        /// 画面の座標の点の下の背（段の中の番号）
        private func target(atWindow point: CGPoint) -> Int? {
            guard let probe, let handlers else { return nil }
            let local = probe.convert(point, from: nil)
            return TripBookshelf.slideTarget(x: Double(local.x), y: Double(local.y),
                                             height: Double(probe.bounds.height), slots: handlers.slots)
        }

        @objc private func handleHold(_ recognizer: SpineHoldRecognizer) {
            guard let handlers else { return }
            switch recognizer.state {
            case .began:
                // 触れた所から数える（指が動いた所で始まったときも、触れた背を浮かせ、動いた量は触れた所からの量）
                holdStart = recognizer.startPoint
                travelled = recognizer.travelled
                slide = TripBookshelf.Slide(start: target(atWindow: recognizer.startPoint))
                handlers.onLift(slide.lifted)
                // 指が動いた所で始まったときは、いまの指の下の背へすぐ替える（主の糸が塞がると指の動きがまとめて1回で届き、
                // `.changed` を通らずに離れることがある。そのとき触れた背のまま開いていた・Mac run 2239）
                if slide.move(to: target(recognizer)) { handlers.onSwitch() }
                handlers.onLift(slide.lifted)
                note { probe in
                    probe.began = CACurrentMediaTime() - probe.down
                    probe.lifted = self.slide.lifted
                    probe.target = self.slide.lifted
                    probe.beganBy = recognizer.beganBy
                }
            case .changed:
                let here = recognizer.location(in: nil)
                let wasStill = travelled <= TripBookshelf.holdSlop
                travelled = max(travelled, Double(hypot(here.x - holdStart.x, here.y - holdStart.y)))
                if wasStill, travelled > TripBookshelf.holdSlop {
                    note { $0.moved = CACurrentMediaTime() - $0.down }
                }
                // 縦に大きく動いた: ずらすのをやめて縦の送りに渡す（取り消すと `.cancelled` が来る）
                if TripBookshelf.handsToScroll(dy: Double(recognizer.location(in: nil).y - holdStart.y)) {
                    cancel(recognizer)
                    return
                }
                if slide.move(to: target(recognizer)) { handlers.onSwitch() }
                handlers.onLift(slide.lifted)
                note { $0.target = self.slide.lifted }
            case .ended:
                // 離した所の背へ替えてから決める（離す直前の動きが `.changed` を通らずに届くことがある・Mac run 2239）
                let here = recognizer.location(in: nil)
                travelled = max(travelled, Double(hypot(here.x - holdStart.x, here.y - holdStart.y)))
                if slide.move(to: target(recognizer)) { handlers.onSwitch() }
                note { $0.target = self.slide.lifted }
                // 開くかは離した時に決める: ずらしたか、メニューの時間より前に離したか（時計で取り消さない・Mac の回 1798）。
                // 押していた秒は指の時刻の差（処理が遅れても長押しと数えない・Mac run 2228）
                let held = recognizer.pressedSeconds
                let decided = TripBookshelf.pressOpens(pressedSeconds: held, travelled: travelled, holdBegan: true)
                let opens = decided ? slide.opens : nil
                note { probe in
                    probe.ended = CACurrentMediaTime() - probe.down
                    probe.travelled = self.travelled
                    probe.opened = opens
                    probe.decided = decided
                    probe.pressed = held
                    if !decided { probe.blocked = "heldTooLong" }
                }
                reset()
                if let opens { handlers.onOpen(opens) }
            case .cancelled, .failed:
                // 長押しのメニューが出た・縦の送りに渡した・電話が来た: 何も開かない
                note { $0.cancels += 1 }
                reset()
            default:
                break
            }
        }

        /// 押さえを取り消す（`.cancelled` が来て、浮きを戻す）。取り消した後も次の指はいつもどおり受ける
        private func cancel(_ recognizer: UIGestureRecognizer) {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
            // `.cancelled` が届かない場合でも、ここで必ず初めの状態に戻す（Mac の回 1796: 戻らずに押せなくなった）
            reset()
        }

        /// 押さえの状態を必ず初めに戻す（浮きを消す・見張りを止める）
        private func reset() {
            travelled = 0
            slide = TripBookshelf.Slide(start: nil)
            handlers?.onLift(nil)
        }

        /// UI テストの事実取り（`SpineSlideProbe`）。`-JPPreviewPullProbe` のときだけ
        private func note(_ change: (SpineSlideProbe) -> Void) {
            guard PreviewSession.pullProbe else { return }
            MainActor.assumeIsolated {
                change(SpineSlideProbe.shared)
                SpineSlideProbe.shared.publish()
            }
        }

        @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            // 押していた秒は指の時刻の差（処理が遅れても、すぐ押した指を長い押しと数えない・Mac run 2228）。
            // 押さえの時計が遅れて始まらなかった指でも、0.28 秒以上押していれば押さえて離した決まりで決める（時計の遅れで結果を変えない）
            let pressed = hold.pressedSeconds
            let opens = TripBookshelf.pressOpens(pressedSeconds: pressed, travelled: hold.travelled, holdBegan: false)
            note { probe in
                probe.tapped += 1
                probe.pressed = pressed
                if !opens { probe.blocked = "tapTooLong" }
            }
            guard let handlers, let index = target(recognizer), opens else { return }
            handlers.onOpen(index)
        }

        /// この段の枠の中で始まった指だけ（ほかの段・年の見出し・札の行には関わらない）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer === hold || gestureRecognizer === tap,
                  let probe, probe.window != nil, handlers?.isEnabled == true else { return false }
            // 流れている送りの上の一押しは、送りを止めるだけ（本を開かない）
            guard TripBookshelf.receivesTouch(scrollDecelerating: host?.isDecelerating == true) else {
                if gestureRecognizer === hold { note { $0.skipped += 1 } }
                return false
            }
            guard probe.bounds.contains(touch.location(in: probe)) else { return false }
            if gestureRecognizer === hold {
                touchDownTime = CACurrentMediaTime()
                note { $0.touchDown(self.touchDownTime) }
            }
            return true
        }

        /// 長押しのメニュー（SwiftUI）とは同時に動いてよい。メニューが出たら、こちらは取り消される
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === hold || gestureRecognizer === tap else { return false }
            // 事実取り: 同じ指を見たほかの身振りの型（Mac の回 1814）
            if gestureRecognizer === hold {
                let name = String(describing: type(of: other))
                note { probe in if !probe.others.contains(name), probe.others.count < 6 { probe.others.append(name) } }
            }
            // 縦の送りとは同時に動く（押さえたあと縦に大きく動かせば送れる・`handsToScroll`）。
            // 札の横の払い（同じ縦の送りに付いたほかのパン）とは同時に動かない
            if other === host?.panGestureRecognizer { return true }
            return !(other is UIPanGestureRecognizer && other.view === host)
        }

        /// 札の横の払いは、押さえるが「始まらない」と決まってから（ずらしている指で札が替わらない。押してすぐ払った指は 10pt 動いた所で渡す）。
        /// 縦の送りは待たせない（2026-11-25 確かめ役の指摘: 背の上に指を置いてから縦に送れなかった）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            gestureRecognizer === hold && other is UIPanGestureRecognizer && other.view === host
                && other !== host?.panGestureRecognizer
        }
    }
}
#endif
