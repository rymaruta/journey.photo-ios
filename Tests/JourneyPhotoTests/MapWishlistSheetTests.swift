import XCTest
@testable import JourneyPhoto

/// マップの札から開くシート（板 18c・2026-12-21）の言葉と、日の入りと天気の決まり
final class MapWishlistSheetTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// 2026-12-21 12:00 JST
    private let noon = Date(timeIntervalSince1970: 1_797_822_000)

    private func spot(_ slug: String, lat: Double, lng: Double, country: String? = nil,
                      timeZone: String? = nil) throws -> OfficialSpot {
        var fields = ["\"spotId\":\"sp_\(slug)\"", "\"slug\":\"\(slug)\"", "\"name\":\"\(slug)\"", "\"stage\":\"published\"",
                      "\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}"]
        fields.append(country.map { "\"region\":{\"prefecture\":null,\"city\":null,\"country\":\"\($0)\"}" }
                      ?? "\"region\":{\"prefecture\":\"京都府\",\"city\":\"京都市\"}")
        if let timeZone { fields.append("\"timeZone\":\"\(timeZone)\"") }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func official(_ spot: OfficialSpot) throws -> SavedSpotsMap.Item {
        let rows = OfficialWishlist.rows(keys: ["SPOT-\(spot.slug)"], index: [spot])
        return SavedSpotsMap.item(try XCTUnwrap(rows.first))
    }

    private func place(_ slug: String, _ lat: Double, _ lng: Double) -> SavedSpotsMap.Item {
        SavedSpotsMap.item(DerivedSpot.Place(label: slug, slug: slug, photos: [], broader: [],
                                             categories: [], coords: Photo.Coords(lat: lat, lng: lng)))
    }

    private func expectedSunset(_ lat: Double, _ lng: Double, in zone: TimeZone) -> String? {
        guard let ymd = SpotLight.ymd(offset: 0, from: noon, in: zone),
              let times = SunTimes.compute(ymd, lat: lat, lng: lng) else { return nil }
        return SunTimes.clock(times.sunset, in: zone).map(LightForecastText.shortClock)
    }

    // MARK: - 日の入り

    /// 観光スポットは台帳の時刻帯で、今日の日の入りを端末で計算する（光の時刻の式と同じ値）
    func testOfficialSpotSunsetUsesItsTimeZone() throws {
        let fushimi = try official(try spot("fushimi-inari", lat: 34.9671, lng: 135.7727))
        let expected = try XCTUnwrap(expectedSunset(34.9671, 135.7727, in: tokyo))
        XCTAssertEqual(MapWishlistSheetText.line(for: fushimi, forecast: nil, now: noon), "日の入り \(expected)")

        let honolulu = TimeZone(identifier: "Pacific/Honolulu")!
        let waikiki = try official(try spot("waikiki", lat: 21.2766, lng: -157.8278, country: "アメリカ",
                                            timeZone: "Pacific/Honolulu"))
        let hawaii = try XCTUnwrap(expectedSunset(21.2766, -157.8278, in: honolulu))
        XCTAssertEqual(MapWishlistSheetText.line(for: waikiki, forecast: nil, now: noon), "日の入り \(hawaii)",
                       "海外のスポットを日本の時計で言っている")
    }

    /// 撮影地は国を持たないので、日本の中の座標だけ日本の時計で言う。海外は出さない（作り話の時刻を言わない）
    func testDerivedPlaceSunsetOnlyInsideJapan() {
        let arashiyama = place("arashiyama", 35.0094, 135.6668)
        XCTAssertEqual(MapWishlistSheetText.line(for: arashiyama, forecast: nil, now: noon),
                       expectedSunset(35.0094, 135.6668, in: tokyo).map { "日の入り \($0)" })
        XCTAssertNil(MapWishlistSheetText.line(for: place("paris", 48.8566, 2.3522), forecast: nil, now: noon),
                     "海外の撮影地に日本の時計で日の入りを言っている")
        XCTAssertTrue(MapWishlistSheetText.isInJapan(Photo.Coords(lat: 26.2124, lng: 127.6809)), "那覇が入らない")
        XCTAssertTrue(MapWishlistSheetText.isInJapan(Photo.Coords(lat: 45.5228, lng: 141.9367)), "宗谷岬が入らない")
        XCTAssertFalse(MapWishlistSheetText.isInJapan(Photo.Coords(lat: 37.5665, lng: 126.978)), "ソウルが入る")
        let inside: [(String, Double, Double)] = [
            ("与那国島", 24.4676, 122.9876), ("父島", 27.0942, 142.1919), ("福岡", 33.5902, 130.4017),
            ("五島の福江", 32.6953, 128.8406), ("対馬", 34.2033, 129.2876), ("足摺岬", 32.7253, 133.0186),
            ("萩", 34.4081, 131.3989), ("隠岐", 36.2056, 133.3225), ("佐渡", 38.0186, 138.3681),
            ("函館", 41.7687, 140.7288), ("知床", 44.0700, 145.1300),
        ]
        for (name, lat, lng) in inside {
            XCTAssertTrue(MapWishlistSheetText.isInJapan(Photo.Coords(lat: lat, lng: lng)), "\(name)が入らない")
        }
        let outside: [(String, Double, Double)] = [
            ("釜山", 35.1796, 129.0756), ("蔚山", 35.5384, 129.3114), ("済州島", 33.4996, 126.5312),
            ("鬱陵島", 37.4844, 130.9057), ("台北", 25.0330, 121.5654), ("上海", 31.2304, 121.4737),
            ("ウラジオストク", 43.1155, 131.8855), ("ユジノサハリンスク", 46.9591, 142.7380),
        ]
        for (name, lat, lng) in outside {
            XCTAssertFalse(MapWishlistSheetText.isInJapan(Photo.Coords(lat: lat, lng: lng)), "\(name)が入る")
        }
    }

    /// 座標の無い場所は出さない
    func testNoCoordsNoLine() {
        let item = SavedSpotsMap.item(DerivedSpot.Place(label: "x", slug: "x", photos: [], broader: [],
                                                        categories: [], coords: nil))
        XCTAssertNil(MapWishlistSheetText.line(for: item, forecast: nil, now: noon))
    }

    // MARK: - 天気（Pro）

    /// 予報に今日の日があれば、その日の入りと夕方の天気。予報の読めない場所は日の入りだけ
    func testForecastAddsEveningWeather() throws {
        let fushimi = try official(try spot("fushimi-inari", lat: 34.9671, lng: 135.7727))
        let today = LightForecast.Day(date: "2026-12-21",
                                      sunset: .init(at: "2026-12-21T07:46:00.000Z", clock: "16:46"),
                                      evening: .init(weather: .clear, chance: .high))
        let forecast = LightForecast.Place(key: "SPOT-fushimi-inari", slug: "fushimi-inari", name: "伏見稲荷大社",
                                           timeZone: "Asia/Tokyo", forecast: true, days: [today])
        XCTAssertEqual(MapWishlistSheetText.line(for: fushimi, forecast: forecast, now: noon), "日の入り 16:46、晴れ")

        let noWeather = LightForecast.Place(key: "SPOT-fushimi-inari", slug: "fushimi-inari", name: "伏見稲荷大社",
                                            timeZone: "Asia/Tokyo", forecast: false, days: [today])
        XCTAssertEqual(MapWishlistSheetText.line(for: fushimi, forecast: noWeather, now: noon), "日の入り 16:46",
                       "予報の読めない場所に天気を言っている")

        // 予報に今日の日が無ければ、端末で計算した日の入り
        let stale = LightForecast.Place(key: "SPOT-fushimi-inari", slug: "fushimi-inari", name: "伏見稲荷大社",
                                        timeZone: "Asia/Tokyo", forecast: true,
                                        days: [LightForecast.Day(date: "2026-12-19")])
        XCTAssertEqual(MapWishlistSheetText.line(for: fushimi, forecast: stale, now: noon),
                       expectedSunset(34.9671, 135.7727, in: tokyo).map { "日の入り \($0)" })
    }

    func testForecastByKey() {
        let a = LightForecast.Place(key: "SPOT-a", slug: "a", name: "A", timeZone: nil, forecast: true, days: [])
        let map = MapWishlistSheetText.forecastByKey(LightForecast(places: [a, a]))
        XCTAssertEqual(map.count, 1)
        XCTAssertEqual(map["SPOT-a"]?.name, "A")
        XCTAssertTrue(MapWishlistSheetText.forecastByKey(nil).isEmpty)
    }

    // MARK: - 行を押したとき（1.6.33）

    /// 写真と名前は、開ける場所ならページを開く。開けない場所は今までどおり選び、選べもしない場所は何もしない
    func testLeftTapOpensThePlace() throws {
        let fushimi = try official(try spot("fushimi-inari", lat: 34.9671, lng: 135.7727))
        XCTAssertEqual(MapWishlistSheetText.leftTap(fushimi), .open)
        XCTAssertEqual(MapWishlistSheetText.leftTap(place("arashiyama", 35.0094, 135.6668)), .open)

        let base = place("arashiyama", 35.0094, 135.6668)
        let closed = SavedSpotsMap.Item(target: base.target, key: base.key, name: base.name, subtitle: nil, coords: base.coords,
                                        imageURL: nil, canOpen: false, isDraft: false)
        XCTAssertEqual(MapWishlistSheetText.leftTap(closed), .select, "開けないが選べる場所を押しても選ばない")

        let unknown = SavedSpotsMap.item(try XCTUnwrap(OfficialWishlist.rows(keys: ["SPOT-takaya-jinja"], index: []).first))
        XCTAssertEqual(MapWishlistSheetText.leftTap(unknown), .none)
    }

    /// 読み上げは「開く」と「旅行プランに選ぶ」を別の操作で言い、選んだ順は丸の側が言う
    func testOpenAndSelectAreSpokenApart() throws {
        let fushimi = try official(try spot("fushimi-inari", lat: 34.9671, lng: 135.7727))
        XCTAssertEqual(MapWishlistSheetText.leftHint(fushimi), "観光スポットの画面を開きます")
        XCTAssertEqual(MapWishlistSheetText.selectAccessibility(name: "白川郷"), "「白川郷」を旅行プランに選ぶ")
        XCTAssertEqual(MapWishlistSheetText.selectedValue(order: 2), "2番目に選んでいます")
        XCTAssertEqual(MapWishlistSheetText.selectedValue(order: nil), "")
        let unknown = SavedSpotsMap.item(try XCTUnwrap(OfficialWishlist.rows(keys: ["SPOT-takaya-jinja"], index: []).first))
        XCTAssertEqual(MapWishlistSheetText.leftHint(unknown), "", "押せない行に操作の案内がある")
    }

    /// 右の丸の当たりは、半分の高さのシートで縮んで描かれても 56pt 以上
    @MainActor
    func testSelectTargetStaysWide() async {
        XCTAssertGreaterThanOrEqual(MapWishlistSheet.selectWidth * JPSheetTap.floatingScale, 56)
        XCTAssertGreaterThanOrEqual(MapWishlistSheet.rowHeight * JPSheetTap.floatingScale, 56)
    }

    // MARK: - 言葉

    func testWords() {
        XCTAssertEqual(MapWishlistSheetText.eyebrow(showsWeather: true, nearestFirst: false), "今日の日の入りと天気")
        XCTAssertEqual(MapWishlistSheetText.eyebrow(showsWeather: false, nearestFirst: false), "今日の日の入り")
        // 作る口は今ある入口と同じ字
        XCTAssertEqual(MapWishlistSheetText.createLabel(selected: 0), MyPageWishlistText.makeTrip)
        XCTAssertEqual(MapWishlistSheetText.createLabel(selected: 3), SavedSpotsTrip.createLabel(count: 3))
        XCTAssertEqual(MapWishlistSheetText.line(sunset: "05:42", weather: .rain), "日の入り 5:42、雨")
        XCTAssertNil(MapWishlistSheetText.line(sunset: nil, weather: .clear), "日の入りが無いのに天気だけ言う")
        XCTAssertEqual(MapWishlistSheetText.rowAccessibility(name: "白川郷", distance: nil, line: "日の入り 16:39"), "白川郷、日の入り 16:39")
        XCTAssertEqual(MapWishlistSheetText.rowAccessibility(name: "白川郷", distance: nil, line: nil), "白川郷")
    }

    /// 近い順に並んでいる回は、眉がその並びを言う。読み上げは名前のすぐ後に距離
    func testNearestFirstWords() {
        XCTAssertEqual(MapWishlistSheetText.eyebrow(showsWeather: false, nearestFirst: true), "現在地から近い順")
        XCTAssertEqual(MapWishlistSheetText.eyebrow(showsWeather: true, nearestFirst: true), "現在地から近い順")
        XCTAssertEqual(MapWishlistSheetText.rowAccessibility(name: "白川郷", distance: "約3.2km", line: "日の入り 16:39"),
                       "白川郷、約3.2km、日の入り 16:39")
    }

    func testPlanLine() {
        let dated = TripPlan(planId: "p", title: "京都", startDate: "2026-12-26", endDate: "2026-12-28")
        XCTAssertEqual(MapWishlistSheetText.planLine(dated),
                       (TripPlanText.period(start: "2026-12-26", end: "2026-12-28") ?? "") + "、0か所")
        XCTAssertEqual(MapWishlistSheetText.planLine(TripPlan(planId: "q", title: "x")), "日付未定、0か所")
    }

    /// 文に中黒を使わない（画面の言葉の決まり）
    func testNoMiddleDot() throws {
        let words = [MapWishlistSheetText.eyebrow(showsWeather: true, nearestFirst: false), MapWishlistSheetText.mapLink,
                     MapWishlistSheetText.allPlansLink, MapWishlistSheetText.noPlansTitle,
                     MapWishlistSheetText.plansFailed, MapWishlistSheetText.selectHint]
        for w in words { XCTAssertFalse(w.contains("・") || w.contains("·"), w) }
    }
}
