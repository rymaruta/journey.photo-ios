import XCTest
@testable import JourneyPhoto

/// 位置情報の無い写真に、その日に iPhone で居た所を札で並べる（2026-12-30）。固定したいのは:
///  1. カメラの時計が何時間ずれていても、その日の5か所なら、正しい所が札にある
///  2. その日の札は「見つかった」と数えない。AI に頼む条件も、許可が広がったときの探し直しも、札が無いときと同じ
///  3. もう出ている札は動かさず、AI を待つ間も、頼めなかったときも消さない
///  4. Apple の地図に渡すのは丸めた位置だけ。家の近くは出さない。オフなら読まない
@MainActor
final class PlaceSameDayTests: XCTestCase {

    // MARK: - 見本

    /// 1日に回った5か所（9時から2時間おき）
    private let stops: [(name: String, coords: Photo.Coords)] = [
        ("渡月橋", .init(lat: 35.0131, lng: 135.6778)), ("金閣寺", .init(lat: 35.0394, lng: 135.7292)),
        ("二条城", .init(lat: 35.0142, lng: 135.7481)), ("清水寺", .init(lat: 34.9949, lng: 135.7850)),
        ("伏見稲荷大社", .init(lat: 34.9671, lng: 135.7727)),
    ]
    private let morning = Date(timeIntervalSince1970: 1_800_000_000)
    private let kyoto = Photo.Coords(lat: 34.99, lng: 135.79)

    private func time(_ stop: Int, minutes: Double = 0) -> Date { morning.addingTimeInterval(Double(stop) * 7200 + minutes * 60) }

    private func day(perStop: Int = 3) -> [LibraryShot] {
        stops.enumerated().flatMap { stop, place in
            (0..<perStop).map { LibraryShot(id: "\(place.name)-\($0)", date: time(stop, minutes: Double($0)), lat: place.coords.lat, lng: place.coords.lng) }
        }
    }

    private func photo(_ byte: UInt8 = 1, at date: Date? = nil, coords: Photo.Coords? = nil) -> PendingPhoto {
        var prepared = ImagePreparer.Prepared(data: Data([byte]), fileName: "\(byte).jpg", contentType: "image/jpeg", exif: nil,
                                              coords: coords.map(PhotoPlaceHints.rounded), takenOn: nil)
        prepared.placeHint = PhotoPlaceHint(exactCoords: coords, takenAt: date)
        return PendingPhoto(prepared: prepared)
    }

    private func spot(_ name: String, _ coords: Photo.Coords) throws -> OfficialSpot {
        let row: [String: Any] = ["spotId": "sp_\(name)", "slug": name, "name": name, "stage": "published",
                                  "coords": ["lat": coords.lat, "lng": coords.lng]]
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
    }

    /// 本物と同じ切り方で `library` を読む係。Apple の地図は、丸めた位置のそばの `stops` を返す
    private func search(_ library: [LibraryShot], spots: [OfficialSpot]? = nil, text: String = "", home: Photo.Coords? = nil,
                        access: @escaping () -> StoryCameraRules.LibraryAccess = { .authorized }, read: @escaping () -> Void = {},
                        nearby: ((Photo.Coords) async -> [NearbyPlace]?)? = nil) throws -> PlaceCandidateSearch {
        // 一覧が空だと「読めなかった」になるので、遠くの1件を入れておく
        let spots = try spots ?? [spot("角島大橋", .init(lat: 34.35, lng: 130.89))]
        func around(_ date: Date, _ window: TimeInterval) -> [LibraryShot] { library.filter { abs($0.date.timeIntervalSince(date)) <= window } }
        let catalog = ScreenshotPlaceCatalog(index: spots, aliases: [:], offices: [])
        let hints = UploadPlaceHintsModel(
            findNearby: nearby ?? { [stops] center in
                stops.filter { TravelDistance.kilometers(from: $0.coords, to: center) <= 1.5 }
                    .map { NearbyPlace(name: $0.name, coords: $0.coords, kind: .sight, area: "京都府") }
            },
            libraryCoordsNear: { date in
                PhotoPlaceHints.placeAt(date, among: around(date, PhotoPlaceHints.stayWindow).map { ($0.date, $0.coords!) })
            },
            libraryShots: { read(); return around($0, PhotoPlaceHints.dayWindow) }, home: { home }, libraryAccess: access)
        return PlaceCandidateSearch(sources: .init(readLines: { _ in ScreenshotPlaces.lines(from: text) }, spots: { spots },
                                                   catalog: { catalog }), hints: hints)
    }

