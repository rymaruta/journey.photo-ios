import SwiftUI
#if os(iOS)
import UIKit
#endif

/// 写真を下に引いている量の箱（札 #592・`PhotoDetailPull`）。
///
/// **画面の `@State` の値に置かない**（`ProfileTabDrag` と同じ形）。指が動くたびに写真の詳細の `body` ぜんぶ
/// （題・撮影情報・コメント…）が作り直される（2026-11-12 確かめ役がつまむ値で見つけたのと同じ）。
/// 画面は箱の参照だけを持ち、描き直すのは見張る小さな子（`DetailPullFollow`）だけ
final class PhotoDetailPullDrag: ObservableObject {
    /// 指の動いた量（pt）。引いていないときは 0
    @Published var translation: CGSize = .zero
    /// 戻ると決めて閉じている最中（閉じる動きの間に、もう一度つかませない）
    var closing = false

    /// 離した。勢いを足した行き先が戻る所に届けば `closing` にして真を返す（画面はそこで閉じる）。
    /// **写真は引いた所に残したまま閉じる**（戻してから閉じると一瞬跳ねる）。届かなければ元の位置へ戻す。
    /// 写真の詳細（札 #592）と写真を大きく見る画面（2026-11-14）の両方がこれを使う（判定を2つに割らない）
    func release(dy: Double, velocityY: Double, reduceMotion: Bool) -> Bool {
        if PhotoDetailPull.closes(dy: dy, velocityY: velocityY) {
            closing = true
            return true
        }
        reset(reduceMotion: reduceMotion)
        return false
    }

    /// 引いた写真を元の位置へ戻す。**「視差効果を減らす」なら弾ませない**（人のストーリーの戻し方 `StoryReelView` と同じ値）
    func reset(reduceMotion: Bool) {
        closing = false
        guard translation != .zero else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.3, dampingFraction: 0.85)) {
            translation = .zero
        }
    }
}

/// 引く量の箱を持つ入れ物（札 #592・2026-11-13 確かめ役）。**画面の `@StateObject` に置く**——`@State` の初期値に
/// 箱を書くと、格子のマスが行き先（`NavigationLink` の `PhotoDetailView`）を作るたびに箱が割り当てられていた
/// （`@State` の初期値は作るたびに評価される。`@StateObject` は画面が出たときに1回だけ作る）。
/// 入れ物自身は何も知らせない（`@Published` が無い）ので、引いている間に画面の `body` は描き直さない
final class PhotoDetailPullHolder: ObservableObject {
    let drag = PhotoDetailPullDrag()
}

/// UI テストの事実取りだけ（`PreviewSession.pullProbe`・`-JPPreviewPullProbe YES`）: 写真を引いた量と、指が触れている間に
/// 画面の器（シートで開いたときはシート）が下がった量。見えない要素 `detail.pull.probe` の値に出す。
///
///     began=1;ended=1;closes=1;pullMax=212;dropWhilePull=0;dropMax=640
///
/// - `pullMax`: 写真を引いた量の最大（pt）
/// - `dropWhilePull`: 写真を引いている間に器が下がった量の最大（シートの「下へ引いて閉じる」と二重なら 0 より大きい）
/// - `dropMax`: 指が写真に触れてからの器の下がりの最大（閉じる動きも入る）
///
/// 2026-11-13 Mac の回 1228: 90pt ゆっくり引いて 1.5 秒止めて離した指で写真の詳細が閉じた（閉じない決まり）。
/// どの値で閉じたかを数字で見るため、離したときの値を足した（直しは値を見てから）:
/// - `cancels`: 取り消し・失敗で終わった回数
/// - `endDy`・`endVyRaw`・`endVy`・`endProj`・`endCloses`: 最後に離したときの縦の量・UIKit が返した縦の速さ・
///   判定に使った速さ（止めてから離した指は 0・`PhotoDetailPull.releaseVelocity`）・勢いを足した行き先・戻ると決めたか（1/0）
/// - `moves`: 最後の指で量が変わった回数（`.changed` で縦の量が前と違った回）
/// - `moveAgeMs`: 最後に量が変わってから離すまでの時間（ms）。止めてから離したのに速さが残っていれば、ここが大きく `endVy` も大きい
/// - `peakVy`: 最後の指で動いている間の縦の速さの最大
/// - `hitchMs`・`hitchBeforeEndMs`: 離す前の4秒の間で、メインの流れがいちばん長く止まった時間（ms）と、それが離す何 ms 前に
///   終わったか（2026-12-01 判断・AI に頼むの枝で `moveAgeMs` が 0 になった回 2020、2025 の事実取り。止まっていると、
///   止めていた指の知らせがまとめて届き、止めずに払った指に見える）
/// - `timeline`: 印（`mark`）からの時刻（ms）の並び（2026-12-02 判断・回 2051 の事実取り）。画面を開いた・読み込みの始めと終わり・
///   字を打った・指が触れた・引き始め・最初と最後に動いた・離した、と、メインの流れが 33ms を超えて止まった所（`hitch<長さ>@<終わった時刻>`）。
///   アプリが止まって指の知らせが遅れたのか、指の知らせが遅れて届いたのか（アプリは空いていた）を見分ける
/// - `originUp`: 印（`mark(reset:)`）の時刻（端末が起きてからの ms・`systemUptime`）。試験の側も同じ時計で時刻を出し、
///   試験の道具が画面を読んだ時刻と、アプリの止まり（`hitch`）を並べて見る（2026-12-04 札 #837）
///
/// 2026-12-02 確かめ役（写真の格子から広がって開く・`PhotoZoom`）: 広がる動きの配線を UI テストで守るため、
/// いちばん最近に窓へ載った写真の詳細の値を足した（`detailShown`）:
/// - `zoom`: 格子のマスから広がって開いたか（1/0・`DetailPullCatcher.zoomSource`）
/// - `source`: 閉じるときに縮んで戻るマスの写真の id（広がらない詳細は空）
/// - `presented`: シート（や全画面）の中の詳細か（1/0・`PhotoZoom.holdsOtherPan`）
/// - `held`: 見張りが待たせたほかの指の型の名前（`,` 区切り・拡大の移りの閉じる指を本当に止めているかを見る）
/// - `trace`: 見張りへの問い合わせと、指の状態の移り（`|` 区切り・詳細が窓に載ってからの ms・2026-12-02 Mac の回 2094）。
///   `<ms>:ask/<問い>/<こちらの指>/<相手の型>/n<相手の指の本数>/<答え 1/0>` と `<ms>:state/<指の型>/<状態>/n<指の本数>`。
///   回 2094 で、つまむと移りが詳細を閉じたのに `held` が空だった。閉じる指の正体と、いつ何本の指で始まったかを数で見る
///   2026-12-31 iOS 26.5 で「左端から払って戻る」が時々戻らない事実取り: `<ms>:touch/<x>x<y>`（指の触れた所）と、パンの状態の移り（動いている間を除く）の
///   後ろに `/d<横の量>/v<横の速さ>`。端からの戻る（`_UIParallaxTransitionPanGestureRecognizer`）が始まらなかったのか、
///   始まって取り消されたのか、終わったのに戻らなかったのかを見分ける
/// - `ancestors`: 詳細が窓に載ったときに、送りの祖先（窓まで）に付いていた指の型と、付いていた部品の型（`,` 区切り）。
///   端のパンには `!edge<端の値>`、止めてある指には `!off` が付く。
///   問い合わせの来ない指も、状態の移りを `trace` に出す
@MainActor  // 指の操作の受け手（メインスレッド）からだけ書く（2026-11-25 Swift 6）
final class DetailPullProbe: ObservableObject {
    static let shared = DetailPullProbe()
    nonisolated static let identifier = "detail.pull.probe"

