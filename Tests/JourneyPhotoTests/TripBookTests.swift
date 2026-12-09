import XCTest
@testable import JourneyPhoto

/// 写真が「旅」にまとまるところ。**ここが間違うと、関係ない写真が
/// 1つの旅に紛れ込む**——一冊の意味が壊れるので、規則ごとに見張る。
final class TripBookTests: XCTestCase {

    /// **投稿者を必ず入れる。** 旅は1人のものなので、身元の分からない
    /// 写真は束ねない規則（`TripOwnershipTests`）。実データの写真は
    /// 全部 `userId` を持っている（30/30）
    private func photo(_ id: String, date: String?, place: String? = nil,
                       likes: Int? = nil, user: String = "owner") throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"",
                      "\"userId\":\"\(user)\""]
        if let date { fields.append("\"date\":\"\(date)\"") }
        if let place { fields.append("\"location\":\"\(place)\"") }
        if let likes { fields.append("\"likes\":\(likes)") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    /// 連続した日は1つの旅
    func testConsecutiveDaysBecomeOneTrip() throws {
        let trips = TripBook.trips(from: [
            try photo("a", date: "2026-05-01"),
            try photo("b", date: "2026-05-02"),
            try photo("c", date: "2026-05-03"),
        ])
        XCTAssertEqual(trips.count, 1)
        XCTAssertEqual(trips.first?.photos.map(\.id), ["a", "b", "c"], "旅の進む向き（古い順）で並ぶ")
        XCTAssertEqual(trips.first?.days, 3)
    }

    /// **中日に撮らなくてもつながる**（移動日に1枚も撮らないのはよくある）
    func testAGapOfThreeDaysStillOneTrip() throws {
        let trips = TripBook.trips(from: [
            try photo("a", date: "2026-05-01"),
            try photo("b", date: "2026-05-04"),
        ])
        XCTAssertEqual(trips.count, 1, "3日空いても同じ旅")
    }

    /// 離れすぎていれば別の旅
    func testAWeekApartIsAnotherTrip() throws {
        let trips = TripBook.trips(from: [
            try photo("a", date: "2026-05-01"),
            try photo("b", date: "2026-05-02"),
            try photo("c", date: "2026-05-20"),
            try photo("d", date: "2026-05-21"),
        ])
        XCTAssertEqual(trips.count, 2)
        XCTAssertEqual(trips.first?.photos.map(\.id), ["c", "d"], "新しい旅が先頭")
    }

    /// **1枚は旅ではない**（ただのその日の写真）
    func testASinglePhotoIsNotATrip() throws {
        XCTAssertTrue(TripBook.trips(from: [try photo("a", date: "2026-05-01")]).isEmpty)
    }

    /// **場所では切らない。** 金沢へ行って帰りに福井へ寄った、は1つの旅。
    /// 切ると「移動そのもの」が消える
    func testDifferentPlacesInTheSameDaysStayOneTrip() throws {
        let trips = TripBook.trips(from: [
            try photo("a", date: "2026-05-01", place: "金沢"),
            try photo("b", date: "2026-05-02", place: "金沢"),
            try photo("c", date: "2026-05-03", place: "福井"),
        ])
        XCTAssertEqual(trips.count, 1)
        XCTAssertEqual(trips.first?.place, "金沢", "いちばん多い撮影地が題")
    }

    /// 日付を持たない写真は混ぜない（いつの旅か決まらない）
    func testUndatedPhotosAreLeftOut() throws {
        let trips = TripBook.trips(from: [
            try photo("a", date: "2026-05-01"),
            try photo("b", date: "2026-05-02"),
            try photo("none", date: nil),
        ])
        XCTAssertEqual(trips.first?.photos.map(\.id), ["a", "b"])
    }

    /// 表紙は**いいねがいちばん多い1枚**
    func testCoverIsTheMostLikedPhoto() throws {
        let trips = TripBook.trips(from: [
            try photo("a", date: "2026-05-01", likes: 1),
            try photo("b", date: "2026-05-02", likes: 9),
        ])
        XCTAssertEqual(trips.first?.cover?.id, "b")
    }

    /// 同じ日だけの旅は「1日」
    func testSameDayTripIsOneDay() throws {
        let trips = TripBook.trips(from: [
            try photo("a", date: "2026-05-01"),
            try photo("b", date: "2026-05-01"),
        ])
        XCTAssertEqual(trips.first?.days, 1)
    }
}

