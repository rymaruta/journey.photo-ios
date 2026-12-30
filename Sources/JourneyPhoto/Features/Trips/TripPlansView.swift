import SwiftUI

/// 旅行プランの一覧（キャンバス「17 旅行プラン」／ Web の `/trips`）。
///
/// 行きたい場所を「いつ・どの順で回るか」に並べる。**本人だけ**の画面で、
/// 入口はマイページ（Web も本人のプロフィールにだけ出す）。
///
/// **「まだ」「聞けなかった」「0件」を混ぜない**（Web の `TripsClient` と同じ）。
/// 通信に失敗しただけの人に「まだプランはありません」と言い切らない。
struct TripPlansView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    /// 一覧が読めないとき（圏外）に、端末に保存した旅を出す（板 72c）
    @EnvironmentObject private var offline: OfflineTripStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var wishlist: WishlistStore
    @StateObject private var model = TripPlansModel()
    /// ホームの札から消した（元に戻すを待っている・圏外で送るのを待っている）プランは一覧にも出さない（2026-11-12）
    @ObservedObject private var removal = TripPlanRemovalQueue.shared
    /// 送れていない直しのあるプラン（札に1行添える）
    @ObservedObject private var unsent = TripPlanUnsentCenter.shared
    /// 作った直後に、そのプランを開く（Web の `onCreate` と同じ）
    @State private var openedPlanId: String?
    @State private var showOpened = false
    /// 旅行プランを作る流れ（全画面の板・`TripCreateView`・2026-11-10 札 #521）
    @State private var showCreate = false
    /// 作る流れで保存したプラン。**板が閉じ切ってから開く**（閉じている途中に積むと捨てられる）
    @State private var createdPlanId: String?
    /// 自分の旅の一冊（帰着済みの札の「旅の一冊を見る」・板 TripPlans F30）。読めなければ空（札に出さないだけ）
    @State private var myTrips: [TripBook.Trip] = []
    // AI で作る（札 #621）。札は決まった手順で出す（AI は使わない）
    @ObservedObject private var aiJobs = TripAIJobs.shared
    @ObservedObject private var planChanges = TripPlanChanges.shared
    @State private var aiIndex: [OfficialSpot] = [] { didSet { aiIndexRevision &+= 1 } }
    /// 台帳を入れ替えた回数（行き先の札の鍵・件数が同じまま中身が替わっても作り直す）
    @State private var aiIndexRevision = 0
    /// 台帳を読めなかった（札が出ないので、空の画面の文を替える）
    @State private var aiIndexFailed = false
    /// 「自分で頼む」の行き先の札。台帳か行きたい場所が変わったときだけ、メインの外で作る（`makePlaceChoices`・札 #840）
    @State private var placeChoices: [TripAIPlaceChoice] = []
    /// 今の `placeChoices` を作った鍵。今の鍵と違う間は「作っている」（行き先の列に読み込み中の印を出す）
    @State private var placeChoicesKey: PlaceChoicesKey?
    /// 台帳の鍵の表（プランのカードの写真を引く）。台帳と一緒に入れ替える
    @State private var spotLookup: TripPlanText.SpotLookup?
    /// 「AI で作る」のカード。作り終えるまで nil（その間は同じ高さの骨組み・`TripAIEntryCards`）
    @State private var aiSuggestions: [TripAISuggestion]?
    @State private var aiUsage: TripAIService.Usage?
    /// 残りの回数の行に出している値（今の値を聞き終えるまでは、前に聞いた値）
    @State private var bandUsage: TripAIService.Usage?
    @State private var bandDecided = false
    /// 前回のカードの枚数と残りの回数（人が替わったときだけ読む）
    @State private var entryMemo = DerivedMemo<String?, TripAIEntryMemory.Entry>()

    /// この一覧が見えているか（日程の画面を上に開いている間は false）
    @State private var isOnScreen = false
    @State private var showAsk = false
    @State private var aiJob: TripAIJobs.Job?
    @State private var showAIJob = false
    /// 読めなかったあとの読み直しの間。並びを変えずに「もう一度」だけ止める（`shownStatus`）
    @State private var retries = 0
    private var isRetrying: Bool { retries > 0 }

    /// 節の間
    private static let gap: CGFloat = 14

    var body: some View {
        Group {
            if auth.isResolving {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if auth.userId == nil {
                SignInView(reason: L("旅行プランを作るにはログインしてください", "Sign in to plan a trip."),
                           signUpReason: SignUpBenefit.tripPlan.signUpReason)
            } else {
                content.viewTypeBoundary()
            }
        }
        .webScreen()
        .navigationTitle(L("旅行プラン", "Trip plans"))
        .navigationBarTitleDisplayMode(.inline)
        // 題は画面の中の明朝の大見出しに出す（v2 の板 TripPlans）。上のバーには出さない
        // （同じ語を2度並べない）。戻るの「‹ 旅行プラン」には `navigationTitle` が要るので残す
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        .onChange(of: auth.userId) { _, _ in
            model.forget()
            aiSuggestions = nil
            aiUsage = nil
            bandUsage = nil
            bandDecided = false
        }
    }

    private var content: some View {
        page
        .viewTypeBoundary()
        .task { await reload() }
        .task(id: auth.userId) { await loadMyTrips() }
        .task(id: auth.userId) {
            aiJobs.use(userId: auth.userId)
            await loadAI()
        }
        // 残りの回数はカードを待たずに聞く（一覧が出る前に届けば、行を足しても押し下げない）
        .task(id: auth.userId) { await reloadUsage(.opened) }
        // 2026-12-10 判断（札 #840）: 行き先の札は台帳を全部読むので重い（6,043 件で 0.9〜1.3 秒・Mac の回 2179）。
        // 前は `body` の計算で作り、一覧を描き直すたびにメインの流れが止まっていた。鍵が変わったときだけメインの外で作る
        .task(id: currentPlaceChoicesKey) {
            let key = currentPlaceChoicesKey
            let made = await Self.makePlaceChoices(wishlist: wishlist.spotIds, spots: aiIndex)
            guard !Task.isCancelled else { return }
            placeChoices = made
            placeChoicesKey = key
        }
        // 画面の外で AI のプランができた（保存した）ら、一覧と今月の残りの回数を取り直す
        .onChange(of: planChanges.revision) { _, _ in
            Task {
                await reload()
                await reloadUsage(.planChanged)
            }
        }
        .navigationDestination(isPresented: $showAIJob) {
            if let job = aiJob { TripAIBuildingView(job: job, plans: model) }
        }
        .sheet(isPresented: $showAsk) {
            TripAIAskSheet(ask: aiSuggestions?.first?.ask ?? TripAIAsk(place: "", prefectures: [], cities: [], days: nil, preference: nil),
                           placeChoices: placeChoices,
                           placeChoicesLoading: placeChoicesKey != currentPlaceChoicesKey,
                           start: startAIAfterSheet,
                           index: aiIndex,
                           wishlist: wishlist.spotIds,
                           loadIndex: loadIndexForAsk)
        }
        .refreshable {
            // 台帳を読めていなければ、一緒に読み直す（引っぱる動きが途中で止まっても続ける）
            let ai = aiIndex.isEmpty ? Task { await loadAI() } : nil
            await reload()
            await reloadUsage(.pulled)
            await ai?.value
        }
        // 一覧が取れたら、プランが無くなった旅の途中のもの（保存を止めたあとにプランを消した）を片づける
        .onChange(of: model.status == .loaded ? model.plans.map(\.planId) : nil) { _, ids in
            if let ids { offline.removeOrphanPartials(keeping: Set(ids)) }
        }
        .navigationDestination(isPresented: $showOpened) {
            if let planId = openedPlanId {
                TripPlanDetailView(planId: planId, model: model)
            }
        }
        .fullScreenCover(isPresented: $showCreate, onDismiss: {
            // 板の中の保存は一覧の失敗の文を消す（`write` が始めに消す）。保存せずに閉じた回は
            // 取り直して、一覧の本当の状態をもう一度出す。**保存してプランを開く回は取り直さない**
            guard let planId = createdPlanId else {
                Task { await reload() }
                return
            }
            createdPlanId = nil
            openedPlanId = planId
            showOpened = true
        }) {
            TripCreateView(plans: model, draftOwner: auth.userId) { planId in
                guard showCreate else { return }
                createdPlanId = planId
                showCreate = false
            }
        }
    }

    /// 画面の並び（題 → 保存した旅 → AI → 一覧）。読み込みや先の画面は `content` に付ける
    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Self.gap) {
                // 大見出し（v2 の板 TripPlans: 明朝の題 → 件数）。件数は**聞けたときだけ**（`listSubtitle`）
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(L("旅行プラン", "Trip plans"))
                        .font(JPFont.screenTitle)
                        .foregroundStyle(WebTheme.foreground)
                        .accessibilityAddTraits(.isHeader)
                    Text(Self.subtitle(plans: model.status == .loaded ? model.plans.count : nil,
                                       wishlist: wishlist.spotIds.count))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                }

                // **サーバーの言い分をそのまま出す**（上限の 403 と混雑を潰さない）
                if let error = model.errorMessage {
                    Text(error)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.danger)
                }

                ForEach(Self.parts(savedFirst: savedFirst), id: \.self) { part in
                    switch part {
                    case .saved:
                        failedBand
                        savedTrips
                            .viewTypeBoundary()
                            .padding(.top, JPSpace.xl - Self.gap)
                    case .ai:
                        aiEntry
                            .padding(.top, savedFirst ? JPSpace.section - Self.gap : 0)
                    case .list:
                        planList.viewTypeBoundary()
                    }
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.screenEnd)
        }
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
    }

    // MARK: - AI で作る（札 #621）

    /// 台帳を読み、カードを作る（AI は使わない）
    private func loadAI() async {
        guard auth.userId != nil else { return }
        await readIndex()
        await makeSuggestions()
    }

    /// 読めなかったカードを読み直す（待つ間は骨組みに戻す。高さは同じ）
    private func retryAI() {
        aiIndexFailed = false
        Task { await loadAI() }
    }

    /// 台帳を読む。取り消された回（画面を離れたなど）は「読めなかった」にしない
    private func readIndex() async {
        let fetched = try? await environment.spots.fetchIndex()
        if let fetched, !fetched.isEmpty {
            let lookup = await OffMain.run { TripPlanText.SpotLookup(fetched) }
            aiIndex = fetched
            spotLookup = lookup
        }
        if !Task.isCancelled || !aiIndex.isEmpty { aiIndexFailed = aiIndex.isEmpty }
    }

    /// 「自分で頼む」を台帳が空のまま開いた・「もう一度」を押した。読めたら上のカードも作る
    private func loadIndexForAsk() async -> [OfficialSpot] {
        await readIndex()
        if !aiIndex.isEmpty, aiSuggestions?.isEmpty ?? true { Task { await makeSuggestions() } }
        return aiIndex
    }

    /// 一覧の上のカードを作る。写真（詳細）はカードの枠が読む（`SpotPhotoFrame`）ので、字は待たずに出る
    private func makeSuggestions() async {
        // 台帳を読めなかった回は決めない（骨組みの場所のまま、読めなかったことを出す）
        guard !aiIndex.isEmpty else { return }
        // 台帳を全部読むので、メインの外で作る（札 #840 と同じ重さ・2026-12-10 判断）
        let owner = auth.userId
        let spots = aiIndex, wished = wishlist.spotIds
        let made = await OffMain.run { TripAISuggestion.make(spots: spots, wishlist: wished) }
        guard !Task.isCancelled, owner == auth.userId else { return }
        aiSuggestions = made
        TripAIEntryMemory().update(for: owner) { $0.cards = made.count }
    }

    /// 前回の「AI で作る」の段（開いた瞬間から同じ高さで場所を取るため）
    private var rememberedEntry: TripAIEntryMemory.Entry {
        entryMemo.value(for: auth.userId) { TripAIEntryMemory().entry(for: auth.userId) }
    }

    /// 「AI で作る」のカードの場所
    private var entryCards: TripAIEntryCards {
        Self.entryCards(suggestions: aiSuggestions, indexFailed: aiIndexFailed, remembered: rememberedEntry)
    }

    /// まだ作っていない（nil）間は骨組みで場所を取る。作って0枚だったときと混ぜない
    nonisolated static func entryCards(suggestions: [TripAISuggestion]?, indexFailed: Bool,
                                       remembered: TripAIEntryMemory.Entry) -> TripAIEntryCards {
        TripAIEntryCards.make(made: suggestions, failed: indexFailed, remembered: remembered.cards)
    }

    /// 残りの回数の行
    private var remainingBand: TripAIService.Usage? {
        bandDecided ? bandUsage : TripAIRemainingBand.remembered(rememberedEntry.usage)
    }

    /// 残りの回数を聞き直すきっかけ
    enum UsageTrigger { case opened, planChanged, pulled }

    /// 残りの回数の行を足してよいか。見えている一覧を下へ動かさない（引っぱって更新した回だけは、本人が頼んだので足す）
    nonisolated static func bandCanGrow(_ trigger: UsageTrigger, cardsMade: Bool, status: TripPlansModel.Status,
                                        isOnScreen: Bool) -> Bool {
        switch trigger {
        case .opened: return !cardsMade && status == .loading
        case .planChanged: return !isOnScreen
        case .pulled: return true
        }
    }

    /// 行を足してよいかは、答えが届いた時点の画面で決める（待つ間に一覧へ戻っていることがある）
    private func reloadUsage(_ trigger: UsageTrigger) async {
        guard let owner = auth.userId, !connectivity.isOffline,
              let usage = try? await environment.tripAI.status(), owner == auth.userId else { return }
        aiUsage = usage
        TripAIEntryMemory().update(for: owner) { $0.usage = usage }
        let canGrow = Self.bandCanGrow(trigger, cardsMade: aiSuggestions != nil, status: model.status, isOnScreen: isOnScreen)
        bandUsage = TripAIRemainingBand.next(shown: remainingBand, fetched: usage, canGrow: canGrow)
        bandDecided = true
    }

    /// 「自分で頼む」から。シートが閉じ切ってから積む（閉じている途中に積むと捨てられる）
    private func startAIAfterSheet(_ ask: TripAIAsk) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            startAI(ask)
        }
    }

    /// 押したらすぐ日程の画面を開き、1日目から埋める（待つ画面は出さない・owner 2026-11-15）
    private func startAI(_ ask: TripAIAsk) {
        guard let owner = auth.userId else { return }
        let backend = TripAIJobs.Backend.live(environment: environment, auth: auth, owner: owner, index: aiIndex,
                                              wishlist: wishlist.spotIds, connectivity: connectivity)
        // 同じ頼みが動いていれば、新しく作らずその作業を開く（`TripAIJobs.start`）
        aiJob = aiJobs.start(ask, owner: owner, usage: aiUsage, backend: backend)
        showAIJob = true
    }

    /// 行き先の札を作り直す鍵（行きたい場所と、台帳を入れ替えた回数）
    struct PlaceChoicesKey: Equatable {
        let wishlist: Set<String>
        let spotsRevision: Int
    }

    private var currentPlaceChoicesKey: PlaceChoicesKey {
        PlaceChoicesKey(wishlist: wishlist.spotIds, spotsRevision: aiIndexRevision)
    }

    /// 「自分で頼む」の行き先の札（行きたい場所の多い県のあとに、よく行かれる行き先・`TripAIPlaceChoices`）。
    /// 台帳を全部読むので重い。**メインの外で作る**（呼び手がメインでも・札 #840。「AI に頼む」の `AskPlanFlow.placeChoices` と同じ）
    /// - Parameter make: 作り方（試験が、メインの外で走ったかを見るために差し替える）
    nonisolated static func makePlaceChoices(
        wishlist: Set<String>, spots: [OfficialSpot],
        make: @escaping @Sendable ([String], [OfficialSpot]) -> [TripAIPlaceChoice] = { TripAIPlaceChoices.make(first: $0, spots: $1) }
    ) async -> [TripAIPlaceChoice] {
        await OffMain.run {
            let first = TripAIDestination.suggestions(wishlist: spots.filter { wishlist.contains(SavedSpotKey.official($0.slug)) })
            return make(first, spots)
        }
    }

    /// 自分の旅の一冊（マイページの「旅の記録」と同じ棚・`TripBook.shelfTrips`）
    private func loadMyTrips() async {
        guard auth.userId != nil, let photos = try? await environment.photos.myPhotos() else {
            if auth.userId == nil { myTrips = [] }
            return
        }
        myTrips = TripBook.shelfTrips(from: photos, labels: TripBookNames.own)
    }

    /// 「旅行プラン 2 件 · 行きたい場所 12 か所」。行きたい場所が無ければ件数だけ
    nonisolated static func subtitle(plans: Int?, wishlist: Int) -> String {
        let head = TripPlanText.listSubtitle(count: plans)
        guard plans != nil, wishlist > 0 else { return head }
        return L("\(head)\u{2002}行きたい場所\(wishlist)か所", "\(head)\u{2002}\(Plural.count(wishlist, "saved place"))")
    }

    /// 一覧を読む。読めなかったあとの読み直しでは、答えが出るまで今の並びのままにする
    /// （一度骨組みに戻すと、上に出した保存した旅が消えて、また現れる）
    private func reload() async {
        // 重なって走っても（引っぱって更新など）、最後の1本が終わるまで並びを替えない
        let retry = shownStatus == .failed
        if retry { retries += 1 }
        await model.load(environment: environment)
        if retry { retries -= 1 }
    }

    /// 一覧の「もう一度」
    private func retryList() {
        Self.retry(indexEmpty: aiIndex.isEmpty, cards: retryAI, list: { Task { await reload() } })
    }

    /// 台帳も読めていなければ、カードも一緒に読み直す（引っぱって更新と同じ。「もう一度」を2か所で押させない）
    nonisolated static func retry(indexEmpty: Bool, cards: () -> Void, list: () -> Void) {
        if indexEmpty { cards() }
        list()
    }

    private var shownStatus: TripPlansModel.Status { isRetrying ? .failed : model.status }

    private var savedFirst: Bool {
        Self.showsSavedFirst(status: shownStatus, isOffline: connectivity.isOffline, hasSaved: !offline.saved.isEmpty)
    }

    /// 端末に保存した旅を、AI で作る所より上に出すか。圏外と分かっていれば、読み終えるのを待たずに出す（途中で並びを変えない）。
    /// 一覧が読めているときは出さない（同じ旅が2度並ぶ）
    nonisolated static func showsSavedFirst(status: TripPlansModel.Status, isOffline: Bool, hasSaved: Bool) -> Bool {
        guard hasSaved else { return false }
        switch status {
        case .failed: return true
        case .loading: return isOffline
        case .loaded: return false
        }
    }

    enum Part: Hashable { case saved, ai, list }

    /// 大見出しの下に並べる順。
    /// 2026-12-23 判断（札 #1055 の行6・板 TripPlansOffline）: 圏外・読めなかったときは、端末に保存した旅を
    /// AI で作る所より上に出す（電波が無いとき、いちばん使うのは保存した旅。AI は圏外では作れない）
    nonisolated static func parts(savedFirst: Bool) -> [Part] {
        savedFirst ? [.saved, .ai, .list] : [.ai, .list]
    }

    /// 作る口は、一覧が取れていなくても出す——新しく作るのに一覧は要らない。
    /// 2026-11-15（札 #621・owner が採った磨き直しの案）: 「AI で作る」の札（押すと1回で日程）と
    /// 「自分で頼む」。今の作る流れは「＋ 自分で選んで作る」の1行に下げる（入口の数は増やさない）
    private var aiEntry: some View {
        TripAIEntrySection(cards: entryCards,
                           remaining: remainingBand,
                           start: startAI,
                           ask: { showAsk = true },
                           pickYourself: {
                               createdPlanId = nil
                               showCreate = true
                           },
                           retry: retryAI)
    }

    private static var failedTitle: String { L("旅行プランを読み込めませんでした", "Couldn't load your trips") }

    /// 読めなかったことを言う帯（保存した旅の上に出す）
    private var failedBand: some View {
        JPStateBand(kind: connectivity.isOffline ? .offline : .partial, title: Self.failedTitle,
                    message: ErrorBanner.defaultMessage,
                    isBusy: isRetrying || model.status == .loading,
                    actionIdentifier: "trips.retry",
                    action: retryList)
    }

    /// 端末に保存した旅（圏外で一覧が読めなくても開ける・板 72c）
    private var savedTrips: some View {
        VStack(alignment: .leading, spacing: 10) {
            JPEyebrowLine(OfflineTripText.featureName + "\u{2002}" + L("\(offline.saved.count)件", "\(offline.saved.count)"))
            LazyVStack(spacing: 10) {
                ForEach(offline.saved) { manifest in
                    NavigationLink {
                        OfflineTripView(manifest: manifest, preview: !connectivity.isOffline)
                    } label: {
                        offlineCard(manifest).viewTypeBoundary()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trips.saved")
                }
            }
        }
    }

    @ViewBuilder
    private var planList: some View {
        switch shownStatus {
        case .loading:
            if !savedFirst { JPLoadingState(kind: .tripPlans) }
        case .failed:
            // 保存した旅が無いときは、一覧の入る所の真ん中に理由と「もう一度」。**赤にしない**——読めないのは人の誤りではない
            if !savedFirst {
                ErrorBanner(title: Self.failedTitle, message: ErrorBanner.defaultMessage, isBusy: isRetrying,
                            retry: retryList)
            }
        case .loaded:
            if model.plans.isEmpty {
                // 空の状態（v2 Components 06: 明朝の見出し → どうすれば埋まるか）
                EmptyState(title: L("旅行プランはまだありません", "No trips yet"),
                           message: Self.emptyMessage(hasCards: entryCards.hasCards))
                    .padding(.top, JPSpace.xl)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(model.plans.filter { !removal.removedIds.contains($0.planId) }) { plan in
                        planCard(plan)
                    }
                }
            }
        }
    }

    /// 空の画面の文。台帳を読めず上に札が無いときは「上のカード」と言わない
    nonisolated static func emptyMessage(hasCards: Bool) -> String {
        hasCards
            ? L("上のカードを押すと、AI が日ごとの日程を作ります。自分で選んで作ることもできます。",
                "Tap a card above and AI makes a day-by-day plan. You can also pick places yourself.")
            : L("「自分で頼む」を押すと、AI が日ごとの日程を作ります。自分で選んで作ることもできます。",
                "Tap Ask in your own words and AI makes a day-by-day plan. You can also pick places yourself.")
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(WebTheme.text3)
            .accessibilityHidden(true)
    }

    /// 端末に保存した旅の札（一覧の札と同じ面）
    private func offlineCard(_ manifest: OfflineTripManifest) -> some View {
        HStack(spacing: 14) {
            OfflinePhoneIcon(saved: true, side: 22)
                .frame(width: TripStyle.planThumb, height: TripStyle.planThumb)
                .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.field))
            VStack(alignment: .leading, spacing: 3) {
                Text(manifest.displayTitle)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                Text(OfflineTripText.savedRow(manifest))
                    .font(JPFont.meta)
                    .foregroundStyle(WebTheme.text3)
            }
            Spacer(minLength: JPSpace.xs)
            chevron
        }
        .tripPlanCard()
        .accessibilityElement(children: .combine)
    }

    /// プランの札。**帰着済みで、期間の重なる旅の一冊があれば「旅の一冊を見る」を札の下に**（板 TripPlans F30）
    @ViewBuilder
    private func planCard(_ plan: TripPlan) -> some View {
        let today = TripPlanText.ymd(pickedIn: .current, Date())
        let finished = TripStyle.isFinished(end: plan.endDate ?? plan.startDate, today: today)
        let book = finished ? TripPlanText.book(for: plan, in: myTrips) : nil
        let link = NavigationLink {
            TripPlanDetailView(planId: plan.planId, model: model)
        } label: {
            card(plan, face: book == nil).viewTypeBoundary()
                // AI で作って、まだ見ていない（真鍮の点・板 Components 03 の未読の点 8）
                .overlay(alignment: .topTrailing) {
                    if aiJobs.unseen.contains(plan.planId) {
                        Circle().fill(WebTheme.accent).frame(width: 8, height: 8)
                            .padding(10)
                            .accessibilityLabel(L("まだ見ていない", "New"))
                            .accessibilityIdentifier("trips.unseen")
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trips.plan")
        if let book {
            VStack(spacing: 0) {
                link
                NavigationLink {
                    TripBookView(trip: book, isMine: true)
                } label: {
                    HStack(spacing: 6) {
                        Text(L("旅の一冊を見る", "See the trip book"))
                            .font(JPFont.bodyEmphasis)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(WebTheme.accent)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .overlay(alignment: .top) {
                        Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                    }
                    .viewTypeBoundary()
                    .padding(.horizontal, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trips.plan.book")
            }
            .jpCardFace()
        } else {
            link
        }
    }

    /// プランの札の左の枠に渡す観光スポット（日をまたいで並んだ順）。台帳を読んでいる間は nil（印を出さずに待つ）
    nonisolated static func photos(for plan: TripPlan, lookup: TripPlanText.SpotLookup?, indexFailed: Bool) -> [OfficialSpot]? {
        TripPlanText.photoSpots(for: plan.days.flatMap(\.items), lookup: lookup, failed: indexFailed)
    }

    /// プランの札（v2 の板 TripPlans: 左に 64 の枠・眉「出発まで 3 日」（近いときだけ）・明朝の題・
    /// 「期間 · N か所」。帰ってきたプランは題を灰にして「帰着済み」）
    private func card(_ plan: TripPlan, face: Bool = true) -> some View {
        let today = TripPlanText.ymd(pickedIn: .current, Date())
        let finished = TripStyle.isFinished(end: plan.endDate ?? plan.startDate, today: today)
        let eyebrow = finished ? nil : TripStyle.departureEyebrow(start: plan.startDate, today: today)
        return HStack(spacing: 14) {
            // 入っている観光スポットの写真の組（4枚まで）。場所が無いか写真の無いプランだけ旗（板 TripPlans）
            SpotPhotoFrame(spots: Self.photos(for: plan, lookup: spotLookup, indexFailed: aiIndexFailed),
                           side: TripStyle.planThumb, corner: JPRadius.field, symbol: "flag", symbolFont: .title3,
                           symbolColor: finished ? WebTheme.text3 : WebTheme.accent, retry: connectivity.isOffline)
            VStack(alignment: .leading, spacing: 3) {
                if let eyebrow {
                    Text(eyebrow: eyebrow)
                        .jpEyebrow()
                        .foregroundStyle(WebTheme.accent)
                }
                Text(plan.displayTitle)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(finished ? WebTheme.text2 : WebTheme.foreground)
                    .lineLimit(2)
                Text(TripStyle.planLine(start: plan.startDate, end: plan.endDate,
                                        places: plan.itemCount, finished: finished))
                    .font(JPFont.meta)
                    .foregroundStyle(WebTheme.text3)
                if unsent.waitingIds.contains(plan.planId) {
                    Text(TripAutosave.waitingLine)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                }
            }
            Spacer(minLength: JPSpace.xs)
            chevron
        }
        .tripPlanCard(face: face)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// 旅行プランの札の面（v2 の板 TripPlans の `.pl`: surface-1・白 8% の縁・角 16・内側 14）
    /// `face: false` は札の面を外側に任せる（「旅の一冊を見る」と同じ札に収めるとき）
    @ViewBuilder
    func tripPlanCard(face: Bool = true) -> some View {
        let inner = self
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        if face {
            inner.jpCardFace().contentShape(Rectangle())
        } else {
            inner.contentShape(Rectangle())
        }
    }
}

/// 一覧と書き込み。**書き込みの応答（書いたあとの一覧）をそのまま映す**
/// ——自分で足し引きすると、断られた回に嘘の状態が残る（Web の `useTripPlans`）。
@MainActor
final class TripPlansModel: ObservableObject {

    enum Status: Equatable { case loading, loaded, failed }

    @Published private(set) var plans: [TripPlan] = []
    @Published private(set) var status: Status = .loading
    private static let newKey = "new"
    /// いま書き込み中のプラン（新規は `newKey`）。1つずつ送る（`waitForTurn`）
    @Published private(set) var busy: String?
    /// 直近の失敗の言い分（サーバーの文言）。成功すると消える
    @Published var errorMessage: String?

    func plan(_ planId: String) -> TripPlan? { plans.first { $0.planId == planId } }

    /// 人が替わった回数。**走っている書き込みの答えを、次の人の画面に書かない**
    private var era = 0

    /// 人が替わった。**前の人のプランを残さない**（`AlbumsViewModel.forget` と同じ理由）。
    /// 走っている読み込みの答えは数で、書き込みの答えは `era` で捨てる
    func forget() {
        era += 1
        maker.forget()
        writes += 1
        loadRuns += 1
        settledRun = loadRuns
        plans = []
        status = .loading
        busy = nil
        errorMessage = nil
    }

    /// 一覧の持ち主（`use(owner:)`）
    private var owner: String?

    /// この人の一覧にする（読む前に呼ぶ）。人が替わっていたら、前の人のプランを残さず true。同じ人なら今の一覧のまま
    @discardableResult
    func use(owner: String?) -> Bool {
        guard owner != self.owner else { return false }
        self.owner = owner
        forget()
        return true
    }

    /// 前の画面の失敗の文を消す（**一覧と詳細で1つを共有している**ので、
    /// プランAの失敗をプランBを開いたときに出さない）
    func clearError() { errorMessage = nil }

    /// 書き込みが成功した回数。**書き込みより前に始めた読み込みの答えは捨てる**
    /// ——作る・直す・消すの間に始めた引き下げ更新が後から返ると、書き込みの応答で
    /// 映した一覧を古い姿で上書きし、作ったプランが消えていた（直した日程も戻った）。
    /// 読み込み同士は、**自分より後に始めた読み込みが既に成功していたときだけ**捨てる
    /// （後から始めて先に失敗した方のせいで、先に始めた方の成功を捨てない。
    ///  後から始めて先に成功した方の後で、古い方の失敗の赤い行を出さない）
    private var writes = 0
    private var loadRuns = 0
    /// 成功を書いた読み込みのうち、いちばん後に始めたもの
    private var settledRun = 0

    func load(environment: AppEnvironment) async {
        let started = writes
        loadRuns += 1
        let run = loadRuns
        // 取り直している間も、取れていた一覧は出したまま（引き下げ更新で消さない）
        if status != .loaded { status = .loading }
        let ticket = TripPlanMemory.shared.ticket(revision: TripPlanChanges.shared.revision)
        do {
            let list = try await environment.trips.list()
            guard started == writes, run > settledRun else { return }
            settledRun = run
            plans = list
            TripPlanMemory.shared.adopt(list, ticket: ticket)
            status = .loaded
            // **取れたら前の失敗の文を消す。** 残すと、成功したあとも赤い行が出続ける
            errorMessage = nil
        } catch {
            // **打ち切りは失敗ではない。** 画面を離れると `.task` が打ち切られる
            // （`APIClient` は `CancellationError` で上げてくる）
            if Task.isCancelled { return }
            guard started == writes, run > settledRun else { return }
            if status == .loaded {
                // 取れていた一覧は残し、取り直せなかったことだけ言う
                errorMessage = (error as? LocalizedError)?.errorDescription ?? Labels.Common.loadFailed
            } else {
                // 「読み込めませんでした。再試行」の1行が出るので、赤い行を重ねない
                status = .failed
            }
        }
    }

    /// 作る口（返事が届かなかった回のあとの押し直しで、同じプランを2つ作らない）
    private let maker = TripCreateOnce()

    /// 作る。**作れたプラン**を返す（増えた ID で見る——応答の先頭とは限らない、とは考えない）
    func create(title: String, days: [TripDay]? = nil, startDate: String? = nil, endDate: String? = nil,
                environment: AppEnvironment) async -> TripPlan? {
        // 作っている最中の連打は通さない。ほかのプランの書き込みは、終わるのを待つ
        guard busy != Self.newKey, await waitForTurn() else { return nil }
        let before = Set(plans.map(\.planId))
        var planId: String?
        guard let list = await write(Self.newKey, L("作成に失敗しました", "Couldn't create"), {
            let done = try await maker.create(title: title, days: days, startDate: startDate, endDate: endDate,
                                              known: before, trips: environment.trips)
            planId = done.made?.planId
            return done.list
        }) else { return nil }
        return list.first { $0.planId == planId }
    }

    /// 作ったプランを応答から選ぶ。
    ///
    /// 🔴 **増えた ID だけでは決めない。** 最初の読み込みに失敗していると
    /// 手元の一覧は空で、既にある別のプランまで「増えた」に入り、それが
    /// 開いていた（別の端末で作った分が手元に無いときも同じ）。
    /// 増えた中から**題が同じもの**を、その中で**いちばん新しいもの**を採る
    nonisolated static func created(in list: [TripPlan], before: Set<String>, title: String) -> TripPlan? {
        let fresh = list.filter { !before.contains($0.planId) }
        let sameTitle = fresh.filter { $0.title == title }
        let pool = sameTitle.isEmpty ? fresh : sameTitle
        return pool.max { ($0.createdAt ?? "") < ($1.createdAt ?? "") }
    }

    /// 読み直したプラン1つを映す（共有したプランで、ほかの仲間の変更に重ね直すとき・`TripPlanDetailView`）。
    /// 一覧の並びは変えない
    func adopt(_ plan: TripPlan) {
        guard let i = plans.firstIndex(where: { $0.planId == plan.planId }) else { return }
        plans[i] = plan
    }

    /// 送る前の読み直し（自動保存・`TripAutosave.conflicted`）。**一覧には映さない**——映すと、
    /// 日程の画面が手元の下書きをサーバーの姿で合わせ直してしまう。読めなければ nil
    func fetchFresh(environment: AppEnvironment) async -> [TripPlan]? {
        try? await environment.trips.list()
    }

    func update(_ planId: String, _ patch: TripPlanService.Patch, environment: AppEnvironment) async -> Bool {
        guard await waitForTurn() else { return false }
        return await write(planId, L("保存に失敗しました", "Couldn't save"), {
            try await environment.trips.update(planId: planId, patch)
        }) != nil
    }

    /// 前の書き込みが終わるのを待つ。日程の画面は送り終わる前に戻れるので、後ろで送っている間に次の書き込みが来る
    /// （待ちは通信の時間切れで必ず終わる）。待つ間に人が替わった、取り消されたら false
    func waitForTurn() async -> Bool {
        let myEra = era
        while busy != nil, myEra == era {
            do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return false }
        }
        return myEra == era
    }

    /// 消す（共有したプランの仲間なら抜ける）
    func remove(_ planId: String, environment: AppEnvironment) async -> Bool {
        guard await waitForTurn() else { return false }
        return await write(planId, L("削除に失敗しました", "Couldn't delete"), {
            try await environment.trips.delete(planId: planId)
        }) != nil
    }

    /// 直近の書き込みが、ほかの仲間の変更とぶつかった（409・`TripPlanService.Conflict`）。日程の画面が読み直して重ね直す
    @Published private(set) var lastConflict = false
    /// 直近の書き込みが、あとでそのまま送り直してよい失敗だった（届かなかった・混み合っている・サーバーの不調）。
    /// 日程の画面は端末に残して、つながったら送る。画面の外の口と同じ決め方（`TripPlanUnsentCenter.sendsAgain`・2026-12-30）
    private(set) var lastUnreachable = false

    /// 通信そのものが届かなかった失敗か（サーバーに断られたのではない）
    nonisolated static func isUnreachable(_ error: Error) -> Bool {
        TripPlanRemovalQueue.outcome(of: error) == .later
    }

    /// 書き込みの応答を映す一覧。**共有したプランを読めなかった応答（`sharedFailed`）では、前に見えていた
    /// 共有したプランを残す**——残さないと、自分のプランを直しただけで仲間のプランが一覧から消えて見える
    nonisolated static func merged(previous: [TripPlan], response: TripPlanList) -> [TripPlan] {
        guard response.sharedFailed else { return response.plans }
        let ids = Set(response.plans.map(\.planId))
        return response.plans + previous.filter { $0.share != nil && !ids.contains($0.planId) }
    }

    private func write(_ key: String, _ fallback: String,
                       _ call: () async throws -> TripPlanList) async -> [TripPlan]? {
        guard busy == nil else { return nil }
        let myEra = era
        busy = key
        errorMessage = nil
        // 人が替わった後に返った前の人の書き込みは、次の人の「送っている最中」を外さない
        defer { if myEra == era { busy = nil } }
        lastConflict = false
        lastUnreachable = false
        let ticket = TripPlanMemory.shared.ticket(revision: TripPlanChanges.shared.revision)
        do {
            let response = try await call()
            let list = Self.merged(previous: plans, response: response)
            // **人が替わっていたら何も書かない**（前の人のプランを次の人の画面に出さず、
            // `writes` を進めて次の人の読み込みを捨てさせもしない）
            guard myEra == era else { return nil }
            // 成功した回だけ進める（断られた回に最初の読み込みを捨てると「読み込み中」のまま残る）
            writes += 1
            plans = list
            TripPlanMemory.shared.adopt(list, ticket: ticket)
            status = .loaded
            return list
        } catch {
            guard myEra == era else { return nil }
            lastConflict = error is TripPlanService.Conflict
            lastUnreachable = TripPlanUnsentCenter.sendsAgain(after: error)
            errorMessage = (error as? LocalizedError)?.errorDescription ?? fallback
            return nil
        }
    }
}

/// プランを**日程の画面の外**で書き換えた知らせ（「旅行プランに入れる」のシート・2026-11-10 確かめ役の指摘・札 #521）。
///
/// シートは自分の一覧（`TripPlansModel`）で送るので、開いている日程の画面の一覧は古いまま残り、
/// 次の自動保存の読み直しで「別の端末で変わりました」（`.conflict`）になっていた。日程の画面はこれを見て、
/// 送っていない直しが無ければ読み直す
@MainActor
final class TripPlanChanges: ObservableObject {
    static let shared = TripPlanChanges()
    /// 書き換えた回数と、最後に書き換えたプラン
    @Published private(set) var revision = 0
    private(set) var lastPlanId: String?

    func changed(_ planId: String) {
        lastPlanId = planId
        revision += 1
    }
}

extension TripPlansView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TripPlansView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("content", D.type { (v: V) in v.content }),
            ("page", D.type { (v: V) in v.page }),
            ("aiEntry", D.type { (v: V) in v.aiEntry }),
            ("failedBand", D.type { (v: V) in v.failedBand }),
            ("savedTrips", D.type { (v: V) in v.savedTrips }),
            ("planList", D.type { (v: V) in v.planList }),
            ("chevron", D.type { (v: V) in v.chevron }),
            ("offlineCard", D.type { (v: V, a: OfflineTripManifest) in v.offlineCard(a) }),
            ("planCard", D.type { (v: V, a: TripPlan) in v.planCard(a) }),
            ("card", D.type { (v: V, a: TripPlan) in v.card(a) }),
        ]
    }
}
