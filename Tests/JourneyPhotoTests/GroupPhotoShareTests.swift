import XCTest
@testable import JourneyPhoto

/// グループの仲間と同じ日に撮った自分の写真を持ち寄る札（`GroupPhotoShare`・2026-12-22）の、範囲と数と字の決まり
final class GroupPhotoShareTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private let paris = TimeZone(identifier: "Europe/Paris")!

    private func on(_ year: Int, _ month: Int, _ day: Int, hour: Int = 10, minute: Int = 0, in zone: TimeZone? = nil) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone ?? tokyo
        return c.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// 2026年12月の日と時刻
    private func at(_ day: Int, _ hour: Int = 10, _ minute: Int = 0, in zone: TimeZone? = nil) -> Date {
        on(2026, 12, day, hour: hour, minute: minute, in: zone)
    }

    private var now: Date { at(25) }

    private func photo(_ id: String, by owner: String?, date: String?, stamp: String? = nil) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "https://example.com/\(id).jpg"]
        row["userId"] = owner
        row["date"] = date
        if let stamp { row["exif"] = ["dateTimeOriginal": stamp] }
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func theirs(_ dates: String?...) throws -> [Photo] {
        try dates.enumerated().map { try photo("t\($0.offset)", by: "ken", date: $0.element) }
    }

    private func shot(_ id: String, _ date: Date, _ place: (lat: Double, lng: Double)? = (36.56, 136.65)) -> LibraryShot {
        LibraryShot(id: id, date: date, lat: place?.lat, lng: place?.lng)
    }

    private func offer(_ photos: [Photo], shots: [LibraryShot], posted: [Photo] = [], trips: [LibraryTrip] = [],
                       zones: [String: String] = [:], closed: [GroupPhotoShare.Days] = [], now: Date? = nil)
        -> GroupPhotoShare.Offer? {
        GroupPhotoShare.offer(groupId: "g1", photos: photos, me: "me",
                              library: .init(shots: shots, trips: trips, zones: zones), posted: posted, closed: closed,
                              now: now ?? self.now, device: tokyo)
    }

    private func days(_ photos: [Photo], now: Date? = nil) -> GroupPhotoShare.Days? {
        GroupPhotoShare.days(photos, me: "me", now: now ?? self.now, device: tokyo)
    }

    // MARK: - 日のまとまり

    func testLatestRunOfDaysIsUsed() throws {
        // 続いた日は1つ、離れた日は別の旅（一番新しいまとまりだけ）。時刻まで入った古い行も日付だけ読む
        XCTAssertEqual(days(try theirs("2026-12-21", "2026-12-22T09:00:00", "2026-12-21", "2026-12-18", "2026-11-03")),
                       .init(first: "2026-12-21", last: "2026-12-22"))
        // 月と年をまたいでも続いた日
        XCTAssertEqual(days(try theirs("2027-01-01", "2026-12-31", "2027-01-02", "2026-12-30"), now: on(2027, 1, 5)),
                       .init(first: "2026-12-30", last: "2027-01-02"))
    }

    func testOnlyPhotosAddedByOthersCount() throws {
        // 撮影日の無い写真、読めない日付、自分の写真、持ち主の分からない写真は使わない
        XCTAssertNil(days(try theirs(nil, "2026-13-40", "")))
        XCTAssertNil(days([try photo("m", by: "me", date: "2026-12-21"), try photo("x", by: nil, date: "2026-12-21")]))
        XCTAssertEqual(days(try theirs("2026-12-20", nil) + [try photo("m", by: "me", date: "2026-12-21")]),
                       .init(first: "2026-12-20", last: "2026-12-20"))
        // ログインしていない（自分の写真か分からない）
        XCTAssertNil(GroupPhotoShare.days(try theirs("2026-12-21"), me: nil, now: now, device: tokyo))
    }

    func testFutureDaysFromAWrongClockAreIgnored() throws {
        XCTAssertEqual(days(try theirs("2099-01-01", "2026-12-21")), .init(first: "2026-12-21", last: "2026-12-21"))
        // 端末より先に日付の替わる土地の「明日」は使う
        XCTAssertEqual(days(try theirs("2026-12-26")), .init(first: "2026-12-26", last: "2026-12-26"))
    }

    func testLongRunIsCappedToTheNewestDays() throws {
        let all = try (1...25).map { try photo("t\($0)", by: "ken", date: String(format: "2026-12-%02d", $0)) }
        XCTAssertEqual(days(all), .init(first: "2026-12-12", last: "2026-12-25"))
        XCTAssertEqual(GroupPhotoShare.maxDays, 14)
    }

    // MARK: - 端末の写真の一冊

    func testOfferCollectsMyShotsOfThoseDays() throws {
        let shots = [shot("after", at(23, 0)), shot("late", at(22, 23, 59)), shot("early", at(21, 0)),
                     shot("before", at(20, 23, 59)), shot("noPlace", at(21, 12), nil)]
        let found = try XCTUnwrap(offer(try theirs("2026-12-21", "2026-12-22"), shots: shots))
        XCTAssertEqual(found.trip.shots.map(\.id), ["early", "noPlace", "late"])
        XCTAssertEqual(found.days, .init(first: "2026-12-21", last: "2026-12-22"))
        XCTAssertEqual(found.trip.days.count, 2)
        XCTAssertTrue(GroupPhotoShare.isGroup(found.trip))
        XCTAssertFalse(TodayDraft.isToday(found.trip) || TripHomecoming.isPlan(found.trip))
    }

    func testNoOfferWithoutEnoughPhotos() throws {
        let theirs = try theirs("2026-12-21")
        XCTAssertNil(offer(theirs, shots: []))
        XCTAssertNil(offer(theirs, shots: [shot("one", at(21))]), "1枚では一冊にならない")
        XCTAssertNil(offer(theirs, shots: [shot("a", at(18)), shot("b", at(18))]), "別の日の写真だけ")
        XCTAssertNil(offer([], shots: [shot("a", at(21)), shot("b", at(21))]))
    }

    func testPostedPhotosAreLeftOut() throws {
        let shots = [shot("a", at(21, 9)), shot("b", at(21, 10)), shot("c", at(21, 11))]
        let a = try photo("p1", by: "me", date: "2026-12-21", stamp: "2026-12-21T09:00:00")
        let b = try photo("p2", by: "me", date: "2026-12-21", stamp: "2026:12:21 10:00:01")
        let left = try XCTUnwrap(offer(try theirs("2026-12-21"), shots: shots, posted: [a]))
        XCTAssertEqual(left.trip.shots.map(\.id), ["b", "c"])
        XCTAssertEqual(left.trip.postedCount, 1)
        // 残りが1枚なら出さない
        XCTAssertNil(offer(try theirs("2026-12-21"), shots: shots, posted: [a, b]))
        // 投稿の撮影日を直していても、撮った時刻で外す
        let moved = try photo("p3", by: "me", date: "2026-12-01", stamp: "2026-12-21T09:00:00")
        XCTAssertEqual(offer(try theirs("2026-12-21"), shots: shots, posted: [moved])?.trip.shots.map(\.id), ["b", "c"])
    }

    /// 海外の旅は撮った土地の日付で切る（パリの 21日 20:00 は日本の端末では 22日 04:00）
    func testDaysAreCutInThePlaceTimeZone() throws {
        let louvre = (lat: 48.86, lng: 2.34)
        let shots = [shot("noon", at(21, 12, in: paris), louvre), shot("night", at(21, 20, in: paris), louvre),
                     shot("next", at(22, 9, in: paris), louvre)]
        let theirs = try theirs("2026-12-21")
        // 旅が見つかっていなくても、写真の位置からの目安で切る
        XCTAssertEqual(offer(theirs, shots: shots)?.trip.shots.map(\.id), ["noon", "night"])
        // 端末で見つけた旅があれば、その土地の時間帯（地名を引いて分かったもの）で切る
        let trip = LibraryTrip(id: "noon", shots: shots, start: shots[0].date, end: shots[2].date, days: [], center: nil,
                               timeZone: tokyo)
        let found = try XCTUnwrap(offer(theirs, shots: shots, trips: [trip], zones: ["noon": "Europe/Paris"]))
        XCTAssertEqual(found.trip.shots.map(\.id), ["noon", "night"])
        XCTAssertEqual(found.trip.timeZone, paris)
        // 載せた写真の撮影日時は、撮った土地の時刻でも端末の時刻でも突き合わせる
        for stamp in ["2026-12-21T12:00:00", "2026-12-22T04:00:00"] {
            let mine = try photo("p", by: "me", date: String(stamp.prefix(10)), stamp: stamp)
            XCTAssertNil(offer(theirs, shots: shots, posted: [mine]), stamp)
        }
    }

    func testClosedDaysAreNotOfferedAgain() throws {
        let shots = [shot("a", at(21)), shot("b", at(22)), shot("c", at(22, 11))]
        let theirs = try theirs("2026-12-21", "2026-12-22")
        // 仲間が後から写真を足して日が伸びても、同じまとまり
        XCTAssertNil(offer(theirs, shots: shots, closed: [.init(first: "2026-12-20", last: "2026-12-21")]))
        XCTAssertNotNil(offer(theirs, shots: shots, closed: [.init(first: "2026-12-18", last: "2026-12-20")]))
    }

    // MARK: - はじめに選ぶ写真

    func testFirstPicksFallBackWhenNoPhotoHasAPlace() throws {
        let theirs = try theirs("2026-12-21")
        let plain = try XCTUnwrap(offer(theirs, shots: (0..<4).map { shot("s\($0)", at(21, 9 + $0), nil) }))
        XCTAssertEqual(TripAlbumDraft.initialSelection(plain.trip).count, 4)
        // 位置の付いた写真があれば、それだけ（もらった画像や書類を、選んだ形で出さない）
        let mixed = try XCTUnwrap(offer(theirs, shots: [shot("placed", at(21, 9)), shot("saved", at(21, 10), nil)]))
        XCTAssertEqual(TripAlbumDraft.initialSelection(mixed.trip), ["placed"])
    }

    /// 家の近くの写真は、はじめに選ばず、載せても位置を付けない。投稿の途中の写真は差し出さない（2026-12-30）
    func testPhotosNearHomeAndPhotosBeingPosted() throws {
        let theirs = try theirs("2026-12-21")
        let tokyoHome = Photo.Coords(lat: 35.68, lng: 139.76)
        let shots = [shot("home", at(21, 7), (35.681, 139.761))] + (0..<4).map { shot("k\($0)", at(21, 10 + $0)) }
        var library = GroupPhotoShare.Library(shots: shots, home: .init(center: tokyoHome, spot: tokyoHome, days: 40, isSure: true))
        func offered() -> LibraryTrip? {
            GroupPhotoShare.offer(groupId: "g1", photos: theirs, me: "me", library: library, posted: [], closed: [], now: now, device: tokyo)?.trip
        }
        let trip = try XCTUnwrap(offered())
        XCTAssertEqual(trip.nearHomeIds, ["home"])
        XCTAssertFalse(TripAlbumDraft.initialSelection(trip).contains("home"), "家で撮った写真を、選んだ形で出した")
        let made = ImagePreparer.Prepared(data: Data([1]), fileName: "p.jpg", contentType: "image/jpeg", exif: nil,
                                          coords: tokyoHome, takenOn: "2026-12-21")
        XCTAssertNil(DevelopPhotos.settled(made, id: "home", trip: trip).coords, "家の位置を付けて送る")
        XCTAssertEqual(DevelopPhotos.settled(made, id: "home", trip: trip).libraryId, "home")
        XCTAssertNotNil(DevelopPhotos.settled(made, id: "k0", trip: trip).coords)

        library.held = ["k0", "k1"]
        XCTAssertEqual(offered()?.shots.map(\.id), ["home", "k2", "k3"], "送っている写真を、もう一度差し出した")
    }

    /// 「選んで足す」でも、観光スポットに当たった写真には、その名前と観光スポットの位置だけを付けて投稿の画面に並べる。
    /// 観光スポットに当たらない家の近くの写真は撮影地なしで、そのことを見直しの画面で言う（2026-12-30）
    @MainActor
    func testPhotosNearHomeKeepTheirSpot() throws {
        let home = Photo.Coords(lat: 35.68, lng: 139.76), taken = Photo.Coords(lat: 35.69, lng: 139.77)
        let shots = ["shrine", "street"].map { shot($0, at(21, 9), (taken.lat, taken.lng)) } + [shot("away", at(21, 15))]
        let library = GroupPhotoShare.Library(shots: shots, home: .init(center: home, spot: home, days: 40, isSure: true))
        let trip = try XCTUnwrap(GroupPhotoShare.offer(groupId: "g1", photos: try theirs("2026-12-21"), me: "me", library: library, posted: [],
                                                       closed: [], now: now, device: tokyo)?.trip)
        XCTAssertEqual(trip.nearHomeIds, ["shrine", "street"])
        let spot = UploadSpotTarget(spotId: "sp_kanda", name: "神田明神", coords: Photo.Coords(lat: 35.7, lng: 139.77))
        var board = TripReviewBoard(trip: trip)
        board.placesArrived([.init(slug: "kanda", name: spot.name, shotIds: ["shrine"], spot: spot),
                             .init(slug: nil, name: "そのほかの写真", shotIds: ["street", "away"])], lost: [])
        board.graceEnded()
        for id in ["shrine", "street"] where !board.selected.contains(id) { board.toggle(id) }

        let places = board.places(attachesLocation: true)
        func prepared(_ id: String) -> ImagePreparer.Prepared {
            DevelopPhotos.settled(.init(data: Data([1]), fileName: "p.jpg", contentType: "image/jpeg", exif: nil, coords: taken, takenOn: nil),
                                  id: id, trip: trip, place: places[id])
        }
        let model = UploadViewModel.app(api: APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t")))
        model.applyInitialPhotos([prepared("shrine"), prepared("street")], startPrivate: false)
        XCTAssertEqual(model.items.map(\.location), ["神田明神", ""], "観光スポットの写真の撮影地が空で並ぶ")
        XCTAssertEqual(model.items.map { $0.coordsToSend(spots: []) }, [spot.coords, nil], "家の近くで撮った位置を送る")
        XCTAssertEqual(UploadSpotTarget.spotIdToSend(screen: nil, for: model.items[0]), "sp_kanda")

        XCTAssertEqual(board.pickNote(attachesLocation: true), TripAlbumDraft.nearHomeNote)
        XCTAssertNotEqual(board.pickNote(attachesLocation: false), TripAlbumDraft.nearHomeNote, "もともと位置を付けない人には言わない")
        board.toggle("street")
        XCTAssertNotEqual(board.pickNote(attachesLocation: true), TripAlbumDraft.nearHomeNote)
    }

    // MARK: - 字

    func testTexts() throws {
        let shots = (0..<24).map { shot("s\($0)", at(21, 0).addingTimeInterval(Double($0) * 7_000)) }
        let trip = try XCTUnwrap(offer(try theirs("2026-12-21", "2026-12-22"), shots: shots)).trip
        XCTAssertEqual(GroupPhotoShare.eyebrow(trip), L("12月21日〜22日", "Dec 21 to 22"))
        XCTAssertEqual(GroupPhotoShare.line(trip), L("同じ日に撮ったあなたの写真が 24枚あります", "You took 24 photos on the same days"))
        XCTAssertEqual(GroupPhotoShare.thumbs(trip).count, 4)
        XCTAssertEqual(GroupPhotoShare.more(trip), L("＋20", "+20"))
        XCTAssertEqual(DeviceTrips.tripTitle(of: trip, name: "金沢の4人"), L("金沢の4人へ", "For 金沢の4人"))
        XCTAssertEqual(DeviceTrips.tripTitle(of: trip, name: " "), L("グループへ", "For the group"))

        let few = LibraryTrips.keeping(trip, shots: Array(trip.shots.prefix(4)), postedCount: 20)
        XCTAssertNil(GroupPhotoShare.more(few))
        XCTAssertEqual(GroupPhotoShare.line(few), L("同じ日に撮ったあなたの写真が、あと 4枚あります", "You have 4 more photos from the same day"))
    }

    func testDateLineAcrossMonthsAndYears() throws {
        func line(_ dates: String..., shots: [LibraryShot]) throws -> String? {
            let photos = try dates.enumerated().map { try photo("t\($0.offset)", by: "ken", date: $0.element) }
            return offer(photos, shots: shots, now: on(2027, 1, 10)).map { GroupPhotoShare.eyebrow($0.trip) }
        }
        XCTAssertEqual(try line("2026-11-30", "2026-12-01", shots: [shot("a", on(2026, 11, 30)), shot("b", on(2026, 12, 1))]),
                       L("11月30日〜12月1日", "Nov 30 to Dec 1"))
        XCTAssertEqual(try line("2026-12-31", "2027-01-01", shots: [shot("a", on(2026, 12, 31)), shot("b", on(2027, 1, 1))]),
                       L("12月31日〜1月1日", "Dec 31 to Jan 1"))
        // 自分が撮ったのが片方の日だけなら、その日だけを言う
        XCTAssertEqual(try line("2026-12-20", "2026-12-21", shots: [shot("a", at(21)), shot("b", at(21, 12))]),
                       L("12月21日", "Dec 21"))
    }

    #if DEBUG
    /// 画面写真の試験の見本: 仲間2人が、見本の旅の1日目と2日目に撮った形になる
    func testPreviewAlbumFallsOnTheSampleTrip() throws {
        let rows = PreviewBackend.groupPhotosOfSampleTrip((0..<4).map { ["id": "p\($0)", "src": "https://example.com/\($0).jpg"] }, now: now)
        let photos = try JSONDecoder.api.decode([Photo].self, from: JSONSerialization.data(withJSONObject: rows))
        let found = try XCTUnwrap(GroupPhotoShare.days(photos, me: "me", now: now))
        XCTAssertEqual(LibraryTrips.neighborKeys(of: found.first).last, found.last)
        XCTAssertEqual(found.first, TripPlanText.ymd(pickedIn: .current, now.addingTimeInterval(-4 * 86_400)))
    }
    #endif

    // MARK: - 閉じた印

    func testClosedDaysArePerGroupAndPerUser() throws {
        let suite = "GroupPhotoShareTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GroupPhotoShareStore(defaults: defaults)
        let days = GroupPhotoShare.Days(first: "2026-12-21", last: "2026-12-22")
        store.close(days, groupId: "g1", userId: "me")
        store.close(days, groupId: "g1", userId: "me")
        store.close(days, groupId: "g1", userId: nil)
        XCTAssertEqual(store.closed(groupId: "g1", userId: "me"), [days])
        XCTAssertEqual(store.closed(groupId: "g2", userId: "me"), [])
        XCTAssertEqual(store.closed(groupId: "g1", userId: "other"), [])
        store.removeData(for: "me")
        XCTAssertEqual(store.closed(groupId: "g1", userId: "me"), [])
    }
}