/// 足取り（ルート図の点）の出し方。
final class TripRouteTests: XCTestCase {

    private func photo(_ id: String, place: String?, date: String = "2026-05-01") throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"",
                      "\"userId\":\"owner\"", "\"date\":\"\(date)\""]
        if let place { fields.append("\"location\":\"\(place)\"") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func trip(_ photos: [Photo]) throws -> TripBook.Trip {
        try XCTUnwrap(TripBook.trips(from: photos).first)
    }

    private func places(_ photos: [Photo]) throws -> [String] {
        TripBook.routeStops(of: try trip(photos)).map(\.place)
    }

    /// **同じ場所が続いたらまとめる**（「金沢・金沢・福井」→「金沢・福井」）
    func testCollapsesRepeatedPlaces() throws {
        XCTAssertEqual(try places([
            try photo("a", place: "金沢"),
            try photo("b", place: "金沢"),
            try photo("c", place: "福井"),
        ]), ["金沢", "福井"])
    }

    /// **1か所しか無い旅では出さない。** 点が1つあるだけの「足取り」は
    /// かえって壊れて見える（実機の絵で見つけた）
    func testASinglePlaceIsNotARoute() throws {
        XCTAssertTrue(try places([try photo("a", place: "三条市, 日本"),
                                  try photo("b", place: "三条市, 日本")]).isEmpty)
    }

    /// 撮影地が1枚も無ければ空
    func testNoPlacesMeansNoRoute() throws {
        XCTAssertTrue(try places([try photo("a", place: nil), try photo("b", place: nil)]).isEmpty)
    }

    /// 離れた場所へ戻ってきた場合は、戻りも1歩として残す
    func testGoingBackIsPartOfTheRoute() throws {
        XCTAssertEqual(try places([
            try photo("a", place: "金沢"),
            try photo("b", place: "福井"),
            try photo("c", place: "金沢"),
        ]), ["金沢", "福井", "金沢"])
    }

    /// 点には**その場所に着いた日**が付く（板「DAY 3 · 福井」）
    func testStopsCarryTheDayTheyWereReached() throws {
        let stops = TripBook.routeStops(of: try trip([
            try photo("a", place: "金沢", date: "2026-09-12"),
            try photo("b", place: "金沢", date: "2026-09-13"),
            try photo("c", place: "福井", date: "2026-09-14"),
        ]))
        XCTAssertEqual(stops, [TripBook.RouteStop(day: 1, place: "金沢"),
                               TripBook.RouteStop(day: 3, place: "福井")])
    }

    /// 図に載せきれないときは間引く。**最初と最後は必ず残す**
    func testSamplingKeepsTheEnds() {
        let stops = (1...7).map { TripBook.RouteStop(day: $0, place: "P\($0)") }
        let sampled = TripBook.sampledStops(stops, limit: 4)
        XCTAssertEqual(sampled.count, 4)
        XCTAssertEqual(sampled.first?.place, "P1")
        XCTAssertEqual(sampled.last?.place, "P7")
        XCTAssertEqual(TripBook.sampledStops(Array(stops.prefix(3)), limit: 4).count, 3, "少なければそのまま")
    }

    /// 間引いたあとに**同じ地名が隣り合わない**（行って戻った旅 A,B,A,B,C）
    func testSamplingDoesNotLeaveRepeatedNeighbours() {
        let stops = ["A", "B", "A", "B", "C"].enumerated().map {
            TripBook.RouteStop(day: $0.offset + 1, place: $0.element)
        }
        let places = TripBook.sampledStops(stops, limit: 4).map(\.place)
        XCTAssertEqual(places.first, "A")
        XCTAssertEqual(places.last, "C")
        for (left, right) in zip(places, places.dropFirst()) {
            XCTAssertNotEqual(left, right, "同じ地名の点が隣に並んでいる: \(places)")
        }
    }

    /// **行き来した旅は、間引いてまとめると点1つになる**（A,B,A,B,A,B,A → A,A,A,A）。
    /// 点1つの図は出さない（空を返す＝呼ぶ側は `isEmpty` で図ごと出さない）
    func testSamplingThatCollapsesToOnePlaceShowsNoRoute() {
        let stops = ["A", "B", "A", "B", "A", "B", "A"].enumerated().map {
            TripBook.RouteStop(day: $0.offset + 1, place: $0.element)
        }
        XCTAssertEqual(TripBook.sampledStops(stops, limit: 4), [])
    }

    /// まとめた終点は**最後の日**を残す（終点の DAY が旅の途中の日にならない）
    func testSamplingKeepsTheLastDayAtTheEnd() {
        // 7か所・limit 4 → 0,2,4,6 番目 = X, A(3日目), B, B(7日目)
        let stops = ["X", "Y", "A", "Z", "B", "C", "B"].enumerated().map {
            TripBook.RouteStop(day: $0.offset + 1, place: $0.element)
        }
        XCTAssertEqual(TripBook.sampledStops(stops, limit: 4),
                       [TripBook.RouteStop(day: 1, place: "X"),
                        TripBook.RouteStop(day: 3, place: "A"),
                        TripBook.RouteStop(day: 7, place: "B")])
    }
}

