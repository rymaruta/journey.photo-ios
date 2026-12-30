import XCTest
@testable import JourneyPhoto

/// 1枚選ぶ、1枚決めたらほかの写真に効かせる（2026-12-30）。固定したいのは:
///  1. 1枚決めたら、カメラの時計が何時間ずれていても、残りの写真ではその日の正しい所が先頭に来る。日付が違うときは、1枚選べば同じになる
///  2. 効くのは同じ投稿の、同じ機種の、撮影地が空の写真だけ。撮影地は入れない。「変える」で元に戻る
///  3. 選んだ写真の近くの札が出る。出ないときは、理由を分けて言う
///  4. 許可を聞くのは、まだ聞いていない人がボタンを押したときだけ。AI に見せる回数は増えない
@MainActor
final class PlaceChoiceTests: XCTestCase {

    // MARK: - 見本

    private let stops: [(name: String, coords: Photo.Coords)] = [
        ("渡月橋", .init(lat: 35.0131, lng: 135.6778)), ("金閣寺", .init(lat: 35.0394, lng: 135.7292)),
        ("二条城", .init(lat: 35.0142, lng: 135.7481)), ("清水寺", .init(lat: 34.9949, lng: 135.7850)),
        ("伏見稲荷大社", .init(lat: 34.9671, lng: 135.7727)),
    ]
    private let morning = Date(timeIntervalSince1970: 1_800_000_000)

    private func time(_ stop: Int, minutes: Double = 0) -> Date { morning.addingTimeInterval(Double(stop) * 7200 + minutes * 60) }

    private func day() -> [LibraryShot] {
        stops.enumerated().flatMap { stop, place in
            (0..<3).map { LibraryShot(id: "\(place.name)-\($0)", date: time(stop, minutes: Double($0)), lat: place.coords.lat, lng: place.coords.lng) }
        }
    }

    private func photo(at date: Date?, camera: String? = "Canon EOS R6", exact: Bool = false) -> PendingPhoto {
        var prepared = ImagePreparer.Prepared(data: Data(UUID().uuidString.utf8), fileName: "a.jpg", contentType: "image/jpeg",
                                              exif: camera.map { ExifFields(camera: $0) }, coords: nil, takenOn: nil)
        prepared.placeHint = PhotoPlaceHint(takenAt: date, takenAtIsExact: exact)
        return PendingPhoto(prepared: prepared)
    }

    /// 5か所で1枚ずつ、iPhone の10分後に撮った写真。カメラの時計は `clock` 秒進んでいる
    private func trip(clock: TimeInterval) -> [PendingPhoto] {
        stops.indices.map { photo(at: time($0, minutes: 10).addingTimeInterval(clock)) }
    }

    /// 投稿画面の代わり（写真と、候補の持ち物と、探す係）
    @MainActor
    private final class Screen {
        let model = UploadPlaceCandidatesModel()
        let search: PlaceCandidateSearch
        var items: [PendingPhoto]
        var attaches = true
        var asksAI = false
        var answers: [UUID: PlaceCandidates.Outcome] = [:]

        init(_ items: [PendingPhoto], _ search: PlaceCandidateSearch) {
            self.items = items
            self.search = search
        }

        var finder: UploadPlaceCandidatesModel.Finder {
            let items = items, attaches = attaches
            return .init(find: { await self.search.find(for: $0, in: items, attaches: attaches) },
                         answered: { self.answers[$1] = $0 },
                         askAI: asksAI ? { await self.search.askAI(for: $0, in: items) } : nil,
                         canAskAI: { self.asksAI },
                         clockShift: { self.search.hints.clockShift(for: $0) },
                         day: { await self.search.day(for: $0, in: items, includesNear: $1) })
        }

        func look() async { await model.refresh(shown: items, in: items, attaches: attaches, using: finder) }

        func cards(_ index: Int) -> [PlaceCandidate] {
            guard case .cards(let cards, _) = model.area(for: items[index], attaches: attaches) else { return [] }
            return cards
        }
        func names(_ index: Int) -> [String] { cards(index).map(\.name) }

        func pick(_ name: String, _ index: Int) async throws {
            let card = try XCTUnwrap(cards(index).first { $0.name == name }, "\(name) の札が無い: \(names(index))")
            let item = items[index]
            model.notePicked(card, for: item)
            items[index].location = card.name
            items[index].pickedCoords = card.coords
            await model.learnClock(from: card, for: item, in: { self.items }, hints: search.hints)
            await look()
        }