    @Published private(set) var value = "began=0;ended=0;closes=0;cancels=0;pullMax=0;dropWhilePull=0;dropMax=0"

    private var began = 0, ended = 0, closes = 0, cancels = 0
    private var pullMax = 0.0, dropWhilePull = 0.0, dropMax = 0.0
    private var endDy = 0.0, endVyRaw = 0.0, endVy = 0.0, endProj = 0.0, endCloses = false
    private var moves = 0, moveAgeMs = 0.0, peakVy = 0.0
    private var hitchMs = 0.0, hitchBeforeEndMs = 0.0
    /// メインの流れの止まり（終わった時刻と長さ）。直近の 10 秒だけ持つ
    private var hitches: [(at: TimeInterval, ms: Double)] = []
    private var lastTick: TimeInterval = 0
    private var watch: Timer?
    /// 印の時刻（`mark(reset:)`）と、そこからの出来事
    private var origin: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var timeline: [String] = []
    /// timeline に持つ数（新しい分だけ）。AI に頼むの開く段の印を足したので 80（2026-12-04 札 #837）
    private static let timelineLimit = 80

    /// メインの外の処理と、画面を組んでいる最中（`body`）からの印（2026-12-04 札 #837・AI に頼むを開いた直後の止まりの事実取り）。
    /// 時刻だけを控え、次の合図（`tick`）か `mark` で timeline に入れる（`body` の中で `@Published` を変えない、
    /// メインの外から MainActor に触らない）。事実取りでないとき（ふだんの起動・本番）は何もしない
    nonisolated static func stamp(_ label: String) {
        guard stampsOn else { return }
        stamps.add(label, at: ProcessInfo.processInfo.systemUptime)
    }
    nonisolated private static let stampsOn: Bool = PreviewSession.pullProbe
    nonisolated private static let stamps = DetailPullStamps()

    /// 控えた印を timeline に入れる（入れたら真）
    private func drainStamps() -> Bool {
        let taken = Self.stamps.take()
        guard !taken.isEmpty else { return false }
        for (label, at) in taken { timeline.append("\(label)@\(Int(((at - origin) * 1000).rounded()))") }
        trimTimeline()
        return true
    }

    private func trimTimeline() {
        if timeline.count > Self.timelineLimit { timeline.removeFirst(timeline.count - Self.timelineLimit) }
    }
    private var firstMoveMs: Int?, lastMoveMs = 0