/// 旅の一冊・背表紙に出す文字と数（板 03・16）。
final class TripBookFactsTests: XCTestCase {

    private func photo(_ id: String, date: String? = nil, created: String? = nil,
                       place: String? = nil, lat: Double? = nil, lng: Double? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"",
                      "\"userId\":\"owner\""]
        if let date { fields.append("\"date\":\"\(date)\"") }
        if let created { fields.append("\"createdAt\":\"\(created)\"") }
        if let place { fields.append("\"location\":\"\(place)\"") }
        if let lat, let lng { fields.append("\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func utc(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: text + "T00:00:00Z")!
    }

    // MARK: 期間の範囲

    /// 板の「2026.09.12 — 09.14」
    func testRangeWithinAYear() {
        XCTAssertEqual(TripBook.dateRange(from: utc("2026-09-12"), to: utc("2026-09-14")),
                       "2026.09.12 — 09.14")
    }

    /// 同じ日は1つだけ
    func testRangeOfOneDay() {
        XCTAssertEqual(TripBook.dateRange(from: utc("2026-09-12"), to: utc("2026-09-12")), "2026.09.12")
    }

    /// **年をまたいだら終わりにも年**（「— 01.02」ではどの年か読めない）
    func testRangeAcrossYears() {
        XCTAssertEqual(TripBook.dateRange(from: utc("2025-12-30"), to: utc("2026-01-02")),
                       "2025.12.30 — 2026.01.02")
    }

    /// 日の段の日付
    func testMonthDay() {
        XCTAssertEqual(TripBook.monthDay(utc("2026-09-03")), "09.03")
    }

    /// **投稿日時は渡した時刻帯（アプリでは端末の時刻帯）の暦日で数える**（`day(of:in:)`。旅には
    /// 使わなくなったが、「1年前の今ごろ」が使う）。日本時間の朝（0〜9 時）の投稿は UTC ではまだ前の日
    func testPostedTimesUseTheLocalDayInTokyo() throws {
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let morning = try photo("morning", created: "2026-05-01T22:00:00.000Z")   // JST 5/2 07:00
        let evening = try photo("evening", created: "2026-05-02T10:00:00.000Z")   // JST 5/2 19:00
        XCTAssertEqual(TripBook.day(of: morning, in: tokyo), utc("2026-05-02"))
        XCTAssertEqual(TripBook.day(of: evening, in: tokyo), utc("2026-05-02"))
    }

    /// 西の時刻帯でも同じ規則。**暦の日で数える**（5/1 20:00 → 5/3 08:00 は2日離れている）
    func testPostedTimesUseTheLocalDayInLosAngeles() throws {
        let losAngeles = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let a = try XCTUnwrap(TripBook.day(of: try photo("a", created: "2026-05-02T03:00:00.000Z"), in: losAngeles))
        let b = try XCTUnwrap(TripBook.day(of: try photo("b", created: "2026-05-03T15:00:00.000Z"), in: losAngeles))
        XCTAssertEqual(a, utc("2026-05-01"))
        XCTAssertEqual(b, utc("2026-05-03"))
        XCTAssertEqual(TripBook.calendarDays(from: a, to: b), 2)
    }

    /// 🔴 **撮影日の無い写真は旅に入れない**（2026-10-02 の owner「分類めちゃくちゃ」）。
    /// 投稿日で代用すると、昔の旅をまとめて上げた日に別々の旅が1冊になった
    /// （実データ: 1月20日に上げた19枚が、パリ・北海道・香川・茨城をまたいで「1日の旅」）
    func testPhotosWithoutTakenDayAreNotATrip() throws {
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let bulk = [
            try photo("paris", created: "2026-01-20T01:00:00.000Z"),
            try photo("hokkaido", created: "2026-01-20T01:05:00.000Z"),
            try photo("kagawa", created: "2026-01-20T01:10:00.000Z"),
        ]
        XCTAssertTrue(TripBook.trips(from: bulk, timeZone: tokyo).isEmpty)
    }

    /// 撮影日（日付だけ）は時刻帯に関係なく書いてある日のまま
    func testTakenDateIgnoresTheTimeZone() throws {
        let losAngeles = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-09-12"), try photo("b", date: "2026-09-14"),
        ], timeZone: losAngeles).first)
        XCTAssertEqual(TripBook.dateRange(from: trip.start, to: trip.end), "2026.09.12 — 09.14")
    }

    // MARK: 題

    /// 旅の記録の中の題は**場所の名前だけ**（2026-11-15 owner「毎回『の旅』が入るけど、分かるからいらない」）
    func testTitleIsJustThePlace() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-09-12", place: "金沢"),
            try photo("b", date: "2026-09-13", place: "金沢"),
        ]).first)
        XCTAssertEqual(TripBook.title(of: trip), "金沢", "旅の記録の中の題に「の旅」が付いている")
        XCTAssertFalse(TripBook.titleIsPeriod(trip))
        XCTAssertEqual(TripBook.spokenTitle(of: trip), "旅、金沢", "読み上げで旅だと分からない")
        // 旅の記録の外（共有・ホームの札）は文脈が無いので「の旅」を残す
        XCTAssertEqual(TripBook.tripTitle(of: trip), "金沢の旅")
    }

    /// 撮影地の無い旅は「旅の記録」と呼ばない（タブの名前と重なって中身が分からない）。題は期間で、
    /// 下の1行・表紙の1行には期間を重ねない
    func testTitleWithoutPlaceIsThePeriod() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-09-12"), try photo("b", date: "2026-09-14"),
        ]).first)
        XCTAssertEqual(TripBook.title(of: trip), "2026.09.12 — 09.14")
        XCTAssertTrue(TripBook.titleIsPeriod(trip))
        XCTAssertEqual(TripStyle.coverDateLine(trip), "3日間", "題の期間を下の1行で繰り返している")
        // 旅の記録の外は「旅の記録」のまま（期間は隣に別に出る）
        XCTAssertEqual(TripBook.tripTitle(of: trip), "旅の記録")
    }

    /// 撮影地のある旅の下の1行は今までどおり期間から
    func testTripLineKeepsThePeriodWhenTitleIsThePlace() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-09-12", place: "金沢"),
            try photo("b", date: "2026-09-14", place: "金沢"),
        ]).first)
        XCTAssertEqual(TripStyle.coverDateLine(trip), "2026.09.12 — 09.14\u{2002}3日間")
    }

    /// 旅の記録の外（共有シートの題・ホームの札）は文脈が無いので「の旅」の付いた題を使う（2026-11-15）
    func testOutsideTheRecordKeepsTheTripWord() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/\(path)"), encoding: .utf8)
        }
        let book = try source("Features/Trips/TripBookView.swift")
        XCTAssertTrue(book.contains("SharePreview(TripBook.tripTitle(of: book))"), "共有シートの題から「の旅」が落ちた")
        let home = try source("Features/Gallery/HomeTopCardView.swift")
        XCTAssertFalse(home.contains("TripBook.title(of:"), "ホームの札が旅の記録の中の題（「の旅」なし）を使っている")
        XCTAssertFalse(home.contains("DeviceTrips.title(of:"), "ホームの札が旅の記録の中の題（「の旅」なし）を使っている")
        XCTAssertTrue(home.contains("TripBook.tripTitle(of: trip)"))
        XCTAssertTrue(home.contains("DeviceTrips.tripTitle(of: trip, name: name)"))
    }

    /// 題は画面に出す形（住所のままにしない・同じ画面の写真の行と揃える・2026-10-11 レビュー）
    func testTitleUsesTheShortPlace() throws {
        let raw = "蔵王キツネ村, 南蔵王七ヶ宿線, 福岡八宮, 白石市, 宮城県, 989-0733, 日本"
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-09-12", place: raw),
            try photo("b", date: "2026-09-13", place: raw),
        ]).first)
        XCTAssertTrue(TripBook.title(of: trip).contains("蔵王キツネ村（宮城県白石市）"))
        XCTAssertFalse(TripBook.title(of: trip).contains("989-0733"))
    }

    /// 旅の一冊の道のりの札・日の見出しも短い形（比べは元の文字のまま）
    func testTripBookViewShowsShortPlaces() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let view = try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/Features/Trips/TripBookView.swift"),
                              encoding: .utf8)
        // 札 #859: たどった場所の行と日の見出しは、端末の一冊と同じ部品（`TripBookParts`）
        let parts = try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/Features/Trips/TripBookParts.swift"),
                               encoding: .utf8)
        XCTAssertTrue(parts.contains("Text(LocationMatch.display(stop.place))"), "道のりの行が住所のまま")
        XCTAssertTrue(parts.contains("title: place.isEmpty ? nil : LocationMatch.display(place)"), "日の見出しが住所のまま")
        XCTAssertTrue(view.contains("Text(LocationMatch.display(place))"), "写真の行が住所のまま")
        let reading = try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/Core/Text/TripBookReading.swift"),
                                 encoding: .utf8)
        XCTAssertTrue(reading.contains("place != dayPlace"), "同じ地名の比べは元の文字で")
        XCTAssertEqual(TripBookReading.pill(day: 1, place: "蔵王キツネ村, 白石市, 宮城県, 989-0733, 日本", monthDay: "09.12").label,
                       LocationMatch.display("蔵王キツネ村, 白石市, 宮城県, 989-0733, 日本"), "いまの日の表示が住所のまま")
    }

    // MARK: 数

    /// 撮影地は**名前の異なり**で数える（空白の違い・空は数えない）
    func testPlaceCount() throws {
        let photos = [
            try photo("a", place: "金沢"), try photo("b", place: " 金沢 "),
            try photo("c", place: "福井"), try photo("d", place: ""), try photo("e"),
        ]
        XCTAssertEqual(TripBook.placeCount(of: photos), 2)
    }

    /// 直線距離は座標のある写真だけをつなぐ（無い写真は飛ばす）
    func testDistanceSkipsPhotosWithoutCoords() throws {
        let photos = [
            try photo("a", date: "2026-09-12", lat: 36.56, lng: 136.65),   // 金沢
            try photo("b", date: "2026-09-13"),                            // 座標なし
            try photo("c", date: "2026-09-14", lat: 36.06, lng: 136.22),   // 福井
        ]
        let km = try XCTUnwrap(TravelDistance.countableTotal(of: photos, timeZone: tokyo))
        XCTAssertEqual(km, 67, accuracy: 3)
    }

    /// 移動（直線）は**旅の一冊と同じ並び**（`trip.timeZone` の暦日→投稿の時刻順）で
    /// つなぐ。端末の時刻帯で並べ直すと、ルート図と数字の順が食い違う
    func testTripDistanceUsesTheTripTimeZone() throws {
        let photos = [
            try photo("d", created: "2026-05-02T20:00:00.000Z", lat: 48.86, lng: 2.35),    // 東京 5/3
            try photo("b", created: "2026-05-02T03:00:00.000Z", lat: 60.17, lng: 24.94),   // 東京 5/2
            try photo("a", date: "2026-05-02", created: "2026-05-03T00:00:00.000Z", lat: 34.69, lng: 135.50),
            try photo("c", date: "2026-05-01", lat: 35.68, lng: 139.76),
        ]
        let ordered = TripBook.inOrder(photos, timeZone: tokyo)
        XCTAssertEqual(ordered.map(\.id), ["c", "b", "a", "d"])
        let km = try XCTUnwrap(TravelDistance.countableTotal(of: photos, timeZone: tokyo))
        XCTAssertEqual(km, TravelDistance.connect(ordered), accuracy: 0.001)
        XCTAssertNotEqual(km, TravelDistance.connect(TripBook.inOrder(photos, timeZone: TimeZone(identifier: "UTC")!)),
                          accuracy: 1, "旅の時刻帯ではなく UTC で並べてつないでいる")
    }

    /// **数えられないときは「—」。** 0 km（同じ場所で2枚）とは分ける
    func testDistanceIsUnknownWithFewerThanTwoPoints() throws {
        let one = [try photo("a", date: "2026-09-12", lat: 36.56, lng: 136.65),
                   try photo("b", date: "2026-09-13")]
        XCTAssertNil(TravelDistance.countableTotal(of: one, timeZone: tokyo))
        XCTAssertEqual(TripBook.distanceText(nil), "—")

        let same = [try photo("a", date: "2026-09-12", lat: 36.56, lng: 136.65),
                    try photo("b", date: "2026-09-13", lat: 36.56, lng: 136.65)]
        XCTAssertEqual(TravelDistance.countableTotal(of: same, timeZone: tokyo), 0)
        XCTAssertEqual(TripBook.distanceText(0), "0")
    }

    // MARK: 日ごとの段

    /// 撮った日ごとに段を作る。**撮っていない日は段を作らない**（DAY 2 が抜ける）
    func testDaysGroupPhotosAndSkipEmptyDays() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-09-12", place: "金沢"),
            try photo("b", date: "2026-09-12", place: "金沢"),
            try photo("c", date: "2026-09-14", place: "福井"),
        ]).first)
        let days = TripBook.days(of: trip)
        XCTAssertEqual(days.map(\.number), [1, 3])
        XCTAssertEqual(days.map { $0.photos.map(\.id) }, [["a", "b"], ["c"]])
        XCTAssertEqual(days.map(\.place), ["金沢", "福井"])
        XCTAssertEqual(days.map { TripBook.monthDay($0.date) }, ["09.12", "09.14"])
    }

    // MARK: 共有

    /// 共有の文は題と期間。**URL を入れない**（旅の一冊にはサイトのページが無い）
    func testShareTextHasTitleAndPeriodButNoLink() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-09-12", place: "金沢"),
            try photo("b", date: "2026-09-14", place: "金沢"),
        ]).first)
        let text = TripBook.shareText(of: trip)
        // 共有は旅の記録の外で読まれるので「の旅」を付ける（2026-11-15）
        XCTAssertTrue(text.hasPrefix("金沢の旅\n"))
        XCTAssertTrue(text.contains("2026.09.12 — 09.14"))
        XCTAssertFalse(text.contains("http"))
    }
}

