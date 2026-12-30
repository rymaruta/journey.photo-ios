import SwiftUI

/// 「旅のいま」の1日ぶんの材料（プランからでも、圏外で端末に保存した中身からでも同じ形にする）
struct TripNowDay: Equatable {
    let planId: String
    let title: String
    /// 1から
    let dayNumber: Int
    /// 0から（出発の時刻を覚える鍵・`TripStartStore`）
    let dayIndex: Int
    /// 今日の日付（`YYYY-MM-DD`）
    let ymd: String
    let stops: [TripNow.Stop]
    /// 今日の光の時刻（夜・夕方の場所で待つ先・日程の画面と同じ計算）。端末に保存した中身は時間帯の案内を持たないので nil
    var light: TripTimes.Light? = nil
    /// 今日の観光スポットの台帳の行と、撮影地（鍵は `TripNow.Stop.key`・「いま」の札の案内に使う）。
    /// 端末に保存した中身から作った日は空（`OfflineTripManifest` の作例で出す）
    var spots: [String: OfficialSpot] = [:]
    var places: [String: DerivedSpot.Place] = [:]
    /// 撮影地の写真を聞き終えたか（読めなかった回も true）
    var placesSettled = true
    /// 明日の1か所目（全部着いたあとの一行）
    let tomorrowFirst: String?
    /// 明日の出発の時刻（分）
    let tomorrowStart: Int

    /// 進み具合（着いた、飛ばした）をそのまま使える日か。同じプラン、同じ日、同じ場所の並び。
    /// **場所は鍵だけで比べる**——名前、座標、滞在の目安は、材料が後から届くと変わる（進み具合の鍵も場所の鍵だけから作る）
    func sharesProgress(with other: TripNowDay) -> Bool {
        planId == other.planId && ymd == other.ymd && stops.map(\.key) == other.stops.map(\.key)
    }

    /// プランから作る。今日がプランの日に入っていなければ nil
    @MainActor
    static func make(plan: TripPlan, index: [OfficialSpot], places: [DerivedSpot.Place], placesSettled: Bool = true,
                     now: Date = Date()) -> TripNowDay? {
        guard let di = TripPlanText.todayIndex(days: plan.days, start: plan.startDate, end: plan.endDate, now: now, in: .current),
              plan.days.indices.contains(di) else { return nil }
        let lookup = TripPlanText.SpotLookup(index)
        let spots = plan.days[di].items.compactMap { lookup.spot(for: $0) }
        let stops = plan.days[di].items.map { item -> TripNow.Stop in
            let place = TripDraft.place(for: item, index: index, places: places)
            let spot = lookup.spot(for: item)
            return TripNow.Stop(key: SavedSpotsTrip.itemKey(item), name: place.name, coords: place.coords,
                                stay: TripTimes.stayMinutes(for: spot), times: spot?.timeKeys ?? [],
                                country: spot.map(TripTravel.country(of:)), note: item.note)
        }
        var spotRows: [String: OfficialSpot] = [:]
        var placeRows: [String: DerivedSpot.Place] = [:]
        for item in plan.days[di].items {
            let key = SavedSpotsTrip.itemKey(item)
            if let spot = lookup.spot(for: item) { spotRows[key] = spot }
            if case .location(let slug, _) = item { placeRows[key] = places.first { $0.slug == slug } }
        }
        let next = di + 1
        let tomorrow = plan.days.indices.contains(next) ? plan.days[next].items.first : nil
        let tomorrowYMD = plan.days.indices.contains(next)
            ? TripPlanText.dayDate(index: next, day: plan.days[next], start: plan.startDate, end: plan.endDate) : nil
        let ymd = TripPlanText.dayDate(index: di, day: plan.days[di], start: plan.startDate, end: plan.endDate)
            ?? TripPlanText.ymd(pickedIn: .current, now)
        return TripNowDay(planId: plan.planId, title: plan.displayTitle, dayNumber: di + 1, dayIndex: di, ymd: ymd,
                          stops: stops, light: TripTimes.light(TripDraft.sun(ymd: ymd, spots: spots)),
                          spots: spotRows, places: placeRows, placesSettled: placesSettled,
                          tomorrowFirst: tomorrow.map { TripDraft.place(for: $0, index: index, places: places).name },
                          tomorrowStart: TripStartStore.shared.minutes(planId: plan.planId, ymd: tomorrowYMD, day: next))
    }