    /// メインの流れの止まりを測り始める（UI テストの事実取りのときだけ・`DetailPullProbeView` が出たとき）。
    /// 10ms ごとの合図が 100ms より遅れた所を、止まりとして控える
    func startHitchWatch() {
        guard watch == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 0.01, repeats: true) { _ in
            MainActor.assumeIsolated { DetailPullProbe.shared.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let gap = (now - lastTick) * 1000
        lastTick = now
        if gap > 100 { hitches.append((now, gap)) }
        hitches.removeAll { now - $0.at > 10 }
        if gap > 33 {
            mark("hitch\(Int(gap.rounded()))")
        } else if drainStamps() {
            publish()
        }
    }

    private var sinceOrigin: Int { Int(((ProcessInfo.processInfo.systemUptime - origin) * 1000).rounded()) }

    /// 出来事を時刻つきで控える（`reset` で印を今にし、前の出来事を消す）。新しい 40 件だけ持つ
    func mark(_ label: String, reset: Bool = false) {
        if reset {
            origin = ProcessInfo.processInfo.systemUptime
            timeline = []
        }
        // 先に控えた印（その時刻のまま。印より前なら負の ms）
        _ = drainStamps()
        timeline.append("\(label)@\(sinceOrigin)")
        trimTimeline()
        publish()
    }
    private var zoom = false, source = "", presented = false
    /// 見張りが待たせたほかの指の型の名前（UI テストの事実取り・2026-12-02 Mac の回 2085）
    private var heldKinds: [String] = []
    /// 指の問い合わせと状態の移り（`trace`）。多すぎると目印の値が長くなるので 400 件まで。
    /// 数の多い2つ（問い合わせと、2本の指の操作が交互に出す「動いている」）は 120 件ずつで止め、始まりと終わりを残す
    private var traces: [String] = []
    private var lastTrace = ""
    private var traceStart: Date?
    private var ancestorKinds: [String] = []
    private static let traceLimit = 400, noisyLimit = 120
    private var asks = 0, changes = 0
    /// 指が写真に触れた時の器の上端（窓の向き）
    private(set) var baseline: Double?

    /// 指が写真に触れた: 器の上端を控え、この指の分の最大を0から数える
    func touchDown(top: Double) {
        timeline.append("touch@\(sinceOrigin)")
        baseline = top
        pullMax = 0
        dropWhilePull = 0
        dropMax = 0
        publish()
    }

    /// 毎フレーム: 器の上端と、写真を引いている最中か
    func sample(top: Double, pulling: Bool) {
        guard let baseline else { return }
        let drop = top - baseline
        var changed = false
        if drop > dropMax + 0.5 { dropMax = drop; changed = true }
        if pulling, drop > dropWhilePull + 0.5 { dropWhilePull = drop; changed = true }
        if changed { publish() }
    }

    func pullBegan() {
        began += 1
        moves = 0
        peakVy = 0
        firstMoveMs = nil
        mark("began")
    }

    /// 量が変わった（`.changed` で縦の量が前と違った）。そのときの縦の速さ
    func moved(velocityY: Double) {
        moves += 1
        peakVy = max(peakVy, velocityY)
        if firstMoveMs == nil { firstMoveMs = sinceOrigin }
        lastMoveMs = sinceOrigin
    }

    func pullCancelled() { cancels += 1; publish() }

    /// 写真の詳細が窓に載った（積んだ次の詳細から戻ったときも）。広がって開いたか・戻るマス・シートの中か
    func detailShown(zoom: Bool, source: String, presented: Bool) {
        self.zoom = zoom
        self.source = source
        self.presented = presented
        heldKinds = []
        traces = []
        asks = 0
        changes = 0
        lastTrace = ""
        traceStart = Date()
        ancestorKinds = []
        publish()
    }

    /// 送りの祖先に付いていた指（`<指の型>@<部品の型>`）
    func ancestors(_ kinds: [String]) {
        ancestorKinds = kinds
        publish()
    }

    /// 指の問い合わせ・状態の移りを1つ足す（同じ行が続くときは足さない）
    func trace(_ entry: String) {
        guard entry != lastTrace, traces.count < Self.traceLimit else { return }
        if entry.hasPrefix("ask/") {
            guard asks < Self.noisyLimit else { return }
            asks += 1
        } else if entry.contains("/changed/") {
            guard changes < Self.noisyLimit else { return }
            changes += 1
        }
        lastTrace = entry
        let start = traceStart ?? Date()
        traceStart = start
        traces.append("\(Int((Date().timeIntervalSince(start) * 1000).rounded())):\(entry)")
        publish()
    }

    /// 見張りがほかの指を待たせた（型の名前。同じ名前は1回だけ）
    func held(_ kind: String) {
        let name = kind.split(separator: ".").last.map(String.init) ?? kind
        guard !heldKinds.contains(name) else { return }
        heldKinds.append(name)
        publish()
    }

    func pulled(dy: Double) {
        guard dy > pullMax + 0.5 else { return }
        pullMax = dy
        publish()
    }

    /// 離した: 縦の量・速さ・最後に量が変わってからの時間（ms）と、戻ると決めたか
    func pullEnded(dy: Double, reportedVelocityY: Double, velocityY: Double, moveAgeMs age: Double, closes willClose: Bool) {
        ended += 1
        if willClose { closes += 1 }
        endDy = dy
        endVyRaw = reportedVelocityY
        endVy = velocityY
        endProj = dy + velocityY * PhotoDetailPull.projectionSeconds
        endCloses = willClose
        moveAgeMs = age
        let now = ProcessInfo.processInfo.systemUptime
        let recent = hitches.filter { now - $0.at <= 4 }.max { $0.ms < $1.ms }
        hitchMs = recent?.ms ?? 0
        hitchBeforeEndMs = recent.map { (now - $0.at) * 1000 } ?? 0
        timeline.append("move1@\(firstMoveMs ?? -1)")
        timeline.append("moveN@\(lastMoveMs)")
        mark("ended")
    }

    private func publish() {
        // 段ごとに分けて組む（1本の長い `+` の式は型検査が長くかかる）
        let pull = "began=\(began);ended=\(ended);closes=\(closes);cancels=\(cancels);pullMax=\(Int(pullMax.rounded()))"
            + ";dropWhilePull=\(Int(dropWhilePull.rounded()));dropMax=\(Int(dropMax.rounded()))"
        let end = "endDy=\(Int(endDy.rounded()));endVyRaw=\(Int(endVyRaw.rounded()));endVy=\(Int(endVy.rounded()))"
            + ";endProj=\(Int(endProj.rounded()));endCloses=\(endCloses ? 1 : 0)"
        let moving = "moves=\(moves);moveAgeMs=\(Int(moveAgeMs.rounded()));peakVy=\(Int(peakVy.rounded()))"
        let shown = "zoom=\(zoom ? 1 : 0);source=\(source);presented=\(presented ? 1 : 0)"
            + ";held=\(heldKinds.joined(separator: ","));ancestors=\(ancestorKinds.joined(separator: ","));trace=\(traces.joined(separator: "|"))"
        let hitch = "hitchMs=\(Int(hitchMs.rounded()));hitchBeforeEndMs=\(Int(hitchBeforeEndMs.rounded()))"
            + ";originUp=\(Int((origin * 1000).rounded()));timeline=" + timeline.joined(separator: ",")
        value = [pull, end, moving, hitch, shown].joined(separator: ";")
    }
}

/// `DetailPullProbe.stamp` の控え（どの糸からも書ける・2026-12-04 札 #837）
final class DetailPullStamps: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [(String, TimeInterval)] = []

