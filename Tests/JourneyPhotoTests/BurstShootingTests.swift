import XCTest
@testable import JourneyPhoto

/// 続けて撮って、いい1枚を選ぶ（`BurstShooting`・2026-12-22）: シャッターの指、枚数と終わり、選びの状態、撮る係
final class BurstShootingTests: XCTestCase {

    // MARK: - シャッターの指

    /// ふつうに押したら、離したときに1枚。外へ滑らせて離すと撮らない（標準のボタンと同じ）
    func testShortPressTakesOneOnRelease() {
        var press = BurstShooting.Press()
        XCTAssertTrue(press.touch())
        XCTAssertFalse(press.touch(), "指が動くたびに時計を始め直している")
        XCTAssertEqual(press.lift(inside: true), .single)
        XCTAssertEqual(press.lift(inside: true), .nothing, "1回の指で2枚撮った")
        _ = press.touch()
        XCTAssertEqual(press.lift(inside: false), .nothing)
    }

    /// 押し続けたら、離した場所がどこでも終わる。離したときに余分な1枚を撮らない
    func testHoldEndsWhereverTheFingerIs() {
        var press = BurstShooting.Press()
        _ = press.touch()
        XCTAssertTrue(press.held())
        XCTAssertFalse(press.held())
        XCTAssertEqual(press.lift(inside: false), .endHold)
        XCTAssertFalse(press.held(), "離したあとに撮り始めた")
    }

    func testCancelledFingerEndsTheHoldButNeverShoots() {
        var press = BurstShooting.Press()
        _ = press.touch()
        XCTAssertEqual(press.cancel(), .nothing)
        _ = press.touch()
        _ = press.held()
        XCTAssertEqual(press.cancel(), .endHold)
        XCTAssertTrue(press.touch(), "取り消されたあと、次に押せない")
    }

    func testShutterAreaForgivesALittle() {
        XCTAssertTrue(BurstShooting.isOnShutter(x: 38, y: 38, size: 76))
        XCTAssertTrue(BurstShooting.isOnShutter(x: -30, y: 38, size: 76))
        XCTAssertFalse(BurstShooting.isOnShutter(x: 38, y: -60, size: 76))
    }

    // MARK: - 枚数と終わり

    func testRunStopsAtTheLimits() {
        var run = BurstShooting.Run()
        for _ in 1..<BurstShooting.limit { run.answered(bytes: 10) }
        XCTAssertNil(run.end)
        run.answered(bytes: 10)
        XCTAssertEqual(run.end, .full)

        // 読み上げの操作で決まった枚数を撮り終えても、上限に当たったとは言わない
        var spoken = BurstShooting.Run(limit: BurstShooting.spokenLimit)
        for _ in 0..<BurstShooting.spokenLimit { spoken.answered(bytes: 10) }
        XCTAssertEqual(spoken.end, .released)

        var heavy = BurstShooting.Run()
        heavy.answered(bytes: BurstShooting.byteLimit)
        XCTAssertEqual(heavy.end, .full, "大きい写真をメモリに積み続ける")
    }

    /// 撮れなかった1枚が混じっても続け、続けて撮れなければ終わる
    func testMissesEndOnlyWhenInARow() {
        var run = BurstShooting.Run()
        run.answered(bytes: nil)
        run.answered(bytes: nil)
        run.answered(bytes: 1)
        run.answered(bytes: nil)
        run.answered(bytes: nil)
        XCTAssertNil(run.end)
        run.answered(bytes: nil)
        XCTAssertEqual(run.end, .failed)
        XCTAssertEqual(run.count, 1)
    }

    /// 終わりを決めたあとに届いた1枚も数え、わけは最初のまま
    func testLateShotIsKeptAndFirstReasonWins() {
        var run = BurstShooting.Run(limit: 1)
        run.stop(.released)
        run.answered(bytes: 5)
        XCTAssertEqual(run.count, 1)
        XCTAssertEqual(run.end, .released)
    }