/// **旅は1人のもの。**
///
/// 公開一覧は全員の写真が入っているので、日付だけで束ねると
/// **同じ日に別の人が撮った写真が1つの旅に混ざる**。人が増えた瞬間に起きる。
final class TripOwnershipTests: XCTestCase {

    private func photo(_ id: String, user: String?, date: String) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"",
                      "\"date\":\"\(date)\""]
        if let user { fields.append("\"userId\":\"\(user)\"") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    func testPhotosFromDifferentPeopleAreDifferentTrips() throws {
        let trips = TripBook.trips(from: [
            try photo("a1", user: "A", date: "2026-05-01"),
            try photo("b1", user: "B", date: "2026-05-01"),
            try photo("a2", user: "A", date: "2026-05-02"),
            try photo("b2", user: "B", date: "2026-05-02"),
        ])
        XCTAssertEqual(trips.count, 2, "別の人の写真が1つの旅に混ざっている")
        for trip in trips {
            let owners = Set(trip.photos.compactMap(\.userId))
            XCTAssertEqual(owners.count, 1, "1つの旅に2人ぶんの写真が入っている")
        }
    }

    /// **投稿者が分からない写真どうしを束ねない。** 空を鍵にすると、
    /// 身元の分からない写真が「同じ人の旅」になる
    func testUnknownOwnersDoNotFormATrip() throws {
        let trips = TripBook.trips(from: [
            try photo("x", user: nil, date: "2026-05-01"),
            try photo("y", user: nil, date: "2026-05-02"),
        ])
        XCTAssertTrue(trips.isEmpty)
    }

    /// **`uploadedBy` だけの写真も、その人の旅に束ねる**（E14）。
    /// `userId` だけを鍵にしていたので、1枚ずつ別の旅に割れていた
    func testUploadedByOnlyPhotosFormOneTrip() throws {
        func legacy(_ id: String, date: String) throws -> Photo {
            try JSONDecoder.api.decode(Photo.self, from: Data(
                "{\"id\":\"\(id)\",\"src\":\"https://x/\(id).jpg\",\"date\":\"\(date)\",\"uploadedBy\":\"A\"}".utf8))
        }
        let trips = TripBook.trips(from: [
            try legacy("a1", date: "2026-05-01"),
            try legacy("a2", date: "2026-05-02"),
        ])
        XCTAssertEqual(trips.count, 1, "同じ人の続きの日が別の旅に割れている")
        XCTAssertEqual(trips.first?.photos.count, 2)
    }
}

