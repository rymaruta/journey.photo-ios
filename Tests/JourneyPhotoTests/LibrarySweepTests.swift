import XCTest
@testable import JourneyPhoto

/// 写真の一覧を長押しして、なぞって選ぶ決まり（`LibrarySweep`・2026-12-30）
final class LibrarySweepTests: XCTestCase {

    private func photos(_ count: Int) -> [StoryLibraryRules.Item] {
        (0..<count).map { StoryLibraryRules.Item(id: "p\($0)", isVideo: false, duration: 0, date: nil) }
    }

    private func sweep(at index: Int, to stops: [Int] = [], count: Int = 40, marked: [String] = [], limit: Int = 10) throws -> LibrarySweep {
        var sweep = try XCTUnwrap(LibrarySweep(at: index, items: photos(count), marked: marked, limit: limit))
        stops.forEach { sweep.move(to: $0) }
        return sweep
    }

    // MARK: - 印の並び

    func testHoldMarksThatPhotoAndSweepingAddsInFingerOrder() throws {
        XCTAssertEqual(try sweep(at: 3).marks, ["p3"], "長押ししただけの1枚")
        XCTAssertEqual(try sweep(at: 3, to: [4, 6]).marks, ["p3", "p4", "p5", "p6"], "間を飛ばして届いた写真も付く")
        XCTAssertEqual(try sweep(at: 6, to: [3]).marks, ["p6", "p5", "p4", "p3"], "上へなぞると、番号もなぞった順")
    }

    func testSweepingBackUnmarks() throws {
        XCTAssertEqual(try sweep(at: 3, to: [8, 5]).marks, ["p3", "p4", "p5"])
        XCTAssertEqual(try sweep(at: 3, to: [8, 3]).marks, ["p3"])
        XCTAssertEqual(try sweep(at: 3, to: [8, 2]).marks, ["p3", "p2"], "始めた所を通り越して戻る")
    }

    func testStopsAtTheLimit() throws {
        let ten = (0..<10).map { "p\($0)" }
        XCTAssertEqual(try sweep(at: 0, to: [30]).marks, ten)
        XCTAssertEqual(try sweep(at: 0, to: [30, 2]).marks, ["p0", "p1", "p2"], "上限のあとに戻れば外れる")
        XCTAssertEqual(try sweep(at: 20, to: [25], marked: ten).marks, ten, "いっぱいのときは何も替えない")
    }

    func testEarlierMarksStayAndCountTowardTheLimit() throws {
        XCTAssertEqual(try sweep(at: 3, to: [6], marked: ["p20", "p5"]).marks, ["p20", "p5", "p3", "p4", "p6"])
        XCTAssertEqual(try sweep(at: 3, to: [6, 3], marked: ["p20", "p5"]).marks, ["p20", "p5", "p3"], "先に付けた印は外さない")
        XCTAssertEqual(try sweep(at: 3, to: [9], marked: ["p20", "p5"], limit: 4).marks, ["p20", "p5", "p3", "p4"])
    }

    func testStartingOnAMarkedPhotoUnmarks() throws {
        let marked = ["p7", "gone", "p3", "p4", "p20"]
        XCTAssertEqual(try sweep(at: 3, marked: marked).marks, ["p7", "gone", "p4", "p20"])
        XCTAssertEqual(try sweep(at: 3, to: [8], marked: marked).marks, ["gone", "p20"], "今の一覧に無い写真の印は残す")
        XCTAssertEqual(try sweep(at: 3, to: [8, 5], marked: marked).marks, ["p7", "gone", "p20"], "戻れば印も戻る")
    }

    func testPositionsOutsideTheListAreIgnored() throws {
        XCTAssertNil(LibrarySweep(at: 0, items: [], marked: [], limit: 10))
        XCTAssertNil(LibrarySweep(at: 5, items: photos(5), marked: [], limit: 10))
        XCTAssertEqual(try sweep(at: 3, to: [4, 99]).marks, ["p3", "p4"])
    }

    // MARK: - 指の下のマス

    /// 393pt の4列。マスは 95.25、隙間 4。先頭の2つはカメラと構図
    private func cells(count: Int, lead: Int = 2, height: Double? = nil) -> LibrarySweep.Cells {
        let rows = Double((lead + count + 3) / 4)
        return LibrarySweep.Cells(width: 393, height: height ?? rows * 99.25 - 4, columns: 4, spacing: 4, lead: lead, count: count)
    }

    func testFindsThePhotoUnderTheFinger() {
        let cells = cells(count: 9)
        XCTAssertNil(cells.item(x: 10, y: 10), "カメラのマスで始まった")
        XCTAssertNil(cells.item(x: 110, y: 10), "構図のマスで始まった")
        XCTAssertEqual(cells.item(x: 210, y: 10), 0)
        XCTAssertEqual(cells.item(x: 390, y: 90), 1)
        XCTAssertEqual(cells.item(x: 10, y: 110), 2)
        XCTAssertEqual(cells.item(x: 210, y: 210), 8)
        XCTAssertNil(cells.item(x: 390, y: 210), "最後の行の空いた所で始まった")
        XCTAssertNil(cells.item(x: 10, y: -5))
        XCTAssertEqual(self.cells(count: 9, lead: 1).item(x: 110, y: 10), 0, "ストーリーはカメラだけ")
    }