    func add(_ label: String, at: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        items.append((label, at))
    }

    /// 控えをすべて受け取る（受け取ったら空にする）。時刻の順
    func take() -> [(String, TimeInterval)] {
        lock.lock(); defer { lock.unlock() }
        defer { items = [] }
        return items.sorted { $0.1 < $1.1 }
    }
}

/// `DetailPullProbe` を見えない要素に出す（1pt・押せない）。写真の詳細の中と、閉じた後も読めるようにアプリの根（`RootView`）に置く
struct DetailPullProbeView: View {
    @ObservedObject var probe = DetailPullProbe.shared

    var body: some View {
        Text(" ")
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityIdentifier(DetailPullProbe.identifier)
            .accessibilityValue(probe.value)
            .onAppear { probe.startHitchWatch() }
    }
}

/// 引いている量に合わせて動く小さな子。**中身は親が作った値で受け取る**（作り方の関数で受けると、
/// ここが描き直すたびに説明・コメントの段を作り直す・`ProfileTabDragOffset` と同じ）
struct DetailPullFollow<Content: View>: View {

    enum Part {
        /// 写真: 指に付いて動き、縮み、角が丸まる
        case photo
        /// 写真の下（説明・コメント・入力欄）: 薄れて消える
        case rest
        /// 画面まるごと（AI に頼むの全画面・2026-11-25 判断）: 縮めず、下へだけ指に付いて動く（シートを引く手ざわり）
        case screen
    }

    @ObservedObject var drag: PhotoDetailPullDrag
    let part: Part
    let reduceMotion: Bool
    let content: Content
    /// 枠の中に収めて真ん中に置いた写真の大きさ（写真を大きく見る画面）。nil は枠ごと切り抜く（写真の詳細）。
    /// 決まりは `PhotoDetailPull.clipRect`
    var photoSize: CGSize? = nil

    var body: some View {
        let dx = Double(drag.translation.width), dy = Double(drag.translation.height)
        switch part {
        case .photo:
            let shift = PhotoDetailPull.offset(dx: dx, dy: dy)
            content
                .clipShape(DetailPullClip(photo: photoSize, dy: dy))
                .scaleEffect(PhotoDetailPull.scale(dy: dy, reduceMotion: reduceMotion))
                .offset(x: shift.x, y: shift.y)
        case .rest:
            content.opacity(PhotoDetailPull.restOpacity(dy: dy))
        case .screen:
            content.offset(y: PhotoDetailPull.offset(dx: dx, dy: dy).y)
        }
    }
}

/// 引いている写真の切り抜き（`PhotoDetailPull.clipRect`）。角は引いている間だけ `JPRadius.l`
/// （つまむと地図で縮めたときと同じ角・`PinchToMapHero`）。形を1つにして、写真の詳細と大きく見る画面で
/// 部品の型を割らない（切り抜く・切り抜かないで型が替わると、中の写真が作り直されて読み直しになる）
struct DetailPullClip: Shape {
    let photo: CGSize?
    let dy: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let clip = PhotoDetailPull.clipRect(frame: rect, photo: photo, dy: dy) else {
            let margin = CGFloat(PhotoDetailPull.unclippedMargin)
            path.addRect(rect.insetBy(dx: -margin, dy: -margin))
            return path
        }
        let radius = CGFloat(PhotoDetailPull.rounds(dy: dy) ? JPRadius.l : 0)
        path.addRoundedRect(in: clip, cornerSize: CGSize(width: radius, height: radius))
        return path
    }
}

