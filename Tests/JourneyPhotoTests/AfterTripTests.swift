import XCTest
@testable import JourneyPhoto

/// 旅から帰ったあとの投稿（2026-12-28 owner「帰った後にアップする」「いちばん面倒なのは場所や題名や文」）の決まり
final class AfterTripTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private let home = (lat: 35.68, lng: 139.76)

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// 宮城の2泊3日（12/26〜28）。最後の写真は 28 日の `lastHour` 時。`extra` は旅先でない写真も足せる
    private func trip(lastHour: Int = 13, extra: [LibraryShot] = []) -> LibraryTrip {
        var shots = [
            LibraryShot(id: "o1", date: at(26, 10), lat: 38.1361, lng: 140.4494),
            LibraryShot(id: "o2", date: at(26, 11), lat: 38.1362, lng: 140.4495),
            LibraryShot(id: "o3", date: at(27, 9), lat: 38.1363, lng: 140.4496),
            LibraryShot(id: "f1", date: at(27, 14), lat: 38.0436, lng: 140.5311),
            LibraryShot(id: "f2", date: at(28, lastHour), lat: 38.0437, lng: 140.5312),
        ]
        shots += extra
        return LibraryTrips.find(shots, home: home, timeZone: tokyo)[0]
    }

    private func spots() throws -> [OfficialSpot] {
        [
            try AskSamples.spot("okama", name: "御釜", prefecture: "宮城県", city: "蔵王町", lat: 38.1361, lng: 140.4494),
            try AskSamples.spot("fox", name: "宮城蔵王キツネ村", prefecture: "宮城県", city: "白石市", lat: 38.0436, lng: 140.5311),
        ]
    }

    private func photo(_ id: String, day: String? = "2026-12-27", group: String? = nil, location: String? = nil,
                       description: String? = nil) throws -> Photo {
        var fields: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "userId": "me", "createdAt": "2026-12-28T12:00:00Z"]
        fields["date"] = day
        fields["groupId"] = group
        fields["location"] = location
        if let description { fields["description"] = ["ja": [description]] }
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    // MARK: - 旅の名前

    func testDefaultName() throws {
        let trip = trip()
        let places = TripAlbumDraft.places(trip, spots: try spots())
        XCTAssertEqual(TripAlbumDraft.prefecture(trip, places: places, spots: try spots()), "宮城県")
        // 観光スポットに1枚も当たらなくても、いちばん近い観光スポットの県
        XCTAssertEqual(TripAlbumDraft.prefecture(trip, places: [], spots: try spots()), "宮城県")
        XCTAssertNil(TripAlbumDraft.prefecture(trip, places: [], spots: []))
        XCTAssertEqual(TripAlbumDraft.defaultName(trip, prefecture: "宮城県", place: "蔵王町"), L("宮城の2泊3日", "3 days in Miyagi"))
        XCTAssertEqual(TripAlbumDraft.defaultName(trip, prefecture: nil, place: "パリ"), L("パリの2泊3日", "3 days in パリ"))
        XCTAssertEqual(TripAlbumDraft.defaultName(trip, prefecture: nil, place: nil), LibraryTrips.periodText(trip))
        let day = LibraryTrip(id: "d", shots: [], start: at(27, 9), end: at(27, 18), days: [], center: nil, timeZone: tokyo)
        XCTAssertEqual(TripAlbumDraft.defaultName(day, prefecture: "北海道", place: nil), L("北海道の日帰り", "Day trip to Hokkaido"))
    }

    // MARK: - 場所

    /// 位置の無い写真は、近い時刻に撮った写真の観光スポットで分ける。90分より離れていれば見当を付けない
    func testGuessesTheLostPhotosFromTheirNeighbours() throws {
        let lost = [
            LibraryShot(id: "x1", date: at(26, 10, 20), lat: nil, lng: nil),
            LibraryShot(id: "x2", date: at(27, 14, 30), lat: nil, lng: nil),
            LibraryShot(id: "x3", date: at(26, 11, 10), lat: nil, lng: nil),
            LibraryShot(id: "x4", date: at(27, 22), lat: nil, lng: nil),
        ]
        let trip = trip(extra: lost)
        let groups = TripAlbumDraft.lostGroups(trip, places: TripAlbumDraft.places(trip, spots: try spots()))
        XCTAssertEqual(groups.map(\.guess?.name), ["御釜", "宮城蔵王キツネ村", nil])
        XCTAssertEqual(groups.map(\.shotIds), [["x1", "x3"], ["x2"], ["x4"]])
    }

    private func board(_ trip: LibraryTrip) throws -> TripReviewBoard {
        var board = TripReviewBoard(trip: trip)
        board.placesArrived(TripAlbumDraft.places(trip, spots: try spots()))
        board.graceEnded()
        return board
    }

    /// 束の観光スポットはそのまま渡す。場所の分からない写真は、押した人だけに付く
    func testPlacesGoToThePostWithoutLookingThemUpAgain() throws {
        var board = try board(trip(extra: [LibraryShot(id: "x1", date: at(26, 10, 20), lat: nil, lng: nil)]))
        XCTAssertEqual(board.sections.map(\.place.name), ["御釜", "宮城蔵王キツネ村"])
        XCTAssertFalse(board.sections.flatMap(\.stacks).flatMap(\.ids).contains("x1"))
        board.toggle("x1")
        var places = board.places(attachesLocation: true)
        XCTAssertEqual(places["o1"]?.spot?.spotId, "sp_okama")
        XCTAssertEqual(places["f2"]?.name, "宮城蔵王キツネ村")
        XCTAssertNil(places["x1"], "「たぶん」のまま黙って付けた")

        let group = try XCTUnwrap(board.lost.first)
        board.answer(TripShotPlace(try XCTUnwrap(group.guess)), for: group)
        places = board.places(attachesLocation: true)
        XCTAssertEqual(places["x1"]?.spot?.spotId, "sp_okama")
        board.answer(nil, for: group)
        XCTAssertNil(board.places(attachesLocation: true)["x1"], "外しても付いたまま")
    }

    /// 「地図に位置を載せる」がオフの人には、写真の位置から出した束の場所を付けない。自分で答えた場所だけ
    func testPlacesStayOffWhenLocationIsOff() throws {
        var board = try board(trip(extra: [LibraryShot(id: "x1", date: at(26, 10, 20), lat: nil, lng: nil)]))
        board.toggle("x1")
        XCTAssertTrue(board.places(attachesLocation: false).isEmpty)
        XCTAssertTrue(board.picksNamedPlaces)
        let group = try XCTUnwrap(board.lost.first)
        board.answer(TripShotPlace(name: "蔵王", spot: nil, coords: nil), for: group)
        XCTAssertEqual(board.places(attachesLocation: false).keys.sorted(), ["x1"])
    }

    func testTakenPlaceDecidesTheCoordinatesLikeThePlaceField() {
        func pending(_ coords: Photo.Coords?) -> PendingPhoto {
            PendingPhoto(prepared: ImagePreparer.Prepared(data: Data([1]), fileName: "p.jpg", contentType: "image/jpeg",
                                                          exif: nil, coords: coords, takenOn: nil))
        }
        let spot = UploadSpotTarget(spotId: "sp", name: "御釜", coords: Photo.Coords(lat: 38.14, lng: 140.45))
        let taken = Photo.Coords(lat: 38.13, lng: 140.44)
        var near = pending(taken)
        near.take(TripShotPlace(spot))
        XCTAssertEqual(near.location, "御釜")
        XCTAssertEqual(near.coordsToSend(spots: []), taken)
        XCTAssertEqual(UploadSpotTarget.spotIdToSend(screen: nil, for: near), "sp")
        // 位置を載せない人には、写真の位置を出さない（答えた観光スポットの位置だけ）
        XCTAssertEqual(near.coordsToSend(spots: [], attachesPhotoLocation: false), spot.coords)
        var lost = pending(nil)
        lost.take(TripShotPlace(spot))
        XCTAssertEqual(lost.coordsToSend(spots: []), spot.coords)
    }

    // MARK: - 写真の並べ方

    /// 切らない: どの写真も、枠の形が写真の形のまま。順番も変えない
    func testPickRowsKeepShapesAndOrder() {
        let ratios = ["a": 1.5, "b": 0.75, "c": 1.5, "d": 0.67, "e": 3.2]
        let rows = EditorialLayout.pickRows(["a", "b", "c", "d", "e", "f"], ratios: ratios)
        XCTAssertEqual(rows.flatMap(\.ids), ["a", "b", "c", "d", "e", "f"])
        for row in rows {
            XCTAssertLessThanOrEqual(row.ids.count, 3)
            for (id, frame) in zip(row.ids, PhotoRowLayout.frames(shape: row.shape, width: 358, gap: 12)) {
                XCTAssertEqual(Double(frame.width / frame.height), ratios[id] ?? 1, accuracy: 0.001)
                XCTAssertLessThanOrEqual(frame.maxX, 358.5)
                XCTAssertLessThanOrEqual(frame.height, 175)
            }
        }
        XCTAssertTrue(EditorialLayout.pickRows([], ratios: [:]).isEmpty)
    }

    // MARK: - 一冊

    /// 残りの写真は、同じ旅を前に載せた束へ。別の旅、ふつうの束、旅の日でない写真には足さない
    func testRestOfTheTripJoinsTheSameBook() throws {
        let trip = trip()
        let mine = [
            try photo("1", day: "2026-12-26", group: "trip-A"), try photo("2", day: "2026-12-28", group: "trip-A"),
            try photo("3", day: "2026-12-27", group: "trip-B"), try photo("4", day: "2026-12-27", group: "plain"),
            try photo("5", day: "2026-11-01", group: "trip-C"), try photo("6", day: "2026-12-27"),
        ]
        XCTAssertEqual(TripBook.groupToContinue(trip, in: mine), "trip-A")
        XCTAssertNil(TripBook.groupToContinue(trip, in: Array(mine.dropFirst(3))))
        XCTAssertNil(TripBook.groupToContinue(trip, in: []))
    }

    func testBookUsesTheNameAndTheWord() throws {
        let photos = [try photo("1", day: "2026-12-26", group: "trip-A", location: "御釜", description: "風が強かった"),
                      try photo("2", day: "2026-12-28", group: "trip-A", location: "御釜")]
        let named = try XCTUnwrap(TripBook.groupTrips(from: photos, names: { $0 == "me" ? ["trip-A": "宮城の2泊3日"] : [:] }).first)
        XCTAssertEqual(TripBook.title(of: named), "宮城の2泊3日")
        XCTAssertEqual(TripBook.tripTitle(of: named), "宮城の2泊3日")
        XCTAssertFalse(TripBook.titleIsPeriod(named))
        XCTAssertEqual(TripBook.word(of: named)?.text, "風が強かった")
        XCTAssertEqual(TripBook.word(of: named)?.photoId, "1")
        let plain = try XCTUnwrap(TripBook.groupTrips(from: photos, names: { _ in [:] }).first)
        XCTAssertEqual(TripBook.title(of: plain), "御釜")
        // 何枚にも書いてある一冊は、それぞれの写真の下で読む
        let many = photos + [try photo("3", day: "2026-12-28", group: "trip-A", description: "帰り道")]
        XCTAssertNil(TripBook.word(of: try XCTUnwrap(TripBook.groupTrips(from: many, names: { _ in [:] }).first)))
    }

    func testNamesArePerPersonAndErasable() throws {
        let suite = "AfterTripTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let names = TripBookNames(defaults: defaults)
        names.set("  宮城の2泊3日 ", groupId: "trip-A", for: "me")
        XCTAssertEqual(names.all(for: "me"), ["trip-A": "宮城の2泊3日"])
        XCTAssertTrue(names.all(for: "you").isEmpty)
        names.set("", groupId: "trip-A", for: "me")
        XCTAssertTrue(names.all(for: "me").isEmpty)
    }

    // MARK: - 新しい県

    func testNewPrefectureOnlyWhenTheMapReallyChanges() throws {
        let resolver = PrefectureResolver(spotPrefectures: [:], anchors: [])
        let posted = [try photo("n", location: "御釜, 宮城県")]
        let mine = [try photo("old", location: "高松市, 香川県"), posted[0]]
        let new = NewPrefecture.make(posted: posted, mine: mine, marked: ["京都府"], resolver: resolver)
        XCTAssertEqual(new, NewPrefecture(prefectures: ["宮城県"], total: 3))
        XCTAssertEqual(new?.title, L("宮城県に色がつきました", "宮城県 is now on your map"))
        XCTAssertNil(NewPrefecture.make(posted: posted, mine: mine, marked: ["宮城県"], resolver: resolver), "もう色がついていた")
        XCTAssertNil(NewPrefecture.make(posted: posted, mine: mine + [try photo("m", location: "仙台市, 宮城県")], marked: [],
                                        resolver: resolver))
    }

}
