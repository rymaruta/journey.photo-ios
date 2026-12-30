import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 「旅のいま」で「着いた」を押すと、いま居る所の案内になる（2026-12-22・最高の案）: どの札を出すか、札に何を出すか、読み方
final class TripNowGuideTests: XCTestCase {

    private let garden = TripNow.Stop(key: "spot:sp_1", name: "兼六園", coords: Photo.Coords(lat: 36.5621, lng: 136.6627))
    private let market = TripNow.Stop(key: "location:omicho", name: "近江町市場", coords: nil)
    private var day: [TripNow.Stop] { [garden, market] }
    private let arrivedAt = Date(timeIntervalSince1970: 1_797_900_000)

    // MARK: - どの札を出すか

    /// `at` 番目に着いて `minutes` 分たったときの札
    private func card(_ stops: [TripNow.Stop], _ progress: TripNow.Progress, hereAt at: Int?, after minutes: Double = 1,
                      hasGuide: (TripNow.Stop) -> Bool = { _ in true }) -> TripNow.Card {
        let here = at.map { TripNow.Here(key: TripNow.arrivedKeys(stops)[$0], at: arrivedAt) }
        return TripNow.card(stops, progress, here: here, now: arrivedAt.addingTimeInterval(minutes * 60), hasGuide: hasGuide)
    }

    func testArrivingShowsWhereYouAre() {
        XCTAssertEqual(card([], .init(), hereAt: nil), .empty)
        XCTAssertEqual(card(day, .init(), hereAt: nil), .next(0))
        let first = TripNow.arriving(at: 0, day, .init(), now: arrivedAt)
        XCTAssertEqual(card(day, first, hereAt: 0), .here(0))
        XCTAssertEqual(TripNow.nextIndex(day, first), 1, "次の場所は、下の1行に残る")
        // その日の最後の場所に着いても、いまの札のまま
        let all = TripNow.arriving(at: 1, day, first, now: arrivedAt)
        XCTAssertEqual(card(day, all, hereAt: 1), .here(1))
        XCTAssertNil(TripNow.nextIndex(day, all))
    }

    /// 台帳に無くて写真も無い撮影地は、今までどおり次の場所の札
    func testAPlaceWithNothingToShowMovesOn() {
        let all = TripNow.arriving(at: 1, day, TripNow.arriving(at: 0, day, .init(), now: arrivedAt), now: arrivedAt)
        XCTAssertEqual(card(day, TripNow.arriving(at: 0, day, .init(), now: arrivedAt), hereAt: 0, hasGuide: { _ in false }), .next(1))
        XCTAssertEqual(card(day, all, hereAt: 1, hasGuide: { $0.key != self.market.key }), .done)
    }

    /// 着いてから3時間たったら、次の場所の札（全部着いていれば「今日はここまで」）に戻す
    func testTheCardGoesBackAfterThreeHours() {
        let first = TripNow.arriving(at: 0, day, .init(), now: arrivedAt)
        XCTAssertEqual(card(day, first, hereAt: 0, after: 179), .here(0))
        XCTAssertEqual(card(day, first, hereAt: 0, after: 180), .next(1))
        let all = TripNow.arriving(at: 1, day, first, now: arrivedAt)
        XCTAssertEqual(card(day, all, hereAt: 1, after: 200), .done)
    }

    /// 押し間違い: 着いた行を押して次に戻すと、いまの札も消える。日程から外した場所の札も出さない
    func testTakingBackAnArrivalRemovesTheCard() {
        let first = TripNow.arriving(at: 0, day, .init(), now: arrivedAt)
        XCTAssertEqual(card(day, TripNow.makingNext(0, day, first), hereAt: 0), .next(0))
        let here = TripNow.Here(key: TripNow.arrivedKeys(day)[0], at: arrivedAt)
        XCTAssertNil(TripNow.hereIndex([market], first, here: here, now: arrivedAt), "日程から外した")
        XCTAssertEqual(TripNow.hereIndex([market, garden], first, here: here, now: arrivedAt), 1, "並べ替えても同じ場所")
    }

    /// 開き直しても、同じ日の同じ旅なら分かる。別の日と別の旅では出さない
    @MainActor
    func testHereSurvivesReopeningOnTheSameDay() throws {
        let suite = "TripNowGuideTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let here = TripNow.Here(key: "spot:sp_1#0", at: arrivedAt)
        TripNowProgress(defaults: defaults).setHere(here, planId: "p1", ymd: "2026-12-22")
        let reopened = TripNowProgress(defaults: defaults)
        XCTAssertEqual(reopened.here(planId: "p1", ymd: "2026-12-22"), here)
        XCTAssertNil(reopened.here(planId: "p1", ymd: "2026-12-23"))
        XCTAssertNil(reopened.here(planId: "p2", ymd: "2026-12-22"))
        reopened.setHere(nil, planId: "p1", ymd: "2026-12-22")
        XCTAssertNil(reopened.here(planId: "p1", ymd: "2026-12-22"))
    }

