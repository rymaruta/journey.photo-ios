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
                                // 端末に置いた写真は中身で比べる
                                self.saved += try items.map {
                                    if case .photoFile(let url) = $0 { return .photo(try Data(contentsOf: url)) }
                                    if case .video(let url) = $0 { _ = try Data(contentsOf: url) }
                                    return $0
                                }
                            })
        }
    }

    private let library = Library()
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("stash-\(UUID().uuidString)")
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private let one = PhotoSaveItem.photo(Data([1]))
    private let two = PhotoSaveItem.photo(Data([2]))

    private func center(maxBytes: Int = PhotoSaveStash.maxBytes) -> PhotoSaveCenter {
        PhotoSaveCenter(writer: library.writer, stash: PhotoSaveStash(root: root, maxBytes: maxBytes), defaults: defaults)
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

    /// 何枚撮っても、許可したら全部残る
    func testManyShotsAreAllSaved() async {
        let center = await launchedCenter()
        let shots = (0..<15).map { PhotoSaveItem.photo(Data([UInt8($0)])) }
        for shot in shots { await center.save([shot], from: .compose) }
        library.status = .authorized
        await center.returned()
        XCTAssertEqual(library.saved, shots, "古い写真を黙って捨てた")
        assertNothingKept("保存したのに残った")
    }

    /// 端末に置ける大きさを超えたら、残せる枚数を言う。先に撮った分は守る
    func testOverTheLimitSaysHowMany() async {
        let center = center(maxBytes: 2)
        _ = await center.use(userId: "me")
        for shot in [one, two, .photo(Data([3]))] { await center.save([shot], from: .compose) }
        XCTAssertEqual(center.notice?.message, PhotoSaveCenter.onlyText(2), "残せないのに、保存すると言い続けた")
        library.status = .authorized
        await center.returned()
        XCTAssertEqual(library.saved, [one, two])

        library.status = .denied
        await center.save([.photo(Data([1, 2, 3]))], from: .edit)
        XCTAssertEqual(center.notice?.message, PhotoSaveCenter.noRoomText)
        XCTAssertNotEqual(center.notice?.kind, .denied, "許可しても残らないのに、設定を勧めた")
        XCTAssertEqual(center.notice?.canRetry, false)
    }

    // MARK: 画面を閉じた

    /// 画面が無くなったら手放す。カメラや編集を重ねただけ（画面は生きている）では手放さず、2枚目も一緒に待つ
    func testOnlyClosingTheScreenGivesUp() async {
        for place in [PhotoSaveCenter.Place.camera, .story] {
            defaults.removeObject(forKey: PhotoSaveCenter.toldKey)
            library.status = .denied
            library.saved = []
            let center = await launchedCenter()
            var screen: PhotoSaveScreen? = PhotoSaveScreen(place, center: center)
            await center.save([one], from: place, automatic: true)
            let first = center.notice
            XCTAssertNotNil(first)
            await center.save([two], from: place, automatic: true)
            XCTAssertEqual(center.notice, first, "同じ知らせを出し直した")
            library.status = .authorized
            await center.returned()
            XCTAssertEqual(library.saved, [one, two], "2枚目を黙って捨てた")

            library.status = .denied
            await center.save([one], from: place, automatic: true)
            XCTAssertNotNil(center.notice)
            _ = screen
            screen = nil
            for _ in 0..<50 where center.notice != nil { await Task.yield() }
            XCTAssertNil(center.notice, "閉じた画面の知らせが残った")
            assertNothingKept("閉じたのに写真が残った")
        }
    }

    /// 見くらべる画面の分は、構図のカメラを閉じたら手放す
    func testClosingTheCameraDropsTheComparison() async {
        let center = await launchedCenter()
        var screen: PhotoSaveScreen? = PhotoSaveScreen(.compose, center: center)
        await center.save([one], from: .compose)
        await center.save([two], key: "pair", from: .compare)
        _ = screen
        screen = nil
        for _ in 0..<50 where center.notice != nil { await Task.yield() }
        XCTAssertNil(center.notice)
    }

    // MARK: 設定で許可を変えて、アプリが終わった

    /// 断られた知らせが出たまま、アプリが終わった形（写真1枚と動画1本）。`openSettings` のような口は要らない——
    /// 自分で設定アプリを開いた回も、一度戻ってからの回も同じ
    private func closedBySettings() async throws {
        library.status = .denied
        let center = await launchedCenter()
        let video = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data([9]).write(to: video)
        defer { try? FileManager.default.removeItem(at: video) }
        await center.save([one, .video(video)], from: .compose)
        // 許可せずに一度戻った
        await center.returned()
        XCTAssertNotNil(center.notice)
    }

    /// 端末に置いた物が何も残っていない
    private func assertNothingKept(_ why: String, line: UInt = #line) {
        let left = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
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
        XCTAssertEqual(PhotoSaveStash(root: root).takeLeft(owner: "me").count, 2)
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
            library.writes = 0
            let result = await center().use(userId: next)
            XCTAssertNil(result)
            XCTAssertEqual(library.writes, 0, "前の人の写真を保存した")
            assertNothingKept("前の人の写真が端末に残った")
        }
        _ = PhotoSaveStash(root: root).add([one], order: 1, owner: nil)
        _ = await center().use(userId: "me")
        XCTAssertEqual(library.writes, 0)
        _ = PhotoSaveStash(root: root).add([one], order: 1, owner: nil)
        _ = await center().use(userId: nil)
        XCTAssertEqual(library.writes, 1, "ログインしていない人の撮った1枚が残らない")
    }

    /// 保存の途中でアプリが終わった回は、開いたままの保存でも二重にしない。失敗した回は次の起動でも残せる
    func testInterruptedSaveIsNotRepeated() async {
        let stash = PhotoSaveStash(root: root)
        _ = stash.add([one], order: 1, owner: "me")
        stash.seal()
        library.status = .authorized
        _ = await center().use(userId: "me")
        XCTAssertEqual(library.writes, 0)

        library.status = .denied
        let center = await launchedCenter()
        await center.save([one], from: .compose)
        library.status = .authorized
        library.fails = true
        await center.returned()
        library.fails = false
        _ = await self.center().use(userId: "me")
        XCTAssertEqual(library.saved, [one], "空き容量が足りなかっただけの写真を失った")
    }

    /// ログインの確かめより先に撮った物は、確かめが済んだ人の物
    func testShotBeforeSignInIsResolvedIsKept() async {
        let center = center()
        await center.save([one], from: .compose)
        let resumed = await center.use(userId: "me")
        XCTAssertNil(resumed)
        library.status = .authorized
        _ = await self.center().use(userId: "me")
        XCTAssertEqual(library.saved, [one])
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

        _ = PhotoSaveStash(root: root).add([one], order: 1, owner: "me")
        XCTAssertEqual(PhotoSaveStash(root: root).takeLeft(owner: "me", now: Date().addingTimeInterval(PhotoSaveStash.maxAge + 60)), [], "1日を過ぎた物を使った")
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
        center.close(.compose)
        assertNothingKept("知らせを閉じたのに残った")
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
        for line in [center.notice?.message, PhotoSaveCenter.onlyText(200), PhotoSaveCenter.noRoomText] {
            // 英数字と空白は、およそ半分の幅
            let width = (line ?? "").reduce(0.0) { $0 + ($1.isASCII ? 0.6 : 1) }
            XCTAssertLessThanOrEqual(width, 14, line ?? "")
        }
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
        var copy = PhotoSaveCenter.ownCopy(of: original)
        XCTAssertNotEqual(copy, original)
        await center.save([.video(copy)], from: .story, automatic: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        library.status = .denied
        copy = PhotoSaveCenter.ownCopy(of: original)
        await center.save([.video(copy)], from: .story, automatic: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path), "待つ物の置き場と二重に持った")
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }
}
