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
            await TravelEstimator.eta(from: .here, to: $0, mode: $1)
        }
        var line: @MainActor (CLLocationCoordinate2D, SpotRoute.Mode) async -> TravelEstimator.RouteOutcome = {
            await TravelEstimator.route(from: .here, to: $0, mode: $1)
        }
        /// 断られて止めている残りの秒
        var wait: @MainActor () -> TimeInterval? = { TravelEstimator.shared.waitSeconds() }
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

    /// 地図に置く行き先。探し直せれば Apple の地点、だめなら丸めた座標
    var destination: Photo.Coords {
        guard let c = found?.item.placemark.coordinate else { return target.coords }
        return Photo.Coords(lat: c.latitude, lng: c.longitude)
    }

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
        return offline || failed.contains(selected) || results.askedLines.contains(selected)
            || results.answers[selected] == .unavailable
    }

    /// 行き先の時刻帯の名前。国も時刻帯も分からない所（撮影地、地図で押した地点）は、Apple の地点のもの
    var timeZoneName: String? {
        target.timeZone ?? (target.country == nil ? found?.item.timeZone?.identifier : nil)
    }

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
        // 取り直している間・取り直しに失敗したときは、出している時間を消さない
        if case .at(let c) = next { start(from: c, now: now) } else if origin == nil, place != next { place = next }
        refresh()
    }

    private func start(from next: Photo.Coords, now: Date) {
        let same = origin.map { Self.cell($0) == Self.cell(next) } ?? false
        if same, !isStale(now: now) { return }
        place = .at(next)
        failed = []
        let kept = Self.memo.entry(slug: target.key, origin: next, now: now)
        results = kept?.value ?? SpotRoute.Results()
        startedAt = kept?.at ?? now
    }

    private static func cell(_ c: Photo.Coords) -> String { SpotArrival.DriveMemo.key(slug: "", origin: c) }

    /// 出している時間が古いか（開いたまま置いて戻ってきた）。古ければ画面が位置を取り直す
    func isStale(now: Date) -> Bool {
        fixture == nil && origin != nil && now.timeIntervalSince(startedAt) >= SpotArrival.DriveMemo.lifetime
    }

    func pick(_ mode: SpotRoute.Mode) {
        picked = mode
        refresh()
    }

    func retry() {
        failed = []
        refresh()
    }

    // MARK: - 聞く

    /// 聞くことが残っていれば続ける。もう動いていれば何もしない（動いている回が、次に聞くことを毎回見直す）
    private func refresh() {
        guard fixture == nil, onScreen, loop == nil, !offline, !searched || nextAsk != nil else { return }
        isAsking = true
        loop = Task { [weak self] in await self?.run() }
    }

    private var nextAsk: SpotRoute.Ask? {
        guard stage == .times, !offline, let selected else { return nil }
        return SpotRoute.nextAsk(selected: selected, results: results, failed: failed)
    }

    private func run() async {
        if !searched {
            let match = await asks.match(target)
            if !Task.isCancelled {
                found = match
                searched = true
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
        remember()
    }

    private func take(_ outcome: TravelEstimator.Outcome, mode: SpotRoute.Mode) {
        switch outcome {
        case .answer(.seconds(let s)): set(s, mode: mode)
        case .answer(.unavailable): results.answers[mode] = .unavailable
        case .throttled: TravelEstimator.shared.noteThrottled()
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
        guard let origin else { return }
        Self.memo.store(results, slug: target.key, origin: origin, at: startedAt)
    }

    // MARK: - マップで開く

    /// 選んでいる手段で Apple のマップを開く。時間を出していないときは、手段をマップに任せる
    func openMaps() {
        guard fixture == nil, !isOpening else { return }
        isOpening = true
        let mode = stage == .times ? selected : nil
        // 探し終えていれば（見つからなくても）、もう探さない
        let searches = !offline && !searched
        openTask = Task { [weak self] in
            guard let self else { return }
            await SpotDirections.openDirections(name: target.name, coords: target.coords, found: found, searches: searches,
                                                mode: mode, stillWanted: { self.onScreen })
            isOpening = false
        }
    }
}
