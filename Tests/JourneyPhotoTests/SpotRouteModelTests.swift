import MapKit
import XCTest
@testable import JourneyPhoto

/// 経路の画面の問い合わせ: 順、回数、控え、断られたとき、圏外から戻ったとき
@MainActor
final class SpotRouteModelTests: XCTestCase {

    /// 地図の係の代わり。聞かれた順を残す
    private final class Maps {
        var log: [String] = []
        var lines: [SpotRoute.Mode: TravelEstimator.RouteOutcome] = [:]
        var times: [SpotRoute.Mode: TravelEstimator.Outcome] = [
            .automobile: .answer(.seconds(600)), .transit: .answer(.seconds(900)), .walking: .answer(.seconds(7200))]
        var waits: [TimeInterval] = []
        /// 名前で探し直した地点（nil なら見つからない）
        var found: SpotDirections.Found?
        /// 断られた印を付けた回数と、付けたときにすること
        var throttled = 0
        var onThrottled: (() -> Void)?
        /// 道すじを聞かれて答えを返す前にすること
        var duringLine: (@MainActor () -> Void)?
        /// 道すじを聞いた行き先の緯度
        var lineTo: [Double] = []

        @MainActor var asks: SpotRouteModel.Asks {
            SpotRouteModel.Asks(
                match: { _ in self.log.append("match"); return self.found },
                time: { _, mode in self.log.append("time.\(mode)"); return self.times[mode] ?? .answer(.unavailable) },
                line: { to, mode in
                    self.log.append("line.\(mode)")
                    self.lineTo.append(to.latitude)
                    let answer = self.lines[mode]
                    self.duringLine?()
                    return answer ?? .route(TravelEstimator.Route(seconds: 660, meters: 5000, points: []))
                },
                wait: { self.waits.isEmpty ? nil : self.waits.removeFirst() },
                noteThrottled: {
                    self.throttled += 1
                    self.onThrottled?()
                },
                gap: 1, timeout: 5)
        }
    }

    private let here = Photo.Coords(lat: 35.0, lng: 135.0)

    /// 試験ごとに別の行き先（控えはアプリで1つなので、混ざらないように）
    private func target(_ name: String = #function) -> SpotRoute.Target {
        SpotRoute.Target(name: name, coords: Photo.Coords(lat: 35.1, lng: 135.1))
    }

    /// 条件が成り立つまで待つ（成り立ったらすぐ進む。秒の長さには頼らない）
    private func until(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("成り立たないまま終わった", file: file, line: line)
    }

    private func settle(_ model: SpotRouteModel, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<400 {
            try? await Task.sleep(nanoseconds: 5_000_000)
            if !model.isAsking { return }
        }
        XCTFail("問い合わせが終わらない", file: file, line: line)
    }

    /// 車の道すじを先に、残りは時間だけ。徒歩を選んだら、徒歩の道すじだけを足す。もう出した時間は替えない
    func testAsksInOrderAndOnlyThePickedLine() async {
        let maps = Maps()
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        await settle(model)
        XCTAssertEqual(maps.log, ["match", "line.automobile", "time.transit", "time.walking"])
        XCTAssertEqual(model.selected, .automobile)
        XCTAssertEqual(model.tile(.automobile), .time(660))
        XCTAssertEqual(model.line?.meters, 5000)
        model.pick(.walking)
        await settle(model)
        XCTAssertEqual(maps.log.last, "line.walking")
        XCTAssertEqual(maps.log.count, 5)
        XCTAssertEqual(model.tile(.walking), .time(7200), "選んだ途端に、札の時間が替わる")
        model.pick(.transit)
        await settle(model)
        XCTAssertEqual(maps.log.count, 5, "電車の道すじを聞いた")
        XCTAssertTrue(model.showsStraightLine)
    }

