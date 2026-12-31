import SwiftUI

/// カプセルの機械。主ボタンは「硬貨を入れて回す」1つ: 硬貨が入れ口へ飛び、ハンドルが自分で1周してカプセルが落ちる。
/// ハンドルを指で回しても出る。**途中で離すとハンドルは戻り、硬貨は減らない**（部品と硬貨は、1周したときにサーバーが決める）。
///
/// 動かない絵は `TrunkGachaLayer`、動く物（山、腕、硬貨、取り出し口）は別の層。待っている間は何も回さない。
/// 「視差効果を減らす」の人には動きを出さず、終わった形をすぐ出す（触覚と、かみ合う、着く、割れる音は残す）
struct TrunkGachaView: View {
    @ObservedObject var model: TrunkViewModel
    /// 前の画面が知っている硬貨の数（はじめての硬貨の案内）。トランクを読めるまで数の行に出す
    var knownCoins: Int? = nil
    var ownerName: String? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ToastSender private var toasts
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var auth: AuthStore
    @State private var phase: TrunkGachaPhase = .idle
    /// 画面に出ているか（1周したあと返事を待つ間に戻った人へ、一言で知らせる）
    @State private var visible = false
    @State private var crank = TrunkCrank()
    /// 見せるハンドルの角度（跳ぶ、行き過ぎて戻る、揺れるまで）
    @State private var lever = 0.0
    @State private var pile = TrunkPileModel()
    @State private var feels = TrunkFeelBeat()
    @State private var result: TrunkGachaResult?
    /// 開けた画面で動かす絵（カプセルが止まったあとに作っておく）と、開けている画面
    @State private var pictures: TrunkGachaPictures?
    @State private var opening: TrunkGachaOpening?
    /// 手に取るときに開くふたの角度
    @State private var lift = 0.0
    /// 開けた画面の「もう1回まわす」を押した（閉じたら続けて回す）
    @State private var againRequested = false
    /// ハンドルが自分で回っている。その間は指で回さない
    @State private var autoTurning = false
    /// この押さえの用は済んだ（回せずに揺れた、1周した）。指を離すまで、もう何もしない
    @State private var spent = false
    /// ハンドルを押さえている。電話や裏に回って取り消されても必ず下がる
    @GestureState private var touching = false
    /// 回し始めてから元へ戻るまで見せる枚数（入れた1枚を引いた数）
    @State private var paid: Int?
    /// 飛んでいる硬貨（飛び始めた時刻と、重ねた硬貨のいちばん上の位置）
    @State private var flight: (start: Date, from: CGPoint)?
    /// カプセルが落ち始めた時刻
    @State private var dropAt: Date?
    /// 開いたときに1度だけ、ガラスを光が通った
    @State private var swept = false
    /// 重ねた硬貨と機械の枠（`space` の座標）と、機械の大きさを決める行の高さ
    @State private var stackFrame = CGRect.zero
    @State private var machineFrame = CGRect.zero
    @State private var origin = CGPoint.zero
    @State private var rowHeight = 22.0
    @State private var bottomHeight = 102.0
    /// 投稿の画面を開くためだけに使う。**見張らない**（2026-12-11・トランクを軽くする）: 見張ると、タブの切り替えや
    /// 知らせの数が変わるたびに、この画面とトランクの絵まで描き直していた
    private var tabRouter: TabRouter { TabRouter.shared }

    /// 硬貨が飛ぶ座標の名前
    nonisolated private static let space = "trunk.gacha.space" // 寸法を測る閉包（@Sendable）からも読む（2026-11-25 Swift 6）

    /// 数の行に出す枚数（まだ分からなければ nil）
    private var shownCoins: Int? { TrunkGachaFlow.shownCoins(stored: model.state?.coins, known: knownCoins, paid: paid) }
    private var coins: Int { shownCoins ?? 0 }
    /// トランクを読めているか。読めるまで、硬貨が 0 枚のとき・回すときの操作は出さない（2026-12-27 判断、札 #1099）
    private var ready: Bool { model.reading == .ready }
    private var offline: Bool { connectivity.isOffline }
    /// 部品が全部そろった（2026-11-29 判断（札 #763）: 機械を止めて「部品が全部そろいました」）
    private var complete: Bool { TrunkPartsBoxText.allCollected(model.state?.ownedParts ?? []) }
    private var canTurn: Bool {
        TrunkGachaFlow.canTurn(reading: model.reading, coins: coins, offline: offline, busy: model.busy, complete: complete)
    }

