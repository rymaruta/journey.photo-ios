import XCTest
@testable import JourneyPhoto

/// ストーリーに選んだ写真と動画の読み込み（`StoryPickLoader`・1.7.5）。
/// 返らない1枚の上限、進み、「残りの読み込みをやめる」、やめたあとに遅れて届いた分
@MainActor
final class StoryPickLoaderTests: XCTestCase {

    /// 並びに足された物（写真は元の1バイト、動画は 100）
    private final class Shelf { var placed: [UInt8] = [] }

    private func loader(timeout: TimeInterval = 5) -> StoryPickLoader {
        let loader = StoryPickLoader()
        loader.timeout = timeout
        loader.prepareData = { Self.prepared($0) }
        return loader
    }

    private nonisolated static func prepared(_ data: Data) -> ImagePreparer.Prepared {
        ImagePreparer.Prepared(data: data, fileName: "p.jpg", contentType: "image/jpeg", exif: nil, coords: nil, takenOn: nil)
    }

    /// `slow` の番号は、門が開くまで返らない（取り消しにも応えない）
    private func photos(slow: Set<Int> = [], gate: Gate = Gate(), read: Shelf = Shelf()) -> StoryPickLoader.Source<Int> {
        .init(isVideo: { _ in false },
              readPhoto: { item, _ in
                  read.placed.append(UInt8(item))
                  if slow.contains(item) { await gate.wait() }
                  return Data([UInt8(item)])
              },
              importVideo: { _ in throw StoryVideoRules.Problem.importFailed })
    }

    private func place(on shelf: Shelf) -> @MainActor @Sendable (StoryPickLoader.Loaded) -> Void {
        { loaded in
            switch loaded {
            case .photo(let prepared): shelf.placed.append(prepared.data[0])
            case .video: shelf.placed.append(100)
            }
        }
    }

