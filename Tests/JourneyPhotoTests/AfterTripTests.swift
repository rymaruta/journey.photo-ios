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
        let places = TripAlbumDraft.places(trip, spots: try spots())
        board.placesArrived(places, lost: TripAlbumDraft.lostGroups(trip, places: places))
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
        let named = try XCTUnwrap(TripBook.groupTrips(from: photos, labels: { .init(names: $0 == "me" ? ["trip-A": "宮城の2泊3日"] : [:]) }).first)
        XCTAssertEqual(TripBook.title(of: named), "宮城の2泊3日")
        XCTAssertEqual(TripBook.tripTitle(of: named), "宮城の2泊3日")
        XCTAssertFalse(TripBook.titleIsPeriod(named))
        XCTAssertEqual(TripBook.word(of: named)?.text, "風が強かった")
        XCTAssertEqual(TripBook.word(of: named)?.photoId, "1")
        let plain = try XCTUnwrap(TripBook.groupTrips(from: photos).first)
        XCTAssertEqual(TripBook.title(of: plain), "御釜")
        // 何枚にも書いてある一冊は、それぞれの写真の下で読む
        let many = photos + [try photo("3", day: "2026-12-28", group: "trip-A", description: "帰り道")]
        XCTAssertNil(TripBook.word(of: try XCTUnwrap(TripBook.groupTrips(from: many).first)))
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

    // MARK: - 2026-12-29 の直し

    /// 足すと30日を超えて一冊でなくなる束には足さない（前にできていた一冊が棚から消える）
    func testNeverStretchesABookPastItsLimit() throws {
        let trip = trip()
        let near = [try photo("1", day: "2026-12-27", group: "trip-A"), try photo("2", day: "2026-12-01", group: "trip-A")]
        XCTAssertEqual(TripBook.groupToContinue(trip, in: near), "trip-A")
        let far = [try photo("1", day: "2026-12-27", group: "trip-A"), try photo("2", day: "2026-11-01", group: "trip-A")]
        XCTAssertNil(TripBook.groupToContinue(trip, in: far))
    }

    /// 今日撮った写真は、同じ日に載せた旅の一冊へ足さない
    @MainActor
    func testTodaysPhotosDoNotJoinTheTrip() throws {
        let shelf = TripDraftShelf()
        shelf.note(photos: [try photo("1", day: "2026-12-28", group: "trip-A")], owner: "me")
        var form = TripPostForm()
        form.open(trip: trip(), name: nil, prefecture: nil, userId: "me", shelf: shelf)
        XCTAssertEqual(form.groupId, "trip-A")
        let shots = (0..<2).map { LibraryShot(id: "t\($0)", date: at(28, 19 + $0), lat: 35.68, lng: 139.76) }
        let today = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], now: at(28, 22), timeZone: tokyo))
        var dinner = TripPostForm()
        dinner.open(trip: today, name: nil, prefecture: nil, userId: "me", shelf: shelf)
        XCTAssertNotEqual(dinner.groupId, "trip-A")
    }

    /// 上がったばかりの写真は、ホームの読み直しが古い答えを持ってきても消えない
    @MainActor
    func testShelfKeepsJustPostedPhotos() throws {
        let shelf = TripDraftShelf()
        shelf.note(photos: [], owner: "me")
        XCTAssertNil(shelf.groupToContinue(trip(), for: "me"))
        shelf.add([try photo("1", day: "2026-12-27", group: "trip-A")], for: "me")
        XCTAssertEqual(shelf.groupToContinue(trip(), for: "me"), "trip-A")
        shelf.note(photos: [], owner: "me")
        XCTAssertEqual(shelf.groupToContinue(trip(), for: "me"), "trip-A")
        shelf.note(photos: [try photo("1", day: "2026-12-27", group: "trip-A")], owner: "me")
        XCTAssertTrue(shelf.added.isEmpty)
        shelf.add([try photo("2", day: "2026-12-27", group: "trip-A")], for: "you")
        XCTAssertTrue(shelf.added.isEmpty, "別の人の写真を足した")
    }

    /// 端末で付けた名前は、人のプロフィールの棚には出さない（同じ端末でログインし直した人に見えてしまう）
    func testNamesStayOffOtherPeoplesShelf() throws {
        let owner = "after-trip-\(UUID().uuidString)"
        TripBookNames().set("内緒の旅", groupId: "trip-A", for: owner)
        defer { TripBookNames().removeData(for: owner) }
        let photos = try ["1", "2"].map { id -> Photo in
            let fields: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "userId": owner, "groupId": "trip-A",
                                         "date": "2026-12-27", "published": true, "createdAt": "2026-12-28T12:00:00Z"]
            return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: fields))
        }
        XCTAssertEqual(TripBook.shelfTrips(from: photos, labels: TripBookNames.own).first?.name, "内緒の旅")
        let others = try XCTUnwrap(ProfileTravelRecord.othersShelf(photos, blocked: false).trips.first)
        XCTAssertNil(others.name)
    }

    /// 残りの写真にもひとことを書いて足しても、はじめのひとことが表紙に残る
    func testFirstWordStaysOnTheCover() throws {
        let suite = "AfterTripTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let names = TripBookNames(defaults: defaults)
        names.keepWord(" 風が強かった ", groupId: "trip-A", for: "me")
        names.keepWord("キツネもかわいかった", groupId: "trip-A", for: "me")
        let photos = [try photo("1", day: "2026-12-26", group: "trip-A", description: "風が強かった"),
                      try photo("2", day: "2026-12-27", group: "trip-A", description: "キツネもかわいかった")]
        let book = try XCTUnwrap(TripBook.groupTrips(from: photos, labels: names.labels(for:)).first)
        XCTAssertEqual(TripBook.word(of: book)?.photoId, "1")
        XCTAssertEqual(TripBook.word(of: book)?.text, "風が強かった")
        names.removeData(for: "me")
        XCTAssertEqual(names.labels(for: "me"), TripBookNames.Labels())
    }

    /// 「N枚は読み込めなかったので外しました」は、本人が選び直すまで下ろさない
    func testDroppedPhotosAreNotCountedAsPicks() throws {
        var board = try board(trip())
        let before = board.picks
        board.drop(["o1"])
        XCTAssertFalse(board.selected.contains("o1"))
        XCTAssertEqual(board.picks, before, "外した知らせが、出た直後に消える")
        board.touch()
        XCTAssertEqual(board.picks, before, "下へ送っただけで消える")
        board.toggle("o1")
        XCTAssertGreaterThan(board.picks, before)
    }

    /// 場所を開き直して、そのまま「完了」を押しても答えを替えない（観光スポットと位置が消えていた）
    func testReopeningThePlaceKeepsTheAnswer() {
        let spot = UploadSpotTarget(spotId: "sp", name: "御釜", coords: Photo.Coords(lat: 38.14, lng: 140.45))
        XCTAssertFalse(StoryPlaceSheet.changesPlace("御釜", initial: "御釜", spot: nil, coords: nil))
        XCTAssertTrue(StoryPlaceSheet.changesPlace("御釜", initial: "御釜", spot: spot, coords: nil))
        XCTAssertTrue(StoryPlaceSheet.changesPlace("蔵王", initial: "御釜", spot: nil, coords: nil))
        XCTAssertTrue(StoryPlaceSheet.changesPlace("", initial: "御釜", spot: nil, coords: nil))
    }

    // MARK: - 家の近くの写真

    private func homeGuess(isSure: Bool = true) -> LibraryTrips.Home {
        let spot = Photo.Coords(lat: home.lat, lng: home.lng)
        return LibraryTrips.Home(center: spot, spot: spot, days: 40, isSure: isSure)
    }

    /// 家が確かでない人（家で10日、遠い町で4日）でも、家の近くの写真には位置を付けない。はじめの選びは減らさない
    func testAnUnsureHomeStillKeepsThePositionOff() throws {
        let days = (1..<11).map { LibraryShot(id: "h\($0)", date: at($0, 20), lat: home.lat, lng: home.lng) }
        let away = (12..<16).map { LibraryShot(id: "w\($0)", date: at($0, 12), lat: 38.13, lng: 140.44) }
        let guessed = try XCTUnwrap(LibraryTrips.home(of: days + away, timeZone: tokyo))
        XCTAssertFalse(guessed.isSure)
        let shots = [
            LibraryShot(id: "a", date: at(28, 9), lat: 35.3, lng: 139.5), LibraryShot(id: "a2", date: at(28, 10), lat: 35.3, lng: 139.5),
            LibraryShot(id: "n", date: at(28, 19), lat: 35.681, lng: 139.761),
        ]
        let today = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], home: guessed, now: at(28, 20), timeZone: tokyo))
        let plan = try XCTUnwrap(TripHomecoming.trip(planId: "p", start: "2026-12-28", end: "2026-12-28", shots: shots, posted: [],
                                                     home: guessed, timeZone: tokyo))
        for trip in [today, plan, LibraryTrips.recut(plan, timeZone: TimeZone(identifier: "Asia/Seoul")!)] {
            XCTAssertEqual(DevelopTrips.frames(of: trip), ["a", "a2", "n"], "確かでない家で、はじめの選びを減らした")
            let board = try board(trip)
            XCTAssertEqual(board.withoutLocation, ["n"], "家かもしれない所の位置を付けた")
            XCTAssertTrue(board.hidesTowns)
        }
        // 確かな家なら、はじめの選びからも外す
        let sure = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], home: homeGuess(), now: at(28, 20), timeZone: tokyo))
        XCTAssertEqual(DevelopTrips.frames(of: sure), ["a", "a2"])
    }

    /// 日付だけで集めた一冊（旅行プラン、今日の写真）では、家の近くの写真をはじめに選ばず、町の名前と位置も付けない
    func testPhotosNearHomeAreLeftOut() throws {
        let homeSpot = homeGuess()
        let shots = [
            LibraryShot(id: "h1", date: at(26, 6), lat: 35.681, lng: 139.761),
            LibraryShot(id: "o1", date: at(26, 10), lat: 38.1361, lng: 140.4494),
            LibraryShot(id: "o2", date: at(27, 10), lat: 38.30, lng: 140.60),
            LibraryShot(id: "h2", date: at(28, 20), lat: 35.682, lng: 139.762),
        ]
        let trip = try XCTUnwrap(TripHomecoming.trip(planId: "p", start: "2026-12-26", end: "2026-12-28", shots: shots, posted: [],
                                                     home: homeSpot, timeZone: tokyo))
        XCTAssertEqual(trip.nearHomeIds, ["h1", "h2"])
        XCTAssertEqual(DevelopTrips.frames(of: trip), ["o1", "o2"])
        var board = try board(trip)
        XCTAssertEqual(board.selected, ["o1", "o2"])
        XCTAssertTrue(board.withoutLocation.isEmpty)
        XCTAssertTrue(board.namesTowns, "観光スポットに当たらない写真に、町の名前が付くことを言わない")
        board.toggle("h1")
        XCTAssertEqual(board.withoutLocation, ["h1"])

        // 今日の写真: ほかに撮っていれば家の近くは選ばない。家の近くしか無い日は、今までどおり選ぶ
        let mixed = [LibraryShot(id: "a", date: at(28, 9), lat: 35.3, lng: 139.5), LibraryShot(id: "b", date: at(28, 19), lat: 35.681, lng: 139.761)]
        let today = try XCTUnwrap(TodayDraft.trip(shots: mixed, posted: [], home: homeSpot, now: at(28, 20), timeZone: tokyo))
        XCTAssertEqual(DevelopTrips.frames(of: today), ["a", "b"], "ほかの写真が一冊に足りないのに、家の近くの写真を外した")
        let more = mixed + [LibraryShot(id: "a2", date: at(28, 10), lat: 35.3, lng: 139.5)]
        let out = try XCTUnwrap(TodayDraft.trip(shots: more, posted: [], home: homeSpot, now: at(28, 20), timeZone: tokyo))
        XCTAssertEqual(DevelopTrips.frames(of: out), ["a", "a2"])
        let dinner = [LibraryShot(id: "c", date: at(28, 18), lat: 35.681, lng: 139.761), mixed[1]]
        let athome = try XCTUnwrap(TodayDraft.trip(shots: dinner, posted: [], home: homeSpot, now: at(28, 20), timeZone: tokyo))
        XCTAssertEqual(DevelopTrips.frames(of: athome), ["c", "b"])
        XCTAssertEqual(try self.board(athome).withoutLocation, ["b", "c"])
        XCTAssertTrue(try self.board(athome).hidesTowns)
    }

    /// 地元で遊ぶ日: 遠くの写真が1枚あるだけで、その1枚に減らさない。似た写真の束があっても同じ
    func testOneFarPhotoDoesNotDropTheRest() throws {
        let homeSpot = homeGuess()
        let shots = (0..<12).map { LibraryShot(id: "f\($0)", date: at(28, 9 + $0 / 6, ($0 % 6) * 9), lat: 35.689, lng: 139.76) }
            + [LibraryShot(id: "far", date: at(28, 18), lat: 35.73, lng: 139.76)]
        let day = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], home: homeSpot, now: at(28, 20), timeZone: tokyo))
        XCTAssertEqual(day.awayShots.map(\.id), ["far"])
        XCTAssertEqual(DevelopTrips.frames(of: day).count, 10)
        let plan = try XCTUnwrap(TripHomecoming.trip(planId: "p", start: "2026-12-28", end: "2026-12-28", shots: shots, posted: [],
                                                     home: homeSpot, timeZone: tokyo))
        XCTAssertEqual(DevelopTrips.frames(of: plan).count, 10)
        let stacks = [SimilarShots.Stack(ids: ["f0", "f1"], best: "f1")]
            + shots.dropFirst(2).map { SimilarShots.Stack(ids: [$0.id], best: $0.id) }
        XCTAssertEqual(TripReviewBoard.picks(plan, stacks: stacks).count, 10)
    }

    /// 家から歩ける観光スポットの束に入った写真にも、撮った位置を付けない（名前と観光スポットの位置だけ）
    func testASpotNearHomeDoesNotCarryTheHomePosition() throws {
        let homeSpot = homeGuess()
        let shrine = try AskSamples.spot("shrine", name: "近所の神社", prefecture: "東京都", city: "千代田区", lat: 35.684, lng: 139.76)
        let shots = (0..<3).map { LibraryShot(id: "h\($0)", date: at(28, 9 + $0), lat: home.lat, lng: home.lng) }
        let day = try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], home: homeSpot, now: at(28, 20), timeZone: tokyo))
        var board = TripReviewBoard(trip: day)
        let places = TripAlbumDraft.places(day, spots: [shrine])
        board.placesArrived(places, lost: [])
        board.readingArrived(nil)
        XCTAssertEqual(board.places(attachesLocation: true)["h0"]?.name, "近所の神社")
        XCTAssertEqual(board.withoutLocation, ["h0", "h1", "h2"])
        XCTAssertFalse(board.hidesTowns, "撮影地が付く写真に、付けないと断った")

        let plan = TripPostPlan(trip: day, shotIds: ["h0"], places: board.places(attachesLocation: true), withoutLocation: board.withoutLocation)
        let made = ImagePreparer.Prepared(data: Data(), fileName: "a.jpg", contentType: "image/jpeg", exif: nil, coords: homeSpot.spot, takenOn: nil)
        var photo = PendingPhoto(prepared: plan.settled(made, id: "h0"))
        photo.take(try XCTUnwrap(plan.places["h0"]))
        XCTAssertEqual(photo.coordsToSend(spots: [shrine]), shrine.coords, "自宅の位置を送った")
    }

    /// 家は、枚数ではなく写真のある日の数で推す。旅先で何百枚撮っても、旅先を家にしない
    func testHomeIsWhereMostDaysAre() throws {
        let days = (10..<24).map { LibraryShot(id: "h\($0)", date: at($0, 20), lat: 35.68, lng: 139.76) }
        let trip = (0..<300).map { LibraryShot(id: "t\($0)", date: at(26 + $0 / 150, 9).addingTimeInterval(Double($0) * 60), lat: 38.13, lng: 140.44) }
        let found = try XCTUnwrap(LibraryTrips.home(of: days + trip, timeZone: tokyo))
        XCTAssertEqual(found.center.lat, 35.68, accuracy: 0.01)
        XCTAssertTrue(found.isSure)
        XCTAssertEqual(LibraryTrips.find(days + trip, timeZone: tokyo).map(\.shots.count), [300])

        // 家で撮った日が旅と同じくらいしか無ければ、確かではない。家の写真が1枚あっても「もう帰った」を急がない
        let few = Array(days.prefix(3))
        XCTAssertEqual(LibraryTrips.home(of: few + trip, timeZone: tokyo)?.isSure, false)
        let back = LibraryShot(id: "back", date: at(28, 10), lat: 35.68, lng: 139.76)
        XCTAssertEqual(LibraryTrips.find(few.dropLast() + trip + [back], timeZone: tokyo).first?.hasPhotoBackHome, false)
        XCTAssertEqual(LibraryTrips.find(days + trip + [back], timeZone: tokyo).first?.hasPhotoBackHome, true)
        XCTAssertNil(LibraryTrips.home(of: []))

        // 新しい端末: 家で2日、旅先で4日。旅先の方が日が多くても、確かな家とは見ない
        let there = (20..<24).map { LibraryShot(id: "w\($0)", date: at($0, 12), lat: 38.13, lng: 140.44) }
        let new = Array(days.prefix(2)) + there
        XCTAssertEqual(LibraryTrips.home(of: new, timeZone: tokyo)?.isSure, false, "旅先を、確かな家にした")
        // 離れた所で撮っていない人の家は、日が少なくても確か
        XCTAssertEqual(LibraryTrips.home(of: Array(days.prefix(2)), timeZone: tokyo)?.isSure, true)
    }

    /// ホームの旅の札の2行目は、選んである枚数
    func testCardLineSaysHowManyArePicked() {
        XCTAssertEqual(TripAlbumDraft.cardLine(trip(), picked: 4), L("12月26日〜28日　4枚", "Dec 26 to 28, 4 photos"))
        XCTAssertEqual(TripAlbumDraft.cardLine(trip(), picked: nil), L("12月26日〜28日", "Dec 26 to 28"))
    }

    /// 札に並べる写真は、似た写真があっても見直しの画面のはじめの選びと同じ
    func testCardShowsWhatTheReviewPicks() throws {
        let trip = trip()
        let ids = trip.shots.map(\.id)
        let reading = SimilarShots.Reading(groups: [Array(ids.prefix(2))], sharpness: [ids[0]: 0.1, ids[1]: 1])
        var review = TripReviewBoard(trip: trip)
        let places = TripAlbumDraft.places(trip, spots: try spots())
        review.placesArrived(places, lost: TripAlbumDraft.lostGroups(trip, places: places))
        review.readingArrived(reading)
        let picks = TripReviewBoard.firstPicks(trip, spots: try spots(), reading: reading)
        XCTAssertEqual(Set(picks), review.selected)
        XCTAssertFalse(picks.contains(ids[0]))
        XCTAssertLessThan(picks.count, DevelopTrips.frames(of: trip).count, "札の枚数が、開いた画面と違う")
    }
}