    /// 位置が分かる前は、行き先を探すだけ。許していない人の分は聞かない
    func testAsksNothingAboutTravelWithoutLocation() async {
        let maps = Maps()
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .notAsked, offline: false)
        await settle(model)
        XCTAssertEqual(maps.log, ["match"])
        XCTAssertEqual(model.stage, .needsLocation(denied: false))
    }

    /// 遠い所は聞かない
    func testFarPlacesAreNotAsked() async {
        let maps = Maps()
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(Photo.Coords(lat: 48.9, lng: 2.3)), offline: false)
        await settle(model)
        XCTAssertEqual(maps.log, ["match"])
    }

    /// 同じ所から10分以内に開き直したら聞かない。10分を過ぎたら聞き直す
    func testReopeningUsesTheMemo() async {
        let maps = Maps()
        let t0 = Date()
        let target = target()
        func open(_ now: Date) async -> SpotRouteModel {
            let model = SpotRouteModel(target: target, asks: maps.asks)
            model.appear()
            model.update(place: .at(here), offline: false, now: now)
            await settle(model)
            model.disappear()
            return model
        }
        _ = await open(t0)
        maps.log = []
        let again = await open(t0.addingTimeInterval(500))
        XCTAssertEqual(maps.log, ["match"])
        XCTAssertEqual(again.tile(.transit), .time(900))
        XCTAssertTrue(again.isStale(now: t0.addingTimeInterval(601)), "控えの10分が、開き直すたびに延びる")
        maps.log = []
        _ = await open(t0.addingTimeInterval(601))
        XCTAssertEqual(maps.log.count, 4)
    }

    /// 圏外では聞かない。電波が戻ったら自動で聞く
    func testComesBackWhenOnline() async {
        let maps = Maps()
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: true)
        try? await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertFalse(maps.log.contains { $0 != "match" }, "圏外で聞いている")
        guard case .offline = model.stage else { return XCTFail("圏外の形でない") }
        model.update(place: .at(here), offline: false)
        await settle(model)
        XCTAssertEqual(model.stage, .times)
        XCTAssertEqual(model.tile(.automobile), .time(660))
    }

    /// 通信の失敗は「道が無い」と言わず、もう一度で聞き直す。道が無い手段は「—」と訳
    func testFailureAndNoWay() async {
        let maps = Maps()
        maps.lines[.automobile] = .failed(.failedServer)
        maps.times[.transit] = .answer(.unavailable)
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        await settle(model)
        XCTAssertEqual(model.tile(.automobile), .none)
        XCTAssertEqual(model.trouble, .failed)
        model.pick(.transit)
        await settle(model)
        XCTAssertEqual(model.trouble, .noWay)
        model.pick(.automobile)
        maps.lines[.automobile] = nil
        model.retry()
        await settle(model)
        XCTAssertEqual(model.tile(.automobile), .time(660))
        XCTAssertNil(model.trouble)
    }

    /// Apple に断られて止めている間は聞かずに待ち、明けたら続ける
    func testWaitsWhileThrottled() async {
        let maps = Maps()
        maps.waits = [3600]
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        await until { model.isWaiting }
        XCTAssertEqual(maps.log, ["match"], "断られている間に聞いた")
        XCTAssertEqual(model.trouble, .busy)
        XCTAssertEqual(model.tile(.automobile), .pending)
        // 1時間の待ちは、画面を離れると終わる。戻ったときには明けている
        model.disappear()
        await settle(model)
        XCTAssertEqual(maps.log, ["match"])
        model.appear()
        await settle(model)
        XCTAssertFalse(model.isWaiting)
        XCTAssertEqual(maps.log, ["match", "line.automobile", "time.transit", "time.walking"])
    }

    /// 聞いた答えが「断られた」: 印を付け、時間も「道が無い」も「読み込めない」も言わずに待ち、明けたら同じことを聞き直す
    func testThrottledAnswerIsAskedAgainAfterTheWait() async {
        let maps = Maps()
        maps.lines[.automobile] = .failed(.throttled)
        maps.onThrottled = { maps.waits = [3600] }
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        await until { model.isWaiting }
        XCTAssertEqual(maps.throttled, 1, "断られた印を付けない")
        XCTAssertEqual(maps.log, ["match", "line.automobile"], "断られたのに続けて聞いた")
        XCTAssertEqual(model.trouble, .busy)
        XCTAssertTrue(model.failed.isEmpty && model.results.answers.isEmpty && model.results.askedLines.isEmpty)
        maps.lines[.automobile] = nil
        model.disappear()
        await settle(model)
        model.appear()
        await settle(model)
        XCTAssertEqual(maps.log, ["match", "line.automobile", "line.automobile", "time.transit", "time.walking"])
        XCTAssertEqual(model.tile(.automobile), .time(660))
    }

    /// 聞いている間に出発点が替わった答えは使わない（前の場所からの時間を、今の場所の時間として出さない）
    func testAnswerForTheOldOriginIsDropped() async {
        let maps = Maps()
        maps.lines[.automobile] = .route(TravelEstimator.Route(seconds: 60, meters: 500, points: []))
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        // 1つ目の道すじを聞いている最中に動く
        maps.duringLine = { [unowned maps] in
            maps.duringLine = nil
            maps.lines[.automobile] = nil
            model.update(place: .at(Photo.Coords(lat: 35.05, lng: 135.0)), offline: false)
        }
        model.appear()
        model.update(place: .at(here), offline: false)
        await settle(model)
        XCTAssertEqual(maps.log, ["match", "line.automobile", "line.automobile", "time.transit", "time.walking"])
        XCTAssertEqual(model.tile(.automobile), .time(660), "前の場所からの時間が出る")
        XCTAssertEqual(model.line?.meters, 5000)
    }

    /// 画面を離れたら続きを聞かない。戻ったら続ける
    func testStopsWhenLeaving() async {
        let maps = Maps()
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        model.disappear()
        await settle(model)
        XCTAssertFalse(maps.log.contains("time.walking"), "閉じたのに聞き続けている")
        model.appear()
        await settle(model)
        XCTAssertEqual(model.tile(.walking), .time(7200))
    }

    /// 取り直しに失敗しても、出している時間は消さない
    func testKeepsTimesWhenRelocatingFails() async {
        let maps = Maps()
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        await settle(model)
        model.update(place: .locating, offline: false)
        model.update(place: .failed, offline: false)
        XCTAssertEqual(model.stage, .times)
        XCTAssertEqual(model.tile(.automobile), .time(660))
    }

    // MARK: - 許可が無くなったとき（「1度だけ許可」が切れた、設定で切った）

    /// 時間が新しい間は残すが、もう聞かない。時間の無い手段を選ぶか「もう一度」を押したら、忘れて「現在地を使う」に戻る
    func testKeepsFreshTimesButStopsAskingWhenPermissionIsLost() async {
        for byRetry in [false, true] {
            let maps = Maps()
            maps.times[.walking] = .failedNetwork
            let model = SpotRouteModel(target: target("lost-\(byRetry)"), asks: maps.asks)
            model.appear()
            model.update(place: .at(here), offline: false)
            await settle(model)
            let asked = maps.log.count
            model.update(place: .notAsked, offline: false)
            XCTAssertEqual(model.stage, .times, "まだ新しい時間を消した")
            XCTAssertEqual(model.tile(.automobile), .time(660))
            XCTAssertEqual(model.lost, .notAsked)
            // 答えのある手段は選べる（電車）。道すじをまだ聞いていない手段は、聞かずに点線
            model.pick(.transit)
            XCTAssertEqual(model.stage, .times)
            // 圏外から戻ると、読めなかった手段（徒歩）を聞き直す決まり。許可が無い間はそれも聞かない
            model.update(place: .notAsked, offline: true)
            model.update(place: .notAsked, offline: false)
            await settle(model)
            XCTAssertEqual(maps.log.count, asked, "許可が無いのに聞いた")
            if byRetry {
                model.pick(.automobile)
                model.retry()
                XCTAssertEqual(model.tile(.automobile), .time(660), "出している時間を「もう一度」が消した")
            }
            model.pick(.walking)
            XCTAssertEqual(model.stage, .needsLocation(denied: false), "時間を出せないのに札だけが残る")
            XCTAssertFalse(model.results.hasTimes)
            await settle(model)
            XCTAssertEqual(maps.log.count, asked)
            // もう一度許可して位置が取れたら、いつもの形に戻る（控えの時間を使い、無い分だけ聞く）
            maps.times[.walking] = .answer(.seconds(7200))
            model.update(place: .at(here), offline: false)
            await settle(model)
            XCTAssertNil(model.lost)
            XCTAssertEqual(model.stage, .times)
            XCTAssertEqual(model.tile(.walking), .time(660), "許可が戻ったのに、徒歩の道すじを聞かない")
        }
    }

    /// 時間が古ければ、許可が無くなった時に忘れる
    func testForgetsStaleTimesWhenPermissionIsLost() async {
        for (place, denied) in [(SpotRoute.Place.notAsked, false), (.denied, true)] {
            let maps = Maps()
            let t0 = Date()
            let model = SpotRouteModel(target: target("stale-\(denied)"), asks: maps.asks)
            model.appear()
            model.update(place: .at(here), offline: false, now: t0)
            await settle(model)
            model.update(place: place, offline: false, now: t0.addingTimeInterval(601))
            XCTAssertEqual(model.stage, .needsLocation(denied: denied), "10分前の時間を出し続ける")
            XCTAssertNil(model.origin)
            XCTAssertFalse(model.results.hasTimes)
            XCTAssertNil(model.lost)
        }
    }

    /// 新しいまま許可が戻ったら、残していた時間のまま続きを聞ける
    func testPermissionComingBackResumes() async {
        let maps = Maps()
        maps.times[.walking] = .failedNetwork
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        await settle(model)
        model.update(place: .denied, offline: false)
        XCTAssertEqual(model.lost, .denied)
        model.update(place: .at(here), offline: false)
        XCTAssertNil(model.lost)
        XCTAssertEqual(model.tile(.automobile), .time(660))
        maps.times[.walking] = .answer(.seconds(7200))
        model.retry()
        await settle(model)
        XCTAssertEqual(model.tile(.walking), .time(7200), "許可が戻ったのに聞かない")
    }

    /// 選んだ手段の答えを待っている間に許可が無くなった: 骨組みのまま残さない
    func testDoesNotStayLoadingWhenPermissionIsLost() async {
        let maps = Maps()
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        XCTAssertEqual(model.stage, .times)
        model.update(place: .denied, offline: false)
        XCTAssertEqual(model.stage, .needsLocation(denied: true), "答えの来ない骨組みが残る")
        await settle(model)
        XCTAssertFalse(maps.log.contains { $0 != "match" })
    }

    /// 圏外で時間が1つも無い間に許可が無くなった: 「電波が戻ると出ます」と約束し続けない
    func testOfflineWithoutTimesForgetsWhenPermissionIsLost() async {
        for (place, denied) in [(SpotRoute.Place.notAsked, false), (.denied, true)] {
            let model = SpotRouteModel(target: target("offline-lost-\(denied)"), asks: Maps().asks)
            model.appear()
            model.update(place: .at(here), offline: true)
            guard case .offline = model.stage else { return XCTFail("前提: 圏外の形") }
            model.update(place: place, offline: true)
            XCTAssertEqual(model.stage, .needsLocation(denied: denied), "電波が戻っても出ない時間を約束している")
            XCTAssertNil(model.lost)
        }
    }

    // MARK: - 圏外と、控え

    /// 開いて10分を過ぎてから圏外になっても、同じ所にいる間は、出していた時間を消さない。別の所へ動いたら使わない
    func testKeepsStaleTimesWhileOffline() async {
        let maps = Maps()
        let t0 = Date()
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false, now: t0)
        await settle(model)
        model.update(place: .at(here), offline: true, now: t0.addingTimeInterval(700))
        XCTAssertEqual(model.stage, .times, "圏外になって、出していた時間が消えた")
        XCTAssertEqual(model.tile(.automobile), .time(660))
        model.update(place: .at(Photo.Coords(lat: 35.05, lng: 135.0)), offline: true, now: t0.addingTimeInterval(710))
        XCTAssertFalse(model.results.hasTimes, "前の場所からの時間を出している")
        guard case .offline = model.stage else { return XCTFail("圏外の形でない") }
    }

    /// 歩ける近さでは控えを使わない（同じ升目の中で歩いて近づくと、徒歩の時間が大きく替わる）
    func testWalkableDistanceIsAskedAgain() async {
        let maps = Maps()
        maps.lines[.walking] = .route(TravelEstimator.Route(seconds: 900, meters: 1000, points: []))
        let target = SpotRoute.Target(name: #function, coords: Photo.Coords(lat: 35.0, lng: 135.0135))
        func open(_ at: Photo.Coords) async -> SpotRouteModel {
            let model = SpotRouteModel(target: target, asks: maps.asks)
            model.appear()
            model.update(place: .at(at), offline: false)
            await settle(model)
            model.disappear()
            return model
        }
        let first = await open(Photo.Coords(lat: 35.0, lng: 135.0))
        XCTAssertEqual(first.tile(.walking), .time(900))
        maps.lines[.walking] = .route(TravelEstimator.Route(seconds: 600, meters: 700, points: []))
        // 前提: 同じ約1kmの升目
        let closer = Photo.Coords(lat: 35.0, lng: 135.004)
        XCTAssertEqual(SpotArrival.DriveMemo.key(slug: "", origin: closer), SpotArrival.DriveMemo.key(slug: "", origin: here))
        let again = await open(closer)
        XCTAssertEqual(again.tile(.walking), .time(600), "前の地点からの徒歩の時間が出る")
    }

    /// 丸めた座標あてに聞いた控えは、名前で探し直せた回には使わない。同じ座標あてなら使う
    func testMemoForAnotherDestinationIsDropped() async {
        let maps = Maps()
        let target = target()
        func open() async -> SpotRouteModel {
            let model = SpotRouteModel(target: target, asks: maps.asks)
            model.appear()
            model.update(place: .at(here), offline: false)
            await settle(model)
            model.disappear()
            return model
        }
        _ = await open()
        maps.found = SpotDirections.Found(item: MKMapItem(placemark: MKPlacemark(
            coordinate: CLLocationCoordinate2D(latitude: 35.104, longitude: 135.103))))
        maps.lines[.automobile] = .route(TravelEstimator.Route(seconds: 780, meters: 6000, points: []))
        maps.log = []
        let found = await open()
        XCTAssertEqual(maps.log, ["match", "line.automobile", "time.transit", "time.walking"])
        XCTAssertEqual(found.tile(.automobile), .time(780), "丸めた座標あての時間を、探し直した地点の時間として出す")
        maps.log = []
        _ = await open()
        XCTAssertEqual(maps.log, ["match"], "同じ座標あての控えを捨てた")
    }

    /// 探し直した地点あての控えは、探し直せなかった回（時間切れ、弱い電波）でも捨てない。足りない分も同じ地点あてに聞く
    func testMemoSurvivesAFailedSearch() async {
        let maps = Maps()
        let target = target()
        maps.found = SpotDirections.Found(item: MKMapItem(placemark: MKPlacemark(
            coordinate: CLLocationCoordinate2D(latitude: 35.104, longitude: 135.103))))
        func open() async -> SpotRouteModel {
            let model = SpotRouteModel(target: target, asks: maps.asks)
            model.appear()
            model.update(place: .at(here), offline: false)
            await settle(model)
            return model
        }
        _ = await open()
        let found = maps.found
        maps.found = nil
        maps.log = []
        let again = await open()
        XCTAssertEqual(maps.log, ["match"], "正しい地点あての時間を捨てて、丸めた座標あてに聞き直した")
        XCTAssertEqual(again.tile(.automobile), .time(660))
        // ピン、点線、聞く先は同じ1点。出ている時間が正しい地点あてなら「おおよその場所」とも言わない
        XCTAssertEqual(again.destination, Photo.Coords(lat: 35.104, lng: 135.103), "道すじの終わりとピンが別の所になる")
        XCTAssertFalse(again.usesRoughTarget, "正しい地点あてなのに、おおよその場所と言う")
        again.pick(.walking)
        await settle(again)
        XCTAssertEqual(maps.lineTo.last ?? 0, 35.104, accuracy: 1e-9, "1つの控えに、2つの行き先あての答えが混ざる")
        maps.found = found
        maps.log = []
        _ = await open()
        XCTAssertEqual(maps.log, ["match"], "次に探し直せた回に、また聞き直した")
    }

    /// 控えも無く、探し直せなかった回は、丸めた座標のまま使い、そう言う
    func testRoughTargetIsSaidWhenNothingWasFound() async {
        let maps = Maps()
        let target = target()
        let model = SpotRouteModel(target: target, asks: maps.asks)
        XCTAssertFalse(model.usesRoughTarget, "探し終える前に言う")
        model.appear()
        model.update(place: .at(here), offline: false)
        await settle(model)
        XCTAssertEqual(model.destination, target.coords)
        XCTAssertTrue(model.usesRoughTarget)
    }

    /// 国の分からない行き先は、名前で見つかった Apple の地点の時刻帯で時刻を出す
    func testZoneComesFromTheFoundPlace() throws {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: 48.86, longitude: 2.35)))
        item.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let target = SpotRoute.Target(name: #function, coords: Photo.Coords(lat: 48.86, lng: 2.35))
        XCTAssertEqual(SpotRouteModel(target: target, found: .init(item: item)).zone.identifier, "Europe/Paris")
        XCTAssertEqual(SpotRouteModel(target: target).zone, .current)
    }

    /// 公共交通の、今から着くまで: 発車までの待ちが長ければ入れる。もう入っているか、おかしな値なら移動の時間のまま
    func testSecondsUntilArrivalIncludesTheWait() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func seconds(_ arrivesIn: TimeInterval) -> TimeInterval {
            TravelEstimator.secondsUntilArrival(travel: 1200, arrival: now.addingTimeInterval(arrivesIn), now: now)
        }
        XCTAssertEqual(seconds(3000), 3000, "発車までの30分が入らない")
        XCTAssertEqual(seconds(1200), 1200)
        XCTAssertEqual(seconds(900), 1200)
        XCTAssertEqual(seconds(24 * 3600), 24 * 3600)
        XCTAssertEqual(seconds(24 * 3600 + 1), 1200)
        XCTAssertEqual(seconds(-60), 1200)
    }

    /// 失敗の読み分け
    func testFailureKinds() {
        XCTAssertEqual(TravelEstimator.failure(MKError(.loadingThrottled)), .throttled)
        XCTAssertEqual(TravelEstimator.failure(MKError(.serverFailure)), .failedServer)
        XCTAssertEqual(TravelEstimator.failure(MKError(.directionsNotFound)), .answer(.unavailable))
        XCTAssertEqual(TravelEstimator.failure(NSError(domain: NSURLErrorDomain, code: -1009)), .failedNetwork)
        XCTAssertEqual(TravelEstimator.failure(MKError(.placemarkNotFound)), .answer(.unavailable))
        // 道が無いと分かったのではない失敗を、「道が見つかりません」と言わない
        XCTAssertEqual(TravelEstimator.failure(MKError(.unknown)), .failedServer)
        XCTAssertEqual(TravelEstimator.failure(NSError(domain: "kCLErrorDomain", code: 1)), .failedServer)
    }

    /// 見本は、見本の値のまま。通信もマップを開くこともしない
    func testFixtureNeverAsks() {
        let maps = Maps()
        let target = SpotRoute.Target(name: "高ボッチ高原", coords: Photo.Coords(lat: 36.13, lng: 138.04), country: "日本")
        let model = SpotRouteModel(target: target, asks: maps.asks, fixture: SpotRouteFixture.sample(.car, target: target))
        model.appear()
        model.update(place: .denied, offline: true)
        model.openMaps()
        XCTAssertFalse(model.isOpening)
        XCTAssertEqual(model.stage, .times)
        XCTAssertEqual(model.tile(.automobile), .time(4320))
        XCTAssertTrue(maps.log.isEmpty)
    }
}
