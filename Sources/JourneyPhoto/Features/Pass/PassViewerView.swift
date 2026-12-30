import SwiftUI

/// カードの束を開く（板 PassViewer・表と裏）。
///
/// **ストーリーの部品は使わない**（板「10 すれちがい」の題: 進み線・24時間で消える形を使わない）。
/// カードは手でめくる: **押すと裏返る・左右に払って次のカード**。勝手に進まない。
/// 読み上げでは、カードを「裏返す」ボタンとして読み、次・前は読み上げの操作で選べる。
///
/// - 束（`.bundle`）: 上の眉は「今日のカード」、下に「ありがとう」（白い主ボタン）と「すれちがい帳を開く」。閉じたら開いた印を付ける
/// - 帳から（`.book`）: 上の眉は「すれちがい帳」、下は「ありがとう」だけ
/// - どちらも、券の下に「写真のページを開く」の1行（2026-11-29 判断（札 #763）・`PassPhotoLink`）。
///   この画面の中で写真のページを積むので、戻ると同じ券に帰る
///
/// 「ありがとう」は**そのカードの写真へのいいね**（2026-10-16 判断: サーバーに新しい口を足さない）。
/// 相手には、ほかのいいねと同じお知らせが届く
struct PassViewerView: View {

    enum Mode { case bundle, book }

    let cards: [PassCardContent]
    let mode: Mode
    var start = 0
    /// 「すれちがい帳を開く」を押した（閉じた後に帳を開く）
    var onFile: () -> Void = {}

    @EnvironmentObject private var pass: PassStore
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var hidden: ModerationStore
    @ToastSender private var toasts
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var index = 0
    /// きっぷの横の回り（ラジアン・0 が表）。**90° を越えたら裏**（`SpinMotion.showsBack`）。
    /// 2026-10-16 判断（owner「このカードも回転できるようにしたい」）: メダルと同じ手触りで指で回す
    @State private var yaw: Double = 0
    /// 指を置いた時の回りと時刻（回すか払うかを決める・`PassSpinGesture`）。自分のカードの見本と同じ手つき
    @State private var spin = PassSpinDrag()
    /// 指が券か余白に乗っているか。着信などで操作が取り消されると `onEnded` は来ず、これだけが false に戻る
    @GestureState private var touching = false
    /// 「視差効果を減らす」・きっぷの外で払っている間の横のずれ
    @State private var drag: CGFloat = 0
    /// **UI テストの事実取りだけ**（`PreviewSession.layoutProbe`・2026-11-14 Mac run 1317）: 指を離すたびの決め方の材料
    /// （`PassSpinGesture.classify` に渡した量・置いていた長さ・動いている間の知らせの数と時刻）。ふだんは書かない
    @State private var dragProbe = PassViewerDragProbe()

    private var showsBack: Bool { SpinMotion.showsBack(yaw) }
    @State private var thanks = PassThanks()
    @State private var didStart = false
    /// この画面で外した・ブロックしたカード（並びから落とす）
    @State private var removed: Set<String> = []
    @State private var reportTarget: PassCardContent?
    /// ひとことを通報する（写真の通報とは分ける）
    @State private var noteReportTarget: PassCardContent?
    /// 全面で見ている写真
    @State private var fullPhoto: Photo?
    @State private var blockTarget: PassCardContent?
    /// 「写真のページを開く」の行の状態（券を替えるたび・電波が戻るたびに確かめ直す）
    @State private var linkState: PassPhotoLink.State = .checking
    /// 積んだ写真のページ（持ち主の写真。この画面の中で開き、戻ると同じ券に帰る）
    @State private var openedPhoto: Photo?
    /// 写真が見られなくなったと分かった券。確かめ直す間も覚えておき、券を行き来しても写真をちらつかせない
    @State private var goneCards: Set<String> = []
    /// 触り方の案内の高さ（券を縮める倍率を決めるのに使う）
    @State private var hintHeight: CGFloat = 20
    /// 今の券の倍率（券の上の指の量を、見た目の量に直すのに使う）
    @State private var deckScale: CGFloat = 1

    /// 払って次へ進む距離
    nonisolated static let swipeDistance: CGFloat = 90

    /// 字の伸びの上限（送らない画面なので、ボタンが画面の外へ出ない大きさまで）
    nonisolated static let typeLimit: DynamicTypeSize = PassViewerTypeLimit.value

