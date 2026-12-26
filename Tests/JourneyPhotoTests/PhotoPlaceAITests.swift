import ImageIO
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 端末の中で分からなかった写真を AI に見せる（2026-12-26 owner 承認）。固定したいのは:
///  1. 許す前、オフにした後、別の人、「地図に位置を載せる」がオフの時は、1枚も送らない
///  2. 1枚につき1回。上限に届いたらその日（その月）は頼まない。圏外と失敗は続けて試さない
///  3. 台帳に丸ごと同じ名前が無ければ出さない
@MainActor
final class PhotoPlaceAITests: XCTestCase {

    private var defaults: UserDefaults!
    private var person: String? = "a"
    private var clock = ISO8601DateFormatter().date(from: "2026-12-26T03:00:00Z")!
    private var sent: [String] = []
    private var directory: URL!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "PhotoPlaceAITests.\(UUID().uuidString)")!
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("photo-place-\(UUID().uuidString)")
        person = "a"
        sent = []
    }

    override func tearDown() async throws {
        AIServerConsent.userChanged(to: nil)
        try? FileManager.default.removeItem(at: directory)
    }

    private func spot(_ slug: String, _ name: String, en: String? = nil, prefecture: String? = nil, country: String? = nil,
                      stage: String = "published") throws -> OfficialSpot {
        var region: [String: Any] = [:]
        region["prefecture"] = prefecture
        region["country"] = country
        var row: [String: Any] = ["spotId": "sp_\(slug)", "slug": slug, "name": name, "stage": stage, "region": region,
                                  "coords": ["lat": 34.35, "lng": 130.89]]
        row["nameEn"] = en
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func names() throws -> PhotoPlaceNames {
        PhotoPlaceNames(index: [
            try spot("tsunoshima", "角島大橋", en: "Tsunoshima Bridge", prefecture: "山口県"),
            try spot("kinkaku", "鹿苑寺（金閣寺）", en: "Kinkaku-ji", prefecture: "京都府"),
            try spot("zocalo", "ソカロ", en: "Zócalo", country: "メキシコ"),
            try spot("hase-nara", "長谷寺", prefecture: "奈良県"), try spot("hase-kana", "長谷寺", prefecture: "神奈川県"),
            try spot("karasu", "カラス", prefecture: "東京都"),
            try spot("draft", "下書きの岬", prefecture: "東京都", stage: "review"),
        ], aliases: ["kinkaku": ["金閣"]])
    }

    private func accept(_ user: String = "a") async {
        let consent = PhotoPlaceConsent(defaults: defaults, userId: user) { _, _ in true }
        _ = await consent.request()
    }

    /// 送った回を数える係。写真は縮めずにそのまま渡す
    private func ai(_ reply: @escaping @MainActor () async throws -> PhotoPlaceReply = { .init(candidates: [.init(name: "角島大橋")]) })
        -> PhotoPlaceAI {
        let ai = PhotoPlaceAI(defaults: defaults, currentUserId: { [unowned self] in self.person })
        ai.now = { [unowned self] in self.clock }
        ai.shrink = { $0 }
        ai.send = { [unowned self] _, user in
            self.sent.append(user)
            return try await reply()
        }
        return ai
    }

    private func photo(_ byte: UInt8) -> Data { Data(repeating: byte, count: 16) }

    // MARK: - 1. 許す

    func testNothingIsSentUntilAllowedAndAfterTurningOff() async throws {
        let ai = ai(), names = try names()
        let before = await ai.spots(for: photo(1), names: names)
        XCTAssertNil(before)
        XCTAssertEqual(sent, [], "許す前に写真を送った")

        await accept()
        let found = await ai.spots(for: photo(1), names: names)
        XCTAssertEqual(found?.map(\.name), ["角島大橋"])
        XCTAssertEqual(sent, ["a"])

        PhotoPlaceConsent(defaults: defaults, userId: "a") { _, _ in true }.decline()
        let after = await ai.spots(for: photo(2), names: names)
        let known = await ai.spots(for: photo(1), names: names)
        XCTAssertNil(after)
        XCTAssertNil(known, "オフにしたのに、前の答えを出した")
        XCTAssertEqual(sent, ["a"], "オフにした後に写真を送った")
    }

    func testTurningOffWhileShrinkingStopsTheSend() async throws {
        await accept()
        let ai = ai(), names = try names()
        let gate = DispatchSemaphore(value: 0)
        ai.shrink = { gate.wait(); return $0 }
        let work = Task { await ai.spots(for: self.photo(1), names: names) }
        try await Task.sleep(nanoseconds: 50_000_000)
        PhotoPlaceConsent(defaults: defaults, userId: "a") { _, _ in true }.decline()
        gate.signal()
        let found = await work.value
        XCTAssertNil(found)
        XCTAssertEqual(sent, [])
    }

    func testEachAccountDecidesForItself() async throws {
        await accept("a")
        let ai = ai(), names = try names()
        person = "b"
        _ = await ai.spots(for: photo(1), names: names)
        person = nil
        _ = await ai.spots(for: photo(1), names: names)
        XCTAssertEqual(sent, [], "別の人、ログインしていない人の写真を送った")
        person = "a"
        _ = await ai.spots(for: photo(1), names: names)
        XCTAssertEqual(sent, ["a"])
        // b が許したら、a の答えではなく b として頼む
        await accept("b")
        person = "b"
        _ = await ai.spots(for: photo(1), names: names)
        XCTAssertEqual(sent, ["a", "b"])
    }

    func testAnswerThatArrivesAfterSwitchingAccountsIsDropped() async throws {
        await accept("a"); await accept("b")
        let ai = ai { [unowned self] in self.person = "b"; return .init(candidates: [.init(name: "角島大橋")]) }
        let found = await ai.spots(for: photo(1), names: try names())
        XCTAssertNil(found)
        XCTAssertNil(defaults.data(forKey: "\(PhotoPlaceAI.answersKey):b"), "前の人の答えを次の人の控えに入れた")
    }

    func testMapSwitchOffMeansNothingIsSent() async throws {
        await accept()
        UploadLocationPreference(defaults: defaults).set(false, userId: "a")
        let ai = ai()
        _ = await ai.spots(for: photo(1), names: try names())
        XCTAssertFalse(ai.canAsk)
        XCTAssertEqual(sent, [])
    }

    // MARK: - 聞くシートの答え

    func testDecliningIsRememberedButSwipingAwayIsNot() async {
        var shown = 0
        let swiped = PhotoPlaceConsent(defaults: defaults, userId: "a") { _, _ in shown += 1; return false }
        let first = await swiped.request()
        XCTAssertFalse(first)
        XCTAssertEqual(swiped.answer, .unanswered, "払って閉じただけで「使わない」にした")
        let declining = PhotoPlaceConsent(defaults: defaults, userId: "a") { _, decline in decline(); return false }
        _ = await declining.request()
        XCTAssertEqual(declining.answer, .declined)
        // 「使わない」はログアウトしても覚えていて、入り直しても聞かない
        PhotoPlaceConsent.signedOut("a", defaults: defaults)
        XCTAssertEqual(PhotoPlaceConsent.answer(of: "a", defaults: defaults), .declined)
        XCTAssertEqual(PhotoPlaceConsent.answer(of: "b", defaults: defaults), .unanswered)
        // 設定から変えられる。許したのはログアウトで消える
        var told = 0
        let again = PhotoPlaceConsent(defaults: defaults, userId: "a") { _, _ in true }
        again.onAccept = { told += 1 }
        let agreed = await again.request()
        XCTAssertTrue(agreed)
        XCTAssertEqual(told, 1, "下書きの係に知らせない")
        PhotoPlaceConsent.signedOut("a", defaults: defaults)
        XCTAssertEqual(PhotoPlaceConsent.answer(of: "a", defaults: defaults), .unanswered)
    }

    func testAnswerBelongsToThePersonWhoWasAsked() async {
        var consent: PhotoPlaceConsent!
        consent = PhotoPlaceConsent(defaults: defaults, userId: "a") { _, _ in consent.use(userId: "b"); return true }
        let ok = await consent.request()
        XCTAssertFalse(ok)
        XCTAssertEqual(consent.answer, .unanswered)
        XCTAssertEqual(PhotoPlaceConsent.answer(of: "b", defaults: defaults), .unanswered, "次の人の同意にした")
    }

    func testDeletingTheAccountForgetsEverything() async throws {
        await accept()
        let ai = ai { .init(candidates: [], remaining: .init(day: 0, month: 5)) }
        _ = await ai.spots(for: photo(1), names: try names())
        PhotoPlaceConsent.removeData(for: "a", defaults: defaults)
        PhotoPlaceAI.removeData(for: "a", defaults: defaults)
        XCTAssertEqual(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("ai.photoPlace") }, [])
    }

    /// 何を、どこへ、許したあとは自動で送ること、を縮めない。内部の名前と中黒を出さない
    func testWordingTellsWhatHappens() {
        let all = [PhotoPlaceConsentText.link, PhotoPlaceConsentText.title, PhotoPlaceConsentText.lead, PhotoPlaceConsentText.automatic,
                   PhotoPlaceConsentText.notSent, PhotoPlaceConsentText.suggests, PhotoPlaceConsentText.note, PhotoPlaceConsentText.agree,
                   PhotoPlaceConsentText.cancel, PhotoPlaceConsentText.settingTitle, PhotoPlaceConsentText.settingDetail,
                   PlaceCandidateText.found(query: "", byAI: true), PlaceCandidateText.found(query: "", fromDraft: true, byAI: true)]
        for line in all {
            for word in ["AWS", "Amazon", "Bedrock", "Nova", "Claude", "モデル", "・", "·"] {
                XCTAssertFalse(line.localizedCaseInsensitiveContains(word), line)
            }
        }
        XCTAssertTrue(PhotoPlaceConsentText.lead.contains("サーバーに送り、委託先の AI"))
        XCTAssertTrue(PhotoPlaceConsentText.automatic.contains("選んだ写真も下書きの写真も、聞かずに自動で送ります"))
        XCTAssertEqual(PhotoPlaceConsentText.sheet.points.map(\.text).first, PhotoPlaceConsentText.automatic)
        XCTAssertTrue(PlaceCandidateText.found(query: "", byAI: true).hasPrefix("もしかして"))
    }

    // MARK: - 2. 1枚1回、上限、失敗

    func testOnePhotoIsSentOnceEvenWhenTheAnswerIsEmpty() async throws {
        await accept()
        let names = try names()
        let empty = ai { .init(candidates: []) }
        let first = await empty.spots(for: photo(1), names: names)
        XCTAssertEqual(first, [])
        _ = await empty.spots(for: photo(1), names: names)
        // アプリを開き直しても（別の持ち物でも）覚えている
        let reopened = await ai().spots(for: photo(1), names: names)
        XCTAssertEqual(reopened, [])
        XCTAssertEqual(sent.count, 1, "同じ写真を送り直した")
    }

    func testSamePhotoAskedTwiceAtOnceIsSentOnceAndSurvivesClosing() async throws {
        await accept()
        let names = try names()
        let ai = ai { try await Task.sleep(nanoseconds: 80_000_000); return .init(candidates: [.init(name: "角島大橋")]) }
        let one = Task { await ai.spots(for: self.photo(1), names: names) }
        let two = Task { await ai.spots(for: self.photo(1), names: names) }
        for _ in 0..<500 where sent.isEmpty { try await Task.sleep(nanoseconds: 2_000_000) }
        one.cancel()
        let found = await two.value
        XCTAssertEqual(found?.map(\.name), ["角島大橋"])
        let later = await ai.spots(for: photo(1), names: names)
        XCTAssertEqual(later?.map(\.name), ["角島大橋"], "画面を閉じたら、来た答えを捨てた")
        XCTAssertEqual(sent.count, 1)
    }

    func testEveryLimitRestsUntilTheNextDayOrMonth() async throws {
        await accept()
        let names = try names()
        for reason in [AskLimitReason.day, .userCost, .global, .month] {
            clock = ISO8601DateFormatter().date(from: "2026-12-26T03:00:00Z")!
            defaults.removeObject(forKey: "\(PhotoPlaceAI.restKey):a")
            sent = []
            let ai = ai { throw PhotoPlaceService.Failure.limit(reason) }
            let first = await ai.spots(for: photo(1), names: names)
            let second = await ai.spots(for: photo(2), names: names)
            XCTAssertNil(first); XCTAssertNil(second)
            XCTAssertEqual(sent.count, 1, "\(reason): 上限に届いた日に、また頼んだ")
            // 日本時間の次の日
            clock = ISO8601DateFormatter().date(from: "2026-12-26T15:00:01Z")!
            XCTAssertEqual(ai.canAsk, reason != .month, "\(reason)")
            clock = ISO8601DateFormatter().date(from: "2026-12-31T15:00:01Z")!
            XCTAssertTrue(ai.canAsk, "\(reason): 次の月になっても頼まない")
            _ = await ai.spots(for: photo(1), names: names)
            XCTAssertEqual(sent.count, 2, "\(reason): 断られた写真を、済んだことにした")
        }
    }

    func testLastOneOfTheDayRestsWithoutBeingRefused() async throws {
        await accept()
        let names = try names()
        let ai = ai { .init(candidates: [.init(name: "角島大橋")], remaining: .init(day: 0, month: 80)) }
        let found = await ai.spots(for: photo(1), names: names)
        XCTAssertEqual(found?.count, 1)
        XCTAssertFalse(ai.canAsk)
        // 休んでいても、もう来ている答えは出す
        let known = await ai.spots(for: photo(1), names: names)
        XCTAssertEqual(known?.count, 1)
    }

    func testFailuresAreNotRememberedNorRetriedRightAway() async throws {
        await accept()
        let names = try names()
        for (failure, pause) in [(PhotoPlaceService.Failure.offline, PhotoPlaceAI.offlinePause), (.unavailable, PhotoPlaceAI.failurePause)] {
            sent = []
            var fails = true
            let ai = ai { if fails { throw failure }; return .init(candidates: [.init(name: "角島大橋")]) }
            let lost = await ai.spots(for: photo(9), names: names)
            XCTAssertNil(lost)
            _ = await ai.spots(for: photo(8), names: names)
            XCTAssertEqual(sent.count, 1, "失敗のすぐあとに、また頼んだ")
            fails = false
            clock.addTimeInterval(pause)
            let found = await ai.spots(for: photo(9), names: names)
            XCTAssertEqual(found?.count, 1, "失敗を答えと覚えた")
            PhotoPlaceAI.removeData(for: "a", defaults: defaults)
        }
    }

    func testUnreadablePhotoIsNotTriedAgain() async throws {
        await accept()
        let names = try names()
        let refused = ai { throw PhotoPlaceService.Failure.badImage }
        _ = await refused.spots(for: photo(1), names: names)
        _ = await refused.spots(for: photo(1), names: names)
        XCTAssertEqual(sent.count, 1)
        let small = ai()
        small.shrink = { _ in nil }
        let none = await small.spots(for: photo(2), names: names)
        XCTAssertEqual(none, [])
        XCTAssertEqual(sent.count, 1, "縮められない写真を送った")
    }

    // MARK: - 3. 台帳の名前

    func testOnlyExactLedgerNamesAreShown() throws {
        let names = try names()
        func match(_ name: String, en: String = "", area: String = "", country: String = "") -> [String] {
            names.match([.init(name: name, nameEn: en, area: area, country: country)]).map(\.slug)
        }
        XCTAssertEqual(match("角島大橋"), ["tsunoshima"])
        XCTAssertEqual(match("架空の岬"), [], "台帳に無い名前を出した")
        XCTAssertEqual(match("角島"), [], "含むだけの名前を出した")
        XCTAssertEqual(match("角島大橋の夕日"), [])
        XCTAssertEqual(match("鹿苑寺"), ["kinkaku"], "かっこ書きを外した名前")
        XCTAssertEqual(match("金閣"), ["kinkaku"], "別名")
        XCTAssertEqual(match("", en: "KINKAKUJI"), ["kinkaku"])
        XCTAssertEqual(match("", en: "zocalo"), ["zocalo"])
        XCTAssertEqual(match("ｶﾗｽ"), ["karasu"])
        XCTAssertEqual(match("ガラス"), [], "濁点を落とした")
        XCTAssertEqual(match("下書きの岬"), [], "公開していない所を出した")
        XCTAssertEqual(match("長谷寺", area: "神奈川県 鎌倉市"), ["hase-kana"])
        XCTAssertEqual(match("長谷寺"), ["hase-nara", "hase-kana"])
        XCTAssertEqual(match(""), [])
        XCTAssertEqual(names.match([.init(name: "金閣"), .init(name: "角島大橋"), .init(name: "鹿苑寺")]).map(\.slug), ["kinkaku", "tsunoshima"])
    }

    // MARK: - 探す順、下書き

    private func search(text: String?, answer: [OfficialSpot]?, asked: @escaping () -> Void) throws -> PlaceCandidateSearch {
        let catalog = ScreenshotPlaceCatalog(index: [try spot("tsunoshima", "角島大橋", prefecture: "山口県")], aliases: [:], offices: [])
        return PlaceCandidateSearch(sources: .init(readLines: { _ in text.map(ScreenshotPlaces.lines) }, spots: { answer ?? [] },
                                                   catalog: { catalog }, ai: { _ in asked(); return answer }),
                                    hints: UploadPlaceHintsModel(findNearby: { _ in [] }, libraryCoordsNear: { _ in nil },
                                                                 canReadLibrary: { false }))
    }

    private func pending(coords: Photo.Coords? = nil) -> PendingPhoto {
        PendingPhoto(prepared: ImagePreparer.Prepared(data: photo(1), fileName: "a.jpg", contentType: "image/jpeg", exif: nil,
                                                      coords: coords, takenOn: nil))
    }

    func testAIIsAskedOnlyWhenTheDeviceFinishedWithNothing() async throws {
        let irabu = try spot("irabu", "伊良部大橋", prefecture: "沖縄県")
        var asked = 0
        func find(_ text: String?, _ item: PendingPhoto, attaches: Bool = true) async -> PlaceCandidates.Outcome {
            await (try! search(text: text, answer: [irabu], asked: { asked += 1 })).find(for: item, in: [item], attaches: attaches)
        }
        let text = await find("角島大橋", pending())
        XCTAssertEqual(text.found.map(\.name), ["角島大橋"])
        XCTAssertFalse(text.askedAI)
        let unread = await find(nil, pending())
        XCTAssertFalse(unread.isComplete)
        _ = await find("", pending(coords: .init(lat: 35, lng: 135)))
        _ = await find("", pending(), attaches: false)
        XCTAssertEqual(asked, 0, "端末で見つかった、読み切れない、位置のある、オフの写真を見せた")
        let shown = await find("", pending())
        XCTAssertEqual(shown.found.map(\.source), [.ai])
        XCTAssertTrue(shown.askedAI)
        XCTAssertEqual(asked, 1)

        // ほかの写真を足して探し直しても、同じ写真は見せない
        let keeps = try search(text: "", answer: [], asked: { asked += 1 })
        let item = pending()
        _ = await keeps.find(for: item, in: [item], attaches: true)
        _ = await keeps.find(for: item, in: [item, pending()], attaches: true)
        XCTAssertEqual(asked, 2)
        // 頼めなかった回は、端末の分は探し終え、AI には見せていない
        let refused = try await search(text: "", answer: nil, asked: {}).find(for: item, in: [item], attaches: true)
        XCTAssertEqual(refused, .init(found: [], isComplete: true, askedAI: false))
    }

    func testDraftsContinueWithAIOnceAllowed() async throws {
        let library = DraftLibrary(defaults: defaults, directory: directory)
        library.heldDraftIds = { [] }
        let id = UUID().uuidString
        let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(id))
        let item = UploadDraftStore.Item(imageFile: "", fileName: "a.jpg", contentType: "image/jpeg", exif: nil, latitude: nil, longitude: nil,
                                         takenOn: nil, dominantColor: nil, title: "", caption: "", location: "", photoPlaceName: nil,
                                         locationClearedByUser: false, pickedLatitude: nil, pickedLongitude: nil, recipe: nil)
        let fields = UploadDraftStore.Draft(items: [], tagsText: "", category: "", published: true, audience: "everyone", song: nil,
                                            selectedAlbumId: nil, groupsAsOnePost: false, savedAt: UploadDraftStore.savedAtString(Date()))
        XCTAssertTrue(store.save([.init(imageData: photo(1), item: item)], fields: fields, for: "a"))
        let irabu = try spot("irabu", "伊良部大橋", prefecture: "沖縄県")
        var allowed = false, asked = 0, answer = [irabu]
        let finder = DraftPlaceFinder(library: library, defaults: defaults, directory: directory)
        finder.isQuiet = { true }
        finder.sleep = { _ in await Task.yield() }
        finder.canAskAI = { allowed }
        finder.makeSearch = { try! self.search(text: "", answer: allowed ? answer : nil, asked: { asked += allowed ? 1 : 0 }) }
        func settle() async throws {
            for _ in 0..<2_000 where finder.isRunning { try await Task.sleep(nanoseconds: 2_000_000) }
            XCTAssertFalse(finder.isRunning)
        }
        func record() -> DraftPlaceStore.Record? { store.places(for: "a")?.read().values.first }

        finder.userChanged(to: "a")
        try await settle()
        XCTAssertEqual(record()?.places, [])
        XCTAssertNil(record()?.askedAI)
        finder.becameActive()
        try await settle()
        XCTAssertEqual(asked, 0)

        allowed = true
        finder.allowedAI()
        try await settle()
        XCTAssertEqual(record()?.places?.map(\.name), ["伊良部大橋"])
        XCTAssertEqual(record()?.places?.map(\.source), [PlaceCandidate.Source.ai.rawValue])
        XCTAssertEqual(record()?.askedAI, true)
        // 見せても無かった写真を、前面に戻るたびに見せない
        XCTAssertTrue(store.save([.init(imageData: photo(2), item: item)], fields: fields, for: "a"))
        answer = []
        finder.becameActive()
        try await settle()
        XCTAssertEqual(record()?.places, [])
        XCTAssertEqual(asked, 2)
        finder.becameActive()
        try await settle()
        XCTAssertEqual(asked, 2, "見せた写真をまた見せた")
    }

    func testScreenLooksAgainOnlyAfterAllowing() async throws {
        let item = pending()
        let model = UploadPlaceCandidatesModel()
        let cards = [PlaceCandidate(place: .spot(try spot("irabu", "伊良部大橋")), source: .ai)]
        var finds = 0
        await model.refresh(shown: [item], in: [item], attaches: true, using: .init(find: { _ in finds += 1; return .init(found: []) }))
        XCTAssertTrue(model.foundNothing(for: item, attaches: true))
        XCTAssertFalse(model.foundNothing(for: item, attaches: false))
        let key = model.key(shown: [item], in: [item], attaches: true)
        model.allowedAI(in: [item])
        XCTAssertNotEqual(model.key(shown: [item], in: [item], attaches: true), key, "許しても探し直さない")
        XCTAssertEqual(model.area(for: item, attaches: true), .searching)
        await model.refresh(shown: [item], in: [item], attaches: true, using: .init(find: { _ in finds += 1; return .init(found: cards) }))
        XCTAssertEqual(finds, 2)
        XCTAssertEqual(model.area(for: item, attaches: true), .cards(cards, query: ""))

        // 下書きの間に端末の中では無かった写真は、開いてから AI に続きを頼む。見せてあれば探さない
        for continues in [true, false] {
            let opened = UploadPlaceCandidatesModel()
            var looked = 0
            await opened.refresh(shown: [item], in: [item], attaches: true, using: .init(
                find: { _ in looked += 1; return .init(found: cards) }, saved: { _ in [] }, continuesWithAI: { _ in continues }))
            XCTAssertEqual(looked, continues ? 1 : 0)
        }
    }

    // MARK: - 送る口

    private func service() -> PhotoPlaceService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                            session: URLSession(configuration: config))
        return PhotoPlaceService(api: api, defaults: defaults)
    }

    private func failure(_ status: Int, _ body: String) async -> PhotoPlaceService.Failure? {
        StubProtocol.respond(status: status, body: body)
        do { _ = try await service().find(photo(1), for: "a"); return nil } catch { return error as? PhotoPlaceService.Failure }
    }

    func testRequestCarriesOnlyThePhotoAndLanguage() async throws {
        await accept()
        AIServerConsent.userChanged(to: "a")
        StubProtocol.reset()
        StubProtocol.respond(status: 200, body: #"{"candidates":[{"name":"角島大橋","nameEn":"","area":"山口県","country":"日本","confidence":"mid"},{"name":"ソカロ"}],"remaining":{"day":19,"month":99}}"#)
        let reply = try await service().find(photo(7), for: "a")
        XCTAssertEqual(reply.candidates, [.init(name: "角島大橋", area: "山口県", country: "日本"), .init(name: "ソカロ")])
        XCTAssertEqual(reply.remaining?.day, 19)
        XCTAssertEqual(StubProtocol.requests, ["POST /user/photo-place"])
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(StubProtocol.lastBody)) as? [String: String])
        XCTAssertEqual(Set(body.keys), ["image", "lang"], "写真と言葉のほかを送った")
        XCTAssertEqual(body["image"], photo(7).base64EncodedString())
    }

    func testServiceRefusesWithoutConsentOrForAnotherPerson() async throws {
        StubProtocol.reset()
        StubProtocol.respond(status: 200, body: #"{"candidates":[]}"#)
        AIServerConsent.userChanged(to: "a")
        do { _ = try await service().find(photo(1), for: "a"); XCTFail("許していないのに送った") } catch { XCTAssertTrue(error is AIServerConsent.NotAccepted) }
        await accept()
        AIServerConsent.userChanged(to: "b")
        do { _ = try await service().find(photo(1), for: "a"); XCTFail("人が替わったのに送った") } catch { XCTAssertTrue(error is AIServerConsent.NotAccepted) }
        XCTAssertEqual(StubProtocol.requestCount, 0)
    }

    func testRefusalsAndMissingEndpointAreQuietFailures() async throws {
        await accept()
        AIServerConsent.userChanged(to: "a")
        StubProtocol.reset()
        for reason in [AskLimitReason.day, .month, .userCost, .global] {
            let got = await failure(429, #"{"code":"limit","reason":"\#(reason.rawValue)","quota":{"tier":"free","kind":"photo"}}"#)
            XCTAssertEqual(got, .limit(reason))
        }
        let bad = await failure(400, #"{"error":"x","code":"bad_image"}"#)
        XCTAssertEqual(bad, .badImage)
        for (status, body) in [(404, "Not Found"), (500, ""), (403, "{}"), (200, "<html>"), (200, "{}")] {
            let got = await failure(status, body)
            XCTAssertEqual(got, .unavailable, "\(status) \(body)")
        }
        // 口がまだ無くても、画面には「候補なし」としか伝わらない
        let ai = PhotoPlaceAI(defaults: defaults, currentUserId: { "a" })
        ai.shrink = { $0 }
        let service = service()
        ai.send = { try await service.find($0, for: $1) }
        StubProtocol.respond(status: 404, body: "Not Found")
        let none = await ai.spots(for: photo(1), names: try names())
        XCTAssertNil(none)
        XCTAssertFalse(ai.canAsk)
    }

    #if canImport(Darwin)
    /// 縮めた写真: 長い辺 1024、向きを直し、付帯情報なし、大きさの上限の中。小さい写真は拡大しない（本物の絵の係は Mac だけ）
    func testShrinksToTheAgreedSize() throws {
        func jpeg(_ width: Int, _ height: Int) throws -> Data {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let out = NSMutableData()
            let to = try XCTUnwrap(CGImageDestinationCreateWithData(out as CFMutableData, "public.jpeg" as CFString, 1, nil))
            CGImageDestinationAddImage(to, try XCTUnwrap(context.makeImage()),
                                       [kCGImagePropertyOrientation: 6,
                                        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 34.3]] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(to))
            return out as Data
        }
        func size(_ data: Data) throws -> [Int] {
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let all = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            XCTAssertNil(all[kCGImagePropertyGPSDictionary], "位置が残っている")
            return [try XCTUnwrap(all[kCGImagePropertyPixelWidth] as? Int), try XCTUnwrap(all[kCGImagePropertyPixelHeight] as? Int)]
        }
        let large = try XCTUnwrap(PhotoPlaceAI.smallJPEG(jpeg(2000, 1000)))
        XCTAssertEqual(try size(large), [512, 1024])
        XCTAssertLessThanOrEqual(large.count, PhotoPlaceAI.maxBytes)
        XCTAssertEqual(try size(XCTUnwrap(PhotoPlaceAI.smallJPEG(jpeg(400, 300)))), [300, 400])
        XCTAssertNil(PhotoPlaceAI.smallJPEG(try jpeg(400, 40)))
        XCTAssertNil(PhotoPlaceAI.smallJPEG(Data([1, 2, 3])))
    }
    #endif
}