    // MARK: - どんな場所か

    func testKindOfPlace() {
        func kind(_ key: String, spot: Bool = false, place: Bool = false, saved: Int = 0, settled: Bool = true) -> TripNowGuide.Kind {
            TripNowGuide.kind(key: key, hasSpot: spot, hasPlace: place, savedSamples: saved, placesSettled: settled)
        }
        XCTAssertEqual(kind("spot:sp_1", spot: true), .spot)
        XCTAssertEqual(kind("spot:sp_1", saved: 2), .spot, "圏外で、端末に保存した作例だけ")
        XCTAssertEqual(kind("spot:sp_1"), .none, "台帳から消えた")
        XCTAssertEqual(kind("location:a", place: true), .photos)
        XCTAssertEqual(kind("location:a", saved: 1), .photos)
        XCTAssertEqual(kind("location:a", settled: false), .loading, "写真を読んでいる間は骨組み")
        XCTAssertEqual(kind("location:a"), .none)
        XCTAssertEqual(TripNowGuide.spotId(key: "spot:sp_1"), "sp_1")
        XCTAssertNil(TripNowGuide.spotId(key: "location:sp_1"))
    }

    // MARK: - 札に出すもの

    private func spot(image: Bool = true) throws -> OfficialSpot {
        let picture = #","image":{"url":"https://journey-photo.com/a.jpg","author":"A","license":"CC BY 4.0"}"#
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"sp_1","slug":"kenrokuen","name":"兼六園","stage":"published"\#(image ? picture : "")}"#.utf8))
    }

