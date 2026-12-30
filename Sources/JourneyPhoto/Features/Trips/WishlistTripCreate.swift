import SwiftUI

/// 行きたい場所を**全部選んだ状態で**、旅行プランを作る流れを日付の段から開く（2026-12-11 owner 承認・札 #875 の3）。
///
/// 入口は行きたい場所の一覧（マイページと、マップの下のシート）。押す回数は1回。
/// 選べる数は作る流れの上限（`TripPicker.pickMax`）まで。外したい場所は日付の段から戻って外せる（作る流れのまま）。
/// 保存したら、呼び手がそのプランの日程の画面を積む（`wishlistTripCreate`）
struct WishlistTripCreateCover: View {

    @ObservedObject var plans: TripPlansModel
    let onSaved: (String) -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore
    /// 選んでおく場所。読み終えるまで nil（その間は骨組み）
    @State private var initial: [TripDraft.Place]?
    /// 上限より多いときの1行（`WishlistTripStart.overflowNotice`）
    @State private var notice: String?

    var body: some View {
        if let initial {
            // 場所が1つも引けなかった（索引も写真も読めない）ときは、作る流れの①（行き先を選ぶ）から始まる
            TripCreateView(plans: plans, initial: initial, startAtDates: true, notice: notice, onSaved: onSaved)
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
            .task { await load() }
        }
    }

    /// 索引と公開の写真を読む（どちらもサービスが控えを持つ。作る流れの①と同じ読み方）
    private func load() async {
        // 前回の索引に無い「行きたい」があれば、続けている通信を待つ（黙ってプランから落とさない）
        let wanted = wishlist.spotIds
        let index = (try? await environment.spots.fetchIndex(ifPrevious: { $0.covers(wishlist: wanted) })) ?? []
        let photos = (try? await environment.gallery.fetchPhotos()) ?? []
        guard !Task.isCancelled else { return }
        // 撮影地の行は公開の写真を全部なめるので、主スレッドの外で作る（2026-12-14 軽量化・札 #899）。
        // 作っている間は今どおり読み込み中の骨組み
        let snapshot = hidden.snapshot
        let places = await OffMain.run { DerivedSpot.allMergedBySlug(in: snapshot.visible(photos)) }
        notice = WishlistTripStart.overflowNotice(
            total: WishlistTripStart.count(wishlistKeys: wishlist.spotIds, places: places, index: index))
        initial = WishlistTripStart.places(wishlistKeys: wishlist.spotIds, places: places, index: index)
    }
}

extension View {
    /// 行きたい場所から旅行プランを作る流れを全画面で出し、保存したらそのプランの日程の画面を積む。
    /// 積むのは全画面が閉じ切ってから（閉じている途中に積むと捨てられる・`TripPlansView` と同じ）
    func wishlistTripCreate(isPresented: Binding<Bool>) -> some View {
        modifier(WishlistTripCreateModifier(isPresented: isPresented))
    }
}

private struct WishlistTripCreateModifier: ViewModifier {
    @Binding var isPresented: Bool

    @StateObject private var plans = TripPlansModel()
    @State private var pendingPlanId: String?
    @State private var openedPlanId: String?

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isPresented, onDismiss: {
                guard let planId = pendingPlanId else { return }
                pendingPlanId = nil
                openedPlanId = planId
            }) {
                WishlistTripCreateCover(plans: plans) { planId in
                    pendingPlanId = planId
                    isPresented = false
                }
            }
            .navigationDestination(item: $openedPlanId) { planId in
                TripPlanDetailView(planId: planId, model: plans)
            }
    }
}
