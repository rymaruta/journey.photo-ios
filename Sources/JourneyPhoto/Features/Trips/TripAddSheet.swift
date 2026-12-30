import SwiftUI

/// どの頁からも「旅行プランに入れる」（2026-11-10 判断・札 #521・案 A）。
///
/// 撮影スポットの頁・撮影地の頁・写真の詳細の「行き先」の段から開く。
///
/// 行きたい場所の一覧（マイページと、マップの下のシート）の「旅行プランに入れる」からも、まだ終わっていないプランのある人には
/// この画面を出す（2026-12-30 owner 承認・`WishlistTripEntry`）。何か所かあるときは下に場所が並び、入れる場所を押して選ぶ。
/// 🔴 マイページの「行きたい場所」の**行には置かない**（2026-11-10 owner「マイページはかえなくていい」・札 #519）
/// **旅の最中のプラン、無ければ出発が近いプランを先に選んで開く**（`TripPlanEdit.defaultPlan`）・入れる日は、旅の最中なら今日、
/// 旅の前なら入れる場所にいちばん近い場所がある日（`TripPlanEdit.suggestedDay`）。押す回数は「旅行プランに入れる → 2 日目 → 入れる」の 3 回（別のプランなら +1）。
/// 今は「行きたい → マイページ → 旅行プラン → プラン → 追加… → 選ぶ → 追加 → 保存」の 8 回。
///
/// - 入れた場所は「行きたい」にも入る（写真から選ぶと同じ・`WishlistSync`）
/// - 「新しい旅行プラン」は作る流れ（`TripCreateView`）を、この場所を選んだ形で開く
/// - 送るのは今の口（`TripPlanService.update`・日程だけ）。サーバー・プランの形は変えない
///
/// 写真の無い面なので、主ボタンは真鍮の塗りに墨。選んだ印は真鍮（板 TripPlanPick）
struct TripAddSheet: View {

    let target: TripAddTarget
    /// 入れた（nil）、または新しく作った（そのプランの鍵）。渡すと、作ったあとの知らせは出さず、呼び手がそのプランを開く
    private let onDone: ((String?) -> Void)?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var wishlist: WishlistStore
    @ToastSender private var toasts
    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var removal = TripPlanRemovalQueue.shared
    @StateObject private var plans: TripPlansModel
    /// 入れる場所（1か所なら、いつもその場所）
    @State private var chosen: Set<String>
    @State private var index: [OfficialSpot] = []
    /// 索引の鍵の表（場所の行の写真を引く。何か所かあるときだけ作る）
    @State private var lookup: TripPlanText.SpotLookup?
    @State private var indexRead = false
    @State private var planId: String?
    /// 入れる日（nil は「日を足す」）
    @State private var day: Int?
    @State private var chose = false
    @State private var showCreate = false
    @State private var createdPlanId: String?
    @State private var error: String?
    /// 「◯日目に入れる」を押してから終わるまで（読み直しの間も待ちの形にして、二度押しで2回足さない）
    @State private var adding = false

    init(target: TripAddTarget, plans: TripPlansModel? = nil, onDone: ((String?) -> Void)? = nil) {
        self.target = target
        self.onDone = onDone
        _plans = StateObject(wrappedValue: plans ?? TripPlansModel())
        _chosen = State(initialValue: target.picked)
    }

    private var best: VisitMonths.Pick? { target.best }
    /// 場所を選ぶ行を出すか（何か所かあるとき）
    private var picksPlaces: Bool { target.places.count > 1 }
    private var chosenPlaces: [TripDraft.Place] { target.places.filter { chosen.contains($0.id) } }
    private var chosenItems: [TripItem] { chosenPlaces.map(\.item) }
    /// 新しく作るときの場所。まだ1つも選んでいなければ全部
    private var startPlaces: [TripDraft.Place] { chosen.isEmpty ? target.places : chosenPlaces }

