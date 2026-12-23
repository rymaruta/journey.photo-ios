import XCTest
@testable import JourneyPhoto

/// 経路の画面（2026-12-23）の決まり: 何を出すか、聞く順、着く時刻、何時までに出るか、距離
final class SpotRouteTests: XCTestCase {

    private let target = Photo.Coords(lat: 36.13, lng: 138.04)
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func band() throws -> SpotDayBand {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-07T03:00:00Z"))
        return try XCTUnwrap(SpotDayBand.make(country: "日本", timeZone: nil, lat: target.lat, lng: target.lng, now: now))
    }

    private func at(_ band: SpotDayBand, _ minute: Int) -> Date { band.dayStart.addingTimeInterval(TimeInterval(minute * 60)) }

    // MARK: - 手段

    func testFirstModeByDistance() {
        XCTAssertEqual(SpotRoute.firstMode(kilometers: 1.5), .walking)
        XCTAssertEqual(SpotRoute.firstMode(kilometers: 1.6), .automobile)
    }

    // MARK: - 何を出すか

    func testStageAsksOnlyWhenItCanKnow() {
        let near = SpotRoute.Place.at(Photo.Coords(lat: 35.86, lng: 137.75))
        func stage(_ place: SpotRoute.Place, offline: Bool = false, hasTimes: Bool = false) -> SpotRoute.Stage {
            SpotRoute.stage(place: place, offline: offline, hasTimes: hasTimes, target: target)
        }
        XCTAssertEqual(stage(.checking), .checking, "許可が分かる前に、時間の札や「現在地を使う」を一瞬見せる")
        XCTAssertEqual(stage(.notAsked), .needsLocation(denied: false))
        XCTAssertEqual(stage(.denied), .needsLocation(denied: true))
        XCTAssertEqual(stage(.failed), .locationFailed)
        XCTAssertEqual(stage(near), .times)
        XCTAssertEqual(stage(near, offline: true, hasTimes: true), .times, "途中で圏外になって、出ていた時間が消える")
        guard case .offline(let km?) = stage(near, offline: true) else { return XCTFail("圏外の直線の距離が無い") }
        XCTAssertEqual(km, 40, accuracy: 3)
        XCTAssertEqual(stage(.denied, offline: true), .offline(nil))
        // 海外から: 圏外でも電波があっても、聞かずに直線の距離
        let paris = SpotRoute.Place.at(Photo.Coords(lat: 48.86, lng: 2.35))
        for offline in [false, true] {
            guard case .far(let km) = stage(paris, offline: offline) else { return XCTFail("遠い所を聞こうとする") }
            XCTAssertGreaterThan(km, TripTravel.longKm)
        }
    }

    func testPlaceFollowsPermission() {
        XCTAssertEqual(SpotRoute.place(access: nil, state: .idle), .checking)
        XCTAssertEqual(SpotRoute.place(access: .notAsked, state: .idle), .notAsked)
        XCTAssertEqual(SpotRoute.place(access: .denied, state: .idle), .denied)
        XCTAssertEqual(SpotRoute.place(access: .allowed, state: .idle), .locating)
        XCTAssertEqual(SpotRoute.place(access: .notAsked, state: .asking), .notAsked, "許可の窓の後ろで画面が替わる")
        XCTAssertEqual(SpotRoute.place(access: .allowed, state: .located(latitude: 1, longitude: 2)),
                       .at(Photo.Coords(lat: 1, lng: 2)))
    }

    // MARK: - 聞く順

    /// 選んだ手段の道すじ → 残りの時間。電車の道すじは聞かない。聞き終えたら nil
    func testAsksSelectedLineFirstThenOtherTimes() {
        var r = SpotRoute.Results()
        XCTAssertEqual(SpotRoute.nextAsk(selected: .automobile, results: r, failed: []), .line(.automobile))
        r.askedLines = [.automobile]
        r.answers[.automobile] = .seconds(100)
        XCTAssertEqual(SpotRoute.nextAsk(selected: .automobile, results: r, failed: []), .time(.transit))
        r.answers[.transit] = .unavailable
        XCTAssertEqual(SpotRoute.nextAsk(selected: .automobile, results: r, failed: []), .time(.walking))
        r.answers[.walking] = .seconds(900)
        XCTAssertNil(SpotRoute.nextAsk(selected: .automobile, results: r, failed: []), "聞き終えたのに、まだ聞く")
        XCTAssertNil(SpotRoute.nextAsk(selected: .transit, results: r, failed: []), "電車の道すじを聞こうとする")
        // 徒歩に替えたら、徒歩の道すじだけ足す
        XCTAssertEqual(SpotRoute.nextAsk(selected: .walking, results: r, failed: []), .line(.walking))
        // 道が無いと分かっている・読めなかった手段は、聞き直さない
        r.answers[.walking] = .unavailable
        XCTAssertNil(SpotRoute.nextAsk(selected: .walking, results: r, failed: []))
        XCTAssertEqual(SpotRoute.nextAsk(selected: .walking, results: SpotRoute.Results(), failed: [.walking, .automobile]),
                       .time(.transit))
    }

    // MARK: - 着く時刻

    /// 光のある間は、観光スポットの頁と同じ文
    func testArrivalSaysTheSameAsTheSpotPage() throws {
        let band = try band()
        let now = at(band, band.sunset - 45 - 72)
        let a = SpotRoute.arrival(band: band, zone: tokyo, now: now, seconds: 72 * 60)
        let line = try XCTUnwrap(SpotArrival.line(band: band, now: now, travelSeconds: 72 * 60))
        XCTAssertEqual(a, SpotRoute.Arrival(headline: line.headline, detail: line.detail))
        XCTAssertTrue(a.headline.contains(band.clock(band.sunset - 45)))
    }

