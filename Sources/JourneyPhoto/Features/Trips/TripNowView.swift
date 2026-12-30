import SwiftUI
import UIKit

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
    /// 送れていない日程の直し（足元に1行）
    @ObservedObject private var unsent = TripPlanUnsentCenter.shared
    /// 「いま」の札の中身と、そこから開くカメラ
    @StateObject private var guides = TripNowGuideModel()
    @StateObject private var camera = TripNowCamera()
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var offline: OfflineTripStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// 着いた場所、飛ばした場所、着いた時刻
    @State private var progress = TripNow.Progress()
    /// 飛ばした、行を押して次の場所を替えた、写真から「着いた」が付いた、のあとの「元に戻す」の帯（戻り先を持つ・6秒）
    @State private var undo: TripNow.Undo?
    /// 「経路」から開く画面
    @State private var routeRequest: SpotRouteRequest?
    /// いま居る所（最後に「着いた」を押した場所）
    @State private var here: TripNow.Here?
    /// 「いま」の札の下の「次の場所」の1行を、元の札に開いているか
    @State private var showsNext = false
    @State private var now = Date()
    @State private var onScreen = false

    /// 今日の道順（`stops` の番号・`TripNow.route`）と、その間の区間
    private struct Route {
        let order: [Int]
        let legs: [TripTravel.Leg]

        func previous(of index: Int) -> Int? {
            order.firstIndex(of: index).flatMap { $0 > 0 ? order[$0 - 1] : nil }
        }

        /// その場所へ入る区間
        func leg(to index: Int) -> TripTravel.Leg? {
            order.firstIndex(of: index).flatMap { at in legs.first { $0.to.number == at + 1 } }
        }
    }

    private var start: Int { starts.minutes(planId: day.planId, ymd: day.ymd, day: day.dayIndex) }
    private var nextIndex: Int? { TripNow.nextIndex(day.stops, progress) }
    private var isOffline: Bool { connectivity.isOffline || TripPlanFixture.offline }

    private func route() -> Route {
        let order = TripNow.route(day.stops, progress)
        return Route(order: order, legs: TripNow.legs(order.map { day.stops[$0] }))
    }

    private func rows() -> [TripNow.Row] {
        let arrive = TripNow.arrivals(day.stops, progress, start: start, now: minuteToday(now), minute: minuteToday,
                                      light: day.light, estimates: { travel.estimates(for: $0) },
                                      settled: { travel.isSettled($0) })
        return TripNow.rows(day.stops, progress, arrive: arrive, light: day.light)
    }

    /// 今日の 0:00 からの分（端末の時計）。今日でない時刻は nil
    private func minuteToday(_ date: Date) -> Int? {
        guard TripPlanText.ymd(pickedIn: .current, date) == day.ymd else { return nil }
        return TripTimes.minuteOfDay(date, zone: .current)
    }

    private nonisolated static let topId = "tripNow.top"

    var body: some View {
        ScrollViewReader { proxy in
            page.viewTypeBoundary().onChange(of: here) { _, next in
                // 下の1行から「着いた」を押しても、替わった札の写真から見える
                guard next != nil else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(Self.topId, anchor: .top) }
            }
        }
        .modifier(TripNowPhotoArrivals(day: day, isShown: onScreen && routeRequest == nil, camera: camera,
                                       launcher: camera.launcher, wanted: openKeys, found: arriveFromPhotos))
        .modifier(SpotTalkScreen())
        .spotRoute($routeRequest)
    }

    private var page: some View {
        let route = self.route()
        let rows = self.rows()
        let card = TripNow.card(day.stops, progress, here: here, now: now) { kind($0) != .none }
        return ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.l) {
                header.id(Self.topId)
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    // 替わる途中は2枚が同じ所に重なる（縦に並べると、下の予定が跳ねる）
                    ZStack(alignment: .top) { mainCard(card, rows: rows, route: route) }
                    if case .here = card { afterHere(rows, route: route) }
                }
                .modifier(TripNowCameraPresenter(camera: camera))
                .modifier(TripNowGuideLoader(model: guides, targets: targets(card), offline: isOffline))
                if !rows.isEmpty { todayList(rows).viewTypeBoundary() }
                footer(fromMaps: route.legs.contains { !travel.estimates(for: $0).isEmpty })
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.s)
            .padding(.bottom, JPSpace.screenEnd)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if let undo {
                    JPUndoBar(text: undo.text, undoTitle: L("元に戻す", "Undo"),
                              identifier: "tripNow.skip.undo") { setProgress(undo.before, here: undo.here) }
                }
                SpotTalkBand(screen: TripNowHereCard.talkScreen)
                postButton.viewTypeBoundary()
            }
        }
        // 型の境目（下の並びと、下に続く修飾子を分ける。札 #1068・`viewTypeBoundary`）
        .viewTypeBoundary()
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
        // 場所の並びが同じなら触らない（材料が後から届いただけで「元に戻す」の帯を消さない）
        .onChange(of: day) { old, next in
            if !next.sharesProgress(with: old) { readProgress(next) }
        }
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
        .task(id: travelKey(route.legs)) {
            if !isOffline { travel.request(route.legs) }
        }
        // 「元に戻す」の帯は6秒で消える
        .task(id: undo) {
            guard undo != nil else { return }
            try? await Task.sleep(nanoseconds: UInt64(ToastCenter.undoDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { undo = nil }
        }
    }

    private func travelKey(_ legs: [TripTravel.Leg]) -> String {
        legs.map(\.key).joined(separator: ";") + (isOffline ? "#offline" : "")
    }

    private func readProgress(_ day: TripNowDay) {
        if undo != nil { undo = nil }
        progress = TripNowProgress.shared.progress(planId: day.planId, ymd: day.ymd, stops: day.stops)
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
    private func mainCard(_ card: TripNow.Card, rows: [TripNow.Row], route: Route) -> some View {
        let flip = TripNowFlip.transition(reduceMotion: reduceMotion)
        switch card {
        case .empty: emptyCard.viewTypeBoundary()
        case .here(let i): hereCard(day.stops[i]).viewTypeBoundary().id("here-\(i)").transition(flip)
        case .next(let i): nextCard(rows[i], route: route).viewTypeBoundary().id("next-\(i)").transition(flip)
        case .done: doneCard.viewTypeBoundary().transition(flip)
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
    private func afterHere(_ rows: [TripNow.Row], route: Route) -> some View {
        if let ni = nextIndex, rows.indices.contains(ni) {
            if showsNext {
                nextCard(rows[ni], route: route, fold: { setShowsNext(false) }).viewTypeBoundary()
            } else {
                nextRow(rows[ni]).viewTypeBoundary()
            }
        } else {
            doneCard.viewTypeBoundary()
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
    private func nextCard(_ row: TripNow.Row, route: Route, fold: (() -> Void)? = nil) -> some View {
        let previous = route.previous(of: row.index).map { day.stops[$0] }
        let estimate = route.leg(to: row.index).flatMap { travel.estimates(for: $0).first }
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
                if let planned = TripNow.plannedLine(row.arrive) { TripNowInfoLine(text: planned, symbol: "clock") }
                if let move { TripNowInfoLine(text: move, symbol: "figure.walk") }
                if let light { TripNowInfoLine(text: light, symbol: "sun.horizon") }
                if let caution = row.caution { TripNowInfoLine(text: caution, symbol: "exclamationmark.circle") }
                if let note = row.stop.note { TripNowNoteLine(note: note) }
            }
            TripNowActionRow(spacing: JPSpace.xs, stacks: typeSize.isAccessibilitySize) {
                if let coords = row.stop.coords {
                    Button { openRoute(row.stop, coords: coords) } label: {
                        Label(TripNow.directionsTitle, systemImage: "arrow.triangle.turn.up.right.diamond")
                            .frame(maxWidth: .infinity)
                            .jpPillButton(.outline, height: TripNowActionRow.height)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tripNow.directions")
                    .accessibilityHint(SpotRoute.entryHint)
                }
                Button { arrive(row) } label: {
                    Text(Self.arrivedTitle)
                        .frame(maxWidth: .infinity)
                        // 主ボタンは1画面に1つ（「いま」の札の下で開いたときは、カメラが主）
                        .jpPillButton(fold == nil ? .main(onPhoto: false) : .outline, height: TripNowActionRow.height)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Self.arrivedHint)
                .accessibilityIdentifier("tripNow.arrived")
            }
            .padding(.top, JPSpace.xs)
            if let hours = guides.guides[row.stop.key]?.hours { TripNowHoursLine(hours: hours).padding(.top, JPSpace.xxs) }
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jpCardFace()
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 0) {
                skipButton(row).viewTypeBoundary()
                if let fold { foldButton(fold) }
            }
            .padding(JPSpace.xxs)
        }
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
        .accessibilityLabel(L("次の場所をたたむ", "Collapse next stop"))
    }

    /// 「飛ばす」。主な操作（経路、着いた）と間違えないよう、札の右上に字だけで小さく置く
    private func skipButton(_ row: TripNow.Row) -> some View {
        Button { skip(row) } label: {
            Text(TripNow.skipTitle)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .padding(.horizontal, JPSpace.xs)
                .webTappable()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("\(row.stop.name)を飛ばす", "Skip \(row.stop.name)"))
        .accessibilityHint(TripNow.skipHint)
        .accessibilityIdentifier("tripNow.skip")
    }

    /// 「いま」の札の下の、次の場所の1行。押すと元の札（着く時刻の目安、移動、日の入り）に開く。
    /// **経路と「着いた」はここにも置く**——次へ出るときに押す数を、着く前と同じ1回のままにする
    private func nextRow(_ row: TripNow.Row) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    nextWords(row).viewTypeBoundary()
                    nextRowButtons(row).viewTypeBoundary()
                }
            } else {
                HStack(spacing: JPSpace.xs) {
                    nextWords(row).viewTypeBoundary()
                    nextRowButtons(row).viewTypeBoundary()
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
                Button { openRoute(row.stop, coords: coords) } label: {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(WebTheme.text)
                        .webTappable()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("\(row.stop.name)への経路", "Directions to \(row.stop.name)"))
                .accessibilityHint(SpotRoute.entryHint)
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

    /// 今いる場所からの時間と道すじ（観光スポットの「経路」と同じ画面）
    private func openRoute(_ stop: TripNow.Stop, coords: Photo.Coords) {
        let spot = day.spots[stop.key]
        routeRequest = SpotRouteRequest(SpotRoute.Target(name: stop.name, coords: coords, country: stop.country,
                                                         timeZone: spot?.timeZone, slug: spot?.slug))
    }

    /// 次の場所の日の入り（端末の時計・座標から計算する。圏外でも出る）
    private func lightLine(_ stop: TripNow.Stop) -> String? {
        guard let c = stop.coords else { return nil }
        return TripNow.lightLine(ymd: day.ymd, coords: c, now: now, zone: .current)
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
                    listRow(row).viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .accessibilityHint(row.mark == .next ? "" : L("ここを次の場所にします", "Makes this the next stop"))
                .background(alignment: .leading) { timeline(TripNow.links(rows.map(\.mark), at: row.index)) }
            }
        }
    }

    /// 前後の行の丸とつなぐ縦の線（2026-12-23 判断、札 #1055。前は行の間の横の線だけで、順に回る形が見えなかった）。
    /// 行の背景に上半分と下半分を分けて描く。大きな文字や2行の名前で行が伸びても途切れない。丸は黒い地なので線が透けない
    private func timeline(_ links: TripNow.Links) -> some View {
        VStack(spacing: 0) {
            lineColor(links.above)
            lineColor(links.below)
        }
        .frame(width: JPStroke.hairline)
        .frame(width: Self.dotSize)
        .accessibilityHidden(true)
    }

    private func lineColor(_ link: TripNow.Link) -> Color {
        switch link {
        case .none: return .clear
        case .passed: return WebTheme.accentDeep
        case .ahead: return WebTheme.line
        }
    }

    /// 行の頭の丸の大きさ
    private static let dotSize: CGFloat = 14

    private func listRow(_ row: TripNow.Row) -> some View {
        HStack(spacing: JPSpace.s) {
            markDot(row.mark)
            Text(row.arrive.map(TripTimes.clock) ?? "—")
                .font(JPFont.mono(13, relativeTo: .footnote))
                .foregroundStyle(WebTheme.text3)
                .frame(minWidth: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.stop.name)
                    .font(row.mark == .next ? JPFont.bodyEmphasis : JPFont.body)
                    .foregroundStyle(row.mark == .done || row.mark == .skipped ? WebTheme.text3 : WebTheme.text)
                    .lineLimit(2)
                // 次の場所の一言は、上の札に出している
                if let caution = row.caution, row.mark == .later {
                    Text(caution)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            markLabel(row.mark)
        }
        .frame(minHeight: JPHeight.row)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([TripTimes.spokenStop(row.arrive, name: row.stop.name), row.mark.label, row.mark == .later ? row.caution : nil]
            .compactMap { $0 }.joined(separator: L("、", ", ")))
        .accessibilityIdentifier("tripNow.row")
    }

    /// 行の右の字。次の場所だけ真鍮の札にして、どこまで来たかを先に見せる
    @ViewBuilder
    private func markLabel(_ mark: TripNow.Mark) -> some View {
        if mark == .next {
            Text(mark.label)
                .font(JPFont.caption.weight(.semibold))
                .foregroundStyle(WebTheme.accentText)
                .padding(.horizontal, JPSpace.xs)
                .frame(minHeight: 20)
                .background(WebTheme.accent, in: RoundedRectangle(cornerRadius: 6))
        } else {
            Text(mark.label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
    }

    /// 行の頭の丸（済: 真鍮の塗り、次: 真鍮の輪、これから: 白 14% の輪、飛ばした: その輪に横線）。真鍮は黒い地の上だけ
    private func markDot(_ mark: TripNow.Mark) -> some View {
        ZStack {
            Circle().fill(Color.black)
            switch mark {
            case .done:
                Circle().fill(WebTheme.accent)
                Image(systemName: "checkmark").font(.system(size: 7, weight: .bold)).foregroundStyle(WebTheme.accentText)
            case .next:
                Circle().strokeBorder(WebTheme.accent, lineWidth: JPStroke.emphasis)
            case .later:
                Circle().strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline)
            case .skipped:
                Circle().strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline)
                Image(systemName: "minus").font(.system(size: 7, weight: .bold)).foregroundStyle(WebTheme.text3)
            }
        }
        .frame(width: Self.dotSize, height: Self.dotSize)
        .accessibilityHidden(true)
    }

    // MARK: - 足元

    private func footer(fromMaps: Bool) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            if unsent.waitingIds.contains(day.planId) {
                Text(TripAutosave.waitingLine)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
            }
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
        setProgress(TripNow.arriving(at: row.index, day.stops, progress, now: now), here: TripNow.Here(key: keys[row.index], at: now))
        // 押したボタンが札ごと消えるので、替わったことを読み上げで伝える
        guard kind(row.stop) != .none else { return }
        UIAccessibility.post(notification: .announcement, argument: TripNow.spokenHere(row.stop.name))
    }

    /// 写真で「着いた」を付けてよい場所
    private func openKeys() -> Set<String> {
        TripNowPhotos.openKeys(day.stops, progress, refused: TripNowProgress.shared.refused(planId: day.planId))
    }

    /// 近くで撮った写真が見つかった場所を、着いたことにする。本人の操作の「元に戻す」が出ている間は触らない
    private func arriveFromPhotos(_ found: [String: Date]) {
        guard undo == nil, let step = TripNowPhotos.arriving(found, day.stops, progress, here: here,
                                                             refused: TripNowProgress.shared.refused(planId: day.planId)) else { return }
        now = Date()
        take(step)
    }

    /// 行を押した・「最後の場所に戻す」: その場所を次にする。何も変わらない（もう次の）行は、下げてある札を開く
    private func makeNext(_ index: Int) {
        guard let step = TripNow.pickingNext(index, day.stops, progress, here: here) else { return setShowsNext(true) }
        take(step)
    }

    /// 「飛ばす」: 行かないことにして、その次の場所へ進む
    private func skip(_ row: TripNow.Row) {
        guard let step = TripNow.leavingOut(row.index, day.stops, progress, here: here) else { return }
        take(step)
    }

    /// 進み具合を替えて、「元に戻す」の帯を出す（帯は下に出るので、読み上げでも伝える）
    private func take(_ step: TripNow.Step) {
        setProgress(step.progress, here: step.here)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { undo = step.undo }
        UIAccessibility.post(notification: .announcement, argument: step.undo.text)
    }

    private func setProgress(_ next: TripNow.Progress, here nextHere: TripNow.Here?) {
        withAnimation(.easeOut(duration: 0.2)) {
            progress = next
            // 次の操作をしたら、前の「元に戻す」は出しておかない（古い進み具合へ戻さない）
            undo = nil
            here = nextHere
            showsNext = false
        }
        TripNowProgress.shared.set(next, planId: day.planId, ymd: day.ymd)
        TripNowProgress.shared.setHere(nextHere, planId: day.planId, ymd: day.ymd)
    }
}

extension TripNowView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TripNowView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("page", D.type { (v: V) in v.page }),
            ("mainCard", D.type { (v: V, a: TripNow.Card, b: [TripNow.Row], c: Route) in v.mainCard(a, rows: b, route: c) }),
            ("hereCard", D.type { (v: V, a: TripNow.Stop) in v.hereCard(a) }),
            ("afterHere", D.type { (v: V, a: [TripNow.Row], b: Route) in v.afterHere(a, route: b) }),
            ("header", D.type { (v: V) in v.header }),
            ("nextCard", D.type { (v: V, a: TripNow.Row, b: Route) in v.nextCard(a, route: b) }),
            ("foldButton", D.type { (v: V, a: @escaping () -> Void) in v.foldButton(a) }),
            ("skipButton", D.type { (v: V, a: TripNow.Row) in v.skipButton(a) }),
            ("nextRow", D.type { (v: V, a: TripNow.Row) in v.nextRow(a) }),
            ("nextWords", D.type { (v: V, a: TripNow.Row) in v.nextWords(a) }),
            ("nextRowButtons", D.type { (v: V, a: TripNow.Row) in v.nextRowButtons(a) }),
            ("TripNowInfoLine", TripNowInfoLine.Body.self),
            ("TripNowNoteLine", TripNowNoteLine.Body.self),
            ("TripNowHoursLine", TripNowHoursLine.Body.self),
            ("doneCard", D.type { (v: V) in v.doneCard }),
            ("emptyCard", D.type { (v: V) in v.emptyCard }),
            ("todayList", D.type { (v: V, a: [TripNow.Row]) in v.todayList(a) }),
            ("timeline", D.type { (v: V, a: TripNow.Links) in v.timeline(a) }),
            ("listRow", D.type { (v: V, a: TripNow.Row) in v.listRow(a) }),
            ("markLabel", D.type { (v: V, a: TripNow.Mark) in v.markLabel(a) }),
            ("markDot", D.type { (v: V, a: TripNow.Mark) in v.markDot(a) }),
            ("footer", D.type { (v: V, a: Bool) in v.footer(fromMaps: a) }),
            ("postButton", D.type { (v: V) in v.postButton }),
        ]
    }
}