    private func until(_ what: String, line: UInt = #line, _ done: () -> Bool) async {
        for _ in 0..<400 where !done() { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(done(), what, line: line)
    }

    private func settle() async { for _ in 0..<50 { await Task.yield() } }

    // MARK: - 上限

    /// 返らない1枚があっても、上限時間で次へ進む
    func testPickThatNeverReturnsTimesOut() async {
        let gate = Gate(), shelf = Shelf()
        let outcome = await loader(timeout: 0.1).load([1, 2, 3], from: photos(slow: [2], gate: gate), place: place(on: shelf))
        XCTAssertEqual(shelf.placed, [1, 3])
        XCTAssertEqual(outcome.failed, 1)
        XCTAssertFalse(outcome.stopped)
        XCTAssertEqual(outcome.message(hasShots: true), L("1枚を読み込めませんでした", "Couldn't load 1 of them"))
        await gate.open()
    }

    /// 整えるのが返らない1枚でも、上限時間で次へ進む（前は待ち続け、「載せる」がずっと押せなかった）
    func testPreparingThatNeverReturnsTimesOut() async {
        let loader = loader(timeout: 0.1), shelf = Shelf()
        loader.prepareData = { data in
            if data[0] == 1 { Thread.sleep(forTimeInterval: 1) }
            return Self.prepared(data)
        }
        let outcome = await loader.load([1, 2], from: photos(), place: place(on: shelf))
        XCTAssertEqual(shelf.placed, [2])
        XCTAssertEqual(outcome.failed, 1)
    }

    /// 撮った物は選び直せないので、時間がかかっても捨てない
    func testSlowCaptureIsKept() async {
        let loader = loader(timeout: 0.05)
        loader.prepareData = { data in
            Thread.sleep(forTimeInterval: 0.4)
            return Self.prepared(data)
        }
        guard case .success = await loader.prepared(Data([1]), isCapture: true) else { return XCTFail("撮った写真を時間切れで捨てた") }
    }

    /// すぐ読めた回は、進みと「やめる」を出さない。長引いたら出し、やめたら消す
    func testProgressShowsOnlyWhenItTakesAWhile() async {
        let gate = Gate(), shelf = Shelf(), loader = loader()
        loader.progressDelay = .milliseconds(150)
        _ = await loader.load([1], from: photos(), place: place(on: shelf))
        try? await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(loader.showsProgress, "読み終えたあとに出た")
        let run = Task { await loader.load([2], from: photos(slow: [2], gate: gate), place: place(on: shelf)) }
        await until("長引いても出ない") { loader.showsProgress }
        loader.stop()
        XCTAssertFalse(loader.showsProgress)
        await gate.open()
        _ = await run.value
    }

    func testDefaultTimeoutKeepsSlowPicks() {
        XCTAssertEqual(StoryPickLoader().timeout, StorySimpleRules.pickLoadTimeout)
        XCTAssertGreaterThanOrEqual(StorySimpleRules.pickLoadTimeout, 30, "iCloud の写真を切ってしまう短さ")
        XCTAssertLessThanOrEqual(StorySimpleRules.pickLoadTimeout, 120, "返らない1枚で読み込み中が長く解けない")
    }

    // MARK: - 進みと、やめる

    /// 🔴 2枚目が返らない間も何枚目かが分かり、やめると読めた分だけ残ってすぐ載せられる。遅れて届いた分は足さない
    func testStoppingKeepsWhatLoadedAndDropsTheRest() async {
        let gate = Gate(), shelf = Shelf(), read = Shelf(), loader = loader()
        let run = Task { await loader.load([1, 2, 3], from: photos(slow: [2], gate: gate, read: read), place: place(on: shelf)) }
        await until("2枚目を読み始めない") { read.placed == [1, 2] }
        XCTAssertEqual(loader.progress, .init(done: 1, total: 3))
        loader.stop()
        XCTAssertEqual(loader.running, 0, "やめたのに、すぐ載せられない")
        XCTAssertNil(loader.progress)
        let outcome = await run.value
        XCTAssertTrue(outcome.stopped)
        XCTAssertEqual(outcome.failed, 0, "やめた写真を失敗に数えた")
        XCTAssertEqual(outcome.message(hasShots: true), UploadSubmitBar.notLoadedMessage(2))
        await gate.open()
        await settle()
        XCTAssertEqual(shelf.placed, [1], "やめたあとに届いた写真が並んだ")
        XCTAssertEqual(read.placed, [1, 2], "やめたのに、残りを読み続けた")
    }

    /// 整えている途中でやめた1枚も足さない
    func testStoppingWhilePreparingDropsThePhoto() async {
        let loader = loader(), shelf = Shelf(), started = Locked(false)
        loader.prepareData = { data in
            started.withLock { $0 = true }
            Thread.sleep(forTimeInterval: 0.2)
            return Self.prepared(data)
        }
        let run = Task { await loader.load([1], from: photos(), place: place(on: shelf)) }
        await until("整え始めない") { started.withLock { $0 } }
        loader.stop()
        let outcome = await run.value
        XCTAssertEqual(shelf.placed, [])
        XCTAssertEqual(outcome.message(hasShots: false), UploadSubmitBar.stoppedMessage)
    }

    /// やめたあと、もう一度選び直せる。前の回の遅れた答えは、新しい回の進みにも並びにも混ざらない
    func testPickingAgainAfterStopping() async {
        let gate = Gate(), shelf = Shelf(), read = Shelf(), loader = loader()
        let first = Task { await loader.load([1, 2], from: photos(slow: [1], gate: gate, read: read), place: place(on: shelf)) }
        await until("1枚目を読み始めない") { read.placed == [1] }
        loader.stop()
        let again = Gate()
        let second = Task { await loader.load([1, 2, 3], from: photos(slow: [1], gate: again), place: place(on: shelf)) }
        await until("選び直しても読み始めない") { loader.running == 1 }
        await gate.open()
        _ = await first.value
        await settle()
        XCTAssertEqual(loader.progress, .init(done: 0, total: 3), "前の回が、新しい回の進みを変えた")
        await again.open()
        let outcome = await second.value
        XCTAssertEqual(shelf.placed, [1, 2, 3])
        XCTAssertNil(outcome.message(hasShots: true))
        XCTAssertEqual(loader.running, 0)
    }

    /// 動画: 時間切れの文を出さず、遅れて届いた一時ファイルを片づける
    func testStoppedVideoLeavesNoFileAndNoTimeoutMessage() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data([1]).write(to: url)
        let gate = Gate(), shelf = Shelf(), read = Shelf(), loader = loader()
        let source = StoryPickLoader.Source<Int>(isVideo: { _ in true }, readPhoto: { _, _ in nil }, importVideo: { item in
            read.placed.append(UInt8(item))
            await gate.wait()
            return .init(clip: StoryVideoClip(url: url, durationSec: 3, size: CGSize(width: 9, height: 16), bytes: 1), posterJPEG: Data([9]))
        })
        let run = Task { await loader.load([1], from: source, place: place(on: shelf)) }
        await until("動画を読み始めない") { read.placed == [1] }
        loader.stop()
        let outcome = await run.value
        XCTAssertEqual(outcome.message(hasShots: false), UploadSubmitBar.stoppedMessage)
        await gate.open()
        await until("遅れて届いた動画の一時ファイルが残った") { !FileManager.default.fileExists(atPath: url.path) }
        XCTAssertEqual(shelf.placed, [])
    }

