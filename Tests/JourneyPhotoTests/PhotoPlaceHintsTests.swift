import XCTest
@testable import JourneyPhoto

/// 写真の位置と撮った時刻から、撮影地の候補（近くの場所）を出す決まり（2026-12-14・`PhotoPlaceHints`）
final class PhotoPlaceHintsTests: XCTestCase {

    private let kiyomizu = Photo.Coords(lat: 34.99485, lng: 135.78504)

    private func place(_ name: String, dLat: Double, kind: NearbyPlace.Kind = .sight) -> NearbyPlace {
        NearbyPlace(name: name, coords: Photo.Coords(lat: kiyomizu.lat + dLat, lng: kiyomizu.lng), kind: kind)
    }

    // MARK: - 並び

    func testRankNearestFirstSightsBeforeFood() {
        let places = [
            place("茶屋", dLat: 0.0010, kind: .food),   // 約110m
            place("清水寺", dLat: 0.0012),               // 約130m
            place("駅", dLat: 0.0005, kind: .other),     // 約55m
            place("遠い寺", dLat: 0.0120),               // 約1.3km（丸める前の位置からは遠すぎる）
        ]
        let ranked = PhotoPlaceHints.rank(places, from: kiyomizu, exact: true)
        XCTAssertEqual(ranked.map(\.name), ["駅", "清水寺", "茶屋"], "名所は店より先、遠すぎるものは出さない")
        // 丸めた位置しか分からないときは、遠い方の上限を広げる
        let loose = PhotoPlaceHints.rank(places, from: kiyomizu, exact: false, limit: 5)
        XCTAssertTrue(loose.map(\.name).contains("遠い寺"))
    }

    func testRankDropsBlankAndDuplicateNames() {
        let ranked = PhotoPlaceHints.rank([place("清水寺", dLat: 0.001), place(" 清水寺", dLat: 0.002), place("  ", dLat: 0)],
                                          from: kiyomizu, exact: true)
        XCTAssertEqual(ranked.map(\.name), ["清水寺"])
    }

    func testOnlyRoundedPositionLeavesTheDevice() {
        XCTAssertEqual(PhotoPlaceHints.requestCenter(kiyomizu), Photo.Coords(lat: 34.99, lng: 135.79))
        XCTAssertEqual(PhotoPlaceHints.cacheKey(kiyomizu), "34.99,135.79")
        XCTAssertEqual(place("清水寺", dLat: 0).coordsToSend, Photo.Coords(lat: 34.99, lng: 135.79), "選んだ場所の座標も丸める")
    }

    // MARK: - 撮った時刻

    func testTakenAtUsesOffsetThenFallback() throws {
        let tokyo = try XCTUnwrap(PhotoPlaceHints.takenAt(dateTimeOriginal: "2026:11:20 08:00:00", offset: "+09:00"))
        let utc = try XCTUnwrap(PhotoPlaceHints.takenAt(dateTimeOriginal: "2026:11:19 23:00:00", offset: "+00:00"))
        XCTAssertEqual(tokyo, utc)
        let fallback = try XCTUnwrap(TimeZone(secondsFromGMT: 9 * 3600))
        XCTAssertEqual(PhotoPlaceHints.takenAt(dateTimeOriginal: "2026:11:20 08:00:00", offset: nil, fallback: fallback), tokyo)
        XCTAssertNil(PhotoPlaceHints.takenAt(dateTimeOriginal: "2026-11-20", offset: nil))
        XCTAssertNil(PhotoPlaceHints.takenAt(dateTimeOriginal: nil, offset: "+09:00"))
        XCTAssertNil(PhotoPlaceHints.timeZone(offset: "+9:00"))
        XCTAssertEqual(PhotoPlaceHints.timeZone(offset: "-05:30")?.secondsFromGMT(), -(5 * 3600 + 30 * 60))
    }