        func undo(_ index: Int) async {
            model.undoPick(&items[index])
            model.forgetClock(of: items[index], in: items, hints: search.hints)
            await look()
        }

        func choose(_ index: Int, _ read: PlaceCandidates.ChosenRead) async {
            await model.choose(for: items[index], in: { self.items }, attaches: { self.attaches }, search: search, using: finder) { read }
            await look()
        }
    }

    private var asked: [Photo.Coords] = []
    private var isOffline = false

    private func search(_ library: [LibraryShot], access: StoryCameraRules.LibraryAccess = .authorized, hasSpots: Bool = true,
                        ai: @escaping () -> Void = {}) throws -> PlaceCandidateSearch {
        let row: [String: Any] = ["spotId": "sp", "slug": "tsunoshima", "name": "角島大橋", "stage": "published",
                                  "coords": ["lat": 34.35, "lng": 130.89]]
        let spots = try hasSpots ? [JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))] : []
        func around(_ date: Date, _ window: TimeInterval) -> [LibraryShot] { library.filter { abs($0.date.timeIntervalSince(date)) <= window } }
        let hints = UploadPlaceHintsModel(
            findNearby: { [stops] center in
                self.asked.append(center)
                return self.isOffline ? nil : stops.filter { TravelDistance.kilometers(from: $0.coords, to: center) <= 1.5 }
                    .map { NearbyPlace(name: $0.name, coords: $0.coords, kind: .sight, area: "京都府") }
            },
            libraryCoordsNear: { date in
                PhotoPlaceHints.placeAt(date, among: around(date, PhotoPlaceHints.stayWindow).map { ($0.date, $0.coords!) })
            },
            libraryShots: { around($0, PhotoPlaceHints.dayWindow) }, home: { nil }, libraryAccess: { access })
        return PlaceCandidateSearch(sources: .init(readLines: { _ in [] }, spots: { spots }, catalog: { .init(index: spots, aliases: [:], offices: []) },
                                                   ai: { _, _ in ai(); return [] }), hints: hints)
    }

    private func taught(_ stop: Int, id: String? = nil) -> PlaceCandidates.ChosenRead {
        .photo(.init(coords: stops[stop].coords, takenAt: time(stop), photoId: id))
    }

    // MARK: - 1. 時計のずれ

    /// 1枚目に決めるのがどの写真でも、残り4枚の先頭が正しい所になる。
    /// 2時間進んだカメラの最後の写真と、2時間遅れたカメラの最初の写真だけは別（`testOneMorePickSettlesAnUnclearClock`）
    func testOnePickPutsTheRightPlaceFirstOnTheRest() async throws {
        for hours in [0.0, 1, -1, 2, -2, 7, -8, 9] {
            for picked in [0, 2, 4] where (hours, picked) != (2, 4) && (hours, picked) != (-2, 0) {
                let screen = Screen(trip(clock: hours * 3600), try search(day()))
                await screen.look()
                try await screen.pick(stops[picked].name, picked)
                for stop in stops.indices where stop != picked {
                    XCTAssertEqual(screen.names(stop).first, stops[stop].name, "\(hours)時間、\(picked)を決めた: \(screen.names(stop))")
                    XCTAssertEqual(screen.items[stop].location, "", "撮影地を入れた")
                }
            }
        }
    }

    /// 残りの4枚がどれも iPhone の写真のすぐあとの時刻なら、時計が2時間ずれたのか、合っていてその場所に2時間居たのかは分からない。
    /// 合っている人の並びを崩さない。ずれている人は、もう1枚決めれば残りも直る
    func testOneMorePickSettlesAnUnclearClock() async throws {
        for (hours, first, second) in [(2.0, 4, 0), (-2, 0, 3)] {
            let screen = Screen(trip(clock: hours * 3600), try search(day()))
            await screen.look()
            let before = stops.indices.map(screen.names)
            try await screen.pick(stops[first].name, first)
            for stop in stops.indices where stop != first { XCTAssertEqual(screen.names(stop), before[stop], "合っているかもしれない並びを動かした") }
            try await screen.pick(stops[second].name, second)
            for stop in stops.indices where stop != first && stop != second {
                XCTAssertEqual(screen.names(stop).first, stops[stop].name, "\(hours)時間")
            }
        }
    }

    /// 🔴 時計の合ったカメラ: iPhone で1枚撮った所にしばらく居ただけで、ほかの写真の並びを動かさない
    func testLongStayIsNotAWrongClock() async throws {
        func phone(_ stop: Int, _ minutes: Double) -> LibraryShot {
            LibraryShot(id: "\(stop)", date: time(0, minutes: minutes), lat: stops[stop].coords.lat, lng: stops[stop].coords.lng)
        }
        // 着いてすぐ iPhone で1枚。カメラは、1か所目に3時間居たあとと、3か所目に着いたとき。2か所目に着く直前（iPhone は着いてから）も
        for (lead, minutes) in [(0, 180.0), (2, 330)] {
            let screen = Screen([photo(at: time(0, minutes: minutes)), photo(at: time(0, minutes: 425))],
                                try search([phone(0, 0), phone(1, 240), phone(2, 420)]))
            await screen.look()
            let before = screen.names(1)
            XCTAssertEqual(before.first, "二条城")
            try await screen.pick(stops[lead].name, 0)
            XCTAssertEqual(screen.names(1), before)
        }
    }

    /// iPhone で朝から晩まで撮る人は、ほかの写真の時刻にいつも iPhone の写真がある。よその場所に居た時刻の写真を1枚決めれば、残りも直る
    func testOnePickIsEnoughWhenThePhoneIsUsedAllDay() async throws {
        let hotel = Photo.Coords(lat: 34.9858, lng: 135.7588)
        var library = [-120.0, -100, -80, 600, 620, 640].map { LibraryShot(id: "h\($0)", date: time(0, minutes: $0), lat: hotel.lat, lng: hotel.lng) }
        for stop in stops.indices {
            library += stride(from: 0.0, through: 50, by: 10).map {
                LibraryShot(id: "\(stop)-\($0)", date: time(stop, minutes: $0), lat: stops[stop].coords.lat, lng: stops[stop].coords.lng)
            }
        }
        for hours in [0.0, 2, -2] {
            let screen = Screen(trip(clock: hours * 3600), try search(library))
            await screen.look()
            try await screen.pick(stops[2].name, 2)
            for stop in stops.indices where stop != 2 { XCTAssertEqual(screen.names(stop).first, stops[stop].name, "\(hours)時間") }
        }
    }

    /// 間違えて押した候補を字で消し、近くに iPhone の写真が無い候補を選び直したら、間違いから読んだずれは残らない
    func testPickingAgainForgetsTheOldClock() async throws {
        let screen = Screen(trip(clock: 7 * 3600), try search(day()))
        await screen.look()
        let before = stops.indices.map(screen.names)
        try await screen.pick("渡月橋", 0)
        XCTAssertNotEqual(screen.names(3), before[3], "前提: ずれを読んだ")
        screen.items[0].location = ""
        let far = PlaceCandidate(place: .nearby(.init(name: "角島大橋", coords: .init(lat: 34.35, lng: 130.89), kind: .sight)), source: .ai)
        let item = screen.items[0]
        screen.model.notePicked(far, for: item)
        screen.items[0].location = far.name
        await screen.model.learnClock(from: far, for: item, in: { screen.items }, hints: screen.search.hints)
        await screen.look()
        for stop in 1...4 { XCTAssertEqual(screen.names(stop), before[stop]) }
    }

    /// 日付が違うカメラ: 札に正しい所が無いので、1枚選んで決める。残りは選ばなくても当たる
    func testWrongDateNeedsOnlyOneChosenPhoto() async throws {
        let clocks: [TimeInterval] = [86_400, -86_400, 946_684_800 - time(0).timeIntervalSince1970]
        for clock in clocks {
            let screen = Screen(trip(clock: clock), try search(day()))
            await screen.look()
            await screen.choose(1, taught(1))
            XCTAssertEqual(screen.names(1), ["金閣寺"])
            XCTAssertEqual(screen.items[1].location, "", "選んだだけで撮影地を入れた")
            try await screen.pick("金閣寺", 1)
            for stop in stops.indices where stop != 1 {
                XCTAssertEqual(screen.names(stop).first, stops[stop].name, "\(clock)秒: \(screen.names(stop))")
            }
        }
    }

    func testClockShiftRule() {
        func shift(_ minutes: Double, at stop: Int, others: [Double] = [], chosen: PhotoPlaceHints.ChosenPhoto? = nil, library: [LibraryShot]? = nil) -> Double? {
            PhotoPlaceHints.clockShift(takenAt: time(0, minutes: minutes), at: stops[stop].coords, km: 1, library: library ?? day(),
                                       others: others.map { time(0, minutes: $0) }, chosen: chosen)
                .map { $0 / 60 }
        }
        let stay = [-60.0, 50].map { LibraryShot(id: "s", date: time(0, minutes: $0), lat: stops[0].coords.lat, lng: stops[0].coords.lng) }
        XCTAssertEqual(shift(0, at: 0, library: stay), 0, "居た間")
        XCTAssertEqual(shift(20, at: 0), 0, "少しあとに撮るのはふつう")
        XCTAssertEqual(shift(300, at: 0), -298, "いちばん近い写真との差")
        XCTAssertEqual(shift(-60, at: 1), 180)
        XCTAssertNil(shift(0, at: 0, library: []))
        // 朝と夕方の2回行った所: 間の時刻は、居た間ではない
        let evening = LibraryShot(id: "e", date: time(0, minutes: 600), lat: stops[0].coords.lat, lng: stops[0].coords.lng)
        XCTAssertEqual(shift(500, at: 0, others: [30, 260], library: day() + [evening]), 0, "どちらとも読める")
        XCTAssertEqual(shift(500, at: 0, others: [20, 140], library: day() + [evening]), 0, "ほかの写真の時計は合っている")
        XCTAssertEqual(shift(500, at: 0, others: [-90, 400], library: day() + [evening]), 100, "ほかの写真も同じだけずれている")
        XCTAssertEqual(shift(300, at: 0, others: [120, 240]), 0, "前も後ろもよその場所でも、ほかの写真の時計は合っている")
        // 選んだ1枚: 日付が違えばその差、同じ日なら、その場所のほかの写真と一緒に見る
        let photo = PhotoPlaceHints.ChosenPhoto(coords: stops[0].coords, takenAt: time(0))
        XCTAssertEqual(shift(3000, at: 0, chosen: photo), -3000)
        XCTAssertEqual(shift(300, at: 0, chosen: photo), -298)
        XCTAssertEqual(shift(300, at: 0, chosen: photo, library: []), 0, "同じ日の別の時刻に、そこで撮っただけ")
        XCTAssertNil(shift(365 * 1440, at: 0, chosen: photo), "去年の写真を選んだだけで、カメラの日付を1年戻した")
        XCTAssertNil(shift(300, at: 0, chosen: .init(coords: stops[0].coords, takenAt: nil), library: []))
    }

    // MARK: - 2. 効く写真

    /// ほかの機種、iPhone、機種の分からない写真、撮影地を入れた写真の札は動かさない
    func testOnlyBlankPhotosOfTheSameCameraMove() async throws {
        let clock = 7 * 3600.0
        var items = trip(clock: clock)
        items += ["NIKON Z 6", nil].map { photo(at: time(3).addingTimeInterval(clock), camera: $0) }
        items[4].location = "伏見稲荷大社"
        let screen = Screen(items, try search(day()))
        await screen.look()
        let before = items.indices.map(screen.names)
        try await screen.pick("渡月橋", 0)
        XCTAssertNotEqual(screen.names(3), before[3])
        XCTAssertEqual(screen.names(5), before[5])
        XCTAssertEqual(screen.names(6), before[6])
        XCTAssertEqual(screen.items.map(\.location), ["渡月橋", "", "", "", "伏見稲荷大社", "", ""])

        // iPhone の時計は合っている。離れた時刻に撮っただけ
        let phones = Screen(stops.indices.map { photo(at: time($0, minutes: 100), camera: "Apple iPhone 16 Pro") }, try search(day()))
        await phones.look()
        let shown = phones.names(3)
        try await phones.pick("渡月橋", 0)
        XCTAssertEqual(phones.names(3), shown)
    }

    /// 直した時刻は「確か」にしない（確かな位置だけが、写真の字の場所を消せる）
    func testCorrectedTimeIsNotExact() async throws {
        let items = [0, 1].map { photo(at: time($0, minutes: 10).addingTimeInterval(7 * 3600), exact: true) }
        let screen = Screen(items, try search(day()))
        await screen.look()
        XCTAssertEqual(screen.search.hints.shot(items[1]).hint?.takenAtIsExact, true)
        try await screen.pick("渡月橋", 0)
        let shot = screen.search.hints.shot(items[1])
        XCTAssertEqual(shot.hint?.takenAtIsExact, false)
        await screen.search.hints.refresh(wanted: [items[1]], in: items, attaches: true)
        XCTAssertEqual(screen.search.hints.center(for: items[1], in: items, attaches: true)?.coords, stops[1].coords, "ずれた時刻で見つけた位置が残った")
        XCTAssertLessThan(abs(try XCTUnwrap(shot.hint?.takenAt).timeIntervalSince(time(1))), 15 * 60)
    }

    /// 「変える」でずれも消え、ほかの写真の並びが戻る。ほかに決めた写真があれば、そのずれは残る
    func testChangeForgetsTheClock() async throws {
        let screen = Screen(trip(clock: 7 * 3600), try search(day()))
        await screen.look()
        let before = stops.indices.map(screen.names)
        try await screen.pick("渡月橋", 0)
        XCTAssertNotEqual(screen.names(1), before[1])
        await screen.undo(0)
        XCTAssertEqual(stops.indices.map(screen.names), before)

        try await screen.pick("渡月橋", 0)
        try await screen.pick("金閣寺", 1)
        await screen.undo(0)
        XCTAssertEqual(screen.names(3).first, "清水寺", "2枚目から分かったずれまで消した")
        await screen.undo(1)
        XCTAssertEqual(screen.names(3), before[3])
    }

    /// 1つも無かった写真は、直した時刻で探し直す。もう AI に見せた写真は、見せ直さない
    func testEmptyPhotosAreSearchedAgainWithoutAskingAIAgain() async throws {
        var asks = 0
        // 1枚目の日だけ iPhone の写真があり、カメラは2日ずれている
        let screen = Screen(trip(clock: 48 * 3600), try search(day(), ai: { asks += 1 }))
        screen.asksAI = true
        await screen.look()
        XCTAssertTrue(screen.model.foundNothing(for: screen.items[2], attaches: true))
        XCTAssertEqual(asks, 5)
        await screen.choose(0, taught(0))
        try await screen.pick("渡月橋", 0)
        XCTAssertEqual(screen.names(2).first, "二条城")
        XCTAssertEqual(asks, 5, "写真を AI に見せ直した")
    }

    /// 並べ直している途中で止められても、次の回で続ける
    func testStoppedRearrangingContinues() async throws {
        let screen = Screen(trip(clock: 7 * 3600), try search(day()))
        await screen.look()
        let card = try XCTUnwrap(screen.cards(0).first { $0.name == "渡月橋" }), item = screen.items[0]
        screen.model.notePicked(card, for: item)
        screen.items[0].location = card.name
        await screen.model.learnClock(from: card, for: item, in: { screen.items }, hints: screen.search.hints)
        var slow = screen.finder, started = false
        slow.day = { _, _ in started = true; try? await Task.sleep(nanoseconds: 20_000_000_000); return [] }
        let first = Task { await screen.model.refresh(shown: screen.items, in: screen.items, attaches: true, using: slow) }
        for _ in 0..<2_000 where !started { try await Task.sleep(nanoseconds: 1_000_000) }
        first.cancel()
        await first.value
        await screen.look()
        XCTAssertEqual(screen.names(3).first, "清水寺")
    }

    // MARK: - 3. 1枚選ぶ

    /// 許可の無い人: 選んだ写真の近くが札になり、ほかの写真にも加わる。地図に渡すのは丸めた位置だけ
    func testChosenPhotoGivesCardsWithoutLibraryAccess() async throws {
        let screen = Screen([photo(at: time(0)), photo(at: nil, camera: nil)], try search(day(), access: .denied))
        await screen.look()
        XCTAssertEqual(screen.names(0), [])
        await screen.choose(0, taught(3))
        XCTAssertEqual(screen.names(0), ["清水寺"])
        XCTAssertEqual(PlaceCandidateText.found(query: "", from: .init(screen.cards(0))),
                       L("選んだ写真の近くの場所です。合えば押してください", "Places near the photo you picked. Tap one if it\u{2019}s right."))
        XCTAssertEqual(screen.names(1), ["清水寺"])
        XCTAssertEqual(screen.cards(1).map(\.source), [.sameDay])
        XCTAssertEqual(screen.answers[screen.items[0].id]?.found.map(\.name), ["清水寺"], "下書きに残らない")
        XCTAssertEqual(asked, asked.map(PhotoPlaceHints.rounded), "丸める前の位置を渡した")
        // 選び直したら、その写真の札だけになる
        await screen.choose(0, taught(1))
        XCTAssertEqual(screen.names(0), ["金閣寺"])
        XCTAssertEqual(screen.names(1), ["清水寺", "金閣寺"], "ほかの写真に出ている札を動かした")
    }

    /// その日の所で5つ埋まっている写真にも、選んだ写真の所は加わる
    func testChosenPlaceIsAddedToAFullDay() async throws {
        let there = PhotoPlaceHints.ChosenPhoto(coords: .init(lat: 34.35, lng: 130.89), takenAt: nil, photoId: "p")
        var other = PhotoPlaceHints.Shot(id: UUID(), coords: nil, hint: .init(takenAt: time(2)))
        other.chosen = there
        let mine = PhotoPlaceHints.Shot(id: UUID(), coords: nil, hint: .init(takenAt: time(2)))
        let places = PhotoPlaceHints.dayPlaces(for: mine, in: [mine, other], library: day(), besides: nil, home: nil)
        XCTAssertEqual(places.count, PhotoPlaceHints.dayPlaceLimit)
        XCTAssertEqual(places.last, .init(coords: there.coords, exact: true, photoId: "p", isTogether: false))
        // 候補を探す位置も、選んだ写真が先
        let center = PhotoPlaceHints.center(for: other, in: [other], library: .init(coords: stops[0].coords, isSameTime: true), attaches: true)
        XCTAssertEqual(center, .init(coords: there.coords, exact: true, source: .chosen, isSure: true))
        XCTAssertNil(PhotoPlaceHints.center(for: other, in: [other], library: nil, attaches: false))
    }

    /// 札が出なかった理由を分けて言う。前から出ている札は残す
    func testReasonsWhenNothingIsShown() async throws {
        func note(_ read: PlaceCandidates.ChosenRead, access: StoryCameraRules.LibraryAccess = .denied, offline: Bool = false) async throws -> (String?, [String]) {
            isOffline = false
            let screen = Screen([photo(at: time(0, minutes: 10))], try search(day(), access: access))
            await screen.look()
            isOffline = offline
            await screen.choose(0, read)
            return (screen.model.choiceNote(for: screen.items[0], attaches: true), screen.names(0))
        }
        let noPosition = L("選んだ写真に位置情報がありませんでした。別の写真を選んでください", "The photo you picked has no location. Please pick another one.")
        let away = PlaceCandidates.ChosenRead.photo(.init(coords: .init(lat: 20, lng: 160), takenAt: nil))
        let unread = L("近くの場所を読み込めませんでした。電波の良い所で、もう一度選んでください",
                       "Couldn\u{2019}t load nearby places. Please pick again where the signal is better.")
        var seen = try await note(.noPosition)
        XCTAssertEqual(seen.0, noPosition)
        seen = try await note(.noPosition, access: .authorized)
        XCTAssertEqual(seen.0, noPosition)
        XCTAssertFalse(seen.1.isEmpty, "出ていた札が消えた")
        seen = try await note(away)
        XCTAssertEqual(seen.0, L("近くの場所が見つかりませんでした。撮影地を入れてください", "We couldn\u{2019}t find a place nearby. Please add the place."))
        seen = try await note(away, offline: true)
        XCTAssertEqual(seen.0, unread)
        seen = try await note(.unreadable)
        XCTAssertEqual(seen.0, unread)
        XCTAssertEqual(PlaceCandidates.ChosenRead(PhotoPlaceHint(takenAt: morning), id: "a"), .noPosition)
        XCTAssertEqual(PlaceCandidates.ChosenRead(PhotoPlaceHint(exactCoords: stops[0].coords, takenAt: time(0)), id: "a"), taught(0, id: "a"))
    }

    /// 圏外で読めなかった1枚は、電波が戻ったら、選び直さなくても札になる
    func testOfflineChoiceRecovers() async throws {
        let screen = Screen([photo(at: time(0))], try search([]))
        await screen.look()
        isOffline = true
        await screen.choose(0, taught(0))
        XCTAssertNotNil(screen.model.choiceNote(for: screen.items[0], attaches: true))
        XCTAssertNil(screen.model.choiceNote(for: screen.items[0], attaches: false), "オフなのに、選び直してと言った")
        var typed = screen.items[0]
        typed.location = "京都"
        XCTAssertNil(screen.model.choiceNote(for: typed, attaches: true), "本人が書いたあとも言った")
        isOffline = false
        screen.model.lookAgain()
        await screen.look()
        XCTAssertEqual(screen.names(0), ["渡月橋"])
        XCTAssertEqual(screen.cards(0).map(\.source), [.chosen])
        XCTAssertNil(screen.model.choiceNote(for: screen.items[0], attaches: true))
    }

    /// 読んでいる間は薄い札。選び直したら前の1枚の答えは捨てる。オフにしたら地図に聞かない
    func testOnlyTheLatestChoiceCounts() async throws {
        let screen = Screen([photo(at: nil)], try search([]))
        await screen.look()
        let item = screen.items[0]
        var isFirstReady = false, started = false
        let first = Task {
            await screen.model.choose(for: item, in: { [item] }, attaches: { true }, search: screen.search, using: screen.finder) {
                started = true
                while !isFirstReady { try? await Task.sleep(nanoseconds: 1_000_000) }
                return self.taught(0)
            }
        }
        for _ in 0..<2_000 where !started { try await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertEqual(screen.model.area(for: item, attaches: true), .searching)
        XCTAssertEqual(screen.model.area(for: item, attaches: false), .plain)
        await screen.choose(0, taught(1))
        isFirstReady = true
        await first.value
        XCTAssertEqual(screen.names(0), ["金閣寺"])

        asked = []
        await screen.model.choose(for: item, in: { [item] }, attaches: { false }, search: screen.search, using: screen.finder) { self.taught(2) }
        XCTAssertEqual(asked, [])
        XCTAssertEqual(screen.names(0), ["金閣寺"])
    }

    /// 読んでいる間に欄が無くなったら（「1つの投稿」に切り替えた）、戻したときに薄い札のまま残らない。オフにしたら札を作らない
    func testChoiceEndsWhenTheFieldGoesAway() async throws {
        let screen = Screen([photo(at: nil)], try search([])), item = screen.items[0]
        await screen.look()
        var shown = [item]
        await screen.model.choose(for: item, in: { shown }, attaches: { true }, search: screen.search, using: screen.finder) {
            shown = []
            return self.taught(0)
        }
        XCTAssertEqual(screen.model.area(for: item, attaches: true), .plain, "探している札が残った")

        // 近くの場所を引いている間にオフにした
        var isOn = true
        await screen.model.choose(for: item, in: { [item] }, attaches: { defer { isOn = false }; return isOn }, search: screen.search,
                                  using: screen.finder) { self.taught(0) }
        XCTAssertEqual(screen.model.area(for: item, attaches: true), .plain)
        XCTAssertNil(screen.search.hints.chosen[item.id])
    }

    /// 選び直した写真の近くに何も無ければ、残っている札は前の写真の物。時計のずれも前の写真から読む
    func testFailedSecondChoiceKeepsTheFirstPhoto() async throws {
        let screen = Screen(trip(clock: 48 * 3600), try search(day()))
        await screen.look()
        await screen.choose(1, taught(1))
        await screen.choose(1, .photo(.init(coords: .init(lat: 20, lng: 160), takenAt: time(0).addingTimeInterval(-86_400))))
        XCTAssertEqual(screen.names(1), ["金閣寺"])
        // 圏外で選び直しても、もう答えの札がある写真は、電波が戻るたびに探し直さない
        isOffline = true
        await screen.choose(1, .photo(.init(coords: .init(lat: 21, lng: 161), takenAt: nil)))
        let key = screen.model.key(shown: screen.items, in: screen.items, attaches: true)
        screen.model.lookAgain()
        XCTAssertEqual(screen.model.key(shown: screen.items, in: screen.items, attaches: true), key)
        isOffline = false
        try await screen.pick("金閣寺", 1)
        XCTAssertEqual(screen.names(3).first, "清水寺", "札と違う写真からずれを読んだ")
    }

    /// 並べ直している間に届いた札を落とさない
    func testCardsArrivingWhileRearrangingStay() async throws {
        let screen = Screen(trip(clock: 7 * 3600), try search(day())), last = screen.items[4]
        let ai = PlaceCandidate(place: .nearby(.init(name: "角島大橋", coords: .init(lat: 34.35, lng: 130.89), kind: .sight)), source: .ai)
        // 5枚目の AI の答えは、待つ上限のあとで届く
        var isReady = false
        var slow = screen.finder
        slow.askAI = { item in
            guard item.id == last.id else { return .found([]) }
            while !isReady { try? await Task.sleep(nanoseconds: 1_000_000) }
            return .found([ai])
        }
        slow.find = { item in .init(found: item.id == last.id ? [PlaceCandidate(place: .nearby(.init(name: "渡月橋", coords: self.stops[0].coords, kind: .sight)), source: .sameDay)] : (await screen.finder.find(item)).found) }
        await screen.model.refresh(shown: screen.items, in: screen.items, attaches: true, aiLimit: 0.05, using: slow)
        let card = try XCTUnwrap(screen.cards(0).first { $0.name == "渡月橋" }), first = screen.items[0]
        screen.model.notePicked(card, for: first)
        screen.items[0].location = card.name
        await screen.model.learnClock(from: card, for: first, in: { screen.items }, hints: screen.search.hints)
        var next = screen.finder
        next.day = { item, isMoved in
            if item.id == last.id {
                isReady = true
                for _ in 0..<2_000 where !screen.names(4).contains("角島大橋") { try? await Task.sleep(nanoseconds: 1_000_000) }
            }
            return await screen.search.day(for: item, in: screen.items, includesNear: isMoved)
        }
        await screen.model.refresh(shown: screen.items, in: screen.items, attaches: true, using: next)
        XCTAssertEqual(screen.names(4).first, "伏見稲荷大社")
        XCTAssertTrue(screen.names(4).contains("角島大橋"), "あとから届いた札を消した: \(screen.names(4))")
    }

    /// AI を待っている間に1枚選んだら、遅れて届いた答えで札を動かさない
    func testLateAnswerDoesNotTouchTheChosenCards() async throws {
        let screen = Screen([photo(at: nil)], try search([])), item = screen.items[0]
        var isReady = false, started = false
        var slow = screen.finder
        slow.askAI = { _ in
            started = true
            while !isReady { try? await Task.sleep(nanoseconds: 1_000_000) }
            return .found([PlaceCandidate(place: .nearby(.init(name: "角島大橋", coords: self.stops[0].coords, kind: .sight)), source: .ai)])
        }
        let looking = Task { await screen.model.refresh(shown: [item], in: [item], attaches: true, using: slow) }
        for _ in 0..<2_000 where !started { try await Task.sleep(nanoseconds: 1_000_000) }
        await screen.model.choose(for: item, in: { [item] }, attaches: { true }, search: screen.search, using: screen.finder) { self.taught(1) }
        isReady = true
        await looking.value
        XCTAssertEqual(screen.names(0), ["金閣寺"])
        XCTAssertEqual(screen.answers[item.id]?.found.map(\.name), ["金閣寺"])
    }

    // MARK: - 4. 欄の下のボタン

    func testButtonAsksOnlyWhenNobodyAskedYet() async throws {
        let find = L("iPhone の写真から探す", "Search my iPhone photos"), choose = L("同じ場所で撮った写真を選ぶ", "Pick a photo taken at the same place")
        for access in [StoryCameraRules.LibraryAccess.authorized, .limited, .denied, .restricted] {
            XCTAssertEqual(PlaceCandidateText.findButton(access), choose)
            let screen = Screen([photo(at: time(0))], try search([], access: access))
            await screen.look()
            let opens = await screen.model.opensPicker(for: screen.items[0], access: access, in: { screen.items }, request: {
                XCTFail("もう答えた人に、また聞いた")
                return access
            })
            XCTAssertTrue(opens)
        }
        XCTAssertEqual(PlaceCandidateText.findButton(.notDetermined), find)
        for (answer, opens) in [(StoryCameraRules.LibraryAccess.denied, true), (.limited, false), (.authorized, false)] {
            let model = UploadPlaceCandidatesModel(), item = photo(at: time(0))
            await model.refresh(shown: [item], in: [item], attaches: true, using: .init(find: { _ in .init(found: []) }, libraryAccess: { .notDetermined }))
            let result = await model.opensPicker(for: item, access: .notDetermined, in: { [item] }, request: { answer })
            XCTAssertEqual(result, opens, "\(answer)")
            XCTAssertEqual(model.area(for: item, attaches: true), opens ? .plain : .searching)
        }
        // 機種変更で写した下書き（前の iPhone で全部の写真から探してある）: 許しても探し直す物が無いので、写真選びを開く
        let model = UploadPlaceCandidatesModel(), item = photo(at: time(0))
        await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
            find: { _ in .init(found: []) }, saved: { _ in [] }, savedBreadth: { _ in 2 }, libraryAccess: { .notDetermined }))
        let opens = await model.opensPicker(for: item, access: .notDetermined, in: { [item] }, request: { .authorized })
        XCTAssertTrue(opens, "押しても何も起きない")
    }
}
