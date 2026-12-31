import SwiftUI

/// カプセルの機械。主ボタンは「硬貨を入れて回す」1つ: 硬貨が入れ口へ飛び、ハンドルが自分で1周してカプセルが落ちる。
/// ハンドルを指で回しても出る。**途中で離すとハンドルは戻り、硬貨は減らない**（部品と硬貨は、1周したときにサーバーが決める）。
///
/// 動かない絵は `TrunkGachaLayer`、動く物（山、腕、硬貨、取り出し口）は別の層。待っている間は何も回さない。
/// 「視差効果を減らす」の人には動きを出さず、終わった形をすぐ出す（触覚と音は残す）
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
    @State private var ticks = 0
    @State private var drops = 0
    @State private var result: TrunkGachaResult?
    @State private var showOpen = false
    /// 開けた画面の「もう1回まわす」を押した（閉じたら続けて回す）
    @State private var againRequested = false
    /// ハンドルが自分で回っている。その間は指で回さない
    @State private var autoTurning = false
    /// 回せないハンドルを触った（1回の押さえで1回だけ揺れる）
    @State private var wiggled = false
    /// 飛んでいる硬貨（飛び始めた時刻と、重ねた硬貨のいちばん上の位置）
    @State private var flight: (start: Date, from: CGPoint)?
    /// カプセルが落ち始めた時刻
    @State private var dropAt: Date?
    /// 開いたときに1度だけ、ガラスを光が通った
    @State private var swept = false
    /// 重ねた硬貨と機械の枠（`space` の座標）と、機械の大きさを決める行の高さ
    @State private var stackFrame = CGRect.zero
    @State private var machineFrame = CGRect.zero
    @State private var rowHeight = 22.0
    @State private var bottomHeight = 102.0
    /// 投稿の画面を開くためだけに使う。**見張らない**（2026-12-11・トランクを軽くする）: 見張ると、タブの切り替えや
    /// 知らせの数が変わるたびに、この画面とトランクの絵まで描き直していた
    private var tabRouter: TabRouter { TabRouter.shared }

    /// 硬貨が飛ぶ座標の名前
    nonisolated private static let space = "trunk.gacha.space" // 寸法を測る閉包（@Sendable）からも読む（2026-11-25 Swift 6）

    /// 数の行に出す枚数（まだ分からなければ nil）
    private var shownCoins: Int? { TrunkGachaFlow.shownCoins(stored: model.state?.coins, known: knownCoins, phase: phase) }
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
        .sensoryFeedback(.selection, trigger: ticks)
        .sensoryFeedback(.impact(weight: .heavy), trigger: drops)
        .task { if model.state == nil { await model.loadOrSaved(offline: connectivity.isOffline) } }
        .onAppear {
            visible = true
            // 押した瞬間に遅れなく鳴るよう、先に読み込む（2026-11-25）
            SoundEffects.prepare([.coinIn, .trunkTick, .capsuleDrop, .capsuleOpen])
            guard !reduceMotion else { swept = true; return }
            withAnimation(.linear(duration: TrunkMotion.sweepSeconds).delay(TrunkMotion.sweepDelay)) { swept = true }
        }
        .onDisappear { visible = false }
        .fullScreenCover(isPresented: $showOpen, onDismiss: closedOpen) {
            if let result {
                TrunkGachaOpenView(model: model, result: result, onAgain: { againRequested = true })
            }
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
            .coordinateSpace(.named(Self.space))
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
            TrunkGachaMouth(top: result.map { Color(trunk: TrunkGachaColors.top($0.part)) }, dropAt: dropAt)
            // 回せないときは、入れ口とハンドルにだけ影を落とす（球と胴は明るいまま）
            if phase == .idle, ready, !complete, coins == 0 || offline { shade.viewTypeBoundary() }
            if phase == .out { takeButton.viewTypeBoundary() }
        }
        .frame(width: 300, height: 540, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("黒塗りに真鍮の金具のカプセルの機械", "A black capsule machine with brass fittings"))
    }

    /// 球の中: カプセルの山。全部そろったら、自分のトランク
    @ViewBuilder
    private var globe: some View {
        if complete, let state = model.state {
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
        return Button { showOpen = true } label: {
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
                guard !autoTurning, phase == .idle || phase == .turning else { return }
                guard phase == .turning || canTurn else {
                    if !wiggled { wiggled = true; Task { await wiggle() } }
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
                    let from = coinTop
                    phase = .turning
                    Task { await insertCoin(from: from, start: Date()) }
                }
                if passed > 0 && !reduceMotion {
                    withAnimation(.timingCurve(TrunkMotion.toothSnapCurve, duration: TrunkMotion.detentSnapSeconds)) { lever = crank.angle }
                } else {
                    lever = crank.angle
                }
                if passed > 0 { crossed() }
                if crank.isDone { Task { await draw() } }
            }
            .onEnded { _ in
                wiggled = false
                guard crank.isHolding, !autoTurning else { return }
                let next = TrunkGachaFlow.release(crank)
                crank.letGo()
                switch next {
                case .draw: break
                case .autoTurn: Task { await autoTurn() }
                case .springBack: springBack()
                }
            }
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
        let from = coinTop
        phase = .turning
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
        await draw()
    }

    /// 重ねた硬貨のいちばん上（回し始めると数の行は1枚引いて描くので、その前に読む）
    private var coinTop: CGPoint {
        CGPoint(x: Double(stackFrame.minX) + TrunkCoinStack.xShift(TrunkCoinStack.drawn(coins) - 1) + 13, y: Double(stackFrame.minY) + 7)
    }

    /// 硬貨が入れ口へ飛んで、口の中へ落ちる（落ち始めに「ちゃりん」）
    private func insertCoin(from: CGPoint, start: Date) async {
        guard !reduceMotion else { return }
        flight = (start, from)
        await wait(start, TrunkMotion.coinFlySeconds)
        // 飛んでいる間に離した
        guard flight?.start == start else { return }
        SoundEffects.play(.coinIn)
        await wait(start, TrunkMotion.coinSeconds)
        if flight?.start == start { flight = nil }
    }

    /// 目盛りを越えた: 触覚と音。中の山がごろごろ動く
    private func crossed() {
        ticks += 1
        TrunkSound.tick()
        guard !reduceMotion else { return }
        let tooth = crank.litTicks - 1
        pile.change { $0.stir(crank.isDone ? 1.15 : 0.62 + 0.5 * TrunkMotion.toothWeight(tooth)) }
    }

    /// ハンドルを元へ戻す（硬貨は減っていない）。目盛りの灯りも消える
    private func springBack() {
        phase = .idle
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
                Text(TrunkGachaText.turningTitle(phase, auto: autoTurning))
                    .jpCapsuleFace(font: JPFont.bodyEmphasis, text: WebTheme.accent, fill: Color.clear,
                                   border: WebTheme.accent.opacity(0.6), fullWidth: true,
                                   minHeight: JPHeight.primaryButton, textInset: nil)
            case .out:
                Button { showOpen = true } label: {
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
            dropAt = drop
            await wait(drop, TrunkMotion.landsAt)
            pile.change { $0.stir(0.16) }
        }
        phase = .out
        drops += 1
        TrunkSound.drop()
        guard let drop = dropAt else { return }
        await wait(drop, TrunkMotion.dropSeconds)
        if dropAt == drop { dropAt = nil }
    }

    /// 開けた画面を閉じた（「もう1回まわす」なら続けて回す）
    private func closedOpen() {
        reset()
        // 開けた画面を閉じて機械に戻っている（全画面の間に `onDisappear` が来ていても、続けて回せるように）
        visible = true
        let again = againRequested
        againRequested = false
        guard TrunkGachaFlow.afterOpenClosed(again: again, coins: coins, offline: offline, complete: complete) else { return }
        Task { await autoTurn() }
    }

    private func reset() {
        phase = .idle
        crank = TrunkCrank()
        lever = 0
        result = nil
        dropAt = nil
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

// MARK: - カプセルを開けた

/// カプセルを開けた（モック GachaOpen.dc.html・全画面。2026-11-23 札 #716 で owner の版の演出に）。
///
/// 全画面が出たあと（0.4 秒）、カプセルの半分2つが離れ（0.46 秒）、部品が 0.6 倍から出る。部品の後ろで光の筋がゆっくり回り、
/// 衝撃の輪が広がり、きらめきが瞬き、部品はゆっくり上下に揺れる。文は眉、見出し、線、一行、札、ボタンの順に少しずつ出る。
/// 持っている部品が出たら、一行で「硬貨を1枚戻しました」と言い、下のボタンは「もう1回まわす」だけ
/// （2026-11-29 判断（札 #763）: かけらをやめた。閉じるは左上の1つだけ・2026-11-30 札 #766 の1・`TrunkGachaText.OpenActions`）。新しい部品は成功の触覚1回、持っている部品は軽い1回。
/// 「視差効果を減らす」の人には動かさず、終わった形をすぐ出す（触覚は残す）
struct TrunkGachaOpenView: View {
    @ObservedObject var model: TrunkViewModel
    let result: TrunkGachaResult
    /// 「もう1回まわす」（閉じたあと機械が続けて回す）
    var onAgain: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ToastSender private var toasts
    /// 出た時刻（動きの起点）。動きを減らす設定では nil（終わった形）
    @State private var start: Date?
    @State private var successes = 0
    /// カプセルのふたが外れた（音と同じ瞬間の触覚・2026-11-25）
    @State private var pops = 0
    @State private var pieces = 0
    /// 段階で出た文の数（0〜6・時計ではなく段で出す）
    @State private var texts = 0
    /// 一度きりの動きが終わった（舞台の時計を 30 コマ毎秒に落とす）
    @State private var settled = false
    /// 画面に出ている（出ていない間は時計を止める）
    @State private var visible = false

    private var part: TrunkPart { result.part }
    private var equippedNow: Bool { model.state?.equipped.ids(part.kind).contains(part.id) ?? false }

    var body: some View {
        ZStack(alignment: .top) {
            TrunkStyle.stageBackground(centerY: 0.36)
            VStack(spacing: 0) {
                // 閉じるは左上のシートの「閉じる」（2026-11-13 owner 承認・#187。前は右上の白の字だけ）。
                // この画面の「閉じる」はここ1つ（下に副ボタンの「閉じる」を重ねない・2026-11-30 札 #766 の1）
                HStack {
                    SheetCloseButton(onContent: true)
                        .accessibilityIdentifier("trunk.gachaOpen.close")
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(height: 56)
                ScrollView {
                    VStack(spacing: 0) {
                        heading
                        // 時計で動かすのは舞台だけ（確かめ役の指摘 2026-11-23: 画面全体と読み上げの木を毎コマ作り直していた）。
                        // 一度きりの動きの間は毎コマ、出そろったら回り続ける物だけ 30 コマ毎秒、画面に出ていない間は止める
                        TimelineView(.animation(minimumInterval: TrunkOpenClock.frameInterval(settled: settled),
                                                paused: TrunkOpenClock.paused(started: start != nil, visible: visible))) { ctx in
                            stage(start.map { ctx.date.timeIntervalSince($0) } ?? 60)
                        }
                        info
                    }
                }
                actions
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: pops)
        .sensoryFeedback(.success, trigger: successes)
        .sensoryFeedback(.impact(weight: .light), trigger: pieces)
        .onAppear {
            visible = true
            begin()
        }
        .onDisappear { visible = false }
        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.gachaOpen")
    }

    /// 動きを始める。触覚は時間どおりに鳴らす
    private func begin() {
        guard start == nil else { return }
        if reduceMotion {
            texts = TrunkMotion.stageDelays.count
            settled = true
            // 動きを減らす設定でも、開いた音と触覚は残す
            popOpen()
            if result.duplicate { pieces += 1 } else { successes += 1 }
            return
        }
        start = Date()
        // ふたが外れる瞬間（半分2つが離れ始める `openDelay`）に、音と触覚を同時に
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(TrunkMotion.openDelay * 1_000_000_000))
            guard visible else { return }
            popOpen()
        }
        let partAt = TrunkOpenClock.partAt
        // 文は段で出す（眉、見出し、線、一行、札、ボタンの順に 0.5 秒で）
        for (i, delay) in TrunkMotion.stageDelays.enumerated() {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                withAnimation(.timingCurve(TrunkMotion.stageCurve, duration: TrunkMotion.stageSeconds)) { texts = max(texts, i + 1) }
            }
        }
        // 一度きりの動きが終わったら、舞台の時計を回り続ける物の速さに落とす
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(TrunkOpenClock.settleAt * 1_000_000_000))
            settled = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64((partAt + 0.3) * 1_000_000_000))
            if result.duplicate { pieces += 1 } else { successes += 1 }
        }
    }

    /// カプセルが開いた: 「ポンッ」ときらっとした音（`SoundEffect.capsuleOpen`）と、中くらいの触覚（2026-11-25 owner「カプセル開けた時も良い音」）
    private func popOpen() {
        pops += 1
        SoundEffects.play(.capsuleOpen)
    }

    /// 段階で出る文（i 番目が出たら、下から 12 上がりながら見える。動きは `begin` の `withAnimation`）
    private func stagger(_ i: Int) -> (opacity: Double, y: Double) {
        texts > i ? (1, 0) : (0, TrunkMotion.stageRise)
    }

    private var heading: some View {
        let eyebrow = stagger(0), title = stagger(1), rule = stagger(2), sub = stagger(3)
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                TrunkRarityMark(rarity: part.rarity, size: 9)
                Text(eyebrow: TrunkGachaText.eyebrow(part))
                    .font(JPFont.eyebrow)
                    .foregroundStyle(WebTheme.accent)
            }
            .padding(.top, 8)
            .opacity(eyebrow.opacity).offset(y: eyebrow.y)
            Text(TrunkGachaText.openTitle(part))
                .font(JPFont.display(22, relativeTo: .title2))
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .opacity(title.opacity).offset(y: title.y)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("trunk.gachaOpen.title")
            // 見出しの下の真鍮の細い線（右へ消える）
            LinearGradient(colors: [WebTheme.accent.opacity(0), WebTheme.accent.opacity(0.55), WebTheme.accent.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 64, height: 1)
                .padding(.top, 8)
                .opacity(rule.opacity)
                .accessibilityHidden(true)
            Text(result.duplicate ? TrunkGachaText.duplicateNote(refunded: result.refunded) : TrunkGachaText.freshNote)
                .font(JPFont.footnote)
                .foregroundStyle(TrunkStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.top, 6)
                .opacity(sub.opacity).offset(y: sub.y)
                .accessibilityIdentifier("trunk.gachaOpen.note")
            if result.duplicate {
                Text(TrunkGachaText.coinsInHand(model.state?.coins ?? result.coins))
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(TrunkStyle.faint)
                    .padding(.top, 4)
                    .opacity(sub.opacity).offset(y: sub.y)
                    .accessibilityIdentifier("trunk.gachaOpen.coins")
            }
        }
    }

    /// 開いたカプセルの半分2つと、真ん中の部品（後ろに光の放射と真鍮の淡い光、衝撃の輪、きらめき）
    private func stage(_ e: Double) -> some View {
        let split = TrunkBezier(0.2, 0.8, 0.2, 1).value(min(1, max(0, (e - TrunkMotion.openDelay) / TrunkMotion.splitSeconds)))
        let partAt = TrunkOpenClock.partAt
        let partP = TrunkBezier(0.2, 0.8, 0.2, 1).value(min(1, max(0, (e - partAt) / TrunkMotion.splitSeconds)))
        let shown = min(1, max(0, (e - partAt) / 0.4))
        let rays = min(1, max(0, (e - TrunkMotion.openDelay) / 0.5))
        let shock = TrunkMotion.shock(elapsed: e - partAt)
        let bob = start == nil ? 0 : TrunkMotion.bob(elapsed: max(0, e - partAt))
        return ZStack(alignment: .topLeading) {
            TrunkGachaRays()
                .frame(width: 340, height: 340)
                .rotationEffect(.degrees(start == nil ? 0 : e / TrunkMotion.raysSeconds * 360))
                .opacity(rays)
                .offset(x: 25, y: -5)
            TrunkStyle.glow(width: 330, height: 300).offset(x: 30, y: 10)
                .opacity(shown)
            capsuleHalf(top: true)
                .rotationEffect(.degrees(-24 * split))
                .offset(x: 40 + 95 * (1 - split), y: 30 + 95 * (1 - split))
            capsuleHalf(top: false)
                .rotationEffect(.degrees(18 * split))
                .offset(x: 226 - 91 * (1 - split), y: 250 - 95 * (1 - split))
            // 部品の下の影
            EllipticalGradient(colors: [Color.black.opacity(0.65), Color.black.opacity(0)])
                .frame(width: 120, height: 16)
                .offset(x: 135, y: 250)
                .opacity(shown)
            // 衝撃の輪
            Circle()
                .strokeBorder(Color(trunk: TrunkRGBA(r: 243, g: 220, b: 166, a: 0.7)), lineWidth: 2)
                .shadow(color: Color(trunk: TrunkRGBA(r: 243, g: 220, b: 166, a: 0.5)), radius: 9)
                .frame(width: 80, height: 80)
                .scaleEffect(shock.scale)
                .opacity(start == nil ? 0 : shock.opacity)
                .offset(x: 155, y: 120)
            ForEach(Array(Self.sparkles.enumerated()), id: \.offset) { _, s in
                let tw = start == nil ? (scale: 1.0, opacity: 0.8, rotation: 0.0)
                    : TrunkMotion.twinkle(elapsed: e - TrunkMotion.openDelay, delay: s.delay)
                TrunkSparkle()
                    .frame(width: s.size, height: s.size)
                    .scaleEffect(tw.scale)
                    .rotationEffect(.degrees(tw.rotation))
                    .opacity(tw.opacity)
                    .offset(x: s.x, y: s.y)
            }
            // 持っている部品（2026-11-29 判断（札 #763）・模型の案3）: 部品は影の形にし、右に戻った硬貨を大きく出す
            Group {
                if result.duplicate {
                    Color.white.opacity(TrunkPartsBoxText.missingShadowOpacity)
                        .frame(width: 160, height: 160)
                        .mask { TrunkPartView(part: part, size: 160, shadow: false) }
                } else {
                    TrunkPartView(part: part, size: 160)
                }
            }
            .frame(width: 160, height: 160)
            .scaleEffect(TrunkMotion.partFrom + (1 - TrunkMotion.partFrom) * partP)
            .opacity(start == nil ? 1 : shown)
            .offset(x: result.duplicate ? TrunkGachaText.refundLayout.partX : 115, y: 80 + bob)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TrunkPartDrawing.accessibilityLabel(part))
            .accessibilityAddTraits(.isImage)
            if result.duplicate {
                TrunkCoinMark(size: TrunkGachaText.refundLayout.coinSize)
                    .scaleEffect(TrunkMotion.partFrom + (1 - TrunkMotion.partFrom) * partP)
                    .opacity(start == nil ? 1 : shown)
                    .offset(x: TrunkGachaText.refundLayout.coinX, y: TrunkGachaText.refundLayout.coinY + bob)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 390, height: 360, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
    }

    /// きらめきの置き場（x・y・遅れ・大きさ）
    private static let sparkles: [(x: Double, y: Double, delay: Double, size: Double)] = [
        (92, 70, 0, 14), (280, 96, 0.7, 10), (262, 232, 1.3, 13), (86, 212, 1.9, 9), (190, 44, 0.4, 11), (300, 180, 2, 8),
    ]

    private func capsuleHalf(top: Bool) -> some View {
        ZStack {
            if top {
                Color(trunk: TrunkGachaColors.top(part))
                RadialGradient(stops: [Gradient.Stop(color: Color.white.opacity(0.4), location: 0),
                                       Gradient.Stop(color: Color.white.opacity(0), location: 0.42),
                                       Gradient.Stop(color: Color.black.opacity(0.55), location: 1)],
                               center: UnitPoint(x: 0.3, y: 0.22), startRadius: 0, endRadius: 120)
            } else {
                Color(trunk: TrunkRGBA(0xF4F1EA))
                RadialGradient(stops: [Gradient.Stop(color: Color.white.opacity(0.5), location: 0),
                                       Gradient.Stop(color: Color.white.opacity(0), location: 0.45),
                                       Gradient.Stop(color: Color.black.opacity(0.4), location: 1)],
                               center: UnitPoint(x: 0.3, y: 0.8), startRadius: 0, endRadius: 120)
            }
            // 切り口（暗い内側と白い縁）
            Capsule()
                .fill(top ? Color.black.opacity(0.55) : WebTheme.surface3.opacity(0.85))
                .overlay(Capsule().strokeBorder(Color.white.opacity(top ? 0.55 : 0.8), lineWidth: 1.6))
                .frame(width: 120, height: 20)
                .offset(y: top ? 30 : -30)
        }
        .frame(width: 120, height: 60)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: top ? 60 : 0, bottomLeadingRadius: top ? 0 : 60,
                                          bottomTrailingRadius: top ? 0 : 60, topTrailingRadius: top ? 60 : 0))
        .shadow(color: Color.black.opacity(0.6), radius: 9, x: 0, y: 10)
        .accessibilityHidden(true)
    }

    private var info: some View {
        let s = stagger(4)
        let owned = TrunkPartsBoxText.collected(model.state?.ownedParts ?? [], kind: part.kind)
        // 持っている部品でも同じ札（種類と集めた数）。2026-11-29（札 #763）: かけらの切符の札はやめた
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("\(part.kind.title)の部品", "\(part.kind.title) part"))
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.text)
                Text(L("集めた\(part.kind.tabName) \(owned) / 12", "\(part.kind.tabName) collected \(owned) / 12"))
                    .font(JPFont.mono(12))
                    .foregroundStyle(TrunkStyle.faint)
            }
            Spacer()
            Text(TrunkGachaText.agingNote)
                .font(JPFont.footnote)
                .foregroundStyle(TrunkStyle.muted)
                .multilineTextAlignment(.trailing)
                .lineSpacing(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .trunkCard(radius: 14)
        .padding(.horizontal, 20)
        .opacity(s.opacity)
        .offset(y: s.y)
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        let s = stagger(5)
        let coins = model.state?.coins ?? 0
        return VStack(spacing: 8) {
            if let error = model.actionError {
                Text(error)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .multilineTextAlignment(.center)
            }
            switch TrunkGachaText.openActions(duplicate: result.duplicate, coins: coins) {
            case .equip:
                Button {
                    Task {
                        guard let state = model.state else { return }
                        let next = TrunkEquipText.equipping(part, on: state.equipped)
                        guard !next.full else {
                            // いっぱい: 黙って外さず、付け替えの画面と同じ一言
                            model.actionError = TrunkEquipText.fullNote(part.kind)
                            return
                        }
                        let before = state.equipped
                        if await model.equip(next.equipped) {
                            dismiss()
                            // 「取り消す」で付ける前に戻す（2026-11-12 判断）
                            toasts.show(TrunkGachaText.equippedNotice(part),
                                        undo: ToastCenter.Undo(title: TrunkText.undoTitle) { [model] in await model.equip(before) })
                        }
                    }
                } label: {
                    TrunkButtonFace(title: equippedNow ? L("付けています", "Already on") : L("トランクに付ける", "Put it on my trunk"))
                }
                .buttonStyle(.plain)
                .disabled(model.busy || equippedNow)
                .accessibilityIdentifier("trunk.gachaOpen.equip")
                keepButton
            case .again:
                Button {
                    onAgain()
                    dismiss()
                } label: {
                    TrunkButtonFace(title: TrunkGachaText.againTitle)
                }
                .buttonStyle(.plain)
                .disabled(model.busy)
                .accessibilityIdentifier("trunk.gachaOpen.again")
            case .closeOnly:
                EmptyView()
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 26)
        .opacity(s.opacity)
        .offset(y: s.y)
    }

    /// 新しい部品の副ボタン「部品箱に入れる」（付けずにしまって閉じる）
    private var keepButton: some View {
        Button { dismiss() } label: {
            TrunkButtonFace(title: TrunkGachaText.keepTitle, kind: .secondary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trunk.gachaOpen.keep")
    }
}

/// 開けた画面の光の放射（20 本の筋・中心から外へ消える）。入力が無いので描き直さず、回すだけ
private struct TrunkGachaRays: View {
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: Double(size.width) / 2, y: Double(size.height) / 2)
            let r = Double(size.width) / 2
            var rays = Path()
            for i in 0..<20 {
                let a0 = (Double(i) * 18 - 90) * .pi / 180, a1 = (Double(i) * 18 + 6 - 90) * .pi / 180
                rays.move(to: c)
                rays.addLine(to: CGPoint(x: Double(c.x) + r * cos(a0), y: Double(c.y) + r * sin(a0)))
                rays.addLine(to: CGPoint(x: Double(c.x) + r * cos(a1), y: Double(c.y) + r * sin(a1)))
                rays.closeSubpath()
            }
            ctx.fill(rays, with: .radialGradient(Gradient(stops: [Gradient.Stop(color: Color(trunk: TrunkRGBA(r: 243, g: 220, b: 166, a: 0.18)), location: 0.18),
                                                                  Gradient.Stop(color: Color(trunk: TrunkRGBA(r: 243, g: 220, b: 166, a: 0)), location: 0.72)]),
                                                 center: c, startRadius: 0, endRadius: r))
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// きらめき（4方向の細い星・明るい真鍮）
private struct TrunkSparkle: View {
    var body: some View {
        Canvas { ctx, size in
            let k = Double(size.width) / 16
            var star = Path()
            let pts: [(Double, Double)] = [(0, -8), (1.8, -1.8), (8, 0), (1.8, 1.8), (0, 8), (-1.8, 1.8), (-8, 0), (-1.8, -1.8)]
            for (i, p) in pts.enumerated() {
                let pt = CGPoint(x: (p.0 + 8) * k, y: (p.1 + 8) * k)
                if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
            }
            star.closeSubpath()
            ctx.fill(star, with: .color(Color(trunk: TrunkRGBA(0xF3DCA6))))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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

private extension Animation {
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