    /// 圏外で、端末に保存した中身から作る（板 72c と同じ中身）。今日の日が無ければ nil
    @MainActor
    static func make(manifest: OfflineTripManifest, now: Date = Date()) -> TripNowDay? {
        let today = TripPlanText.ymd(pickedIn: .current, now)
        guard let at = manifest.days.firstIndex(where: { $0.date == today }) else { return nil }
        let day = manifest.days[at]
        // 端末に保存した中身には、場所の無い日が入っていない。日の番号が続いているときだけ「明日」にする
        // （前は明日が空の日だと、明後日の場所を「明日」と案内していた・2026-12-25）
        let next = manifest.days.dropFirst(at + 1).first.flatMap { $0.number == day.number + 1 ? $0 : nil }
        return TripNowDay(planId: manifest.planId, title: TripPlan.displayTitle(manifest.title),
                          dayNumber: day.number, dayIndex: day.number - 1, ymd: today,
                          stops: day.stops.map { TripNow.Stop(key: $0.key, name: $0.name, coords: $0.coords, note: $0.note) },
                          tomorrowFirst: next?.stops.first?.name,
                          tomorrowStart: TripStartStore.shared.minutes(planId: manifest.planId, ymd: next?.date, day: day.number))
    }

    /// 何から組むか
    enum Source: Equatable { case plan, saved, nothing }

    /// 2026-12-21 判断: 圏外と判定されていなくても、**読み込みに失敗したら端末に保存した中身で組む**（弱い電波で
    /// 「読み込めませんでした」だけになっていた）。プランは読めて観光スポットの索引だけ読めなかったときも、
    /// 名前も時刻も出せない画面より保存した中身を出す
    /// - `hasSaved`: 端末に保存した中身に今日の日がある
    static func source(hasPlan: Bool, indexTried: Bool, hasIndex: Bool, hasSaved: Bool, offline: Bool,
                       failed: Bool) -> Source {
        if hasPlan, indexTried, hasIndex || !hasSaved { return .plan }
        if hasSaved, offline || failed || (hasPlan && indexTried) { return .saved }
        return .nothing
    }
}

/// プランが見つからないとき（ほかの端末で削除した、仲間から抜けた）。戻るだけにせず、旅行プランの一覧へ行けるようにする
struct TripPlanMissing: View {
    @State private var showPlans = false

    var body: some View {
        EmptyState(icon: JPStateIcon.failed, title: L("プランが見つかりません", "Trip not found"),
                   message: L("削除されたか、見られなくなったプランです。", "This trip was deleted or is no longer available."),
                   actionTitle: OfflineSavedView.openPlansTitle, actionIdentifier: "tripPlan.missing.openPlans") {
            showPlans = true
        }
        .navigationDestination(isPresented: $showPlans) { TripPlansView() }
    }
}

/// ホームの「旅の途中」の札から開く（2026-12-14・頁23の案3）。プランを読んでから「旅のいま」を出す。
/// **圏外か、読み込めなかったときは、端末に保存した旅があればそれで組む**（`TripNowDay.source`）。
/// 今日がプランの日でなければ、今までどおり日程を開く
struct TripNowOpenView: View {
    let planId: String
    @StateObject private var model = TripPlansModel()
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var offline: OfflineTripStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var hidden: ModerationStore
    @State private var index: [OfficialSpot] = []
    @State private var places: [DerivedSpot.Place] = []
    /// 索引を聞き終えたか（成否を問わない）。聞き終えるまでは骨組みを出す（`sp_…` を名前として見せない）
    @State private var indexTried = false
    /// 撮影地の写真を聞き終えたか（成否を問わない。今日の日程に撮影地が無い日は聞かずに true）
    @State private var placesTried = false
    @State private var day: TripNowDay?
    /// 今日がプランの日に入っていない（日付を変えた・日付の無いプラン・旅が終わった）: 今までどおりの日程を出す。
    /// 一度出したら替えない（日程を直している途中で画面を入れ替えない）
    @State private var opensPlan = false

    private var manifest: OfflineTripManifest? { offline.manifest(planId) }

