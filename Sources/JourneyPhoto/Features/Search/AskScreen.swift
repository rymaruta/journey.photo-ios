import SwiftUI

/// 「AI に頼む」の画面（札 #675・2026-11-21 判断・Artifact「AI に頼む 独立の案」の案1）。
///
/// owner「AIに頼むは完全に独立して、提案とか、旅行プランの作成などの多岐にわたって活躍して欲しい」「AIに頼むを押して別画面になるのはどう？」
/// （2026-11-21）。探すの欄から切り離し、上の帯の「✦ AI に頼む」（`AskEntryButton`）か、探すの結果の上の1行から、全画面で開く。
///
/// - 上: 閉じる、題「✦ AI に頼む」、残りの回数（頼んで分かってから）
/// - 中: 会話（`AskThreadView` をそのまま使う。答えの案A、断り、使い切った帯、圏外）。何も頼んでいない間は例の札と、前に頼んだこと
/// - 下: 欄と送信のボタン（#662 の決まり: AI を呼ぶのは送信のボタンだけ。途中の字では送らない。キーボードのキーは「完了」）
/// - 旅行プランを作る頼み（`AskQuery.intent.plan`）は旅行プランの AI へ。回数は旅行プランの AI の枠。
///   2026-11-21 判断（版3「流れ」）: 行き先と日数が字から読めたら、確かめのシートを出さずに作り始め、答えの流れとして会話に出す。
///   読めないときだけ、旅行プランの AI のシート（`TripAIAskSheet`）で足りない札を選んでもらう
/// - 回数の上限、サーバーで数える仕組み、断り、見張りは `AskEngine` のまま（変えない）
/// - 2026-11-21 判断（札 #678）: 会話は画面の外（`RootView`・アプリが動いている間）の `AskEngine` が持ち、端末の控え
///   （`AskHistoryStore` の会話）にも残す。閉じて開き直しても、アプリを落としても、最後の会話の続きが出る（AI は呼ばない）。
///   上の帯の「新しく頼む」で何も頼んでいない画面へ（無料は今の会話を消す・Pro は残して「前の会話」から選べる・`AskConversationRule`）
struct AskScreen: View {
    /// 会話（`RootView` が持つ。閉じても手放さない）
    @ObservedObject var engine: AskEngine
    /// 探すの結果の上の1行から来たときの字（欄に入れるだけ。送るのは送信のボタン）
    var prefill: String?
    var onClose: () -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore

