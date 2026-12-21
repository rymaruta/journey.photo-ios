import XCTest
@testable import JourneyPhoto

/// 写真アプリの共有（拡張）から本体へ写真を渡す決まり（`ShareHandoff`・`ShareInbox`・板の頁12 案9）
final class ShareHandoffTests: XCTestCase {

    // 書きかけの古さはフォルダを作った時刻で見るので、今の時刻で揃える
    private let now = Date()
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShareHandoffTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func manifest(_ files: [String], at date: Date? = nil, version: Int = ShareHandoff.currentVersion) -> ShareHandoff.Manifest {
        ShareHandoff.Manifest(version: version, createdAt: date ?? now, files: files)
    }

    /// 拡張と同じ形で1回分を置く。`writeManifest: false` は書きかけ
    @discardableResult
    private func putBatch(_ files: [String], at date: Date? = nil, version: Int = ShareHandoff.currentVersion,
                          writeManifest: Bool = true, makeFiles: [String]? = nil) throws -> URL {
        let made = date ?? now
        let batch = root.appendingPathComponent(ShareHandoff.batchName(createdAt: made, id: UUID()), isDirectory: true)
        try FileManager.default.createDirectory(at: batch, withIntermediateDirectories: true)
        for name in makeFiles ?? files where ShareHandoff.isSafeFileName(name) {
            try Data([0xFF, 0xD8, 0xFF]).write(to: batch.appendingPathComponent(name))
        }
        if writeManifest {
            try ShareHandoff.encode(manifest(files, at: made, version: version))
                .write(to: batch.appendingPathComponent(ShareHandoff.manifestName))
        }
        return batch
    }

