import Photos
import XCTest
@testable import JourneyPhoto

/// 写真への保存の結果の言い方と、許可して戻ったあとの続き（`PhotoSaveCenter`・2026-12-26）
@MainActor
final class PhotoSaveCenterTests: XCTestCase {

    /// 端末の写真の代わり
    private final class Library: @unchecked Sendable {
        var status = PHAuthorizationStatus.denied
        /// 許可の窓で選ぶ答え
        var answer = PHAuthorizationStatus.denied
        var fails = false
        var saved: [PhotoSaveItem] = []
        var writes = 0

        var writer: PhotoSaveWriter {
            PhotoSaveWriter(status: { self.status },
                            request: {
                                if self.status == .notDetermined { self.status = self.answer }
                                return self.status
                            },
                            write: { items in
                                self.writes += 1
                                if self.fails { throw CocoaError(.fileWriteOutOfSpace) }
                                self.saved += items
                            })
        }
    }

    private let library = Library()
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("stash-\(UUID().uuidString)")
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private let one = PhotoSaveItem.photo(Data([1]))
    private let two = PhotoSaveItem.photo(Data([2]))

    private func center() -> PhotoSaveCenter {
        PhotoSaveCenter(writer: library.writer, stash: PhotoSaveStash(root: root), defaults: defaults)
    }