    @StateObject private var location = CurrentLocation()
    /// 答えの「みんなの写真」に使う公開の写真と、取りに行き終えたか（`AskPhotoSource`・札 #837）
    @State private var publicPhotos: [Photo] = []
    @State private var photosLoaded = false
    @State private var officialSpots: [OfficialSpot] = [] { didSet { officialSpotsRevision &+= 1 } }
    /// 台帳を入れ替えた回数（行き先の札の鍵・件数が同じまま中身が替わっても作り直す）
    @State private var officialSpotsRevision = 0
    /// 旅行プランの行き先の札（`AskPlanFlow.placeChoices`）。2026-12-04 判断（札 #837・Mac の回 2179 の timeline）:
    /// **`body` で作らない。** 6,043 件の台帳を 20 の行き先で読むので 1 回 0.9〜1.3 秒かかり、描き直すたびに（索引が届いた、
    /// 引き始めた、閉じた）メインの流れが止まっていた（`choicesStart@1014, choicesEnd@2315, hitch2404@2342`）。
    /// 手がかりの県か台帳が変わったときだけ、メインの外で作る
    @State private var placeChoices: [TripAIPlaceChoice] = []
    /// 今の `placeChoices` を作った鍵。今の鍵と違う間は「作っている」（行き先の列に読み込み中の印を出す）
    @State private var placeChoicesKey: AskPlanFlow.ChoicesKey?
    private var placeChoicesTaskKey: AskPlanFlow.ChoicesKey {
        AskPlanFlow.ChoicesKey(prefectures: AskPlanFlow.firstPrefectures(engine: engine), spotsRevision: officialSpotsRevision)
    }
    /// 下の欄の字。**打っている間にこの画面の `body` を描き直さない**（2026-12-04 判断・owner「入力枠で文字を打つ時や変換するとき重い」）。
    /// 前は `@State var draft: String` で、1字打つたび（変換の途中の字も）に画面全体（会話、地図、写真、例の札、前の会話の一覧）を
    /// 描き直していた。字は箱（`TextDraft`）に入れ、見張るのは下の欄（`AskComposerField` の `@ObservedObject`）だけにする。
    /// この画面は箱を `@State` で持つだけで見張らない（`@StateObject` にしない）。字を読むのは押したとき（送る、閉じる）だけ
    @State private var draft = TextDraft()
    @FocusState private var focused: Bool
    @State private var task: Task<Void, Never>?
    /// 旅行プランを作る頼みのとき、旅行プランの AI のシートに渡す頼み（`AskPlanFlow`）
    @State private var planAsk: TripAIAsk?
    /// 前に頼んだこと（端末の控え・`AskHistoryStore`）
    @State private var conversations = AskHistoryStore.Conversations()
    /// 自分のプロフィールの Pro（読めていなければ nil・`AskConversationRule.plan`）
    @State private var profilePro: Bool?
    @State private var confirmNew = false
    @State private var showConversations = false
    @State private var showPaywall = false
    @State private var confirmClearConversations = false
    /// 会話の中で作っている旅行プラン（旅行プランの AI の仕事）と、その頼み
    @State private var planJob: TripAIJobs.Job?
    @State private var planQuestion: String?
    /// 旅行プランの AI の残りの回数（流れの答えのあと、上の1行に出す）
    @State private var planUsageLine: String?
    /// ログインしていないときの旅行プランの頼み（今のログインの画面で案内する）
    @State private var signIn: SignInRequest?
    /// 下の欄の高さ（知らせを重ねないため・測る前は 0）
    @State private var composerHeight: CGFloat = 0
    /// 画面を下へ引いている量（2026-11-25 判断・人間工学の案 1・`PhotoDetailPull.askScreenStarts`）。
    /// 写真を大きく見る画面と同じ箱と入れ物——**引いている間にこの画面の `body` を描き直さない**（`PhotoDetailPullHolder`）
    @StateObject private var pullHolder = PhotoDetailPullHolder()
    private var pull: PhotoDetailPullDrag { pullHolder.drag }
    /// 会話の送りの見えている高さ（中身が短くても、空いた所から引けるように中身の最小の高さにする）
    @State private var threadHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // 2026-11-25 判断（人間工学の案 1）: 下へ引くと画面が指に付いて下がり、離すと閉じる（写真を大きく見る画面と同じ）。
        // 左上の × と VoiceOver の「戻る」は残す（引くだけの操作には押して済む道も残す・WCAG 2.2 の 2.5.7）
        // 地は不透明に塗って一緒に下げる（全画面の器は透明・`RootView` の `presentationBackground(.clear)`）。
        // 引いた所から下にだけ、後ろの画面が見える
        DetailPullProbe.stamp("body")
        return DetailPullFollow(drag: pull, part: .screen, reduceMotion: reduceMotion,
                         content: screen.viewTypeBoundary().background { WebTheme.background.ignoresSafeArea() })
            .accessibilityAction(.escape) { close() }
    }

    private var screen: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let line = usageLine {
                    Text(line)
                        .font(JPFont.caption.monospacedDigit())
                        .foregroundStyle(WebTheme.text3)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 4)
                        .accessibilityIdentifier("ask.usage")
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: JPSpace.m) {
                        if engine.isActive {
                            AskThreadView(engine: engine, officialSpots: officialSpots, photos: publicPhotos,
                                          photosKnown: photosLoaded,
                                          onFollowUp: { text in send(text) },
                                          onRelax: { exchange in relax(exchange) },
                                          inScreen: true,
                                          onFill: { text in
                                              // 次に頼めること: 欄に入れるだけ（送るのは送信のボタン・AI は呼ばない）
                                              draft.text = text
                                              focused = true
                                          })
                        } else {
                            starters.viewTypeBoundary()
                        }
                    }
                    .padding(.top, JPSpace.xs)
                    .padding(.bottom, JPSpace.l)
                    // 中身が短くても、空いた所から引けるように（引く指を受けるのはこの枠の中だけ・`DetailPullCatcher`）
                    .frame(maxWidth: .infinity, minHeight: threadHeight, alignment: .top)
                    .background { pullCatcher }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { threadHeight = $0 }
                .scrollDismissesKeyboard(.interactively)
                composer.viewTypeBoundary()
            }
            .background(WebTheme.background)
            .navigationTitle(AskEntry.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SheetCloseButton(action: close)
                        .accessibilityIdentifier("ask.close")
                }
                // 2026-11-21 判断（回 1675 の絵）: 会話が無いときは置かない（空の項目でもガラスの丸が残った）
                if engine.isActive {
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: 0) {
                            if !listed.isEmpty {
                                Button { showConversations = true } label: {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .foregroundStyle(WebTheme.text)
                                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AskEntry.conversationsTitle)
                                .accessibilityIdentifier("ask.conversations")
                            }
                            Button(action: newConversation) {
                                Image(systemName: "square.and.pencil")
                                    .foregroundStyle(engine.pending == nil ? WebTheme.text : WebTheme.text3)
                                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(engine.pending != nil)
                            .accessibilityLabel(AskEntry.newLabel)
                            .accessibilityIdentifier("ask.new")
                        }
                        .viewTypeBoundary()
                    }
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkle")
                            .foregroundStyle(WebTheme.accent)
                            .accessibilityHidden(true)
                        Text(AskEntry.title)
                            .font(JPFont.headline)
                            .foregroundStyle(WebTheme.text)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
            .modifier(AskPlanFlow(ask: $planAsk, index: officialSpots, placeChoices: placeChoices,
                                  placeChoicesLoading: placeChoicesKey != placeChoicesTaskKey,
                                  loadIndex: loadIndex))
            .background {
                if let planJob { AskPlanJobWatch(job: planJob) { settle(planJob, $0) } }
            }
            .sheet(item: $signIn) { request in
                SignInSheet(reason: request.reason, entry: request.entry)
            }
            // 無料の「新しく頼む」: 今の会話が消える（取り消せない）ので1回だけ聞く。Pro の案内を並べる（値段は書かない）
            .confirmationDialog(AskEntry.freeNewConfirm, isPresented: $confirmNew, titleVisibility: .visible) {
                Button(AskEntry.newLabel, role: .destructive) { beginNew() }
                Button(AskEntry.proKeepsConversations) { showPaywall = true }
                Button(L("キャンセル", "Cancel"), role: .cancel) {}
            }
            .sheet(isPresented: $showConversations) { conversationsSheet.viewTypeBoundary() }
            // 何も頼んでいない画面の「すべて消す」（一覧のシートの中は、シートの上で聞く）
            .confirmationDialog(clearConfirmTitle, isPresented: Binding(get: { confirmClearConversations && !showConversations },
                                                                        set: { confirmClearConversations = $0 }),
                                titleVisibility: .visible) {
                Button(L("すべて消す", "Clear all"), role: .destructive) { clearConversations() }
                Button(L("キャンセル", "Cancel"), role: .cancel) {}
            }
            .fullScreenCover(isPresented: $showPaywall, onDismiss: { Task { await loadPro() } }) {
                PaywallView()
            }
            .viewTypeBoundary()   // 型の境目（札 #1068。中の並びと、外の読み込みの修飾子を分ける）
        }
        // 2026-11-21 判断（確かめ役の指摘）: 全画面の AI の画面の上では、アプリの下の知らせ（`RootView`）が裏に隠れる。
        // ここにも置く（`TripCreateView` と同じ）。下の欄と「AI の答えは間違うことがあります」の上に出す
        .overlay(alignment: .bottom) {
            ToastOverlay(tabMoves: false).padding(.bottom, AskScreen.toastBottomPadding(composer: composerHeight))
        }
        .task {
            probeMark("loadStart")
            await load()
            probeMark("loadEnd")
            // 控えから戻した会話の札の中身（観光スポットと写真）を、索引を読んでから重ねる（AI は呼ばない）
            let backend = backend
            probeMark("refillStart")
            await engine.refill(backend: backend)
            probeMark("refillEnd")
        }
        .task(id: auth.userId) { await loadPro() }
        .task(id: placeChoicesTaskKey) {
            let key = placeChoicesTaskKey
            let first = AskPlanFlow.firstPrefectures(engine: engine), spots = officialSpots
            let choices = await AskPlanFlow.placeChoices(first: first, spots: spots)
            guard !Task.isCancelled else { return }
            placeChoices = choices
            placeChoicesKey = key
        }
        .onAppear {
            #if DEBUG
            // 開いた時刻の印は、開く頼みを受けた所（`RootView` の `askTap`）。ここは画面が出た時刻（札 #837・2026-12-04）
            if PreviewSession.pullProbe { DetailPullProbe.shared.mark("open") }
            #endif
            // 守りの規則を裏の流れで先に組む（送るときにメインの流れで組まない・2026-12-02 判断）
            AskGuard.prepare()
            DetailPullProbe.stamp("guard")
            AskScreen.freshFixtureConversations(engine: engine, userId: auth.userId)
            DetailPullProbe.stamp("fixture")
            // 最後の会話の続き（札 #678）。控えから消えていたら外し、何も出していなければ控えの今の会話を戻す
            engine.resume(userId: auth.userId)
            DetailPullProbe.stamp("resume")
            // 探すの1行から来た字（回 1658: 渡した字が古い値で届かなかったので、道しるべ（`TabRouter`）からも受け取る）
            let carried = TabRouter.shared.takePendingAskText()
            let left = engine.takeCarriedDraft()
            if let text = prefill ?? carried ?? left, draft.text.isEmpty { draft.text = AskQuery.clipped(text) }
            reloadConversations()
            DetailPullProbe.stamp("appearEnd")
        }
        .onChange(of: engine.thread.count) { _, _ in reloadConversations() }
        .onChange(of: auth.userId) { _, _ in
            task?.cancel()
            stopWatchingPlan()
            engine.reset()
            profilePro = nil
            reloadConversations()
        }
    }

    // MARK: - 何も頼んでいない間（例の札と、前に頼んだこと）

    private var starters: some View {
        DetailPullProbe.stamp("starters")
        return VStack(alignment: .leading, spacing: 10) {
            Text(AskEntry.startersLead)
                .font(JPFont.display(22, relativeTo: .title2))
                .foregroundStyle(WebTheme.text)
                .padding(.top, 6)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(AskEntry.starters(month: Calendar(identifier: .gregorian).component(.month, from: Date()))) { s in
                // 押すと欄に入るだけ（送るのは送信のボタン・押すまで AI は呼ばない）
                Button {
                    draft.text = s.text
                    focused = true
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(eyebrow: s.kind)
                            .jpEyebrow()
                            .foregroundStyle(WebTheme.accent)
                        Text(s.text)
                            .font(JPFont.body)
                            .foregroundStyle(WebTheme.text)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                    .contentShape(Rectangle())
                    .viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ask.starter")
            }
            if !listed.isEmpty {
                conversationsHeader
                    .padding(.top, JPSpace.s)
                conversationRows
            } else if knownFree, auth.userId != nil {
                // 無料: 一覧は出さず、Pro で分けて残せることを1行だけ（しつこくしない・値段は書かない）
                Button { showPaywall = true } label: {
                    Text(AskEntry.proConversationsLine)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.accent)
                        .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, JPSpace.xs)
                .accessibilityIdentifier("ask.proConversations")
            }
        }
        .padding(.horizontal, JPSpace.gutter)
    }

    // MARK: - 下の欄と送信のボタン

    private var composer: some View {
        VStack(spacing: 6) {
            AskComposerField(draft: draft, focused: $focused, pending: engine.pending != nil,
                             onSend: { text in send(text) }, onKey: { probeMark("key") })
            // 2026-11-23 owner 判断: 下の欄は短い注意書きだけ。「サーバーに送信し、委託先の AI で処理します」は出さない
            // （送る前の同意の画面 `AIServerConsentSheet` で知らせて許可を取っている・`AskText` の注記）。字の大きさに上限を付ける
            Text(AskText.disclaimer)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...AskScreen.footnoteMaxType)
                .accessibilityIdentifier("ask.disclaimer")
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(WebTheme.background)
        // 知らせ（トースト）を下の欄の実際の高さの上に出す（2026-11-22 判断・確かめ役の指摘。決め打ちの 96 は2行の注意書きで重なった）
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
        .overlay(alignment: .top) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
    }

    // MARK: - 頼む

    /// 送信のボタン（と答えの下の言い替え）。旅行プランを作る頼みは旅行プランの AI へ、それ以外は AI に頼む
    private func send(_ raw: String) {
        let text = AskQuery.clipped(raw)
        guard AskEntry.sendEnabled(text), engine.pending == nil else { return }
        // 2026-11-21 判断（確かめ役の指摘）: 旅行プランは保存するのでログインが要る。ログインしていなければ、シートを開いて
        // 「この内容で作る」で黙って止まる前に、今のログインの画面で案内する（字は欄に残す）
        if AskEntry.route(text) == .tripPlan,
           let request = SignInPrompt.request(AskEntry.planSignIn, signUpReason: AskEntry.planSignUp,
                                              userId: auth.userId, isResolving: auth.isResolving) {
            focused = false
            signIn = request
            return
        }
        focused = false
        draft.text = ""
        switch AskEntry.route(text) {
        case .tripPlan:
            let ask = TripAIAsk.reading(text, spots: officialSpots)
            if ask.isComplete, let owner = auth.userId, planJob == nil {
                // 2026-11-21 判断（版3「流れ」、確かめのダイアログを足さない）: 行き先と日数が読めたら、すぐ作り始めて会話に流れの骨格を出す。
                // 回数は旅行プランの AI の枠（`TripAIRunner` が取る）。画面を閉じても作り続け、できたら上の帯で知らせる
                guard let question = engine.beginPlan(text, userId: owner) else { return }
                let backend = TripAIJobs.Backend.live(environment: environment, auth: auth, owner: owner, index: officialSpots,
                                                      wishlist: wishlist.spotIds, connectivity: connectivity)
                let job = TripAIJobs.shared.start(ask, owner: owner, usage: nil, backend: backend)
                TripAIJobs.shared.watching = job.id
                planQuestion = question
                planJob = job
            } else {
                // 行き先か日数が読めない: 旅行プランの AI の頼みの札（行き先、日数、好み）に読み替えて開く。回数は「この内容で作る」で
                planAsk = ask
            }
        case .ask:
            let backend = backend
            if engine.isActive {
                task = Task { await engine.followUp(text, backend: backend) }
            } else {
                task?.cancel()
                task = Task { await engine.start(text, backend: backend) }
            }
        }
    }

    private func relax(_ exchange: AskExchange) {
        let backend = backend
        task = Task { await engine.relax(exchange, backend: backend) }
    }

    // MARK: - 会話（札 #678）

    /// 前の会話の行（何も頼んでいない画面と、上の帯の一覧で使い回す）
    private var conversationRows: some View {
        VStack(spacing: 0) {
            ForEach(listed) { conversation in
                Button { openConversation(conversation) } label: {
                    conversationLabel(conversation).viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ask.conversation")
                // 長押しで1つ消す（Pro の前の会話・札 #678。探すの「すべて消す」では消えない）
                .contextMenu {
                    Button(role: .destructive) { deleteConversation(conversation) } label: {
                        Label(L("削除", "Delete"), systemImage: "trash")
                    }
                }
                JPCardDivider()
            }
        }
    }

    /// 前の会話の行の中身（時計の印と問い）。画面の行と上の帯の一覧（シート）で同じ1つを使う。
    /// 当たりは 44（下の高さのシートの中は 46・`webTappable`・札 #768）
    private func conversationLabel(_ conversation: AskHistoryStore.Conversation) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "clock")
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
            // 2026-12-15 判断（札 #938）: 長い問いも見分けられるよう2行まで出す（それより長い分だけ「…」）
            Text(conversation.question)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .webTappable(width: false)
    }

    /// 前の会話の見出し（眉ラベルと「すべて消す」）
    private var conversationsHeader: some View {
        HStack(alignment: .center) {
            JPEyebrowLine(AskEntry.conversationsTitle)
            clearConversationsButton
        }
    }

    private var clearConversationsButton: some View {
        Button { confirmClearConversations = true } label: {
            Text(L("すべて消す", "Clear all"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
                .webTappable(alignment: .trailing)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("前の会話をすべて消す", "Clear all earlier conversations"))
        .accessibilityIdentifier("ask.conversations.clearAll")
    }

    private func deleteConversation(_ conversation: AskHistoryStore.Conversation) {
        AskHistoryStore().removeConversation(conversation.id, userId: auth.userId)
        reloadConversations()
    }

    private func clearConversations() {
        AskHistoryStore().removeConversations(keeping: engine.conversationId, userId: auth.userId)
        reloadConversations()
        showConversations = false
    }

    private var conversationsSheet: some View {
        NavigationStack {
            // 左へ払って1つ消せるよう List にする（行の形は `conversationRows` と同じ）
            List {
                ForEach(listed) { conversation in
                    Button { openConversation(conversation) } label: {
                        conversationLabel(conversation).viewTypeBoundary()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ask.conversation")
                    .listRowBackground(WebTheme.background)
                    .listRowSeparatorTint(WebTheme.hairline)
                    .swipeActions(allowsFullSwipe: true) {
                        Button(role: .destructive) { deleteConversation(conversation) } label: {
                            Label(L("削除", "Delete"), systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .webScreen()
            // 下の高さのシートなので、「閉じる」は中身の見出しの行（バーの「閉じる」は縮んで 44pt を割る・札 #779）
            .jpSheetHeader(AskEntry.conversationsTitle, closeIdentifier: "ask.conversations.close") {
                clearConversationsButton
            }
            .confirmationDialog(clearConfirmTitle, isPresented: $confirmClearConversations, titleVisibility: .visible) {
                Button(L("すべて消す", "Clear all"), role: .destructive) { clearConversations() }
                Button(L("キャンセル", "Cancel"), role: .cancel) {}
            }
        }
        .jpSheetDetents([.medium, .large])
    }

    private var clearConfirmTitle: String { L("前の会話をすべて消しますか？", "Clear all earlier conversations?") }

    private var plan: AskConversationRule.Plan { AskConversationRule.plan(usage: engine.usage, profile: profilePro) }
    /// 無料と分かっているとき（読めていない間は Pro の案内を出さない）
    private var knownFree: Bool { plan == .free }

    private var listed: [AskHistoryStore.Conversation] { AskConversationRule.listed(conversations, plan: plan) }

    private func reloadConversations() {
        conversations = AskHistoryStore().conversations(userId: auth.userId)
    }

    /// 前の会話を開く（端末の控えから出すだけ。AI は呼ばない、回数も使わない）。続けて聞くと、その会話の続きになる
    private func openConversation(_ conversation: AskHistoryStore.Conversation) {
        let backend = backend
        task?.cancel()
        stopWatchingPlan()
        showConversations = false
        draft.text = ""
        task = Task {
            await engine.open(conversation, backend: backend)
            reloadConversations()
        }
    }

    /// 上の帯の「新しく頼む」。無料で会話があるときだけ確かめる
    private func newConversation() {
        if AskConversationRule.confirmsNew(plan: plan, hasConversation: engine.conversationId != nil) {
            confirmNew = true
        } else {
            beginNew()
        }
    }

    private func beginNew() {
        task?.cancel()
        stopWatchingPlan()
        engine.startNew(keep: AskConversationRule.keepsOnNew(plan: plan), userId: auth.userId)
        draft.text = ""
        reloadConversations()
    }

    /// 自分のプロフィールの Pro を読む（手元の控えを先に。読めなければ nil のまま）
    private func loadPro() async {
        if let cached = MyProfileCache.shared.profile(for: auth.userId) { profilePro = cached.isPro }
        #if DEBUG
        // UI テストの見本の Pro（`-JPPreviewPro`・入っている本人だけ。プロフィールの読み込みを待たない）
        if PreviewSession.isPro, auth.userId == PreviewSession.userId { profilePro = true }
        #endif
        guard auth.userId != nil else { profilePro = nil; return }
        let profile = try? await environment.profiles.myProfile()
        if let profile { profilePro = profile.isPro }
    }

    /// UI テストの見本（`-JPAskFixture`）では、起動して最初に開いたとき前の試験の会話を持ち越さない
    @MainActor private static var fixtureConversationsCleared = false
    @MainActor
    static func freshFixtureConversations(engine: AskEngine, userId: String?) {
        guard AskFixture.isOn, !fixtureConversationsCleared else { return }
        fixtureConversationsCleared = true
        AskHistoryStore().forgetConversations(userId: userId)
        engine.reset()
    }

    /// 閉じる。答えを待っている途中なら取り消し、頼みの字は開き直したとき欄に戻す（打ちかけの字も）。会話は残す
    /// 下へ引く指（写真を大きく見る画面と同じ部品・判定は `PhotoDetailPull`）。答えの一覧の縦の送りに付く
    private var pullCatcher: some View {
        DetailPullCatcher(
            isEnabled: true,
            shouldBegin: { [pull, focused] dx, dy, atTop in
                !pull.closing && PhotoDetailPull.askScreenStarts(dx: dx, dy: dy, atTop: atTop, typing: focused)
            },
            onChange: { [pull] _, dy in
                pull.translation = CGSize(width: 0, height: dy)
            },
            onEnd: { dy, velocityY in
                // 引いた所に残したまま閉じる・届かなければ戻す（写真の詳細と同じ `PhotoDetailPullDrag.release`）
                if pull.release(dy: dy, velocityY: velocityY, reduceMotion: reduceMotion) { close() }
            },
            onCancel: { pull.reset(reduceMotion: reduceMotion) }
        )
    }

    private func close() {
        let interrupted = engine.interrupt()
        task?.cancel()
        stopWatchingPlan()
        let typed = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 打ち始めていた字があればそれを優先して残す。無ければ取り消した頼み
        engine.carriedDraft = typed.isEmpty ? interrupted : draft.text
        onClose()
    }

    /// 上の1行（残りの回数）。旅行プランの流れの答えのあとは、旅行プランの AI の残り
    private var usageLine: String? {
        if engine.thread.last?.answer.kind == .plan || engine.pendingKind == .plan, let planUsageLine { return planUsageLine }
        return engine.usage?.remainingLine
    }

    /// 旅行プランの AI の仕事が終わった（保存まで）か、作れなかった
    private func settle(_ job: TripAIJobs.Job, _ state: TripAIJobs.State) {
        guard let question = planQuestion, planJob?.id == job.id else { return }
        switch state {
        case .building:
            return
        case .saved(let planId):
            if let result = job.result {
                let onDevice = job.runner.onDevice, userId = auth.userId
                Task { await engine.finishPlan(question, result: result, planId: planId, onDevice: onDevice, userId: userId) }
            } else {
                engine.failPlan(question, line: TripAIJobText.failureLine(.noCandidates, title: job.title), userId: auth.userId)
            }
            TripAIJobs.shared.markSeen(planId)
        case .failed(let failure):
            engine.failPlan(question, line: TripAIJobText.failureLine(failure, title: job.title), userId: auth.userId)
        }
        if let usage = job.runner.usage {
            planUsageLine = TripAIText.remainingLine(remaining: usage.remaining, resetsOn: usage.resetsOn)
        }
        if TripAIJobs.shared.watching == job.id { TripAIJobs.shared.watching = nil }
        planJob = nil
        planQuestion = nil
    }

    /// 画面を閉じた・人が替わった: 待つのをやめる（仕事は旅行プランの AI が続け、できたら上の帯で知らせる）
    private func stopWatchingPlan() {
        if let job = planJob, TripAIJobs.shared.watching == job.id { TripAIJobs.shared.watching = nil }
        planJob = nil
        planQuestion = nil
        engine.cancelPlan()
    }

    /// UI テストの事実取り（`-JPPreviewPullProbe`・Debug のみ）: 画面を開いてからの出来事の時刻（`DetailPullProbe.mark`）
    private func probeMark(_ label: String) {
        #if DEBUG
        if PreviewSession.pullProbe { DetailPullProbe.shared.mark(label) }
        #endif
    }

    /// 観光スポットの索引をまだ読めていなければ読む（読めなければ空）。旅行プランの頼みのシートの「もう一度」も使う
    private func loadIndex() async -> [OfficialSpot] {
        if officialSpots.isEmpty,
           let result = await SpotPrefectureIndex.loaded({ try await environment.spots.fetchIndex(force: false) }),
           let spots = result.spots {
            DetailPullProbe.stamp("index\(spots.count)")
            officialSpots = spots
            AskSpotIndexCache.warm(spots)
            DetailPullProbe.stamp("spotsSet")
        }
        return officialSpots
    }

    /// 観光スポットの索引と公開の写真（控えがあれば通信しない）
    /// 段ごとに `DetailPullProbe.stamp` の印を付ける（UI テストの事実取りだけ・札 #837。ふだんは何もしない）
    private func load() async {
        _ = await loadIndex()
        if !photosLoaded {
            // 取るのは控えの公開一覧、「見せない」を掛けるのはメインの外（`AskPhotoSource`・札 #837）
            let gallery = environment.gallery, snapshot = hidden.snapshot
            let photos = await AskPhotoSource.load(fetch: {
                let photos = try await gallery.fetchPhotos()
                DetailPullProbe.stamp("photosFetched\(photos.count)")
                return photos
            }, filter: { photos in
                DetailPullProbe.stamp("filterStart")
                defer { DetailPullProbe.stamp("filterEnd") }
                return snapshot.visible(photos)
            })
            DetailPullProbe.stamp("photosBack")
            publicPhotos = photos ?? []
            photosLoaded = true
            DetailPullProbe.stamp("photosSet")
        }
    }


    /// 答えの外の口（台帳、公開の写真、行きたい場所、旅行プラン、現在地、回数、AI）。2026-11-21 に探すの画面から移した
    private var backend: AskEngine.Backend {
        let env = environment, conn = connectivity, authStore = auth, wish = wishlist
        let spots = officialSpots, photos = publicPhotos, here = location
        let tier = engine.usage?.tier, pro = profilePro, admin = auth.isAdmin
        return AskEngine.Backend(
            signedIn: { authStore.userId != nil },
            offline: { conn.isOffline },
            deviceAI: { AskFixture.isOn ? AskFixture.deviceAI : OnDeviceAI.isAvailable },
            library: { needsLocation in
                let coords = needsLocation ? await AskScreen.locate(here) : nil
                let wished = spots.filter { wish.contains(SavedSpotKey.official($0.slug)) }
                // 旅行プランは端末の AI の道具だけが読む（サーバーの AI には送らない）。見本の口では端末の AI に問い合わせない（札 #662）
                // 読めなかった回（圏外、通信の失敗）は nil（「まだ無い」とは分ける）
                var trips: [TripPlan]? = []
                if !AskFixture.isOn, authStore.userId != nil, OnDeviceAI.isAvailable {
                    trips = conn.isOffline ? nil : (try? await env.trips.list())
                }
                return AskLibrary(spots: spots, photos: photos, wishlist: wished, trips: trips ?? [],
                                  tripsUnread: trips == nil, here: coords)
            },
            reserve: { kind, via in try await env.ask.reserve(kind: kind, via: via) },
            serverAsk: { text, turns, brief in try await env.ask.ask(text: text, history: turns, brief: brief) },
            deviceAsk: { text, history, library in
                if AskFixture.isOn { return AskFixture.deviceResult(text, library: library) }
                return await AskDevice.live(text, history: history, library: library)
            },
            details: { needed in await env.spots.withDetails(needed, for: needed) },
            enrich: { all, needed in await env.spots.withDetails(all, for: needed, within: AskBrief.detailSeconds) },
            userId: { authStore.userId },
            // 2026-11-22 判断（審査 5.1.2(i)）: サーバーの AI に初めて送る直前に1回だけ同意を聞く（`AIServerConsent`）
            serverConsent: { await AIServerConsent.shared.request() },
            serverLikely: { AskServerNotice.shows(signedIn: true, deviceAI: false, tier: tier, profilePro: pro, admin: admin) },
            consentAccepted: { AIServerConsent.acceptedNow() }
        )
    }

    /// 知らせを下の欄の上に出す。下の欄の高さ（測った値）に間を足す。測る前は、欄 46・上下の余白 18・注意書き3行で見込む
    nonisolated static let toastFallbackPadding: CGFloat = 110
    nonisolated static let toastGap: CGFloat = 8
    nonisolated static func toastBottomPadding(composer height: CGFloat) -> CGFloat {
        height > 0 ? height + toastGap : toastFallbackPadding
    }

    /// 下の欄の注意書きの字の大きさの上限（2026-11-22 判断）。これより大きな設定でも、この大きさで止める（下の欄が画面を取りすぎない）
    static let footnoteMaxType: DynamicTypeSize = .xxxLarge

    /// 現在地を1回取る（許可を聞いている間は待つ。断られた・取れないときは nil で、近さでは絞らない）
    @MainActor
    static func locate(_ location: CurrentLocation) async -> Photo.Coords? {
        if case .located(let lat, let lng) = location.state { return .init(lat: lat, lng: lng) }
        location.locate(requestedByUser: true)
        for _ in 0..<75 {
            try? await Task.sleep(nanoseconds: 200_000_000)
            if Task.isCancelled { return nil }
            switch location.state {
            case .located(let lat, let lng): return .init(lat: lat, lng: lng)
            case .denied, .failed: return nil
            default: continue
            }
        }
        return nil
    }
}

/// 旅行プランの AI の仕事の様子を見る（できた、作れなかった）。見えない部品
struct AskPlanJobWatch: View {
    @ObservedObject var job: TripAIJobs.Job
    let onChange: (TripAIJobs.State) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: job.state, initial: true) { _, state in onChange(state) }
            .accessibilityHidden(true)
    }
}

/// 会話の残し方の決まり（札 #678・2026-11-21 owner「AI との会話で別スレッドにするには月額500円の有料プラン（Pro）なら使えるようにしたい」）
///
/// - 無料: 会話は1本。閉じて開き直すと続きが出る。「新しく頼む」は確かめてから今の会話を消す。前の会話の一覧は出さない
/// - Pro: 「新しく頼む」で今の会話は残り、別の会話を始める。前の会話（`AskHistoryStore.limit` 件まで）から続きを選べる
/// - Pro が切れたら、一覧は出さず今の会話だけを見せる（控えは消さない。また Pro になれば戻る）
enum AskConversationRule {

    /// Pro か、無料か、まだ分からないか
    enum Plan: Equatable { case pro, free, unknown }

    /// サーバーが数えた回数の返事（`AskUsage.tier`）と、自分のプロフィール（`UserProfile.isPro`）。**どちらかが Pro なら Pro**
    /// （2026-11-21 確かめ役の指摘: Pro を買って戻っても、前に読んだ無料の回数の返事が勝って無料の扱いになっていた）。
    /// どちらも読めていなければ「分からない」
    static func plan(usage: AskUsage?, profile: Bool?) -> Plan {
        if usage?.isPro == true || profile == true { return .pro }
        if usage != nil || profile == false { return .free }
        return .unknown
    }

    /// 一覧に出す前の会話（Pro だけ。今の会話は除く）
    static func listed(_ list: AskHistoryStore.Conversations, plan: Plan) -> [AskHistoryStore.Conversation] {
        guard plan == .pro else { return [] }
        return list.items.filter { $0.id != list.currentId }
    }

    /// 「新しく頼む」で今の会話を残すか。**分からない間は残す**（Pro の人の会話を消さない側に倒す）
    static func keepsOnNew(plan: Plan) -> Bool { plan != .free }

    /// 「新しく頼む」の前に確かめるか（無料と分かっていて、消える会話があるときだけ）
    static func confirmsNew(plan: Plan, hasConversation: Bool) -> Bool { plan == .free && hasConversation }
}

/// 旅行プランを作る頼みのシートと、組み上げの画面（`AskThreadView` の「旅行プランにする」と AI の画面で使い回す・札 #675）
struct AskPlanFlow: ViewModifier {
    @Binding var ask: TripAIAsk?
    let index: [OfficialSpot]
    let placeChoices: [TripAIPlaceChoice]
    var placeChoicesLoading = false
    /// 索引が空のまま開いたシートから読み直す口（読めなければ空）
    let loadIndex: @MainActor () async -> [OfficialSpot]
    /// シートから読めた索引。すぐ作り始めるので、`index` に届くのを待たない
    @State private var loadedIndex: [OfficialSpot] = []
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var connectivity: Connectivity
    @State private var job: TripAIJobs.Job?
    @State private var showJob = false
    @StateObject private var plans = TripPlansModel()

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } })) {
                if let ask {
                    TripAIAskSheet(ask: ask, placeChoices: placeChoices, placeChoicesLoading: placeChoicesLoading,
                                   start: startAfterSheet, index: index, wishlist: wishlist.spotIds,
                                   loadIndex: loadIndexForSheet)
                }
            }
            .navigationDestination(isPresented: $showJob) {
                if let job { TripAIBuildingView(job: job, plans: plans) }
            }
    }

    private func loadIndexForSheet() async -> [OfficialSpot] {
        loadedIndex = await loadIndex()
        return loadedIndex
    }

    /// シートが閉じ切ってから日程の画面を積む（閉じている途中に積むと捨てられる・`TripPlansView` と同じ）
    private func startAfterSheet(_ ask: TripAIAsk) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard let owner = auth.userId else { return }
            let backend = TripAIJobs.Backend.live(environment: environment, auth: auth, owner: owner,
                                                  index: index.isEmpty ? loadedIndex : index,
                                                  wishlist: wishlist.spotIds, connectivity: connectivity)
            job = TripAIJobs.shared.start(ask, owner: owner, usage: nil, backend: backend)
            showJob = true
        }
    }

    /// 行き先の札を作り直す鍵（手がかりの県と、台帳を入れ替えた回数）
    struct ChoicesKey: Equatable {
        let prefectures: [String]
        let spotsRevision: Int
    }

    /// 行き先の手がかり: 答えに出た観光スポットの県（6つまで・軽い）
    @MainActor
    static func firstPrefectures(engine: AskEngine) -> [String] {
        var prefs: [String] = []
        for id in engine.thread.flatMap(\.answer.spotIds) {
            if let p = engine.spotsById[id]?.region?.prefecture, !prefs.contains(p), prefs.count < 6 { prefs.append(p) }
        }
        return prefs
    }

    /// 行き先の選択肢。会話の県のあとに、よく行かれる行き先（2026-11-24 判断・会話が無いと札が「おまかせ」だけだった）。
    /// 台帳を全部読むので重い（6,043 件で 0.9〜1.3 秒・Mac の回 2179）。**メインの外で作る**（呼び手がメインでも・札 #837）
    /// - Parameter make: 作り方（試験が、メインの外で走ったかを見るために差し替える）
    nonisolated static func placeChoices(
        first: [String], spots: [OfficialSpot],
        make: @escaping @Sendable ([String], [OfficialSpot]) -> [TripAIPlaceChoice] = { TripAIPlaceChoices.make(first: $0, spots: $1) }
    ) async -> [TripAIPlaceChoice] {
        DetailPullProbe.stamp("choicesStart")
        defer { DetailPullProbe.stamp("choicesEnd") }
        // 呼び手（画面）の流れを継がない（`AskPhotoSource` と同じ）
        return await Task.detached(priority: .userInitiated) { make(first, spots) }.value
    }
}