    private func batches() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).sorted()
    }

    // MARK: - 決まり

    /// 1回に渡せる枚数は、投稿の画面が一度に扱える数と同じ
    func testLimitMatchesUploadScreen() {
        XCTAssertEqual(ShareHandoff.maxPhotos, UploadViewModel.maxSelection)
    }

    /// 上限を超えた分は、共有された順のまま後ろを落とす
    func testPlanKeepsOrderAndCutsAtLimit() {
        let names = (1...13).map { "p\($0).jpg" }
        let plan = ShareHandoff.plan(manifest(names))
        XCTAssertEqual(plan.files, Array(names.prefix(10)))
        XCTAssertEqual(plan.skippedOverLimit, 3)
        XCTAssertEqual(plan.skippedUnreadable, 0)
    }

    /// 読めない形（動画、PDF、拡張子なし）は外してから上限で切る（読めない分で枠を使わない）
    func testUnreadableFormatsAreSkippedBeforeTheLimit() {
        let names = ["clip.mov", "doc.pdf", "noext"] + (1...10).map { "p\($0).HEIC" }
        let plan = ShareHandoff.plan(manifest(names))
        XCTAssertEqual(plan.files.count, 10)
        XCTAssertEqual(plan.files.first, "p1.HEIC", "大文字の拡張子も読める")
        XCTAssertEqual(plan.skippedUnreadable, 3)
        XCTAssertEqual(plan.skippedOverLimit, 0)
    }

    /// 置き場の外を指す名前、隠しファイル、同じ名前の2度目は開かない
    func testUnsafeAndDuplicateNamesAreSkipped() {
        let plan = ShareHandoff.plan(manifest(["../secret.jpg", "a/b.jpg", ".hidden.jpg", "ok.jpg", "ok.jpg", "日本.jpg"]))
        XCTAssertEqual(plan.files, ["ok.jpg"])
        XCTAssertEqual(plan.skippedUnreadable, 5)
    }

    /// 24時間より古い、時計が戻って先の日付、版の違う受け渡しは読まない
    func testStaleRules() {
        XCTAssertFalse(ShareHandoff.isStale(manifest(["a.jpg"], at: now.addingTimeInterval(-23 * 3600)), now: now))
        XCTAssertTrue(ShareHandoff.isStale(manifest(["a.jpg"], at: now.addingTimeInterval(-25 * 3600)), now: now))
        XCTAssertFalse(ShareHandoff.isStale(manifest(["a.jpg"], at: now.addingTimeInterval(60)), now: now))
        XCTAssertTrue(ShareHandoff.isStale(manifest(["a.jpg"], at: now.addingTimeInterval(3600)), now: now))
        XCTAssertTrue(ShareHandoff.isStale(manifest(["a.jpg"], version: 2), now: now))
    }

    /// 並びは拡張と本体で同じ形で読み書きできる。壊れた並びは nil
    func testManifestRoundTrip() throws {
        // 日付は秒まで（ISO 8601）。秒の下は持たない
        let original = manifest(["a.jpg", "b.png"], at: Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down)))
        XCTAssertEqual(ShareHandoff.decode(try ShareHandoff.encode(original)), original)
        XCTAssertNil(ShareHandoff.decode(Data("{".utf8)))
    }

    /// フォルダの名前は時刻の順に並び、置き場の中の名前として安全
    func testBatchNamesSortByTime() {
        let early = ShareHandoff.batchName(createdAt: Date(timeIntervalSince1970: 9), id: UUID())
        let late = ShareHandoff.batchName(createdAt: now, id: UUID())
        XCTAssertLessThan(early, late)
        XCTAssertTrue(ShareHandoff.isSafeFileName(early))
        XCTAssertTrue(ShareHandoff.isSafeFileName(late))
    }

    // MARK: - 受け取り（置き場）

    /// 一番新しい回だけを開き、ほかの回はその場で消す
    func testTakesNewestAndRemovesOlder() throws {
        try putBatch(["old.jpg"], at: now.addingTimeInterval(-600))
        let newest = try putBatch(["new1.jpg", "new2.jpg"], at: now.addingTimeInterval(-60))
        let taken = try XCTUnwrap(ShareInbox.takeNewest(in: root, now: now))
        XCTAssertEqual(taken.batch.lastPathComponent, newest.lastPathComponent)
        XCTAssertEqual(taken.files.map(\.lastPathComponent), ["new1.jpg", "new2.jpg"])
        XCTAssertEqual(batches(), [newest.lastPathComponent], "古い回が残った")
        ShareInbox.finish(taken)
        XCTAssertEqual(batches(), [], "読み終えた回が残った")
        XCTAssertNil(ShareInbox.takeNewest(in: root, now: now), "同じ回を2度開いた")
    }

    /// 古い回は開かずに消す
    func testStaleBatchIsRemovedNotOpened() throws {
        try putBatch(["a.jpg"], at: now.addingTimeInterval(-2 * 24 * 3600))
        XCTAssertNil(ShareInbox.takeNewest(in: root, now: now))
        XCTAssertEqual(batches(), [])
    }

    /// 並びの無い書きかけ（拡張が写真を移している途中）は、開かずに残す
    func testUnfinishedBatchIsLeftAlone() throws {
        let partial = try putBatch(["a.jpg"], writeManifest: false)
        XCTAssertNil(ShareInbox.takeNewest(in: root, now: now))
        XCTAssertEqual(batches(), [partial.lastPathComponent], "書きかけを消した")
    }

    /// 書きかけのまま24時間を過ぎた回と、形の違う名前のフォルダは消す（拡張が途中で止められた分を残さない）
    func testAbandonedPartialAndForeignFoldersAreRemoved() throws {
        try putBatch(["a.jpg"], at: now.addingTimeInterval(-25 * 3600), writeManifest: false)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("stray", isDirectory: true),
                                                withIntermediateDirectories: true)
        XCTAssertNil(ShareInbox.takeNewest(in: root, now: now))
        XCTAssertEqual(batches(), [])
    }

    /// フォルダの名前から作った時刻を読める（ミリ秒まで）。形の違う名前は nil
    func testCreatedAtFromBatchName() {
        let made = Date(timeIntervalSince1970: 1_766_000_000.123)
        let name = ShareHandoff.batchName(createdAt: made, id: UUID())
        XCTAssertEqual(ShareHandoff.createdAt(batchName: name)?.timeIntervalSince1970 ?? 0,
                       made.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertNil(ShareHandoff.createdAt(batchName: "stray"))
        XCTAssertNil(ShareHandoff.createdAt(batchName: "b-12-x"))
    }

    /// 開ける写真が1枚も無い回（読めない形だけ、ファイルが無い）は消して nil
    func testBatchWithNothingReadableIsRemoved() throws {
        try putBatch(["clip.mov", "gone.jpg"], makeFiles: ["clip.mov"])
        XCTAssertNil(ShareInbox.takeNewest(in: root, now: now))
        XCTAssertEqual(batches(), [])
    }

    /// 置き場がまだ無い（App Group が無い）ときは何もしない
    func testMissingRootIsNoop() {
        XCTAssertNil(ShareInbox.takeNewest(in: root.appendingPathComponent("none"), now: now))
    }
}