/// 写真の詳細の縦の送り（`UIScrollView`）に、**下へ引くパンを1本足す**見えない部品（札 #592）。
/// 指は受けない——枠（写真）の大きさと位置を測るためだけに置く。
///
/// **2026-11-13 判断（作り方）: SwiftUI の `DragGesture` ではなく UIKit のパンを縦の送りに付ける。**
/// 2026-10-28 にマイページの払い（`ProfileTabSwipe` の注記）で、縦の `ScrollView` の中で `simultaneousGesture` の
/// `DragGesture` を使うと、実機では送りのパン（UIKit）が先に始まった指で SwiftUI の払いが取り消され、`onEnded` が
/// 呼ばれずに終わったと確かめてある。`gesture` に替えると今度は縦の送りと写真を押す操作を奪う。同じ作りにして:
/// - 写真の枠の中で始まった1本の指だけを見る（2本指のつまむと地図 `PinchToMapHero` には関わらない）
/// - 縦の送りは**こちらが「始めない」と決まってから動く**（`shouldBeRequiredToFailBy`）。上に居ない・上へ払う・
///   横に払う（束の写真の送り・端からの戻る）指は、こちらが始めずに今までどおり下の部品へ渡る
/// - 始まったら写真を押す操作は取り消される（引いて離した指で大きく見る画面が開かない）。送りも動かない
///   （上の端で伸びて戻る動きが写真の動きと二重にならない）
///
/// `ProfileSwipeCatcher` を使い回さないのは、あちらが横の量だけを渡し・横に流れる列の上を除く作りだから
/// （ここは縦の量と速さ・送りの上端が要り、束の写真＝横に流れる列の上でも引けないといけない）。
/// マイページの払いに手を入れずに済むよう、別の部品にした
struct DetailPullCatcher: View {

    var isEnabled: Bool
    /// 動き始めの横・縦の量と、送りが上に居るか
    var shouldBegin: (Double, Double, Bool) -> Bool
    /// 動いている間（横・縦の量）
    var onChange: (Double, Double) -> Void
    /// 離した（縦の量・縦の速さ）。取り消し（2本目の指・電話・画面を離れた）は `onCancel`
    var onEnd: (Double, Double) -> Void
    var onCancel: () -> Void
    /// 格子のマスから広がって開いた詳細の、**縮んで戻るマスの写真の id**（`PhotoZoom`・2026-12-02 判断）。
    /// 広がらない詳細（格子の外から開いた・iOS 17・動きを減らす設定）は nil。UI テストの目印にも出す（`DetailPullProbe`）
    var zoomSource: String? = nil

    /// **ほかの「下へ引いて閉じる」を止めるか**（広がって開いた詳細だけ・`zoomSource`）。
    /// iOS 18 の拡大の移りは、自前の「下へ引いて閉じる」を持ち込む（画面のどこからでも・止めた指でも閉じる）。
    /// こちらの決まり（写真の上の指だけ・止めて離した指では閉じない・打っている間は閉じない）を保つため、
    /// 送りの祖先に付いた下へ引くパンは、こちらが「始めない」と決まるまで待たせ、下へ引く指では始めさせない。
    /// 端からの戻る（`UIScreenEdgePanGestureRecognizer`）と送り（`UIScrollView`）のパンは止めない。
    /// シートの中では、詳細を積んだナビゲーションの中のパンだけを止める（シートを下へ引いて閉じる指は止めない・
    /// `PhotoZoom.holdsOtherPan`）
    var holdsOtherPulls: Bool { zoomSource != nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            #if os(iOS)
            DetailPullPanHost(handlers: self)
            #else
            Color.clear
            #endif
            if PreviewSession.pullProbe { DetailPullProbeView() }
        }
    }
}

#if os(iOS)
/// `DetailPullCatcher` の UIKit の部分（`isUserInteractionEnabled = false` の見えない UIView）
struct DetailPullPanHost: UIViewRepresentable {

    let handlers: DetailPullCatcher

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

