import XCTest
@testable import JourneyPhoto

/// 写真を代表写真と見比べる係（`PlaceMatcher`）と、それを撮影地の候補につなぐ所。固定したいのは:
///  1. 表が壊れている、版が違う、特徴を作れないときは使わず、今までの札のまま
///  2. AI の答えの国と地域を端末に残す。前の版の控えと壊れた欄で、写真を送り直さない
@MainActor
final class PlaceMatcherTests: XCTestCase {

    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "PlaceMatcherTests.\(UUID().uuidString)")!
        let consent = PhotoPlaceConsent(defaults: defaults, userId: "a") { _, _ in true }
        _ = await consent.request()
    }

    // MARK: - 1. 表

    private let ids = ["a", "b", "c", "f"]

    private func file(version: String = "v1", dimension: Int = 2, count: Int? = nil, ids: [String]? = nil,
                      rows: [Int8] = [100, 0, 0, 50, 60, 80, 127, 0], extra: [String: Any] = [:]) throws -> Data {
        let ids = ids ?? self.ids
        var header: [String: Any] = ["version": version, "dimension": dimension, "count": count ?? ids.count, "spotIds": ids]
        header.merge(extra) { $1 }
        let json = try JSONSerialization.data(withJSONObject: header)
        return PlaceFeatureTable.magic + withUnsafeBytes(of: UInt32(json.count).littleEndian) { Data($0) } + json
            + Data(rows.map(UInt8.init(bitPattern:)))
    }

    func testTableIsReadAndScored() throws {
        let table = try XCTUnwrap(PlaceFeatureTable(file(extra: ["later": 1])))
        XCTAssertEqual(table.version, "v1")
        XCTAssertEqual(table.spotIds, ids)
        // 長さによらない
        for feature: [Float] in [[1, 0], [7, 0]] {
            let query = try XCTUnwrap(table.query(feature))
            for (row, want) in [1, 0, 0.6].enumerated() { XCTAssertEqual(try XCTUnwrap(table.score(query, row: row)), want, accuracy: 1e-6) }
        }
        let negative = try XCTUnwrap(PlaceFeatureTable(file(rows: [-127, 0, 0, 0, 1, 1, 1, 1])))
        XCTAssertEqual(try XCTUnwrap(negative.score([1, 0], row: 0)), -1, accuracy: 1e-6)
        XCTAssertNil(negative.score([1, 0], row: 1), "空の行に点を付けた")
        for broken: [Float] in [[1], [1, 0, 0], [0, 0], [.nan, 1]] { XCTAssertNil(table.query(broken)) }
    }

    private func projection(inputs: Int = 3, mean: [Float] = [1, 0, 0], matrix: [Float] = [3, 0, 0, 4, 0, 0]) -> [String: Any] {
        func text(_ values: [Float]) -> String {
            values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) } }.base64EncodedString()
        }
        return ["projection": ["inputs": inputs, "mean": text(mean), "matrix": text(matrix)]]
    }

    /// 慣らしの表: 平均を引き、`matrix[入力 × 次元 + 出力]` を掛ける
    func testProjectionIsAppliedToThePhoto() throws {
        let table = try XCTUnwrap(PlaceFeatureTable(file(extra: projection())))
        XCTAssertEqual(table.inputs, 3)
        // (2-1)×3 と 1×4
        XCTAssertEqual(try XCTUnwrap(table.query([2, 1, 9])), [0.6, 0.8])
        XCTAssertNil(table.query([1, 0, 5]), "慣らすと全部0になる特徴")
        XCTAssertNil(table.query([1, 0]))
        for broken in [projection(inputs: 2), projection(mean: [1]), projection(matrix: [1]), projection(mean: [.infinity, 0, 0]), ["projection": 1]] {
            XCTAssertNil(PlaceFeatureTable(try file(extra: broken)), "\(broken)")
        }
    }

    func testBrokenTablesAreNotUsed() throws {
        let good = try file()
        XCTAssertNotNil(PlaceFeatureTable(good))
        XCTAssertNotNil(PlaceFeatureTable((Data([0]) + good).dropFirst()), "途中から切り出したファイルを読めない")
        let broken: [Data] = [Data(), Data("JPPF".utf8), Data("XXXX".utf8) + good.dropFirst(4), good.dropLast(), good + [0], good.prefix(20),
                              try file(version: ""), try file(dimension: 0), try file(dimension: 4), try file(count: 3),
                              try file(ids: ["a", "a", "c", "f"]), try file(extra: ["spotIds": 1]), try file(ids: [], rows: [])]
        for (i, data) in broken.enumerated() { XCTAssertNil(PlaceFeatureTable(data), "\(i)") }
    }

    // MARK: - 見比べる

    private func spots() throws -> [OfficialSpot] {
        try [PlaceMatchRulesTests.spot("a", prefecture: "山口県"), PlaceMatchRulesTests.spot("b", prefecture: "山口県"),
             PlaceMatchRulesTests.spot("c", prefecture: "沖縄県"), PlaceMatchRulesTests.spot("f", prefecture: "イングランド", country: "イギリス")]
    }

    private func matcher(_ feature: [Float]?, rows: [Int8] = [100, 0, 0, 50, 60, 80, 127, 0]) throws -> PlaceMatcher {
        try XCTUnwrap(PlaceMatcher(extractor: FakeExtractor(version: "v1", result: feature), table: XCTUnwrap(PlaceFeatureTable(file(rows: rows)))))
    }

    func testOnlyTheCountriesInQuestionAreCompared() throws {
        let spots = try spots(), matcher = try matcher([1, 0])
        let found = try XCTUnwrap(matcher.compare(Data(), answer: .init(country: "日本", area: "山口県"), cards: [], among: spots))
        XCTAssertEqual(found.answered, .init(country: "日本", prefecture: "山口県"))
        XCTAssertEqual(found.points.map(\.id), ["a", "b", "c"])
        for (point, want) in zip(found.points, [1, 0, 0.6]) { XCTAssertEqual(point.score, want, accuracy: 1e-6) }
        // 国が読めなくても、札の国の中では確かめる
        let abroad = try XCTUnwrap(matcher.compare(Data(), answer: .init(country: "", area: ""), cards: [spots[3]], among: spots))
        XCTAssertNil(abroad.answered)
        XCTAssertEqual(abroad.points.map(\.id), ["f"])
        XCTAssertNil(matcher.compare(Data(), answer: .init(country: "", area: ""), cards: [], among: spots))
    }

    func testFailureAndStoppingGiveNothing() throws {
        let spots = try spots(), answer = PhotoPlaceAnswer(country: "日本", area: "")
        XCTAssertNil(PlaceMatcher(extractor: FakeExtractor(version: "v2", result: [1, 0]), table: try XCTUnwrap(PlaceFeatureTable(file()))), "版の違う表を使った")
        XCTAssertNil(try matcher(nil).compare(Data(), answer: answer, cards: [], among: spots))
        XCTAssertNil(try matcher([1, 0, 0]).compare(Data(), answer: answer, cards: [], among: spots), "次元の違う特徴を使った")
        var asked = 0
        XCTAssertNil(try matcher([1, 0]).compare(Data(), answer: answer, cards: [], among: spots, isOver: { asked += 1; return asked > 1 }), "止めても続けた")
        XCTAssertEqual(asked, 2)
    }

    // MARK: - 候補につなぐ

    private func photo(_ byte: UInt8 = 1, takenAt: Date? = nil) -> PendingPhoto {
        var prepared = ImagePreparer.Prepared(data: Data(repeating: byte, count: 16), fileName: "a.jpg", contentType: "image/jpeg",
                                              exif: ExifFields(camera: "SONY ILCE-7M5"), coords: nil, takenOn: nil)
        prepared.placeHint = PhotoPlaceHint(exactCoords: nil, takenAt: takenAt, takenAtIsExact: true)
        return PendingPhoto(prepared: prepared)
    }

    private func search(cards: [OfficialSpot], answer: PhotoPlaceAnswer? = .init(country: "日本", area: "山口県"),
                        day: [PhotoPlaceHints.Sighting] = [],
                        compare: @escaping @MainActor (Data, PhotoPlaceAnswer, [OfficialSpot]) async -> PlaceComparison?) -> PlaceCandidateSearch {
        PlaceCandidateSearch(sources: .init(readLines: { _ in [] }, spots: { [] }, catalog: { nil }, ai: { _, _ in cards },
                                            answer: { _ in answer }, compare: compare),
                             hints: UploadPlaceHintsModel(findNearby: { _ in [] }, libraryCoordsNear: { _ in nil }, libraryOfDay: { _ in day },
                                                          canReadLibrary: { true }))
    }

    private func ids(_ answer: PlaceCandidates.AIAnswer) -> [String]? {
        guard case .found(let cards, _) = answer else { return nil }
        XCTAssertTrue(cards.allSatisfy { $0.source == .ai })
        return cards.map { String($0.id.dropFirst("spot:".count)) }
    }

    func testCardsAreCheckedAndSimilarPlacesAreAdded() async throws {
        let spots = try spots(), matcher = try matcher([1, 0]), item = photo()
        let finder = search(cards: [spots[1]]) { matcher.compare($0, answer: $1, cards: $2, among: spots) }
        let answer = await finder.askAI(for: item, in: [item])
        XCTAssertEqual(ids(answer), ["a"], "見当違いの札を残した、似た所を足さない")
        guard case .found(_, let said) = answer else { return XCTFail("答えが無い") }
        XCTAssertEqual(said, .init(country: "日本", area: "山口県", isCompared: true))
    }

    /// 見比べる係が無い、答えを出さない、時間のかかる、前の版の控えのときは、今までの札のまま
    func testWithoutAComparisonNothingChanges() async throws {
        let spots = try spots(), item = photo()
        var compared = 0
        let silent = search(cards: spots) { _, _, _ in nil }
        let old = search(cards: spots, answer: nil) { _, _, _ in compared += 1; return PlaceComparison(answered: nil, points: [], spots: [:]) }
        let slow = search(cards: spots) { _, _, _ in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            return PlaceComparison(answered: nil, points: [], spots: [:])
        }
        slow.compareLimit = 0.05
        for finder in [silent, old, slow] {
            let answer = await finder.askAI(for: item, in: [item])
            XCTAssertEqual(ids(answer), ["a", "b", "c", "f"])
        }
        XCTAssertEqual(compared, 0, "国の無い控えを見比べた")
        XCTAssertNil(PlaceMatcher.load, "用意する口が無いのに見比べる")
    }

    func testStoppedWhileComparingIsNotAnAnswer() async throws {
        let spots = try spots(), item = photo()
        var isComparing = false
        let finder = search(cards: spots) { _, _, _ in
            isComparing = true
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            return nil
        }
        let work = Task { await finder.askAI(for: item, in: [item]) }
        while !isComparing { await Task.yield() }
        work.cancel()
        let answer = await work.value
        XCTAssertEqual(answer, .notAsked)
    }

    /// 足す所にも、同じ頃の写真からその時間では行けない所を入れない（見本の観光スポットは全部山口）
    func testPlacesOutOfReachAreNotAdded() async throws {
        let spots = try spots(), matcher = try matcher([1, 0]), now = Date(timeIntervalSince1970: 1_790_000_000)
        for (minutes, want) in [(5.0, [String]()), (600, ["a"])] {
            let seen = PhotoPlaceHints.Sighting(coords: .init(lat: 43.06, lng: 141.35), at: now.addingTimeInterval(-minutes * 60))
            let finder = search(cards: [], day: [seen]) { matcher.compare($0, answer: $1, cards: $2, among: spots) }
            let item = photo(takenAt: now)
            let answer = await finder.askAI(for: item, in: [item])
            XCTAssertEqual(ids(answer), want)
        }
    }

    /// 行けない所がいちばん似ていても、正しい AI の札を落とさない
    func testPlaceOutOfReachDoesNotRemoveTheRightCard() async throws {
        let far = try PlaceMatchRulesTests.spot("a", prefecture: "山口県", lat: 43.06, lng: 141.35), others = Array(try spots().dropFirst())
        let spots = [far] + others, matcher = try matcher([1, 0]), now = Date(timeIntervalSince1970: 1_790_000_000)
        let seen = PhotoPlaceHints.Sighting(coords: .init(lat: 34.35, lng: 130.89), at: now.addingTimeInterval(-30 * 60))
        // 30分前に山口。札幌には行けない（50km より離れた、行ける所の札で、近さでは残らないようにする）
        let near = try PlaceMatchRulesTests.spot("c", prefecture: "沖縄県", lat: 35.35, lng: 130.89)
        let finder = search(cards: [near], day: [seen]) { matcher.compare($0, answer: $1, cards: $2, among: [far, spots[1], near, spots[3]]) }
        let item = photo(takenAt: now)
        let answer = await finder.askAI(for: item, in: [item])
        XCTAssertEqual(ids(answer)?.first, "c", "行けない所と比べて、正しい札を落とした")
        XCTAssertEqual(ids(answer)?.contains("a"), false)
    }

    /// 同じ日の写真の近くの札は、点が低くても残す（遠ければ落とす）
    func testCardsNearTheSameDayAreKept() async throws {
        let spots = try spots(), matcher = try matcher([1, 0])
        for (lat, want) in [(34.4, ["a", "b"]), (43.0, ["a"])] {
            let finder = search(cards: [spots[1]], day: [.init(coords: .init(lat: lat, lng: 130.89))]) {
                matcher.compare($0, answer: $1, cards: $2 + [spots[1]], among: spots)
            }
            let item = photo(takenAt: Date(timeIntervalSince1970: 1_790_000_000)), other = photo(2)
            let answer = await finder.askAI(for: item, in: [item, other])
            XCTAssertEqual(ids(answer).map { $0.sorted() }, want)
        }
    }

    /// 遅い計算に待ち切れなくなっても、次の計算を重ねて始めない。待つ間に上限を過ぎた分は計算しない
    func testFeaturesAreComputedOneAtATime() async throws {
        let slow = SlowExtractor(), spots = try spots(), answer = PhotoPlaceAnswer(country: "日本", area: "")
        let matcher = try XCTUnwrap(PlaceMatcher(extractor: slow, table: XCTUnwrap(PlaceFeatureTable(file()))))
        async let one = matcher.compare(Data(), answer: answer, cards: [], among: spots, limit: 0.05)
        async let two = matcher.compare(Data(), answer: answer, cards: [], among: spots, limit: 0.05)
        async let three = matcher.compare(Data(), answer: answer, cards: [], among: spots, limit: 0.05)
        let late = await [one, two, three]
        XCTAssertTrue(late.allSatisfy { $0 == nil })
        let last = await matcher.compare(Data(), answer: answer, cards: [], among: spots, limit: 20)
        XCTAssertNotNil(last)
        XCTAssertEqual(slow.counts.value.most, 1, "計算が重なった")
        XCTAssertLessThanOrEqual(slow.counts.value.all, 2, "上限を過ぎてから計算した")
    }

    // MARK: - 2. 控え

    private func names() throws -> PhotoPlaceNames { PhotoPlaceNames(index: try spots(), aliases: [:], offices: []) }

    private func ai(_ sent: @escaping @MainActor () -> Void) -> PhotoPlaceAI {
        let ai = PhotoPlaceAI(defaults: defaults, currentUserId: { "a" })
        ai.shrink = { $0 }
        ai.send = { _, _ in
            sent()
            return .init(candidates: [.init(name: "名前a", area: "山口県 下関市", country: "日本"), .init(name: "名前f", area: "ロンドン", country: "イギリス")])
        }
        return ai
    }

    func testCountryAndAreaOfTheFirstAnswerAreKept() async throws {
        var sent = 0
        let ai = ai { sent += 1 }, names = try names(), photo = Data([1])
        let before = await ai.answer(for: photo)
        XCTAssertNil(before)
        let found = await ai.spots(for: photo, names: names)
        XCTAssertEqual(found?.map(\.spotId), ["a", "f"])
        let reopened = await self.ai { sent += 1 }.answer(for: photo)
        XCTAssertEqual(reopened, .init(country: "日本", area: "山口県 下関市"))
        XCTAssertEqual(sent, 1)
    }

    /// 前の版の控え、知らない欄、壊れた欄、壊れた行があっても、答えの来た写真を送り直さない
    func testOldAndBrokenRecordsAreNotSentAgain() async throws {
        var sent = 0
        let ai = ai { sent += 1 }, names = try names(), photo = Data([1])
        _ = await ai.spots(for: photo, names: names)
        let key = try XCTUnwrap(PerUserFlag.key(base: PhotoPlaceAI.answersKey, userId: "a"))
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(defaults.data(forKey: key))) as? [[String: Any]])
        let changes: [([String: Any?], [String])] = [
            (["answer": nil], ["a", "f"]), (["answer": 3, "later": ["x": 1]], ["a", "f"]), (["answer": ["country": 1]], ["a", "f"]),
            (["answer": nil, "sameNames": "x"], ["a", "f"]), (["answer": nil, "spots": 5], []),
        ]
        for (change, want) in changes {
            var row = saved[0]
            for (name, value) in change { row[name] = value }
            defaults.set(try JSONSerialization.data(withJSONObject: [["mark": 1], "x", row] as [Any]), forKey: key)
            let found = await ai.spots(for: photo, names: names), answer = await ai.answer(for: photo)
            XCTAssertEqual(found?.map(\.spotId), want, "\(change)")
            XCTAssertNil(answer, "\(change)")
        }
        XCTAssertEqual(sent, 1, "答えの来た写真を送り直した")
    }

    func testBrokenFieldOfADraftKeepsTheOthers() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = DraftPlaceStore(url: url)
        let whole = DraftPlaceStore.Record(takenAt: Date(timeIntervalSince1970: 1000), takenAtIsExact: true,
                                           places: [.init(spotId: "a", name: "名前a", source: 2)], askedAI: true, answer: .init(country: "日本", area: "山口県"))
        store.write(["one": whole, "two": whole])
        XCTAssertEqual(store.read(), ["one": whole, "two": whole])
        var rows = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String: Any]])
        rows["one"]?["answer"] = "x"
        rows["one"]?["later"] = 1
        rows["two"]?["answer"] = nil
        try JSONSerialization.data(withJSONObject: rows).write(to: url)
        var old = whole
        old.answer = nil
        XCTAssertEqual(store.read(), ["one": old, "two": old])
    }

    // MARK: - 下書き

    private var directory: URL!

    /// 1枚の下書きと、その控え
    private func draft(_ record: DraftPlaceStore.Record? = nil) throws -> (UploadDraftStore, DraftLibrary) {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { [directory] in if let directory { try? FileManager.default.removeItem(at: directory) } }
        let library = DraftLibrary(defaults: defaults, directory: directory)
        library.heldDraftIds = { [] }
        let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(UUID().uuidString))
        let item = UploadDraftStore.Item(imageFile: "", fileName: "a.jpg", contentType: "image/jpeg", exif: nil, latitude: nil, longitude: nil,
                                         takenOn: nil, dominantColor: nil, title: "", caption: "", location: "", photoPlaceName: nil,
                                         locationClearedByUser: false, pickedLatitude: nil, pickedLongitude: nil, recipe: nil)
        let fields = UploadDraftStore.Draft(items: [], tagsText: "", category: "", published: true, audience: "everyone", song: nil,
                                            selectedAlbumId: nil, groupsAsOnePost: false, savedAt: UploadDraftStore.savedAtString(Date()))
        XCTAssertTrue(store.save([.init(imageData: Data([1]), item: item)], fields: fields, for: "a"))
        if let record { store.places(for: "a")?.write([try XCTUnwrap(store.draft(for: "a")?.items.first?.key): record]) }
        return (store, library)
    }

    private func finder(_ library: DraftLibrary, _ search: @escaping () -> PlaceCandidateSearch) -> DraftPlaceFinder {
        let finder = DraftPlaceFinder(library: library, defaults: defaults, directory: directory)
        finder.isQuiet = { true }
        finder.sleep = { _ in await Task.yield() }
        finder.canAskAI = { true }
        finder.canCompare = { false }
        finder.makeSearch = search
        return finder
    }

    private func settle(_ finder: DraftPlaceFinder) async throws {
        for _ in 0..<2_000 where finder.isRunning { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertFalse(finder.isRunning)
    }

    /// 下書きの裏の係も、同じ所を通って、国と地域を残す
    func testDraftsKeepTheCheckedCardsAndTheAnswer() async throws {
        let (store, library) = try draft(), spots = try spots(), matcher = try matcher([1, 0])
        let finder = finder(library) { self.search(cards: [spots[1]]) { matcher.compare($0, answer: $1, cards: $2, among: spots) } }
        finder.userChanged(to: "a")
        try await settle(finder)
        let record = store.places(for: "a")?.read().values.first
        XCTAssertEqual(record?.places?.map(\.spotId), ["a"])
        XCTAssertEqual(record?.answer, .init(country: "日本", area: "山口県", isCompared: true))
    }

    /// 部品が届く前に AI の答えが来ていた下書きは、届いてから、AI に送らずに見比べ直す。できたら1回で終わり
    func testDraftsAnsweredBeforeThePartsAreComparedOnceWithoutAI() async throws {
        let spots = try spots(), place = DraftPlaceStore.Place(spotId: "b", name: "名前b", source: PlaceCandidate.Source.ai.rawValue)
        // できなかった回（時間切れ、写真を読めない）の数
        for failures in [0, 1, 9] {
            let (store, library) = try draft(.init(places: [place], askedAI: true, answer: .init(country: "日本", area: "山口県")))
            let matcher = try matcher([1, 0])
            var compared = 0, sent = 0, isPrepared = true
            let finder = finder(library) {
                PlaceCandidateSearch(sources: .init(readLines: { _ in [] }, spots: { spots }, catalog: { nil }, ai: { _, _ in sent += 1; return [] },
                                                    compare: {
                                                        compared += 1
                                                        return compared <= failures ? nil : matcher.compare($0, answer: $1, cards: $2, among: spots)
                                                    }),
                                     hints: UploadPlaceHintsModel(canReadLibrary: { false }))
            }
            finder.prepareCompare = { isPrepared }
            func record() -> DraftPlaceStore.Record? { store.places(for: "a")?.read().values.first }
            finder.userChanged(to: "a")
            try await settle(finder)
            XCTAssertEqual(compared, 0, "部品が無いのに見比べた")

            // 部品はあるが、読み込めない回は、試したことにしない
            finder.canCompare = { true }
            isPrepared = false
            finder.lookAgain()
            try await settle(finder)
            XCTAssertNil(record()?.answer?.isCompared)

            isPrepared = true
            finder.lookAgain()
            try await settle(finder)
            if failures > 0 {
                XCTAssertNil(record()?.answer?.isCompared, "見比べられなかったのに、済んだことにした")
                XCTAssertEqual(record()?.places, [place])
            }
            for _ in 0..<3 {
                finder.becameActive()
                try await settle(finder)
            }
            XCTAssertEqual(record()?.places?.map(\.spotId), failures == 9 ? ["b"] : ["a"])
            XCTAssertEqual(record()?.answer?.isCompared, failures == 9 ? nil : true)
            XCTAssertEqual(compared, min(failures + 1, DraftPlaceFinder.missLimit), "同じ写真を何度も見比べた")
            XCTAssertEqual(sent, 0, "AI に送り直した")
        }
    }

    /// 前の版の控え（国が無い）と、AI に見せていない写真は、見比べ直さない。写真の字と、同じ頃の写真から見つけた札にも触らない。今の索引に無い場所の控えは、減らさない
    func testDraftsWithoutACountryAreLeftAlone() async throws {
        let spots = try spots(), answer = PhotoPlaceAnswer(country: "日本", area: "山口県")
        let place = DraftPlaceStore.Place(spotId: "b", name: "名前b", source: 2), gone = DraftPlaceStore.Place(spotId: "z", name: "消えた所", source: 2)
        // 写真の字、同じ頃の写真から見つけた札
        let read = DraftPlaceStore.Place(spotId: "b", name: "名前b", source: 0), near = DraftPlaceStore.Place(spotId: "a", name: "名前a", source: 1)
        for record in [DraftPlaceStore.Record(places: [place], askedAI: true), .init(places: [place], answer: answer),
                       .init(places: [read], askedAI: true, answer: answer), .init(places: [near, place], askedAI: true, answer: answer),
                       .init(places: [place, gone], askedAI: true, answer: answer)] {
            let (store, library) = try draft(record), matcher = try matcher([1, 0])
            let finder = finder(library) {
                PlaceCandidateSearch(sources: .init(readLines: { _ in [] }, spots: { spots }, catalog: { nil },
                                                    compare: { matcher.compare($0, answer: $1, cards: $2, among: spots) }),
                                     hints: UploadPlaceHintsModel(canReadLibrary: { false }))
            }
            finder.canCompare = { true }
            finder.prepareCompare = { true }
            finder.userChanged(to: "a")
            try await settle(finder)
            XCTAssertEqual(store.places(for: "a")?.read().values.first, record)
        }
    }
}

/// 0.3秒かかる係。同時に走った数を数える
private struct SlowExtractor: PlaceFeatureExtractor {
    let version = "v1"
    let counts = Locked((now: 0, most: 0, all: 0))
    func feature(of photo: Data) throws -> [Float] {
        counts.withLock { $0.now += 1; $0.all += 1; $0.most = max($0.most, $0.now) }
        Thread.sleep(forTimeInterval: 0.3)
        counts.withLock { $0.now -= 1 }
        return [1, 0]
    }
}

/// 決まった特徴を返す係（nil は失敗）
private struct FakeExtractor: PlaceFeatureExtractor {
    struct Failed: Error {}
    let version: String
    let result: [Float]?
    func feature(of photo: Data) throws -> [Float] {
        guard let result else { throw Failed() }
        return result
    }
}