    private func makeBody(highlights: Int = 4, samples: Int = 0) throws -> SpotBody {
        let lines = (0..<highlights).map { "\"見どころ\($0)\"" }.joined(separator: ",")
        let pictures = (0..<samples).map {
            #"{"src":"https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/\#($0).jpg/1280px-\#($0).jpg","width":1280,"height":853,"#
                + #""title":"T\#($0)","author":"A","license":"CC0","sourceUrl":"https://commons.wikimedia.org/wiki/File:\#($0).jpg"}"#
        }.joined(separator: ",")
        return try JSONDecoder.api.decode(SpotBody.self, from: Data(
            #"{"slug":"kenrokuen","highlights":[\#(lines)],"samples":[\#(pictures)],"check":{"kind":"human","verifiedAt":"2026-09-25"}}"#.utf8))
    }

    private var savedSample: SpotSample {
        let sample = OfflineTripManifest.Sample(file: "1-0.jpg", title: "霞ヶ池", credit: "霞ヶ池 / 写真: A / CC BY-SA 4.0",
                                                sourceUrl: nil, licenseUrl: nil)
        return .saved(sample, file: URL(fileURLWithPath: "/tmp/1-0.jpg"), width: 1200, height: 800)
    }

    private func photos(_ n: Int) throws -> [Photo] {
        try (0..<n).map { try SpotAutoLinkTests.photo(["id": "p\($0)", "spotId": "sp_1", "likes": n - $0]) }
    }

    func testLoadingKeepsThePlaceAndShowsBones() throws {
        let guide = TripNowGuide(spot: try spot())
        XCTAssertEqual(guide.hero(.spot, offline: false), .ledger(try XCTUnwrap(try spot().photo)))
        XCTAssertEqual(guide.tips(.spot, offline: false), .loading)
        XCTAssertEqual(guide.camera(.spot, offline: false), .loading)
        XCTAssertEqual(TripNowGuide(spot: try spot(image: false)).hero(.spot, offline: false), .pending)
    }

    func testLoadedShowsThreeTipsPhotosAndTheOverlayCamera() throws {
        let body = try makeBody(samples: 2)
        var guide = TripNowGuide(spot: try spot(image: false), detailSettled: true, body: .loaded(body))
        guide.photos = try photos(5)
        XCTAssertEqual(guide.hero(.spot, offline: false), .sample(body.samples[0]), "代表写真が無ければ作例")
        XCTAssertEqual(guide.tips(.spot, offline: false), .lines(["見どころ0", "見どころ1", "見どころ2"]))
        XCTAssertEqual(guide.strip(.spot, offline: false).map(\.id), ["p0", "p1", "p2"])
        XCTAssertEqual(guide.camera(.spot, offline: false), .overlay(body.samples))
        // 圏外で開き直した回の前の本文: 作例の画像は読めないので、構図の線だけで撮る。電波が弱いだけなら重ねられる
        var reopened = guide
        reopened.body = .previous(body)
        XCTAssertEqual(reopened.camera(.spot, offline: true), .composition)
        XCTAssertEqual(reopened.camera(.spot, offline: false), .overlay(body.samples))
        guide.photos = []
        XCTAssertEqual(guide.strip(.spot, offline: false), [], "無ければ段ごと出さない")
    }

    /// 本文が読めない: 写真とカメラは残し、見どころは「もう一度」。本文が無い: 見どころを出さない
    func testUnreadableBodyKeepsThePhotoAndTheCamera() throws {
        var guide = TripNowGuide(spot: try spot(), detailSettled: true, body: .failed)
        XCTAssertNotEqual(guide.hero(.spot, offline: false), .none)
        XCTAssertEqual(guide.tips(.spot, offline: false), .failed)
        XCTAssertEqual(guide.camera(.spot, offline: false), .composition)
        guide.body = .missing
        XCTAssertEqual(guide.tips(.spot, offline: false), .none)
        XCTAssertEqual(TripNowGuide(spot: try spot(image: false), detailSettled: true, body: .missing).hero(.spot, offline: false), .none)
    }

    /// 圏外: 端末に保存した作例とカメラだけ（押しても読めない「もう一度」は出さない）
    func testOfflineShowsOnlyTheSavedPhotosAndTheCamera() throws {
        var guide = TripNowGuide(spot: try spot(), detailSettled: true, body: .failed, photos: try photos(3))
        guide.saved = [savedSample]
        XCTAssertEqual(guide.hero(.spot, offline: true), .sample(savedSample))
        XCTAssertEqual(guide.tips(.spot, offline: true), .none)
        XCTAssertEqual(guide.strip(.spot, offline: true), [])
        XCTAssertEqual(guide.camera(.spot, offline: true), .overlay([savedSample]))
        XCTAssertEqual(TripNowGuide(saved: [savedSample]).camera(.spot, offline: false), .overlay([savedSample]), "台帳の行が無い")
        // 保存した作例が無ければ、読めなかったことを言う
        guide.saved = []
        XCTAssertEqual(guide.tips(.spot, offline: true), .failed)
    }

    /// 台帳に無い撮影地は写真だけ。ほかの人の写真をカメラに重ねない
    func testPlacesShowPhotosOnly() throws {
        var guide = TripNowGuide(place: DerivedSpot.place("香川", in: [try SpotAutoLinkTests.photo(["id": "a", "location": "香川"])]))
        XCTAssertEqual(guide.hero(.photos, offline: false), .pending)
        guide.photos = try photos(3)
        guide.detailSettled = true
        XCTAssertEqual(guide.hero(.photos, offline: false), .photo(guide.photos[0]))
        XCTAssertEqual(guide.strip(.photos, offline: false).map(\.id), ["p1", "p2"], "上の1枚は繰り返さない")
        XCTAssertEqual(guide.tips(.photos, offline: false), .none)
        XCTAssertEqual(guide.camera(.photos, offline: false), .none)
    }

    /// ここで撮られた写真は、結びの表と本人が選んだ場所で引き、多く押された順
    func testLinkedPhotosArePopularFirst() throws {
        let mine = try SpotAutoLinkTests.photo(["id": "mine", "spotId": "sp_1", "likes": 1])
        let auto = try SpotAutoLinkTests.photo(["id": "auto", "likes": 5])
        let other = try SpotAutoLinkTests.photo(["id": "other", "spotId": "sp_2", "likes": 9])
        let links = SpotPhotoLinks(links: ["auto": "sp_1"])
        XCTAssertEqual(TripNowGuide.linked([mine, auto, other], spotId: "sp_1", links: links).map(\.id), ["auto", "mine"])
    }

    /// 端末に保存した作例: 出典は保存したときの文のまま、押せるリンクは出さない
    func testSavedSampleKeepsItsCredit() {
        XCTAssertEqual(savedSample.credit, "霞ヶ池 / 写真: A / CC BY-SA 4.0")
        XCTAssertEqual(savedSample.creditLinks, [])
        XCTAssertEqual(savedSample.thumbnail(maxWidth: 250), savedSample.src)
    }

    /// 端末に保存した旅の場所は、同じ場所が2日にあれば今日の方
    func testSavedStopPrefersToday() {
        func stop(_ n: Int) -> OfflineTripManifest.Stop {
            OfflineTripManifest.Stop(number: n, key: "spot:sp_1", name: "兼六園", address: nil, coords: nil, note: nil,
                                     light: nil, samples: [], map: nil)
        }
        let manifest = OfflineTripManifest(planId: "p", title: "金沢", startDate: nil, endDate: nil, savedAt: arrivedAt,
                                           print: OfflineTripPrint(TripPlan(planId: "p", title: "金沢")),
                                           days: [.init(number: 1, date: "2026-12-21", stops: [stop(1)]),
                                                  .init(number: 2, date: "2026-12-22", stops: [stop(2)])],
                                           overviewMap: nil, bytes: 0)
        XCTAssertEqual(manifest.stop(key: "spot:sp_1", ymd: "2026-12-22")?.stop.number, 2)
        XCTAssertEqual(manifest.stop(key: "spot:sp_1", ymd: "2026-12-30")?.stop.number, 1)
        XCTAssertNil(manifest.stop(key: "spot:sp_9", ymd: "2026-12-22"))
    }

    /// 今日の日は、観光スポットの台帳の行と撮影地を鍵で持つ
    @MainActor
    func testDayCarriesTheRowsForTheGuide() throws {
        let now = Date()
        let today = TripPlanText.ymd(pickedIn: .current, now)
        let plan = TripPlan(planId: "p", title: "旅", startDate: today, endDate: today,
                            days: [TripDay(items: [.spot(spotId: "sp_1", note: nil), .location(slug: "kagawa", note: nil)])])
        let day = try XCTUnwrap(TripNowDay.make(plan: plan, index: [try spot()], places: [], placesSettled: false, now: now))
        XCTAssertEqual(day.spots["spot:sp_1"]?.name, "兼六園")
        XCTAssertNil(day.places["location:kagawa"])
        XCTAssertFalse(day.placesSettled)
    }

    // MARK: - 次の場所の、メモと時間

    /// 日程に書いたメモを、プランからでも端末に保存した旅からでも同じに持つ。空白だけのメモは無いのと同じ。
    /// 滞在を延ばして積み直しても落とさない
    @MainActor
    func testStopsCarryThePlanNotes() throws {
        let now = Date()
        let today = TripPlanText.ymd(pickedIn: .current, now)
        let plan = TripPlan(planId: "p", title: "旅", startDate: today, endDate: today,
                            days: [TripDay(items: [.spot(spotId: "sp_1", note: " 朝いちばんに行く\n"),
                                                   .location(slug: "kagawa", note: "うどん"), .spot(spotId: "sp_2", note: "  ")])])
        let day = try XCTUnwrap(TripNowDay.make(plan: plan, index: [try spot()], places: [], now: now))
        XCTAssertEqual(day.stops.map(\.note), ["朝いちばんに行く", "うどん", nil])
        XCTAssertEqual(day.stops[0].staying(10).note, "朝いちばんに行く")

        let saved = OfflineTripPlan.stops(of: plan, index: [try spot()], places: []).map {
            OfflineTripManifest.Stop(number: $0.number, key: $0.key, name: $0.name, address: nil, coords: $0.coords,
                                     note: $0.note, light: nil, samples: [], map: nil)
        }
        let manifest = OfflineTripManifest(planId: "p", title: "旅", startDate: today, endDate: today, savedAt: now,
                                           print: OfflineTripPrint(plan), days: [.init(number: 1, date: today, stops: saved)],
                                           overviewMap: nil, bytes: 0)
        XCTAssertEqual(try XCTUnwrap(TripNowDay.make(manifest: manifest, now: now)).stops.map(\.note), day.stops.map(\.note))
    }

    /// 時間は公式サイトで読んだ行だけ（出典の無い行は出さない）。分かれている所は全部つなげる。
    /// まだ読めていない、読めなかった、時間の無い所は nil
    func testHoursComeOnlyFromTheOfficialSite() throws {
        func body(_ visit: String) throws -> SpotBodyFetch {
            let json = #"{"slug":"kenrokuen","highlights":["霞ヶ池"],"check":{"kind":"human","verifiedAt":"2026-09-25"},"visit":"# + visit + "}"
            return .loaded(try JSONDecoder.api.decode(SpotBody.self, from: Data(json.utf8)))
        }
        func row(_ text: String) -> String {
            #"{"text":"\#(text)","url":"https://garden.example/","title":"利用案内","readAt":"2026-11-11"}"#
        }
        let fee = row("320円")
        var guide = TripNowGuide(spot: try spot())
        XCTAssertNil(guide.hours)
        guide.body = try body(#"{"hours":["# + row("7:00〜18:00") + #",{"text":"出典なし"},"# + row("朝は4:00から入れる") + #"],"fees":["# + fee + "]}")
        XCTAssertEqual(guide.hours, L("7:00〜18:00。朝は4:00から入れる", "7:00〜18:00. 朝は4:00から入れる"))
        XCTAssertEqual(TripNow.hoursLine("7:00〜18:00"), L("時間\u{3000}7:00〜18:00", "Hours\u{3000}7:00〜18:00"))
        for visit in [#"{"fees":["# + fee + "]}", #"{"hours":[{"text":"出典なし"}]}"#, "null"] {
            guide.body = try body(visit)
            XCTAssertNil(guide.hours, visit)
        }
        for empty in [SpotBodyFetch.missing, .failed] {
            guide.body = empty
            XCTAssertNil(guide.hours)
        }
    }

    // MARK: - 読む

    /// 本文が読めなかったあと「もう一度」で読み直せる。結んだ写真も一緒に出る
    @MainActor
    func testRetryReadsTheBodyAgain() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let session = URLSession(configuration: config)
        StubProtocol.reset()
        defer { StubProtocol.reset() }
        let base = "https://site.example.test/app/data/"
        let names = (spots: UUID().uuidString, photos: UUID().uuidString)
        let bodies = FileManager.default.temporaryDirectory.appendingPathComponent("spot-bodies-\(names.spots)")
        defer { try? FileManager.default.removeItem(at: bodies) }
        defer { removeSnapshots([names.spots, names.photos, "\(names.spots)-spot-photo-links.json"]) }
        let spots = OfficialSpotService(url: URL(string: base + "spots.json")!, session: session,
                                        snapshot: SpotSnapshotStore(fileName: names.spots),
                                        bodyStore: SpotBodyStore(directory: bodies), feedSnapshotPrefix: names.spots)
        let gallery = PublicGalleryService(url: URL(string: base + "photos.json")!, session: session,
                                           snapshot: PhotoSnapshotStore(fileName: names.photos))
        let photos = #"[{"id":"p1","src":"https://journey-photo.com/p1.jpg","published":true,"spotId":"sp_1"}]"#
        StubProtocol.respond(path: "/app/data/spots/kenrokuen.json", status: 503, body: "")
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: photos)

        let model = TripNowGuideModel()
        let target = TripNowGuideModel.Target(key: "spot:sp_1", spot: try spot(), place: nil)
        await model.load([target], offline: false, spots: spots, gallery: gallery, dropped: ModerationSnapshot())
        XCTAssertEqual(model.guide(target).tips(.spot, offline: false), .failed)
        XCTAssertEqual(model.guide(target).strip(.spot, offline: false).map(\.id), ["p1"])

        StubProtocol.reset()
        StubProtocol.respond(path: "/app/data/spots/kenrokuen.json", status: 200,
                             body: #"{"slug":"kenrokuen","highlights":["霞ヶ池"],"check":{"kind":"human","verifiedAt":"2026-09-25"}}"#)
        model.retry(target.key)
        XCTAssertEqual(model.guide(target).tips(.spot, offline: false), .loading)
        XCTAssertEqual(model.round, 1)
        await model.load([target], offline: false, spots: spots, gallery: gallery, dropped: ModerationSnapshot())
        XCTAssertEqual(model.guide(target).tips(.spot, offline: false), .lines(["霞ヶ池"]))

        // 圏外で開き直しても、端末に残した見どころが出る
        StubProtocol.reset()
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        let relaunched = OfficialSpotService(url: URL(string: base + "spots.json")!, session: session,
                                             snapshot: SpotSnapshotStore(fileName: names.spots),
                                             bodyStore: SpotBodyStore(directory: bodies), feedSnapshotPrefix: names.spots)
        let reopened = TripNowGuideModel()
        await reopened.load([target], offline: true, spots: relaunched, gallery: gallery, dropped: ModerationSnapshot())
        XCTAssertEqual(reopened.guide(target).tips(.spot, offline: true), .lines(["霞ヶ池"]))
    }

    private func removeSnapshots(_ names: [String]) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        for name in names {
            let file = caches.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: file.appendingPathExtension("validator"))
        }
    }

    // MARK: - 言葉

    func testWords() {
        XCTAssertEqual(TripNow.spokenHere("兼六園"), L("いま、兼六園", "You're here: 兼六園"))
        XCTAssertEqual(TripNow.doneTitle, L("今日はここまで", "That's everything for today"))
        XCTAssertEqual(TripNowGuide.Camera.overlay([]).title, L("ここの写真を重ねて撮る", "Shoot with a photo from here"))
        XCTAssertEqual(TripNowGuide.Camera.composition.title, StoryLibraryRules.compositionTitle)
    }
}