/// 札をいつ出すか（見ている格子を動かさない）と、選んだ写真の支度（`GroupPhotoShareModel`）
@MainActor
final class GroupPhotoShareModelTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_798_156_800)   // 2026-12-25 00:00 UTC
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "GroupPhotoShareModelTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func photos(_ owner: String = "ken") throws -> [Photo] {
        let row: [String: Any] = ["id": "p-\(owner)", "src": "https://example.com/p.jpg", "userId": owner,
                                  "date": TripPlanText.ymd(pickedIn: .current, now.addingTimeInterval(-3 * 86_400))]
        return [try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: row))]
    }

    private func library(_ count: Int = 3) -> GroupPhotoShare.Library {
        let day = Calendar.current.startOfDay(for: now.addingTimeInterval(-3 * 86_400))
        return .init(shots: (0..<count).map {
            LibraryShot(id: "s\($0)", date: day.addingTimeInterval(Double($0 + 9) * 3_600), lat: nil, lng: nil)
        })
    }

    private func model(grace: Duration = .seconds(30), library: GroupPhotoShare.Library?,
                       prepare: @escaping GroupPhotoShareModel.Prepare = { _ in ([], 0) }) -> GroupPhotoShareModel {
        GroupPhotoShareModel(store: GroupPhotoShareStore(defaults: defaults), grace: grace, library: { library },
                             prepare: prepare)
    }

    private func refresh(_ model: GroupPhotoShareModel, load: Int, photos: [Photo],
                         own: @escaping GroupPhotoShareModel.OwnPhotos = { [] }) async {
        await model.refresh(load: load, groupId: "g1", photos: photos, me: "me", now: now, read: own)
    }

    func testCardComesWithTheGrid() async throws {
        let model = model(library: library())
        XCTAssertFalse(model.isSettled)
        await refresh(model, load: 1, photos: try photos())
        XCTAssertTrue(model.isSettled)
        XCTAssertEqual(model.offer?.trip.shots.count, 3)
    }

    func testNoCardWithoutPermissionOrOthersPhotos() async throws {
        // 許可が無い、読み終えていない
        let closed = model(library: nil)
        await refresh(closed, load: 1, photos: try photos())
        XCTAssertTrue(closed.isSettled)
        XCTAssertNil(closed.offer)
        // 自分が足した写真だけ
        let mine = model(library: library())
        await refresh(mine, load: 1, photos: try photos("me"))
        XCTAssertTrue(mine.isSettled)
        XCTAssertNil(mine.offer)
        // 自分の写真を読めなかった（どれを載せたか分からない）
        let unknown = model(library: library())
        await refresh(unknown, load: 1, photos: try photos(), own: { nil })
        XCTAssertTrue(unknown.isSettled)
        XCTAssertNil(unknown.offer)
    }

    /// 格子を見ている途中に決まった札は、割り込ませない。次に開いたときか、引っぱって読み直したときに出す
    func testLateCardWaitsForTheNextOpening() async throws {
        let model = model(library: library())
        await refresh(model, load: 1, photos: [])
        XCTAssertTrue(model.isSettled)
        await refresh(model, load: 2, photos: try photos())
        XCTAssertNil(model.offer)
        model.opened()
        XCTAssertNotNil(model.offer)

        let pulled = self.model(library: library())
        await refresh(pulled, load: 1, photos: [])
        pulled.pulled()
        await refresh(pulled, load: 2, photos: try photos())
        XCTAssertNotNil(pulled.offer)
    }

    /// 自分の写真が遅いときは、待つ上限で格子を出す
    func testGridDoesNotWaitForever() async throws {
        let model = model(grace: .milliseconds(20), library: library())
        let photos = try photos()
        let slow = Task { await refresh(model, load: 1, photos: photos, own: {
            try? await Task.sleep(for: .seconds(60))
            return []
        }) }
        for _ in 0..<200 where !model.isSettled { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(model.isSettled)
        XCTAssertNil(model.offer)
        model.left()
        slow.cancel()
        await slow.value
        XCTAssertNil(model.offer)
    }

    func testCloseIsRemembered() async throws {
        let model = model(library: library())
        await refresh(model, load: 1, photos: try photos())
        model.close(groupId: "g1", me: "me")
        XCTAssertNil(model.offer)
        let again = self.model(library: library())
        await refresh(again, load: 1, photos: try photos())
        XCTAssertNil(again.offer)
    }

    /// 1枚も読めなければ投稿の画面を開かず、選んだ写真を覚えたまま、もう一度試せる
    func testUnreadablePhotosCanBeRetried() async throws {
        let asked = Locked<[[String]]>([])
        let model = model(library: library(), prepare: { plan in
            asked.withLock { $0.append(plan.shotIds) }
            return ([], plan.shotIds.count)
        })
        await refresh(model, load: 1, photos: try photos())
        let trip = try XCTUnwrap(model.offer?.trip)
        model.open(TripPostPlan(trip: trip, shotIds: ["s0", "s1"]))
        XCTAssertEqual(model.step, .loading)
        for _ in 0..<200 where model.step == .loading { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.step, .failed)
        XCTAssertNil(model.upload)
        model.retry()
        for _ in 0..<200 where model.step == .loading { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(asked.withLock { $0 }, [["s0", "s1"], ["s0", "s1"]])
        // 開き直したら、はじめの形に戻る
        model.opened()
        XCTAssertEqual(model.step, .ready)
        XCTAssertNotNil(model.offer)
    }

    /// ふつうの「写真を足す」は、写真を並べずに開く
    func testPlainAddOpensAnEmptyUpload() {
        let model = model(library: nil)
        model.add()
        XCTAssertEqual(model.upload?.photos.count, 0)
        XCTAssertNil(model.upload?.notice)
    }
}