    /// いま見せる並び: 外した・通報した写真・ブロックした人のカードを落とす
    private var shown: [PassCardContent] {
        let hiding = hidden.snapshot
        let live = Dictionary(uniqueKeysWithValues: pass.encounters.map { ($0.id, $0) })
        return cards.compactMap { content in
            guard !removed.contains(content.id), !hiding.reported.contains(content.photo.id),
                  !(content.card.ownerId.map(hiding.blocked.contains) ?? false) else { return nil }
            // ひとことを伏せた等は、置き場の新しい記録で描く
            return live[content.id].map(content.with(card:)) ?? content
        }
    }

    private var current: PassCardContent? {
        let list = shown
        return list.indices.contains(index) ? list[index] : nil
    }

    var body: some View {
        NavigationStack {
            content
                .viewTypeBoundary()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: photoIsOpen) {
                    if let openedPhoto { PhotoDetailView(photo: openedPhoto, fromPublicFeed: true) }
                }
        }
        .preferredColorScheme(.dark)
        // 券を替えた・電波が戻った: 写真が今も見られるかを確かめ直す
        .task(id: linkKey) { await checkLink() }
        .onAppear {
            guard !didStart else { return }
            didStart = true
            index = min(max(0, start), max(0, cards.count - 1))
        }
        // 写真のページを積んでも呼ばれないよう、画面を閉じたときだけ（外側に付ける）
        .onDisappear {
            if mode == .bundle { pass.markOpened(cards.map(\.id)) }
        }
        .sheet(item: $reportTarget) { target in
            ReportSheet(photoId: target.photo.id, ownerId: target.card.ownerId,
                        carriedPassNote: target.card.noteReported == true ? target.card.writtenText : nil)
        }
        .sheet(item: $noteReportTarget) { target in
            ReportSheet(photoId: target.photo.id, ownerId: nil, passNote: target.card.writtenText,
                        onReported: { pass.markNoteReported(target.id) })
        }
        .fullScreenCover(item: $fullPhoto) { photo in PassPhotoFullView(photo: photo) }
        // **この画面の上にもトーストを重ねる**（全面の上には根のトーストが出ず、ブロックの失敗・通報の受付が
        // 見えなかった・`PhotoViewerView` と同じ形）
        .sheetToasts(tabMoves: false, top: true)
        .blockConfirmation(presenting: $blockTarget) { target in
            Task {
                if await PassCardModeration.block(target, hidden: hidden, environment: environment, toasts: toasts) {
                    removed.insert(target.id)
                }
            }
        }
    }

    private var photoIsOpen: Binding<Bool> {
        Binding(get: { openedPhoto != nil }, set: { open in
            if !open { openedPhoto = nil }
        })
    }

    private var content: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 21 / 255, green: 18 / 255, blue: 12 / 255), Color.black],
                           center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: 520)
                .ignoresSafeArea()
                // きっぷの外で払う → 次／前のカード（きっぷの上は回す・2026-10-16 判断）
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 12)
                        .updating($touching) { _, state, _ in state = true }
                        .onChanged { value in
                            spin.begin(yaw: yaw)
                            if PreviewSession.layoutProbe { dragProbe.changed(Double(value.translation.width)) }
                            drag = value.translation.width
                        }
                        .onEnded { value in
                            endDrag(translation: Double(value.translation.width),
                                    predicted: Double(value.predictedEndTranslation.width), onCard: false)
                        }
                )
                .onChange(of: touching) { _, down in
                    if !down { cancelDrag() }
                }
            // UI テストのときだけ: 指を離すたびの決め方の材料（`PassViewerDragProbe`）
            LayoutProbe(identifier: "pass.viewer.dragProbe", value: dragProbe.value)
            VStack(spacing: 0) {
                header.viewTypeBoundary()
                // 券は、下のボタンを押し出さない大きさまで縮める（札 #763 確かめ役 10）。
                // Mac run 1917（iPhone SE・375×667・文字 xxxLarge）で、券の下に「写真のページを開く」の行を足すと、
                // 上の × が y=-43、右のボタンの下端が 692 と画面の外へ出た。残りの高さに入らないときだけ縮める。
                // **縮めるのは券だけ。** 触り方の案内は縮めない（字が 12pt を割らないように・確かめ役の見直し 4）
                GeometryReader { space in
                    if let current {
                        let scale = PassViewerDeckFit.scale(room: space.size.height, hint: hintHeight)
                        VStack(spacing: 0) {
                            deck(current).viewTypeBoundary()
                                .scaleEffect(scale, anchor: .top)
                                .onChange(of: scale, initial: true) { _, value in deckScale = value }
                                .frame(width: space.size.width, height: PassCardStyle.deckSize.height * scale, alignment: .top)
                                .padding(.top, PassViewerDeckFit.deckTop)
                            touchHint(current).viewTypeBoundary()
                                .padding(.horizontal, JPSpace.gutter)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hintHeight = $0 }
                                .padding(.top, PassViewerDeckFit.hintTop)
                        }
                        .frame(width: space.size.width, height: space.size.height, alignment: .top)
                    }
                }
                if let current, thanks.hasFailed(current.photo.id) {
                    Text(PassViewerText.thankFailed)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.danger)
                        .padding(.horizontal, JPSpace.gutter)
                        .padding(.bottom, JPSpace.xs)
                }
                if let current {
                    pager.viewTypeBoundary()
                    actions(current).viewTypeBoundary()
                }
            }
        }
        // 2026-10-21 判断: この画面は送らない（きっぷは決まった大きさ・`PassCardStyle` の字組の注記）。文字を
        // アクセシビリティの大きさにすると、見出し・手がかり・下のボタンが画面の外へ押し出されて押せなくなるので、
        // 字の伸びを xxxLarge で止める（ストーリーの飾りの `StoryViewerView.chromeTypeLimit` と同じ考え）
        .dynamicTypeSize(...Self.typeLimit)
        // 並びが減った（外した・ブロックした・通報した）: 位置を詰め、空になったら閉じる
        .onChange(of: shown.map(\.id)) { old, new in
            guard let next = PassViewerPager.position(after: index, from: old, to: new) else { dismiss(); return }
            index = next
            yaw = 0
        }
    }

    // MARK: - 上

    private var header: some View {
        HStack(alignment: .center) {
            // 枚数は下の「‹ 1 / 7 枚 ›」へ移した（親指の届く所・`PassViewerPager`・2026-11-14）。
            // 眉の言葉は「今日の乗車券」（すれちがい乗車券の言葉の統一・2026-11-14 判断 統合 1.1.90）
            Text(eyebrow: mode == .bundle ? L("今日の乗車券", "Today\u{2019}s tickets") : L("すれちがい帳", "Pass book"))
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
            Spacer()
            // 表でも裏でも同じ所に出る「…」（通報・ブロック・帳から外す）
            if let current {
                PassCardMenu(content: current,
                             report: { reportTarget = current },
                             reportNote: { noteReportTarget = current },
                             toggleNote: { pass.setNoteHidden(current.id, current.card.noteHidden != true) },
                             toggleLabels: { pass.setLabelsHidden(current.id, current.card.labelsHidden != true) },
                             block: { blockTarget = current },
                             remove: {
                                 pass.remove(current.id)
                                 removed.insert(current.id)
                             })
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(WebTheme.foreground)
                    .webTappable()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Labels.Common.close)
            .accessibilityIdentifier("pass.viewer.close")
        }
        .padding(.leading, JPSpace.gutter)
        .padding(.trailing, JPSpace.xs)
        .padding(.top, JPSpace.xs)
    }

    // MARK: - 束

    private func deck(_ content: PassCardContent) -> some View {
        // 写真が見られなくなった券は、写真を出さず、全面でも開かせない（押すと裏返る）
        let gone = goneCards.contains(content.id)
        let openPhoto: (() -> Void)? = gone ? nil : { fullPhoto = content.photo }
        return ZStack {
            // 後ろに重なる2枚（残りがあるときだけ・板の傾き 4°・2°）
            if index + 2 < shown.count { backing(inset: 14, opacity: 0.25, tilt: 4, fill: 0x12) }
            if index + 1 < shown.count { backing(inset: 8, opacity: 0.3, tilt: 2, fill: 0x16) }
            // 全面の写真が上に出ている間は、表の光を止める（`active`・2026-10-17）
            PassSpinTicket(yaw: yaw, front: content.face(photoGone: gone), back: content.backFace(),
                           reduceMotion: reduceMotion, active: fullPhoto == nil, onPhotoTap: openPhoto)
            .offset(x: drag)
            .rotationEffect(.degrees(Double(drag) / 24))
            .contentShape(Rectangle())
            .onTapGesture { flip() }
            .gesture(
                DragGesture(minimumDistance: 12)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { value in
                        spin.begin(yaw: yaw)
                        if PreviewSession.layoutProbe { dragProbe.changed(Double(value.translation.width)) }
                        if reduceMotion {
                            drag = value.translation.width
                        } else {
                            // 置いてすぐは回りを弱める（払いなら裏を見せない・`PassSpinGesture.liveYaw`）
                            yaw = spin.liveYaw(current: yaw, dx: Double(value.translation.width),
                                               width: Double(PassCardStyle.deckSize.width))
                        }
                    }
                    .onEnded { value in
                        endDrag(translation: Double(value.translation.width),
                                predicted: Double(value.predictedEndTranslation.width), onCard: true)
                    }
            )
            .accessibilityElement(children: .combine)
            .accessibilityValue(PassSpinTicket.spokenSide(yaw))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(showsBack ? L("押すと表に戻ります", "Tap to see the front")
                                         : L("押すと裏返します", "Tap to flip the ticket"))
            .accessibilityAction { flip() }
            .accessibilityActions {
                if let openPhoto { Button(L("写真を全面で見る", "View photo full screen"), action: openPhoto) }
            }
            .accessibilityAction(named: L("次の乗車券", "Next ticket")) { move(by: 1) }
            .accessibilityAction(named: L("前の乗車券", "Previous ticket")) { move(by: -1) }
            .accessibilityIdentifier("pass.viewer.card")
        }
        .frame(width: PassCardStyle.deckSize.width, height: PassCardStyle.deckSize.height)
    }

    /// 券の下の触り方の案内（縮めない）。次・前は下の「‹ ›」で分かるので、案内は乗車券そのものの触り方だけにする
    /// （2026-11-14 判断・人間工学の点検。払って次へ行く操作はそのまま残す）
    private func touchHint(_ content: PassCardContent) -> some View {
        Text(Self.hintText(photoGone: goneCards.contains(content.id), reduceMotion: reduceMotion))
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text3)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }

    /// 写真が見られなくなった券では「写真を押すと全面」と言わない（押しても開かない）
    nonisolated static func hintText(photoGone: Bool, reduceMotion: Bool) -> String {
        if photoGone {
            return reduceMotion ? L("押すと裏返る", "Tap to flip") : L("指を置いて回す", "Hold and turn")
        }
        return reduceMotion
            ? L("写真を押すと全面、下を押すと裏返る", "Tap the photo to view it, tap below to flip")
            : L("写真を押すと全面、指を置いて回す", "Tap the photo to view it, hold and turn")
    }

    private func backing(inset: CGFloat, opacity: Double, tilt: Double, fill: Int) -> some View {
        let gray = Double(fill) / 255
        return RoundedRectangle(cornerRadius: PassCardStyle.deckCorner)
            .fill(Color(red: gray, green: gray, blue: gray))
            .overlay(RoundedRectangle(cornerRadius: PassCardStyle.deckCorner)
                .strokeBorder(WebTheme.accent.opacity(opacity), lineWidth: JPStroke.hairline))
            .frame(width: PassCardStyle.deckSize.width, height: PassCardStyle.deckSize.height)
            .rotationEffect(.degrees(tilt))
            .offset(x: inset * 0.3, y: inset)
            .accessibilityHidden(true)
    }

    /// 押して裏返す（読み上げの「裏返す」も）。半周先の面へ（「視差効果を減らす」では動かさずに替える）
    private func flip() {
        let target = SpinMotion.flipTarget(from: yaw)
        withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.82)) { yaw = target }
    }

    /// 指を離した。回す（近い面に吸い付く）か、次／前のカードか（`PassSpinGesture.classify`）
    private func endDrag(translation rawTranslation: Double, predicted rawPredicted: Double, onCard: Bool) {
        let (duration, base) = spin.end()
        // 券の上の指の量は、縮めた券の中の量（見た目より大きい）。見た目の量に直してから決める（外の余白は 1 倍）
        let visual = onCard ? Double(deckScale) : 1
        let translation = rawTranslation * visual
        let predicted = rawPredicted * visual
        let outcome = PassSpinGesture.classify(translation: translation, predicted: predicted, duration: duration,
                                               onCard: onCard, reduceMotion: reduceMotion,
                                               swipeDistance: Double(Self.swipeDistance))
        if PreviewSession.layoutProbe {
            dragProbe.ended(translation: translation, predicted: predicted, duration: duration, onCard: onCard,
                            outcome: outcome)
        }
        // 指の速さのおよそ（勢いの見込みは、離してから約 0.25 秒ぶん）
        let velocity = SpinMotion.releaseVelocity(vx: (rawPredicted - rawTranslation) / 0.25,
                                                  width: Double(PassCardStyle.deckSize.width), reduceMotion: reduceMotion)
        // 払いと決まったら、回りを見せずに（動かさずに）指を置いた時の面へ戻してから次へ替える
        if outcome == .next || outcome == .previous, let base { yaw = SpinMotion.nearestFace(base) }
        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.82)) {
            drag = 0
            switch outcome {
            case .rotate:
                yaw = SpinMotion.snapTarget(yaw: yaw, velocity: velocity)
            case .next:
                move(by: 1)
            case .previous:
                move(by: -1)
            case .none:
                yaw = SpinMotion.nearestFace(yaw)
            }
        }
    }

    /// 指の操作が取り消された（着信、通知センターなど）。離した回は `endDrag` が先に片づけているので何もしない。
    /// 覚えを残すと、次の払いが前の時刻から数えられて払いと読めなかった（2026-12-30）
    private func cancelDrag() {
        guard spin.cancel() else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.82)) {
            drag = 0
            yaw = SpinMotion.nearestFace(yaw)
        }
    }

    private func move(by step: Int) {
        let next = index + step
        guard shown.indices.contains(next) else { return }
        if let current { thanks.dismissFailure(current.photo.id) }
        index = next
        yaw = 0
    }

    // MARK: - 下

    /// 「‹ 1 / 7 枚 ›」。払わなくても押して前・次の乗車券へ行ける（WCAG 2.5.1・`PassViewerPager`）。
    /// 黒地の上の操作なので白（数は白・板「03 合図」）。最初と最後では押せない側を 32% に薄め、押せなくする
    private var pager: some View {
        let count = shown.count
        let parts = PassViewerPager.countParts(index: index, count: count)
        return HStack(spacing: JPSpace.xs) {
            pagerButton(systemImage: "chevron.left", label: PassViewerPager.previousLabel,
                        identifier: PassViewerPager.previousIdentifier,
                        enabled: PassViewerPager.canGoBack(index: index, count: count)) { step(by: -1) }
            (Text(parts.number)
                .font(JPFont.number(15, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(WebTheme.text)
             + Text(parts.unit).font(JPFont.caption).foregroundStyle(WebTheme.text2))
                .frame(minWidth: 72)
                .accessibilityIdentifier(PassViewerPager.countIdentifier)
            pagerButton(systemImage: "chevron.right", label: PassViewerPager.nextLabel,
                        identifier: PassViewerPager.nextIdentifier,
                        enabled: PassViewerPager.canGoForward(index: index, count: count)) { step(by: 1) }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, JPSpace.xxs)
    }

    private func pagerButton(systemImage: String, label: String, identifier: String, enabled: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(WebTheme.foreground)
                .opacity(enabled ? 1 : PassViewerPager.disabledOpacity)
                .webTappable()
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    /// ボタンで前・次へ（払ったときと同じ動き。「視差効果を減らす」では動かさずに替える）
    private func step(by delta: Int) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.82)) { move(by: delta) }
    }

    private func actions(_ content: PassCardContent) -> some View {
        let thanked = favorites.contains(content.photo.id)
        return VStack(spacing: JPSpace.xs) {
            photoLink(content).viewTypeBoundary()
            // 2つのボタンは、いちばん長い名前が等分した幅に入るときだけ横に並べ、入らなければ縦に積む
            // （`ActionTilesLayout`・ボタンの字は縮めないので scale 1）。**2026-11-14**: 前の `ViewThatFits` は
            // 理想の幅の合計で横を選び、横では等分するので、標準の大きさでも「ありがとうを返しました」が切れていた
            // （Mac run 1271 の 81p・数は UI テストの `pass.viewer.actionsFit` の値）。押した後の名前も「送りました」に短くした
            ActionTilesLayout(spacing: JPSpace.xs, scale: 1) { actionButtons(content, thanked: thanked) }
                .overlay(alignment: .topLeading) { PassThanksFitProbe() }
            // 「ありがとう」は名前つきのいいね（相手のお知らせにこちらの名前が出る）。押す前に言う
            Text(PassPrivacyText.thanksNotice)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.bottom, JPSpace.m)
    }

    /// 2026-12-23 判断（札 #1055 の行8・板 PassViewer）: この画面でする操作は「ありがとう」の1つなので、白い主ボタンにする
    /// （写真のある画面の主ボタンは白）。前は線のボタンが2つ並び、どれが主か分からなかった。送ったあとは線の形に薄く戻る
    @ViewBuilder
    private func actionButtons(_ content: PassCardContent, thanked: Bool) -> some View {
        Button { Task { await thank(content) } } label: {
            HStack(spacing: JPSpace.xs) {
                Image(systemName: thanked ? "heart.fill" : "heart")
                    .font(.body)
                    .accessibilityHidden(true)
                Text(thanked ? PassViewerText.thanked : PassViewerText.thank)
            }
            .passActionFace(thanked ? .outline : .main(onPhoto: true))
        }
        .buttonStyle(.plain)
        .disabled(thanked || thanks.isSending(content.photo.id))
        .accessibilityLabel(thanked ? PassViewerText.thankedSpoken : PassViewerText.thank)
        .accessibilityHint(L("相手にありがとうを送ります", "Sends your thanks to them"))
        .accessibilityIdentifier("pass.viewer.thanks")
        if mode == .bundle {
            Button {
                pass.markOpened(cards.map(\.id))
                onFile()
                dismiss()
            } label: {
                Text(PassViewerText.file).passActionFace(.outline)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pass.viewer.file")
        }
    }

    // MARK: - 写真のページを開く（2026-11-29 判断（札 #763）・案2）

    /// 確かめ直す鍵: 券と電波
    private var linkKey: String { "\(current?.id ?? "")|\(connectivity.isOffline)" }

    /// 券の写真が今も公開一覧にあるか。見本の束（Debug のみ）は網に出ず、券の写真のまま開ける
    private func checkLink() async {
        guard let content = current else { return }
        linkState = .checking
        if PreviewSession.passSample {
            linkState = PreviewSession.passPhotoGone ? .gone : .ready(content.photo)
            noteGone(content)
            return
        }
        let offline = connectivity.isOffline
        let fetched = offline ? nil : try? await environment.gallery.fetchPhotos()
        guard !Task.isCancelled, current?.id == content.id else { return }
        linkState = PassPhotoLink.state(photoId: content.photo.id, offline: offline, fetched: fetched)
        noteGone(content)
    }

    /// 券の写真の窓を、行の文（`linkState`）とそろえる。確かめられなかった回（圏外・失敗）は前に分かった形のまま
    private func noteGone(_ content: PassCardContent) {
        if linkState == .gone {
            goneCards.insert(content.id)
        } else if PassPhotoLink.canOpen(linkState) {
            goneCards.remove(content.id)
        }
    }

    /// 券の下の1行（板「集めるものを減らす」案2）。開けるときだけ押せる。消された・非公開は理由だけ出す
    @ViewBuilder
    private func photoLink(_ content: PassCardContent) -> some View {
        let state = linkState
        if state == .gone {
            HStack(spacing: JPSpace.xs) {
                PhotoGoneIcon(size: 16, ground: .black)
                Text(PassPhotoLink.label(state))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
            }
                .padding(.horizontal, JPSpace.s)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(PassPhotoLink.identifier)
        } else {
            Button {
                // 開ける → 写真のページ。読めなかった回（圏外・失敗）→ その場で確かめ直す（「もう一度」を兼ねる）
                switch state {
                case .ready(let photo): openedPhoto = photo
                case .offline, .failed: Task { await checkLink() }
                case .checking, .gone: break
                }
            } label: {
                HStack(spacing: JPSpace.xs) {
                    if !PassPhotoLink.retries(state) {
                        Group {
                            if let owner = content.card.ownerId, PassPhotoLink.canOpen(state) {
                                DMAvatar(userId: owner, name: PassPhotoLink.ownerName(state), size: 22)
                            } else {
                                Circle().fill(WebTheme.surface4).frame(width: 22, height: 22)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                    Text(PassPhotoLink.label(state))
                        .font(JPFont.footnote)
                        .foregroundStyle(PassPhotoLink.canOpen(state) ? WebTheme.text : WebTheme.text3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if PassPhotoLink.canOpen(state) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WebTheme.text2)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, JPSpace.s)
                .frame(minHeight: WebTheme.minTapTarget)
                .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.field))
                .contentShape(RoundedRectangle(cornerRadius: JPRadius.field))
            }
            .buttonStyle(.plain)
            .disabled(state == .checking)
            .accessibilityHint(PassPhotoLink.canOpen(state)
                               ? L("撮った人の写真のページを開きます", "Opens the photo page of the person who took it")
                               : L("押すと、もう一度確かめます", "Tap to check again"))
            .accessibilityIdentifier(PassPhotoLink.identifier)
        }
    }

    private func thank(_ content: PassCardContent) async {
        guard !favorites.contains(content.photo.id), thanks.begin(content.photo.id) else { return }
        defer { thanks.end(content.photo.id) }
        // 押した人。失敗の戻しは、この人の控えにだけ書く
        let owner = favorites.owner
        favorites.set(content.photo.id, favorite: true)
        // 見本の束（`-JPPreviewPass`・Debug のみ）はサーバーに送らない。押した後の形（「送りました」）を
        // 画面写真で見るため、端末の中だけで済ませる（2026-10-21）
        if PreviewSession.passSample { return }
        do {
            _ = try await environment.social.like(photoId: content.photo.id)
        } catch {
            // 届かなければ戻す（届いたように見せない）。
            // 人が替わっていたら書かない——前の人の戻しが、次の人のいいねを消し、
            // 同期のあとにも残る印になる（`FavoritesStore.set(_:favorite:for:)`）
            favorites.set(content.photo.id, favorite: false, for: owner)
            guard Self.keepsThanks(owner: owner, viewer: favorites.owner) else { return }
            thanks.fail(content.photo.id)
        }
    }

    /// ありがとうの失敗を、押した人の画面に書くか
    nonisolated static func keepsThanks(owner: String?, viewer: String?) -> Bool {
        owner != nil && owner == viewer
    }
}

extension View {
    /// 束の下の2つのボタンの面。主と副を並べるので、どちらも主ボタンの高さにそろえる（板 `.btn.second.tall`）。
    /// 字は1行で、左右に内側を取る（`ActionTilesLayout` が、名前が入るかをこの幅で決める）
    fileprivate func passActionFace(_ style: JPPillStyle) -> some View {
        self.lineLimit(1)
            .padding(.horizontal, JPSpace.s)
            .jpPillButton(style, height: JPHeight.primaryButton)
    }
}

/// 束の下の2つのボタンの名前（2026-11-14）。押した後は「送りました」——前の「ありがとうを返しました」は横に2つ並べると
/// 標準の文字の大きさでも切れた。読み上げは何を送ったか分かるよう「ありがとうを送りました」
enum PassViewerText {
    static var thank: String { L("ありがとう", "Thank you") }
    static var thanked: String { L("送りました", "Sent") }
    static var thankedSpoken: String { L("ありがとうを送りました", "Thanks sent") }
    static var thankFailed: String {
        L("ありがとうを送れませんでした。通信できる所で、もう一度お試しください。",
          "Couldn\u{2019}t send your thanks. Please try again when you\u{2019}re online.")
    }
    /// 押さなくても乗車券は帳に残る。押して起きるのは「閉じて帳を開く」なので、そのとおりに言う（2026-12-23）
    static var file: String { L("すれちがい帳を開く", "Open Pass book") }
    /// 切れの数を取るときだけ比べる前の名前
    static var oldThanked: String { L("ありがとうを返しました", "Thanks sent") }
}

/// **UI テストの事実取りだけ**（`-JPPreviewLayoutProbe YES`・Debug のみ）: 束の下の2つのボタンの名前が、
/// 等分した幅に1行で入るか。値は `old=<前の名前の要る幅> thanked=<今の名前> thank=<押す前> file=<帳を開く> column=<1つの幅>`。
/// 要る幅はボタンと同じ組み方（ハート・すき間・字・左右の内側）で1行に組んだ幅
struct PassThanksFitProbe: View {
    @State private var widths: [String: CGFloat] = [:]
    @State private var rowWidth: CGFloat = 0

    var body: some View {
        if PreviewSession.layoutProbe {
            GeometryReader { g in
                Color.clear
                    .onAppear { rowWidth = g.size.width }
                    .onChange(of: g.size.width) { _, w in rowWidth = w }
            }
            .background(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    measured("old", heart: true, PassViewerText.oldThanked)
                    measured("thanked", heart: true, PassViewerText.thanked)
                    measured("thank", heart: true, PassViewerText.thank)
                    measured("file", heart: false, PassViewerText.file)
                }
                .hidden()
            }
            .overlay(alignment: .topLeading) {
                LayoutProbe(identifier: "pass.viewer.actionsFit", value: value)
            }
            .allowsHitTesting(false)
        }
    }

    private var value: String {
        let column = ActionTilesLayout.column(available: rowWidth, count: 2, spacing: JPSpace.xs)
        func w(_ key: String) -> String { String(format: "%.1f", widths[key] ?? -1) }
        return "old=\(w("old")) thanked=\(w("thanked")) thank=\(w("thank")) file=\(w("file")) "
            + String(format: "column=%.1f", column)
    }

    private func measured(_ key: String, heart: Bool, _ text: String) -> some View {
        HStack(spacing: JPSpace.xs) {
            if heart { Image(systemName: "heart.fill").font(.body) }
            Text(text)
        }
        .passActionFace(key == "thank" ? .main(onPhoto: true) : .outline)
        .fixedSize()
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { widths[key] = g.size.width }
                    .onChange(of: g.size.width) { _, w in widths[key] = w }
            }
        }
    }
}

