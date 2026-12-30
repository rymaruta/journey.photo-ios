import XCTest
@testable import JourneyPhoto

/// 「いまから回る」: 選び方、着く時刻、替え方、夜と明日の扱い、行きたい場所を先に
final class NowRouteTests: XCTestCase {

    /// 冬の金沢（日の入り 16:39、斜光の始まり 16:05）
    private let here = Photo.Coords(lat: 36.58, lng: 136.65)
    private let light = TripTimes.Light(sunset: 16 * 60 + 39, goldenStart: 16 * 60 + 5)

    private func spot(_ slug: String, _ lat: Double, _ lng: Double, category: String = "寺社", times: [String] = [],
                      seasons: [String] = [], stage: String = "published", city: String = "金沢市") throws -> OfficialSpot {
        func guides(_ key: String, _ values: [String]) -> String {
            "[" + values.map { "{\"\(key)\":\"\($0)\",\"text\":\"案内\"}" }.joined(separator: ",") + "]"
        }
        let json = """
        {"spotId":"sp_\(slug)","slug":"\(slug)","name":"\(slug)","stage":"\(stage)","category":"\(category)",
         "region":{"prefecture":"石川県","city":"\(city)"},"coords":{"lat":\(lat),"lng":\(lng)},
         "timeOfDayGuide":\(guides("time", times)),"seasonalGuide":\(guides("season", seasons))}
        """
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private func city() throws -> [OfficialSpot] {
        [try spot("higashi", 36.57, 136.67, category: "町並み"),
         try spot("kenrokuen", 36.56, 136.66, category: "庭園", times: ["morning", "day"]),
         try spot("suzuki", 36.55, 136.66, category: "博物館"),
         try spot("nagamachi", 36.56, 136.65, category: "史跡"),
         try spot("uchinada", 36.65, 136.64, category: "海岸", times: ["goldenHour"]),
         try spot("port", 36.61, 136.60, category: "港"),
         try spot("yozakura", 36.57, 136.64, category: "公園", times: ["night"])]
    }

    private func input(_ hour: Int, _ minute: Int = 0, wished: Set<String> = []) -> NowRoute.Input {
        NowRoute.Input(here: here, now: hour * 60 + minute, today: "2026-12-22", tomorrow: "2026-12-23",
                       sunrise: 7 * 60, light: light, tomorrowLight: light, wished: wished)
    }

    private func rows(_ route: NowRoute.Route, start: Int? = nil) -> [NowRoute.Row] {
        NowRoute.rows(route, start: start ?? route.start, legs: TripNow.legs(NowRoute.stops(route)))
    }

    private func names(_ route: NowRoute.Route?) -> [String] { route?.stops.map(\.slug) ?? [] }

    // MARK: - 選び方

    /// 昼過ぎ: 近い所から回り、最後は日の入りごろに着く夕方の所
    func testAfternoonEndsAtTheSunsetSpot() throws {
        let route = try XCTUnwrap(NowRoute.make(try city(), input: input(13, 5)))
        XCTAssertEqual(route.when, .today)
        XCTAssertEqual(route.ymd, "2026-12-22")
        XCTAssertEqual(names(route), ["kenrokuen", "higashi", "uchinada"])
        let rows = self.rows(route)
        XCTAssertEqual(rows.map(\.arrive), [13 * 60 + 10, 15 * 60 + 5, 16 * 60 + 30])
        XCTAssertEqual(rows.map(\.note), [nil, nil, "夕日のころ"])
        XCTAssertNil(rows[0].move)
        XCTAssertEqual(rows[1].move, "歩いて約25分")
        XCTAssertEqual(rows[2].move, "車で約25分")
    }

    /// どの時刻に開いても、日の入りを過ぎる所は入れない（最後の夕方の所だけ、日の入りごろに着けばよい）
    func testNothingRunsPastSunset() throws {
        for start in stride(from: 7 * 60, through: 16 * 60, by: 25) {
            let route = try XCTUnwrap(NowRoute.make(try city(), input: input(0, start)), "\(start)")
            guard route.when == .today else { continue }
            XCTAssertLessThanOrEqual(route.stops.count, NowRoute.maxStops)
            for row in rows(route) {
                let arrive = try XCTUnwrap(row.arrive)
                let evening = row.spot.timeKeys.contains("goldenHour")
                XCTAssertLessThanOrEqual(arrive + (evening ? 0 : NowRoute.shortestStay), 16 * 60 + 39, "\(start) \(row.spot.slug)")
            }
        }
    }

    /// 残りが短ければ1か所だけでもよい
    func testShortOnTimeGivesOneStop() throws {
        XCTAssertEqual(names(NowRoute.make(try city(), input: input(16))), ["uchinada"])
    }

    /// 夜だけの所は、昼の途中に挟まない
    func testNightOnlyPlacesAreNotUsedByDay() throws {
        for hour in 8...13 {
            XCTAssertFalse(names(NowRoute.make(try city(), input: input(hour))).contains("yozakura"), "\(hour)時")
        }
    }

    /// 行きたい場所に入れている所を先に（遠くても、間に合えば入る）
    func testWishedPlacesComeFirst() throws {
        XCTAssertFalse(names(NowRoute.make(try city(), input: input(13, 5))).contains("port"))
        XCTAssertTrue(names(NowRoute.make(try city(), input: input(13, 5, wished: ["port"]))).contains("port"))
    }

    /// 15km に足りなければ 30km まで広げる。30km より遠い所しか無ければ選ばない
    func testWidensToThirtyKilometers() throws {
        let far = try spot("far", 36.75, 136.75)
        XCTAssertGreaterThan(TripAICandidates.km(here, Photo.Coords(lat: 36.75, lng: 136.75)), NowRoute.nearKm)
        XCTAssertEqual(names(NowRoute.make([far], input: input(12))), ["far"])
        XCTAssertNil(NowRoute.make([try spot("too-far", 37.0, 137.0)], input: input(12)))
        XCTAssertNil(NowRoute.make([], input: input(12)))
        // 近い所だけで足りるなら、遠い所は入れない
        XCTAssertFalse(names(NowRoute.make(try city() + [far], input: input(9))).contains("far"))
    }

    /// 下書き、その日だけの催し、山と島は勧めない
    func testSkipsPlacesThatCannotBeVisitedNow() throws {
        let spots = [try spot("draft", 36.57, 136.65, stage: "review"), try spot("matsuri", 36.57, 136.65, category: "祭り"),
                     try spot("yama", 36.57, 136.65, category: "山岳"), try spot("shima", 36.57, 136.65, category: "島")]
        XCTAssertNil(NowRoute.make(spots, input: input(12)))
    }

    /// 今の季節の案内が無い所は後回し
    func testOffSeasonPlacesComeLater() throws {
        let spots = [try spot("sakura", 36.57, 136.65, seasons: ["spring"]), try spot("winter", 36.56, 136.65, seasons: ["winter"])]
        XCTAssertEqual(names(NowRoute.make(spots, input: input(15, 20))), ["winter"])
    }

    // MARK: - 夜、明日、夜明け前

    /// 日の入りのあとは、夜の案内がある所だけ
    func testAfterSunsetPicksNightPlaces() throws {
        let route = try XCTUnwrap(NowRoute.make(try city(), input: input(18, 20)))
        XCTAssertEqual(route.when, .tonight)
        XCTAssertEqual(names(route), ["yozakura"])
        XCTAssertEqual(NowRoute.title(route), "今夜、1か所")
        XCTAssertEqual(rows(route).map(\.note), ["夜におすすめ"])
        let many = try (0..<5).map { try spot("night\($0)", 36.57 + Double($0) * 0.01, 136.65, times: ["night"]) }
        let night = try XCTUnwrap(NowRoute.make(many, input: input(18)))
        XCTAssertEqual(night.stops.count, NowRoute.maxNightStops)
        XCTAssertTrue(rows(night).allSatisfy { ($0.arrive ?? .max) <= NowRoute.nightLast })
    }

    /// 夜の所が無い、夜が遅いときは、明日の朝から
    func testFallsBackToTomorrowMorning() throws {
        let day = try city().filter { !$0.timeKeys.contains("night") }
        for (spots, at) in [(day, input(18)), (try city(), input(23))] {
            let route = try XCTUnwrap(NowRoute.make(spots, input: at))
            XCTAssertEqual(route.when, .tomorrow)
            XCTAssertEqual(route.ymd, "2026-12-23")
            XCTAssertEqual(route.start, TripTimes.defaultStart)
            XCTAssertFalse(route.when.followsNow)
            XCTAssertGreaterThanOrEqual(route.stops.count, NowRoute.wantedStops)
            XCTAssertEqual(NowRoute.subline(route, now: at.now), "今日はもう日が沈みました。明日の朝に回るときの順番です")
        }
    }

    /// 🔴 もう回れない時刻は旅行プランを作らない。まだの所を「行きたい場所」に入れ、全部入ったら一覧へ戻る
    func testTomorrowOffersWishlistThenBack() {
        XCTAssertEqual(NowRoute.goLabel(.tomorrow, toWish: 3), "3か所を行きたい場所に入れる")
        XCTAssertEqual(NowRoute.goLabel(.tomorrow, toWish: 0), "近くの一覧に戻る")
        for when in [NowRoute.When.today, .tonight, .morning] {
            XCTAssertEqual(NowRoute.goLabel(when, toWish: 3), "これで行く")
        }
    }

    /// 夜明け前に開いたら、今日の朝 9:00 から
    func testBeforeDawnStartsInTheMorning() throws {
        let route = try XCTUnwrap(NowRoute.make(try city(), input: input(3)))
        XCTAssertEqual(route.when, .morning)
        XCTAssertEqual(route.ymd, "2026-12-22")
        XCTAssertGreaterThanOrEqual(rows(route).first?.arrive ?? 0, TripTimes.defaultStart)
    }

    /// 間に合わなくなった、日が沈んだ、日付が変わったら選び直す
    func testStale() throws {
        let today = try XCTUnwrap(NowRoute.make(try city(), input: input(13, 5)))
        XCTAssertFalse(today.isStale(today: "2026-12-22", now: 13 * 60 + 10))
        XCTAssertTrue(today.isStale(today: "2026-12-22", now: 15 * 60), "もう間に合わない3か所を出し続けている")
        XCTAssertTrue(today.isStale(today: "2026-12-22", now: 17 * 60))
        XCTAssertTrue(today.isStale(today: "2026-12-23", now: 13 * 60))
        let tomorrow = try XCTUnwrap(NowRoute.make(try city(), input: input(23)))
        XCTAssertFalse(tomorrow.isStale(today: "2026-12-22", now: 23 * 60 + 30))
        XCTAssertTrue(tomorrow.isStale(today: "2026-12-23", now: 5))
    }

    // MARK: - 替える

    /// 近い別の所へ順に替わり、一巡したら初めに戻る。ほかの所は変わらず、日の入りにも間に合う
    func testSwapWalksThroughNearbyPlacesAndComesBack() throws {
        var route = try XCTUnwrap(NowRoute.make(try city(), input: input(13, 5)))
        let first = names(route)
        var seen = [first[1]]
        for _ in 0..<10 {
            XCTAssertTrue(route.swap(at: 1))
            XCTAssertEqual(route.stops[0].slug, first[0])
            XCTAssertEqual(route.stops[2].slug, first[2])
            XCTAssertLessThanOrEqual(rows(route).last?.arrive ?? .max, 16 * 60 + 39 + NowRoute.sunsetGrace)
            if route.stops[1].slug == first[1] { break }
            XCTAssertFalse(seen.contains(route.stops[1].slug), "同じ所を続けて出さない")
            seen.append(route.stops[1].slug)
        }
        XCTAssertEqual(route.stops[1].slug, first[1], "一巡したら初めの所")
        XCTAssertGreaterThan(seen.count, 1)
        XCTAssertFalse(seen.contains("yozakura"), "夜だけの所には替えない")
    }

    /// 替えると、そこから後ろの時刻が動く
    func testSwapMovesLaterTimes() throws {
        let spots = [try spot("a", 36.57, 136.65, category: "橋"), try spot("b", 36.56, 136.65, category: "庭園"),
                     try spot("c", 36.55, 136.65, category: "駅"), try spot("d", 36.54, 136.65, category: "寺社")]
        var route = try XCTUnwrap(NowRoute.make(Array(spots.prefix(3)), input: input(9)))
        XCTAssertEqual(names(route), ["a", "b", "c"])
        let before = rows(route).map(\.arrive)
        XCTAssertFalse(route.swap(at: 1), "替える先が無ければ、そのまま")
        XCTAssertEqual(rows(route).map(\.arrive), before)

        route = try XCTUnwrap(NowRoute.make(spots, input: input(12, 30)))
        XCTAssertEqual(names(route), ["a", "b", "c"], "4か所目は日の入りに間に合わない")
        let old = rows(route).map(\.arrive)
        XCTAssertTrue(route.swap(at: 1))
        XCTAssertEqual(names(route), ["a", "d", "c"])
        let new = rows(route).map(\.arrive)
        XCTAssertEqual(new[0], old[0])
        XCTAssertNotEqual(new[2], old[2])
    }

    /// 夕日の所は、日の入りごろに着けるほかの夕方の所に替わる
    func testSwappingTheSunsetStopKeepsTheSunset() throws {
        let spots = try city() + [try spot("kanaiwa", 36.60, 136.60, category: "海岸", times: ["goldenHour", "dusk"])]
        var route = try XCTUnwrap(NowRoute.make(spots, input: input(13, 5)))
        let last = route.stops.count - 1
        let before = route.stops[last]
        XCTAssertTrue(before.timeKeys.contains("goldenHour"))
        XCTAssertTrue(route.swap(at: last))
        XCTAssertNotEqual(route.stops[last].slug, before.slug)
        XCTAssertTrue(route.stops[last].timeKeys.contains("goldenHour"))
        XCTAssertEqual(rows(route).last?.note, "夕日のころ")
        XCTAssertFalse(route.swap(at: 99))
    }

    // MARK: - 時刻と言葉

    /// Apple のマップの見込みが返ったら、その区間の字と後ろの時刻だけが替わる
    func testEstimatesRewriteTheTimes() throws {
        let route = try XCTUnwrap(NowRoute.make(try city(), input: input(13, 5)))
        let legs = TripNow.legs(NowRoute.stops(route))
        let rows = NowRoute.rows(route, start: route.start, legs: legs, estimates: { leg in
            leg.to.number == 2 ? [TripTravel.Estimate(mode: .walking, seconds: 33 * 60)] : []
        })
        XCTAssertEqual(rows[1].move, "歩いて約33分")
        XCTAssertEqual(rows[0].arrive, 13 * 60 + 10)
        XCTAssertEqual(rows[1].arrive, 15 * 60 + 15)
        XCTAssertEqual(rows[2].arrive, 16 * 60 + 40)
        // 聞いても返らなかった遠い区間は、車の目安を言い切らない
        let none = NowRoute.rows(route, start: route.start, legs: legs, settled: { _ in true })
        XCTAssertEqual(none.last?.move, "行き方は地図で確かめてください")
        XCTAssertEqual(none.last?.arrive, self.rows(route).last?.arrive)
    }

    /// 見込みで日の入りを過ぎたら、過ぎると書く
    func testNoteSaysWhenItIsAfterSunset() {
        XCTAssertEqual(NowRoute.note(17 * 60, times: ["day"], light: light), "日の入りのあと")
        XCTAssertEqual(NowRoute.note(17 * 60, times: ["goldenHour"], light: light), "日の入りのあと")
        XCTAssertEqual(NowRoute.note(17 * 60, times: ["night"], light: light), "夜におすすめ")
        XCTAssertNil(NowRoute.note(12 * 60, times: ["goldenHour"], light: light))
        XCTAssertNil(NowRoute.note(nil, times: ["goldenHour"], light: light))
    }

    /// 保存するのは今日1日。「旅のいま」と同じ時刻になる
    func testSavedPlanShowsTheSameTimesInTripNow() throws {
        let route = try XCTUnwrap(NowRoute.make(try city(), input: input(13, 5)))
        XCTAssertEqual(NowRoute.planDays(route).map(\.items), [route.stops.map { TripItem.spot(spotId: $0.spotId, note: nil) }])
        XCTAssertEqual(NowRoute.planTitle(route), "金沢市を回る")
        let first = NowRoute.firstArrival(start: route.start, here: here, first: route.stops[0].coords)
        let estimates: (TripTravel.Leg) -> [TripTravel.Estimate] = { _ in [TripTravel.Estimate(mode: .automobile, seconds: 1200)] }
        let stops = NowRoute.stops(route)
        XCTAssertEqual(NowRoute.rows(route, start: route.start, legs: TripNow.legs(stops), estimates: estimates).map(\.arrive),
                       TripNow.arrivals(stops, start: first, light: light, estimates: estimates))
    }

    func testWords() throws {
        let route = try XCTUnwrap(NowRoute.make(try city(), input: input(13, 5)))
        let noon = try XCTUnwrap(TripPlanText.date(fromYMD: "2026-12-22")?.addingTimeInterval(4 * 3600))
        XCTAssertEqual(NowRoute.eyebrow(route, now: 13 * 60 + 5, date: noon), "12月22日\u{3000}いま 13:05")
        XCTAssertEqual(NowRoute.title(route), "日の入りまで、3か所")
        XCTAssertEqual(NowRoute.subline(route, now: route.start), "いまいる所から車で約5分。日の入りは16:39")
        XCTAssertEqual(NowRoute.arriveLine(13 * 60 + 20), "13:20に着く")
        XCTAssertEqual(NowRoute.spoken(rows(route)[2]), "3番目、uchinada、16時30分に着く、夕日のころ")
        XCTAssertEqual(NowRoute.entryLine(now: 13 * 60, sunset: 999), "日の入りまでに行ける所を、順番にします")
        XCTAssertEqual(NowRoute.entryLine(now: 18 * 60, sunset: 999), "今夜か明日に行ける所を、順番にします")
        XCTAssertEqual(TripNow.moveLine(from: NowRoute.stops(route)[0], to: NowRoute.stops(route)[1]), "kenrokuenから歩いて約25分")
    }

    /// 現在地と今から、日付と日の入りを読む（日本の朝でも今日の日付）
    func testInputReadsTheLocalDay() throws {
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let morning = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-31T08:05:00+09:00"))
        let input = NowRoute.input(here: here, at: morning, zone: tokyo, wished: ["a"])
        XCTAssertEqual(input.today, "2026-12-31")
        XCTAssertEqual(input.tomorrow, "2027-01-01")
        XCTAssertEqual(input.now, 8 * 60 + 5)
        XCTAssertEqual(input.month, 12)
        let sunset = try XCTUnwrap(input.light?.sunset)
        XCTAssertTrue((16 * 60 + 30...17 * 60).contains(sunset), "\(sunset)")
        XCTAssertNotNil(input.tomorrowLight?.goldenStart)
    }
}
