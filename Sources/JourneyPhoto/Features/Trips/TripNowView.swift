import SwiftUI
import UIKit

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
                                country: spot.map(TripTravel.country(of:)))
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
        let next = manifest.days.indices.contains(at + 1) ? manifest.days[at + 1] : nil
        return TripNowDay(planId: manifest.planId, title: TripPlan.displayTitle(manifest.title),
                          dayNumber: day.number, dayIndex: day.number - 1, ymd: today,
                          stops: day.stops.map { TripNow.Stop(key: $0.key, name: $0.name, coords: $0.coords) },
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
                ErrorBanner(message: L("プランが見つかりません", "Trip not found"))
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

/// 「旅のいま」（模型 P23TripNow）。次の場所を大きく1つ、その下に今日の予定。
/// 「着いた」を押すと、いま居る所の案内（`TripNowHereCard`・模型 Trv4New）が上に出て、次の場所は1行に下がる
struct TripNowView: View {
    let day: TripNowDay
    /// 観光スポットの索引（「いま」の札から開くページの「近くの観光スポット」のため）
    let index: [OfficialSpot]
    /// 端末に保存した旅（圏外でも見られると書くのと、圏外で出す作例のため）
    let manifest: OfflineTripManifest?
    /// 前に戻った・日付が変わったときに、今日の日で組み直してもらう（`TripNowOpenView.refresh`）
    let refresh: () -> Void

    @ObservedObject private var starts = TripStartStore.shared
    /// 移動の見込みの控え（日程の画面と同じもの）
    @ObservedObject private var travel = TravelEstimator.shared
    /// 「いま」の札の中身と、そこから開くカメラ
    @StateObject private var guides = TripNowGuideModel()
    @StateObject private var camera = TripNowCamera()
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var offline: OfflineTripStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// 着いた場所（`TripNow.arrivedKeys`）
    @State private var arrived: Set<String> = []
    /// いま居る所（最後に「着いた」を押した場所）
    @State private var here: TripNow.Here?
    /// 「いま」の札の下の「次の場所」の1行を、元の札に開いているか
    @State private var showsNext = false
    @State private var now = Date()
    @State private var onScreen = false

    private var start: Int { starts.minutes(planId: day.planId, ymd: day.ymd, day: day.dayIndex) }
    private var nextIndex: Int? { TripNow.nextIndex(day.stops, arrived: arrived) }
    private var isOffline: Bool { connectivity.isOffline || TripPlanFixture.offline }

    private func rows(_ legs: [TripTravel.Leg]) -> [TripNow.Row] {
        let arrive = TripNow.arrivals(day.stops, start: start, light: day.light,
                                      estimates: { travel.estimates(for: $0) }, settled: { travel.isSettled($0) })
        return TripNow.rows(day.stops, arrived: arrived, arrive: arrive)
    }

    private nonisolated static let topId = "tripNow.top"

    var body: some View {
        ScrollViewReader { proxy in
            page.onChange(of: here) { _, next in
                // 下の1行から「着いた」を押しても、替わった札の写真から見える
                guard next != nil else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(Self.topId, anchor: .top) }
            }
        }
        .modifier(SpotTalkScreen())
    }

    private var page: some View {
        let legs = TripNow.legs(day.stops)
        let rows = self.rows(legs)
        let card = TripNow.card(day.stops, arrived: arrived, here: here, now: now) { kind($0) != .none }
        return ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.l) {
                header.id(Self.topId)
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    // 替わる途中は2枚が同じ所に重なる（縦に並べると、下の予定が跳ねる）
                    ZStack(alignment: .top) { mainCard(card, rows: rows, legs: legs) }
                    if case .here = card { afterHere(rows, legs: legs) }
                }
                .modifier(TripNowCameraPresenter(camera: camera))
                .modifier(TripNowGuideLoader(model: guides, targets: targets(card), offline: isOffline))
                if !rows.isEmpty { todayList(rows) }
                footer(fromMaps: legs.contains { !travel.estimates(for: $0).isEmpty })
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.s)
            .padding(.bottom, JPSpace.screenEnd)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                SpotTalkBand(screen: TripNowHereCard.talkScreen)
                postButton
            }
        }
        .navigationTitle(L("旅のいま", "Trip now"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    TripPlanOpenView(planId: day.planId, opensToday: true)
                } label: {
                    Text(L("日程", "Plan"))
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text)
                        .webTappable()
                }
                .accessibilityLabel(L("日程を全部見る", "See the whole plan"))
                .accessibilityIdentifier("tripNow.plan")
            }
        }
        .onAppear {
            onScreen = true
            now = Date()
            readProgress(day)
        }
        .onDisappear { onScreen = false }
        // 日程が変わった・次の日になった: その日の印を読み直す（前の日の「済」を持ち越さない）
        .onChange(of: day) { _, next in readProgress(next) }
        // 裏から戻った: 残りの時間と、今日の日を直す。上に日程を開いている間は触らない（戻ったときに読み直す）
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, onScreen else { return }
            now = Date()
            refresh()
        }
        // 日の入りまでの残りを1分ごとに直す（画面を離れたら止まる）
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled else { return }
                tick()
            }
        }
        // 移動の見込みを聞く（日程の画面と同じ区間・同じ控え。圏外では聞かない）
        .task(id: travelKey(legs)) {
            if !isOffline { travel.request(legs) }
        }
    }

    private func travelKey(_ legs: [TripTravel.Leg]) -> String {
        legs.map(\.key).joined(separator: ";") + (isOffline ? "#offline" : "")
    }

    private func readProgress(_ day: TripNowDay) {
        arrived = TripNowProgress.shared.arrived(planId: day.planId, ymd: day.ymd, stops: day.stops)
        here = TripNowProgress.shared.here(planId: day.planId, ymd: day.ymd)
    }

    // MARK: - 上の札

    /// その場所に「いま」の札で見せるもの（`TripNowGuide.kind`）
    private func kind(_ stop: TripNow.Stop) -> TripNowGuide.Kind {
        TripNowGuide.kind(key: stop.key, hasSpot: day.spots[stop.key] != nil, hasPlace: day.places[stop.key] != nil,
                          savedSamples: manifest?.stop(key: stop.key, ymd: day.ymd)?.stop.samples.count ?? 0,
                          placesSettled: day.placesSettled)
    }

    private func target(_ stop: TripNow.Stop) -> TripNowGuideModel.Target {
        let samples = manifest?.stop(key: stop.key, ymd: day.ymd)?.stop.samples ?? []
        return TripNowGuideModel.Target(
            key: stop.key, spot: day.spots[stop.key], place: day.places[stop.key],
            saved: samples.compactMap { sample in
                offline.fileURL(planId: day.planId, file: sample.file).map { TripNowGuideModel.SavedFile(sample: sample, url: $0) }
            })
    }

    /// 中身を読む場所: いま居る所と、次の場所（着く前に読んでおく）
    private func targets(_ card: TripNow.Card) -> [TripNowGuideModel.Target] {
        var at: [Int] = []
        if case .here(let i) = card { at.append(i) }
        if let nextIndex { at.append(nextIndex) }
        return at.filter { day.stops.indices.contains($0) }.map { target(day.stops[$0]) }
    }

    @ViewBuilder
    private func mainCard(_ card: TripNow.Card, rows: [TripNow.Row], legs: [TripTravel.Leg]) -> some View {
        let flip = TripNowFlip.transition(reduceMotion: reduceMotion)
        switch card {
        case .empty: emptyCard
        case .here(let i): hereCard(day.stops[i]).id("here-\(i)").transition(flip)
        case .next(let i): nextCard(rows[i], legs: legs).id("next-\(i)").transition(flip)
        case .done: doneCard.transition(flip)
        }
    }

    private func hereCard(_ stop: TripNow.Stop) -> some View {
        let guide = guides.guide(target(stop))
        return TripNowHereCard(stop: stop, kind: kind(stop), guide: guide, index: index, manifest: manifest, ymd: day.ymd,
                               offline: isOffline, retry: { guides.retry(stop.key) },
                               shoot: { camera.open(stop, guide: guide, samples: $0) })
    }

    /// 「いま」の札の下: 次の場所の1行（押すと元の札）。もう次が無ければ「今日はここまで」
    @ViewBuilder
    private func afterHere(_ rows: [TripNow.Row], legs: [TripTravel.Leg]) -> some View {
        if let ni = nextIndex, rows.indices.contains(ni) {
            if showsNext {
                nextCard(rows[ni], legs: legs, fold: { setShowsNext(false) })
            } else {
                nextRow(rows[ni])
            }
        } else {
            doneCard
        }
    }

    private func setShowsNext(_ shows: Bool) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showsNext = shows }
    }

    /// 今の時刻を入れ直す。日付が変わっていたら、親に今日の日で組み直してもらう
    private func tick() {
        now = Date()
        if TripPlanText.ymd(pickedIn: .current, now) != day.ymd { refresh() }
    }

    // MARK: - 見出し

    private var header: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            JPEyebrowLine(TripNow.eyebrow(dayNumber: day.dayNumber))
            Text(day.title)
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let label = TakenDay.label(day.ymd) {
                Text(label)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
            }
        }
    }

    // MARK: - 次の場所

    /// - fold: 「いま」の札の下で開いたときだけ。右上の印で1行に戻す
    private func nextCard(_ row: TripNow.Row, legs: [TripTravel.Leg], fold: (() -> Void)? = nil) -> some View {
        let previous = row.index > 0 ? day.stops[row.index - 1] : nil
        let estimate = legs.first { $0.to.number == row.index + 1 }.flatMap { travel.estimates(for: $0).first }
        let move = TripNow.moveLine(from: previous, to: row.stop, estimate: estimate)
        let light = lightLine(row.stop)
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(eyebrow: TripNow.nextLabel)
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
            Text(row.stop.name)
                .font(JPFont.cardTitle)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                if let planned = TripNow.plannedLine(row.arrive) { infoLine(planned, symbol: "clock") }
                if let move { infoLine(move, symbol: "figure.walk") }
                if let light { infoLine(light, symbol: "sun.horizon") }
            }
            HStack(spacing: JPSpace.xs) {
                if let coords = row.stop.coords {
                    Button { openDirections(row.stop, coords: coords) } label: {
                        Label(L("経路", "Directions"), systemImage: "arrow.triangle.turn.up.right.diamond")
                            .frame(maxWidth: .infinity)
                            .jpPillButton(.outline)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L("Apple のマップで、今いる所からの経路を開きます", "Opens directions in Apple Maps"))
                }
                Button { arrive(row) } label: {
                    Text(Self.arrivedTitle)
                        .frame(maxWidth: .infinity)
                        // 主ボタンは1画面に1つ（「いま」の札の下で開いたときは、カメラが主）
                        .jpPillButton(fold == nil ? .main(onPhoto: false) : .outline)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Self.arrivedHint)
                .accessibilityIdentifier("tripNow.arrived")
            }
            .padding(.top, JPSpace.xs)
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jpCardFace()
        .overlay(alignment: .topTrailing) { if let fold { foldButton(fold) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(TripNow.spokenNext(row, move: move, light: light))
        .accessibilityIdentifier("tripNow.next")
    }

    private func foldButton(_ fold: @escaping () -> Void) -> some View {
        Button(action: fold) {
            Image(systemName: "chevron.up")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text3)
                .webTappable()
        }
        .buttonStyle(.plain)
        .padding(JPSpace.xxs)
        .accessibilityLabel(L("次の場所をたたむ", "Collapse next stop"))
    }

    /// 「いま」の札の下の、次の場所の1行。押すと元の札（着く時刻の目安、移動、日の入り）に開く。
    /// **経路と「着いた」はここにも置く**——次へ出るときに押す数を、着く前と同じ1回のままにする
    private func nextRow(_ row: TripNow.Row) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    nextWords(row)
                    nextRowButtons(row)
                }
            } else {
                HStack(spacing: JPSpace.xs) {
                    nextWords(row)
                    nextRowButtons(row)
                }
            }
        }
        .padding(.leading, JPSpace.m)
        .padding(.trailing, JPSpace.s)
        .padding(.vertical, JPSpace.xs)
        .frame(maxWidth: .infinity, minHeight: JPHeight.tallRow, alignment: .leading)
        .jpCardFace()
    }

    private func nextWords(_ row: TripNow.Row) -> some View {
        Button { setShowsNext(true) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: JPSpace.xs) {
                    Text(TripNow.nextLabel)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                    if let arrive = row.arrive {
                        Text(TripTimes.clock(arrive))
                            .font(JPFont.mono(12, relativeTo: .caption))
                            .foregroundStyle(WebTheme.text2)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(WebTheme.text3)
                }
                Text(row.stop.name)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TripNow.spokenNext(row, move: nil, light: nil))
        .accessibilityHint(L("経路と着く時刻を開きます", "Shows directions and arrival time"))
        .accessibilityIdentifier("tripNow.nextRow")
    }

    private func nextRowButtons(_ row: TripNow.Row) -> some View {
        HStack(spacing: JPSpace.xs) {
            if let coords = row.stop.coords {
                Button { openDirections(row.stop, coords: coords) } label: {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(WebTheme.text)
                        .webTappable()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("\(row.stop.name)への経路", "Directions to \(row.stop.name)"))
                .accessibilityHint(L("Apple のマップで開きます", "Opens in Apple Maps"))
            }
            Button { arrive(row) } label: {
                Text(Self.arrivedTitle).jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("\(row.stop.name)に着いた", "I'm at \(row.stop.name)"))
            .accessibilityHint(Self.arrivedHint)
            .accessibilityIdentifier("tripNow.arrived")
        }
        .fixedSize()
    }

    private static var arrivedTitle: String { L("着いた", "I'm here") }
    private static var arrivedHint: String { L("着いた場所として覚えます", "Marks this stop as reached") }

    private func openDirections(_ stop: TripNow.Stop, coords: Photo.Coords) {
        Task { await SpotDirections.openDirections(name: stop.name, coords: coords, stillWanted: { onScreen }) }
    }

    private func infoLine(_ text: String, symbol: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(WebTheme.text3)
        }
        .font(JPFont.body)
        .foregroundStyle(WebTheme.muted)
    }

    /// 次の場所の日の入り（端末の時計・座標から計算する。圏外でも出る）
    private func lightLine(_ stop: TripNow.Stop) -> String? {
        guard let c = stop.coords, let times = SunTimes.compute(day.ymd, lat: c.lat, lng: c.lng),
              let nowMinute = TripTimes.minuteOfDay(now, zone: .current) else { return nil }
        // 今日でない日（日付をまたいで開いたままの画面）は言わない
        guard TripPlanText.ymd(pickedIn: .current, now) == day.ymd else { return nil }
        return TripNow.lightLine(now: nowMinute, sunset: TripTimes.minuteOfDay(times.sunset, zone: .current))
    }

    private var doneCard: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(TripNow.doneTitle)
                .font(JPFont.cardTitle)
                .foregroundStyle(WebTheme.text)
            if let line = TripNow.tomorrowLine(firstName: day.tomorrowFirst, start: day.tomorrowStart) {
                Text(line)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                makeNext(day.stops.count - 1)
            } label: {
                Text(L("最後の場所に戻す", "Back to the last stop"))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .webTappable()
            }
            .buttonStyle(.plain)
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jpCardFace()
        .accessibilityIdentifier("tripNow.done")
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(TripNow.emptyTitle)
                .font(JPFont.cardTitle)
                .foregroundStyle(WebTheme.text)
            NavigationLink {
                TripPlanOpenView(planId: day.planId, opensToday: true)
            } label: {
                Text(L("日程に場所を足す", "Add places to the plan"))
                    .jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jpCardFace()
    }

    // MARK: - 今日の予定

    private func todayList(_ rows: [TripNow.Row]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            JPEyebrowLine(L("今日の予定", "Today's plan"))
                .padding(.bottom, JPSpace.xs)
            ForEach(rows) { row in
                Button {
                    // 行を押すと、その場所を次にする（「着いた」を押しすぎたとき・順を変えて回ったときに戻せる）
                    makeNext(row.index)
                } label: {
                    listRow(row)
                }
                .buttonStyle(.plain)
                .accessibilityHint(row.mark == .next ? "" : L("ここを次の場所にします", "Makes this the next stop"))
                if row.index < rows.count - 1 { JPCardDivider() }
            }
        }
    }

    private func listRow(_ row: TripNow.Row) -> some View {
        HStack(spacing: JPSpace.s) {
            markDot(row.mark)
            Text(row.arrive.map(TripTimes.clock) ?? "—")
                .font(JPFont.mono(13, relativeTo: .footnote))
                .foregroundStyle(WebTheme.text3)
                .frame(minWidth: 40, alignment: .leading)
            Text(row.stop.name)
                .font(JPFont.body)
                .foregroundStyle(row.mark == .done ? WebTheme.text3 : WebTheme.text)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.mark.label)
                .font(JPFont.caption)
                .foregroundStyle(row.mark == .next ? WebTheme.accent : WebTheme.text3)
        }
        .frame(minHeight: JPHeight.row)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([TripTimes.spokenStop(row.arrive, name: row.stop.name), row.mark.label].joined(separator: L("、", ", ")))
        .accessibilityIdentifier("tripNow.row")
    }

    /// 行の頭の丸（済: 真鍮の塗り、次: 真鍮の輪、これから: 白 14% の輪）。真鍮は黒い地の上だけ
    private func markDot(_ mark: TripNow.Mark) -> some View {
        ZStack {
            switch mark {
            case .done:
                Circle().fill(WebTheme.accent)
                Image(systemName: "checkmark").font(.system(size: 7, weight: .bold)).foregroundStyle(WebTheme.accentText)
            case .next:
                Circle().strokeBorder(WebTheme.accent, lineWidth: JPStroke.emphasis)
            case .later:
                Circle().strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline)
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }

    // MARK: - 足元

    private func footer(fromMaps: Bool) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            if manifest != nil {
                Label(TripNow.offlineNote, systemImage: "antenna.radiowaves.left.and.right.slash")
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
            }
            if !day.stops.isEmpty {
                Text(TripNow.estimateNote)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
            }
            // 出どころ（Apple のマップの見込みを使ったとき・日程の画面と同じ文）
            if fromMaps {
                Text(TripTravel.sourceNote)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var postButton: some View {
        Button {
            SpotTalkReader.shared.stop()
            MissionRouter.shared.post()
        } label: {
            Label(L("撮った写真を投稿する", "Post your photos"), systemImage: "plus")
                .frame(maxWidth: .infinity)
                .jpPillButton(.outline)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.gutter)
        .padding(.vertical, JPSpace.xs)
        .background(WebTheme.background)
        .accessibilityIdentifier("tripNow.post")
    }

    /// 「着いた」: いま居る所の案内に替える（見せるものが無い撮影地は、今までどおり次の場所の札へ進む）
    private func arrive(_ row: TripNow.Row) {
        let keys = TripNow.arrivedKeys(day.stops)
        guard keys.indices.contains(row.index) else { return }
        now = Date()
        setArrived(TripNow.arriving(at: row.index, day.stops, arrived: arrived), here: TripNow.Here(key: keys[row.index], at: now))
        // 押したボタンが札ごと消えるので、替わったことを読み上げで伝える
        guard kind(row.stop) != .none else { return }
        UIAccessibility.post(notification: .announcement, argument: TripNow.spokenHere(row.stop.name))
    }

    /// 行を押した・「最後の場所に戻す」: その場所を次にする。何も変わらない（もう次の）行は、下げてある札を開く
    private func makeNext(_ index: Int) {
        let next = TripNow.makingNext(index, day.stops, arrived: arrived)
        guard next != arrived else { return setShowsNext(true) }
        setArrived(next, here: nil)
    }

    private func setArrived(_ next: Set<String>, here nextHere: TripNow.Here?) {
        withAnimation(.easeOut(duration: 0.2)) {
            arrived = next
            here = nextHere
            showsNext = false
        }
        TripNowProgress.shared.set(next, planId: day.planId, ymd: day.ymd)
        TripNowProgress.shared.setHere(nextHere, planId: day.planId, ymd: day.ymd)
    }
}