    /// 窓に載った・外れたときに、パンを付け替える
    final class Probe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: self)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        var handlers: DetailPullCatcher?
        private weak var probe: UIView?
        private weak var host: UIScrollView?
        /// 下へ引く指を、ほかの「下へ引いて閉じる」（拡大の移りのパン）へ渡さないための見張り（`holdsOtherPulls`）。
        /// 何もしない。写真の外（説明・コメント）の指も見て、下向きの1本の指で始まり、止める相手のほかとは同時に動く
        private lazy var hold: UIPanGestureRecognizer = {
            let hold = UIPanGestureRecognizer(target: self, action: #selector(holdMoved(_:)))
            // 見張るだけ。下の部品（コメントの行・ボタン）への指を取り消さない
            hold.cancelsTouchesInView = false
            hold.delaysTouchesEnded = false
            hold.delegate = self
            return hold
        }()

        /// つまむ指を、拡大の移りの「つまんで閉じる」（`_UITransformGestureRecognizer`）へ渡さないための見張り
        /// （`holdsOtherPulls`・2026-12-02 Mac の回 2085・2102）。広がって開いた詳細で写真をつまむと、つまむと地図
        /// （`PinchToMapHero`）でなく、移りが詳細を閉じて格子へ戻っていた。何もしない。つまむ指で始まって最後まで失敗しないので、
        /// これを待つ移りの指は始まらない。止める相手のほかとは同時に動く（つまむと地図の指はそのまま届く）
        private lazy var pinchHold: UIPinchGestureRecognizer = {
            let hold = UIPinchGestureRecognizer(target: self, action: #selector(holdMoved(_:)))
            hold.cancelsTouchesInView = false
            hold.delaysTouchesEnded = false
            hold.delegate = self
            return hold
        }()

        @objc private func holdMoved(_ hold: UIGestureRecognizer) { traceState(hold) }

        private func isHold(_ recognizer: UIGestureRecognizer) -> Bool {
            recognizer === hold || recognizer === pinchHold
        }

        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            // 2本目の指も数える（1 にすると2本目を数えず、引いている途中のつまみを見分けられない）。
            // 始めるのは1本のときだけ（`gestureRecognizerShouldBegin`）・途中で2本になったら取り消す（`handle`）
            pan.maximumNumberOfTouches = 2
            pan.delegate = self
            return pan
        }()

        /// いちばん近い祖先の `UIScrollView`（写真の詳細の縦の送り）にパンを付ける。
        /// 束の写真（`TabView` の横の送り）の中に置かないので、祖先の最初の送りが縦の送りになる
        func attach(to probe: UIView) {
            self.probe = probe
            guard probe.window != nil else { detach(); return }
            var view = probe.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            guard let scroll = view as? UIScrollView else { detach(); return }
            guard scroll !== host || pan.view !== scroll else { return }
            detach()
            scroll.addGestureRecognizer(pan)
            scroll.addGestureRecognizer(hold)
            scroll.addGestureRecognizer(pinchHold)
            host = scroll
            startProbeIfNeeded()
            if PreviewSession.pullProbe {
                DetailPullProbe.shared.detailShown(zoom: handlers?.zoomSource != nil, source: handlers?.zoomSource ?? "",
                                                   presented: stack?.presentingViewController != nil)
                watchAncestors(of: scroll)
            }
        }

        /// 詳細を積んだナビゲーション（いちばん近い祖先の `UINavigationController`）
        private var stack: UINavigationController? {
            var responder: UIResponder? = host
            while let current = responder {
                if let controller = current as? UIViewController {
                    return controller as? UINavigationController ?? controller.navigationController
                }
                responder = current.next
            }
            return nil
        }

        /// 外す。**引いている途中なら取り消しとして終える**（画面を離れたときにずらしを残さない）
        func detach() {
            if pan.state == .began || pan.state == .changed { handlers?.onCancel() }
            pan.view?.removeGestureRecognizer(pan)
            hold.view?.removeGestureRecognizer(hold)
            pinchHold.view?.removeGestureRecognizer(pinchHold)
            unwatchAll()
            host = nil
            probeLink?.invalidate()
            probeLink = nil
        }

        // MARK: UI テストの事実取りだけ（`DetailPullProbe`）

        private var probeLink: CADisplayLink?

        /// 器（縦の送り）の見えている上端の、窓の中の高さ。シートが下がるとこれが増える。
        /// 写真を引く動きは送りの中身だけを動かすので、ここには入らない
        private var hostTop: Double? {
            guard let host, host.window != nil else { return nil }
            return Double(host.convert(host.bounds.origin, to: nil).y)
        }

        private func startProbeIfNeeded() {
            guard PreviewSession.pullProbe, probeLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(probeTick))
            link.add(to: .main, forMode: .common)
            probeLink = link
        }

        @objc private func probeTick() {
            guard let top = hostTop else { return }
            DetailPullProbe.shared.sample(top: top, pulling: pan.state == .began || pan.state == .changed)
        }

        /// 最後に縦の量が変わった値と時刻。離したときに指を止めていたか（`PhotoDetailPull.releaseVelocity`）と、
        /// UI テストの事実取り（`DetailPullProbe` の `moveAgeMs`）に使う
        private var lastMoveY: CGFloat?
        private var lastMoveTime: CFTimeInterval = 0

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            traceState(pan)
            guard let handlers else { return }
            // 量と速さは窓の向きで取る（写真の枠は指に付いて動き・縮むので、枠の向きで取ると量が狂う）
            let move = pan.translation(in: nil)
            switch pan.state {
            case .began, .changed:
                // 引いている途中で2本目の指が来たら（つまみ始め）取り消す。止めて付け直すと `.cancelled` が来る
                guard pan.numberOfTouches <= 1 else {
                    pan.isEnabled = false
                    pan.isEnabled = true
                    return
                }
                if pan.state == .began {
                    lastMoveY = nil
                    if PreviewSession.pullProbe { DetailPullProbe.shared.pullBegan() }
                }
                // 1pt 未満の揺れは動きに数えない（止めて離した指に古い速さを足さない・`PhotoDetailPull.movedEnough`）
                if PhotoDetailPull.movedEnough(from: lastMoveY.map(Double.init), to: Double(move.y)) {
                    lastMoveY = move.y
                    lastMoveTime = CACurrentMediaTime()
                    if PreviewSession.pullProbe { DetailPullProbe.shared.moved(velocityY: Double(pan.velocity(in: nil).y)) }
                }
                if PreviewSession.pullProbe { DetailPullProbe.shared.pulled(dy: Double(move.y)) }
                handlers.onChange(Double(move.x), Double(move.y))
            case .ended:
                // 止めてから離した指は速さ 0（UIKit は止めている間も動いていた頃の速さを返す・Mac の回 1232）
                let reportedY = Double(pan.velocity(in: nil).y)
                let stillMs = (CACurrentMediaTime() - lastMoveTime) * 1000
                let velocityY = PhotoDetailPull.releaseVelocity(reportedY: reportedY, sinceLastMoveMs: stillMs)
                if PreviewSession.pullProbe {
                    DetailPullProbe.shared.pullEnded(
                        dy: Double(move.y), reportedVelocityY: reportedY, velocityY: velocityY, moveAgeMs: stillMs,
                        closes: PhotoDetailPull.closes(dy: Double(move.y), velocityY: velocityY))
                }
                handlers.onEnd(Double(move.y), velocityY)
            case .cancelled, .failed:
                if PreviewSession.pullProbe { DetailPullProbe.shared.pullCancelled() }
                handlers.onCancel()
            default:
                break
            }
        }

        /// 写真の枠の中で始まった指だけ（説明・コメントの上の指には関わらない）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer === pinchHold {
                if PreviewSession.pullProbe {
                    let at = touch.location(in: nil)
                    DetailPullProbe.shared.trace("touch/\(Int(at.x))x\(Int(at.y))")
                }
                return handlers?.holdsOtherPulls == true && probe?.window != nil
            }
            if gestureRecognizer === hold {
                guard handlers?.holdsOtherPulls == true, let probe, probe.window != nil else { return false }
                // UI テストの事実取り: 写真の外（説明・コメント）の指でも器の下がりを数える（シートが下がったか）。
                // 写真の上の指は下の写真を引く指（`pan`）が数える
                if PreviewSession.pullProbe, !probe.bounds.contains(touch.location(in: probe)), let top = hostTop {
                    DetailPullProbe.shared.touchDown(top: top)
                }
                return true
            }
            guard gestureRecognizer === pan, let probe, probe.window != nil, handlers?.isEnabled == true else {
                return false
            }
            guard probe.bounds.contains(touch.location(in: probe)) else { return false }
            if PreviewSession.pullProbe, let top = hostTop { DetailPullProbe.shared.touchDown(top: top) }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let begins = shouldBegin(gestureRecognizer)
            traceAsk("begin", gestureRecognizer, nil, begins)
            return begins
        }

        private func shouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === pinchHold { return handlers?.holdsOtherPulls == true }
            if gestureRecognizer === hold {
                var move = hold.translation(in: nil)
                if move == .zero { move = hold.velocity(in: nil) }
                // 1本の指のときだけ（2本指のつまむと地図 `PinchToMapHero` には関わらない・写真を引く指と同じ）
                return handlers?.holdsOtherPulls == true && hold.numberOfTouches <= 1
                    && PhotoZoom.holdsPull(dx: Double(move.x), dy: Double(move.y))
            }
            guard gestureRecognizer === pan, let handlers, let host else { return true }
            guard handlers.isEnabled, pan.numberOfTouches <= 1 else { return false }
            var move = pan.translation(in: nil)
            if move == .zero { move = pan.velocity(in: nil) }
            let atTop = PhotoDetailPull.isAtTop(offsetY: Double(host.contentOffset.y),
                                                insetTop: Double(host.adjustedContentInset.top))
            return handlers.shouldBegin(Double(move.x), Double(move.y), atTop)
        }

        /// 縦の送りは、こちらが「始めない」と決まってから（上へ払う指は送りへ・下へ引く指はこちらへ）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            let answer: Bool
            if gestureRecognizer === pan && otherGestureRecognizer === host?.panGestureRecognizer {
                answer = true
            } else {
                // 拡大の移りの「下へ引いて閉じる」は、こちら（写真を引く指・見張り）が始めないと決まるまで待つ（`holdsOtherPulls`）
                answer = (gestureRecognizer === pan || isHold(gestureRecognizer)) && holdsBack(otherGestureRecognizer)
            }
            traceAsk("failBy", gestureRecognizer, otherGestureRecognizer, answer)
            return answer
        }

        /// 何も待たない（UI テストの事実取りで、問い合わせが来た相手を記録するためだけに置く）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            traceAsk("requires", gestureRecognizer, otherGestureRecognizer, false)
            return false
        }

        /// 見張りは、止める相手（`holdsBack`）のほかとは同時に動く。送りの伸び・写真を引く動き・
        /// シートを下へ引いて閉じる指は今までどおり（見張りが先に始まっても、ほかを取り消さない）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            let answer = isHold(gestureRecognizer) && !holdsBack(otherGestureRecognizer)
            traceAsk("simul", gestureRecognizer, otherGestureRecognizer, answer)
            return answer
        }

        /// 待たせるほかの指: 送りの祖先に付いた、端からの戻るでも送りでもない指（拡大の移りの閉じる指）。
        /// 1本ならパン（下へ引いて閉じる）、2本ならパンでない指も（つまんで閉じる）。SwiftUI の指（つまむと地図・2回押し）は止めない。
        /// 決まりは `PhotoZoom.holdsKind` と `PhotoZoom.holdsOtherPan`
        private func holdsBack(_ other: UIGestureRecognizer) -> Bool {
            guard handlers?.holdsOtherPulls == true, other !== pan, !isHold(other),
                  let view = other.view, let host else { return false }
            let twoFingers = other.numberOfTouches >= 2
            let kind = PhotoZoom.holdsKind(touches: other.numberOfTouches, pan: other is UIPanGestureRecognizer,
                                           edgePan: other is UIScreenEdgePanGestureRecognizer,
                                           onScrollView: view is UIScrollView,
                                           swiftUI: Self.isSwiftUI(other))
            guard kind else { return false }
            let stack = self.stack
            let holds = PhotoZoom.holdsOtherPan(aboveDetail: host.isDescendant(of: view),
                                                presented: stack?.presentingViewController != nil,
                                                insideStack: stack.map { view.isDescendant(of: $0.view) } ?? false,
                                                twoFingers: twoFingers)
            if holds, PreviewSession.pullProbe { DetailPullProbe.shared.held(NSStringFromClass(type(of: other))) }
            return holds
        }

        /// SwiftUI の指か（型の名前か、型の入っている部品が SwiftUI）。つまむと地図・2回押しの指を待たせないため
        private static func isSwiftUI(_ recognizer: UIGestureRecognizer) -> Bool {
            NSStringFromClass(type(of: recognizer)).contains("SwiftUI")
                || Bundle(for: type(of: recognizer)).bundlePath.contains("SwiftUI.framework")
        }

        // MARK: UI テストの事実取り: 指の問い合わせと状態の移り（`DetailPullProbe.trace`・2026-12-02 Mac の回 2094）

        /// 問い合わせが来た相手の指（状態の移りを見るため、こちらを的に足したもの）。外すときに的を外す
        private var watched: [ObjectIdentifier: WeakRecognizer] = [:]

        private final class WeakRecognizer {
            weak var recognizer: UIGestureRecognizer?
            init(_ recognizer: UIGestureRecognizer) { self.recognizer = recognizer }
        }

        private func traceName(_ recognizer: UIGestureRecognizer) -> String {
            if recognizer === pan { return "pan" }
            if recognizer === hold { return "hold" }
            if recognizer === pinchHold { return "pinchHold" }
            let name = NSStringFromClass(type(of: recognizer))
            return name.split(separator: ".").last.map(String.init) ?? name
        }

        private func traceAsk(_ question: String, _ mine: UIGestureRecognizer, _ other: UIGestureRecognizer?, _ answer: Bool) {
            guard PreviewSession.pullProbe else { return }
            let touches = (other ?? mine).numberOfTouches
            DetailPullProbe.shared.trace("ask/\(question)/\(traceName(mine))/\(other.map(traceName) ?? "-")/n\(touches)/\(answer ? 1 : 0)")
            if let other { watch(other) }
        }

        /// 相手の指の状態の移りを受ける（的を足すだけ。相手の動きは変えない）
        private func watch(_ recognizer: UIGestureRecognizer) {
            let key = ObjectIdentifier(recognizer)
            guard watched[key]?.recognizer == nil else { return }
            recognizer.addTarget(self, action: #selector(watchedMoved(_:)))
            watched[key] = WeakRecognizer(recognizer)
        }

        /// 送りの祖先（窓まで）に付いた指を全部見る（問い合わせの来ない指も状態の移りを出す）
        private func watchAncestors(of scroll: UIScrollView) {
            var kinds: [String] = []
            var view = scroll.superview
            while let current = view {
                let viewName = NSStringFromClass(type(of: current)).split(separator: ".").last.map(String.init) ?? ""
                for recognizer in current.gestureRecognizers ?? [] {
                    let edge = (recognizer as? UIScreenEdgePanGestureRecognizer).map { "!edge\($0.edges.rawValue)" } ?? ""
                    kinds.append("\(traceName(recognizer))@\(viewName)\(edge)\(recognizer.isEnabled ? "" : "!off")")
                    watch(recognizer)
                }
                view = current.superview
            }
            DetailPullProbe.shared.ancestors(kinds)
        }

        private func unwatchAll() {
            for box in watched.values {
                box.recognizer?.removeTarget(self, action: #selector(watchedMoved(_:)))
            }
            watched = [:]
        }

        @objc private func watchedMoved(_ recognizer: UIGestureRecognizer) { traceState(recognizer) }

        private func traceState(_ recognizer: UIGestureRecognizer) {
            guard PreviewSession.pullProbe else { return }
            let state: String
            switch recognizer.state {
            case .possible: state = "possible"
            case .began: state = "began"
            case .changed: state = "changed"
            case .ended: state = "ended"
            case .cancelled: state = "cancelled"
            case .failed: state = "failed"
            @unknown default: state = "other"
            }
            var entry = "state/\(traceName(recognizer))/\(state)/n\(recognizer.numberOfTouches)"
            if recognizer.state != .changed, let pan = recognizer as? UIPanGestureRecognizer {
                entry += "/d\(Int(pan.translation(in: nil).x))/v\(Int(pan.velocity(in: nil).x))"
            }
            DetailPullProbe.shared.trace(entry)
        }
    }
}
#endif
