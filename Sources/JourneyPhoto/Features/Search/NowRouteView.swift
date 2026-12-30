import SwiftUI
import UIKit

/// 「いまから回る」（近くの観光スポットの一覧の頭から）。現在地から日の入りまでに回れる所を、着く時刻つきで順番に並べる。
///
/// - 選び方と時刻と言葉は `NowRoute`（端末の中だけ。AI は使わない）
/// - 初めはまっすぐの距離の目安で並べ、決まった区間だけ Apple のマップに順に聞いて書き換える（`TravelEstimator`。
///   「旅のいま」と同じ控え）。書き換わっても行の高さは変わらない
/// - 送る座標は観光スポットの分だけ。**現在地はどこへも送らない**（1か所目への移動はまっすぐの距離の目安のまま）
/// - 「これで行く」で1日の旅行プランを保存し、「旅のいま」を開く。保存できなければ、選んだ物を残してわけを出す
/// - 今日はもう回れない時刻なら、明日の順番を見せて「行きたい場所」に入れる（旅行プランは作らない）
struct NowRouteView: View {

    let here: Photo.Coords
    let spots: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var connectivity: Connectivity
    @ToastSender private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var travel = TravelEstimator.shared
    @StateObject private var plans = TripPlansModel()

    @State private var route: NowRoute.Route?
    /// 選び終えたか（終えるまでは骨組み。「見つかりません」を先に出さない）
    @State private var built = false
    @State private var now = Date()
    /// 写真を重ねた観光スポット（索引の行は写真を持たない）
    @State private var detailed: [String: OfficialSpot] = [:]
    /// 保存できなかったわけ（ボタンの上に出す）
    @State private var failure: String?
    /// この画面で保存したプラン（戻ってきて同じ順番のまま押したら、もう1つ作らずに開く）
    @State private var saved: Saved?
    /// 保存したプランがまだあるかを確かめている
    @State private var checking = false
    /// 「行きたい場所」に入れている数。入れ終わるまで、ボタンの字の数を変えない
    @State private var wishing: Int?
    @State private var openedPlanId: String?
    @State private var signInOpen: SignInRequest?

    private struct Saved: Equatable {
        let planId: String
        let ymd: String
        let spotIds: [String]
        let userId: String
    }

    private var minute: Int { TripTimes.minuteOfDay(now, zone: .current) ?? TripTimes.defaultStart }
    private var isOffline: Bool { connectivity.isOffline }

