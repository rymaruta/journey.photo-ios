import XCTest
@testable import JourneyPhoto

/// 「AI に頼む」の公開の写真の読み方（札 #837）。開いた直後にメインの流れを止めない
final class AskPhotoSourceTests: XCTestCase {

    /// 絞り込みの呼ばれ方を控える（メインの外から書くので鍵を掛ける）
    private final class Record: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [(count: Int, onMain: Bool)] = []
        var all: [(count: Int, onMain: Bool)] { lock.withLock { calls } }
        func add(_ count: Int, onMain: Bool) { lock.withLock { calls.append((count, onMain)) } }
    }

    /// メインの外から立てる印（`DispatchSemaphore.wait` は async の中で使えないので、印を見て待つ）
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        var isOn: Bool { lock.withLock { on } }
        func raise() { lock.withLock { on = true } }
    }

    private func photo(_ id: String, userId: String) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"userId\":\"\(userId)\"}".utf8))
    }

    /// 🔴 画面（メイン）から呼んでも、「見せない」の絞り込みはメインの外で1回だけ走る。
    /// 前は読み終えたあと、探すの段を全部の写真からメインで2回作り直していた（probe の `hitch2638@1712, loadEnd@1894`）
    @MainActor
    func testFilterRunsOnceOffTheMainThread() async throws {
        let photos = [try photo("p1", userId: "a"), try photo("p2", userId: "b"), try photo("p3", userId: "a")]
        let snapshot = ModerationSnapshot(blocked: ["b"], reported: [])
        let record = Record()
        let loaded = await AskPhotoSource.load(fetch: { photos }, filter: { list in
            record.add(list.count, onMain: Thread.isMainThread)
            return snapshot.visible(list)
        })
        XCTAssertEqual(loaded?.map(\.id), ["p1", "p3"], "ブロックした人の写真を答えに出さない")
        XCTAssertEqual(record.all.count, 1, "絞り込みは1回だけ")
        XCTAssertEqual(record.all.first?.count, 3)
        XCTAssertEqual(record.all.first?.onMain, false, "絞り込みがメインの流れで走った")
    }

    /// 取れなかったときは nil（画面は空の一覧で「取りに行き終えた」とする）。絞り込みは呼ばない
    @MainActor
    func testFailedFetchReturnsNilWithoutFiltering() async {
        struct Down: Error {}
        let record = Record()
        let loaded = await AskPhotoSource.load(fetch: { throw Down() }, filter: { list in
            record.add(list.count, onMain: Thread.isMainThread)
            return list
        })
        XCTAssertNil(loaded)
        XCTAssertTrue(record.all.isEmpty)
    }

    /// 絞り込みが重くても、その間メインの流れは他の仕事を進められる（止まらない）。
    /// 絞り込みは、メインが進めた合図を待つ。メインで走っていれば合図は来ず、待ちが時間切れになる
    @MainActor
    func testMainActorStaysFreeWhileFiltering() async throws {
        let photos = [try photo("p1", userId: "a")]
        let started = Flag()
        let mainMoved = DispatchSemaphore(value: 0)
        let record = Record()
        let load = Task { @MainActor in
            await AskPhotoSource.load(fetch: { photos }, filter: { list in
                started.raise()
                let released = mainMoved.wait(timeout: .now() + 3) == .success
                record.add(released ? 1 : 0, onMain: Thread.isMainThread)
                return list
            })
        }
        // 絞り込みが始まるまで、メインを空けて待つ
        let deadline = Date().addingTimeInterval(5)
        while !started.isOn, Date() < deadline { await Task.yield() }
        // メインの流れで1つ仕事を進め、合図を出す
        await MainActor.run { mainMoved.signal() }
        let loaded = await load.value
        XCTAssertEqual(loaded?.map(\.id), ["p1"])
        XCTAssertEqual(record.all.first?.count, 1, "絞り込みの間、メインの流れが止まっていた")
    }
}