    func testFingerOutsideGoesToTheNearestPhoto() {
        let cells = cells(count: 9)
        XCTAssertEqual(cells.nearest(x: 10, y: 10), 0, "カメラのマスの上は、先頭の写真")
        XCTAssertEqual(cells.nearest(x: 210, y: -300), 0)
        XCTAssertEqual(cells.nearest(x: -20, y: 110), 2)
        XCTAssertEqual(cells.nearest(x: 500, y: 110), 5)
        XCTAssertEqual(cells.nearest(x: 390, y: 900), 8)
        XCTAssertNil(self.cells(count: 0).nearest(x: 10, y: 10))
    }

    /// 行の高さが端数で丸められても、3000枚目の近くで隣の行にずれない
    func testRoundedRowsDoNotDriftFarDown() {
        let rows = 751, pitch = 99.0 + 1.0 / 3
        let cells = cells(count: 3000, height: Double(rows) * pitch - 4)
        XCTAssertEqual(cells.item(x: 10, y: 700 * pitch + 2), 700 * 4 - 2)
        XCTAssertEqual(cells.item(x: 10, y: 700 * pitch + 90), 700 * 4 - 2)
        // 高さがまだ見積もりのとき
        XCTAssertEqual(self.cells(count: 3000, height: 5000).item(x: 10, y: 10 * 99.25 + 2), 38)
    }

    // MARK: - 端で送る

    func testScrollsOnlyNearTheEdges() {
        func speed(_ y: Double, highest: Double? = nil, lowest: Double? = nil) -> Double {
            LibrarySweep.edgeVelocity(y: y, height: 600, highest: highest ?? min(y, 300), lowest: lowest ?? max(y, 300))
        }
        XCTAssertEqual(speed(300), 0)
        XCTAssertEqual(speed(536), 0)
        XCTAssertEqual(speed(568), 200, accuracy: 0.01)
        XCTAssertEqual(speed(700), 400, accuracy: 0.01, "一覧の下へ出ても、速さは頭打ち")
        XCTAssertEqual(speed(32), -200, accuracy: 0.01)
        XCTAssertEqual(speed(-50), -400, accuracy: 0.01)
        XCTAssertEqual(speed(580, highest: 575, lowest: 580), 0, "下の端のマスを長押ししただけで送った")
        XCTAssertEqual(speed(20, highest: 20, lowest: 25), 0, "上の端のマスを長押ししただけで送った")
        XCTAssertGreaterThan(speed(590, highest: 575, lowest: 590), 0, "端へ向かって動かしても送らない")
    }

    /// 一覧の外（下の「次へ」、上の見出し）まで指が出ても、見えていない写真に印を付けない
    func testFingerOutsideTheListStaysOnVisiblePhotos() {
        func reach(_ y: Double, start: Double = 300) -> Double {
            LibrarySweep.visible(y: y, start: start, top: 100, bottom: 700)
        }
        XCTAssertEqual(reach(400), 400)
        XCTAssertEqual(reach(820), 700, "「次へ」の裏に隠れた写真に届いた")
        XCTAssertEqual(reach(20), 100, "見出しの裏に隠れた写真に届いた")
        XCTAssertEqual(reach(710, start: 710), 710, "一覧が縮んだだけで、長押しした写真の隣の行へずれた")
        XCTAssertEqual(reach(820, start: 710), 710)
    }

    func testDoesNotScrollPastTheLimit() throws {
        let down = try sweep(at: 0, to: [30])
        XCTAssertFalse(down.canScroll(100), "上限まで付いたのに先へ送った")
        XCTAssertTrue(down.canScroll(-100), "戻る向きに送れない")
        let up = try sweep(at: 30, to: [0])
        XCTAssertFalse(up.canScroll(-100))
        XCTAssertTrue(up.canScroll(100))
        XCTAssertTrue(try sweep(at: 0, to: [5]).canScroll(100))
        XCTAssertTrue(try sweep(at: 0, to: [30], marked: (0..<10).map { "p\($0)" }).canScroll(100), "外すときは上限と関係ない")
    }

    // MARK: - 離したとき

    /// 長押しして動かさずに離しても、同じマスのボタンで印が外れない。ほかのマスと、次の1回は今までどおり
    func testReleaseDoesNotCountAsATap() {
        var held = LibrarySweep.Held(id: "p3", endedAt: nil)
        XCTAssertTrue(held.swallows("p3", now: 10))
        XCTAssertFalse(held.swallows("p4", now: 10))
        held.endedAt = 10
        XCTAssertTrue(held.swallows("p3", now: 10.05))
        XCTAssertFalse(held.swallows("p3", now: 10.5))
    }

    /// 選ぶ形になると、投稿とストーリーは替えられない（なぞった指の横の動きで替わらない）
    @MainActor
    func testSweepingKeepsTheScreenFromSwitching() async throws {
        let flow = CreateFlow(mode: .post)
        XCTAssertTrue(flow.canSwitch)
        flow.notePicking(CreateFlowRules.picking(marking: true, loading: false, singleTap: false), from: .post)
        XCTAssertFalse(flow.canSwitch)
    }
}