    var body: some View {
        Group {
            if let route {
                content(route)
            } else if built {
                ScrollView { empty }
            } else {
                JPLoadingState(kind: .places)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.l)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .webScreen()
        .navigationTitle(NowRoute.entryTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 題は中身の頭に大きく出す（一覧と同じ。戻るの字と読み上げには `navigationTitle` を使う）
            ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) }
        }
        .task { await buildIfNeeded() }
        // 今の時刻と着く時刻を1分ごとに直す（画面を離れたら止まる）
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled else { return }
                _ = await refresh()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { _ = await refresh() } }
        }
        // ログインできたら、押し直させずに続き（保存して「旅のいま」を開く）へ進む
        .sheet(item: $signInOpen, onDismiss: {
            if auth.userId != nil { Task { await go() } }
        }) { request in
            SignInSheet(reason: request.reason, entry: request.entry)
        }
        .navigationDestination(item: $openedPlanId) { planId in
            TripNowOpenView(planId: planId)
        }
    }

    // MARK: - 中身

    private func content(_ route: NowRoute.Route) -> some View {
        let legs = TripNow.legs(NowRoute.stops(route))
        let rows = NowRoute.rows(route, start: start(route), legs: legs,
                                 estimates: { travel.estimates(for: $0) }, settled: { travel.isSettled($0) })
        return ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                header(route)
                NowRouteTimeline(rows: rows, detailed: detailed, spots: spots, photos: photos, photosKnown: photosKnown,
                                 onSwap: replaceStop)
                footer(fromMaps: legs.contains { !travel.estimates(for: $0).isEmpty })
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.s)
            .padding(.bottom, JPSpace.xl)
        }
        .safeAreaInset(edge: .bottom) { goBar(route) }
        .task(id: route.stops.map(\.spotId)) { await loadDetails(route.stops) }
        .task(id: legs.map(\.key).joined(separator: ";") + (isOffline ? "#offline" : "")) {
            // 続けて替えている間は聞かない（短い間に多く聞くと Apple に断られる）
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, !isOffline else { return }
            travel.request(legs)
        }
    }

    /// 出発の時刻。今日と今夜は今、朝から始める日は決めた時刻
    private func start(_ route: NowRoute.Route) -> Int { route.when.followsNow ? minute : route.start }

    private func header(_ route: NowRoute.Route) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            JPEyebrowLine(NowRoute.eyebrow(route, now: minute, date: now))
            Text(NowRoute.title(route))
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(NowRoute.subline(route, now: minute))
                .font(JPFont.footnote.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("nowRoute.header")
    }

    private func footer(fromMaps: Bool) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            Text(NowRoute.hoursNote)
            Text(TripNow.estimateNote)
            if fromMaps { Text(TripTravel.sourceNote) }
        }
        .font(JPFont.caption)
        .foregroundStyle(WebTheme.text3)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func goBar(_ route: NowRoute.Route) -> some View {
        let busy = plans.busy != nil
        let waiting = busy || checking || wishing != nil || auth.isResolving
        return VStack(spacing: JPSpace.xs) {
            if let failure {
                JPStateBand(kind: isOffline ? .offline : .partial, title: L("保存できませんでした", "Couldn't save"), message: failure)
            }
            Button { Task { await tapped(route) } } label: {
                Text(busy ? L("保存しています…", "Saving…") : NowRoute.goLabel(route.when, toWish: wishing ?? unwished(route).count))
                    .jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            // 起動直後の、ログインしているか確かめている間は待つ（押しても何も起きない時間を作らない）
            .disabled(waiting)
            .opacity(waiting ? 0.6 : 1)
            .accessibilityIdentifier("nowRoute.go")
        }
        .jpBottomBar()
        .keepsToastsAbove()
    }

    private var empty: some View {
        EmptyState(icon: "mappin", title: L("いまから行ける観光スポットが見つかりませんでした", "No spots to visit right now"),
                   message: L("近くの一覧から、行きたい所を選べます。", "You can pick one from the nearby list."),
                   actionTitle: NowRoute.backLabel, actionIdentifier: "nowRoute.back") { dismiss() }
    }

    // MARK: - 選ぶ、替える

    private func buildIfNeeded() async {
        guard route == nil else { return }
        await build()
    }

    /// 台帳は数千件あるので、主スレッドの外で選ぶ
    private func build() async {
        let wished = Set(wishlist.spotIds.compactMap(SavedSpotKey.slug(fromOfficial:)))
        let input = NowRoute.input(here: here, at: Date(), zone: .current, wished: wished)
        let rows = spots
        let next = await OffMain.run { NowRoute.make(rows, input: input) }
        guard !Task.isCancelled else { return }
        now = Date()
        route = next
        built = true
    }

    /// 時刻を今に直す。間に合わなくなった、日付が変わったときは、いまの時刻で選び直して知らせる（選び直したら true）
    private func refresh() async -> Bool {
        now = Date()
        guard plans.busy == nil, let route,
              route.isStale(today: TripPlanText.ymd(pickedIn: .current, now), now: minute) else { return false }
        await build()
        toasts.show(L("時間がたったので、いまの時刻で選び直しました", "Updated for the current time"), kind: .info)
        return true
    }

    private func replaceStop(_ index: Int) {
        guard var next = route, next.swap(at: index, now: start(next)) else {
            toasts.show(NowRoute.noSwap, kind: .info)
            return
        }
        failure = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { route = next }
        UIAccessibility.post(notification: .announcement,
                             argument: L("\(next.stops[index].name)に替えました", "Changed to \(next.stops[index].name)"))
    }

    private func loadDetails(_ stops: [OfficialSpot]) async {
        let needs = stops.filter { detailed[$0.spotId] == nil }
        guard !needs.isEmpty else { return }
        let merged = await environment.spots.withDetails(needs, for: needs)
        guard !Task.isCancelled else { return }
        // 読めなかった行（索引のまま）は覚えない。次に読めたら写真が出る
        for spot in merged where !spot.isIndexOnly { detailed[spot.spotId] = spot }
    }

    // MARK: - 行きたい場所に入れる

    /// まだ「行きたい場所」に入っていない所の鍵
    private func unwished(_ route: NowRoute.Route) -> [String] {
        route.stops.map { SavedSpotKey.official($0.slug) }.filter { !wishlist.contains($0) }
    }

    private func tapped(_ route: NowRoute.Route) async {
        guard route.when == .tomorrow else { return await go() }
        let keys = unwished(route)
        guard !keys.isEmpty else { return dismiss() }
        guard wishing == nil else { return }
        wishing = keys.count
        failure = nil
        defer { wishing = nil }
        let batch = await WishlistSync.addAll(keys, store: wishlist, service: environment.savedSpots)
        failure = WishlistSync.failureText(batch)
        if failure == nil { toasts.show(ScreenshotPlacesText.added(count: batch.added.count)) }
    }

    // MARK: - これで行く

    /// 保存したプランが残っているか。読めなければ「ある」と読む（開いた先に「もう一度」がある）
    private func stillExists(_ planId: String) async -> Bool {
        checking = true
        defer { checking = false }
        await plans.load(environment: environment)
        return plans.status != .loaded || plans.plan(planId) != nil
    }

    private func go() async {
        // 選び直したら、見てもらってから保存する
        if await refresh() { return }
        guard let route, plans.busy == nil, !checking else { return }
        if let request = SignInPrompt.request(AskEntry.planSignIn, signUpReason: AskEntry.planSignUp,
                                              userId: auth.userId, isResolving: auth.isResolving) {
            signInOpen = SignInPrompt.signUpRequest(from: request)
            return
        }
        guard let userId = auth.userId else { return }
        let ids = route.stops.map(\.spotId)
        if let saved, saved.spotIds == ids, saved.ymd == route.ymd, saved.userId == userId {
            if await stillExists(saved.planId) {
                openedPlanId = saved.planId
                return
            }
            // 「旅のいま」の先で消していた: もう一度作る
            self.saved = nil
        }
        failure = nil
        // 「旅のいま」の出発の時刻は、1か所目に着く時刻
        let first = NowRoute.firstArrival(start: start(route), here: route.here, first: route.stops.first?.coords)
        let title = TripPlanService.titleToSend(NowRoute.planTitle(route))
        let made = await plans.create(title: title, days: NowRoute.planDays(route), startDate: route.ymd, endDate: route.ymd,
                                      environment: environment)
        guard auth.userId == userId else { return }
        guard let made else {
            failure = isOffline
                ? L("選んだ場所はこのまま残っています。電波の届く所で、もう一度押してください",
                    "Your places are still here. Try again where you have a signal.")
                : plans.errorMessage ?? L("選んだ場所はこのまま残っています。もう一度押してください",
                                          "Your places are still here. Please try again.")
            return
        }
        TripStartStore.shared.set(first, planId: made.planId, ymd: route.ymd, day: 0)
        TripPlanChanges.shared.changed(made.planId)
        saved = Saved(planId: made.planId, ymd: route.ymd, spotIds: ids, userId: userId)
        openedPlanId = made.planId
    }
}
