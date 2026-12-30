import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 🔴 **親しい友達を選んだストーリーが、フォロワー全員に出ない**（札 #1108）。
/// 範囲を運ぶ所を1つずつ通す: 送る要求、続けて送る並び、送り直し、起動し直し、作る画面へ戻す道、下書き、複製
@MainActor
final class StoryAudienceTests: XCTestCase {

    private struct Boom: Error {}
    private var session: URLSession!
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("audience-\(UUID().uuidString)")
        suite = "audience-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        StubProtocol.reset()
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: - 送る要求

    private func service() -> StoryService {
        StoryService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                    tokenProvider: StubTokenProvider(token: "t"), session: session))
    }

    private let media = StoryService.UploadedMedia(
        key: "uploads/me/abc.jpg", publicUrl: "https://bucket.example/uploads/me/abc.jpg", uploadedAt: Date())

    private func sentBody() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(StubProtocol.lastBody)) as? [String: Any])
    }

    func testCloseFriendsIsSentAndFollowersSendsNothing() async throws {
        StubProtocol.respond(status: 201, body: #"{"success":true}"#)
        try await service().createRecord(media, audience: .closeFriends, caption: nil, location: nil, coords: nil)
        XCTAssertEqual(try sentBody()["audience"] as? String, "closeFriends")
        try await service().createRecord(media, audience: .followers, caption: nil, location: nil, coords: nil)
        XCTAssertNil(try sentBody()["audience"], "フォロワーのときは欄ごと送らない")
    }

    /// 送り直し（画像は上がっている）でも、並びの範囲のまま行を作る
    func testResendKeepsTheAudience() async throws {
        StubProtocol.respondInOrder([(200, "[]"), (201, #"{"success":true}"#)])
        var job = job(1, .closeFriends)
        job.uploaded = media
        try await service().post(job, ownerId: "me", record: { _ in })
        XCTAssertEqual(try sentBody()["audience"] as? String, "closeFriends")
    }

    // MARK: - 並び

    private func job(_ n: UInt8, _ audience: StoryAudience, editable: Bool = false) -> StoryUploadCenter.Job {
        var job = StoryUploadCenter.Job(audience: audience, imageData: Data([n]), caption: "", location: "", coords: nil,
                                        song: nil, durationSec: 5, archive: false)
        if editable { job.editShot = shot(n) }
        return job
    }

    private func shot(_ n: UInt8) -> StoryDraftStore.ShotInput {
        StoryDraftStore.ShotInput(imageData: Data([n]), fileName: "\(n).jpg", contentType: "image/jpeg",
                                  coords: nil, overlays: [])
    }

    private func settle(_ center: StoryUploadCenter) async {
        for _ in 0..<500 {
            if case .sending = center.phase { await Task.yield(); continue }
            return
        }
    }

    /// 続けて送る途中で圏外になり、送り直しても、全部の1本が親しい友達のまま
    func testEveryShotKeepsTheAudienceAcrossARetry() async {
        let center = StoryUploadCenter()
        var sent: [StoryAudience] = []
        var fails = true
        center.start([job(1, .closeFriends), job(2, .closeFriends), job(3, .closeFriends)], ownerId: "me",
                     currentUserId: { "me" }, send: { job, _ in
            if job.imageData == Data([2]), fails { fails = false; throw APIError.unreachable }
            sent.append(job.audience)
        })
        await settle(center)
        center.retry()
        await settle(center)
        XCTAssertEqual(sent, [.closeFriends, .closeFriends, .closeFriends])
    }

    /// 失敗した並びを端末に書かせ、必要なら書き換えてから、起動し直して送る
    private func sentAfterRelaunch(_ jobs: [StoryUploadCenter.Job],
                                   edit: (inout [String: Any]) -> Void = { _ in }) async throws -> [StoryAudience] {
        let center = StoryUploadCenter(directory: directory)
        center.start(jobs, ownerId: "me", currentUserId: { "me" }, send: { _, _ in throw Boom() })
        await settle(center)
        let url = directory.appendingPathComponent("queue.json")
        var queue = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        queue["jobs"] = try XCTUnwrap(queue["jobs"] as? [[String: Any]]).map { entry in
            var entry = entry
            edit(&entry)
            return entry
        }
        try JSONSerialization.data(withJSONObject: queue).write(to: url)

        let relaunched = StoryUploadCenter(directory: directory)
        var sent: [StoryAudience] = []
        relaunched.configure(currentUserId: { "me" }, send: { job, _ in sent.append(job.audience) },
                             discardUpload: { _ in })
        relaunched.retry()
        await settle(relaunched)
        return sent
    }

    func testAudienceSurvivesARelaunch() async throws {
        let sent = try await sentAfterRelaunch([job(1, .closeFriends), job(2, .followers)])
        XCTAssertEqual(sent, [.closeFriends, .followers])
    }

    /// 書いた値が壊れていたら狭い側。文字でない値も同じ
    func testBrokenStoredAudienceIsReadAsCloseFriends() async throws {
        let unknown = try await sentAfterRelaunch([job(1, .followers)]) { $0["audience"] = "everybody" }
        XCTAssertEqual(unknown, [.closeFriends])
        let number = try await sentAfterRelaunch([job(1, .followers)]) { $0["audience"] = 3 }
        XCTAssertEqual(number, [.closeFriends])
    }

    /// 前の版の並びには欄が無い（範囲を選べなかった＝フォロワー）。今の版はフォロワーのときも必ず書く
    func testQueueFromTheOldVersionGoesToFollowers() async throws {
        var written: [Bool] = []
        let sent = try await sentAfterRelaunch([job(1, .followers)]) { entry in
            written.append(entry["audience"] != nil)
            entry["audience"] = nil
        }
        XCTAssertEqual(written, [true])
        XCTAssertEqual(sent, [.followers])
    }

    /// 言葉の判定で断られて作る画面へ戻す道
    func testTakingBackForEditingKeepsTheAudience() async {
        for (audiences, expected) in [([StoryAudience.closeFriends, .closeFriends], StoryAudience.closeFriends),
                                      ([.followers, .closeFriends], .closeFriends),
                                      ([.followers, .followers], .followers)] {
            let center = StoryUploadCenter()
            center.start(audiences.map { job(1, $0, editable: true) }, ownerId: "me", currentUserId: { "me" },
                         send: { _, _ in throw APIError.server(status: 400, message: APIError.contentRejectedMessage) })
            await settle(center)
            XCTAssertEqual(center.takeBackForEditing()?.audience, expected)
        }
    }

    // MARK: - 載せる準備の途中

    /// 準備をしたままシートを開かせない（選んでいる間に、前の相手へ載る）
    func testOpeningTheSheetStopsThePreparation() {
        XCTAssertEqual(StorySimpleRules.audienceTap(preparing: false, locked: false), .open)
        XCTAssertEqual(StorySimpleRules.audienceTap(preparing: true, locked: false), .stopAndOpen)
        XCTAssertEqual(StorySimpleRules.audienceTap(preparing: true, locked: true), .ignore)
    }

    /// 押した時点と今の画面で相手が違えば狭い方
    func testNarrowestAudienceWins() {
        XCTAssertEqual(StoryAudience.narrowest([.followers, .closeFriends]), .closeFriends)
        XCTAssertEqual(StoryAudience.narrowest([.closeFriends, .followers]), .closeFriends)
        XCTAssertEqual(StoryAudience.narrowest([.followers, .followers]), .followers)
    }

    // MARK: - 下書き

    private func store(_ slot: StoryDraftStore.Slot) -> StoryDraftStore {
        let store = StoryDraftStore(defaults: defaults, directory: directory, slot: slot)
        store.use(userId: "a")
        return store
    }

    func testDraftKeepsTheAudience() async {
        for audience in StoryAudience.allCases {
            let id = UUID().uuidString
            XCTAssertTrue(store(.entry(id)).save(audience: audience, shots: [shot(1), shot(2)], caption: "", location: "",
                                                 song: nil, durationSec: 5, savedAt: "1"))
            XCTAssertEqual(store(.entry(id)).draft?.audience, audience)
        }
    }

    /// 裏に回ったときの自動の書きかけ
    func testAutoDraftKeepsTheAudience() async {
        let saved = await store(.auto).saveInBackground(
            audience: .closeFriends, shots: [shot(1)], caption: "", location: "", song: nil, durationSec: 5,
            archive: false, allowReplies: true, basedOn: nil, savedAt: "1")
        XCTAssertTrue(saved)
        XCTAssertEqual(store(.auto).draft?.audience, .closeFriends)
    }

    func testDuplicatedDraftKeepsTheAudience() async throws {
        let id = UUID().uuidString
        XCTAssertTrue(store(.entry(id)).save(audience: .closeFriends, shots: [shot(1)], caption: "", location: "",
                                             song: nil, durationSec: 5, savedAt: DraftLibrary.storyStamp(Date())))
        let library = DraftLibrary(defaults: defaults, directory: directory)
        let copy = try XCTUnwrap(library.duplicate(id, kind: .story, for: "a"))
        XCTAssertEqual(store(.entry(copy)).draft?.audience, .closeFriends)
    }

    /// 複製で1枚の中身を落とさない（2026-12-30。紹介した写真の id が、1枚目は保存で、2枚目からは複製で落ち、
    /// 「写真を見る」が出なかった）
    func testDuplicatedDraftKeepsEveryPartOfTheShot() async throws {
        let id = UUID().uuidString
        var input = shot(1)
        input.coords = Photo.Coords(lat: 35, lng: 139)
        input.overlays = [TextOverlay(text: "旅")]
        input.framing = PhotoFraming(scale: 2)
        input.vote = StoryVoteDraft(question: "どっち", optionA: "海", optionB: "山", x: 0.5, y: 0.5, size: 1)
        input.filter = StoryFilterChoice(id: "warm", strength: 0.5)
        input.sharedPhotoId = "photo-1"
        XCTAssertTrue(store(.entry(id)).save(audience: .followers, shots: [input, input], caption: "", location: "",
                                             song: nil, durationSec: 5, savedAt: DraftLibrary.storyStamp(Date())))
        let library = DraftLibrary(defaults: defaults, directory: directory)
        let copy = try XCTUnwrap(library.duplicate(id, kind: .story, for: "a"))
        var originals = try XCTUnwrap(store(.entry(id)).draft).shots
        let copies = try XCTUnwrap(store(.entry(copy)).draft).shots
        XCTAssertEqual(originals.map(\.sharedPhotoId), ["photo-1", "photo-1"], "下書きに残していない")
        XCTAssertEqual(copies.count, originals.count)
        for (i, copied) in copies.enumerated() { originals[i].imageFile = copied.imageFile }
        XCTAssertEqual(copies, originals)
    }

    func testStoredValueReading() throws {
        struct Box: Decodable { let audience: StoryAudience? }
        func read(_ json: String) throws -> StoryAudience {
            .restored(try JSONDecoder().decode(Box.self, from: Data(json.utf8)).audience)
        }
        XCTAssertEqual(try read(#"{}"#), .followers, "前の版の下書き")
        XCTAssertEqual(try read(#"{"audience":"followers"}"#), .followers)
        XCTAssertEqual(try read(#"{"audience":"closeFriends"}"#), .closeFriends)
        XCTAssertEqual(try read(#"{"audience":"family"}"#), .closeFriends)
        XCTAssertEqual(try read(#"{"audience":{}}"#), .closeFriends)
    }

    /// 相手を変えただけでも、閉じるときに確かめる（黙って閉じると選び直しが消える）
    func testChangingOnlyTheAudienceIsAChange() {
        let before = StoryComposerContent(shotIds: [UUID()], overlays: [[]], caption: "", location: "", song: nil,
                                          durationSec: 5, archive: true)
        var after = before
        after.audience = .closeFriends
        XCTAssertEqual(StoryComposerView.leave(before, restored: before), .now)
        XCTAssertEqual(StoryComposerView.leave(after, restored: before), .confirm)
    }

    // MARK: - 人数

    func testCountStates() async {
        let model = StoryCloseFriendsModel()
        XCTAssertEqual(model.count, .checking)
        await model.load(for: "a") { ["x", "y", "x"] }
        XCTAssertEqual(model.count, .known(2))
        await model.load(for: "a") { throw Boom() }
        XCTAssertEqual(model.count, .failed, "読めなかったのに人数を出した")
        XCTAssertEqual(model.count.title, "—")
        await model.load(for: "a") { [] }
        XCTAssertEqual(model.count, .known(0))
    }

    /// 前の人数は読み直しの間も出したまま。人が替わったら出さない
    func testPreviousCountIsKeptOnlyForTheSamePerson() async {
        let model = StoryCloseFriendsModel()
        await model.load(for: "a") { ["x"] }
        await model.load(for: "a") { XCTAssertEqual(model.count, .known(1)); return ["x"] }
        await model.load(for: "a", clearing: true) { XCTAssertEqual(model.count, .checking); return ["x"] }
        await model.load(for: "b") { XCTAssertEqual(model.count, .checking); return [] }
        XCTAssertEqual(model.count, .known(0))
    }

    /// 後から始めた読み込みが勝つ
    func testLateAnswerDoesNotOverwriteTheNewerOne() async {
        let model = StoryCloseFriendsModel()
        await model.load(for: "a") {
            await model.load(for: "a") { ["x", "y"] }
            return []
        }
        XCTAssertEqual(model.count, .known(2))
    }

    /// 0人と分かっているときだけ止める
    func testOnlyAKnownEmptyListStopsPosting() {
        XCTAssertTrue(StoryCloseFriendsCount.known(0).needsPicking(for: .closeFriends))
        XCTAssertFalse(StoryCloseFriendsCount.known(0).needsPicking(for: .followers))
        for count in [StoryCloseFriendsCount.checking, .failed, .known(1)] {
            XCTAssertFalse(count.needsPicking(for: .closeFriends))
        }
    }
}