    func testWaitKeepsThePace() {
        XCTAssertEqual(BurstShooting.wait(sinceLast: 0), BurstShooting.interval)
        XCTAssertEqual(BurstShooting.wait(sinceLast: 0.1), BurstShooting.interval - 0.1, accuracy: 1e-9)
        XCTAssertEqual(BurstShooting.wait(sinceLast: 3), 0)
        XCTAssertEqual(BurstShooting.wait(sinceLast: -1), BurstShooting.interval, "時計が戻ったときに長く待つ")
    }

    func testOnlyOneShotSkipsTheChooser() {
        XCTAssertEqual(BurstShooting.outcome(count: 0), .nothing)
        XCTAssertEqual(BurstShooting.outcome(count: 1), .single)
        XCTAssertEqual(BurstShooting.outcome(count: 2), .choose)
    }

    // MARK: - 選ぶ

    func testBestReplacesTheFirstShotQuietly() {
        var pick = BurstShooting.Pick(ids: ["0", "1", "2"])
        XCTAssertEqual(pick.shown, "0")
        XCTAssertEqual(pick.keptIds, ["0"])
        pick.suggest("2")
        XCTAssertEqual(pick.shown, "2")
        XCTAssertEqual(pick.keptIds, ["2"])
        pick.suggest("知らない写真")
        XCTAssertEqual(pick.best, "2")
    }

    /// 読み終わる前に人が触っていたら、見せている写真も選びも替えない（印だけ付ける）
    func testBestNeverOverridesThePerson() {
        var tapped = BurstShooting.Pick(ids: ["0", "1", "2"])
        tapped.tap("1")
        tapped.suggest("2")
        XCTAssertEqual(tapped.shown, "1")
        XCTAssertEqual(tapped.keptIds, ["0", "1"])
        XCTAssertEqual(tapped.best, "2")

        var viewed = BurstShooting.Pick(ids: ["0", "1", "2"])
        viewed.step(1)
        viewed.suggest("2")
        XCTAssertEqual(viewed.shown, "1", "見ている写真が勝手に替わった")
    }

    func testTapAddsShowsAndRemoves() {
        var pick = BurstShooting.Pick(ids: ["0", "1", "2"])
        pick.tap("2")
        XCTAssertEqual(pick.keptIds, ["0", "2"])
        // 選んである別の写真は、まず見せるだけ（見くらべに戻っただけで外れない）
        pick.tap("0")
        XCTAssertEqual(pick.shown, "0")
        XCTAssertEqual(pick.keptIds, ["0", "2"])
        pick.tap("0")
        XCTAssertEqual(pick.keptIds, ["2"])
        pick.toggleShown()
        XCTAssertEqual(pick.keptIds, ["0", "2"], "撮った順に並ばない")
    }

    func testStepStaysInsideAndKeepsTheChoice() {
        var pick = BurstShooting.Pick(ids: ["0", "1"])
        pick.step(-1)
        XCTAssertFalse(pick.touched, "端で払っただけで、おすすめが止まった")
        pick.step(1)
        pick.step(1)
        XCTAssertEqual(pick.shown, "1")
        XCTAssertEqual(pick.keptIds, ["0"])
        XCTAssertEqual(BurstShooting.step(dx: -90, dy: 10), 1)
        XCTAssertEqual(BurstShooting.step(dx: 90, dy: 10), -1)
        XCTAssertEqual(BurstShooting.step(dx: 90, dy: 200), 0, "下へ払って閉じる指で写真が替わる")
        XCTAssertEqual(BurstShooting.step(dx: 20, dy: 0), 0)
    }

    // MARK: - 言葉

    /// まだ選んでいないのに「選んであります」と言わない。顔の無い景色で「目を開けている」と言わない
    func testCaptionNeverClaimsTooMuch() {
        var pick = BurstShooting.Pick(ids: ["0", "1"])
        XCTAssertFalse(BurstShooting.caption(pick, reading: true, faces: false).contains("選んであります"))
        XCTAssertFalse(BurstShooting.caption(pick, reading: false, faces: false).contains("選んであります"))
        pick.suggest("1")
        XCTAssertFalse(BurstShooting.caption(pick, reading: false, faces: false).contains("目を開けている"))
        XCTAssertTrue(BurstShooting.caption(pick, reading: false, faces: true).contains("目を開けている"))
        pick.tap("0")
        XCTAssertFalse(BurstShooting.caption(pick, reading: false, faces: true).contains("選んであります"))
    }

