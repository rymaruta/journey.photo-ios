import XCTest
@testable import JourneyPhoto

/// 選んだ写真を読む共通の口（1.6.29・2026-12-27）: iCloud の写真が返らなくても、画面に閉じ込めない。
/// 閉じた・人が替わったあとに届いた写真は使わない
@MainActor
final class PickedPhotoTests: XCTestCase {

    /// 取り消しても返らない読み込み（iCloud の写真の形）。合図で返す
    /// 中の型は外側の @MainActor を継がない。付けないと Mac のビルドだけが落ちる（run 52064385070）
    @MainActor
    private final class Stuck {
        private var waiting: CheckedContinuation<Data?, Never>?
        private(set) var started = false
        /// 読み始める前に返された答え（待ったまま残さない）
        private var early: Data??
        func read() async -> Data? {
            started = true
            if let early { return early }
            return await withCheckedContinuation { waiting = $0 }
        }
        func answer(_ data: Data?) {
            guard let waiting else { return early = .some(data) }
            waiting.resume(returning: data)
            self.waiting = nil
        }
    }

    /// 画面の側に起きたこと
    @MainActor
    private final class Screen {
        var viewer: String? = "me"
        var reading = false
        var log: [String] = []
        /// 使い始めた時点で「読んでいる最中」だったか
        var readingWhileUsing: Bool?

        func take(within seconds: TimeInterval = 30, _ load: @escaping () async throws -> Data?) async {
            await PickedPhoto.take(viewer: { self.viewer }, setReading: { self.reading = $0 },
                                   read: { await PickedPhoto.read(within: seconds, load) },
                                   unreadable: { self.log.append("読めない") },
                                   use: { data in
                                       self.readingWhileUsing = self.reading
                                       self.log.append("使う \(data.count)")
                                   })
        }
    }

    private func until(_ what: String, line: UInt = #line, _ done: () -> Bool) async {
        for _ in 0..<600 where !done() { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(done(), what, line: line)
    }

    /// 🔴 返らない読み込みは時間切れで終わり、「読めなかった」と言う（印も下りる）
    func testStuckReadEndsAndSaysSo() async {
        let stuck = Stuck(), screen = Screen()
        let work = Task { await screen.take(within: 0.05) { await stuck.read() } }
        await until("時間切れにならない（画面に閉じ込める）") { screen.log == ["読めない"] }
        XCTAssertFalse(screen.reading, "読み込み中の印が残っている")
        stuck.answer(Data([1]))
        await work.value
        XCTAssertEqual(screen.log, ["読めない"], "時間切れのあとに届いた写真を使った")
        XCTAssertEqual(PickedPhoto.limit, StorySimpleRules.pickLoadTimeout, "ほかの写真の読み込みと待つ長さが違う")
    }

    /// 🔴 読んでいる間に閉じた: すぐ終わり、遅れて届いた写真を送らない。知らせも出さない
    func testClosingWhileReadingDropsTheLatePhoto() async {
        let stuck = Stuck(), screen = Screen()
        let work = Task { await screen.take { await stuck.read() } }
        await until("読み始めない") { stuck.started }
        XCTAssertTrue(screen.reading)
        // 読んでいる間は閉じられる
        XCTAssertFalse(PhotoRecolor.blocksClosing(isSaving: false, isReplacing: false, isLoadingRecolor: screen.reading))
        work.cancel()
        await until("閉じても待ち続ける") { !screen.reading }
        stuck.answer(Data([1, 2]))
        await work.value
        XCTAssertEqual(screen.log, [], "閉じたあとに写真を送った、または知らせを出した")
    }

    /// 閉じるのと同時に読み終えた回も送らない
    func testCancelledButReadDataIsNotUsed() async {
        let screen = Screen()
        let work = Task {
            await PickedPhoto.take(viewer: { "me" }, setReading: { _ in },
                                   read: {
                                       while !Task.isCancelled { await Task.yield() }
                                       return Data([1])
                                   },
                                   unreadable: { screen.log.append("読めない") },
                                   use: { _ in screen.log.append("使う") })
        }
        work.cancel()
        await work.value
        XCTAssertEqual(screen.log, [])
    }

    /// 🔴 読んでいる間に人が替わったら、前の人の写真を使わない
    func testAnotherPersonsPhotoIsNotUsed() async {
        let stuck = Stuck(), screen = Screen()
        let work = Task { await screen.take { await stuck.read() } }
        await until("読み始めない") { stuck.started }
        screen.viewer = "other"
        stuck.answer(Data([1]))
        await work.value
        XCTAssertEqual(screen.log, [])
        XCTAssertFalse(screen.reading)
    }

    /// 読めた回は1度だけ使う。使い始める時には「読んでいる最中」を下ろしている（送っている間は閉じさせない）
    func testReadPhotoIsUsedOnce() async {
        let screen = Screen()
        await screen.take { Data([1, 2, 3]) }
        XCTAssertEqual(screen.log, ["使う 3"])
        XCTAssertEqual(screen.readingWhileUsing, false)
        // 失敗も黙らない
        await screen.take { throw URLError(.notConnectedToInternet) }
        XCTAssertEqual(screen.log, ["使う 3", "読めない"])
    }

    /// 🔴 整えている間に閉じたら送らない（閉じる動きの途中で読み終えた回）。知らせのもとになる答えも返さない
    func testClosingWhilePreparingDoesNotSend() async throws {
        let stuck = Stuck(), screen = Screen()
        let work = Task {
            try await PickedPhoto.send(wanted: { !Task.isCancelled }, setSending: { screen.reading = $0 },
                                       prepare: { await stuck.read() },
                                       send: { (_: Data?) in screen.log.append("送る") })
        }
        await until("整え始めない") { stuck.started }
        XCTAssertFalse(screen.reading, "まだ送っていないのに、取り消せない印が立っている")
        work.cancel()
        stuck.answer(Data([1]))
        let answer: Void? = try await work.value
        XCTAssertNil(answer)
        XCTAssertEqual(screen.log, [], "閉じたあとに、公開中の写真へ送った")
    }

    /// 送っている間だけ取り消せない印を立て、送り終えたら（失敗でも）下ろす
    func testSendingFlagIsUpOnlyWhileSending() async throws {
        let screen = Screen()
        let answer = try await PickedPhoto.send(wanted: { true }, setSending: { screen.reading = $0 }, prepare: { 1 },
                                                send: { ready in screen.reading ? ready + 1 : 0 })
        XCTAssertEqual(answer, 2)
        XCTAssertFalse(screen.reading)
        let failed: Int? = try? await PickedPhoto.send(wanted: { true }, setSending: { screen.reading = $0 }, prepare: { 1 },
                                                       send: { _ in throw URLError(.notConnectedToInternet) })
        XCTAssertNil(failed)
        XCTAssertFalse(screen.reading)
    }
}
