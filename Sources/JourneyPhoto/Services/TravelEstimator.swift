import Combine
import Foundation
import MapKit

/// 移動の見込みを Apple の地図に聞く（`MKDirections.calculateETA`・2026-11-10 札 #521）。
///
/// 🔴 **聞きすぎない。** Apple の文書: 短い間に多く聞くと `loadingThrottled` で断られる。だから
/// - 聞くのは**開いているプランの区間だけ**（日程の画面が頼んだ区間）
/// - **1つずつ**（前の答えが返ってから次）。間を少し空ける
/// - **同じ区間・同じ手段は控えを使う**（アプリを開いている間だけ。端末にもサーバーにも残さない）
/// - `loadingThrottled` が来たら、その回の残りは聞かずに止める（画面は「少し待ってから開き直すと出ます」）
///
/// 旅行プランは今いる場所を使わない（送るのは日程の場所の座標だけ）。今いる場所からの時間と道すじは経路の画面だけが聞く（`Origin.here`）。料金の口は使わない（アプリの MapKit）
@MainActor
final class TravelEstimator: ObservableObject {

    static let shared = TravelEstimator()

    enum Answer: Equatable {
        case seconds(Int)
        /// 返らない（路線が無い・遠いなど）
        case unavailable
    }

    /// 区間の鍵 → 手段 → 答え
    @Published private(set) var answers: [String: [TripTravel.Mode: Answer]] = [:]
    /// 断られて止めている（`loadingThrottled`）
    @Published private(set) var throttled = false
    /// 公共交通の見込みを聞くか（`TripTravel.modes`）。
    ///
    /// **段0の Mac の試験で確かめた（2026-11-10・run 962・`MapETAProbeTests`）**: シミュレーターから日本の区間で
    /// 公共交通（`.transit`）の見込みが返った。金沢駅 → 東尋坊 車 4290 秒・歩き 76270 秒・公共交通 5324 秒、
    /// 金沢駅 → 兼六園 車 659 秒・歩き 2654 秒・公共交通 1234 秒（失敗は0件）。地方の路線バスの区間までは確かめていない
    nonisolated static let transitAvailable = true

    private var queue: [(leg: TripTravel.Leg, mode: TripTravel.Mode)] = []
    private var running = false
    private var throttledAt: Date?

    /// 間（秒）。続けて聞かない
    static let gapNanoseconds: UInt64 = 300_000_000
    /// 断られたあと、もう一度聞いてよくなるまで（秒）
    private static let throttleCooldown: TimeInterval = 60

    /// その区間の、返った答え（聞いていない手段は入らない）
    func results(for leg: TripTravel.Leg) -> [TripTravel.Mode: Int] {
        var out: [TripTravel.Mode: Int] = [:]
        for (mode, answer) in answers[leg.key] ?? [:] {
            if case .seconds(let s) = answer { out[mode] = s }
        }
        return out
    }

    /// 返った見込み（先に出す手段の順・最大2つ）。日程の画面と「旅のいま」で同じ引き方にする
    func estimates(for leg: TripTravel.Leg) -> [TripTravel.Estimate] {
        TripTravel.shown(TripTravel.modes(for: leg, transitAvailable: Self.transitAvailable), results: results(for: leg))
    }

    /// その区間で聞く手段を全部聞き終えたか
    func isSettled(_ leg: TripTravel.Leg) -> Bool {
        isSettled(leg, modes: TripTravel.modes(for: leg, transitAvailable: Self.transitAvailable))
    }

    /// 聞き終えたか（返らなかった手段も含めて、頼んだ手段が全部そろった）
    func isSettled(_ leg: TripTravel.Leg, modes: [TripTravel.Mode]) -> Bool {
        let got = answers[leg.key] ?? [:]
        return modes.allSatisfy { got[$0] != nil }
    }

