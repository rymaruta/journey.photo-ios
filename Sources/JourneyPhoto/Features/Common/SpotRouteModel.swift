import Combine
import Foundation
import MapKit

/// 経路の画面（`SpotRouteView`）の問い合わせ。何をどの順に聞くかは `SpotRoute.nextAsk`。
///
/// 🔴 **聞きすぎない。** 1つずつ、間を空けて聞く（`TravelEstimator` と同じ間）。道すじは選んだ手段だけ。
/// 同じ所から10分以内に開き直したら控えを使う。Apple に断られたら、アプリ全体の止まりが明けるまで待ってから続ける。
///
/// 🔴 **細かい位置を持たない。** `place` に入るのは km 級の位置（`CurrentLocation`）。時間と道すじの出発点は
/// `TravelEstimator.Origin.here` で、座標は MapKit が端末から取る。返った道すじは描くためにアプリを開いている間だけ持ち、
/// 端末にもサーバーにも残さない
@MainActor
final class SpotRouteModel: ObservableObject {

    /// 地図の係への問い合わせ（試験で差し替える）
    @MainActor
    struct Asks {
        var match: @MainActor (SpotRoute.Target) async -> SpotDirections.Found? = {
            await SpotDirections.match(name: $0.name, coords: $0.coords)
        }
        var time: @MainActor (CLLocationCoordinate2D, SpotRoute.Mode) async -> TravelEstimator.Outcome = {
            await TravelEstimator.eta(from: .here, to: $0, mode: $1, untilArrival: true)
        }
        var line: @MainActor (CLLocationCoordinate2D, SpotRoute.Mode) async -> TravelEstimator.RouteOutcome = {
            await TravelEstimator.route(from: .here, to: $0, mode: $1)
        }
        /// 断られて止めている残りの秒
        var wait: @MainActor () -> TimeInterval? = { TravelEstimator.shared.waitSeconds() }
        /// 断られた印を付ける（アプリ全体でしばらく聞かない）
        var noteThrottled: @MainActor () -> Void = { TravelEstimator.shared.noteThrottled() }
        var gap: UInt64 = TravelEstimator.gapNanoseconds
        /// 1つの問い合わせを待つ上限（秒）。過ぎたら「読み込めませんでした」
        var timeout: Double = 12
    }

    let target: SpotRoute.Target
    let fixture: SpotRouteFixture.Sample?
    private let asks: Asks

    @Published private(set) var place: SpotRoute.Place = .checking
    @Published private(set) var offline = false
    @Published private(set) var results = SpotRoute.Results()
    /// 通信できなかった手段（「もう一度」で消す）
    @Published private(set) var failed: Set<SpotRoute.Mode> = []
    /// 自分で選んだ手段。nil の間は距離で決める
    @Published private(set) var picked: SpotRoute.Mode?
    /// 名前で探し直した地点
    @Published private(set) var found: SpotDirections.Found?
    /// 探し直し終えた（見つからなかった回も）
    @Published private(set) var searched: Bool
    /// 問い合わせを続けている（札を骨組みにする）
    @Published private(set) var isAsking = false
    /// 断られて待っている
    @Published private(set) var isWaiting = false
    @Published private(set) var isOpening = false
    /// 時間を出したあとで位置の許可が無くなった（「1度だけ許可」が切れた、設定で切った）ときの、今の形（`.notAsked` か `.denied`）。
    /// 出している時間は新しい間だけ残し、もう聞かない（Apple に聞いても、現在地が取れず失敗するだけ）
    @Published private(set) var lost: SpotRoute.Place?

    /// 初めに聞いた時刻（控えの10分はここから数える）
    private var startedAt = Date()
    private var loop: Task<Void, Never>?
    private var openTask: Task<Void, Never>?
    private var onScreen = false

    private static var memo = SpotArrival.OriginMemo<SpotRoute.Results>()

