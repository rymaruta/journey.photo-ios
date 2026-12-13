import XCTest
@testable import JourneyPhoto

/// 見頃の前線（`SeasonFront`・地図の「見頃」）。どの写真を、どの週の、どこに数えるか
final class SeasonFrontTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }

    /// 2026-12-14（月）の昼
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!
    }

    private func photo(_ id: String, tags: [String] = [], title: String? = nil, description: String? = nil,
                       location: String? = nil, lat: Double? = 35.0, lng: Double? = 135.7,
                       date: String? = nil, exif: String? = nil, createdAt: String? = nil) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "tags": tags]
        if let title { row["title"] = title }
        if let description { row["description"] = description }
        if let location { row["location"] = location }
        if let lat, let lng { row["coords"] = ["lat": lat, "lng": lng] }
        if let date { row["date"] = date }
        if let exif { row["exif"] = ["dateTimeOriginal": exif] }
        if let createdAt { row["createdAt"] = createdAt }
        let data = try JSONSerialization.data(withJSONObject: row)
        return try JSONDecoder.api.decode(Photo.self, from: data)
    }

    // MARK: - 種類を読む

    func testKindsComeFromTagsTitleAndDescription() throws {
        XCTAssertEqual(SeasonFront.kinds(of: try photo("a", tags: ["紅葉"])), [.autumnLeaves])
        XCTAssertEqual(SeasonFront.kinds(of: try photo("b", title: "朝の雪景色")), [.snow])
        XCTAssertEqual(SeasonFront.kinds(of: try photo("c", description: "満開の桜と川")), [.cherry])
        XCTAssertEqual(SeasonFront.kinds(of: try photo("d", tags: ["Autumn Leaves", "snow"])), [.autumnLeaves, .snow])
        XCTAssertEqual(SeasonFront.kinds(of: try photo("e", tags: ["イチョウ"])), [.autumnLeaves])
    }

    /// 撮影地の名前は読まない（「雪谷」の写真を雪にしない）
    func testPlaceNameIsNotRead() throws {
        XCTAssertTrue(SeasonFront.kinds(of: try photo("a", tags: ["駅"], location: "雪谷大塚")).isEmpty)
        XCTAssertTrue(SeasonFront.kinds(of: try photo("b", tags: ["海"])).isEmpty)
    }

    // MARK: - 週に分ける

    func testWeeks() {
        XCTAssertEqual(SeasonFront.week(daysAgo: 0), 6)
        XCTAssertEqual(SeasonFront.week(daysAgo: 6), 6)
        XCTAssertEqual(SeasonFront.week(daysAgo: 7), 5)
        XCTAssertEqual(SeasonFront.week(daysAgo: 48), 0)
        XCTAssertNil(SeasonFront.week(daysAgo: 49))
        // 時差で1日先になった写真は今週。2日先は数えない
        XCTAssertEqual(SeasonFront.week(daysAgo: -1), 6)
        XCTAssertNil(SeasonFront.week(daysAgo: -2))
    }

    /// 撮影日は `date`、無ければ EXIF。**投稿した日（createdAt）は撮影日ではない**
    func testUsesTakenDayOnly() throws {
        let byDate = try photo("a", tags: ["紅葉"], date: "2026-12-10")
        let byExif = try photo("b", tags: ["紅葉"], exif: "2026:12:01 08:00:00")
        let uploadedOnly = try photo("c", tags: ["紅葉"], createdAt: "2026-12-13T10:00:00Z")
        XCTAssertEqual(SeasonFront.daysAgo(byDate, now: now, calendar: calendar), 4)
        XCTAssertEqual(SeasonFront.daysAgo(byExif, now: now, calendar: calendar), 13)
        XCTAssertNil(SeasonFront.daysAgo(uploadedOnly, now: now, calendar: calendar))

        let snapshot = SeasonFront.snapshot([byDate, byExif, uploadedOnly], now: now, calendar: calendar)
        XCTAssertEqual(snapshot.front(.autumnLeaves)?.totals, [0, 0, 0, 0, 0, 1, 1])
    }

    // MARK: - まとめる

    func testSnapshotGroupsByPlaceAndWeek() throws {
        let photos = [
            // 京都（今週2枚、先週1枚）
            try photo("k1", tags: ["紅葉"], location: "京都", lat: 35.01, lng: 135.76, date: "2026-12-13"),
            try photo("k2", tags: ["もみじ"], location: "京都", lat: 35.02, lng: 135.70, date: "2026-12-12"),
            try photo("k3", tags: ["紅葉"], location: "京都", lat: 35.03, lng: 135.71, date: "2026-12-05"),
            // 日光（4週前）
            try photo("n1", tags: ["紅葉"], location: "日光", lat: 36.75, lng: 139.6, date: "2026-11-15"),
            // 7週より前は数えない
            try photo("old", tags: ["紅葉"], location: "札幌", lat: 43.06, lng: 141.35, date: "2026-10-01"),
            // 座標の無い写真は置けない
            try photo("nocoords", tags: ["紅葉"], lat: nil, lng: nil, date: "2026-12-13"),
            // 種類の無い写真は数えない
            try photo("plain", tags: ["海"], date: "2026-12-13"),
        ]
        let snapshot = SeasonFront.snapshot(photos, now: now, calendar: calendar)
        XCTAssertEqual(snapshot.fronts.map(\.kind), [.autumnLeaves])
        let front = try XCTUnwrap(snapshot.front(.autumnLeaves))
        XCTAssertEqual(front.totals, [0, 0, 1, 0, 0, 1, 2])
        XCTAssertEqual(front.places.count, 2)

        let head = try XCTUnwrap(front.head(at: SeasonFront.thisWeek))
        XCTAssertEqual(head.name, "京都")
        XCTAssertEqual(head.counts, [0, 0, 0, 0, 0, 1, 2])
        // その週の写真は新しい撮影日から
        XCTAssertEqual(head.photosByWeek[6].map(\.id), ["k1", "k2"])
        XCTAssertEqual(front.head(at: 2)?.name, "日光")
        XCTAssertNil(front.head(at: 0))
        XCTAssertEqual(front.latestWeek, 6)
    }

    /// 今週の写真の多い種類が先。同じなら7週の合計、それも同じなら季節の順（12月は紅葉が先）
    func testFrontOrder() throws {
        let snow = try photo("s", tags: ["雪"], date: "2026-12-13")
        let leaves = try photo("l", tags: ["紅葉"], date: "2026-12-13")
        XCTAssertEqual(SeasonFront.snapshot([snow, leaves], now: now, calendar: calendar).fronts.map(\.kind),
                       [.autumnLeaves, .snow])
        let snow2 = try photo("s2", tags: ["雪"], date: "2026-12-12")
        XCTAssertEqual(SeasonFront.snapshot([snow, snow2, leaves], now: now, calendar: calendar).fronts.map(\.kind),
                       [.snow, .autumnLeaves])
    }

    func testEmptyWhenNothingMatches() throws {
        let snapshot = SeasonFront.snapshot([try photo("a", tags: ["海"], date: "2026-12-13")], now: now, calendar: calendar)
        XCTAssertTrue(snapshot.fronts.isEmpty)
        XCTAssertEqual(snapshot, SeasonFront.Snapshot.empty)
    }

    /// ブロックで同じ数の別の写真に替わったら、別の前線として作り直す（id で比べる）
    func testSnapshotComparesPhotoIds() throws {
        let a = try photo("a", tags: ["紅葉"], date: "2026-12-13")
        let b = try photo("b", tags: ["紅葉"], date: "2026-12-13")
        XCTAssertNotEqual(SeasonFront.snapshot([a], now: now, calendar: calendar),
                          SeasonFront.snapshot([b], now: now, calendar: calendar))
    }

    // MARK: - 濃さと寄せる範囲

    func testStrengthFadesOverWeeks() throws {
        let place = SeasonFront.Place(id: "x", latitude: 35, longitude: 135, name: nil,
                                      counts: [0, 1, 0, 0, 0, 0, 0], photosByWeek: Array(repeating: [], count: 7))
        XCTAssertEqual(SeasonFront.strength(place, at: 0), 0)
        XCTAssertEqual(SeasonFront.strength(place, at: 1), 1)
        XCTAssertEqual(SeasonFront.strength(place, at: 2), 0.55)
        XCTAssertEqual(SeasonFront.strength(place, at: 4), 0.2)
        XCTAssertEqual(SeasonFront.strength(place, at: 5), 0)
    }

    /// 海外の1枚で地球儀まで引かない（先頭から 12° の中だけ収める）
    func testFrameIgnoresFarPlaces() throws {
        let photos = [
            try photo("k", tags: ["紅葉"], lat: 35.0, lng: 135.7, date: "2026-12-13"),
            try photo("k2", tags: ["紅葉"], lat: 35.0, lng: 135.7, date: "2026-12-12"),
            try photo("t", tags: ["紅葉"], lat: 35.6, lng: 139.7, date: "2026-12-13"),
            try photo("p", tags: ["紅葉"], lat: 48.85, lng: 2.35, date: "2026-12-13"),
        ]
        let front = try XCTUnwrap(SeasonFront.snapshot(photos, now: now, calendar: calendar).front(.autumnLeaves))
        let frame = try XCTUnwrap(SeasonFront.frame(front, week: SeasonFront.thisWeek))
        XCTAssertEqual(frame.longitude, (135.7 + 139.7) / 2, accuracy: 0.3)
        XCTAssertLessThan(frame.longitudeSpan, 10)
        XCTAssertGreaterThanOrEqual(frame.latitudeSpan, SeasonFront.frameMinimumSpan)
    }

    // MARK: - 画面の言葉

    func testLabels() {
        XCTAssertEqual(SeasonFront.weekLabel(6), L("今週", "This week"))
        XCTAssertEqual(SeasonFront.weekLabel(5), L("先週", "Last week"))
        XCTAssertEqual(SeasonFront.weekLabel(0), L("6週前", "6 weeks ago"))
        XCTAssertEqual(SeasonFront.countLine(week: 6, count: 12), L("この7日間の写真 12枚", "12 photos in the last 7 days"))
        // 中黒で区切らない（画面の言葉の決まり）
        for text in [SeasonFront.nothingLine, SeasonFront.countLine(week: 3, count: 2),
                     SeasonFront.emptyWeekLine(kind: .snow, week: 6)] {
            XCTAssertFalse(text.contains("・"), text)
        }
    }
}