    /// 頼む。控えにある・もう並んでいる区間は聞かない
    func request(_ legs: [TripTravel.Leg]) {
        guard waitSeconds() == nil else { return }
        // 長い移動（国をまたぐ・国が分からないまま 500km 以上）は聞かない（返らない・意味の無い距離・2026-11-11）
        for leg in legs where !TripTravel.skipsDirections(leg) {
            for mode in TripTravel.modes(for: leg, transitAvailable: Self.transitAvailable) {
                guard answers[leg.key]?[mode] == nil,
                      !queue.contains(where: { $0.leg.key == leg.key && $0.mode == mode }) else { continue }
                queue.append((leg, mode))
            }
        }
        guard !running else { return }
        running = true
        Task { await drain() }
    }

    /// 断られて止めている残りの秒。もう聞いてよければ nil（印も下ろす）。経路の画面（`SpotRouteModel`）も同じ止め方をする
    func waitSeconds(now: Date = Date()) -> TimeInterval? {
        guard throttled, let at = throttledAt else { return nil }
        let left = Self.throttleCooldown - now.timeIntervalSince(at)
        guard left <= 0 else { return left }
        throttled = false
        throttledAt = nil
        return nil
    }

    /// 断られた。どの画面が断られても、アプリ全体でしばらく聞かない
    func noteThrottled(now: Date = Date()) {
        throttled = true
        throttledAt = now
    }