    private var shownPlans: [TripPlan] {
        Self.plansToShow(plans.plans, fromWishlist: target.fromWishlist, removed: removal.removedIds, today: today)
    }

    /// 並べるプラン。行きたい場所の一覧から開いたときは（1か所だけでも）、まだ終わっていないものだけ
    nonisolated static func plansToShow(_ plans: [TripPlan], fromWishlist: Bool, removed: Set<String>, today: String) -> [TripPlan] {
        fromWishlist ? TripPlanEdit.openPlans(plans, removed: removed, today: today)
            : plans.filter { !removed.contains($0.planId) }
    }

    private var selectedPlan: TripPlan? { planId.flatMap { id in shownPlans.first { $0.planId == id } } }
    private var today: String { TripPlanText.ymd(pickedIn: .current, Date()) }

    var body: some View {
        Group {
            if auth.userId == nil {
                // ログインの画面は前の形のまま（バーの左上の「閉じる」）。確認コードの段でバーを隠して「戻る」の丸だけにするので、
                // 見出しの行を重ねると丸が2つ並ぶ（2026-12-06 確かめ役の指摘・札 #779）
                SignInView(reason: L("旅行プランに入れるにはログインしてください", "Sign in to add this to a trip."),
                           signUpReason: SignInPrompt.tripAddSignUp)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    }
            } else {
                // 下の高さに開くので、「閉じる」は中身の見出しの行（バーの「閉じる」は縮んで 44pt を割る・札 #779）
                content.viewTypeBoundary()
                    .jpSheetHeader(closeIdentifier: "tripAdd.close", closeDisabled: plans.busy != nil || adding)
                    // ログインの画面には付けない（確認コードの間に払って閉じるのを `SignInView` が止める。外から「止めない」を重ねない）
                    .sheetSwipeGuard(.busy(plans.busy != nil || adding))
            }
        }
        .webScreen()
        // ログインしていない間は読まない（必ず失敗し、ログインしたあとも失敗の帯だけが残った）。この画面の中でログインしたら読む
        .task(id: auth.userId) {
            if plans.use(owner: auth.userId) { clearChoice() }
            guard auth.userId != nil else { return }
            // 呼び手が読んだばかりの一覧はそのまま使う（送る前にはどのみち読み直す・`plansToAdd`）
            if plans.status != .loaded { await plans.load(environment: environment) }
            await readIndex()
            chooseDefault()
        }
        .fullScreenCover(isPresented: $showCreate, onDismiss: {
            guard let made = createdPlanId else { return }
            createdPlanId = nil
            if let onDone {
                onDone(made)
                dismiss()
                return
            }
            let title = plans.plan(made)?.displayTitle ?? TripPlan.displayTitle("")
            toasts.show(L("旅行プラン「\(title)」を作りました", "Created “\(title)”"))
            dismiss()
        }) {
            let start = WishlistTripStart.initial(startPlaces)
            TripCreateView(plans: plans, initial: start.places, startAtDates: true,
                           notice: newPlanStart == nil ? start.notice : best.map { VisitMonths.createNotice(month: $0.month) },
                           start: newPlanStart) { made in
                Task { await wish() }
                createdPlanId = made
                showCreate = false
            }
        }
    }

    /// 失敗の文の行（そこまで送る先）
    private static let errorRow = "tripAdd.error"

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(eyebrow: picksPlaces ? L("行きたい場所から", "From Want to go") : target.places.first?.name ?? "")
                        .jpEyebrow()
                        .foregroundStyle(WebTheme.accent)
                        .lineLimit(1)
                    Text(L("旅行プランに入れる", "Add to a trip"))
                        .font(JPFont.cardTitle)
                        .foregroundStyle(WebTheme.foreground)
                        .accessibilityAddTraits(.isHeader)
                    if let best, let place = target.places.first {
                        Text(VisitMonths.sheetLine(place: place.name, month: best.month))
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, JPSpace.xxs)
                            .accessibilityIdentifier("tripAdd.best")
                    }
                }

                switch plans.status {
                case .loading:
                    JPLoadingState(kind: .rows)
                case .failed:
                    ErrorBanner(title: L("旅行プランを読み込めませんでした", "Couldn't load your trips"),
                                message: ErrorBanner.defaultMessage,
                                isBusy: plans.status == .loading) {
                        Task { await plans.load(environment: environment); chooseDefault() }
                    }
                case .loaded:
                    VStack(spacing: 0) {
                        ForEach(shownPlans) { plan in
                            planRow(plan).viewTypeBoundary()
                        }
                        newPlanRow.viewTypeBoundary()
                    }
                    if picksPlaces, selectedPlan != nil { placeRows.viewTypeBoundary() }
                }

                if let error {
                    Text(error)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.danger)
                        .id(Self.errorRow)
                }
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.xl)
        }
        // 「入れる」は下に固定、失敗の文はプランの一覧の下。プランが多いと画面の外に出るので送る（2026-12-22 判断）
        .jpScrolls(to: Self.errorRow, whenShown: error)
        .safeAreaInset(edge: .bottom) {
            if let plan = selectedPlan {
                Button { add(to: plan) } label: {
                    HStack(spacing: JPSpace.xs) {
                        if plans.busy != nil || adding { ProgressView().tint(WebTheme.accentText) }
                        Text(Self.addTitle(day: day, state: state(plan), count: picksPlaces ? newCount(plan) : nil))
                    }
                    .jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .disabled(plans.busy != nil || adding || !canAdd(plan))
                .opacity(plans.busy == nil && !adding && canAdd(plan) ? 1 : TripStyle.disabledOpacity)
                .accessibilityIdentifier("tripAdd.add")
                .jpBottomBar()
            }
        }
    }

    private func planRow(_ plan: TripPlan) -> some View {
        let on = plan.planId == planId
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            Button {
                planId = plan.planId
                day = suggestedDay(plan)
            } label: {
                HStack(spacing: JPSpace.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.displayTitle)
                            .font(JPFont.rowTitle)
                            .foregroundStyle(WebTheme.foreground)
                            .lineLimit(2)
                        Text(TripStyle.planLine(start: plan.startDate, end: plan.endDate, places: plan.itemCount,
                                                finished: TripStyle.isFinished(end: plan.endDate ?? plan.startDate, today: today)))
                            .font(JPFont.meta)
                            .foregroundStyle(WebTheme.text3)
                        if let best, VisitMonths.isQuiet(planStart: plan.startDate, pick: best) {
                            Text(VisitMonths.quietNote(best: best.month))
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.accent)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("tripAdd.quiet")
                        }
                    }
                    Spacer(minLength: JPSpace.xs)
                    TripPickMark(isOn: on)
                }
                .frame(minHeight: TripStyle.pickRowMinHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("tripAdd.plan")

            if on {
                dayChips(plan).viewTypeBoundary()
                    .padding(.bottom, JPSpace.s)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
    }

    private func dayChips(_ plan: TripPlan) -> some View {
        let already = picksPlaces ? nil : target.places.first.flatMap { TripPlanEdit.dayContaining($0.item, in: plan.days) }
        return VStack(alignment: .leading, spacing: JPSpace.xxs) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JPSpace.xs) {
                    ForEach(Array(plan.days.enumerated()), id: \.offset) { di, d in
                        chip(L("\(di + 1)日目", "Day \(di + 1)"), on: day == di,
                             disabled: d.items.count >= TripPlanService.itemsPerDayMax) { day = di }
                            .viewTypeBoundary()
                    }
                    if plan.days.count < TripPlanService.daysMax {
                        chip(L("日を足す", "New day"), symbol: "plus", on: day == nil, disabled: false) { day = nil }.viewTypeBoundary()
                    }
                }
            }
            if let already {
                Text(L("このプランの\(already + 1)日目にもう入っています", "Already on day \(already + 1) of this trip"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
        }
    }

    /// 入れる場所。押すと選ぶ、もう一度押すと外れる（並びと行は作る流れの「行き先を選ぶ」と同じ部品）
    private var placeRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            JPEyebrowLine(L("入れる場所", "Places to add"))
                .padding(.bottom, JPSpace.xxs)
            LazyVStack(spacing: 0) {
                ForEach(target.places) { place in
                    placeRow(place)
                }
            }
        }
        .padding(.top, JPSpace.xs)
    }

    /// 選んだ日にもう入っている場所は押せない。ほかの日に入っている場所は、何日目かを添える
    private func placeRow(_ place: TripDraft.Place) -> some View {
        let days = selectedPlan?.days ?? []
        let locked = day.map { TripPlanEdit.contains(place.item, in: days, day: $0) } ?? false
        let on = locked ? day : TripPlanEdit.dayContaining(place.item, in: days)
        return TripChoiceRow(place: place,
                             spots: TripPlanText.photoSpots(for: [place.item], lookup: lookup, failed: indexRead),
                             isOn: chosen.contains(place.id) && !locked, locked: locked || adding,
                             detail: on.map { Self.addTitle(day: $0, state: .already) }) {
            chosen.formSymmetricDifference([place.id])
        }
    }

    private func chip(_ title: String, symbol: String? = nil, on: Bool, disabled: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if on { Image(systemName: "checkmark").font(.caption.weight(.bold)).accessibilityHidden(true) }
                if let symbol, !on { Image(systemName: symbol).font(.caption.weight(.bold)).accessibilityHidden(true) }
                Text(title).font(JPFont.footnote.weight(.semibold))
            }
            .foregroundStyle(on ? WebTheme.accentText : WebTheme.foreground)
            .padding(.horizontal, JPSpace.s)
            .frame(minHeight: WebTheme.minTapTarget)
            .background(on ? WebTheme.accentFill : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Color.clear : WebTheme.line, lineWidth: JPStroke.hairline))
            // 見た目 44 のまま、当たりは枠で広げる（下の高さのシートの中は 46・札 #768）
            .webTappable(width: false)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? TripStyle.disabledOpacity : 1)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var newPlanRow: some View {
        Button {
            createdPlanId = nil
            showCreate = true
        } label: {
            HStack(spacing: JPSpace.s) {
                Image(systemName: "plus")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("新しい旅行プラン", "New trip"))
                        .font(JPFont.bodyEmphasis)
                    Text(best.map { VisitMonths.newPlanNote(month: $0.month) }
                         ?? Self.newPlanNote(startPlaces))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(WebTheme.accent)
            .frame(minHeight: TripStyle.pickRowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tripAdd.new")
    }

    // MARK: - 決める・入れる

    private func readIndex() async {
        guard let fetched = try? await environment.spots.fetchIndex() else {
            indexRead = !Task.isCancelled
            return
        }
        index = fetched
        guard picksPlaces else { return }
        lookup = await OffMain.run { TripPlanText.SpotLookup(fetched) }
    }

    /// 前の人の選びを残さない
    private func clearChoice() {
        chose = false
        planId = nil
        day = nil
        error = nil
    }

    private func chooseDefault() {
        guard !chose, plans.status == .loaded else { return }
        chose = true
        guard let plan = TripPlanEdit.defaultPlan(shownPlans, today: today) else { return }
        // 写真のいちばん多いころから外れたプランは先に選ばない（「新しい旅行プラン」をその月の週末で作る方を勧める）。
        // 旅の最中は別: いま居る旅に入れるのが先
        if let best, !TripPlanEdit.isOnTrip(plan, today: today), VisitMonths.isQuiet(planStart: plan.startDate, pick: best) { return }
        planId = plan.planId
        day = suggestedDay(plan)
    }

    private func suggestedDay(_ plan: TripPlan) -> Int? {
        let places: [DerivedSpot.Place] = []
        return TripPlanEdit.suggestedDay(in: plan, adding: chosenItems,
                                         coords: chosenPlaces.compactMap(\.coords).first, today: today) { item in
            TripDraft.place(for: item, index: index, places: places).coords
        }
    }

    /// 「新しい旅行プラン」で選んでおく出発日（写真のいちばん多い月の、明日以降で最初の土曜）
    private var newPlanStart: String? {
        guard let best else { return nil }
        guard let (y, m, d) = TakenDay.ymd(today) else { return nil }
        return VisitMonths.suggestedStart(month: best.month, today: (y, m, d))
    }

    private func canAdd(_ plan: TripPlan) -> Bool { state(plan) == .ready }

    private func state(_ plan: TripPlan) -> AddState { Self.addState(chosenItems, days: plan.days, day: day) }

    /// 選んだ日に新しく入る数（もう入っている場所は数えない）
    private func newCount(_ plan: TripPlan) -> Int {
        chosenItems.filter { item in !(day.map { TripPlanEdit.contains(item, in: plan.days, day: $0) } ?? false) }.count
    }

    /// 主ボタンの様子
    enum AddState: Equatable {
        case ready
        /// 場所を1つも選んでいない
        case nothing
        /// 選んだ場所が全部、選んでいる日にもう入っている（ほかの日へは入れられる）
        case already
        /// その日に入りきらない
        case full
    }

    nonisolated static func addState(_ items: [TripItem], days: [TripDay], day: Int?) -> AddState {
        if items.isEmpty { return .nothing }
        if let day, items.allSatisfy({ TripPlanEdit.contains($0, in: days, day: day) }) { return .already }
        return TripPlanEdit.adding(items, to: days, day: day) == nil ? .full : .ready
    }

    /// 🔴 **送る前に読み直し、いまのサーバーの日程に足す**（2026-11-10 確かめ役の指摘・札 #521）。
    /// 開いたときの日程に足して丸ごと送ると、その後に日程の画面が自動保存した直しを上書きして消していた
    private func add(to plan: TripPlan) {
        guard canAdd(plan), !adding else { return }
        let chosenDay = day, items = chosenItems, several = picksPlaces
        error = nil
        adding = true
        Task {
            defer { adding = false }
            let trips = environment.trips
            let fresh: [TripPlan]
            switch await Self.plansToAdd(to: plan.planId, center: .shared, list: { try await trips.list() },
                                         update: { try await trips.update(planId: $0, $1).plans }) {
            case .success(let plans): fresh = plans
            case .failure(let blocked):
                error = blocked.text
                return
            }
            guard let next = Self.daysAdding(items, to: plan.planId, day: chosenDay, shown: plan.days, in: fresh) else {
                // 開いている間に日程が変わり、選んだ日に入れられなくなった（日が消えた、ずれた、いっぱい）
                error = L("このプランの日程が変わりました。日を選び直してください。",
                          "This trip changed. Please choose a day again.")
                await plans.load(environment: environment)
                return
            }
            let dayNumber = (chosenDay ?? (next.count - 1)) + 1
            let current = fresh.first { $0.planId == plan.planId }
            let count = next.reduce(0) { $0 + $1.items.count } - (current?.itemCount ?? 0)
            var patch = TripPlanService.Patch()
            patch.days = next
            // 「日を足す」で帰着を越えるなら、帰着も1日延ばす（日程の画面の「日を追加」と同じ）
            if chosenDay == nil, let end = current?.endDate {
                let extended = TripPlanEdit.endAfterAddingDay(count: next.count, start: current?.startDate, end: end)
                if extended != end { patch.endDate = extended }
            }
            // 共有したプランは版を添える（添えないと、サーバーが日程の書き込みをいつも断る・`updateSharedTrip`）
            patch.rev = current?.share?.rev
            guard await plans.update(plan.planId, patch, environment: environment) else {
                error = plans.errorMessage ?? L("入れられませんでした。もう一度お試しください。", "Couldn't add it. Please try again.")
                plans.clearError()
                return
            }
            // 開いている日程の画面に知らせる（版をそろえる・`TripPlanChanges`）
            TripPlanChanges.shared.changed(plan.planId)
            let problem = await wish()
            let title = plan.displayTitle
            toasts.show(several ? L("「\(title)」の\(dayNumber)日目に\(count)か所を入れました",
                                    "Added \(Plural.count(count, "place")) to day \(dayNumber) of “\(title)”")
                        : L("「\(title)」の\(dayNumber)日目に入れました", "Added to day \(dayNumber) of “\(title)”"),
                        detail: problem)
            onDone?(nil)
            dismiss()
        }
    }

    /// 入れた場所は「行きたい」にも入れる（もう入っていれば何もしない）
    /// - Returns: 入らなかった理由。**日程に入れた知らせの2行目に出す**（別に出すと、すぐ後の知らせに替わって読めない）
    private func wish() async -> String? {
        guard let wishKey = target.wishKey, !wishlist.contains(wishKey) else { return nil }
        let outcome = await WishlistSync.set(wishKey, wanted: true, store: wishlist, service: environment.savedSpots)
        return WishlistSync.addProblemNotice(for: outcome)?.text
    }

    /// 足せないわけ（画面に出す文）
    struct Blocked: Error, Equatable { let text: String }

    /// 書いたあとの一覧の控え
    @MainActor
    private final class Written { var plans: [TripPlan] = [] }

    /// 足す相手の、いまのサーバーの一覧。このプランにまだ送れていない直しが残っていたら、先に送る。
    /// 送った回は、その返事の一覧を使う（書いた直後に読み直すと、古い姿が返って直しを消すことがある）
    @MainActor
    static func plansToAdd(to planId: String, center: TripPlanUnsentCenter,
                           list: @escaping @MainActor () async throws -> [TripPlan],
                           update: @escaping @MainActor (String, TripPlanService.Patch) async throws -> [TripPlan]) async
        -> Result<[TripPlan], Blocked> {
        let written = Written()
        let remote = TripPlanUnsentCenter.Remote(list: list, update: { written.plans = try await update($0, $1) })
        if let problem = await center.sendBeforeAdding(to: planId, remote: remote) { return .failure(Blocked(text: problem)) }
        if written.plans.contains(where: { $0.planId == planId }) { return .success(written.plans) }
        guard let fresh = try? await list() else { return .failure(Blocked(text: Labels.Common.checkConnection)) }
        return .success(fresh)
    }

    /// いまのサーバーの日程（`fresh`）に足した日程。プランが無い・入れられない日・その日に全部もう入っている・
    /// 選んだときに見えていた日程（`shown`）と日がずれているなら nil
    nonisolated static func daysAdding(_ items: [TripItem], to planId: String, day: Int?, shown: [TripDay], in fresh: [TripPlan]) -> [TripDay]? {
        guard let current = fresh.first(where: { $0.planId == planId }) else { return nil }
        if let day, !TripPlanEdit.isSameDay(day, shown: shown, now: current.days) { return nil }
        return TripPlanEdit.adding(items, to: current.days, day: day)
    }

    /// 主ボタンの字。「2日目に入れる」（nil は新しい日）。何か所かから選ぶときは数を添える（「3か所を2日目に入れる」）
    nonisolated static func addTitle(day: Int?, state: AddState = .ready, count: Int? = nil) -> String {
        switch state {
        case .nothing:
            return L("入れる場所を選んでください", "Choose places to add")
        case .full:
            return L("1日に入れられるのは\(TripPlanService.itemsPerDayMax)か所までです",
                     "Up to \(Plural.count(TripPlanService.itemsPerDayMax, "place")) per day")
        case .already:
            let number = (day ?? 0) + 1
            return L("\(number)日目に入っています", "Already on day \(number)")
        case .ready:
            switch (day, count) {
            case (nil, nil): return L("新しい日に入れる", "Add as a new day")
            case (nil, let count?): return L("\(count)か所を新しい日に入れる", "Add \(Plural.count(count, "place")) to a new day")
            case (let day?, nil): return L("\(day + 1)日目に入れる", "Add to day \(day + 1)")
            case (let day?, let count?):
                return L("\(count)か所を\(day + 1)日目に入れる", "Add \(Plural.count(count, "place")) to day \(day + 1)")
            }
        }
    }

    /// 「新しい旅行プラン」の下の1行
    nonisolated static func newPlanNote(_ places: [TripDraft.Place]) -> String {
        guard places.count > 1 else {
            let name = places.first?.name ?? ""
            return L("\(name)から作る", "Start with \(name)")
        }
        // 選んでおけるのは作る流れの上限まで（`WishlistTripStart.initial`）。渡す数を言う
        let count = min(places.count, TripPicker.pickMax)
        return L("\(count)か所から作る", "Start with \(Plural.count(count, "place"))")
    }
}

/// 頁の「旅行プランに入れる」を押したときに開くシート（撮影スポット・撮影地・写真の詳細で同じ形）
extension View {
    func tripAddSheet(_ target: Binding<TripAddTarget?>) -> some View {
        sheet(item: target) { t in
            NavigationStack {
                TripAddSheet(target: t)
            }
            .jpSheetDetents([.medium, .large])
        }
    }
}

struct TripAddTarget: Identifiable {
    let places: [TripDraft.Place]
    /// はじめから選んでおく場所
    let picked: Set<String>
    /// 入れたら「行きたい」にも足す鍵（撮影スポットは `SPOT-<slug>`・撮影地は slug）。行きたい場所の一覧からは nil
    let wishKey: String?
    /// みんなの写真がいちばん多いころ（写真の詳細から開いたときだけ・`VisitMonths`・2026-12-14 板 頁23 案1）。
    /// あれば、頭に1行添え、時期の外れたプランに添え書きし、「新しい旅行プラン」はその月の週末を選んだ形で開く
    let best: VisitMonths.Pick?
    /// 行きたい場所の一覧から開いた
    let fromWishlist: Bool
    var id: [String] { places.map(\.id) }

    /// 場所のページと写真の詳細から、その1か所
    init(place: TripDraft.Place, wishKey: String, best: VisitMonths.Pick? = nil) {
        places = [place]
        picked = [place.id]
        self.wishKey = wishKey
        self.best = best
        fromWishlist = false
    }

    /// 行きたい場所の一覧から。`all` は、選ばずに押して行きたい場所の全部が並ぶ回（1か所でなければ、選んでから入れる）
    init(wishes places: [TripDraft.Place], all: Bool) {
        self.places = places
        picked = all && places.count > 1 ? [] : Set(places.map(\.id))
        wishKey = nil
        best = nil
        fromWishlist = true
    }
}

extension TripAddSheet {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TripAddSheet
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("content", D.type { (v: V) in v.content }),
            ("planRow", D.type { (v: V, a: TripPlan) in v.planRow(a) }),
            ("dayChips", D.type { (v: V, a: TripPlan) in v.dayChips(a) }),
            ("placeRows", D.type { (v: V) in v.placeRows }),
            ("placeRow", D.type { (v: V, a: TripDraft.Place) in v.placeRow(a) }),
            ("chip", D.type { (v: V, a: String, b: Bool, c: Bool, d: @escaping () -> Void) in v.chip(a, on: b, disabled: c, action: d) }),
            ("newPlanRow", D.type { (v: V) in v.newPlanRow }),
        ]
    }
}