/// **UI テストの事実取りだけ**（`PreviewSession.layoutProbe`・2026-11-14）。束の画面で指を離すたびに、
/// 払い（次／前）か回すかを決めた材料を値に出す（`pass.viewer.dragProbe`）。
///
/// Mac run 1317 で `testPassViewerPager` の「きっぷの上で素早く払っても次へ進まない（1 / 7 枚）」が1回だけ落ちた
/// （1304・1321 は通った）。決め方（`PassSpinGesture.classify`）は、置いていた長さ（最初の動きの知らせから離すまで・
/// 0.25 秒以内）・勢いの見込み（200pt 以上）・動いた量（120pt 未満）で決まるが、どれで外れたかは画面の木から
/// 取れない。推定で直さず数で見るため、離すたびに 1 行ずつ足す（最後の 8 回ぶん）。
/// 値は `#<回> card=<yes|no> changes=<動きの知らせの数> first=<最初の知らせの横の量> tr=<離した時の横の量>
/// pred=<勢いの見込み> dur=<置いていた長さ 秒> out=<rotate|next|previous|none>` を ` | ` でつないだもの
struct PassViewerDragProbe {
    private(set) var ends = 0
    private var changes = 0
    private var first: Double?
    private var lines: [String] = []

    var value: String { "ends=\(ends) " + lines.joined(separator: " | ") }

