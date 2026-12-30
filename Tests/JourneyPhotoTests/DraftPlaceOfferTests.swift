import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 下書きの写真を AI に見せてよいかを、押さなくてもこちらから1回だけ聞く（2026-12-27 owner）。固定したいのは:
///  1. 聞くのは1人1回。払って閉じた人にも、「使わない」と答えた人にも、こちらからは二度と出さない
///  2. 許したら、前からある下書きも、これから保存する下書きも、何も押さずに探す
///  3. 要らない人と、出せない間（圏外、送信中、ほかの画面や知らせ）は出さず、1回にも数えない
@MainActor
final class DraftPlaceOfferTests: XCTestCase {

    private let defaults = UserDefaults(suiteName: "DraftPlaceOfferTests.\(UUID().uuidString)")!
    nonisolated private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("DraftPlaceOfferTests-\(UUID().uuidString)")

    /// シートの答え方
    private enum Tap { case agree, onlyOnPhone, swipe, failsToShow }
    private var tap = Tap.swipe
    /// シートを出した回数と、AI に見せた写真の1バイト目
    private var shown = 0
    private var asked: [UInt8] = []

    private var isOffline = false
    private var isBusy = false
    private var isToastShown = false
    private var depth = 0

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    // MARK: - 見本

    @MainActor
    private struct Kit {
        let consent: PhotoPlaceConsent
        let finder: DraftPlaceFinder
        let offer: DraftPlaceOffer
    }