    init(target: SpotRoute.Target, found: SpotDirections.Found? = nil, asks: Asks = Asks(),
         fixture: SpotRouteFixture.Sample? = nil) {
        self.target = target
        self.found = found
        self.asks = asks
        self.fixture = fixture
        searched = found != nil
        if let fixture {
            place = fixture.place
            offline = fixture.offline
            results = fixture.results
            picked = fixture.picked
            searched = true
        }
    }

    // MARK: - 今の形

    var stage: SpotRoute.Stage {
        SpotRoute.stage(place: place, offline: offline, hasTimes: results.hasTimes, target: target.coords)
    }

    var origin: Photo.Coords? {
        if case .at(let c) = place { return c }
        return nil
    }

    /// 選んでいる手段。まだ距離が分からなければ nil
    var selected: SpotRoute.Mode? {
        picked ?? origin.map { SpotRoute.firstMode(kilometers: TravelDistance.kilometers(from: $0, to: target.coords)) }
    }

    /// 行き先（ピン、点線、聞く先、マップに渡す先で同じ1点）。探し直せれば Apple の地点、
    /// だめなら出している答えを聞いた先（前の回に探し直せた地点のことがある）、それも無ければ丸めた座標
    var destination: Photo.Coords {
        guard let c = found?.item.placemark.coordinate else { return results.askedTo ?? target.coords }
        return Photo.Coords(lat: c.latitude, lng: c.longitude)
    }

    /// 約1kmに丸めた座標のまま使っている（「行き先はおおよその場所です」を出す）
    var usesRoughTarget: Bool { searched && found == nil && fixture == nil && destination == target.coords }

    func tile(_ mode: SpotRoute.Mode) -> SpotRoute.Tile {
        if let s = results.seconds(mode) { return .time(s) }
        if stage == .locating { return .pending }
        return results.answers[mode] == nil && !failed.contains(mode) && isAsking ? .pending : .none
    }

    /// 選んでいる手段の時間が出せない訳（出せている・調べている間は nil。断られて待っている間は、札は骨組みのまま言葉だけ出す）
    var trouble: SpotRoute.Trouble? {
        guard stage == .times, let selected, results.seconds(selected) == nil else { return nil }
        if results.answers[selected] == .unavailable { return .noWay }
        if offline { return .offline }
        if failed.contains(selected) { return .failed }
        return isWaiting ? .busy : nil
    }

    /// 選んだ手段の道すじ。無ければ nil（2点を点線で結ぶ）
    var line: SpotRoute.Results.Line? { selected.flatMap { results.lines[$0] } }

    /// 2点を結ぶ点線を引くか。道すじを調べている間は引かない（点線が出てから線に替わると、ちらつく）
    var showsStraightLine: Bool {
        guard origin != nil, line == nil else { return false }
        guard stage == .times, let selected, SpotRoute.drawsLine(selected) else { return true }
        return offline || lost != nil || failed.contains(selected) || results.askedLines.contains(selected)
            || results.answers[selected] == .unavailable
    }

    /// 着く時刻と光の一言の時刻帯（決まりは `SpotRoute.zone`）
    var zone: TimeZone { SpotRoute.zone(target, found: found?.item.timeZone) }

    /// 見本の間は、時計も見本
    func now() -> Date { fixture?.now ?? Date() }

    // MARK: - 出入り

    func appear() {
        onScreen = true
        refresh()
    }

    /// 画面を離れた。問い合わせも、マップを開く準備も止める
    func disappear() {
        onScreen = false
        loop?.cancel()
        openTask?.cancel()
    }

    /// 位置と電波の様子が替わった
    func update(place next: SpotRoute.Place, offline nextOffline: Bool, now: Date = Date()) {
        guard fixture == nil else { return }
        if offline != nextOffline {
            offline = nextOffline
            // 電波が戻ったら、読めなかった分から続ける
            if !nextOffline { failed = [] }
        }
        switch next {
        case .at(let c):
            lost = nil
            start(from: c, now: now)
        case .notAsked, .denied:
            if origin == nil {
                if place != next { place = next }
            } else if isStale(now: now) {
                forget(next)
            } else if lost != next {
                lost = next
            }
        case .checking, .locating, .failed:
            // 取り直している間・取り直しに失敗したときは、出している時間を消さない（許可はあるので、続きは聞いてよい）
            if lost != nil { lost = nil }
            if origin == nil, place != next { place = next }
        }
        forgetIfNothingToShow()
        refresh()
    }

