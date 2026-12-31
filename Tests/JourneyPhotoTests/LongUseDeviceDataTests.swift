import XCTest
@testable import JourneyPhoto

/// 端末に残る物・消えてはいけない物（使い続けると溜まる一時ファイル・退会・期限切れのログアウト）
@MainActor
final class LongUseDeviceDataTests: XCTestCase {

    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("longuse-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func write(_ path: String, modified: Date? = nil) throws {
        let url = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: url)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
    }

    private func names() throws -> Set<String> {
        Set(try FileManager.default.subpathsOfDirectory(atPath: directory.path))
    }

    // MARK: - 一時ファイル

    /// 1日以上前の動画・編集の元・旅の動画だけを消し、ほかの物には触らない
    func testSweepRemovesOnlyOldKnownFiles() throws {
        for path in ["story-video-1.mov", "trip-reel-kyoto.mp4", "photo-edit-sources/raw", "trip-reel-note.txt",
                     "CFNetworkDownload_1.tmp", "story-uploads/queue.json"] { try write(path) }
        XCTAssertEqual(TempFileSweep.run(in: directory, now: Date().addingTimeInterval(23 * 3600)), 0, "1日たっていないのに消している")
        XCTAssertEqual(TempFileSweep.run(in: directory, now: Date().addingTimeInterval(25 * 3600)), 3)
        XCTAssertEqual(try names(), ["photo-edit-sources", "trip-reel-note.txt", "CFNetworkDownload_1.tmp",
                                     "story-uploads", "story-uploads/queue.json"])
    }

    /// 🔴 選んだばかりの動画は、撮った日が何年前でも消さない（写したファイルの更新日は元の動画のまま）
    func testSweepKeepsAJustPickedOldVideo() throws {
        try write("story-video-picked.mov", modified: Date(timeIntervalSince1970: 1_000_000_000))
        XCTAssertEqual(TempFileSweep.run(in: directory), 0)
        XCTAssertEqual(try names(), ["story-video-picked.mov"], "使っている動画を消している")
    }

    /// 片づけの名前と、書く側の名前がそろっている
    func testSweepKnowsTheNamesTheWritersUse() {
        XCTAssertTrue(StoryVideoPipeline.temporaryURL(ext: "mov").lastPathComponent.hasPrefix(StoryVideoPipeline.temporaryPrefix))
        XCTAssertEqual(PhotoEditSources.directory.lastPathComponent, PhotoEditSources.folderName)
    }

    /// やめた機能の設定だけを消す（続けて撮れることを伝えた印）
    func testRetiredSettingsAreForgotten() throws {
        let name = "LongUseDeviceDataTests.retired"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "composeGuide.burstHintShown")
        defaults.set("thirds", forKey: "composition.last")
        TempFileSweep.forgetRetiredSettings(defaults)
        XCTAssertNil(defaults.object(forKey: "composeGuide.burstHintShown"))
        XCTAssertEqual(defaults.string(forKey: "composition.last"), "thirds")
    }

    // MARK: - 退会

    /// 🔴 ホームの札と輪・運営の画面の控えも、退会した人の分だけ消える
    func testDeletedAccountLeavesNoHomeMemos() throws {
        let suite = "longuse-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let digest = AwayDigest(likes: 1, comments: 0, follows: 0, faces: [], newestId: "n1")
        for id in ["gone-person", "other-person"] {
            DevelopProgressStore(defaults: defaults).close("trip", for: id)
            YearAgoRingStore(defaults: defaults).markSeen("2026-12-22", for: id)
            YearAgoRingStore(defaults: defaults).markPosted("2026-12-22", for: id)
            AwayDigestMemory(defaults: defaults).markShown(digest, for: id)
            NearbyWish.saveMemo(.init(day: "2026-12-22", shown: ["s"]), userId: id, defaults: defaults)
            AdminDeviceStore(defaults: defaults, userId: id).save(AdminActionLog())
            AdminDeviceStore(defaults: defaults, userId: id).save(.initial(now: Date()))
        }
        func keys(_ id: String) -> [String] { defaults.dictionaryRepresentation().keys.filter { $0.contains(id) }.sorted() }
        XCTAssertEqual(keys("gone-person").count, 7, "下ごしらえ: \(keys("gone-person"))")

        AccountLocalData.remove(userId: "gone-person", username: nil, defaults: defaults, draftDirectory: directory,
                                offlineTripsRoot: directory, passRoot: directory, feedbackRoot: directory,
                                michiStampsRoot: directory)
        XCTAssertEqual(keys("gone-person"), [], "退会したのに残っている")
        XCTAssertEqual(keys("other-person").count, 7, "別の人の控えまで消している")
    }

    // MARK: - 期限切れのログアウト

    private func auth(signedIn: Bool, defaults: UserDefaults, user: String = "u1") -> AuthStore {
        let store = AuthStore(gateway: AuthStoreGateway(
            isSignedIn: { signedIn }, currentUserId: { user }, currentUsername: { "name" }, isSessionExpired: { false },
            signOut: { .signedOut }, deleteUser: {}, latch: .forTesting(),
            signIn: { _, _ in true }))
        store.trailDefaults = defaults
        return store
    }

    /// 🔴 期限切れのあとアプリを終了して開き直しても、「期限切れ」のまま（本人が押したログアウトと混ぜない）
    func testExpiryIsRememberedAcrossARelaunch() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        let first = auth(signedIn: true, defaults: defaults)
        await first.restore()
        await first.expireSession()
        XCTAssertTrue(first.signedOutByExpiry)

        let relaunched = auth(signedIn: false, defaults: defaults)
        await relaunched.restore()
        XCTAssertNil(relaunched.userId)
        XCTAssertTrue(relaunched.signedOutByExpiry, "開き直すと送れなかったストーリーが捨てられる")

        // 入り直したら下ろす（その後に本人が押したログアウトで残りを取っておかない）
        await relaunched.signIn(email: "a@example.test", password: "x")
        XCTAssertEqual(relaunched.userId, "u1")
        XCTAssertFalse(relaunched.signedOutByExpiry)
    }

    /// 本人が押したログアウト・退会は、開き直しても「期限切れ」にしない
    func testPressedSignOutAndDeletionAreNotExpiry() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        let store = auth(signedIn: true, defaults: defaults)
        await store.restore()
        await store.expireSession()
        await store.restore()
        XCTAssertFalse(store.signedOutByExpiry, "ログイン中に戻ったのに印が残っている")
        await store.signOut()
        XCTAssertFalse(auth(signedIn: false, defaults: defaults).signedOutByExpiry)

        await store.restore()
        await store.expireSession()
        try await store.deleteCognitoUser()
        XCTAssertFalse(auth(signedIn: false, defaults: defaults).signedOutByExpiry)
    }

    /// 取っておいた並びは、同じ人が入り直せば残り、別の人なら捨てる
    func testKeptStoryIsOnlyForTheSamePerson() async {
        func queue() async -> StoryUploadCenter {
            let center = StoryUploadCenter(directory: directory.appendingPathComponent("stories"))
            struct Offline: Error {}
            center.start([.init(audience: .followers, imageData: Data([1]), caption: "", location: "", coords: nil, song: nil,
                                durationSec: 5, archive: false)],
                         ownerId: "u1", currentUserId: { "u1" }, send: { _, _ in throw Offline() })
            for _ in 0..<400 { await Task.yield() }
            return StoryUploadCenter(directory: directory.appendingPathComponent("stories"))
        }
        let same = await queue()
        XCTAssertTrue(same.isBusy, "下ごしらえ: 送れなかった並びが戻る")
        same.userChanged(to: "u1")
        XCTAssertTrue(same.isBusy)
        same.userChanged(to: "u2")
        XCTAssertFalse(same.isBusy, "前の人の写真を次の人に渡している")
        XCTAssertFalse(StoryUploadCenter(directory: directory.appendingPathComponent("stories")).isBusy)
    }
}