    private func drain() async {
        defer { running = false }
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if answers[next.leg.key]?[next.mode] != nil { continue }
            let result = await Self.ask(next.leg, mode: next.mode)
            switch result {
            case .answer(let answer):
                answers[next.leg.key, default: [:]][next.mode] = answer
            case .throttled:
                noteThrottled()
                queue.removeAll()
                return
            case .failedServer:
                answers[next.leg.key, default: [:]][next.mode] = .unavailable
            case .failedNetwork:
                // 通信の失敗は「返らない」と決めない（控えに入れず、次に開いたときに聞き直す）
                continue
            }
            try? await Task.sleep(nanoseconds: Self.gapNanoseconds)
        }
    }

    /// `failedServer` は、通信のほかの失敗（Apple の側、現在地が取れないなど）。旅行プランでは「返らない」として扱い（今までどおり）、
    /// 経路の画面では「道が無い」と言わずに「もう一度」を出す
    enum Outcome: Equatable { case answer(Answer), throttled, failedNetwork, failedServer }

    /// 出発点
    enum Origin {
        case at(CLLocationCoordinate2D)
        /// 今いる場所。`MKMapItem.forCurrentLocation()` を渡し、丸めない位置は MapKit が端末から取って Apple の地図に渡す
        /// （アプリが自分で取るのは km 級の位置だけ）。返った道すじは今いる場所から始まる線なので、
        /// 描くためにメモリの中だけで持ち、保存も送信もしない
        case here
    }

    /// 道すじ（経路の画面・`SpotRouteModel`）
    struct Route {
        let seconds: Int
        let meters: Double
        let points: [Photo.Coords]
    }

    enum RouteOutcome { case route(Route), failed(Outcome) }

    private static func ask(_ leg: TripTravel.Leg, mode: TripTravel.Mode) async -> Outcome {
        await eta(from: coordinate(leg.from.coords), to: coordinate(leg.to.coords), mode: mode)
    }

    /// 1区間の到着見込みを1回だけ聞く（旅行プランの区間、観光スポットの頁の「着く頃の光」、経路の画面で共通）
    static func eta(from source: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D,
                    mode: TripTravel.Mode) async -> Outcome {
        await eta(from: .at(source), to: destination, mode: mode)
    }

    /// - Parameter untilArrival: 移動の時間ではなく、**今から着くまで**の時間で返す（公共交通で、発車までの待ちを入れる）。
    ///   経路の画面の「いま出ると 15:53 に着きます」だけが使う
    static func eta(from origin: Origin, to destination: CLLocationCoordinate2D, mode: TripTravel.Mode,
                    untilArrival: Bool = false) async -> Outcome {
        let request = MKDirections.Request()
        fill(request, from: origin, to: destination, mode: mode)
        do {
            let eta = try await MKDirections(request: request).calculateETA()
            let travel = eta.expectedTravelTime
            let seconds = Int(untilArrival && mode == .transit
                ? secondsUntilArrival(travel: travel, arrival: eta.expectedArrivalDate, now: Date()) : travel)
            return .answer(seconds > 0 ? .seconds(seconds) : .unavailable)
        } catch {
            return failure(error)
        }
    }

    /// 公共交通の、今から着くまでの秒。次の便の発車が今とは限らないので、着く時刻までの差のほうが長ければそちらを使う。
    /// 差が負、または24時間を超えるときは、おかしな値として移動の時間のままにする。
    ///
    /// ⚠️ **本物の値は未確認**（2026-12-23）。`expectedTravelTime` に発車までの待ちが入っているかは Linux では分からない。
    /// どちらでも正しくなる形にしてある。記録用の試験（`MapETAProbeTests`）で確かめる
    nonisolated static func secondsUntilArrival(travel: TimeInterval, arrival: Date, now: Date) -> TimeInterval {
        let wait = arrival.timeIntervalSince(now)
        guard wait >= 0, wait <= 24 * 60 * 60 else { return travel }
        return max(travel, wait)
    }

    /// 道すじを1回だけ聞く。2つ以上返っても1つ目だけ使う。公共交通は道すじが返らないので聞かない（`SpotRoute.drawsLine`）
    static func route(from origin: Origin, to destination: CLLocationCoordinate2D, mode: TripTravel.Mode) async -> RouteOutcome {
        let request = MKDirections.Request()
        fill(request, from: origin, to: destination, mode: mode)
        do {
            let response = try await MKDirections(request: request).calculate()
            guard let first = response.routes.first, first.expectedTravelTime >= 1 else { return .failed(.answer(.unavailable)) }
            var points = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                                                  count: first.polyline.pointCount)
            first.polyline.getCoordinates(&points, range: NSRange(location: 0, length: points.count))
            return .route(Route(seconds: Int(first.expectedTravelTime), meters: first.distance,
                                points: points.map { Photo.Coords(lat: $0.latitude, lng: $0.longitude) }))
        } catch {
            return .failed(failure(error))
        }
    }

    /// 地点は中で作る（作りたての地点だけを地図の係へ渡す・Swift 6 の受け渡しの決まり。アクタに属さない関数で埋める）
    private nonisolated static func fill(_ request: MKDirections.Request, from origin: Origin,
                                         to destination: CLLocationCoordinate2D, mode: TripTravel.Mode) {
        switch origin {
        case .at(let source): request.source = MKMapItem(placemark: MKPlacemark(coordinate: source))
        case .here: request.source = MKMapItem.forCurrentLocation()
        }
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = transport(mode)
    }

    /// 失敗の読み分け。**「道が無い」と言うのは、Apple の地図がそう答えたときだけ**（道か地点が見つからない）。
    /// ほかの失敗（MapKit が現在地を取れなかったときなど）は、経路の画面で「もう一度」を出せるように分ける
    nonisolated static func failure(_ error: Error) -> Outcome {
        if let mk = error as? MKError {
            switch mk.code {
            case .loadingThrottled: return .throttled
            case .directionsNotFound, .placemarkNotFound: return .answer(.unavailable)
            default: return .failedServer
            }
        }
        return (error as NSError).domain == NSURLErrorDomain ? .failedNetwork : .failedServer
    }

    nonisolated static func transport(_ mode: TripTravel.Mode) -> MKDirectionsTransportType {
        switch mode {
        case .walking: return .walking
        case .automobile: return .automobile
        case .transit: return .transit
        }
    }

    /// Apple のマップを開くときの手段の鍵
    nonisolated static func launchMode(_ mode: TripTravel.Mode) -> String {
        switch mode {
        case .walking: return MKLaunchOptionsDirectionsModeWalking
        case .automobile: return MKLaunchOptionsDirectionsModeDriving
        case .transit: return MKLaunchOptionsDirectionsModeTransit
        }
    }

    private nonisolated static func coordinate(_ c: Photo.Coords) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng)
    }
}
