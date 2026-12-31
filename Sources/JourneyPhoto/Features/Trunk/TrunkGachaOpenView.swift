import SwiftUI
import UIKit

/// 開けた画面で動かす絵。機械の上で動く物が無い間に、1度だけ作る
struct TrunkGachaPictures {
    /// 部品のまわりに取る余白（影のぶん）
    static let margin = 12.0
    static let partSize = 186.0

    let part: Image?
    /// 自分のトランク（付ける前と付けたあと）。持っている部品なら無い
    private(set) var trunk: (before: Image, after: Image)?
    /// 部品がトランクに重なる所（360×300 の絵の座標）。見えない内張りと、いっぱいのときは無い
    private(set) var landing: (x: Double, y: Double, side: Double, turn: Double)?

    @MainActor
    init(_ result: TrunkGachaResult, state: TrunkState?, ownerName: String?, wrinkles: [String: Double]) {
        part = TrunkPartView(part: result.part, size: Self.partSize).padding(Self.margin).picture()
        guard !result.duplicate, let state else { return }
        let model = state.effectiveModel, posts = state.posts ?? 0, next = TrunkEquipText.equipping(result.part, on: state.equipped)
        func figure(_ parts: TrunkEquipped) -> Image? {
            TrunkFigure(model: model, posts: posts, stuck: state.stuck, ownerName: ownerName, parts: parts, wrinkles: wrinkles,
                        width: TrunkGachaFlow.trunkWidth, tagPicks: state.tagPicks).picture()
        }
        guard let before = figure(state.equipped), let after = figure(next.equipped) else { return }
        trunk = (before, after)
        if !next.full {
            landing = TrunkEquipText.landing(result.part, on: next.equipped, look: TrunkLooks.look(model, stage: TrunkAging.stage(posts: posts)))
        }
    }
}

/// 開けるカプセル: 出た物と、取り出し口での姿（画面の座標の中心、直径、向き）
struct TrunkGachaOpening: Identifiable {
    let id = UUID()
    let result: TrunkGachaResult
    let pictures: TrunkGachaPictures
    let x: Double, y: Double, size: Double, turn: Double
}

/// カプセルを開けた。取り出し口のカプセルが手元へ来て、割れて部品が見え、名前はそのあとに出る。
/// 画面を押すと早送り。「トランクに付ける」で、部品が下の自分のトランクへ飛んで付く。
/// 「視差効果を減らす」の人には動かさず、終わった形をすぐ出す
struct TrunkGachaOpenView: View {
    @ObservedObject var model: TrunkViewModel
    let opening: TrunkGachaOpening
    /// 画面に出た、閉じ始めた（機械を元へ戻す。true は「もう1回まわす」）、消え終わった
    let onShown: () -> Void
    let onLeave: (Bool) -> Void
    let onClosed: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ToastSender private var toasts
    @State private var clock: TrunkOpenClock?
    @State private var step = TrunkOpenClock.Step.held
    @State private var feels = TrunkFeelBeat()
    /// 地の濃さ（閉じるときは中身も一緒に薄れる）
    @State private var presence = 0.0
    /// 文を出した、面を光が通った
    @State private var shown = false
    @State private var glinted = false
    /// ボタンを押せる（文が見えてから。カプセルを続けて押した指で、付けてしまわない）
    @State private var pressable = false
    /// 付けている、飛び始めた時刻、付いた、付いた瞬間の沈み
    @State private var attaching = false
    @State private var flight: Date?
    @State private var fitted = false
    @State private var nudge = 0.0
    @State private var leaving = false
    @State private var trunkFrame = CGRect.zero

    private var part: TrunkPart { opening.result.part }
    private var duplicate: Bool { opening.result.duplicate }

