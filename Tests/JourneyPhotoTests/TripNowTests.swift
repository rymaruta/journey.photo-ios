import XCTest
@testable import JourneyPhoto

/// 「旅のいま」（2026-12-14・頁23の案3）: 次の場所、着く時刻の目安、移動と日の入りの一行、進み具合
final class TripNowTests: XCTestCase {

    private let higashi = TripNow.Stop(key: "spot:a", name: "ひがし茶屋街", coords: Photo.Coords(lat: 36.5725, lng: 136.6669))
    private let kenrokuen = TripNow.Stop(key: "spot:b", name: "兼六園", coords: Photo.Coords(lat: 36.5621, lng: 136.6627))
    private let port = TripNow.Stop(key: "spot:c", name: "金沢港", coords: Photo.Coords(lat: 36.6100, lng: 136.6000))
    private let noCoords = TripNow.Stop(key: "location:x", name: "どこか", coords: nil)

    private var day: [TripNow.Stop] { [higashi, kenrokuen, port] }

    func testRowsMarkDoneNextLater() {
        let rows = TripNow.rows(day, arrived: 1, start: 9 * 60)
        XCTAssertEqual(rows.map(\.mark), [.done, .next, .later])
        XCTAssertEqual(rows.map(\.stop.name), ["ひがし茶屋街", "兼六園", "金沢港"])
        XCTAssertEqual(TripNow.rows(day, arrived: 0, start: 540).map(\.mark), [.next, .later, .later])
        XCTAssertEqual(TripNow.rows(day, arrived: 3, start: 540).map(\.mark), [.done, .done, .done])
    }

    /// 着く時刻は `TripTimes.schedule` と同じ積み方: 9:00 → 滞在60 → 移動5（概算の最小）→ 10:05 → 滞在60 → 移動20 → 11:25
    func testArrivalsStackStayAndRoughMoves() {
        XCTAssertEqual(TripNow.arrivals(day, start: 540), [540, 605, 685])
        // 座標の分からない場所から先は時刻を言わない
        XCTAssertEqual(TripNow.arrivals([higashi, noCoords, port], start: 540), [540, nil, nil])
        XCTAssertEqual(TripNow.arrivals([], start: 540), [])
    }

    func testProgressIsClampedToTheDay() {
        XCTAssertEqual(TripNow.clamp(-1, count: 3), 0)
        XCTAssertEqual(TripNow.clamp(5, count: 3), 3)
        XCTAssertEqual(TripNow.nextIndex(arrived: 0, count: 3), 0)
        XCTAssertEqual(TripNow.nextIndex(arrived: 2, count: 3), 2)
        XCTAssertNil(TripNow.nextIndex(arrived: 3, count: 3))
        // 日程が減ったあとに大きな数が残っていても、全部着いた扱いで崩れない
        XCTAssertNil(TripNow.nextIndex(arrived: 9, count: 2))
        XCTAssertNil(TripNow.nextIndex(arrived: 0, count: 0))
    }

    func testMoveLineWalksWhenCloseAndRidesWhenFar() {
        XCTAssertEqual(TripNow.moveLine(from: higashi, to: kenrokuen),
                       L("ひがし茶屋街から歩いて約21分", "About 21 min on foot from ひがし茶屋街"))
        XCTAssertEqual(TripNow.moveLine(from: kenrokuen, to: port),
                       L("兼六園から車で約20分", "About 20 min by car from 兼六園"))
        XCTAssertNil(TripNow.moveLine(from: nil, to: kenrokuen), "1か所目は前の場所が無い")
        XCTAssertNil(TripNow.moveLine(from: noCoords, to: kenrokuen), "座標が分からない")
        XCTAssertNil(TripNow.moveLine(from: higashi, to: higashi), "同じ場所")
        let far = TripNow.Stop(key: "spot:far", name: "東京駅", coords: Photo.Coords(lat: 35.681, lng: 139.767))
        XCTAssertNil(TripNow.moveLine(from: higashi, to: far), "遠すぎる区間は概算を言わない")
    }

    func testLightLineCountsDownOnlyNearSunset() {
        XCTAssertEqual(TripNow.lightLine(now: 15 * 60, sunset: 16 * 60 + 50),
                       L("日の入りまであと1時間50分", "1 h 50 min until sunset"))
        XCTAssertEqual(TripNow.lightLine(now: 9 * 60, sunset: 16 * 60 + 45),
                       L("今日の日の入りは16:45", "Sunset today at 16:45"))
        XCTAssertNil(TripNow.lightLine(now: 17 * 60, sunset: 16 * 60 + 45), "沈んだあとは言わない")
        XCTAssertNil(TripNow.lightLine(now: 9 * 60, sunset: nil))
    }