    private func store(_ id: String) -> UploadDraftStore {
        UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(id))
    }

    /// 起動したばかりのアプリと同じ組。`text` は写真の字（nil は読み切れない）
    private func launch(as person: String = "a", canSend: Bool = true, text: @escaping () -> String? = { "" }) throws -> Kit {
        let row: [String: Any] = ["spotId": "sp_irabu", "slug": "irabu", "name": "伊良部大橋", "stage": "published",
                                  "region": ["prefecture": "沖縄県"], "coords": ["lat": 24.8, "lng": 125.2]]
        let spot = try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
        let catalog = ScreenshotPlaceCatalog(index: [spot], aliases: [:], offices: [])
        let library = DraftLibrary(defaults: defaults, directory: directory)
        library.heldDraftIds = { [] }
        let consent = PhotoPlaceConsent(defaults: defaults, userId: person) { [unowned self] handle, decline in
            if tap == .failsToShow { return false }
            shown += 1
            handle.onShown?()
            if tap == .onlyOnPhone { decline() }
            return tap == .agree
        }
        let finder = DraftPlaceFinder(library: library, defaults: defaults, directory: directory)
        finder.isQuiet = { true }
        finder.sleep = { _ in await Task.yield() }
        finder.canAskAI = { consent.answer == .accepted }
        finder.aiWait = { nil }
        finder.makeSearch = { [unowned self] in
            PlaceCandidateSearch(sources: .init(readLines: { _ in text().map(ScreenshotPlaces.lines) }, spots: { [spot] }, catalog: { catalog },
                                                ai: { [unowned self] photo, mayAsk in
                                                    guard consent.answer == .accepted, mayAsk() else { return nil }
                                                    asked.append(photo.first ?? 0)
                                                    return [spot]
                                                }),
                                 hints: UploadPlaceHintsModel(findNearby: { _ in [] }, libraryCoordsNear: { _ in nil }, libraryAccess: { .denied }))
        }
        consent.onAccept = { finder.lookAgain() }
        let offer = DraftPlaceOffer(consent: consent, finder: finder)
        offer.canSend = { canSend }
        offer.isOffline = { [unowned self] in isOffline }
        offer.isBusy = { [unowned self] in isBusy }
        offer.isToastShown = { [unowned self] in isToastShown }
        offer.depth = { [unowned self] in depth }
        offer.sleep = { _ in await Task.yield() }
        finder.userChanged(to: person)
        return Kit(consent: consent, finder: finder, offer: offer)
    }

    /// 前からある下書き（画面を通さずに置く）
    @discardableResult
    private func putDraft(_ byte: UInt8, coords: Photo.Coords? = nil, location: String = "", for person: String = "a") -> String {
        let id = UUID().uuidString
        let item = UploadDraftStore.Item(imageFile: "", fileName: "a.jpg", contentType: "image/jpeg", exif: nil, latitude: coords?.lat,
                                         longitude: coords?.lng, takenOn: nil, dominantColor: nil, title: "", caption: "", location: location,
                                         photoPlaceName: nil, locationClearedByUser: false, pickedLatitude: nil, pickedLongitude: nil, recipe: nil)
        let fields = UploadDraftStore.Draft(items: [], tagsText: "", category: "", published: true, audience: "everyone", song: nil,
                                            selectedAlbumId: nil, groupsAsOnePost: false, savedAt: UploadDraftStore.savedAtString(Date()))
        XCTAssertTrue(store(id).save([.init(imageData: Data(repeating: byte, count: 16), item: item)], fields: fields, for: person))
        return id
    }

    /// 投稿の画面で「下書きに保存」を押したのと同じ道
    @discardableResult
    private func save(_ byte: UInt8, in kit: Kit, coords: Photo.Coords? = nil, location: String = "") -> String {
        let id = UUID().uuidString
        let session = URLSession(configuration: .ephemeral)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"), session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.locationPreference = UploadLocationPreference(defaults: defaults)
        model.drafts = store(id)
        model.draftOwner = "a"
        model.placeOffer = kit.offer
        var photo = PendingPhoto(prepared: ImagePreparer.Prepared(data: Data(repeating: byte, count: 16), fileName: "p.jpg",
                                                                  contentType: "image/jpeg", exif: nil, coords: coords, takenOn: nil))
        photo.location = location
        model.items = [photo]
        XCTAssertTrue(model.saveDraft())
        return id
    }

    /// 聞く係と探す係が落ち着くまで待つ（長くて約4秒）
    private func settle(_ kit: Kit) async throws {
        for _ in 0..<2_000 where kit.offer.waiting != nil || kit.finder.isRunning { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertNil(kit.offer.waiting, "聞く係が終わらない")
        XCTAssertFalse(kit.finder.isRunning, "探す係が終わらない")
    }

    private func names(_ id: String) -> [String] {
        store(id).places(for: "a")?.read().values.compactMap(\.places).flatMap { $0 }.map(\.name) ?? []
    }

    // MARK: - 1. 1人1回

    func testSavingADraftAsksOnceWithoutAnyTap() async throws {
        let kit = try launch()
        save(1, in: kit)
        XCTAssertEqual(shown, 0, "保存を待たせて聞いた")
        try await settle(kit)
        XCTAssertEqual(shown, 1, "下書きに保存しても聞かない")
        XCTAssertEqual(kit.consent.answer, .unanswered)
        // 払って閉じた人には、次の保存でも、一覧でも、開き直しても出さない
        save(2, in: kit)
        try await settle(kit)
        await kit.offer.listOpened()
        XCTAssertEqual(shown, 1, "払って閉じた人にまた出した")
        let again = try launch()
        save(3, in: again)
        try await settle(again)
        await again.offer.listOpened()
        XCTAssertEqual(shown, 1, "開き直したら、また出した")
        XCTAssertEqual(asked, [], "許す前に写真を見せた")
        // 「AI に写真を見せて探す」を押せば、いつでもまた聞ける
        tap = .agree
        let ok = await again.consent.request()
        XCTAssertTrue(ok)
    }

    func testOpeningTheListAsksForDraftsFromBefore() async throws {
        putDraft(1)
        let kit = try launch()
        try await settle(kit)
        depth = 1   // 投稿の画面からシートで開いた一覧
        await kit.offer.listOpened()
        XCTAssertEqual(shown, 1, "前から下書きがある人に聞かない")
        await kit.offer.listOpened()
        save(2, in: kit)
        depth = 0
        try await settle(kit)
        XCTAssertEqual(shown, 1, "保存と合わせて1回だけのはず")
    }

    /// 欄の下の口を押して開き、払って閉じた人にも、すぐあとの保存でまた出さない
    func testSheetOpenedByTheLinkCountsToo() async throws {
        let kit = try launch()
        _ = await kit.consent.request()
        XCTAssertEqual(shown, 1)
        save(1, in: kit)
        try await settle(kit)
        XCTAssertEqual(shown, 1)
    }

    func testPeopleWhoDeclinedAreNeverAsked() async throws {
        tap = .onlyOnPhone
        let kit = try launch()
        save(1, in: kit)
        try await settle(kit)
        XCTAssertEqual(kit.consent.answer, .declined)
        PhotoPlaceConsent.signedOut("a", defaults: defaults)
        let again = try launch()
        save(2, in: again)
        try await settle(again)
        await again.offer.listOpened()
        XCTAssertEqual(shown, 1, "「iPhone の中だけで探す」を選んだ人にまた出した")
        XCTAssertEqual(asked, [])
    }

    func testEachPersonIsAskedSeparately() async throws {
        putDraft(1)
        putDraft(2, for: "b")
        let first = try launch()
        await first.offer.listOpened()
        XCTAssertEqual(shown, 1)
        let other = try launch(as: "b")
        await other.offer.listOpened()
        XCTAssertEqual(shown, 2, "別の人の1回を使った")
        // 待っている間に人が替わったら、前の人の下書きのことを次の人に聞かない
        defaults.removeObject(forKey: "\(PhotoPlaceConsent.shownKey):a")
        let switching = try launch()
        switching.offer.sleep = { _ in switching.consent.use(userId: "c"); await Task.yield() }
        await switching.offer.listOpened()
        XCTAssertEqual(shown, 2)
    }

    /// 払って閉じたことはログアウトしても覚えている。許した人は許しと一緒に忘れて、入り直したら1回だけ聞く。退会で全部消える
    func testSigningOutAndLeaving() async throws {
        let id = putDraft(1)
        let swiped = try launch()
        await swiped.offer.listOpened()
        PhotoPlaceConsent.signedOut("a", defaults: defaults)
        let back = try launch()
        XCTAssertFalse(back.consent.mayOffer)
        tap = .agree
        _ = await back.consent.request()
        try await settle(back)
        XCTAssertEqual(names(id), ["伊良部大橋"])
        PhotoPlaceConsent.signedOut("a", defaults: defaults)
        let third = try launch()
        XCTAssertTrue(third.consent.mayOffer, "許した人が入り直すと、下書きが止まったままになる")
        tap = .swipe
        _ = await third.consent.request()
        AccountLocalData.remove(userId: "a", username: nil, defaults: defaults, draftDirectory: directory, offlineTripsRoot: directory,
                                passRoot: directory)
        XCTAssertEqual(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("ai.photoPlace") }, [])
    }

    // MARK: - 2. 許したら、押さずに探す

    func testAllowingStartsOldAndNewDraftsByItself() async throws {
        tap = .agree
        let old = putDraft(1)
        let kit = try launch()
        try await settle(kit)
        XCTAssertEqual(asked, [])
        let saved = save(2, in: kit)
        try await settle(kit)
        XCTAssertEqual(shown, 1)
        XCTAssertEqual(asked.sorted(), [1, 2], "許したのに、前からの下書きか、いまの下書きを探さない")
        XCTAssertEqual(names(old), ["伊良部大橋"])
        XCTAssertEqual(names(saved), ["伊良部大橋"])
        // 次の下書きは、もう聞かずに探す
        let next = save(3, in: kit)
        kit.finder.wake(after: 0)
        try await settle(kit)
        XCTAssertEqual(shown, 1)
        XCTAssertEqual(names(next), ["伊良部大橋"])
    }

    /// 写真の字を続けて読み切れない写真も、止まったままにしない（1回目では見せない。許していない人の写真は見せない）
    func testPhotoThatCannotBeReadGoesToAIAfterTheSecondTry() async throws {
        let id = putDraft(1)
        let silent = try launch(text: { nil })
        try await settle(silent)
        silent.finder.becameActive()
        try await settle(silent)
        XCTAssertEqual(asked, [], "許していない人の写真を見せた")
        tap = .agree
        _ = await silent.consent.request()
        try await settle(silent)
        XCTAssertEqual(asked, [1])
        XCTAssertEqual(names(id), ["伊良部大橋"])

        // 許してある人: 少し待って、アプリを開いたままもう一度試し、そこで見せる
        let second = putDraft(2)
        let kit = try launch(text: { nil })
        kit.finder.aiWait = { 0 }
        for _ in 0..<2_000 where names(second).isEmpty { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertEqual(names(second), ["伊良部大橋"], "読み切れない写真が止まったまま")
        XCTAssertEqual(asked, [1, 2])
    }

    // MARK: - 3. 出さないとき

    func testNothingToAskAbout() async throws {
        let kit = try launch()
        save(1, in: kit, coords: Photo.Coords(lat: 34.35, lng: 130.89))
        XCTAssertNil(kit.offer.waiting, "位置情報のある写真で聞く")
        save(2, in: kit, location: "白石城")
        XCTAssertNil(kit.offer.waiting, "撮影地を入れた写真で聞く")
        await kit.offer.listOpened()
        UploadLocationPreference(defaults: defaults).set(false, userId: "a")
        save(3, in: kit)
        XCTAssertNil(kit.offer.waiting, "「地図に位置を載せる」がオフの人に聞く")
        UploadLocationPreference(defaults: defaults).set(true, userId: "a")
        let silent = try launch(canSend: false)
        await silent.offer.listOpened()
        XCTAssertEqual(shown, 0)
        // 端末の中で見つかった下書きでは聞かない。前の2つの組は止める（同じ下書きを先に「見つからない」と書くと、found が探さない。
        // 本物のアプリでは同時に2つは動かない）
        kit.finder.userChanged(to: nil)
        silent.finder.userChanged(to: nil)
        let found = try launch(text: { "伊良部大橋" })
        try await settle(found)
        await found.offer.listOpened()
        XCTAssertEqual(shown, 0, "iPhone の中で見つかったのに聞いた")
    }

    func testOfflineDoesNotUseUpTheOneTime() async throws {
        isOffline = true
        let kit = try launch()
        save(1, in: kit)
        try await settle(kit)
        await kit.offer.listOpened()
        XCTAssertEqual(shown, 0, "圏外で聞いた")
        isOffline = false
        await kit.offer.listOpened()
        XCTAssertEqual(shown, 1, "圏外で1回を使い切った")
    }

    func testWaitsForTheScreenAndGivesUpWithoutCounting() async throws {
        let kit = try launch()
        // 投稿の画面が閉じる → 知らせが出て消える → 聞く
        depth = 1
        isToastShown = true
        var ticks = 0
        kit.offer.sleep = { [unowned self] _ in
            ticks += 1
            if ticks == 3 { depth = 0 }
            if ticks == 8 {
                XCTAssertEqual(shown, 0, "知らせが出ている間に聞いた")
                isToastShown = false
            }
            await Task.yield()
        }
        save(1, in: kit)
        try await settle(kit)
        XCTAssertEqual(shown, 1)
        XCTAssertGreaterThan(ticks, 8)

        // ずっと送っている、別の画面が出たまま、シートを出し損ねた: あきらめて、次のきっかけで聞く
        defaults.removeObject(forKey: "\(PhotoPlaceConsent.shownKey):a")
        kit.offer.sleep = { _ in await Task.yield() }
        isBusy = true
        await kit.offer.listOpened()
        isBusy = false
        depth = 2
        save(2, in: kit)
        try await settle(kit)
        depth = 0
        tap = .failsToShow
        await kit.offer.listOpened()
        XCTAssertEqual(shown, 1)
        tap = .swipe
        await kit.offer.listOpened()
        XCTAssertEqual(shown, 2, "出せなかった回を1回に数えた")
    }
}
