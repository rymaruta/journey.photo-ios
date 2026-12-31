import SwiftUI

/// 行きたい場所の一覧（マイページと、マップの下のシート）の「旅行プランに入れる」（2026-12-30 owner 承認）。
///
/// - まだ終わっていないプランがある人: そのプランに入れるか、新しく作るかを選ぶ（`TripAddSheet`。場所のページと同じ画面）
/// - 無い人: 1回で作る流れの日付の段（2026-12-11 owner 承認・札 #875 の3 のまま）
/// - 作ったら、呼び手がそのプランの日程の画面を開く。今あるプランに入れたときは一覧に残る
enum WishlistTripStep: Equatable {
    case idle
    /// 押した（選んだ場所。空なら行きたい場所の全部）
    case asked([TripDraft.Place])
    /// プランがあるかを確かめている（ボタンは回る印を出して押せなくする）
    case working
}

/// 見えない部品。押す所のある画面の裏に置く（`TripSignInGate` と同じ置き方）
struct WishlistTripEntry: View {

    @Binding var step: WishlistTripStep
    @ObservedObject var plans: TripPlansModel
    /// 今あるプランに入れた（nil）、または新しく作った（そのプランの鍵）。画面が閉じ切ってから呼ぶ
    let onDone: (String?) -> Void

    private enum Outcome { case added, created(String) }

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore
    @State private var wanted: [TripDraft.Place] = []
    @State private var asksToSignIn = false
    @State private var creating = false
    @State private var target: TripAddTarget?
    @State private var outcome: Outcome?

    var body: some View {
        TripSignInGate(isRequested: $asksToSignIn) { step = .working }
            .onChange(of: step) { _, now in
                guard case .asked(let places) = now else { return }
                wanted = places
                step = .idle
                asksToSignIn = true
            }
            // 開いている間に人が替わったら閉じる（前の人の行きたい場所を並べたままにしない）
            .onChange(of: auth.userId) { old, _ in
                if old != nil { target = nil }
            }
            // 画面を離れたら止まる（離れた先の画面の上に開かない）
            .task(id: step == .working) { await settle() }
            .fullScreenCover(isPresented: $creating, onDismiss: finish) {
                WishlistTripCreateCover(places: wanted, plans: plans) { planId in
                    outcome = .created(planId)
                    creating = false
                }
            }
            .sheet(item: $target, onDismiss: finish) { target in
                NavigationStack {
                    TripAddSheet(target: target, plans: plans) { planId in
                        outcome = planId.map(Outcome.created) ?? .added
                    }
                }
                // 半分の高さだと「入れる場所」が下に隠れるので、初めから大きく開く
                .jpSheetDetents([.large])
            }
    }

    private func finish() {
        guard let outcome else { return }
        self.outcome = nil
        switch outcome {
        case .added: onDone(nil)
        case .created(let planId): onDone(planId)
        }
    }

    /// プランがあるかを確かめて、開く画面を決める
    private func settle() async {
        guard step == .working else { return }
        defer { step = .idle }
        let memory = TripPlanMemory.shared, revision = TripPlanChanges.shared.revision
        plans.use(owner: auth.userId)
        memory.use(auth.userId)
        // 1つも無いと少し前に読めていれば、聞き直さずに日付の段へ
        if !memory.knowsNone(revision: revision) {
            let isCurrent = plans.status == .loaded && plans.plans == memory.plans && memory.isFresh(revision: revision)
            if !isCurrent { await plans.load(environment: environment) }
            guard !Task.isCancelled else { return }
            let open = TripPlanEdit.openPlans(plans.plans, removed: TripPlanRemovalQueue.shared.removedIds,
                                              today: TripPlanText.ymd(pickedIn: .current, Date()))
            // 読めなかった回も選ぶ画面へ（「読み込めませんでした」と「もう一度」が出る）
            if plans.status != .loaded || WishlistTripStart.way(openPlans: open) == .choose {
                let places = wanted.isEmpty
                    ? await WishlistTripStart.load(environment: environment, wishlist: wishlist, hidden: hidden) : wanted
                guard !Task.isCancelled else { return }
                if !places.isEmpty {
                    target = TripAddTarget(wishes: places, all: wanted.isEmpty)
                    return
                }
            }
        }
        creating = true
    }
}

extension WishlistTripStart {
    /// 行きたい場所の全部を、索引と公開の写真から引く（どちらもサービスが控えを持つ。作る流れの①と同じ読み方）
    @MainActor
    static func load(environment: AppEnvironment, wishlist: WishlistStore, hidden: ModerationStore) async -> [TripDraft.Place] {
        // 前回の索引に無い「行きたい」があれば、続けている通信を待つ（黙ってプランから落とさない）
        let wanted = wishlist.spotIds
        let index = (try? await environment.spots.fetchIndex(ifPrevious: { $0.covers(wishlist: wanted) })) ?? []
        let photos = (try? await environment.gallery.fetchPhotos()) ?? []
        // 撮影地の行は公開の写真を全部なめるので、主スレッドの外で作る（2026-12-14 軽量化・札 #899）
        let snapshot = hidden.snapshot
        return await OffMain.run {
            places(wishlistKeys: wanted, places: DerivedSpot.allMergedBySlug(in: snapshot.visible(photos)), index: index)
        }
    }
}

/// 新しく作る（日付の段から）。場所を渡さなければ、行きたい場所を全部選んだ状態で始める。
/// 選べる数は作る流れの上限（`TripPicker.pickMax`）まで。外したい場所は日付の段から戻って外せる
struct WishlistTripCreateCover: View {

    let places: [TripDraft.Place]
    @ObservedObject var plans: TripPlansModel
    let onSaved: (String) -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore
    /// 行きたい場所の全部。読み終えるまで nil（その間は骨組み）
    @State private var loaded: [TripDraft.Place]?

    var body: some View {
        if let ready = places.isEmpty ? loaded : places {
            // 場所が1つも引けなかった（索引も写真も読めない）ときは、作る流れの①（行き先を選ぶ）から始まる
            let start = WishlistTripStart.initial(ready)
            TripCreateView(plans: plans, initial: start.places, startAtDates: true, notice: start.notice, onSaved: onSaved)
        } else {
            NavigationStack {
                JPLoadingState(kind: .rows)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.l)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .webScreen()
                    .navigationTitle(L("旅行プランを作る", "New trip"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    }
            }
            .task {
                let all = await WishlistTripStart.load(environment: environment, wishlist: wishlist, hidden: hidden)
                if !Task.isCancelled { loaded = all }
            }
        }
    }
}

extension View {
    /// 行きたい場所を旅行プランに入れる流れを置き、新しく作ったらそのプランの日程の画面を積む（マイページ）。
    /// 積むのは作る画面が閉じ切ってから（閉じている途中に積むと捨てられる・`TripPlansView` と同じ）
    func wishlistTripAdd(step: Binding<WishlistTripStep>) -> some View {
        modifier(WishlistTripAddModifier(step: step))
    }
}

private struct WishlistTripAddModifier: ViewModifier {
    @Binding var step: WishlistTripStep

    @StateObject private var plans = TripPlansModel()
    @State private var openedPlanId: String?

    func body(content: Content) -> some View {
        content
            .background { WishlistTripEntry(step: $step, plans: plans) { openedPlanId = $0 } }
            .navigationDestination(item: $openedPlanId) { planId in
                TripPlanDetailView(planId: planId, model: plans)
            }
    }
}