    func testWords() {
        XCTAssertEqual(TripNow.plannedLine(660), L("11:00ごろの予定", "Planned around 11:00"))
        XCTAssertNil(TripNow.plannedLine(nil))
        XCTAssertEqual(TripNow.tomorrowLine(firstName: "白山", start: 540),
                       L("明日は9:00ごろに白山へ向かう予定です", "Tomorrow you head to 白山 around 9:00."))
        XCTAssertNil(TripNow.tomorrowLine(firstName: nil, start: 540))
        XCTAssertNil(TripNow.tomorrowLine(firstName: "", start: 540))
        XCTAssertEqual(TripNow.eyebrow(dayNumber: 2), L("旅の途中\u{2002}2日目", "On a trip\u{2002}Day 2"))
        let row = TripNow.Row(index: 1, stop: kenrokuen, arrive: 660, mark: .next)
        XCTAssertEqual(TripNow.spokenNext(row, move: nil, light: nil),
                       L("次の場所、兼六園、11時ごろの予定", "Next stop, 兼六園, planned around 11:00"))
    }

    /// 画面の言葉の決まり（中黒で区切らない・「捨てる」「撮りどき」「この場所」を使わない）
    func testWordingRules() {
        let texts = [TripNow.doneTitle, TripNow.emptyTitle, TripNow.offlineNote, TripNow.estimateNote,
                     TripNow.Mark.done.label, TripNow.Mark.next.label, TripNow.Mark.later.label,
                     TripNow.moveLine(from: higashi, to: kenrokuen) ?? "", TripNow.moveLine(from: kenrokuen, to: port) ?? "",
                     TripNow.lightLine(now: 900, sunset: 1000) ?? "", TripNow.tomorrowLine(firstName: "白山", start: 540) ?? ""]
        for text in texts {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
            XCTAssertFalse(text.contains("捨て") || text.contains("撮りどき") || text.contains("この場所"), text)
        }
    }

    @MainActor
    func testProgressStoreKeepsPerPlanAndDay() throws {
        let suite = "TripNowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TripNowProgress(defaults: defaults)
        XCTAssertEqual(store.arrived(planId: "p1", ymd: "2026-12-14"), 0)
        store.set(2, planId: "p1", ymd: "2026-12-14")
        XCTAssertEqual(store.arrived(planId: "p1", ymd: "2026-12-14"), 2)
        XCTAssertEqual(store.arrived(planId: "p1", ymd: "2026-12-15"), 0, "別の日は別")
        XCTAssertEqual(store.arrived(planId: "p2", ymd: "2026-12-14"), 0, "別のプランは別")
        // 開き直しても残る
        XCTAssertEqual(TripNowProgress(defaults: defaults).arrived(planId: "p1", ymd: "2026-12-14"), 2)
        // 0 に戻したら鍵ごと消す
        store.set(0, planId: "p1", ymd: "2026-12-14")
        XCTAssertNil((defaults.dictionary(forKey: TripNowProgress.defaultsKey) as? [String: Int])?["p1|2026-12-14"])
    }

    @MainActor
    func testProgressStoreDropsOldestDays() throws {
        let suite = "TripNowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TripNowProgress(defaults: defaults)
        for d in 1...(TripNowProgress.keep + 5) {
            store.set(1, planId: "p", ymd: String(format: "2026-%02d-%02d", 1 + d / 28, 1 + d % 28))
        }
        let saved = defaults.dictionary(forKey: TripNowProgress.defaultsKey) as? [String: Int] ?? [:]
        XCTAssertEqual(saved.count, TripNowProgress.keep)
        XCTAssertNil(saved["p|2026-01-02"], "いちばん古い日から落とす")
    }

    /// 端末に保存した旅（圏外）から今日の日を組む
    @MainActor
    func testDayFromOfflineManifest() throws {
        let now = Date()
        let today = TripPlanText.ymd(pickedIn: .current, now)
        func stop(_ n: Int, _ name: String) -> OfflineTripManifest.Stop {
            OfflineTripManifest.Stop(number: n, key: "spot:\(n)", name: name, address: nil,
                                     coords: Photo.Coords(lat: 36.5, lng: 136.6), note: nil, light: nil, samples: [], map: nil)
        }
        let manifest = OfflineTripManifest(planId: "p", title: "金沢の旅", startDate: nil, endDate: nil, savedAt: now,
                                           print: OfflineTripPrint(TripPlan(planId: "p", title: "金沢の旅")),
                                           days: [.init(number: 1, date: "2000-01-01", stops: [stop(1, "a")]),
                                                  .init(number: 2, date: today, stops: [stop(2, "兼六園"), stop(3, "金沢港")]),
                                                  .init(number: 3, date: "2999-01-01", stops: [stop(4, "白山")])],
                                           overviewMap: nil, bytes: 0)
        let day = try XCTUnwrap(TripNowDay.make(manifest: manifest, now: now))
        XCTAssertEqual(day.dayNumber, 2)
        XCTAssertEqual(day.dayIndex, 1)
        XCTAssertEqual(day.stops.map(\.name), ["兼六園", "金沢港"])
        XCTAssertEqual(day.tomorrowFirst, "白山")
        XCTAssertEqual(day.title, "金沢の旅")
    }
}