    private func names(_ outcome: PlaceCandidates.Outcome) -> [String] { outcome.found.map(\.name) }

    // MARK: - 1. その日に居た所

    /// 一眼は iPhone の10分後に撮った。時計のずれが前後9時間までなら、5か所とも正しい所が札にある
    func testRightPlaceIsAmongTheCardsWhateverTheClockSays() async throws {
        for hours in [0.0, 1, -1, 2, -2, 7, -8, 9] {
            for stop in stops.indices {
                let item = photo(at: time(stop, minutes: 10).addingTimeInterval(hours * 3600))
                let outcome = await (try search(day())).find(for: item, in: [item], attaches: true)
                XCTAssertTrue(names(outcome).contains(stops[stop].name), "\(hours)時間のずれ、\(stops[stop].name): \(names(outcome))")
                XCTAssertTrue(outcome.isComplete)
                XCTAssertLessThanOrEqual(outcome.found.filter { $0.source == .sameTime }.count, PlaceCandidates.sameTimeLimit)
            }
        }
    }

    /// 1か所で400枚撮った日も、離れた時刻の所が落ちない
    func testManyPhotosInOnePlaceDoNotHideTheOthers() async throws {
        let burst = (0..<400).map { LibraryShot(id: "b\($0)", date: time(2, minutes: Double($0) / 10), lat: stops[2].coords.lat, lng: stops[2].coords.lng) }
        let item = photo(at: time(2, minutes: 20))
        let outcome = await (try search(day() + burst)).find(for: item, in: [item], attaches: true)
        XCTAssertEqual(Set(names(outcome)), Set(stops.map(\.name)))
        XCTAssertEqual(names(outcome).first, "二条城", "同じころの所が先")
    }

    /// 時刻の近い順。札の絵は、そこで撮った時刻のいちばん近い写真。別の日の写真は使わない
    func testPlacesAreOrderedByTimeWithThePersonsOwnPhoto() async throws {
        let other = LibraryShot(id: "old", date: morning.addingTimeInterval(-3 * 86_400), lat: 43.06, lng: 141.35)
        // 昼の写真より2時間半あと
        let item = photo(at: time(4, minutes: 150))
        let outcome = await (try search(day() + [other])).find(for: item, in: [item], attaches: true)
        XCTAssertEqual(names(outcome), stops.map(\.name).reversed())
        XCTAssertEqual(outcome.found.map(\.photoId), stops.map { "\($0.name)-2" }.reversed())
        XCTAssertEqual(Set(outcome.found.map(\.source)), [.sameDay])
    }

    private func shot(_ at: Date?, _ coords: Photo.Coords? = nil, id: String? = nil) -> PhotoPlaceHints.Shot {
        .init(id: UUID(), coords: nil, hint: .init(exactCoords: coords, takenAt: at), photoId: id)
    }

