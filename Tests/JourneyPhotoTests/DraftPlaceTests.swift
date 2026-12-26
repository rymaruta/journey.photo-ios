import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 下書きに入っている間に、写真の撮影地を裏で探しておく（2026-12-26 owner 採用）。固定したいのは:
///  1. 下書きの記録には触らない。控えが壊れても、前の版の下書きでも、今までどおり開ける
///  2. 探すのは、位置情報も撮影地も無い写真だけ。1枚ずつ、画面が落ち着いているときだけ
///  3. 探している間に下書きが消えた、直された、人が替わったら、答えを捨てる
///  4. 開くと候補が並び、下書きを消すと控えも消える
@MainActor
final class DraftPlaceTests: XCTestCase {

    private let defaults = UserDefaults(suiteName: "DraftPlaceTests.\(UUID().uuidString)")!
    nonisolated private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("DraftPlaceTests-\(UUID().uuidString)")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    // MARK: - 見本

    private func spot(_ slug: String, _ name: String, _ prefecture: String, lat: Double, lng: Double) throws -> OfficialSpot {
        let row: [String: Any] = ["spotId": "sp_\(slug)", "slug": slug, "name": name, "stage": "published",
                                  "region": ["prefecture": prefecture], "coords": ["lat": lat, "lng": lng]]
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func index() throws -> [OfficialSpot] {
        [try spot("tsunoshima", "角島大橋", "山口県", lat: 34.35, lng: 130.89),
         try spot("inari", "伏見稲荷大社", "京都府", lat: 34.97, lng: 135.77)]
    }

    private func store(_ id: String) -> UploadDraftStore {
        UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(id))
    }

    private func library() -> DraftLibrary {
        let library = DraftLibrary(defaults: defaults, directory: directory)
        library.now = { [now] in now }
        library.heldDraftIds = { [] }
        return library
    }

    private func item(location: String = "", coords: Photo.Coords? = nil) -> UploadDraftStore.Item {
        UploadDraftStore.Item(imageFile: "", fileName: "a.jpg", contentType: "image/jpeg", exif: nil,
                              latitude: coords?.lat, longitude: coords?.lng, takenOn: nil, dominantColor: nil,
                              title: "", caption: "", location: location, photoPlaceName: nil,
                              locationClearedByUser: false, pickedLatitude: nil, pickedLongitude: nil, recipe: nil)
    }

    @discardableResult
    private func save(_ items: [UploadDraftStore.Item], id: String = UUID().uuidString, onePost: Bool = false) -> String {
        let inputs = items.enumerated().map { UploadDraftStore.ItemInput(imageData: Data(repeating: UInt8($0 + 1), count: 32), item: $1) }
        let fields = UploadDraftStore.Draft(items: [], tagsText: "", category: "", published: true, audience: "everyone",
                                            song: nil, selectedAlbumId: nil, groupsAsOnePost: onePost,
                                            savedAt: UploadDraftStore.savedAtString(now))
        XCTAssertTrue(store(id).save(inputs, fields: fields, for: "a"))
        return id
    }

    private func records(_ id: String) -> [String: DraftPlaceStore.Record] { store(id).places(for: "a")?.read() ?? [:] }

    /// 字の読み取りを差し替えた係。`read` に、読んだ写真の1バイト目が入る
    private func finder(_ library: DraftLibrary, offline: Bool = false, quiet: @escaping () -> Bool = { true },
                        read: @escaping (UInt8) async -> String) throws -> DraftPlaceFinder {
        let index = offline ? [] : try index()
        let catalog = offline ? nil : ScreenshotPlaceCatalog(index: index, aliases: [:], offices: [])
        let finder = DraftPlaceFinder(library: library, defaults: defaults, directory: directory)
        finder.makeSearch = {
            PlaceCandidateSearch(sources: .init(readLines: { ScreenshotPlaces.lines(from: await read($0.first ?? 0)) },
                                                spots: { index }, catalog: { catalog }),
                                 hints: UploadPlaceHintsModel(findNearby: { _ in [] }, libraryCoordsNear: { _ in nil },
                                                              canReadLibrary: { false }))
        }
        finder.isQuiet = quiet
        finder.sleep = { _ in await Task.yield() }
        return finder
    }