    /// 頁が黙る夜も、着く時刻は出す。明日、その先は日を添える
    func testArrivalAtNightAndLater() throws {
        let band = try band()
        let night = at(band, 21 * 60)
        XCTAssertNil(SpotArrival.line(band: band, now: night, travelSeconds: 3600), "前提: 頁は何も言わない")
        let a = SpotRoute.arrival(band: band, zone: tokyo, now: night, seconds: 70 * 60)
        XCTAssertEqual(a.headline, L("いま出ると 22:10 に着きます", "Leave now and arrive at 22:10"))
        XCTAssertEqual(a.detail, band.status(at: 21 * 60))
        XCTAssertNotNil(a.detail)
        XCTAssertEqual(SpotRoute.arrival(band: band, zone: tokyo, now: night, seconds: 4 * 3600).headline,
                       L("いま出ると 明日 1:00 に着きます", "Leave now and arrive at 1:00 tomorrow"))
        XCTAssertEqual(SpotRoute.arrival(band: nil, zone: tokyo, now: night, seconds: 40 * 3600).headline,
                       L("いま出ると 12月9日 13:00 に着きます", "Leave now and arrive at 13:00 on December 9"))
        // 時刻はその土地の時計
        let paris = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        XCTAssertEqual(SpotRoute.arrival(band: nil, zone: paris, now: night, seconds: 3600).headline,
                       L("いま出ると 14:00 に着きます", "Leave now and arrive at 14:00"))
    }

    // MARK: - 何時までに出るか

    func testLeaveByOnlyWhileStillPossible() throws {
        let band = try band()
        let latest = band.sunset - 72
        let clock = band.clock(latest)
        let text = L("\(clock) までに出ると、日の入りに間に合います", "Leave by \(clock) to be there for sunset")
        XCTAssertEqual(SpotRoute.leaveBy(band: band, now: at(band, latest - 1), seconds: 72 * 60, mode: .automobile), text)
        XCTAssertNil(SpotRoute.leaveBy(band: band, now: at(band, latest), seconds: 72 * 60, mode: .automobile),
                     "もう間に合わない時刻を言う")
        XCTAssertNil(SpotRoute.leaveBy(band: nil, now: at(band, 600), seconds: 60, mode: .automobile))
        // 端数は切り上げる: 72分1秒なら1分早く出る
        XCTAssertEqual(SpotRoute.leaveBy(band: band, now: at(band, 600), seconds: 72 * 60 + 1, mode: .walking)?
            .contains(band.clock(latest - 1)), true)
        // 電車は「いま出たとき」の時間なので、あとの時刻を約束しない
        XCTAssertNil(SpotRoute.leaveBy(band: band, now: at(band, 600), seconds: 72 * 60, mode: .transit))
    }

    // MARK: - 距離と言葉

    func testDistances() {
        XCTAssertEqual(SpotRoute.roadLine(meters: 58_200), L("道のりは 58 km", "Distance: 58 km"))
        XCTAssertEqual(SpotRoute.roadLine(meters: 5_840), L("道のりは 5.8 km", "Distance: 5.8 km"))
        XCTAssertEqual(SpotRoute.roadLine(meters: 9_960), L("道のりは 10 km", "Distance: 10 km"))
        XCTAssertEqual(SpotRoute.roadLine(meters: 846), L("道のりは 850 m", "Distance: 850 m"))
        XCTAssertEqual(SpotRoute.roadLine(meters: 996), L("道のりは 1.0 km", "Distance: 1.0 km"))
        XCTAssertEqual(SpotRoute.straightLine(57.6), L("直線で 58 km です", "58 km in a straight line"))
        XCTAssertEqual(SpotRoute.straightLine(0.4), L("直線で 1 km 以内です", "Within 1 km in a straight line"))
    }

    /// 出せないときは、必ず何が分からないかと次の一手を言う。中黒を使わない
    func testEveryDeadEndSaysWhy() {
        let stages: [SpotRoute.Stage] = [.needsLocation(denied: false), .needsLocation(denied: true), .locationFailed,
                                         .offline(58), .offline(nil), .far(9700)]
        var all = stages.compactMap { SpotRoute.words($0) }
        XCTAssertEqual(all.count, stages.count)
        for mode in SpotRoute.modes {
            for trouble in [SpotRoute.Trouble.offline, .busy, .failed, .noWay] { all.append(SpotRoute.words(trouble, mode: mode)) }
        }
        for words in all {
            XCTAssertFalse(words.headline.isEmpty || words.detail?.isEmpty != false, words.headline)
            XCTAssertFalse((words.headline + (words.detail ?? "")).contains("・"), words.headline)
        }
        XCTAssertEqual(Set(SpotRoute.modes.map { SpotRoute.words(.noWay, mode: $0).headline }).count, 3)
        XCTAssertEqual(SpotRoute.startTitle(.automobile), SpotRoute.startTitle(.walking))
        XCTAssertNotEqual(SpotRoute.startTitle(.transit), SpotRoute.startTitle(.walking))
    }

    /// 出荷物では見本が出ない側（引数なし）
    func testFixtureIsOffByDefault() throws {
        XCTAssertNil(SpotRouteFixture.current)
        let spot = try XCTUnwrap(SpotRouteFixture.spot)
        XCTAssertNotNil(spot.coords)
    }
}