    private func launchedCenter() async -> PhotoSaveCenter {
        let made = center()
        _ = await made.use(userId: "me")
        return made
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    // MARK: 断られていた

    /// 消えない知らせを、押した画面だけに出す
    func testDeniedShowsNoticeOnThatScreen() async {
        let center = await launchedCenter()
        let outcome = await center.save([one], from: .recap)
        XCTAssertEqual(outcome, .denied)
        XCTAssertEqual(center.notice(in: [.recap])?.kind, .denied, "断られたのに、設定へ行く知らせが無い")
        XCTAssertNil(center.notice(in: [.edit]))
        XCTAssertEqual(library.writes, 0)
    }

    /// 許可して戻ったら、押し直さずに1回だけ保存する
    func testAllowingAndReturningSavesOnce() async {
        let center = await launchedCenter()
        await center.save([one], key: "recap", from: .recap)
        await center.openSettings {}
        await center.returned()
        XCTAssertEqual(center.notice?.kind, .denied, "許可していないのに知らせが消えた")
        library.status = .authorized
        await center.returned()
        XCTAssertEqual(library.saved, [one], "戻っても保存していない")
        XCTAssertEqual(center.notice?.kind, .saved)
        XCTAssertEqual(center.notice?.keys, ["recap"])
        await center.returned()
        XCTAssertEqual(library.saved, [one], "二重に保存した")
    }

    /// 知らせを閉じた、画面を閉じたなら、あとで許可されても保存しない
    func testClosingTheNoticeGivesUp() async {
        let center = await launchedCenter()
        await center.save([one], from: .edit)
        center.close(.recap)
        XCTAssertNotNil(center.notice, "ほかの画面が閉じて消えた")
        center.close(.edit)
        library.status = .authorized
        await center.returned()
        XCTAssertEqual(library.saved, [])
    }

    /// 撮った分は順に全部。同じ絵の押し直しは1枚。見くらべる画面の1枚も続き。別の画面の物は持ち越さない
    func testWaitingItems() async {
        let center = await launchedCenter()
        await center.save([one], from: .compose)
        await center.save([two], key: "pair", from: .compare)
        await center.save([two], key: "pair", from: .compare)
        library.status = .authorized
        await center.returned()
        XCTAssertEqual(library.saved, [one, two])

        library.status = .denied
        library.saved = []
        await center.save([one], from: .edit)
        await center.save([two], from: .recap)
        library.status = .authorized
        await center.returned()
        XCTAssertEqual(library.saved, [two])
    }

    /// 原寸の写真を持ち続けない
    func testWaitingIsCapped() async {
        let center = await launchedCenter()
        for n in 0..<(PhotoSaveCenter.waitingLimit + 5) { await center.save([.photo(Data([UInt8(n)]))], from: .compose) }
        library.status = .authorized
        await center.returned()
        XCTAssertEqual(library.saved.count, PhotoSaveCenter.waitingLimit)
        XCTAssertEqual(library.saved.last, .photo(Data([UInt8(PhotoSaveCenter.waitingLimit + 4)])), "新しい写真を落とした")
    }

    // MARK: 設定で許可を変えて、アプリが終わった

    /// 「設定を開く」を押したところでアプリが終わった形（写真1枚と動画1本）
    private func closedBySettings() async throws {
        library.status = .denied
        let center = await launchedCenter()
        let video = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data([9]).write(to: video)
        defer { try? FileManager.default.removeItem(at: video) }
        await center.save([one, .video(video)], from: .compose)
        var opened = false
        await center.openSettings { opened = true }
        XCTAssertTrue(opened)
    }

    /// 端末に置いた物が何も残っていない（取り出した物の置き場も）
    private func assertNothingKept(_ why: String, line: UInt = #line) {
        let parent = root.deletingLastPathComponent()
        let left = (try? FileManager.default.contentsOfDirectory(atPath: parent.path))?
            .filter { $0.hasPrefix(root.lastPathComponent) } ?? []
        XCTAssertEqual(left, [], why, line: line)
    }

    func testAppClosedBySettingsStillSaves() async throws {
        try await closedBySettings()
        library.status = .authorized
        let next = center()
        // 前面に出た知らせが、起動の続きより先に来ても、置いた物を消さない
        await next.returned()
        guard case .saved? = await next.use(userId: "me") else { return XCTFail("設定から戻る前にアプリが終わると、撮った写真を失う") }
        XCTAssertEqual(library.saved.first, one)
        guard library.saved.count == 2, case .video(let url) = library.saved[1] else { return XCTFail("動画が無い") }
        XCTAssertEqual(url.pathExtension, "mov")
        assertNothingKept("保存したのに、端末に写しが残った")
    }

    /// 二重に保存しない: 同じ起動で2回、次の起動、保存の途中でアプリが終わった次の起動
    func testLaunchSaveHappensOnce() async throws {
        try await closedBySettings()
        library.status = .authorized
        let next = center()
        _ = await next.use(userId: "me")
        _ = await next.use(userId: "me")
        _ = await center().use(userId: "me")
        XCTAssertEqual(library.writes, 1)

        try await closedBySettings()
        library.status = .authorized
        library.writes = 0
        // 取り出したところで終わった
        XCTAssertNotNil(PhotoSaveStash(root: root).take())
        let after = await center().use(userId: "me")
        XCTAssertNil(after)
        XCTAssertEqual(library.writes, 0, "保存できていたかもしれない物を、もう一度保存した")
        assertNothingKept("取り出した写真が端末に残った")
    }

    /// 人が替わっていたら保存せず、消す（ログアウトも、ログインしていない人の後のログインも）
    func testLaunchSaveIsOnlyForTheSamePerson() async throws {
        for next in ["other", nil] {
            try await closedBySettings()
            library.status = .authorized
            let result = await center().use(userId: next)
            XCTAssertNil(result)
            XCTAssertEqual(library.writes, 0, "前の人の写真を保存した")
            assertNothingKept("前の人の写真が端末に残った")
        }
        PhotoSaveStash(root: root).write([one], owner: nil)
        _ = await center().use(userId: "me")
        XCTAssertEqual(library.writes, 0)
        PhotoSaveStash(root: root).write([one], owner: nil)
        _ = await center().use(userId: nil)
        XCTAssertEqual(library.writes, 1, "ログインしていない人の撮った1枚が残らない")
    }

    /// 開いたままの間に人が替わったら、前の人が待たせていた物を手放す
    func testChangingPersonDropsWaiting() async {
        let center = await launchedCenter()
        await center.save([one], from: .compose)
        _ = await center.use(userId: nil)
        XCTAssertNil(center.notice)
        library.status = .authorized
        await center.returned()
        XCTAssertEqual(library.writes, 0)
    }

    /// 許可しなかった、期限が切れた、保存に失敗した、アプリが終わらずに戻った。どれでも消す
    func testStashIsAlwaysRemoved() async throws {
        try await closedBySettings()
        let refused = await center().use(userId: "me")
        XCTAssertNil(refused)
        assertNothingKept("許可しなかったのに残った")

        PhotoSaveStash(root: root).write([one], owner: "me")
        XCTAssertNil(PhotoSaveStash(root: root).take(now: Date().addingTimeInterval(PhotoSaveStash.maxAge + 60)), "1日を過ぎた物を使った")
        assertNothingKept("期限が切れたのに残った")

        try await closedBySettings()
        library.status = .authorized
        library.fails = true
        guard case .failed? = await center().use(userId: "me") else { return XCTFail("保存できなかったのに黙っている") }
        assertNothingKept("失敗したのに残った")

        library.fails = false
        library.status = .denied
        let center = await launchedCenter()
        await center.save([one], from: .compose)
        await center.openSettings {}
        await center.returned()
        assertNothingKept("戻ったのに残った")
    }

    // MARK: 許可と関係の無い失敗

    /// 空き容量などの失敗と端末の制限で、設定を勧めない
    func testOtherFailuresNeverOfferSettings() async {
        let center = await launchedCenter()
        library.status = .authorized
        library.fails = true
        let failed = await center.save([one], from: .edit)
        XCTAssertEqual(failed, .failed)
        XCTAssertNil(center.notice, "画面の文と二重に出した")

        library.status = .restricted
        let restricted = await center.save([one], from: .edit)
        XCTAssertEqual(restricted, .restricted)
        XCTAssertNotEqual(center.notice?.kind, .denied)
    }

    /// 許可して戻ったのに空き容量が足りない: 「もう一度」で同じ物を保存する
    func testRetryAfterReturningWithoutSpace() async {
        let center = await launchedCenter()
        await center.save([one], from: .reel)
        library.status = .authorized
        library.fails = true
        await center.returned()
        XCTAssertEqual(center.notice?.kind, .failed)
        library.fails = false
        await center.retry()
        XCTAssertEqual(library.saved, [one])
        XCTAssertEqual(center.notice?.kind, .saved)
    }

    // MARK: 裏で残すカメラ（投稿とストーリー）

    /// 断られたままなら1回だけ。いま「許可しない」を選んだ回は重ねて言わない。保存できたら、次はまた言う
    func testAutomaticSaveTellsOnce() async {
        library.status = .notDetermined
        let center = await launchedCenter()
        await center.save([one], from: .story, automatic: true)
        XCTAssertNil(center.notice, "許可の窓で断ったばかりの人に、重ねて言った")

        await center.save([one], from: .story, automatic: true)
        XCTAssertEqual(center.notice(in: [.story])?.kind, .denied, "撮った写真が残らないのに黙っている")
        center.close(.story)
        await center.save([two], from: .story, automatic: true)
        XCTAssertNil(center.notice, "撮るたびに言った")

        library.status = .authorized
        await center.save([one], from: .story, automatic: true)
        XCTAssertNil(center.notice)
        library.status = .denied
        await center.save([one], from: .camera, automatic: true)
        XCTAssertNotNil(center.notice)
    }

    /// 題と説明は、375pt の幅で「設定を開く」と並べても1行ずつ（題 15pt、説明 12pt の全角。字の幅は約172）
    func testNoticeFitsOneLine() async {
        let center = await launchedCenter()
        await center.save([one], from: .recap)
        XCTAssertLessThanOrEqual(center.notice?.title.count ?? 99, 11)
        XCTAssertLessThanOrEqual(center.notice?.message?.count ?? 99, 14)
    }

    /// 写真の下に出す分だけ縮める。大きすぎる文字でも、写真を潰さない
    func testPhotoShrinksForTheNotice() {
        XCTAssertEqual(PhotoSaveLayout.scale(photo: 600, notice: 0), 1)
        XCTAssertEqual(PhotoSaveLayout.scale(photo: 600, notice: 60), 0.9, accuracy: 0.001)
        XCTAssertEqual(PhotoSaveLayout.scale(photo: 600, notice: 500), 0.5)
        XCTAssertEqual(PhotoSaveLayout.scale(photo: 0, notice: 60), 1)
    }

    func testAutomaticFailureOffersRetryNotSettings() async {
        let center = await launchedCenter()
        library.status = .authorized
        library.fails = true
        await center.save([one], from: .story, automatic: true)
        XCTAssertEqual(center.notice?.kind, .failed, "空き容量が無くて残らないのに黙っている")
        library.fails = false
        await center.retry()
        XCTAssertEqual(library.saved, [one])
    }

    /// 録画の写しは、使い終わったら消す（元の動画には触らない）
    func testOwnCopyIsRemoved() async throws {
        let original = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data([7]).write(to: original)
        defer { try? FileManager.default.removeItem(at: original) }
        library.status = .authorized
        let center = await launchedCenter()
        let copy = PhotoSaveCenter.ownCopy(of: original)
        XCTAssertNotEqual(copy, original)
        await center.save([.video(copy)], from: .story, automatic: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }
}