    private func settle(_ finder: DraftPlaceFinder) async throws {
        for _ in 0..<2_000 where finder.isRunning { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertFalse(finder.isRunning, "裏の係が終わらない")
    }

    // MARK: - 2. 探す

    func testFindsOnlyPhotosWithoutPlaceOneByOne() async throws {
        let id = save([item(), item(location: "白石城"), item(), item()], id: "00000000-0000-0000-0000-000000000001")
        let located = save([item(coords: Photo.Coords(lat: 34.35, lng: 130.89))], id: "00000000-0000-0000-0000-000000000002")
        let library = library()
        var read: [UInt8] = []
        var running = 0
        let finder = try finder(library) { byte in
            running += 1
            XCTAssertEqual(running, 1, "2枚を同時に読んだ")
            await Task.yield()
            running -= 1
            read.append(byte)
            return byte == 1 ? "角島大橋" : "なにか"
        }
        let before = defaults.data(forKey: try XCTUnwrap(UploadDraftStore.key(for: "a", slot: .entry(id))))
        finder.userChanged(to: "a")
        try await settle(finder)
        XCTAssertEqual(read, [1, 3, 4], "位置情報のある写真と、撮影地を入れた写真は探さない")
        XCTAssertEqual(records(id).values.compactMap(\.places).filter { !$0.isEmpty }.flatMap { $0 }.map(\.name), ["角島大橋"])
        XCTAssertEqual(records(id).count, 3, "無かった写真も、探したと覚える")
        XCTAssertEqual(library.entries(for: "a").first { $0.id == id }?.placeCount, 1)
        XCTAssertTrue(records(located).isEmpty)
        XCTAssertEqual(defaults.data(forKey: try XCTUnwrap(UploadDraftStore.key(for: "a", slot: .entry(id)))), before,
                       "下書きの記録を書き換えた")
        // もう一度起こしても読み直さない
        finder.wake(after: 0)
        try await settle(finder)
        XCTAssertEqual(read, [1, 3, 4])
    }

    func testOnePostSearchesOnlyTheLeadPhoto() async throws {
        save([item(), item(), item()], onePost: true)
        var read = 0
        let finder = try finder(library()) { _ in read += 1; return "角島大橋" }
        finder.userChanged(to: "a")
        try await settle(finder)
        XCTAssertEqual(read, 1, "撮影地の欄は先頭の1組だけ")
    }

    func testWaitsForAQuietScreenAndRespectsTheSwitch() async throws {
        save([item()])
        var quiet = false
        var read = 0
        let library = library()
        let finder = try finder(library, quiet: { quiet }) { _ in read += 1; return "角島大橋" }
        finder.userChanged(to: "a")
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(read, 0, "投稿の画面が出ている間に探した")
        quiet = true
        try await settle(finder)
        XCTAssertEqual(read, 1)

        UploadLocationPreference(defaults: defaults).set(false, userId: "a")
        save([item()])
        finder.wake(after: 0)
        try await settle(finder)
        XCTAssertEqual(read, 1, "「地図に位置を載せる」がオフなのに探した")
    }

    func testOfflineTriesAgainLaterWithoutSpinning() async throws {
        let id = save([item()])
        let library = library()
        var read = 0
        let offline = try finder(library, offline: true) { _ in read += 1; return "角島大橋" }
        offline.userChanged(to: "a")
        try await settle(offline)
        XCTAssertEqual(read, 1, "圏外で何度も試した")
        XCTAssertTrue(records(id).isEmpty, "読めなかった回を「無かった」と覚えた")
        let online = try finder(library) { _ in "角島大橋" }
        online.userChanged(to: "a")
        try await settle(online)
        XCTAssertEqual(records(id).values.first?.places?.map(\.name), ["角島大橋"])
    }

    /// 答えを書けない（端末の空きが無い）ときに、同じ写真を読み続けない
    func testUnwritableAnswerDoesNotSpin() async throws {
        let id = save([item()])
        let url = try XCTUnwrap(store(id).places(for: "a")?.url)
        // 控えの置き場に入れ物があると、書けない
        try FileManager.default.createDirectory(at: url.appendingPathComponent("x"), withIntermediateDirectories: true)
        var read = 0
        let finder = try finder(library()) { _ in read += 1; return "角島大橋" }
        finder.userChanged(to: "a")
        try await settle(finder)
        XCTAssertEqual(read, 1)
        XCTAssertEqual(store(id).draft(for: "a")?.items.count, 1)
    }

    // MARK: - 3. 競わない

    func testAnswerIsDroppedWhenTheDraftChangedMeanwhile() async throws {
        let library = library()
        let removed = save([item()], id: "00000000-0000-0000-0000-000000000001")
        let written = save([item()], id: "00000000-0000-0000-0000-000000000002")
        let resaved = save([item()], id: "00000000-0000-0000-0000-000000000003")
        var step = 0
        let finder = try finder(library) { [self] _ in
            step += 1
            switch step {
            case 1: store(removed).clear(for: "a")
            case 2: save([item(location: "白石城")], id: written)
            case 3: save([item()], id: resaved)
            default: break
            }
            return "角島大橋"
        }
        finder.userChanged(to: "a")
        try await settle(finder)
        XCTAssertNil(store(removed).draft(for: "a"), "消した下書きがよみがえった")
        XCTAssertTrue(records(removed).isEmpty)
        XCTAssertTrue(records(written).isEmpty, "撮影地を入れた写真に候補を付けた")
        XCTAssertEqual(step, 4, "保存し直した写真は探し直す")
        XCTAssertEqual(records(resaved).count, 1)
    }

    func testHiddenHeldAndOtherUsersDraftsAreLeftAlone() async throws {
        let hidden = save([item()])
        let held = save([item()])
        let library = library()
        library.hide([hidden])
        library.heldDraftIds = { [held] }
        let finder = try finder(library) { _ in XCTFail("触らない下書きを読んだ"); return "" }
        finder.userChanged(to: "a")
        try await settle(finder)
        finder.userChanged(to: "b")
        try await settle(finder)
        // 人が替わったら、途中の答えは書かない
        library.undo([hidden])
        let switching = try self.finder(library) { _ in "角島大橋" }
        switching.makeSearch = { [make = switching.makeSearch] in
            switching.userChanged(to: "b")
            return make!()
        }
        switching.userChanged(to: "a")
        try await settle(switching)
        XCTAssertTrue(records(hidden).isEmpty)
    }

    // MARK: - 1, 4. 控え

    func testBrokenOrMissingFileNeverHurtsTheDraft() throws {
        let id = save([item()])
        XCTAssertTrue(records(id).isEmpty, "前の版の下書きには控えが無い")
        let url = try XCTUnwrap(store(id).places(for: "a")?.url)
        try Data("{こわれた".utf8).write(to: url)
        XCTAssertTrue(records(id).isEmpty)
        XCTAssertEqual(store(id).draft(for: "a")?.items.count, 1)
        XCTAssertEqual(library().entries(for: "a").first?.placeCount, 0)
        XCTAssertNil(UploadDraftStore(defaults: defaults, directory: directory, slot: .auto).places(for: "a"))
    }

    func testFileGoesWithTheDraft() throws {
        func put(_ id: String) throws -> URL {
            let places = try XCTUnwrap(store(id).places(for: "a"))
            places.write(["k": .init(takenAt: now, places: [])])
            XCTAssertTrue(FileManager.default.fileExists(atPath: places.url.path))
            return places.url
        }
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        let cleared = save([item()])
        let clearedURL = try put(cleared)
        store(cleared).clear(for: "a")
        XCTAssertFalse(exists(clearedURL))
        // 全部上がって空になった下書き
        let posted = save([item()])
        let postedURL = try put(posted)
        store(posted).removeItem(key: try XCTUnwrap(store(posted).draft(for: "a")?.items.first?.key), for: "a")
        XCTAssertFalse(exists(postedURL))
        // 起動の掃除: 下書きの在る控えは残し、無い控えは消す
        let kept = try put(save([item()]))
        let stray = try put(UUID().uuidString)
        store(cleared).sweepOrphans()
        XCTAssertTrue(exists(kept))
        XCTAssertFalse(exists(stray))
    }

    func testDuplicateKeepsTheFoundPlaces() throws {
        let id = save([item(), item()])
        let keys = try XCTUnwrap(store(id).draft(for: "a")?.items.compactMap(\.key))
        let place = DraftPlaceStore.Place(PlaceCandidate(place: .spot(try index()[0]), source: .text))
        store(id).places(for: "a")?.write([keys[1]: .init(takenAt: now, places: [place])])
        let copy = try XCTUnwrap(library().duplicate(id, kind: .post, for: "a"))
        let copied = try XCTUnwrap(store(copy).draft(for: "a")?.items.compactMap(\.key))
        XCTAssertEqual(records(copy), [copied[1]: .init(takenAt: now, places: [place])], "写した写真と控えが結び付いていない")
    }

    // MARK: - 保存して、開く

    private func model(entry id: String) -> UploadViewModel {
        let session = URLSession(configuration: .ephemeral)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"), session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.locationPreference = UploadLocationPreference(defaults: defaults)
        model.drafts = store(id)
        model.draftOwner = "a"
        model.makeDraftThumbnail = { _ in nil }
        return model
    }

    func testSavedAnswersAndTimeComeBackWithTheDraft() async throws {
        let id = UUID().uuidString
        let index = try index()
        func photo(_ byte: UInt8) -> PendingPhoto {
            var prepared = ImagePreparer.Prepared(data: Data(repeating: byte, count: 16), fileName: "p.jpg", contentType: "image/jpeg",
                                                  exif: nil, coords: nil, takenOn: nil)
            prepared.placeHint = PhotoPlaceHint(exactCoords: nil, takenAt: now)
            return PendingPhoto(prepared: prepared)
        }
        let writing = model(entry: id)
        writing.items = [photo(1), photo(2)]
        writing.notePlaceAnswer([PlaceCandidate(place: .spot(index[0]), source: .text)], for: writing.items[0].id)
        XCTAssertTrue(writing.saveDraft(now: now))

        let opened = model(entry: id)
        let restored = await opened.openEntry(id)
        XCTAssertTrue(restored)
        XCTAssertEqual(opened.items.map { $0.prepared.placeHint?.takenAt }, [now, now], "撮った時刻が残らない")
        XCTAssertEqual(opened.savedPlaces[opened.items[0].id]?.map(\.name), ["角島大橋"])
        XCTAssertNil(opened.savedPlaces[opened.items[1].id], "まだ探していない写真を、探したことにした")

        // 開くと、探し直さずに並ぶ
        let screen = UploadPlaceCandidatesModel()
        let first = opened.items[0]
        await screen.refresh(shown: [first], in: opened.items, attaches: true, using: .init(
            find: { _ in XCTFail("見つけてあるのに探し直した"); return .init(found: []) },
            saved: { opened.savedPlaces[$0] },
            restore: { places in places.compactMap { $0.candidate(spots: [index[0].spotId: index[0]]) } },
            answered: { opened.notePlaceAnswer($0, for: $1) }))
        guard case .cards(let cards, _) = screen.area(for: first, attaches: true) else { return XCTFail("候補が並んでいない") }
        XCTAssertEqual(cards.map(\.name), ["角島大橋"])
        XCTAssertTrue(screen.fromDraft.contains(first.id))

        // もう一度しまっても残る
        XCTAssertTrue(opened.saveDraft(now: now))
        XCTAssertEqual(records(id).values.compactMap(\.places).flatMap { $0 }.map(\.name), ["角島大橋"])
    }

    /// 索引から消えた観光スポットは出さない。地図の地点はそのまま戻る
    func testRestoreDropsSpotsThatAreGone() throws {
        let spot = try index()[0]
        let shop = NearbyPlace(name: "茶屋", coords: Photo.Coords(lat: 34.991, lng: 135.781), kind: .food, area: "京都府")
        let places = [PlaceCandidate(place: .spot(spot), source: .text), PlaceCandidate(place: .nearby(shop), source: .sameTime)]
            .map(DraftPlaceStore.Place.init)
        XCTAssertEqual(places[1].latitude, 34.99, "約1kmに丸めて残す")
        XCTAssertEqual(places.compactMap { $0.candidate(spots: [:]) }.map(\.name), ["茶屋"])
        XCTAssertEqual(places.compactMap { $0.candidate(spots: [spot.spotId: spot]) }.map(\.name), ["角島大橋", "茶屋"])
    }

    func testListWords() {
        XCTAssertEqual(DraftsText.places(6), L("撮影地の候補が6つあります", "6 place suggestions"))
        XCTAssertEqual(DraftsText.places(12), L("撮影地の候補が12件あります", "12 place suggestions"))
        XCTAssertNotEqual(PlaceCandidateText.found(query: "", fromDraft: true), PlaceCandidateText.found(query: ""))
        XCTAssertEqual(PlaceCandidateText.found(query: "沖縄", fromDraft: true), PlaceCandidateText.found(query: "沖縄"))
    }
}
