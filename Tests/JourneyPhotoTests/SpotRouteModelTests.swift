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

        @MainActor var asks: SpotRouteModel.Asks {
            SpotRouteModel.Asks(
                match: { _ in self.log.append("match"); return nil },
                time: { _, mode in self.log.append("time.\(mode)"); return self.times[mode] ?? .answer(.unavailable) },
                line: { _, mode in
                    self.log.append("line.\(mode)")
                    return self.lines[mode] ?? .route(TravelEstimator.Route(seconds: 660, meters: 5000, points: []))
                },
                wait: { self.waits.isEmpty ? nil : self.waits.removeFirst() },
                gap: 1, timeout: 5)
        }
    }

    private let here = Photo.Coords(lat: 35.0, lng: 135.0)

    /// 試験ごとに別の行き先（控えはアプリで1つなので、混ざらないように）
    private func target(_ name: String = #function) -> SpotRoute.Target {
        SpotRoute.Target(name: name, coords: Photo.Coords(lat: 35.1, lng: 135.1))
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
        maps.waits = [0.05]
        let model = SpotRouteModel(target: target(), asks: maps.asks)
        model.appear()
        model.update(place: .at(here), offline: false)
        try? await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertFalse(maps.log.contains("line.automobile"), "断られている間に聞いた")
        await settle(model)
        XCTAssertEqual(maps.log.count, 4)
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

    /// 失敗の読み分け
    func testFailureKinds() {
        XCTAssertEqual(TravelEstimator.failure(MKError(.loadingThrottled)), .throttled)
        XCTAssertEqual(TravelEstimator.failure(MKError(.serverFailure)), .failedServer)
        XCTAssertEqual(TravelEstimator.failure(MKError(.directionsNotFound)), .answer(.unavailable))
        XCTAssertEqual(TravelEstimator.failure(NSError(domain: NSURLErrorDomain, code: -1009)), .failedNetwork)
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