    private func start(from next: Photo.Coords, now: Date) {
        let same = origin.map { Self.cell($0) == Self.cell(next) } ?? false
        // 圏外の間は、古くなっても作り直さない（聞き直せず、出していた時間が消えるだけ）
        if same, offline || !isStale(now: now) { return }
        place = .at(next)
        failed = []
        let kept = usesMemo(from: next) ? Self.memo.entry(slug: target.key, origin: next, now: now) : nil
        results = kept?.value ?? SpotRoute.Results()
        startedAt = kept?.at ?? now
    }

    /// 控えを使うか。歩ける近さでは使わない（同じ約1kmの升目の中で歩いて近づいただけで、徒歩の時間が大きく替わる）
    private func usesMemo(from origin: Photo.Coords) -> Bool {
        TravelDistance.kilometers(from: origin, to: target.coords) > TripTravel.walkFirstKm
    }

    /// 出している時間を忘れて、「現在地を使う」か「設定を開く」の形へ移る。動いている問い合わせは止める
    private func forget(_ next: SpotRoute.Place) {
        loop?.cancel()
        place = next
        lost = nil
        results = SpotRoute.Results()
        failed = []
    }

    /// 許可が無くなっていて、選んだ手段の答えもまだ無い: もう聞けないので、札だけを残さない。
    /// 圏外で時間が1つも無いときも同じ（電波が戻っても、許可が無ければ時間は出ない）
    private func forgetIfNothingToShow() {
        guard let lost else { return }
        switch stage {
        case .offline: forget(lost)
        case .times:
            if let selected, results.answers[selected] == nil { forget(lost) }
        case .checking, .locating, .needsLocation, .locationFailed, .far: break
        }
    }

    /// 控えの答えが、いま探し直せた地点と別の座標あて（前の回は探し直せず、丸めた座標あてに聞いた）なら、捨てて聞き直す。
    /// 探し直せなかった回（時間切れ、弱い電波）は捨てない: 控えの方が、同じか正しい行き先あて。
    /// 聞き直せない間（圏外、許可が無くなった）も、出している時間を残す
    private func dropAnswersToElsewhere() {
        guard found != nil, !offline, lost == nil, let to = results.askedTo, to != destination else { return }
        results = SpotRoute.Results()
        failed = []
        startedAt = Date()
    }

    private static func cell(_ c: Photo.Coords) -> String { SpotArrival.DriveMemo.key(slug: "", origin: c) }

    /// 出している時間が古いか（開いたまま置いて戻ってきた）。古ければ画面が位置を取り直す
    func isStale(now: Date) -> Bool {
        fixture == nil && origin != nil && now.timeIntervalSince(startedAt) >= SpotArrival.DriveMemo.lifetime
    }

    func pick(_ mode: SpotRoute.Mode) {
        picked = mode
        forgetIfNothingToShow()
        refresh()
    }

    func retry() {
        forgetIfNothingToShow()
        guard lost == nil else { return }
        failed = []
        refresh()
    }

    // MARK: - 聞く

    /// 聞くことが残っていれば続ける。もう動いていれば何もしない（動いている回が、次に聞くことを毎回見直す）
    private func refresh() {
        guard fixture == nil else { return }
        dropAnswersToElsewhere()
        guard onScreen, loop == nil, !offline, !searched || nextAsk != nil else { return }
        isAsking = true
        loop = Task { [weak self] in await self?.run() }
    }

    private var nextAsk: SpotRoute.Ask? {
        guard stage == .times, !offline, lost == nil, let selected else { return nil }
        return SpotRoute.nextAsk(selected: selected, results: results, failed: failed)
    }

