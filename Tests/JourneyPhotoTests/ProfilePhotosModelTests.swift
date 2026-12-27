import XCTest
@testable import JourneyPhoto

/// プロフィールの編集の、自分の写真の読み込み（札 #1099）。読み込み中、0枚、読めなかったを混ぜない
@MainActor
final class ProfilePhotosModelTests: XCTestCase {

    private func wait(_ model: ProfilePhotosModel, until done: (DMAttach.Load<Photo>) -> Bool,
                      file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(2)
        while !done(model.photos) {
            if Date() > deadline { return XCTFail("変わらない（\(model.photos)）", file: file, line: line) }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    /// 読めなかった回は 0枚にしない。「もう一度」で読み直し、読めたら読み直さない
    func testFailureIsNotEmptyAndRetryReads() async throws {
        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"a","src":"/u/a.jpg"}"#.utf8))
        let model = ProfilePhotosModel()
        XCTAssertEqual(model.photos, .loading)
        model.load { nil }
        await wait(model) { $0 != .loading }
        XCTAssertEqual(model.photos, .failed)

        model.load { [photo] }
        XCTAssertEqual(model.photos, .loading, "読み直している間も失敗を出したまま")
        await wait(model) { $0 != .loading }
        XCTAssertEqual(model.photos, .loaded([photo]))

        model.load { XCTFail("読めているのに読み直した"); return nil }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(model.photos, .loaded([photo]))
    }

    func testNoPhotosIsLoadedNotFailed() async {
        let model = ProfilePhotosModel()
        model.load { [] }
        await wait(model) { $0 != .loading }
        XCTAssertEqual(model.photos, .loaded([]))
    }

    /// 画面が隠れて `.task` が取り消されても、読み込みは最後まで続く（続けて呼んでも二重に読まない）
    func testScreenTaskCancellationDoesNotStopTheRead() async {
        let model = ProfilePhotosModel()
        let gate = Gate()
        var cancelled: Bool?
        var reads = 0
        let fetch: @MainActor () async -> [Photo]? = {
            reads += 1
            await gate.wait()
            cancelled = Task.isCancelled
            return Task.isCancelled ? nil : []
        }
        let screen = Task {
            model.load(fetch: fetch)
            model.load(fetch: fetch)
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
        await gate.untilWaiting()
        screen.cancel()
        await screen.value
        await gate.open()
        await wait(model) { $0 != .loading }
        XCTAssertEqual(cancelled, false, "画面の取り消しが写真の読み込みまで止めた")
        XCTAssertEqual(model.photos, .loaded([]))
        XCTAssertEqual(reads, 1)
    }
}