    mutating func changed(_ dx: Double) {
        changes += 1
        if first == nil { first = dx }
    }

    mutating func ended(translation: Double, predicted: Double, duration: Double, onCard: Bool,
                        outcome: PassSpinGesture.Outcome) {
        ends += 1
        let line = String(format: "#%d card=%@ changes=%d first=%.1f tr=%.1f pred=%.1f dur=%.3f out=%@",
                          ends, onCard ? "yes" : "no", changes, first ?? .nan, translation, predicted, duration,
                          "\(outcome)")
        lines = Array((lines + [line]).suffix(8))
        changes = 0
        first = nil
    }
}

/// すれちがいの束で、券を縮める倍率（札 #763）。残りの高さから、券の上の余白・案内とその上の余白を引いた所に
/// 券（`PassCardStyle.deckSize`）が入らないときだけ縮める。案内は縮めない（字を 12pt より小さくしない）
enum PassViewerDeckFit {
    /// 券の上の余白
    nonisolated static let deckTop: CGFloat = 26
    /// 案内の上の余白
    nonisolated static let hintTop: CGFloat = 18
    /// 縮める下限（これより小さい画面は無いが、0 や負にしない）
    nonisolated static let minScale: CGFloat = 0.4

    nonisolated static func scale(room: CGFloat, hint: CGFloat,
                                  deckHeight: CGFloat = PassCardStyle.deckSize.height) -> CGFloat {
        let left = room - deckTop - hintTop - hint
        return min(1, max(minScale, left / max(1, deckHeight)))
    }
}

extension PassViewerView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = PassViewerView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("content", D.type { (v: V) in v.content }),
            ("header", D.type { (v: V) in v.header }),
            ("deck", D.type { (v: V, a: PassCardContent) in v.deck(a) }),
            ("touchHint", D.type { (v: V, a: PassCardContent) in v.touchHint(a) }),
            ("backing", D.type { (v: V, a: CGFloat, b: Double, c: Double, d: Int) in v.backing(inset: a, opacity: b, tilt: c, fill: d) }),
            ("pager", D.type { (v: V) in v.pager }),
            ("pagerButton", D.type { (v: V, a: String, b: String, c: String, d: Bool, e: @escaping () -> Void) in v.pagerButton(systemImage: a, label: b, identifier: c, enabled: d, action: e) }),
            ("actions", D.type { (v: V, a: PassCardContent) in v.actions(a) }),
            ("actionButtons", D.type { (v: V, a: PassCardContent, b: Bool) in v.actionButtons(a, thanked: b) }),
            ("photoLink", D.type { (v: V, a: PassCardContent) in v.photoLink(a) }),
        ]
    }
}