    private func run() async {
        if !searched {
            let match = await asks.match(target)
            if !Task.isCancelled {
                found = match
                searched = true
                dropAnswersToElsewhere()
            }
        }
        while !Task.isCancelled, let ask = nextAsk {
            if let left = asks.wait() {
                isWaiting = true
                try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000) + 1)
                isWaiting = false
                continue
            }
            let began = startedAt, from = origin
            await answer(ask) { [weak self] in
                // 聞いている間に離れた・出発点が替わった答えは使わない
                !Task.isCancelled && self?.startedAt == began && self?.origin == from
            }
            try? await Task.sleep(nanoseconds: asks.gap)
        }
        isWaiting = false
        isAsking = false
        loop = nil
        // 止めた直後に開き直した回は、ここから続ける
        if onScreen, Task.isCancelled { refresh() }
    }

    private func answer(_ ask: SpotRoute.Ask, isCurrent: () -> Bool) async {
        // 探し直せなかった回は、控えの答えと同じ座標あてになる（1つの控えに、2つの行き先あての答えを混ぜない）
        let destination = self.destination
        let to = CLLocationCoordinate2D(latitude: destination.lat, longitude: destination.lng)
        let asks = self.asks
        switch ask {
        case .time(let mode):
            let outcome = await AsyncTimeout.firstWithin(seconds: asks.timeout) { await asks.time(to, mode) }
            guard isCurrent() else { return }
            take(outcome ?? .failedNetwork, mode: mode)
        case .line(let mode):
            let outcome = await AsyncTimeout.firstWithin(seconds: asks.timeout) { await asks.line(to, mode) }
            guard isCurrent() else { return }
            switch outcome ?? .failed(.failedNetwork) {
            case .route(let route):
                results.askedLines.insert(mode)
                results.lines[mode] = SpotRoute.Results.Line(points: route.points, meters: route.meters)
                // もう出している時間は替えない（選んだ途端に札の数が変わらないように）
                if results.seconds(mode) == nil { set(route.seconds, mode: mode) }
            case .failed(.answer(let answer)):
                results.askedLines.insert(mode)
                if results.answers[mode] == nil { results.answers[mode] = answer }
            case .failed(let outcome):
                take(outcome, mode: mode)
            }
        }
        results.askedTo = destination
        remember()
    }

    private func take(_ outcome: TravelEstimator.Outcome, mode: SpotRoute.Mode) {
        switch outcome {
        case .answer(.seconds(let s)): set(s, mode: mode)
        case .answer(.unavailable): results.answers[mode] = .unavailable
        case .throttled: asks.noteThrottled()
        case .failedNetwork, .failedServer: failed.insert(mode)
        }
    }

    private func set(_ seconds: Int, mode: SpotRoute.Mode) {
        results.answers[mode] = .seconds(seconds)
        if mode == .automobile, let slug = target.slug, let origin {
            SpotDirections.noteDrive(seconds, slug: slug, origin: origin)
        }
    }

    private func remember() {
        guard let origin, usesMemo(from: origin) else { return }
        Self.memo.store(results, slug: target.key, origin: origin, at: startedAt)
    }

    // MARK: - Apple のマップで開く

    /// 選んでいる手段で Apple のマップを開く。時間を出していないときは、手段をマップに任せる
    func openMaps() {
        guard fixture == nil, !isOpening else { return }
        isOpening = true
        let mode = stage == .times ? selected : nil
        // 探し終えていれば（見つからなくても）、もう探さない
        let searches = !offline && !searched
        // 探すときの中心は索引の座標。探さないときは、地図のピンと同じ所へ渡す
        let coords = searches ? target.coords : destination
        openTask = Task { [weak self] in
            guard let self else { return }
            await SpotDirections.openDirections(name: target.name, coords: coords, found: found, searches: searches,
                                                mode: mode, stillWanted: { self.onScreen })
            isOpening = false
        }
    }
}
