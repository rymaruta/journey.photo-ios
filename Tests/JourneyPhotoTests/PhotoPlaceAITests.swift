import ImageIO
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 端末の中で分からなかった写真を AI に見せる（2026-12-26 owner 承認）。固定したいのは:
///  1. 許す前、オフにした後、別の人、「地図に位置を載せる」がオフの時は、1枚も送らない
///  2. 1枚につき1回。上限に届いたらその日（その月）は頼まない。圏外と失敗は続けて試さない
///  3. 画面: 頼めなかった写真を「無かった」と決めない。遅れた答えで、打っている欄を動かさない（名前の突き合わせは `PhotoPlaceNamesTests`）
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

    private func spot(_ slug: String, _ name: String, en: String? = nil, prefecture: String? = nil, city: String? = nil,
                      country: String? = nil, aliases: [String]? = nil, stage: String = "published") throws -> OfficialSpot {
        var region: [String: Any] = [:]
        region["prefecture"] = prefecture
        region["country"] = country
        region["city"] = city
        var row: [String: Any] = ["spotId": "sp_\(slug)", "slug": slug, "name": name, "stage": stage, "region": region,
                                  "coords": ["lat": 34.35, "lng": 130.89]]
        row["nameEn"] = en
        row["aliases"] = aliases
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

    /// 名前は同じで決まらなかった所も一緒に覚える（送り直さない）。その欄の無い前の版の控えも読める
    func testSameNamesAreRememberedWithTheAnswer() async throws {
        await accept()
        let names = try names()
        let ai = ai { .init(candidates: [.init(name: "長谷寺", country: "日本")]) }
        let unasked = await ai.sameNames(for: photo(1), names: names)
        XCTAssertEqual(unasked, [])
        let found = await ai.spots(for: photo(1), names: names)
        XCTAssertEqual(found, [])
        let reopened = await self.ai().sameNames(for: photo(1), names: names)
        XCTAssertEqual(reopened.map(\.slug), ["hase-nara", "hase-kana"])

        let key = try XCTUnwrap(PerUserFlag.key(base: PhotoPlaceAI.answersKey, userId: "a"))
        var rows = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(defaults.data(forKey: key))) as? [[String: Any]])
        rows[0]["sameNames"] = nil
        rows[0]["spots"] = ["sp_tsunoshima"]
        defaults.set(try JSONSerialization.data(withJSONObject: rows), forKey: key)
        let before = await ai.spots(for: photo(1), names: names)
        let none = await ai.sameNames(for: photo(1), names: names)
        XCTAssertEqual(before?.map(\.name), ["角島大橋"])
        XCTAssertEqual(none, [])
        XCTAssertEqual(sent.count, 1)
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

    /// 休みは送った時刻の日と月で決める。答えが境目をまたいで届いても、次の日や月まで休まない
    func testRestIsCountedFromWhenThePhotoWasSent() async throws {
        await accept()
        let names = try names()
        for refused in [true, false] {
            // 日本時間の月末 23:59:58 に送り、次の月の 0:00:01 に届く
            clock = ISO8601DateFormatter().date(from: "2026-12-31T14:59:58Z")!
            defaults.removeObject(forKey: "\(PhotoPlaceAI.restKey):a")
            let ai = ai { [unowned self] in
                self.clock.addTimeInterval(3)
                if refused { throw PhotoPlaceService.Failure.limit(.month) }
                return .init(candidates: [], remaining: .init(day: 0, month: 0))
            }
            _ = await ai.spots(for: photo(refused ? 1 : 2), names: names)
            XCTAssertEqual(sent.count, refused ? 1 : 2)
            XCTAssertTrue(ai.canAsk, "新しい月を丸ごと休んだ")
        }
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

    /// 送ったあとで返事を失った写真は、もう1回だけ送る（アプリを開き直しても数えている）
    func testLostReplyIsSentAgainOnlyOnce() async throws {
        await accept()
        let names = try names()
        for round in 1...4 {
            let ai = ai { throw PhotoPlaceService.Failure.lost }
            let found = await ai.spots(for: photo(1), names: names)
            XCTAssertEqual(found, round == 1 ? nil : [])
            clock.addTimeInterval(3600)
        }
        XCTAssertEqual(sent.count, 2)
        // 返事を失ったあとの混雑は、送った回に数えない
        sent = []
        var answers: [PhotoPlaceService.Failure?] = [.lost, .unavailable, .offline, nil]
        for _ in 0..<4 {
            let ai = ai { if let failure = answers.removeFirst() { throw failure }; return .init(candidates: [.init(name: "角島大橋")]) }
            let found = await ai.spots(for: photo(2), names: names)
            XCTAssertEqual(found?.count, answers.isEmpty ? 1 : nil)
            clock.addTimeInterval(3600)
        }
    }

    func testBackOnlineEndsOnlyTheOfflineRest() async throws {
        await accept()
        let names = try names()
        for (failure, ready) in [(PhotoPlaceService.Failure.offline, true), (.unavailable, false)] {
            let ai = ai { throw failure }
            _ = await ai.spots(for: photo(1), names: names)
            XCTAssertFalse(ai.canAsk)
            XCTAssertEqual(ai.wait, ready ? PhotoPlaceAI.offlinePause : PhotoPlaceAI.failurePause)
            ai.backOnline()
            XCTAssertEqual(ai.canAsk, ready)
        }
        let full = ai { throw PhotoPlaceService.Failure.limit(.month) }
        _ = await full.spots(for: photo(1), names: names)
        XCTAssertNil(full.wait, "上限の休みを画面で待つ")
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

    // MARK: - 探す順、下書き

    private func search(text: String?, answer: [OfficialSpot]?, asked: @escaping () -> Void) throws -> PlaceCandidateSearch {
        let catalog = ScreenshotPlaceCatalog(index: [try spot("tsunoshima", "角島大橋", prefecture: "山口県")], aliases: [:], offices: [])
        return PlaceCandidateSearch(sources: .init(readLines: { _ in text.map(ScreenshotPlaces.lines) }, spots: { answer ?? [] },
                                                   catalog: { catalog }, ai: { _, mayAsk in guard mayAsk() else { return nil }; asked(); return answer }),
                                    hints: UploadPlaceHintsModel(findNearby: { _ in [] }, libraryCoordsNear: { _ in nil },
                                                                 libraryAccess: { .denied }))
    }

    private func pending(coords: Photo.Coords? = nil) -> PendingPhoto {
        PendingPhoto(prepared: ImagePreparer.Prepared(data: photo(1), fileName: "a.jpg", contentType: "image/jpeg", exif: nil,
                                                      coords: coords, takenOn: nil))
    }

    func testDeviceSearchNeverAsksAndAnswersAreKeptPerPhoto() async throws {
        let irabu = try spot("irabu", "伊良部大橋", prefecture: "沖縄県")
        var asked = 0
        let item = pending(), located = pending(coords: .init(lat: 35, lng: 135))
        let text = try search(text: "角島大橋", answer: [irabu], asked: { asked += 1 })
        let found = await text.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(found.found.map(\.name), ["角島大橋"])
        XCTAssertFalse(found.isEmptyHanded)
        let unread = await (try search(text: nil, answer: [irabu], asked: { asked += 1 })).find(for: item, in: [item], attaches: true)
        XCTAssertFalse(unread.isEmptyHanded, "読み切れない写真を AI に回した")
        let quiet = try search(text: "", answer: [irabu], asked: { asked += 1 })
        let nothing = await quiet.find(for: item, in: [item], attaches: true)
        XCTAssertTrue(nothing.isEmptyHanded)
        XCTAssertEqual(asked, 0, "端末の中の探しで AI に見せた")

        let own = await quiet.askAI(for: located, in: [located])
        let typed = await quiet.askAI(for: item, in: [item]) { false }
        XCTAssertEqual(own, .notAsked)
        XCTAssertEqual(typed, .notAsked)
        XCTAssertEqual(asked, 0)
        let first = await quiet.askAI(for: item, in: [item])
        let second = await quiet.askAI(for: item, in: [item, pending()])
        XCTAssertEqual(first, second)
        guard case .found(let cards) = first else { return XCTFail("答えが無い") }
        XCTAssertEqual(cards.map(\.source), [.ai])
        XCTAssertEqual(asked, 1, "同じ写真をまた見せた")
    }

    /// 送る直前に見直す: 縮めている間に撮影地を打った写真は送らない
    func testTypedPhotoIsNotSent() async throws {
        await accept()
        let ai = ai(), names = try names()
        var typed = false
        let gate = DispatchSemaphore(value: 0)
        ai.shrink = { gate.wait(); return $0 }
        let work = Task { await ai.spots(for: self.photo(1), names: names, mayAsk: { !typed }) }
        try await Task.sleep(nanoseconds: 50_000_000)
        typed = true
        gate.signal()
        let found = await work.value
        XCTAssertNil(found)
        XCTAssertEqual(sent, [], "撮影地を打った写真を送った")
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
        finder.lookAgain()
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
        // 写真への許可が広がったら端末の中は探し直すが、AI には見せ直さない
        finder.libraryAccess = { .authorized }
        finder.becameActive()
        try await settle()
        XCTAssertEqual(record()?.libraryBreadth, 2)
        XCTAssertEqual(asked, 2, "許可が広がっただけで、AI にまた見せた")
    }

    /// 探している間に消した、撮影地を入れた下書きの写真は、送る直前に止める
    func testDraftGoneOrFilledWhileReadingIsNotSent() async throws {
        for fills in [true, false] {
            let library = DraftLibrary(defaults: defaults, directory: directory)
            library.heldDraftIds = { [] }
            let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(UUID().uuidString))
            func item(_ location: String) -> UploadDraftStore.Item {
                UploadDraftStore.Item(imageFile: "", fileName: "a.jpg", contentType: "image/jpeg", exif: nil, latitude: nil, longitude: nil,
                                      takenOn: nil, dominantColor: nil, title: "", caption: "", location: location, photoPlaceName: nil,
                                      locationClearedByUser: false, pickedLatitude: nil, pickedLongitude: nil, recipe: nil)
            }
            let fields = UploadDraftStore.Draft(items: [], tagsText: "", category: "", published: true, audience: "everyone", song: nil,
                                                selectedAlbumId: nil, groupsAsOnePost: false, savedAt: UploadDraftStore.savedAtString(Date()))
            XCTAssertTrue(store.save([.init(imageData: photo(1), item: item(""))], fields: fields, for: "a"))
            var asked = 0
            let finder = DraftPlaceFinder(library: library, defaults: defaults, directory: directory)
            finder.isQuiet = { true }
            finder.sleep = { _ in await Task.yield() }
            finder.canAskAI = { true }
            finder.aiWait = { nil }
            finder.makeSearch = {
                PlaceCandidateSearch(sources: .init(readLines: { _ in
                    // 字を読んでいる間に
                    if fills { _ = store.save([.init(imageData: self.photo(1), item: item("白石城"))], fields: fields, for: "a") } else { store.clear(for: "a") }
                    return []
                }, spots: { [] }, catalog: { nil }, ai: { _, mayAsk in if mayAsk() { asked += 1 }; return [] }),
                hints: UploadPlaceHintsModel(findNearby: { _ in [] }, libraryCoordsNear: { _ in nil }, libraryAccess: { .denied }))
            }
            finder.userChanged(to: "a")
            for _ in 0..<2_000 where finder.isRunning { try await Task.sleep(nanoseconds: 2_000_000) }
            XCTAssertEqual(asked, 0, fills ? "撮影地を入れた写真を送った" : "消した下書きの写真を送った")
        }
    }

    /// 休みが明けたら、アプリを開いたままでも下書きの続きを探す
    func testDraftsLookAgainWhenTheRestEnds() async throws {
        let library = DraftLibrary(defaults: defaults, directory: directory)
        library.heldDraftIds = { [] }
        let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .entry(UUID().uuidString))
        let item = UploadDraftStore.Item(imageFile: "", fileName: "a.jpg", contentType: "image/jpeg", exif: nil, latitude: nil, longitude: nil,
                                         takenOn: nil, dominantColor: nil, title: "", caption: "", location: "", photoPlaceName: nil,
                                         locationClearedByUser: false, pickedLatitude: nil, pickedLongitude: nil, recipe: nil)
        let fields = UploadDraftStore.Draft(items: [], tagsText: "", category: "", published: true, audience: "everyone", song: nil,
                                            selectedAlbumId: nil, groupsAsOnePost: false, savedAt: UploadDraftStore.savedAtString(Date()))
        XCTAssertTrue(store.save([.init(imageData: photo(1), item: item)], fields: fields, for: "a"))
        let irabu = try spot("irabu", "伊良部大橋", prefecture: "沖縄県")
        var answer: [OfficialSpot]?, waited: [Double] = []
        let finder = DraftPlaceFinder(library: library, defaults: defaults, directory: directory)
        finder.isQuiet = { true }
        finder.canAskAI = { true }
        finder.aiWait = { answer == nil ? 1800 : 0 }
        finder.sleep = { seconds in
            if seconds > 100 { waited.append(seconds); answer = [irabu] }
            await Task.yield()
        }
        finder.makeSearch = { try! self.search(text: "", answer: answer, asked: {}) }
        finder.userChanged(to: "a")
        for _ in 0..<2_000 where store.places(for: "a")?.read().values.first?.askedAI != true { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertEqual(store.places(for: "a")?.read().values.first?.places?.map(\.name), ["伊良部大橋"])
        XCTAssertEqual(waited, [1801])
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
        for asked in [false, true] {
            let opened = UploadPlaceCandidatesModel()
            var looked = 0
            await opened.refresh(shown: [item], in: [item], attaches: true, using: .init(
                find: { _ in .init(found: []) }, saved: { _ in [] }, askAI: { _ in looked += 1; return .found(cards) },
                canAskAI: { true }, savedAskedAI: { _ in asked }))
            XCTAssertEqual(looked, asked ? 0 : 1)
        }
    }

    // MARK: - 画面: 決まっていない写真、遅れた答え

    private func cards() throws -> [PlaceCandidate] { [PlaceCandidate(place: .spot(try spot("irabu", "伊良部大橋")), source: .ai)] }

    /// 圏外や休みで頼めなかった写真を「無かった」と決めない。合図があれば、何も出さずに探し直す
    func testUnaskedPhotoIsLookedAtAgainQuietly() async throws {
        let item = pending(), cards = try cards()
        var typed = item
        typed.location = "白石城"
        let model = UploadPlaceCandidatesModel()
        var answers: [PlaceCandidates.AIAnswer] = [.notAsked, .notAsked, .found(cards)], notes: [PlaceCandidates.Outcome] = []
        func finder() -> UploadPlaceCandidatesModel.Finder {
            .init(find: { _ in .init(found: []) }, answered: { answer, _ in notes.append(answer) }, askAI: { _ in answers.removeFirst() },
                  canAskAI: { true })
        }
        await model.refresh(shown: [item], in: [item], attaches: true, using: finder())
        XCTAssertEqual(notes, [.init(found: [])], "見せていないのに、AI にも見せたと残した")
        await model.refresh(shown: [item], in: [item], attaches: true, using: finder())
        XCTAssertEqual(answers.count, 2, "合図も無いのに探し直した")
        let key = model.key(shown: [item], in: [item], attaches: true)
        model.lookAgain()
        XCTAssertNotEqual(model.key(shown: [item], in: [item], attaches: true), key)
        XCTAssertEqual(model.area(for: item, attaches: true), .plain, "探し直しの札を出した")
        await model.refresh(shown: [item], in: [item], attaches: true, using: finder())
        XCTAssertEqual(answers.count, 1)
        // 撮影地を打った写真は探し直さない
        model.lookAgain()
        await model.refresh(shown: [typed], in: [typed], attaches: true, using: finder())
        XCTAssertEqual(answers.count, 1)
        // 休みが明けるまで待ってから
        var waited: [Double] = []
        model.sleep = { waited.append($0) }
        await model.lookAgainLater(after: 1800)
        XCTAssertEqual(waited, [1801])
        await model.refresh(shown: [item], in: [item], attaches: true, using: finder())
        XCTAssertEqual(model.area(for: item, attaches: true), .cards(cards, query: ""))
        // 決まったら、もう待たない
        await model.lookAgainLater(after: 0)
        XCTAssertEqual(waited.count, 1)
    }

    /// 画面を閉じた（投稿した、やめた）ら、まだ送っていない写真を送らない。待ち切れずに札を下げたあとでも
    func testClosingStopsPhotosNotYetSent() async throws {
        enum Way: CaseIterable { case cancelled, closed, cancelledLate }
        for way in Way.allCases {
            let item = pending(), model = UploadPlaceCandidatesModel()
            let started = AsyncStream<Void>.makeStream()
            var sent = 0, stopped = 0
            let finder = UploadPlaceCandidatesModel.Finder(find: { _ in .init(found: []) }, askAI: { _ in
                started.continuation.yield()
                // 表の読み込みと、写真の縮小
                try? await Task.sleep(nanoseconds: 300_000_000)
                if Task.isCancelled { stopped += 1; return .notAsked }
                sent += 1
                return .found([])
            }, canAskAI: { true })
            let screen = Task {
                await model.refresh(shown: [item], in: [item], attaches: true, aiLimit: way == .cancelledLate ? 0.02 : 5, using: finder)
                await model.finishAsking()
            }
            for await _ in started.stream { break }
            if way == .cancelledLate { try await Task.sleep(nanoseconds: 100_000_000) }
            if way == .closed { model.close() } else { screen.cancel() }
            await screen.value
            for _ in 0..<500 where sent + stopped == 0 { try await Task.sleep(nanoseconds: 2_000_000) }
            XCTAssertEqual(sent, 0, "\(way): 閉じたあとに送った")
            XCTAssertEqual(stopped, 1)
        }
        // 閉じたあとは、新しく頼みもしない
        let model = UploadPlaceCandidatesModel()
        model.close()
        await model.refresh(shown: [pending()], in: [], attaches: true, using: .init(
            find: { _ in .init(found: []) }, askAI: { _ in XCTFail("閉じたのに頼んだ"); return .notAsked }, canAskAI: { true }))
    }

    /// 送る直前の確かめ: 写真の持ち主がいまの人で、撮影地が空で、まだ画面にある
    func testOnlyTheOwnersBlankPhotoMayBeShown() {
        let session = URLSession(configuration: .ephemeral)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"), session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.locationPreference = UploadLocationPreference(defaults: defaults)
        let item = pending()
        model.items = [item]
        XCTAssertFalse(model.mayShowToAI(item.id, userId: nil), "持ち主の分からない写真")
        model.draftOwner = "a"
        XCTAssertTrue(model.mayShowToAI(item.id, userId: "a"))
        XCTAssertFalse(model.mayShowToAI(item.id, userId: "b"), "前の人の写真を、次の人の同意で送った")
        XCTAssertFalse(model.mayShowToAI(item.id, userId: nil))
        XCTAssertFalse(model.mayShowToAI(UUID(), userId: "a"), "外した写真")
        model.items[0].location = "白石城"
        XCTAssertFalse(model.mayShowToAI(item.id, userId: "a"))
    }

    /// 端末の中の上限は AI の答えにかからない。遅れて届いた答えも出し、下の欄を打っている間は待つ
    func testLateAnswersAppearWithoutMovingTheFieldBeingTyped() async throws {
        let cards = try cards()
        for (typing, location) in [(false, ""), (true, ""), (false, "白石城"), (true, "伊良部")] {
            let item = pending()
            let model = UploadPlaceCandidatesModel()
            let gate = AsyncStream<Void>.makeStream()
            var now = item, done: [PlaceCandidates.Outcome] = []
            await model.refresh(shown: [item], in: [item], attaches: true, limit: 5, aiLimit: 0.05, using: .init(
                find: { _ in .init(found: []) }, answered: { answer, _ in done.append(answer) },
                askAI: { _ in for await _ in gate.stream { break }; return .found(cards) },
                canAskAI: { true }, isTyping: { typing }))
            XCTAssertEqual(model.area(for: item, attaches: true), .plain, "待ち切れない札が残っている")
            now.location = location
            gate.continuation.yield()
            for _ in 0..<500 where done.last?.askedAI != true { try await Task.sleep(nanoseconds: 2_000_000) }
            XCTAssertEqual(done.last, .init(found: cards, askedAI: true), "遅れた答えを捨てた")
            if typing {
                XCTAssertEqual(model.area(for: now, attaches: true), .plain, "打っている間に札を出した")
                model.showLate(in: [now])
            }
            // 打った字に合わなければ見えず、合えば出る。欄を空に戻したら出る
            XCTAssertEqual(model.area(for: now, attaches: true).isCards, location != "白石城", "\(typing) \(location)")
            XCTAssertTrue(model.area(for: item, attaches: true).isCards, "字がある間に届いた答えを捨てた")
        }
        // 端末の中が早く終われば、AI は端末の上限より長くても待つ
        let item = pending(), model = UploadPlaceCandidatesModel()
        await model.refresh(shown: [item], in: [item], attaches: true, limit: 0.05, aiLimit: 5, using: .init(
            find: { _ in .init(found: []) }, askAI: { _ in try? await Task.sleep(nanoseconds: 200_000_000); return .found(cards) }, canAskAI: { true }))
        XCTAssertTrue(model.area(for: item, attaches: true).isCards)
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
        XCTAssertEqual(body["lang"], "ja", "英語の地域名では台帳と比べられない")
        XCTAssertEqual(StubProtocol.lastRequest?.timeoutInterval, 30, "サーバーの打ち切りより先にあきらめる")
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
        for (status, body) in [(404, "Not Found"), (503, #"{"code":"ai_busy"}"#), (429, #"{"message":"Too Many Requests"}"#), (403, "{}"), (200, "<html>"), (200, "{}")] {
            let got = await failure(status, body)
            XCTAssertEqual(got, .unavailable, "\(status) \(body)")
        }
        let crashed = await failure(500, "")
        XCTAssertEqual(crashed, .lost)
        for (code, want) in [(URLError.Code.timedOut, PhotoPlaceService.Failure.lost), (.networkConnectionLost, .lost),
                             (.notConnectedToInternet, .offline), (.cannotConnectToHost, .offline)] {
            StubProtocol.fail(with: URLError(code))
            do { _ = try await service().find(photo(1), for: "a"); XCTFail() } catch { XCTAssertEqual(error as? PhotoPlaceService.Failure, want) }
        }
        StubProtocol.reset()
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