    /// 一緒に選んだ写真の所は、時刻が分からなくても、日付が何年ずれていても入る。5か所で埋まっている日も1つは残す
    func testPhotosPickedTogetherCountWhateverTheirTime() {
        let mine = shot(Date(timeIntervalSince1970: 946_684_800)), there = Photo.Coords(lat: 34.35, lng: 130.89)
        let untimed = PhotoPlaceHints.dayPlaces(for: mine, in: [mine, shot(nil, there), shot(morning, kyoto, id: "k")], library: [],
                                                besides: nil, home: nil)
        XCTAssertEqual(untimed.map(\.coords), [there, kyoto])
        XCTAssertEqual(untimed.map(\.photoId), [nil, "k"])
        XCTAssertTrue(untimed.allSatisfy(\.isTogether))

        let today = shot(time(0))
        let full = PhotoPlaceHints.dayPlaces(for: today, in: [today, shot(nil, there)], library: day(), besides: nil, home: nil)
        XCTAssertEqual(full.count, PhotoPlaceHints.dayPlaceLimit)
        XCTAssertEqual(full.last?.coords, there)
        XCTAssertEqual(full.first?.coords, stops[0].coords)
        // ライブラリにも写真のある所は、iPhone の写真から分かった所
        let both = PhotoPlaceHints.dayPlaces(for: today, in: [today, shot(time(0), stops[0].coords)], library: day(), besides: nil, home: nil)
        XCTAssertEqual(both.first, .init(coords: stops[0].coords, exact: true, photoId: "渡月橋-0", isTogether: false))
    }

    /// 家の近くと、同じころの写真で決まった所は出さない
    func testHomeAndTheSameTimePlaceAreLeftOut() async throws {
        let mine = shot(time(0))
        let near = Photo.Coords(lat: stops[1].coords.lat + 0.02, lng: stops[1].coords.lng)
        let places = PhotoPlaceHints.dayPlaces(for: mine, in: [mine, shot(nil, near)], library: day(), besides: stops[0].coords, home: stops[1].coords)
        XCTAssertFalse(places.contains { TravelDistance.kilometers(from: $0.coords, to: stops[1].coords) <= LibraryTrips.nearHomeKm })
        XCTAssertFalse(places.map(\.coords).contains(stops[0].coords))
        XCTAssertTrue(places.map(\.coords).contains(stops[3].coords))
        let item = photo(at: time(4, minutes: 150))
        let outcome = await (try search(day(), home: stops[1].coords)).find(for: item, in: [item], attaches: true)
        XCTAssertFalse(names(outcome).contains("金閣寺"))
        XCTAssertTrue(names(outcome).contains("清水寺"))
    }

    // MARK: - 2. 名前を引く

    /// 地図に渡すのは丸めた位置だけ、同じ所は1回だけ。観光スポットで名前の付く所は聞かない
    func testMapsGetsRoundedCentersOnceAndOnlyForUnnamedPlaces() async throws {
        var asked: [Photo.Coords] = []
        let spots = [try spot("金閣寺", .init(lat: 35.04, lng: 135.73))]
        let finder = try search(day(), spots: spots, nearby: { center in asked.append(center); return [] })
        let item = photo(at: time(4, minutes: 150))
        let outcome = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(names(outcome), ["金閣寺"], "名前の分からない所は出さない")
        XCTAssertEqual(Set(asked.map(PhotoPlaceHints.cacheKey)).count, 4)
        XCTAssertEqual(asked.count, 4)
        XCTAssertEqual(asked, asked.map(PhotoPlaceHints.rounded), "丸める前の位置を渡した")
        _ = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(asked.count, 4, "同じ所を引き直した")
    }

    /// 間に合わない所だけを出さない。ほかの札は待たせず、全体を「調べ切れなかった」にもしない
    func testSlowPlaceIsDroppedAlone() async throws {
        let slow = PhotoPlaceHints.cacheKey(stops[1].coords)
        let finder = try search(day(), nearby: { [stops] center in
            if PhotoPlaceHints.cacheKey(center) == slow { try? await Task.sleep(nanoseconds: 20_000_000_000) }
            return Task.isCancelled ? nil : stops.filter { TravelDistance.kilometers(from: $0.coords, to: center) <= 1.5 }
                .map { NearbyPlace(name: $0.name, coords: $0.coords, kind: .sight) }
        })
        finder.dayLimit = 0.5
        let item = photo(at: time(4, minutes: 150))
        let outcome = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(names(outcome), ["伏見稲荷大社", "清水寺", "二条城", "渡月橋"])
        XCTAssertTrue(outcome.isComplete && outcome.missedDay)
    }