    var body: some View {
        Group {
            if let day {
                TripNowView(day: day, index: index, manifest: manifest, refresh: { refresh() })
            } else if opensPlan {
                TripPlanOpenView(planId: planId, opensToday: true)
            } else if model.status == .failed {
                ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection) {
                    Task { await load() }
                }
            } else if model.status == .loaded, model.plan(planId) == nil {
                TripPlanMissing()
            } else {
                JPLoadingState(kind: .rows).padding(.horizontal, JPSpace.gutter)
            }
        }
        .webScreen()
        .task { await load() }
        .onChange(of: model.plans) { _, _ in rebuild() }
        // 電波が戻ったらプランで組み直す
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline { Task { await load() } }
        }
    }

    private func load() async {
        // 圏外で保存した旅があれば、まずそれで出す
        rebuild()
        // 索引とプランを同時に聞く（日程の画面の `loadSources` と同じ形）
        async let indexCall = try? await environment.spots.fetchIndex()
        await model.load(environment: environment)
        // 読めなかったら、索引を待たずに保存した中身で出す
        rebuild()
        let fetchedIndex = await indexCall
        if let fetchedIndex { index = fetchedIndex }
        indexTried = true
        rebuild()
        guard let plan = model.plan(planId) else { return }
        // 時刻帯が複数ある国の日の入りは詳細にだけ載る（日程の画面と同じ光の時刻にするため、今日の分だけ重ねる）
        let lookup = TripPlanText.SpotLookup(index)
        let needs = SpotDetailNeeds.indexOnly(todayItems(plan).compactMap { lookup.spot(for: $0) })
        if !needs.isEmpty {
            index = await environment.spots.withDetails(index, for: needs)
            rebuild()
        }
        // 撮影地（`location`）が今日の日程にあるときだけ、名前と座標のために写真の一覧を読む（重いので、要らない日は読まない）
        let hasPlaces = todayItems(plan).contains { if case .location = $0 { return true } else { return false } }
        if hasPlaces {
            let photos = try? await environment.gallery.fetchPhotos()
            if let photos { places = await Self.buildPlaces(photos, dropped: hidden.snapshot) }
        }
        guard !Task.isCancelled else { return }
        placesTried = true
        rebuild()
    }

    /// 撮影地の行（主スレッドの外・`TripPlanDetailView.buildPlaces` と同じ）
    nonisolated private static func buildPlaces(_ photos: [Photo], dropped: ModerationSnapshot) async -> [DerivedSpot.Place] {
        await OffMain.run { DerivedSpot.allMergedBySlug(in: dropped.visible(photos)) }
    }

    /// 画面に名前を出す場所（今日の場所と、明日の1か所目）
    private func todayItems(_ plan: TripPlan) -> [TripItem] {
        guard let di = TripPlanText.todayIndex(days: plan.days, start: plan.startDate, end: plan.endDate,
                                               now: Date(), in: .current),
              plan.days.indices.contains(di) else { return [] }
        return plan.days[di].items + (plan.days.indices.contains(di + 1) ? Array(plan.days[di + 1].items.prefix(1)) : [])
    }

    /// 材料か日付が変わったときだけ組み直す（描くたびに引かない）
    private func rebuild(now: Date = Date()) {
        guard !opensPlan else { return }
        let plan = model.plan(planId)
        let saved = manifest.flatMap { TripNowDay.make(manifest: $0, now: now) }
        switch TripNowDay.source(hasPlan: plan != nil, indexTried: indexTried, hasIndex: !index.isEmpty,
                                 hasSaved: saved != nil, offline: connectivity.isOffline, failed: model.status == .failed) {
        case .plan:
            day = plan.flatMap { TripNowDay.make(plan: $0, index: index, places: places, placesSettled: placesTried, now: now) }
        case .saved:
            day = saved
        case .nothing:
            // 読んでいる途中は今の画面のまま。前の日の画面は残さない
            if day?.ymd != TripPlanText.ymd(pickedIn: .current, now) { day = nil }
        }
        let readPlan = plan != nil && indexTried
        let readSaved = manifest != nil && (connectivity.isOffline || model.status == .failed)
        if day == nil, readPlan || readSaved { opensPlan = true }
    }

    /// アプリが前に戻った・日付が変わった: 今日の日で組み直す。読めていなかったら読み直す
    private func refresh() {
        rebuild()
        if model.status == .failed { Task { await load() } }
    }
}