    var body: some View {
        stage
        .viewTypeBoundary()
        .background { TrunkStyle.stageBackground(centerY: 0.38) }
        .navigationTitle(L("カプセルの機械", "Capsule machine"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    TrunkGachaOddsView()
                } label: {
                    Text(L("中身と確率", "Odds"))
                        .font(.subheadline)
                        .underline()
                        .foregroundStyle(WebTheme.accent)
                        .frame(minHeight: WebTheme.minTapTarget)
                }
                .accessibilityIdentifier("trunk.gacha.odds")
            }
        }
        .trunkFeel(feels)
        .task { if model.state == nil { await model.loadOrSaved(offline: connectivity.isOffline) } }
        .onAppear {
            visible = true
            // 押した瞬間に遅れなく鳴るよう、先に読み込む（2026-11-25）
            SoundEffects.prepare(SoundEffect.allCases)
            guard !reduceMotion else { swept = true; return }
            withAnimation(.linear(duration: TrunkMotion.sweepSeconds).delay(TrunkMotion.sweepDelay)) { swept = true }
        }
        .onDisappear {
            visible = false
            // 開けた画面が重なっただけなら、落ちた音の残りはそのまま
            if opening == nil { SoundEffects.stop() }
        }
        .fullScreenCover(item: $opening, onDismiss: closedOpen) { item in
            TrunkGachaOpenView(model: model, opening: item, onShown: taken, onLeave: { again in
                againRequested = again
                reset()
            }, onClosed: { present(nil) })
        }
        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.gacha")
    }

    /// 機械と硬貨と主ボタンの並び（残った高さに合わせて機械を縮める）
    private var stage: some View {
        GeometryReader { geo in
            let k = TrunkGachaFlow.scale(width: Double(geo.size.width), height: Double(geo.size.height), row: rowHeight, bottom: bottomHeight)
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    machine
                        .viewTypeBoundary()
                        .scaleEffect(k, anchor: .top)
                        .frame(width: 300 * k, height: 540 * k, alignment: .top)
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Self.space)) }, action: { machineFrame = $0 })
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                    coinRow.viewTypeBoundary()
                        .onGeometryChange(for: Double.self, of: { Double($0.size.height) }, action: { rowHeight = $0 })
                        .padding(.top, 2)
                    Spacer(minLength: 0)
                    bottom.viewTypeBoundary()
                        .onGeometryChange(for: Double.self, of: { Double($0.size.height) }, action: { bottomHeight = $0 })
                }
                flyingCoin(k).viewTypeBoundary()
            }
            // これより大きい字では、機械を縮めても下のボタンが画面から出る
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .coordinateSpace(.named(Self.space))
            .onGeometryChange(for: CGPoint.self, of: { $0.frame(in: .global).origin }, action: { origin = $0 })
        }
    }

    /// 重ねた硬貨のいちばん上から入れ口へ、横を向きながら飛ぶ
    @ViewBuilder
    private func flyingCoin(_ k: Double) -> some View {
        if let flight {
            let to = CGPoint(x: Double(machineFrame.minX) + 92 * k, y: Double(machineFrame.minY) + 358.5 * k)
            TimelineView(.animation) { time in
                let t = time.date.timeIntervalSince(flight.start), fly = TrunkMotion.coinFly(elapsed: t), size = 1 + (k - 1) * fly.along
                TrunkCoinMark(size: 26)
                    .scaleEffect(x: fly.width * size, y: size)
                    .position(x: Double(flight.from.x) + Double(to.x - flight.from.x) * fly.along + fly.side,
                              y: Double(flight.from.y) + Double(to.y - flight.from.y) * fly.along)
                    .opacity(t < TrunkMotion.coinFlySeconds ? 1 : 0)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: 機械（300×540 の座標）

    private var machine: some View {
        ZStack(alignment: .topLeading) {
            Group {
                TrunkGachaLayer(kind: .floor)
                TrunkGachaLayer(kind: .well)
                globe.viewTypeBoundary()
                TrunkGachaLayer(kind: .glass)
                sweep.viewTypeBoundary()
                TrunkGachaLayer(kind: .front)
            }
            if let flight { TrunkGachaSinkingCoin(start: flight.start) }
            crankControl.viewTypeBoundary()
                .offset(x: TrunkGachaArt.crank.x - 54, y: TrunkGachaArt.crank.y - 54)
            TrunkGachaMouth(top: lift > 0 ? nil : result.map { Color(trunk: TrunkGachaColors.top($0.part)) }, dropAt: dropAt, lift: lift)
            // 回せないときは、入れ口とハンドルにだけ影を落とす（球と胴は明るいまま）
            if phase == .idle, ready, !complete, coins == 0 || offline { shade.viewTypeBoundary() }
            if phase == .out { takeButton.viewTypeBoundary() }
        }
        .frame(width: 300, height: 540, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("黒塗りに真鍮の金具のカプセルの機械", "A black capsule machine with brass fittings"))
    }

    /// 球の中: カプセルの山。全部そろったら、自分のトランク（最後の1つを開け終えてから替える）
    @ViewBuilder
    private var globe: some View {
        if complete, phase == .idle, let state = model.state {
            TrunkFigure(model: state.effectiveModel, posts: state.posts ?? 0, stuck: state.stuck, ownerName: ownerName,
                        parts: state.equipped, wrinkles: TrunkWrinkles(userId: auth.userId).strengths, width: 164, tagPicks: state.tagPicks)
                .offset(x: 68, y: 96)
                .accessibilityHidden(true)
        } else {
            TrunkGachaPileView(model: pile)
        }
    }

    private var sweep: some View {
        LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.2), Color.white.opacity(0)], startPoint: .leading, endPoint: .trailing)
            .frame(width: 45, height: 294)
            .rotationEffect(.degrees(-18))
            .offset(x: swept ? 332 : -88, y: -18)
            .opacity(swept || phase != .idle ? 0 : 1)
            .frame(width: 260, height: 260, alignment: .topLeading)
            .clipShape(Circle())
            .offset(x: 20, y: 12)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var shade: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9).frame(width: 66, height: 86).offset(x: 59, y: 323)
            Circle().frame(width: 78, height: 78).offset(x: 150, y: 325)
        }
        .foregroundStyle(Color(trunk: TrunkRGBA(0x060608, alpha: 0.5)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 出てきたカプセルを押しても開く（縮めた機械でも 44 を割らない）
    private var takeButton: some View {
        let height = machineFrame.width > 0 ? max(78, 44 * 300 / Double(machineFrame.width)) : 78
        return Button(action: openCapsule) {
            Color.clear.frame(width: 116, height: height).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TrunkGachaText.openCapsule)
        .accessibilityIdentifier("trunk.gacha.capsule")
        .offset(x: 92, y: 463 - height / 2)
    }

    /// ハンドル。指の角度は、回らない枠（108×108）で測る
    private var crankControl: some View {
        TrunkGachaLever(angle: lever, lit: phase == .idle ? 0 : crank.litTicks)
            .contentShape(Circle())
            .gesture(crankGesture)
            .onChange(of: touching) { _, now in if !now { Task { dropTouch() } } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(phase == .idle ? TrunkGachaText.spinTitle(coins: ready ? coins : nil) : TrunkGachaText.turningTitle(phase, auto: autoTurning))
            .accessibilityValue("\(crank.percent)%")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { Task { await turnOrWiggle() } }
            .accessibilityIdentifier("trunk.gacha.crank")
    }

    /// ハンドルを指で回す。押さえた所から回り始め、少し動いたら硬貨が入る。
    /// 離したときの行き先は `TrunkGachaFlow.release`（1周、押しただけ、途中）
    private var crankGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard !spent, !autoTurning, phase == .idle || phase == .turning else { return }
                guard phase == .turning || canTurn else {
                    spent = true
                    Task { await wiggle() }
                    return
                }
                let dx = Double(value.location.x) - 54, dy = Double(value.location.y) - 54
                guard crank.isHolding else {
                    model.actionError = nil
                    if phase == .idle { crank = TrunkCrank() }
                    crank.begin(dx: dx, dy: dy)
                    return
                }
                let passed = crank.drag(dx: dx, dy: dy)
                if phase == .idle, crank.moved > TrunkCrank.tapSlop {
                    let from = startTurning()
                    Task { await insertCoin(from: from, start: Date()) }
                }
                if passed > 0 && !reduceMotion {
                    withAnimation(.timingCurve(TrunkMotion.toothSnapCurve, duration: TrunkMotion.detentSnapSeconds)) { lever = crank.angle }
                } else {
                    lever = crank.angle
                }
                if passed > 0 { crossed() }
                if crank.isDone {
                    spent = true
                    crank.letGo()
                    Task { await draw() }
                }
            }
            .onEnded { _ in
                spent = false
                guard crank.isHolding, !autoTurning else { return }
                let next = TrunkGachaFlow.release(crank)
                crank.letGo()
                switch next {
                case .draw: break
                case .autoTurn: Task { await autoTurn() }
                case .springBack: springBack()
                }
            }
            .updating($touching) { _, state, _ in state = true }
    }

    /// 離した知らせ（`onEnded`）が来ないまま押さえが取り消された: 途中なら元へ戻す。押しただけでも回さない
    private func dropTouch() {
        guard !touching else { return }
        spent = false
        guard crank.isHolding else { return }
        crank.letGo()
        if phase == .turning { springBack() }
    }

    /// 読み上げの「まわす」
    private func turnOrWiggle() async {
        if phase == .idle, !canTurn { await wiggle() } else { await autoTurn() }
    }

    /// 回せないハンドルを触った: 小さく揺れる
    private func wiggle() async {
        guard !reduceMotion else { return }
        for step in TrunkMotion.wiggle {
            withAnimation(.timingCurve(TrunkBezier.ease, duration: step.seconds)) { lever = step.angle }
            try? await Task.sleep(nanoseconds: UInt64(step.seconds * 1_000_000_000))
        }
    }

    /// `start` から `seconds` 秒の時刻まで待つ（待ちを継ぎ足しても遅れがたまらない）
    private func wait(_ start: Date, _ seconds: Double) async {
        let left = start.addingTimeInterval(seconds).timeIntervalSinceNow
        if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
    }

    /// 硬貨を入れてハンドルが自分で1周する。途中で画面を離れたら、元へ戻して送らない（硬貨は減らない）
    private func autoTurn() async {
        guard !autoTurning, phase == .idle, canTurn else { return }
        autoTurning = true
        defer { autoTurning = false }
        model.actionError = nil
        crank = TrunkCrank()
        let from = startTurning()
        if reduceMotion {
            for _ in TrunkMotion.toothSeconds { crank.autoAdvance() }
            lever = crank.angle
            crossed()
        } else {
            let start = Date()
            await insertCoin(from: from, start: start)
            var t = TrunkMotion.coinSeconds
            for (i, seconds) in TrunkMotion.toothSeconds.enumerated() {
                guard TrunkGachaFlow.keepsAutoTurning(visible: visible) else { return reset() }
                let half = seconds / 2
                withAnimation(.timingCurve(TrunkMotion.toothCreepCurve, duration: half)) { lever = (Double(i) + TrunkMotion.toothCreep) * TrunkCrank.tickStep }
                await wait(start, t + half)
                crank.autoAdvance()
                crossed()
                withAnimation(.timingCurve(TrunkMotion.toothSnapCurve, duration: half)) { lever = crank.angle }
                t += seconds
                await wait(start, t)
            }
            guard TrunkGachaFlow.keepsAutoTurning(visible: visible) else { return reset() }
        }
        autoTurning = false
        await draw()
    }

    /// 回し始める。数の行から1枚引き、その硬貨があった所（重ねたいちばん上）を返す
    private func startTurning() -> CGPoint {
        let top = CGPoint(x: Double(stackFrame.minX) + TrunkCoinStack.xShift(TrunkCoinStack.drawn(coins) - 1) + 13, y: Double(stackFrame.minY) + 7)
        paid = max(0, coins - 1)
        phase = .turning
        return top
    }

    /// 硬貨が入れ口へ飛んで、口の中へ落ちる（落ち始めに口の「チン」、底で受け皿に当たる）
    private func insertCoin(from: CGPoint, start: Date) async {
        guard !reduceMotion else { return }
        flight = (start, from)
        await wait(start, TrunkMotion.coinFlySeconds)
        // 飛んでいる間に離した
        guard flight?.start == start else { return }
        hit(.coin)
        await wait(start, TrunkMotion.coinSeconds)
        if flight?.start == start { flight = nil }
    }

    /// 触覚と音。画面を出たあとは、待っていた続きが来ても何も出さない
    private func hit(_ feel: TrunkFeel) {
        if visible { feels.hit(feel, still: reduceMotion) }
    }

    /// 目盛りを越えた: 触覚と音。中の山がごろごろ動く
    private func crossed() {
        let tooth = crank.litTicks - 1
        hit(.tooth(tooth))
        guard !reduceMotion else { return }
        pile.change { $0.stir(crank.isDone ? 1.15 : 0.62 + 0.5 * TrunkMotion.toothWeight(tooth)) }
    }

    /// ハンドルを元へ戻す（硬貨は減っていない）。目盛りの灯りも消える
    private func springBack() {
        phase = .idle
        paid = nil
        flight = nil
        crank = TrunkCrank()
        guard !reduceMotion else { lever = 0; return }
        withAnimation(.timingCurve(TrunkMotion.springBackCurve, duration: TrunkMotion.springBackSeconds)) { lever = 0 }
        pile.change { $0.refill(); $0.stir(0.35) }
    }

    // MARK: 硬貨の数と下のボタン

    /// 手元の枚数だけ重ねた硬貨（5枚まで描き、数は字で）と等幅の数字。0枚は影絵
    private var coinRow: some View {
        HStack(spacing: 10) {
            TrunkCoinStackView(coins: coins, size: 26)
                // まだ枚数が分からない間は、0枚の影絵を見せない（場所だけ取る）
                .opacity(shownCoins == nil ? 0 : 1)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Self.space)) }, action: { stackFrame = $0 })
            HStack(spacing: 4) {
                Text(L("硬貨", "Coins"))
                    .font(.subheadline)
                // 数は SF の等幅の数字（`JPFont.mono`）
                Text(shownCoins.map { "\($0)" } ?? "—")
                    .font(JPFont.mono(15, medium: true, relativeTo: .subheadline))
                // 英語は数のあとに字を置かない（空の字と余白を残さない）
                let unit = L("枚", "")
                if !unit.isEmpty, shownCoins != nil {
                    Text(unit)
                        .font(.subheadline)
                }
            }
            .foregroundStyle(WebTheme.text)
            if let note = TrunkGachaText.coinRowNote(coins: shownCoins, complete: complete) {
                Text(note)
                    .font(JPFont.footnote)
                    .foregroundStyle(TrunkStyle.faint)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trunk.gacha.coins")
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            switch phase {
            case .idle:
                switch TrunkGachaFlow.bottom(reading: model.reading, coins: coins, complete: complete) {
                case .unread:
                    unread.viewTypeBoundary()
                case .complete:
                    completeControls
                case .spin:
                    Button { Task { await autoTurn() } } label: {
                        TrunkButtonFace(title: TrunkGachaText.spinTitle(coins: coins))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canTurn)
                    .accessibilityIdentifier("trunk.gacha.insert")
                case .post:
                    // 硬貨 0: 埋め方の一手（投稿へ1回で・2026-11-12 判断）
                    Button { tabRouter.openPost(.photo) } label: {
                        TrunkButtonFace(title: L("写真を投稿する", "Post a photo"))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trunk.gacha.post")
                }
            case .turning, .waiting:
                // 主ボタンと同じ高さ 50 で入れ替え、帯を跳ねさせない
                TrunkTurningFace(title: TrunkGachaText.turningTitle(phase, auto: autoTurning))
            case .out:
                Button(action: openCapsule) {
                    TrunkButtonFace(title: TrunkGachaText.openCapsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trunk.gacha.openCapsule")
            }
            if !(phase == .idle && complete) { hint }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 26)
    }

    /// 下の1行: 次にできること。回せなかったら、そのわけ（空の回も高さを取って帯を跳ねさせない）
    private var hint: some View {
        let error = phase == .idle ? model.actionError : nil
        let text = error ?? (phase == .idle && !ready || phase == .turning && autoTurning ? "" : TrunkGachaText.spinHint(coins: coins, phase: phase, offline: offline))
        return Text(text.isEmpty ? " " : text)
            .font(JPFont.footnote)
            .foregroundStyle(error == nil ? TrunkStyle.faint : WebTheme.danger)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(text.isEmpty)
            .accessibilityIdentifier(offline && phase == .idle ? "trunk.gacha.offline" : "trunk.gacha.hint")
    }

    /// 読めるまで: 主ボタンの形の灰。読めなければ、わけと「もう一度」（0枚のときの「写真を投稿する」は出さない）
    @ViewBuilder
    private var unread: some View {
        if let failure = model.reading.failure {
            JPStateBand(kind: failure.isOffline ? .offline : .partial, title: failure.title, message: failure.message,
                        actionIdentifier: "trunk.gacha.retry") {
                Task { await model.loadOrSaved(offline: connectivity.isOffline) }
            }
        } else {
            Capsule().fill(WebTheme.surface4)
                .frame(height: JPHeight.primaryButton)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("読み込み中", "Loading"))
                .accessibilityIdentifier("trunk.gacha.loading")
        }
    }

    /// 全部そろった（2026-11-29 判断（札 #763））: 見出しと一行と「部品箱を見る」だけ（回すボタンは出さない）
    private var completeControls: some View {
        VStack(spacing: 6) {
            Text(TrunkCompleteText.title)
                .font(JPFont.display(20, relativeTo: .title3))
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("trunk.gacha.complete")
            Text(TrunkCompleteText.note)
                .font(JPFont.footnote)
                .foregroundStyle(TrunkStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink {
                TrunkPartsBoxView(model: model)
            } label: {
                TrunkButtonFace(title: TrunkCompleteText.openBox)
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            .accessibilityIdentifier("trunk.gacha.openBox")
        }
    }

    /// 1周した: 8° 行き過ぎて戻る間に、サーバーに回してもらう。返事が遅い間は、中の山が小さく動き続ける
    private func draw() async {
        guard phase == .turning else { return }
        phase = .waiting
        let start = Date()
        let motion = Task { @MainActor in
            guard !reduceMotion else { return }
            pile.change { $0.pullOut() }
            withAnimation(.timingCurve(TrunkBezier.easeOut, duration: TrunkMotion.windUpOutSeconds)) { lever = TrunkCrank.goal + TrunkMotion.windUpOvershoot }
            await wait(start, TrunkMotion.windUpOutSeconds)
            withAnimation(.timingCurve(TrunkMotion.windUpBackCurve, duration: TrunkMotion.windUpBackSeconds)) { lever = TrunkCrank.goal }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 700_000_000)
                if !Task.isCancelled { pile.change { $0.stir(0.35) } }
            }
        }
        let got = await model.gacha(offline: connectivity.isOffline)
        if !reduceMotion { await wait(start, TrunkMotion.windUpOutSeconds + TrunkMotion.windUpBackSeconds) }
        motion.cancel()
        guard let got else { return springBack() }
        guard visible else {
            // 返事を待つ間に戻った: 出た部品は部品箱に入っている（持っている部品なら硬貨は戻っている）
            toasts.show(TrunkGachaText.arrivedWhileAway(got), kind: .info)
            return reset()
        }
        result = got
        if !reduceMotion {
            let drop = Date().addingTimeInterval(TrunkMotion.chuteSeconds)
            hit(.chute)
            dropAt = drop
            await wait(drop, TrunkMotion.landsAt)
            pile.change { $0.stir(0.16) }
        }
        phase = .out
        hit(.land)
        if let drop = dropAt {
            await wait(drop, TrunkMotion.landsAt + TrunkMotion.bounceSeconds)
            if dropAt == drop, opening == nil { hit(.bounce) }
            await wait(drop, TrunkMotion.dropSeconds)
            guard dropAt == drop else { return }
            dropAt = nil
        }
        if phase == .out, opening == nil { pictures = makePictures(got) }
    }

    private func makePictures(_ result: TrunkGachaResult) -> TrunkGachaPictures {
        TrunkGachaPictures(result, state: model.state, ownerName: ownerName, wrinkles: TrunkWrinkles(userId: auth.userId).strengths)
    }

    /// 出てきたカプセルを、その場所と向きのまま手に取って開ける
    private func openCapsule() {
        guard phase == .out, opening == nil, let result else { return }
        model.actionError = nil
        let k = Double(machineFrame.width) / 300
        let at = TrunkMotion.drop(elapsed: dropAt.map { Date().timeIntervalSince($0) } ?? TrunkMotion.dropSeconds)
        present(TrunkGachaOpening(result: result, pictures: pictures ?? makePictures(result),
                                  x: Double(origin.x + machineFrame.minX) + Double(TrunkGachaArt.mouth.x + TrunkGachaArt.capsuleRest.x + at.x) * k,
                                  y: Double(origin.y + machineFrame.minY) + Double(TrunkGachaArt.mouth.y + TrunkGachaArt.capsuleRest.y + at.y) * k,
                                  size: 40 * k, turn: at.turn))
        if !reduceMotion { hit(.flap) }
    }

    /// 開けた画面が出た: 取り出し口のカプセルを引き取り、ふたを開く（先に消すと、1コマ見えなくなる）
    private func taken() {
        withAnimation(reduceMotion ? nil : .timingCurve(TrunkBezier.easeOut, duration: TrunkMotion.liftSeconds)) { lift = TrunkMotion.liftDegrees }
    }

    /// 全画面が下からせり上がらないように出し入れする（移り変わりは開けた画面が自分で描く）
    private func present(_ next: TrunkGachaOpening?) {
        var plain = Transaction()
        plain.disablesAnimations = true
        withTransaction(plain) { opening = next }
    }

    /// 開けた画面を閉じた（「もう1回まわす」なら続けて回す）
    private func closedOpen() {
        // 開けた画面を閉じて機械に戻っている（全画面の間に `onDisappear` が来ていても、続けて回せるように）
        visible = true
        let again = againRequested
        againRequested = false
        guard TrunkGachaFlow.afterOpenClosed(again: again, coins: coins, offline: offline, complete: complete) else { return }
        Task { await autoTurn() }
    }

    private func reset() {
        phase = .idle
        paid = nil
        crank = TrunkCrank()
        lever = 0
        result = nil
        pictures = nil
        dropAt = nil
        lift = 0
        pile.change { $0.refill(); $0.settle() }
    }
}