    /// 印の写真を先に読む回に「やめる」を押しても、カメラで撮った1枚は整えて残る
    func testStoppingDoesNotDropTheCapture() async {
        let gate = Gate(), shelf = Shelf(), read = Shelf(), loader = loader()
        let capture = Task { @MainActor in
            _ = await loader.load([1], from: photos(slow: [1], gate: gate, read: read), place: place(on: shelf))
            if case .success(let prepared) = await loader.prepared(Data([50]), isCapture: true) { shelf.placed.append(prepared.data[0]) }
        }
        await until("印の写真を読み始めない") { read.placed == [1] }
        let stopped = Date()
        loader.stop()
        await capture.value
        XCTAssertEqual(shelf.placed, [50], "撮った1枚を失った")
        XCTAssertLessThan(Date().timeIntervalSince(stopped), 3, "やめたのに、撮った1枚が印の写真の上限時間まで並ばない")
        await gate.open()
    }

    /// iCloud から落とし始めたら、投稿と同じ文に替わる。読み終えたら下ろす
    func testDownloadingFromCloudIsSaid() async {
        let gate = Gate(), shelf = Shelf(), loader = loader()
        let source = StoryPickLoader.Source<Int>(isVideo: { _ in false }, readPhoto: { item, onDownload in
            onDownload()
            await gate.wait()
            return Data([UInt8(item)])
        }, importVideo: { _ in throw StoryVideoRules.Problem.importFailed })
        let run = Task { await loader.load([1], from: source, place: place(on: shelf)) }
        await until("iCloud からと言わない") { loader.fromCloud }
        await gate.open()
        _ = await run.value
        XCTAssertFalse(loader.fromCloud)
    }

    // MARK: - 言葉と出し方

    func testMessages() {
        typealias O = StoryPickLoader.Outcome
        XCTAssertEqual(O(total: 2, failed: 2).message(hasShots: false), L("写真を読み込めませんでした", "Couldn't load the photos"))
        XCTAssertEqual(O(total: 1, failed: 1, photoMessage: "理由").message(hasShots: false), "理由")
        XCTAssertEqual(O(total: 2, placed: 1, failed: 1, videoMessage: "動画").message(hasShots: true), "動画")
        XCTAssertNil(O(total: 2, placed: 2).message(hasShots: true))
        XCTAssertNil(O(total: 0).message(hasShots: false))
    }

    /// 一覧で1枚だけ押した回はマスの丸だけ。何枚か選んだ回、写真選びから、iCloud からは1行を出す
    func testLoadingRowIsForSlowOrSeveralPicks() {
        XCTAssertFalse(StorySimpleRules.showsLoadingRow(total: 1, tileSpinner: true, fromCloud: false))
        XCTAssertTrue(StorySimpleRules.showsLoadingRow(total: 1, tileSpinner: true, fromCloud: true))
        XCTAssertTrue(StorySimpleRules.showsLoadingRow(total: 3, tileSpinner: true, fromCloud: false))
        XCTAssertTrue(StorySimpleRules.showsLoadingRow(total: 1, tileSpinner: false, fromCloud: false))
        XCTAssertFalse(StorySimpleRules.showsLoadingRow(total: nil, tileSpinner: false, fromCloud: false))
    }
}