/// 「AI に頼む」の下の欄と送信のボタン、「続けて書いてください」の1行（2026-12-04 判断・`AskScreen.draft` の注記）。
/// 1字打つたびに描き直されるのは、この部品だけ
struct AskComposerField: View {
    @ObservedObject var draft: TextDraft
    var focused: FocusState<Bool>.Binding
    /// 答えを待っている間は打てない（送れない）
    let pending: Bool
    let onSend: (String) -> Void
    /// 1字ごとの印（UI テストの事実取りだけ・`AskScreen.probeMark`）
    let onKey: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                JPTextField(AskEntry.fieldPrompt, text: $draft.text)
                    .focused(focused)
                    .textFieldStyle(.plain)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    // 2026-11-21 判断（#662 の決まり）: キーボードのキーでは送らない（「完了」で閉じるだけ）
                    .submitLabel(.done)
                    .onSubmit { focused.wrappedValue = false }
                    .disabled(pending)
                    .accessibilityLabel(AskEntry.fieldPrompt)
                    .accessibilityIdentifier("ask.field")
                if !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    AskSendButton(enabled: AskEntry.sendEnabled(draft.text) && !pending) { onSend(draft.text) }
                        .accessibilityIdentifier("ask.send")
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .frame(minHeight: 46)
            .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: 23))
            .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            if AskEntry.showsKeepTyping(draft.text) {
                Text(AskQuery.keepTypingLine)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityIdentifier("ask.keepTyping")
            }
        }
        .onChange(of: draft.text) { _, _ in onKey() }
    }
}

extension AskScreen {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = AskScreen
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("screen", D.type { (v: V) in v.screen }),
            ("starters", D.type { (v: V) in v.starters }),
            ("composer", D.type { (v: V) in v.composer }),
            ("conversationRows", D.type { (v: V) in v.conversationRows }),
            ("conversationLabel", D.type { (v: V, a: AskHistoryStore.Conversation) in v.conversationLabel(a) }),
            ("conversationsHeader", D.type { (v: V) in v.conversationsHeader }),
            ("clearConversationsButton", D.type { (v: V) in v.clearConversationsButton }),
            ("conversationsSheet", D.type { (v: V) in v.conversationsSheet }),
            ("pullCatcher", D.type { (v: V) in v.pullCatcher }),
        ]
    }
}