    /// オフ、許可が無い、時刻が分からないときは、ライブラリを読まない。同じ写真は1回だけ読む
    func testLibraryIsReadOnlyWhenAllowedAndOnce() async throws {
        var reads = 0, access = StoryCameraRules.LibraryAccess.denied
        let finder = try search(day(), access: { access }, read: { reads += 1 })
        let item = photo(at: time(1)), untimed = photo(2)
        let denied = await finder.find(for: item, in: [item], attaches: true)
        access = .limited
        let off = await finder.find(for: item, in: [item], attaches: false)
        _ = await finder.find(for: untimed, in: [untimed], attaches: true)
        XCTAssertTrue(denied.found.isEmpty && off.found.isEmpty)
        XCTAssertEqual(reads, 0)
        for _ in 0..<2 { _ = await finder.find(for: item, in: [item], attaches: true) }
        XCTAssertEqual(reads, 1)
        access = .authorized
        _ = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(reads, 2, "許可が広がったら読み直す")
    }

    /// 並びは、字 → 同じころ（2つまで）→ その日 → AI。その日の所が無ければ、同じころの所は削らない
    func testOrderAndSameTimeLimit() throws {
        func cards(_ names: [String], _ source: PlaceCandidate.Source) -> [PlaceCandidate] {
            names.map { PlaceCandidate(place: .nearby(.init(name: $0, coords: kyoto, kind: .sight)), source: source) }
        }
        let near = cards(["あ", "い", "う"], .sameTime), found = cards(["字"], .text) + near
        XCTAssertEqual(PlaceCandidates.adding(day: cards(["あ"], .sameDay), to: found), found)
        let all = PlaceCandidates.adding(day: cards(["う", "え"], .sameDay), to: found)
        XCTAssertEqual(all.map(\.name), ["字", "あ", "い", "う", "え"])
        XCTAssertEqual(all.filter { $0.source == .sameTime }.map(\.name), ["あ", "い"])
        XCTAssertEqual(PlaceCandidates.merged(all, cards(["A"], .ai)).last?.name, "A")
        XCTAssertEqual(PlaceCandidate.Source.sameDay.rawValue, 3, "下書きの控えに残る番号")
        // 出ている札は動かさない
        let more = PlaceCandidates.adding(cards(["え", "お"], .text), after: cards(["う", "え"], .sameDay))
        XCTAssertEqual(more.map(\.name), ["う", "え", "お"])
        XCTAssertEqual(more.map(\.source), [.sameDay, .text, .text])
    }

    // MARK: - 3. 画面

    private func card(_ name: String, _ source: PlaceCandidate.Source, photoId: String? = nil, together: Bool = false) -> PlaceCandidate {
        PlaceCandidate(place: .nearby(.init(name: name, coords: kyoto, kind: .sight, area: "京都府")), source: source, photoId: photoId, isTogether: together)
    }

    private func shown(_ model: UploadPlaceCandidatesModel, _ item: PendingPhoto) -> [String]? {
        guard case .cards(let cards, _) = model.area(for: item, attaches: true) else { return nil }
        return cards.map(\.name)
    }