/// カプセルの上の半分の色（部品の段で替える: ふつう＝飴色・めずらしい＝真鍮・とてもめずらしい＝金）
enum TrunkGachaColors {
    static func top(_ part: TrunkPart) -> TrunkRGBA {
        switch part.rarity {
        case .common: return TrunkRGBA(0xC98C3C)
        case .rare: return TrunkRGBA(0xC9A66B)
        case .veryRare: return TrunkRGBA(0xE3BF5E)
        }
    }
}

/// 段の印（ふつう＝灰の輪・めずらしい＝真鍮の丸・とてもめずらしい＝金のひし形に黒と真鍮の縁）。**色だけで分けない**
struct TrunkRarityMark: View {
    let rarity: TrunkPartRarity
    var size: Double = 12

    var body: some View {
        Group {
            switch rarity {
            case .common:
                Circle().strokeBorder(TrunkStyle.muted, lineWidth: 1.5)
            case .rare:
                Circle().fill(WebTheme.accent)
            case .veryRare:
                Rectangle()
                    .fill(Color(trunk: TrunkRGBA(0xE3C98F)))
                    .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 2).padding(-2))
                    .overlay(Rectangle().strokeBorder(WebTheme.accent, lineWidth: 1).padding(-3))
                    .rotationEffect(.degrees(45))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 中身と確率

/// 中身と確率（モック GachaOdds.dc.html）。**確率は必ず出す**（段の確率と、1点あたりの確率）
struct TrunkGachaOddsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(eyebrow: L("出る確率", "Odds"))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    .padding(.top, 12)
                VStack(spacing: 0) {
                    ForEach(Array(TrunkPartRarity.allCases.enumerated()), id: \.offset) { i, rarity in
                        HStack {
                            HStack(spacing: 10) {
                                TrunkRarityMark(rarity: rarity)
                                Text(rarity.name)
                                    .font(.subheadline)
                                    .foregroundStyle(WebTheme.text)
                            }
                            Spacer()
                            Text("\(rarity.percent)%")
                                .font(JPFont.mono(15, medium: true, relativeTo: .subheadline))
                                .foregroundStyle(WebTheme.text)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                        .overlay(alignment: .bottom) {
                            if i < TrunkPartRarity.allCases.count - 1 { TrunkStyle.line.frame(height: 1) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .trunkCard(radius: 14)
                .padding(.top, 8)
                // 1点あたり（段の確率 ÷ 段の点数）
                Text(L("同じ段の中は、どの部品も同じ確率です。1点あたり: ",
                       "Within a tier every part is equally likely. Per part: ")
                     + TrunkPartRarity.allCases.map { "\($0.name) \(TrunkGachaText.percentText(TrunkGachaText.perPart($0)))" }
                        .joined(separator: "\u{2002}"))
                    .font(JPFont.footnote)
                    .foregroundStyle(TrunkStyle.faint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                    .accessibilityIdentifier("trunk.odds.perPart")
                Text(eyebrow: L("入っている部品\u{2002}9種類\u{2002}108点", "Inside\u{2002}9 kinds\u{2002}108 parts"))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    .padding(.top, 24)
                VStack(spacing: 0) {
                    ForEach(Array(TrunkPartKind.allCases.enumerated()), id: \.offset) { i, kind in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title)
                                    .font(.subheadline)
                                    .foregroundStyle(WebTheme.text)
                                Text(kind.examples)
                                    .font(JPFont.footnote)
                                    .foregroundStyle(TrunkStyle.faint)
                            }
                            Spacer()
                            Text(L("\(TrunkPartKind.perKind)点", "\(TrunkPartKind.perKind)"))
                                .font(JPFont.mono(13))
                                .foregroundStyle(TrunkStyle.muted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .frame(minHeight: 48)
                        .overlay(alignment: .bottom) {
                            if i < TrunkPartKind.allCases.count - 1 { TrunkStyle.line.frame(height: 1) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .trunkCard(radius: 14)
                .padding(.top, 8)
                Text(TrunkGachaText.oddsNote)
                    .font(JPFont.footnote)
                    .foregroundStyle(TrunkStyle.faint)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.top, 16)
                    .padding(.bottom, 32)
            }
            .padding(.horizontal, 20)
        }
        .webScreen()
        .navigationTitle(L("中身と確率", "Odds"))
        .navigationBarTitleDisplayMode(.inline)
        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.odds")
    }
}

extension Animation {
    /// 案の頁の曲線（`TrunkBezier`）で動かす。2026-12-10 判断: 前は曲線の数を画面にも写して書いていて、
    /// `TrunkMotion` の曲線が使われずに残っていた。曲線の決まりは `TrunkMotion` の1か所だけにする
    static func timingCurve(_ curve: TrunkBezier, duration: Double) -> Animation {
        .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: duration)
    }
}

extension TrunkGachaView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TrunkGachaView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("stage", D.type { (v: V) in v.stage }),
            ("machine", D.type { (v: V) in v.machine }),
            ("globe", D.type { (v: V) in v.globe }),
            ("flyingCoin", D.type { (v: V) in v.flyingCoin(1) }),
            ("sweep", D.type { (v: V) in v.sweep }),
            ("shade", D.type { (v: V) in v.shade }),
            ("takeButton", D.type { (v: V) in v.takeButton }),
            ("crankControl", D.type { (v: V) in v.crankControl }),
            ("coinRow", D.type { (v: V) in v.coinRow }),
            ("bottom", D.type { (v: V) in v.bottom }),
            ("unread", D.type { (v: V) in v.unread }),
            ("completeControls", D.type { (v: V) in v.completeControls }),
        ]
    }
}