    func testNearestInTimeWithinWindow() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let a = Photo.Coords(lat: 35, lng: 135)
        let b = Photo.Coords(lat: 36, lng: 136)
        let shots = [(date: now.addingTimeInterval(-40 * 60), coords: a), (date: now.addingTimeInterval(10 * 60), coords: b)]
        XCTAssertEqual(PhotoPlaceHints.nearestInTime(to: now, among: shots), b)
        XCTAssertNil(PhotoPlaceHints.nearestInTime(to: now.addingTimeInterval(5 * 3600), among: shots), "同じ頃ではない")
    }

    /// 前後90分に写真が無いとき: 同じ日の前と後ろの写真が、どちらも同じ所のときだけ、そこに居たと見る
    func testPlaceAtNeedsBothSidesAtTheSamePlace() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 9 * 3600))
        let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 12)))
        func at(_ hours: Double, _ coords: Photo.Coords) -> (date: Date, coords: Photo.Coords) {
            (noon.addingTimeInterval(hours * 3600), coords)
        }
        let close = Photo.Coords(lat: kiyomizu.lat + 0.004, lng: kiyomizu.lng)
        let osaka = Photo.Coords(lat: 34.69, lng: 135.5)
        func place(_ shots: [(date: Date, coords: Photo.Coords)]) -> PhotoPlaceHints.Stay? {
            PhotoPlaceHints.placeAt(noon, among: shots, calendar: calendar)
        }
        XCTAssertEqual(place([at(-3, kiyomizu), at(2, close)]), .init(coords: close, isSameTime: false), "近い時刻の方の位置")
        XCTAssertNil(place([at(-3, kiyomizu)]), "片側だけの遠い時刻は当て推量")
        XCTAssertNil(place([at(2, kiyomizu)]))
        XCTAssertNil(place([at(-3, kiyomizu), at(2, osaka)]), "移動していた")
        XCTAssertNil(place([at(-4, kiyomizu), at(2, close)]), "4時間あれば出かけて戻れる")
        XCTAssertEqual(place([at(-3, osaka), at(2, osaka), at(1, kiyomizu)]), .init(coords: kiyomizu, isSameTime: true), "90分の中があれば、そちら")
        // 日をまたいだ写真は使わない
        let early = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 1)))
        XCTAssertNil(PhotoPlaceHints.placeAt(early, among: [(early.addingTimeInterval(-2 * 3600), kiyomizu),
                                                            (early.addingTimeInterval(2 * 3600), kiyomizu)], calendar: calendar))
    }

    // MARK: - 探す位置

    private func shot(_ coords: Photo.Coords?, exact: Photo.Coords? = nil, at: Date? = nil) -> PhotoPlaceHints.Shot {
        PhotoPlaceHints.Shot(id: UUID(), coords: coords,
                             hint: (exact == nil && at == nil) ? nil : PhotoPlaceHint(exactCoords: exact, takenAt: at))
    }

    func testCenterPrefersOwnExactPosition() throws {
        let mine = shot(PhotoPlaceHints.rounded(kiyomizu), exact: kiyomizu)
        let center = try XCTUnwrap(PhotoPlaceHints.center(for: mine, in: [mine], library: nil, attaches: true))
        XCTAssertEqual(center.coords, kiyomizu)
        XCTAssertTrue(center.exact)
        XCTAssertEqual(center.source, .photo)
    }

    func testCenterUsesSameTimeShotThenLibraryThenAnyShot() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let far = Photo.Coords(lat: 43.06, lng: 141.35)
        let mine = shot(nil, at: now)
        let sameTime = shot(nil, exact: kiyomizu, at: now.addingTimeInterval(30 * 60))
        let otherDay = shot(nil, exact: far, at: now.addingTimeInterval(-86_400))

        let fromSameTime = try XCTUnwrap(PhotoPlaceHints.center(for: mine, in: [mine, otherDay, sameTime], library: .init(coords: far, isSameTime: true),
                                                                attaches: true))
        XCTAssertEqual(fromSameTime.coords, kiyomizu)
        XCTAssertEqual(fromSameTime.source, .otherPhoto)
        XCTAssertFalse(PhotoPlaceHints.needsLibraryLookup(for: mine, in: [mine, sameTime], attaches: true))

        // 同じ頃の写真が無ければ、ライブラリで同じ頃に撮った写真の位置
        XCTAssertTrue(PhotoPlaceHints.needsLibraryLookup(for: mine, in: [mine, otherDay], attaches: true))
        let fromLibrary = try XCTUnwrap(PhotoPlaceHints.center(for: mine, in: [mine, otherDay], library: .init(coords: kiyomizu, isSameTime: true),
                                                               attaches: true))
        XCTAssertEqual(fromLibrary.source, .library)
        XCTAssertEqual(fromLibrary.coords, kiyomizu)

        // 時刻の離れた写真の位置は使わない（別の日の札幌を、京都の写真の候補に出さない・2026-12-26）
        XCTAssertNil(PhotoPlaceHints.center(for: mine, in: [mine, otherDay], library: nil, attaches: true))
        // どちらかの時刻が分からなければ、一緒に選んだ写真の位置から
        let untimed = shot(nil, exact: far)
        XCTAssertEqual(PhotoPlaceHints.center(for: mine, in: [mine, untimed], library: nil, attaches: true)?.coords, far)
        XCTAssertEqual(PhotoPlaceHints.center(for: shot(nil), in: [otherDay], library: nil, attaches: true)?.coords, far)
    }

    /// 写真の字の場所を消してよい位置は、写真そのものの位置か、どちらの時刻も確かな前後90分の写真の位置だけ
    func testOnlyCertainTimesMakeASurePosition() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func timed(_ exact: Bool, coords: Photo.Coords? = nil) -> PhotoPlaceHints.Shot {
            .init(id: UUID(), coords: coords, hint: PhotoPlaceHint(exactCoords: coords, takenAt: now, takenAtIsExact: exact))
        }
        func sure(_ shot: PhotoPlaceHints.Shot, _ others: [PhotoPlaceHints.Shot] = [], stay: Bool? = nil) -> Bool? {
            PhotoPlaceHints.center(for: shot, in: [shot] + others,
                                   library: stay.map { .init(coords: kiyomizu, isSameTime: $0) }, attaches: true)?.isSure
        }
        XCTAssertEqual(sure(timed(false, coords: kiyomizu)), true, "この写真の位置")
        XCTAssertEqual(sure(timed(true), [timed(true, coords: kiyomizu)]), true)
        XCTAssertEqual(sure(timed(false), [timed(true, coords: kiyomizu)]), false, "時差の無い時刻、保存した時刻")
        XCTAssertEqual(sure(timed(true), [timed(false, coords: kiyomizu)]), false)
        XCTAssertEqual(sure(timed(true), stay: true), true)
        XCTAssertEqual(sure(timed(true), stay: false), false, "前と後ろの写真から推した所")
        XCTAssertEqual(sure(timed(false), stay: true), false)
        XCTAssertEqual(sure(shot(nil), [timed(true, coords: kiyomizu)]), false, "時刻の無い写真")
    }

    /// 近くの場所を引けなかった回は覚えない。何も無かった回は覚える
    @MainActor
    func testFailedNearbyLookupIsNotRemembered() async {
        var answers: [[NearbyPlace]?] = [nil, []]
        var asked = 0
        let model = UploadPlaceHintsModel(findNearby: { _ in asked += 1; return answers.removeFirst() },
                                          libraryCoordsNear: { _ in nil }, libraryAccess: { .denied })
        let item = photo(exact: kiyomizu, at: Date())
        for _ in 0..<3 { await model.refresh(wanted: [item], in: [item], attaches: true) }
        XCTAssertEqual(asked, 2, "失敗のあと1回だけ引き直し、0件は引き直さない")
    }

    func testSwitchOffUsesNoPosition() {
        let mine = shot(PhotoPlaceHints.rounded(kiyomizu), exact: kiyomizu, at: Date())
        let other = shot(nil, exact: kiyomizu, at: Date())
        XCTAssertNil(PhotoPlaceHints.center(for: mine, in: [mine], library: nil, attaches: false), "オフなのに写真の位置で探す")
        XCTAssertNil(PhotoPlaceHints.center(for: other, in: [other], library: .init(coords: kiyomizu, isSameTime: true), attaches: false))
        XCTAssertFalse(PhotoPlaceHints.needsLibraryLookup(for: shot(nil, at: Date()), in: [], attaches: false))
    }

    func testNoTimeMeansNoLibraryLookup() {
        XCTAssertFalse(PhotoPlaceHints.needsLibraryLookup(for: shot(nil), in: [], attaches: true))
        XCTAssertNil(PhotoPlaceHints.center(for: shot(nil), in: [], library: nil, attaches: true))
    }

    // MARK: - チップ

    func testChipsCloseSpotThenNearbyThenRecent() throws {
        let json = "{\"spotId\":\"sp_k\",\"slug\":\"k\",\"name\":\"清水寺\",\"stage\":\"published\","
            + "\"coords\":{\"lat\":34.99,\"lng\":135.79}}"
        let spot = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
        let nearby = [place("清水寺", dLat: 0.001), place("地主神社", dLat: 0.0015), place("音羽の滝", dLat: 0.002)]
        let close = UploadPlaceStatus.chips(nearSpots: [spot], nearby: nearby, recent: ["白石城"], closeSpot: true)
        XCTAssertEqual(close.map(\.name), ["清水寺", "地主神社", "音羽の滝"], "同じ名前は観光スポットの方を残す・3つまで")
        XCTAssertEqual(close.first, .spot(spot))
        let notClose = UploadPlaceStatus.chips(nearSpots: [spot], nearby: Array(nearby.dropFirst()), recent: ["白石城"])
        XCTAssertEqual(notClose.map(\.name), ["地主神社", "音羽の滝", "清水寺"], "遠い観光スポットは近くの場所のあと")
    }

    // MARK: - 引く役

    @MainActor
    func testModelSendsRoundedCenterOnceAndUsesLibraryOnlyWhenReadable() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var asked: [Photo.Coords] = []
        var libraryAsks = 0
        let found = [place("清水寺", dLat: 0.001), place("茶屋", dLat: 0.0005, kind: .food)]
        let model = UploadPlaceHintsModel(
            findNearby: { asked.append($0); return found },
            libraryCoordsNear: { _ in libraryAsks += 1; return .init(coords: self.kiyomizu, isSameTime: true) },
            libraryAccess: { .authorized })
        let withGPS = photo(exact: kiyomizu, at: now)
        let noGPS = photo(exact: nil, at: now.addingTimeInterval(3 * 3600))
        let items = [withGPS, noGPS]

        await model.refresh(wanted: items, in: items, attaches: true)
        XCTAssertEqual(asked, [PhotoPlaceHints.requestCenter(kiyomizu)], "丸めた位置を1回だけ渡す")
        XCTAssertEqual(libraryAsks, 1)
        XCTAssertEqual(model.center(for: noGPS, in: items, attaches: true)?.source, .library)
        XCTAssertEqual(model.nearby(for: withGPS, in: items, attaches: true).map(\.name), ["茶屋", "清水寺"])

        await model.refresh(wanted: items, in: items, attaches: true)
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(libraryAsks, 1, "引き直さない")

        // オフなら何も引かず、何も出さない
        let off = UploadPlaceHintsModel(findNearby: { _ in XCTFail("オフなのに引いた"); return [] },
                                        libraryCoordsNear: { _ in XCTFail("オフなのにライブラリを読んだ"); return nil },
                                        libraryAccess: { .authorized })
        await off.refresh(wanted: items, in: items, attaches: false)
        XCTAssertTrue(off.nearby(for: withGPS, in: items, attaches: false).isEmpty)

        // ライブラリの許可が無ければ読まない
        let noAccess = UploadPlaceHintsModel(findNearby: { _ in [] },
                                             libraryCoordsNear: { _ in XCTFail("許可が無いのに読んだ"); return nil },
                                             libraryAccess: { .denied })
        await noAccess.refresh(wanted: [noGPS], in: [noGPS], attaches: true)
    }

    /// 許可が広がったときだけ、見つからなかった写真のライブラリを引き直す
    @MainActor
    func testWiderAccessLooksAtTheLibraryAgain() async {
        var access = StoryCameraRules.LibraryAccess.limited, asked = 0
        let model = UploadPlaceHintsModel(
            findNearby: { _ in [] },
            libraryCoordsNear: { _ in asked += 1; return access == .authorized ? .init(coords: self.kiyomizu, isSameTime: true) : nil },
            libraryAccess: { access })
        let item = photo(exact: nil, at: Date(timeIntervalSince1970: 1_800_000_000))
        for _ in 0..<2 { await model.refresh(wanted: [item], in: [item], attaches: true) }
        XCTAssertEqual(asked, 1, "許可が同じなのに引き直した")
        access = .authorized
        for _ in 0..<2 { await model.refresh(wanted: [item], in: [item], attaches: true) }
        XCTAssertEqual(asked, 2, "見つかった写真は引き直さない")
        XCTAssertEqual(model.center(for: item, in: [item], attaches: true)?.source, .library)
    }

    /// 画面は描くたびに写真ごとに聞くので、同じ位置の近くの観光スポットは1回だけ探す（7,000行あまりを毎回たどらない）
    @MainActor
    func testNearSpotsAreSearchedOncePerPosition() throws {
        let json = "{\"spotId\":\"sp_k\",\"slug\":\"k\",\"name\":\"清水寺\",\"stage\":\"published\","
            + "\"coords\":{\"lat\":34.99,\"lng\":135.79}}"
        let spot = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
        var searches = 0
        let model = UploadPlaceHintsModel(findNearby: { _ in [] }, libraryCoordsNear: { _ in nil }, libraryAccess: { .denied },
                                          findSpots: { _, index in searches += 1; return index })
        XCTAssertTrue(model.nearSpots(around: kiyomizu).isEmpty, "索引を読む前に候補が出た")
        XCTAssertEqual(searches, 0)

        model.useSpots([spot])
        for _ in 0..<20 { XCTAssertEqual(model.nearSpots(around: kiyomizu).map(\.slug), ["k"]) }
        XCTAssertEqual(searches, 1, "描くたびに探し直している")
        _ = model.nearSpots(around: Photo.Coords(lat: 36.56, lng: 136.65))
        XCTAssertEqual(searches, 2, "別の位置は別に探す")

        model.useSpots([])
        XCTAssertTrue(model.nearSpots(around: kiyomizu).isEmpty, "索引を入れ直したのに前の答えのまま")
    }

    private func photo(exact: Photo.Coords?, at: Date) -> PendingPhoto {
        var prepared = ImagePreparer.Prepared(data: Data([1, 2, 3]), fileName: "p.jpg", contentType: "image/jpeg", exif: nil,
                                              coords: exact.map(PhotoPlaceHints.rounded), takenOn: nil)
        prepared.placeHint = PhotoPlaceHint(exactCoords: exact, takenAt: at)
        return PendingPhoto(prepared: prepared)
    }
}
