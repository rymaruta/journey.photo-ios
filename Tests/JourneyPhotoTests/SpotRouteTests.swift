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
        // 圏外でも、位置が無い人には「現在地を使う」「設定を開く」「もう一度」を出す。
        // 「電波が戻ると出ます」とは言わない（電波が戻っても、位置が無ければ出ない）。許可して位置が取れれば、上の直線の距離に進む
        XCTAssertEqual(stage(.notAsked, offline: true), .needsLocation(denied: false))
        XCTAssertEqual(stage(.denied, offline: true), .needsLocation(denied: true))
        XCTAssertEqual(stage(.failed, offline: true), .locationFailed)
        XCTAssertEqual(stage(.locating, offline: true), .locating)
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
        XCTAssertEqual(SpotRoute.place(access: .allowed, state: .locating), .locating)
        XCTAssertEqual(SpotRoute.place(access: .allowed, state: .failed), .failed)
    }

    /// 許可を先に見る。許可が無くなったら（「1度だけ許可」が切れた、設定で切った、設定で「次回確認」にした）、
    /// 前に取れた位置や、前に断られた印が残っていても、今の許可の形にする
    func testPlaceLooksAtPermissionFirst() {
        let located = CurrentLocation.State.located(latitude: 1, longitude: 2)
        // 「1度だけ許可」が切れた: 取れていた位置を使い続けない
        XCTAssertEqual(SpotRoute.place(access: .notAsked, state: located), .notAsked)
        XCTAssertEqual(SpotRoute.place(access: .notAsked, state: .locating), .notAsked)
        XCTAssertEqual(SpotRoute.place(access: .notAsked, state: .failed), .notAsked)
        // 断っていた人が設定で「次回確認」にして戻った: 「設定を開く」のままにしない（押すと許可の窓と設定が同時に開く）
        XCTAssertEqual(SpotRoute.place(access: .notAsked, state: .denied), .notAsked)
        // 設定で切った
        XCTAssertEqual(SpotRoute.place(access: .denied, state: located), .denied)
        XCTAssertEqual(SpotRoute.place(access: .denied, state: .failed), .denied)
        XCTAssertEqual(SpotRoute.place(access: .denied, state: .denied), .denied)
        // 許可の様子がまだ分からない間（知らせの前）は、今までどおり位置の様子で決める
        XCTAssertEqual(SpotRoute.place(access: nil, state: located), .at(Photo.Coords(lat: 1, lng: 2)))
        XCTAssertEqual(SpotRoute.place(access: nil, state: .denied), .denied)
        XCTAssertEqual(SpotRoute.place(access: nil, state: .asking), .notAsked)
    }

    // MARK: - 時刻帯

    /// 国の分からない行き先を日本と決めない: 時刻帯の名前 → 国の表 → （国が無ければ）Apple の地点 → 端末の時計
    func testZoneNeverAssumesJapan() throws {
        let paris = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let device = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        func zone(country: String? = nil, name: String? = nil, found: TimeZone? = nil) -> String {
            SpotRoute.zone(SpotRoute.Target(name: "x", coords: target, country: country, timeZone: name),
                           found: found, device: device).identifier
        }
        XCTAssertEqual(zone(), "Europe/London", "国の分からない行き先を日本時間で言う")
        XCTAssertEqual(zone(country: " "), "Europe/London")
        XCTAssertEqual(zone(found: paris), "Europe/Paris")
        XCTAssertEqual(zone(name: "America/New_York", found: paris), "America/New_York")
        XCTAssertEqual(zone(name: "EST", found: paris), "Europe/Paris", "読めない名前で止まる")
        // 国が分かれば今までどおり、国の表。Apple の地点の時刻帯は見ない
        XCTAssertEqual(zone(country: "日本", found: paris), "Asia/Tokyo")
        XCTAssertEqual(zone(country: "アメリカ", found: paris), "Europe/London")
        XCTAssertEqual(zone(country: "アメリカ", name: "America/New_York"), "America/New_York")
    }

    /// 光の一言の帯も、着く時刻と同じ時刻帯から作る。国は分かるのに時刻帯が決まらない行き先には、今までどおり作らない
    func testBandUsesTheSameZone() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-07T09:00:00Z"))
        let coords = Photo.Coords(lat: 48.86, lng: 2.35)
        let paris = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let unknown = SpotRoute.Target(name: "x", coords: coords)
        let band = try XCTUnwrap(SpotRoute.band(unknown, zone: paris, now: now))
        XCTAssertEqual(band.timeZone, paris)
        XCTAssertEqual(band.sunset / 60, 16, "日の入りが、その土地の時計でない")
        // 名前が「地域/都市」でない時刻帯（端末の時計が GMT など）でも、日本に倒れない
        let gmt = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        XCTAssertEqual(SpotRoute.band(unknown, zone: gmt, now: now)?.timeZone, gmt)
        XCTAssertNil(SpotRoute.band(SpotRoute.Target(name: "x", coords: coords, country: "アメリカ"), zone: paris, now: now))
        let japan = SpotRoute.Target(name: "x", coords: target, country: "日本")
        XCTAssertEqual(SpotRoute.band(japan, zone: tokyo, now: now),
                       SpotDayBand.make(country: "日本", timeZone: nil, lat: target.lat, lng: target.lng, now: now))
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
        XCTAssertEqual(SpotRoute.roadLine(meters: 58_200), L("道のりは 58km", "Distance: 58 km"))
        XCTAssertEqual(SpotRoute.roadLine(meters: 5_840), L("道のりは 5.8km", "Distance: 5.8 km"))
        XCTAssertEqual(SpotRoute.roadLine(meters: 9_960), L("道のりは 10km", "Distance: 10 km"))
        XCTAssertEqual(SpotRoute.roadLine(meters: 846), L("道のりは 850m", "Distance: 850 m"))
        XCTAssertEqual(SpotRoute.roadLine(meters: 996), L("道のりは 1.0km", "Distance: 1.0 km"))
        XCTAssertEqual(SpotRoute.straightLine(57.6), L("直線で 58km です", "58 km in a straight line"))
        XCTAssertEqual(SpotRoute.straightLine(0.4), L("直線で 1km 以内です", "Within 1 km in a straight line"))
    }

    /// 地図の画面を渡す先は、アプリの下のタブ「マップ」と取り違えない名前で言う（「新しくなったこと」の文は `WhatsNewTests`）
    func testNamesAppleMaps() throws {
        var all = [SpotRoute.openMaps, SpotRoute.transitNote] + SpotRoute.modes.map { SpotRoute.startTitle($0) }
        all.append(try XCTUnwrap(SpotRoute.words(.far(9700))?.detail))
        all += SpotRoute.modes.compactMap { SpotRoute.words(.noWay, mode: $0).detail }
        for text in all {
            XCTAssertTrue(text.contains("Apple のマップ"), text)
            XCTAssertFalse(text.replacingOccurrences(of: "Apple のマップ", with: "").contains("マップ"), text)
        }
    }

    /// 手段の呼び名は旅行プランと同じ。Apple の公共交通はバスや船も含むので「電車」と言い切らない
    func testModeNamesMatchTheTripPlan() throws {
        for mode in SpotRoute.modes { XCTAssertEqual(SpotRoute.label(mode), mode.label) }
        for text in [SpotRoute.words(.needsLocation(denied: false))?.detail, SpotRoute.words(.needsLocation(denied: true))?.detail] {
            XCTAssertTrue(try XCTUnwrap(text).contains("車や電車、歩きでの時間"), text ?? "")
        }
        XCTAssertEqual(SpotRoute.words(.noWay, mode: .transit).headline,
                       L("電車やバスでの時間が分かりません", "No transit times found"))
    }

    /// 案内を約束するのは、時間を出しているときだけ。位置を待っている間に押すと、手段を渡さずに開く
    func testMapsTitlePromisesDirectionsOnlyWithTimes() {
        for mode in SpotRoute.modes {
            XCTAssertEqual(SpotRoute.mapsTitle(.locating, mode: mode, trouble: nil), SpotRoute.openMaps)
            XCTAssertEqual(SpotRoute.mapsTitle(.times, mode: mode, trouble: nil), SpotRoute.startTitle(mode))
            XCTAssertEqual(SpotRoute.mapsTitle(.times, mode: mode, trouble: .noWay), SpotRoute.openMaps)
        }
    }

    /// 出せないときは、必ず何が分からないかと次の一手を言う。中黒を使わない
    func testEveryDeadEndSaysWhy() {
        let stages: [SpotRoute.Stage] = [.needsLocation(denied: false), .needsLocation(denied: true), .locationFailed,
                                         .offline(58), .far(9700)]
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

    /// 縦に積む札は、1行か2段かを時間の長さで替えない: いちばん長い時間の分の幅を、調べている間も短い時間でも取っておく
    func testStackedTileKeepsItsShapeWhenTheTimeArrives() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Common/SpotRouteView.swift")
        let from = try XCTUnwrap(view.range(of: "ViewThatFits(in: .horizontal)"))
        let to = try XCTUnwrap(view.range(of: "VStack(alignment: .leading", range: from.upperBound..<view.endIndex))
        let row = String(view[from.upperBound..<to.lowerBound])
        XCTAssertTrue(row.contains("timeText(SpotRoute.duration(SpotRoute.widestSeconds)"), "1行の形が、出ている時間の幅だけで決まる")
        XCTAssertTrue(row.contains(".opacity(0)"), "幅を取るだけの字が見える")
    }

    /// 出荷物では見本が出ない側（引数なし）
    func testFixtureIsOffByDefault() throws {
        XCTAssertNil(SpotRouteFixture.current)
        let spot = try XCTUnwrap(SpotRouteFixture.spot)
        XCTAssertNotNil(spot.coords)
    }
}