/// 旅の一冊の読み上げ（B13）。見た目の「DAY n」を読ませない
final class TripBookSpokenTests: XCTestCase {
    func testDayIsSpokenInJapanese() {
        XCTAssertEqual(TripBookRouteCard.spokenDay(2), "2日目")
    }

    func testRouteIsSpokenWithoutDAY() {
        let label = TripBookRouteCard.spokenLabel([TripBook.RouteStop(day: 1, place: "金沢"),
                                                   TripBook.RouteStop(day: 3, place: "福井")])
        XCTAssertEqual(label, "1日目 金沢、3日目 福井")
        XCTAssertFalse(label.contains("DAY"))
    }
}

/// 一冊の中から開いた詳細で消した写真は、戻ったら一冊から落ちる
/// （表紙・数字・ページが同じ `book` を見る）
final class TripBookDroppedTests: XCTestCase {
    private func photo(_ id: String, date: String, likes: Int = 0) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"https://x/\(id).jpg\",\"userId\":\"owner\",\"date\":\"\(date)\",\"likes\":\(likes)}".utf8))
    }

    func testDeletedPhotoLeavesTheBook() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-05-01"),
            try photo("b", date: "2026-05-02", likes: 9),
            try photo("c", date: "2026-05-03"),
        ]).first)
        XCTAssertEqual(trip.cover?.id, "b")
        let book = TripBookView.visible(trip, dropped: ModerationSnapshot(gone: ["b"]))
        XCTAssertEqual(book.photos.map(\.id), ["a", "c"])
        XCTAssertNotEqual(book.cover?.id, "b", "消した写真を表紙に残さない")
        XCTAssertEqual(book.id, trip.id, "id は変えない（共有の画像を同じファイルに書く）")
    }
}