    var body: some View {
        GeometryReader { geo in
            let height = Double(geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            VStack(spacing: 0) {
                header.viewTypeBoundary()
                GeometryReader { room in
                    page(width: Double(geo.size.width), height: height, room: room.size.height).viewTypeBoundary()
                }
                actions.viewTypeBoundary()
            }
            .contentShape(Rectangle())
            .onTapGesture { if step < .done { clock?.skip(at: Date()) } }
        }
        .opacity(reduceMotion || leaving ? presence : 1)
        .background { TrunkStyle.stageBackground(centerY: 0.36).opacity(presence) }
        .presentationBackground(Color.clear)
        .trunkFeel(feels)
        .onAppear {
            onShown()
            withAnimation(.timingCurve(TrunkBezier.easeInOut, duration: reduceMotion ? 0.2 : 0.34)) { presence = 1 }
            guard reduceMotion, !shown else { return }
            step = .done
            show()
            feels.hit(.pop)
        }
        // 閉じる操作を通らずに消えた（閉じたあとは、次の回の音を止めないよう何もしない）
        .onDisappear { if !leaving { SoundEffects.stop() } }
        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.gachaOpen")
    }

    private var header: some View {
        appearing(0, rise: 0) {
            HStack {
                SheetCloseButton(onContent: true, action: close)
                    .accessibilityIdentifier("trunk.gachaOpen.close")
                Spacer()
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 56)
    }

    /// 見出し、舞台、札。ふつうは1画面に収まり、字が大きいときだけ送れる
    private func page(width: Double, height: Double, room: Double) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                heading.viewTypeBoundary()
                stage.viewTypeBoundary()
                    .frame(minHeight: 150, maxHeight: .infinity)
                    .zIndex(1)
                card(width: width, height: height).viewTypeBoundary()
            }
            .frame(minHeight: room)
        }
        .scrollClipDisabled()
        .scrollBounceBehavior(.basedOnSize)
    }

    /// 部品が止まってから、順に下から上がって見える
    private func appearing<V: View>(_ i: Int, rise: Double = TrunkMotion.textRise, @ViewBuilder _ content: () -> V) -> some View {
        let delay = clock?.skippedAt == nil ? TrunkMotion.textDelays[i] : 0
        return content()
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : rise)
            .animation(reduceMotion ? nil : .timingCurve(TrunkMotion.textCurve, duration: TrunkMotion.textSeconds).delay(delay), value: shown)
    }

    // MARK: 進み

    /// 時計が進んだ: 割れた、部品が止まった、付いた、の瞬間を1回ずつ
    private func tick(_ now: Date) {
        guard !reduceMotion, !leaving else { return }
        if clock == nil { clock = TrunkOpenClock(start: now) }
        let reached = TrunkOpenClock.step(elapsed: clock?.elapsed(at: now) ?? 0)
        if step < .popped, reached >= .popped { feels.hit(.pop) }
        if step < .seated, reached >= .seated {
            feels.hit(.seat)
            show()
            // 割れるまで読み上げる物が無いので、出たらここから読ませる
            UIAccessibility.post(notification: .screenChanged, argument: nil)
            withAnimation(.timingCurve(TrunkBezier.easeInOut, duration: TrunkMotion.glintSeconds).delay(TrunkMotion.glintDelay)) { glinted = true }
        }
        if step != reached { step = reached }
        if let flight, !fitted, now.timeIntervalSince(flight) >= TrunkMotion.attachSeconds { fit() }
    }

    private func show() {
        shown = true
        Task {
            try? await Task.sleep(for: .seconds(0.3))
            pressable = true
        }
    }

    /// サーバーが受け取ってから飛ばす。いっぱいなら黙って外さず、付け替えの画面と同じ一言
    private func attach() {
        guard !attaching, !leaving, let state = model.state else { return }
        let next = TrunkEquipText.equipping(part, on: state.equipped)
        guard !next.full else {
            model.actionError = TrunkEquipText.fullNote(part.kind)
            return
        }
        attaching = true
        Task {
            guard await model.equip(next.equipped) else {
                attaching = false
                return
            }
            if !leaving {
                let flies = !reduceMotion && opening.pictures.landing != nil
                if flies { flight = Date() } else { fit() }
                try? await Task.sleep(for: .seconds(TrunkMotion.fittedSeconds + (flies ? TrunkMotion.attachSeconds : 0)))
                leave()
            }
            // 「取り消す」で付ける前に戻す（2026-11-12 判断）
            toasts.show(TrunkGachaText.equippedNotice(part),
                        undo: ToastCenter.Undo(title: TrunkText.undoTitle) { [model] in await model.equip(state.equipped) })
        }
    }

    /// 部品がトランクに付いた
    private func fit() {
        feels.hit(.fit)
        fitted = true
        guard !reduceMotion else { return }
        withAnimation(.easeOut(duration: 0.15)) { nudge = 2 }
        Task {
            try? await Task.sleep(for: .seconds(0.15))
            withAnimation(.easeIn(duration: 0.15)) { nudge = 0 }
        }
    }

    private func close() { leave() }

    private func leave(again: Bool = false) {
        guard !leaving else { return }
        leaving = true
        SoundEffects.stop()
        onLeave(again)
        withAnimation(.timingCurve(TrunkBezier.easeInOut, duration: TrunkMotion.leaveSeconds)) { presence = 0 }
        Task {
            try? await Task.sleep(for: .seconds(TrunkMotion.leaveSeconds))
            onClosed()
        }
    }

    // MARK: 舞台

    /// 時計で動かすのは舞台だけ。出そろったら止まる
    private var stage: some View {
        GeometryReader { geo in
            let slot = geo.frame(in: .global)
            TimelineView(.animation(minimumInterval: nil, paused: leaving || step == .done && (flight == nil || fitted))) { time in
                let elapsed = reduceMotion ? TrunkMotion.openSeconds : clock?.elapsed(at: time.date) ?? 0
                scene(TrunkMotion.open(elapsed: elapsed), flown: flight.map { time.date.timeIntervalSince($0) }, slot: slot).viewTypeBoundary()
                    .onChange(of: time.date, initial: true) { _, now in tick(now) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TrunkPartDrawing.accessibilityLabel(part))
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(!shown)
    }

    private func scene(_ pose: TrunkMotion.OpenPose, flown: Double?, slot: CGRect) -> some View {
        let room = TrunkOpenStage(slot: slot), top = Color(trunk: TrunkGachaColors.top(part))
        let rest = pose.part(duplicate: duplicate), clear = flown.map { 1 - TrunkMotion.clamp($0 / TrunkMotion.clearSeconds) } ?? 1
        let place = TrunkOpenStage.flying(from: rest, to: target(room), elapsed: flown)
        return ZStack {
            Canvas { ctx, _ in TrunkGachaArt.openBehind(ctx, pose, glow: duplicate ? 0.35 : [0.45, 0.75, 1][part.rarity.rawValue]) }
                .opacity(clear)
            partPicture
                .overlay { if !duplicate, part.rarity != .common, !reduceMotion { glint.viewTypeBoundary() } }
                .rotationEffect(.degrees(place.turn))
                .scaleEffect(place.scale)
                .position(x: place.x, y: place.y)
                // 付いたらトランクの絵の方に出る（閉じたトランクで見えない部品は、ここに残す）
                .opacity(pose.isSplit && !(fitted && opening.pictures.landing != nil) ? 1 : 0)
            if duplicate {
                TrunkCoinMark(size: 80)
                    .scaleEffect(pose.coin.scale)
                    .position(x: pose.coin.x, y: pose.coin.y)
                    .opacity(pose.isSplit ? 1 : 0)
            }
            Canvas { ctx, _ in TrunkGachaArt.openFront(ctx, pose, top: top) }
                .opacity(clear)
            if !pose.isSplit { shut(pose, room, top: top) }
        }
        .frame(width: 390, height: 360)
        .scaleEffect(room.scale, anchor: .topLeading)
        .offset(x: room.midX - 195 * room.scale - Double(slot.minX), y: room.top - Double(slot.minY))
    }

    /// 閉じたカプセル。取り出し口の場所、大きさ、向きから始めて、舞台の真ん中（195, 160）へ
    private func shut(_ pose: TrunkMotion.OpenPose, _ room: TrunkOpenStage, top: Color) -> some View {
        let from = room.local(x: opening.x, y: opening.y), size = opening.size / 120 / room.scale, left = 1 - pose.travel
        let scale = size + (1 - size) * pose.grow
        return Canvas { ctx, _ in
            TrunkGachaArt.shut(ctx.moved(62, 62), top: top, turn: opening.turn * (1 - pose.grow), tilt: 0.34 - 0.32 * pose.grow)
        }
        .frame(width: 124, height: 124)
        .scaleEffect(x: scale * (1 + pose.squash), y: scale * (1 - pose.squash))
        .position(x: 195 + (from.x - 195) * left, y: 160 + (from.y - 160) * left + pose.dip)
    }

    /// 部品が付く所（舞台の座標）
    private func target(_ room: TrunkOpenStage) -> (x: Double, y: Double, scale: Double, turn: Double)? {
        guard let landing = opening.pictures.landing else { return nil }
        let k = Double(trunkFrame.width) / TrunkLooks.canvasWidth
        let at = room.local(x: Double(trunkFrame.minX) + landing.x * k, y: Double(trunkFrame.minY) + landing.y * k)
        return (at.x, at.y, landing.side * k / TrunkGachaPictures.partSize / room.scale, landing.turn)
    }

    @ViewBuilder
    private var partPicture: some View {
        if let image = opening.pictures.part { image } else { TrunkPartView(part: part, size: TrunkGachaPictures.partSize) }
    }

    private var glint: some View {
        LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.36), Color.white.opacity(0)], startPoint: .leading, endPoint: .trailing)
            .frame(width: 35, height: 280)
            .rotationEffect(.degrees(20))
            .offset(x: glinted ? 150 : -150)
            .frame(width: TrunkGachaPictures.partSize, height: TrunkGachaPictures.partSize)
            .mask { TrunkPartView(part: part, size: TrunkGachaPictures.partSize, shadow: false) }
    }

    // MARK: 文

    private var heading: some View {
        let title = TrunkGachaText.openTitle(part)
        return VStack(spacing: 0) {
            appearing(1) {
                HStack(spacing: 6) {
                    TrunkRarityMark(rarity: part.rarity, size: 9)
                    Text(eyebrow: TrunkGachaText.eyebrow(part))
                        .font(JPFont.eyebrow)
                        .foregroundStyle(WebTheme.accent)
                }
            }
            .padding(.top, 8)
            appearing(2) {
                Text(title)
                    .font(JPFont.display(22, relativeTo: .title2, for: title))
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("trunk.gachaOpen.title")
            }
            .padding(.top, 7)
            appearing(3) {
                LinearGradient(colors: [WebTheme.accent.opacity(0), WebTheme.accent.opacity(0.55), WebTheme.accent.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 64, height: 1)
                    .accessibilityHidden(true)
            }
            .padding(.top, 8)
            .padding(.bottom, 7)
            appearing(4) {
                Text(duplicate ? TrunkGachaText.duplicateNote(refunded: opening.result.refunded) : TrunkGachaText.freshNote)
                    .font(JPFont.footnote)
                    .foregroundStyle(TrunkStyle.muted)
                    .accessibilityIdentifier("trunk.gachaOpen.note")
                if duplicate {
                    Text(TrunkGachaText.coinsInHand(model.state?.coins ?? opening.result.coins))
                        .font(JPFont.mono(12, relativeTo: .caption))
                        .foregroundStyle(TrunkStyle.faint)
                        .padding(.top, 2)
                        .accessibilityIdentifier("trunk.gachaOpen.coins")
                }
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
    }

    /// 種類と集めた数。新しい部品なら、自分のトランクと付く所の破線
    private func card(width: Double, height: Double) -> some View {
        let trunk = opening.pictures.trunk, owned = TrunkPartsBoxText.collected(model.state?.ownedParts ?? [], kind: part.kind)
        let side = TrunkGachaFlow.trunkWidth(width: width, height: height) * (typeSize.isAccessibilitySize ? 0.6 : 1)
        let hidden = part.kind == .lining, note = Text(hidden ? TrunkGachaText.insideNote : TrunkGachaText.agingNote)
            .font(JPFont.footnote)
            .foregroundStyle(TrunkStyle.muted)
            .lineSpacing(3)
        return appearing(5) {
            HStack(spacing: 16) {
                if let trunk { picture(trunk, width: side).viewTypeBoundary() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("\(part.kind.title)の部品", "\(part.kind.title) part"))
                        .font(.subheadline)
                        .foregroundStyle(WebTheme.text)
                    Text(L("集めた\(part.kind.tabName) \(owned) / 12", "\(part.kind.tabName) collected \(owned) / 12"))
                        .font(JPFont.mono(12))
                        .foregroundStyle(TrunkStyle.faint)
                    if trunk != nil, hidden || height >= 620 { note.padding(.top, 8) }
                }
                Spacer(minLength: 0)
                if trunk == nil { note.multilineTextAlignment(.trailing) }
            }
            .padding(.horizontal, trunk == nil ? 16 : 12)
            .padding(.vertical, trunk == nil ? 14 : 12)
            .trunkCard(radius: 14)
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 20)
    }

    private func picture(_ trunk: (before: Image, after: Image), width: Double) -> some View {
        let k = width / TrunkLooks.canvasWidth, spot = opening.pictures.landing == nil ? nil : TrunkEquipText.outline(part.kind)
        return (fitted ? trunk.after : trunk.before)
            .resizable()
            .frame(width: width, height: TrunkLooks.canvasHeight * k)
            .offset(y: nudge)
            .overlay(alignment: .topLeading) {
                if let spot {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(Color(trunk: TrunkRGBA(0xF3DCA6)), style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                        .frame(width: spot.w * k + 6, height: spot.h * k + 6)
                        .offset(x: spot.x * k - 3, y: spot.y * k - 3)
                        .opacity(fitted ? 0 : 1)
                        .animation(.linear(duration: 0.3), value: fitted)
                }
            }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { trunkFrame = $0 })
            .accessibilityHidden(true)
    }

    private var actions: some View {
        appearing(6) {
            VStack(spacing: 8) {
                if let error = model.actionError {
                    Text(error)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.danger)
                        .multilineTextAlignment(.center)
                }
                switch TrunkGachaText.openActions(duplicate: duplicate, coins: model.state?.coins ?? 0) {
                case .equip: equipButtons.viewTypeBoundary()
                case .again:
                    Button { leave(again: true) } label: {
                        TrunkButtonFace(title: TrunkGachaText.againTitle)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.busy)
                    .accessibilityIdentifier("trunk.gachaOpen.again")
                case .closeOnly: EmptyView()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .allowsHitTesting(pressable)
    }

    @ViewBuilder
    private var equipButtons: some View {
        if attaching {
            TrunkTurningFace(title: TrunkGachaText.attachTitle(done: fitted))
                .accessibilityIdentifier("trunk.gachaOpen.attached")
        } else {
            Button(action: attach) {
                TrunkButtonFace(title: L("トランクに付ける", "Put it on my trunk"))
            }
            .buttonStyle(.plain)
            .disabled(model.busy)
            .accessibilityIdentifier("trunk.gachaOpen.equip")
        }
        // 付けずにしまって閉じる
        Button(action: close) {
            TrunkButtonFace(title: TrunkGachaText.keepTitle, kind: .secondary)
        }
        .buttonStyle(.plain)
        .opacity(attaching ? 0 : 1)
        .disabled(attaching)
        .accessibilityIdentifier("trunk.gachaOpen.keep")
    }
}

/// 押せない間の、主ボタンと同じ大きさの枠（回しています、付けました）
struct TrunkTurningFace: View {
    let title: String

    var body: some View {
        Text(title)
            .jpCapsuleFace(font: JPFont.bodyEmphasis, text: WebTheme.accent, fill: Color.clear,
                           border: WebTheme.accent.opacity(0.6), fullWidth: true,
                           minHeight: JPHeight.primaryButton, textInset: nil)
    }
}

/// 触覚の合図。`hit` のたびに進み、音も鳴らす
struct TrunkFeelBeat: Equatable {
    private(set) var feel = TrunkFeel.coin
    private var count = 0

    init() {}

    @MainActor
    mutating func hit(_ feel: TrunkFeel, still: Bool = false) {
        self.feel = feel
        count += 1
        SoundEffects.play(feel.sounds(still: still))
    }

    fileprivate var feedback: SensoryFeedback {
        let (kind, strength) = feel.touch
        switch kind {
        case .rigid: return .impact(flexibility: .rigid, intensity: strength)
        case .soft: return .impact(flexibility: .soft, intensity: strength)
        case .light: return .impact(weight: .light, intensity: strength)
        case .medium: return .impact(weight: .medium, intensity: strength)
        case .heavy: return .impact(weight: .heavy, intensity: strength)
        }
    }
}

extension View {
    func trunkFeel(_ beat: TrunkFeelBeat) -> some View {
        sensoryFeedback(trigger: beat) { _, new in new.feedback }
    }
}

extension TrunkGachaOpenView {
    /// 部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TrunkGachaOpenView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("header", D.type { (v: V) in v.header }),
            ("page", D.type { (v: V) in v.page(width: 1, height: 1, room: 1) }),
            ("stage", D.type { (v: V) in v.stage }),
            ("scene", D.type { (v: V) in v.scene(TrunkMotion.OpenPose(), flown: nil, slot: .zero) }),
            ("glint", D.type { (v: V) in v.glint }),
            ("heading", D.type { (v: V) in v.heading }),
            ("card", D.type { (v: V) in v.card(width: 1, height: 1) }),
            ("picture", D.type { (v: V) in v.picture((Image(systemName: "a"), Image(systemName: "a")), width: 1) }),
            ("actions", D.type { (v: V) in v.actions }),
            ("equipButtons", D.type { (v: V) in v.equipButtons }),
        ]
    }
}