    func testButtonsAndSavedMessageFollowTheCount() {
        XCTAssertEqual(BurstShooting.keepTitle(1), "1枚を残す")
        XCTAssertEqual(BurstShooting.keepTitle(3), "3枚を残す")
        XCTAssertEqual(BurstShooting.keepTitle(0), "残す写真を選んでください")
        XCTAssertEqual(BurstShooting.savedMessage(count: 1, postLimit: 10), "保存しました")
        XCTAssertEqual(BurstShooting.savedMessage(count: 10, postLimit: 10), "10枚を保存しました")
        XCTAssertTrue(BurstShooting.savedMessage(count: 12, postLimit: 10).contains("はじめの10枚"), "減ったことを黙っている")
        XCTAssertEqual(BurstShooting.savedMessage(count: 12, postLimit: nil), "12枚を保存しました")
    }

    func testHintIsShownOnce() {
        let suite = "BurstShootingTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(BurstShooting.shouldShowHint(defaults: defaults))
        BurstShooting.markHintShown(defaults: defaults)
        XCTAssertFalse(BurstShooting.shouldShowHint(defaults: defaults))
    }

    @MainActor
    private func waitUntil(_ what: String, _ condition: () -> Bool) async {
        let limit = Date().addingTimeInterval(5)
        while !condition() {
            if Date() > limit { return XCTFail("待っても \(what) にならない") }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - 撮る係

    @MainActor
    private final class FakeCamera: BurstCamera {
        var ready = true
        var series = 0
        var ended = 0
        var asked = 0
        /// `n` 枚目（1から）の答え
        var answer: (Int) -> ComposeShot? = { ComposeShot(data: Data([UInt8($0)]), metadata: [:], capturedAt: Date()) }
        var onAsk: (Int) -> Void = { _ in }

        func beginSeries() -> Bool {
            guard ready else { return false }
            series += 1
            return true
        }
        func seriesShot() async -> ComposeShot? {
            asked += 1
            onAsk(asked)
            await Task.yield()
            return answer(asked)
        }
        func endSeries() { ended += 1 }
    }

    @MainActor
    private func shoot(_ shooter: BurstShooter, _ camera: FakeCamera, limit: Int = BurstShooting.limit) async -> BurstShooter.Result {
        await withCheckedContinuation { continuation in
            let began = shooter.start(camera, limit: limit) { continuation.resume(returning: $0) }
            XCTAssertTrue(began)
        }
    }

    @MainActor
    func testReleaseWaitsForTheShotInFlight() async {
        let shooter = BurstShooter(isHot: { false }, pause: { _ in })
        let camera = FakeCamera()
        camera.onAsk = { if $0 == 3 { shooter.stop(.released) } }
        let result = await shoot(shooter, camera)
        XCTAssertEqual(result.shots.map(\.data), [Data([1]), Data([2]), Data([3])], "頼んであった1枚を失った")
        XCTAssertEqual(result.end, .released)
        XCTAssertEqual(camera.ended, 1)
        XCTAssertFalse(shooter.isShooting)
    }

    @MainActor
    func testEndsByItselfAtTheLimitWhenHotAndWhenTheCameraDies() async {
        let camera = FakeCamera()
        let full = await shoot(BurstShooter(isHot: { false }, pause: { _ in }), camera)
        XCTAssertEqual(full.shots.count, BurstShooting.limit)
        XCTAssertEqual(full.end, .full)

        let hot = await shoot(BurstShooter(isHot: { true }, pause: { _ in }), camera)
        XCTAssertEqual(hot.shots.count, 1, "熱いときも、押せば1枚は撮れる")
        XCTAssertEqual(hot.end, .hot)

        camera.answer = { _ in nil }
        let dead = await shoot(BurstShooter(isHot: { false }, pause: { _ in }), camera)
        XCTAssertEqual(dead.shots.count, 0)
        XCTAssertEqual(dead.end, .failed)
        XCTAssertEqual(camera.ended, camera.series)
    }

    /// カメラの画面を閉じたら、撮った写真を渡さずに終わる（閉じた画面の上に選ぶ画面を開かない）
    @MainActor
    func testDiscardNeverDelivers() async {
        let shooter = BurstShooter(isHot: { false }, pause: { _ in await Task.yield() })
        let camera = FakeCamera()
        camera.onAsk = { if $0 == 2 { shooter.discard() } }
        shooter.start(camera) { _ in XCTFail("閉じたあとに写真を渡した") }
        XCTAssertFalse(shooter.start(camera) { _ in }, "撮っている間に、もう1つ始まった")
        await waitUntil("終わる") { !shooter.isShooting }
        XCTAssertEqual(camera.ended, 1)
        camera.ready = false
        XCTAssertFalse(shooter.start(camera) { _ in })
        XCTAssertFalse(shooter.isShooting)
    }

    // MARK: - カメラの答えは必ず1回

    func testDelegateAnswersOnceEvenWithoutAPhoto() {
        let delegate = PhotoCaptureDelegate()
        let answers = Locked<[Bool]>([])
        delegate.done = { shot in answers.withLock { $0.append(shot != nil) } }
        // 写真が届かないまま頼みが終わったとき（`didFinishCaptureFor`）。本物の `AVCaptureResolvedPhotoSettings` は作れないので、答えの所を呼ぶ
        delegate.finish(nil)
        delegate.finish(ComposeShot(data: Data(), metadata: [:], capturedAt: Date()))
        XCTAssertEqual(answers.value, [false], "写真が届かないまま終わると、待っている側が返らない")
    }

    // MARK: - 投稿へ渡す

    func testKeptShotsGoTogetherInOrder() {
        let shots = (1...3).map { ComposeShot(data: Data([$0]), metadata: [:], capturedAt: Date()) }
        let capture = ComposeShot.cameraCapture(shots)
        XCTAssertEqual(capture?.jpegData(), Data([1]))
        XCTAssertEqual(capture?.following.map { $0.jpegData() }, [Data([2]), Data([3])])
        XCTAssertEqual(ComposeShot.cameraCapture([shots[0]])?.following.count, 0)
        XCTAssertNil(ComposeShot.cameraCapture([]))
    }

    /// 投稿の画面に、撮った順で1つの投稿として並ぶ。途中の1枚が読めなくても残りは並び、減ったことを黙らない
    @MainActor
    func testUploadScreenTakesEveryKeptShotInOrder() async {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"))
        func model() -> UploadViewModel {
            let model = UploadViewModel(uploads: UploadService(api: api), albums: AlbumService(api: api),
                                        photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
            model.prepareData = { data in
                if data == Data([9]) { throw ImagePreparer.PrepareError.unreadable }
                return ImagePreparer.Prepared(data: data, fileName: "p.jpg", contentType: "image/jpeg",
                                              exif: nil, coords: nil, takenOn: nil)
            }
            model.keepEditSource = { _ in nil }
            model.makeStripThumb = { _ in nil }
            model.setAttachesLocation(false)
            return model
        }
        func capture(_ bytes: [UInt8]) -> CameraCapture {
            ComposeShot.cameraCapture(bytes.map { ComposeShot(data: Data([$0]), metadata: [:], capturedAt: Date()) })!
        }
        let all = model()
        all.accept(capture: capture([1, 2, 3]))
        XCTAssertEqual(all.preparingCaptures, 3, "残りを整えている間に投稿できてしまう")
        await waitUntil("3枚並ぶ") { all.preparingCaptures == 0 }
        XCTAssertEqual(all.items.map { $0.prepared.data }, [Data([1]), Data([2]), Data([3])])
        XCTAssertTrue(all.groupsAsOnePost)
        XCTAssertNil(all.errorMessage)

        let broken = model()
        broken.accept(capture: capture([1, 9, 3]))
        await waitUntil("終わる") { broken.preparingCaptures == 0 }
        await waitUntil("知らせが出る") { broken.errorMessage != nil }
        XCTAssertEqual(broken.items.map { $0.prepared.data }, [Data([1]), Data([3])])
    }
}