    /// AI を待つ間もその日の札が出ていて、答えは後ろに足す。写真を見せるのは1回だけ
    func testDayCardsStayWhileAIThinksAndAnswersFollow() async throws {
        let model = UploadPlaceCandidatesModel(), item = photo()
        var asked = 0, notes: [PlaceCandidates.Outcome] = []
        await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
            find: { _ in .init(found: [self.card("渡月橋", .sameDay)]) }, answered: { outcome, _ in notes.append(outcome) },
            askAI: { _ in
                asked += 1
                XCTAssertEqual(self.shown(model, item), ["渡月橋"], "待つ間に札が無い")
                return .found([self.card("角島大橋", .ai)])
            }))
        XCTAssertEqual(shown(model, item), ["渡月橋", "角島大橋"])
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(notes.map { $0.found.map(\.name) }, [["渡月橋", "角島大橋"]])
        XCTAssertEqual(notes.first?.askedAI, true)
    }

    func testDayCardsStayWhenAICannotBeAsked() async throws {
        let model = UploadPlaceCandidatesModel(), item = photo()
        var answer = PlaceCandidates.AIAnswer.notAsked, asked = 0
        func look() async {
            await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
                find: { _ in .init(found: [self.card("渡月橋", .sameDay)]) }, askAI: { _ in asked += 1; return answer }))
        }
        await look()
        XCTAssertEqual(shown(model, item), ["渡月橋"])
        await look()
        XCTAssertEqual(asked, 1, "同じ回で頼み直した")
        // 休みが明けた: 札を出したまま続きを探す
        answer = .found([card("角島大橋", .ai)])
        model.lookAgain()
        XCTAssertEqual(shown(model, item), ["渡月橋"])
        await look()
        XCTAssertEqual(shown(model, item), ["渡月橋", "角島大橋"])
        model.lookAgain()
        await look()
        XCTAssertEqual(asked, 2, "答えの来た写真を、また頼んだ")
    }

    /// AI を待つ間に探す回が止まっても（打ち終わった、写真を足した）、次の回で続きを頼む
    func testStoppedWhileAskingContinuesNextTime() async throws {
        let model = UploadPlaceCandidatesModel(), item = photo()
        var asked = 0
        let finder = UploadPlaceCandidatesModel.Finder(find: { _ in .init(found: [self.card("渡月橋", .sameDay)]) }, askAI: { _ in
            asked += 1
            if asked == 1 { try? await Task.sleep(nanoseconds: 20_000_000_000) }
            return .found([self.card("角島大橋", .ai)])
        })
        let first = Task { await model.refresh(shown: [item], in: [item], attaches: true, using: finder) }
        for _ in 0..<2_000 where asked == 0 { try await Task.sleep(nanoseconds: 1_000_000) }
        first.cancel()
        await first.value
        await model.refresh(shown: [item], in: [item], attaches: true, using: finder)
        XCTAssertEqual(shown(model, item), ["渡月橋", "角島大橋"])
    }

    /// 打っている間に届いた答えは、打ち終わってから後ろに足す
    func testAnswerWaitsWhileTyping() async throws {
        let model = UploadPlaceCandidatesModel(), item = photo()
        var typing = false
        await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
            find: { _ in .init(found: [self.card("渡月橋", .sameDay)]) },
            askAI: { _ in typing = true; return .found([self.card("角島大橋", .ai)]) }, isTyping: { typing }))
        XCTAssertEqual(shown(model, item), ["渡月橋"])
        model.showLate(in: [item])
        XCTAssertEqual(shown(model, item), ["渡月橋", "角島大橋"])
    }

    /// その日の札しか無い写真も、許可が広がったら探し直す（札は出したまま）。撮影地を入れた写真は探し直さない
    func testWiderAccessLooksAgainBehindTheDayCards() async throws {
        let model = UploadPlaceCandidatesModel(), item = photo()
        var access = StoryCameraRules.LibraryAccess.limited, looked = 0
        func look(_ item: PendingPhoto) async {
            await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
                find: { _ in
                    looked += 1
                    return .init(found: [self.card("渡月橋", .sameDay)] + (access == .authorized ? [self.card("金閣寺", .sameTime)] : []))
                }, libraryAccess: { access }))
        }
        await look(item)
        model.lookAgain(access: .limited, in: [item])
        await look(item)
        XCTAssertEqual(looked, 1)
        access = .authorized
        var filled = item
        filled.location = "渡月橋"
        model.lookAgain(access: access, in: [filled])
        await look(filled)
        XCTAssertEqual(looked, 1, "撮影地を入れた写真を探し直した")
        model.lookAgain(access: access, in: [item])
        XCTAssertEqual(shown(model, item), ["渡月橋"], "札を下げた")
        await look(item)
        XCTAssertEqual(shown(model, item), ["渡月橋", "金閣寺"])
        model.lookAgain(access: access, in: [item])
        await look(item)
        XCTAssertEqual(looked, 2)
    }

    /// 下書きの間に見つけたその日の札: 開いたらすぐ出す。AI に頼めるなら続きを探し、見せてあったら探し直さない
    func testSavedDayCardsAreShownAndContinued() async throws {
        let day = card("渡月橋", .sameDay, photoId: "p", together: true)
        let saved = DraftPlaceStore.Place(day)
        XCTAssertEqual(saved.candidate(spots: [:])?.photoId, "p")
        XCTAssertEqual(saved.candidate(spots: [:])?.isTogether, true)
        XCTAssertEqual(DraftPlaceStore.Record(places: [saved], libraryBreadth: 1).settledPlaces(for: .limited), [saved])
        XCTAssertNil(DraftPlaceStore.Record(places: [saved], libraryBreadth: 1).settledPlaces(for: .authorized))
        for seen in [true, false] {
            let model = UploadPlaceCandidatesModel(), item = photo()
            var looked = 0
            for _ in 0..<2 {
                await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
                    find: { _ in looked += 1; return .init(found: [day]) }, saved: { _ in [saved] }, restore: { _ in [day] },
                    askAI: { _ in .found([self.card("角島大橋", .ai)]) }, canAskAI: { true }, savedAskedAI: { _ in seen },
                    savedBreadth: { _ in 2 }, libraryAccess: { .authorized }))
            }
            XCTAssertEqual(looked, seen ? 0 : 1)
            XCTAssertEqual(shown(model, item), seen ? ["渡月橋"] : ["渡月橋", "角島大橋"])
        }
    }

    /// 許可の無い iPhone で開いた下書きでは、札の絵に本人の写真を使わない（読みに行くと、許可の窓が勝手に出る）
    func testSavedCardsDoNotTouchTheLibraryWithoutAccess() async throws {
        let day = card("渡月橋", .sameDay, photoId: "p")
        for access in [StoryCameraRules.LibraryAccess.notDetermined, .authorized] {
            let model = UploadPlaceCandidatesModel(), item = photo()
            await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
                find: { _ in .init(found: []) }, saved: { _ in [.init(day)] }, restore: { _ in [day] }, savedBreadth: { _ in 2 },
                libraryAccess: { access }))
            guard case .cards(let cards, _) = model.area(for: item, attaches: true) else { return XCTFail("札が無い") }
            XCTAssertEqual(cards.map(\.photoId), [access == .authorized ? "p" : nil])
        }
    }

    /// その日の所を引き切れなかった写真は、AI が「無い」と答えても、あとで探し直す。下書きにも探し終えたと残さない
    func testMissedDayIsLookedUpAgain() async throws {
        let model = UploadPlaceCandidatesModel(), item = photo()
        var missed = true, notes: [PlaceCandidates.Outcome] = []
        func look() async {
            await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
                find: { _ in .init(found: missed ? [] : [self.card("渡月橋", .sameDay)], missedDay: missed) },
                answered: { outcome, _ in notes.append(outcome) }, askAI: { _ in .found([]) }, libraryAccess: { .authorized }))
        }
        await look()
        XCTAssertNil(shown(model, item))
        missed = false
        model.lookAgain()
        await look()
        XCTAssertEqual(shown(model, item), ["渡月橋"])
        XCTAssertEqual(notes.map(\.breadthToKeep), [-1, 2])
        // 許可の無い人の写真（一緒に選んだ写真の所）も、引き切れなかった回は探し直す
        XCTAssertNil(DraftPlaceStore.Record(places: [], libraryBreadth: -1).settledPlaces(for: .denied))
        XCTAssertEqual(PlaceCandidates.Outcome(found: [card("字", .text)], libraryBreadth: 2, missedDay: true).breadthToKeep, 2)
    }

    /// 観光スポットの一覧を読めない回も、地図で名前の付く所は出す。ただし、引き切れたとは言わない
    func testUnreadSpotIndexIsNotAFinishedSearch() async throws {
        let item = photo(at: time(4, minutes: 150))
        let outcome = await (try search(day(), spots: [])).find(for: item, in: [item], attaches: true)
        XCTAssertEqual(names(outcome).first, "伏見稲荷大社")
        XCTAssertTrue(outcome.missedDay)
    }

    /// 足した写真を、静かに探し直す写真より先に探す
    func testNewPhotoDoesNotWaitBehindQuietOnes() async throws {
        let model = UploadPlaceCandidatesModel(), old = [photo(1), photo(2)], new = photo(3)
        var looked: [UUID] = []
        func look(_ items: [PendingPhoto]) async {
            await model.refresh(shown: items, in: items, attaches: true, using: .init(find: { item in
                looked.append(item.id)
                return .init(found: [self.card("渡月橋", .sameDay)])
            }))
        }
        await look(old)
        looked = []
        await look(old + [new])
        XCTAssertEqual(looked, [new.id] + old.map(\.id))
    }

    // MARK: - 4. 言葉

    func testLineTellsWhereTheCardsCameFrom() {
        func line(_ cards: PlaceCandidate...) -> String { PlaceCandidateText.found(query: "", from: .init(cards)) }
        let library = L("iPhone の写真から見つけた候補です。合えば押してください", "Places found from your iPhone photos. Tap one if it\u{2019}s right.")
        let mixed = L("写真から見つけた候補です。合えば押してください", "Places found from your photo. Tap one if it\u{2019}s right.")
        XCTAssertEqual(line(card("a", .sameTime), card("b", .sameDay, together: true)), library)
        XCTAssertEqual(line(card("a", .text), card("b", .sameDay)), mixed)
        XCTAssertEqual(line(card("a", .sameDay), card("b", .ai)), mixed, "AI だけではないのに、AI が選んだと言った")
        XCTAssertEqual(line(card("a", .sameTime, together: true), card("b", .sameDay, together: true)),
                       L("一緒に選んだ写真から見つけた候補です。合えば押してください",
                         "Places found from the photos you picked together. Tap one if it\u{2019}s right."))
        XCTAssertEqual(line(card("a", .ai)), PlaceCandidateText.found(query: "", from: .ai))
    }

    /// 「見つかりませんでした」は探し終えた写真だけ。圏外、時間切れ、その日の所を引き切れなかった写真では言わない
    func testNotFoundIsSaidOnlyAfterTheSearchEnds() async throws {
        let cases: [(PlaceCandidates.Outcome, Bool)] = [
            (.init(found: []), true), (.init(found: [], isComplete: false), false), (.init(found: [], missedDay: true), false),
            (.init(found: [card("渡月橋", .sameDay)]), false),
        ]
        for (outcome, says) in cases {
            let model = UploadPlaceCandidatesModel(), item = photo()
            XCTAssertFalse(model.isNotFound(item, attaches: true), "探す前に言った")
            await model.refresh(shown: [item], in: [item], attaches: true, using: .init(find: { _ in outcome }))
            XCTAssertEqual(model.isNotFound(item, attaches: true), says)
            XCTAssertFalse(model.isNotFound(item, attaches: false))
        }
        func status(_ notFound: Bool, location: String = "") -> UploadPlaceStatus {
            .of(location: location, photoPlaceName: nil, photoHasCoords: false, attaches: true, clearedByUser: false, isNotFound: notFound)
        }
        XCTAssertEqual(status(true).line, L("撮影地が見つかりませんでした。入れてください", "We couldn\u{2019}t find the place. Please add it."))
        XCTAssertTrue(status(true).showsChips && status(true).showsRecentChips, "最近使った撮影地が消えた")
        XCTAssertEqual(status(false), .needsPlace)
        XCTAssertEqual(status(true, location: "京都"), .none)
    }
}
