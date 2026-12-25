import XCTest
@testable import JourneyPhoto

/// 旅行プランの並べ替え・別の日へ移す・ひとこと（`TripPlanEdit`・2026-09-30）。
///
/// 見張るのは: **順番が変わる**・**別の日へ移る**・**断るときは何も変えない**
/// （範囲外・移す先がいっぱい）・**ひとことは空白を落とし、空なら外し、UTF-16 で200まで**。
final class TripPlanEditTests: XCTestCase {

    private func s(_ id: String) -> TripItem { .spot(spotId: id, note: nil) }
    private func ids(_ day: TripDay) -> [String] {
        day.items.map { item in
            switch item {
            case .spot(let id, _): return id
            case .location(let slug, _): return slug
            }
        }
    }
    private var sample: [TripDay] {
        [TripDay(items: [s("a"), s("b"), s("c")]), TripDay(items: [s("d")])]
    }

    // MARK: - 同じ日の中

    func testMoveUpAndDownSwapNeighbours() throws {
        let up = try XCTUnwrap(TripPlanEdit.moveUp(sample, day: 0, item: 2))
        XCTAssertEqual(ids(up[0]), ["a", "c", "b"])
        let down = try XCTUnwrap(TripPlanEdit.moveDown(sample, day: 0, item: 0))
        XCTAssertEqual(ids(down[0]), ["b", "a", "c"])
        // ほかの日は触らない
        XCTAssertEqual(ids(up[1]), ["d"])
    }

    func testMoveUpAtTopAndDownAtBottomRefuse() {
        XCTAssertNil(TripPlanEdit.moveUp(sample, day: 0, item: 0))
        XCTAssertNil(TripPlanEdit.moveDown(sample, day: 0, item: 2))
        XCTAssertNil(TripPlanEdit.moveDown(sample, day: 1, item: 0))
    }

    // MARK: - 別の日へ

    func testMoveToAnotherDayAppendsAtTheEnd() throws {
        let moved = try XCTUnwrap(TripPlanEdit.moveToDay(sample, day: 0, item: 1, toDay: 1))
        XCTAssertEqual(ids(moved[0]), ["a", "c"])
        XCTAssertEqual(ids(moved[1]), ["d", "b"])
    }

    func testMoveToSameDayOrMissingDayRefuses() {
        XCTAssertNil(TripPlanEdit.moveToDay(sample, day: 0, item: 1, toDay: 0))
        XCTAssertNil(TripPlanEdit.moveToDay(sample, day: 0, item: 1, toDay: 5))
        XCTAssertNil(TripPlanEdit.moveToDay(sample, day: 0, item: 9, toDay: 1))
        XCTAssertNil(TripPlanEdit.moveToDay(sample, day: 7, item: 0, toDay: 1))
    }

    /// 移す先がいっぱい（サーバーの上限）なら移さない。**移す元からも消さない**
    func testMoveIntoAFullDayRefusesAndKeepsTheItem() {
        let full = TripDay(items: (0..<TripPlanService.itemsPerDayMax).map { s("f\($0)") })
        let days = [TripDay(items: [s("x")]), full]
        XCTAssertNil(TripPlanEdit.moveToDay(days, day: 0, item: 0, toDay: 1))
        XCTAssertEqual(TripPlanEdit.movableDays(days, from: 0), [])
    }

    /// 同じ日の中の並べ替えは、いっぱいの日でもできる（数は変わらない）
    func testReorderInsideAFullDayIsAllowed() throws {
        let full = TripDay(items: (0..<TripPlanService.itemsPerDayMax).map { s("f\($0)") })
        let moved = try XCTUnwrap(TripPlanEdit.moveUp([full], day: 0, item: 1))
        XCTAssertEqual(Array(ids(moved[0]).prefix(2)), ["f1", "f0"])
    }

    func testMovableDaysExcludesTheSourceDay() {
        let days = [TripDay(), TripDay(), TripDay()]
        XCTAssertEqual(TripPlanEdit.movableDays(days, from: 1), [0, 2])
    }

    // MARK: - ひとこと

    func testSetNoteTrimsAndKeepsTheKind() throws {
        let days = [TripDay(items: [.location(slug: "金沢", note: nil)])]
        let out = try XCTUnwrap(TripPlanEdit.setNote(days, day: 0, item: 0, note: "  朝いちばんに  \n"))
        XCTAssertEqual(out[0].items[0], .location(slug: "金沢", note: "朝いちばんに"))
    }

    func testEmptyNoteRemovesIt() throws {
        let days = [TripDay(items: [.spot(spotId: "sp_1", note: "前のメモ")])]
        let out = try XCTUnwrap(TripPlanEdit.setNote(days, day: 0, item: 0, note: "   "))
        XCTAssertEqual(out[0].items[0], .spot(spotId: "sp_1", note: nil))
        XCTAssertNil(out[0].items[0].note)
    }

    /// サーバーと同じく UTF-16 の単位で200まで。**絵文字（2単位）の途中では切らない**
    func testNoteIsClampedToTheServerLimitInUTF16() throws {
        let days = [TripDay(items: [s("a")])]
        let long = String(repeating: "😀", count: 150)   // 300 単位
        let out = try XCTUnwrap(TripPlanEdit.setNote(days, day: 0, item: 0, note: long))
        let note = try XCTUnwrap(out[0].items[0].note)
        XCTAssertEqual(note.utf16.count, TripPlanService.noteMax)
        XCTAssertEqual(note, String(repeating: "😀", count: 100))
    }

    func testSetNoteOnMissingItemRefuses() {
        XCTAssertNil(TripPlanEdit.setNote(sample, day: 0, item: 9, note: "x"))
    }

    /// 送る形にひとことが載る（サーバーが受ける `note`）
    func testNoteIsEncoded() throws {
        let days = try XCTUnwrap(TripPlanEdit.setNote(sample, day: 0, item: 0, note: "朝"))
        let json = String(decoding: try JSONEncoder().encode(days[0]), as: UTF8.self)
        XCTAssertTrue(json.contains(#""note":"朝""#), json)
    }

    // MARK: - 保存の対象になる

    /// 並べ替えもひとことも「変えた」扱い（保存ボタンが点き、戻るときに確かめる）
    func testReorderAndNoteMakeThePlanDirty() throws {
        let plan = TripPlan(planId: "p", title: "t", days: sample)
        XCTAssertFalse(TripPlanText.isDirty(plan: plan, days: sample, start: nil, end: nil))
        let moved = try XCTUnwrap(TripPlanEdit.moveDown(sample, day: 0, item: 0))
        XCTAssertTrue(TripPlanText.isDirty(plan: plan, days: moved, start: nil, end: nil))
        let noted = try XCTUnwrap(TripPlanEdit.setNote(sample, day: 1, item: 0, note: "夕方"))
        XCTAssertTrue(TripPlanText.isDirty(plan: plan, days: noted, start: nil, end: nil))
    }

    // MARK: - 書く欄を開いている間に日程が変わったとき

    /// 同じ位置に同じ項目があればそこ
    func testLocateKeepsThePositionWhenUnchanged() {
        XCTAssertEqual(TripPlanEdit.locate(sample, day: 0, item: 1, original: s("b")), 1)
    }

    /// 並びが変わっていたら、**同じ項目を探し直す**（同じ位置の別の項目に書かない）
    func testLocateFollowsTheItemWhenTheDayWasReordered() throws {
        let reordered = try XCTUnwrap(TripPlanEdit.moveUp(sample, day: 0, item: 2))   // a c b
        XCTAssertEqual(TripPlanEdit.locate(reordered, day: 0, item: 1, original: s("b")), 2)
    }

    /// 消えていたら書かない（呼ぶ側が知らせる）
    func testLocateGivesUpWhenTheItemIsGone() {
        let days = [TripDay(items: [s("a"), s("c")])]
        XCTAssertNil(TripPlanEdit.locate(days, day: 0, item: 1, original: s("b")))
        XCTAssertNil(TripPlanEdit.locate(days, day: 3, item: 0, original: s("a")))
    }

    /// 同じ項目が2つあるときは、開いた位置を優先し、ずれたら近い方（先頭の方ではない）
    func testLocatePrefersTheOpenedPositionAmongDuplicates() {
        let bab = [TripDay(items: [s("b"), s("a"), s("b")])]
        XCTAssertEqual(TripPlanEdit.locate(bab, day: 0, item: 2, original: s("b")), 2)
        // 2つ目の b を開いている間に a が外れた → [b, b] の後ろの方
        let bb = [TripDay(items: [s("b"), s("b")])]
        XCTAssertEqual(TripPlanEdit.locate(bb, day: 0, item: 2, original: s("b")), 1)
        // 近い方と後ろの方が違う形（後ろの方を返す作りを見分ける）
        let abcb = [TripDay(items: [s("a"), s("b"), s("c"), s("b")])]
        XCTAssertEqual(TripPlanEdit.locate(abcb, day: 0, item: 0, original: s("b")), 1)
    }

    /// 選んでいる間に仲間が並びを変えても、押した場所だけを替える（位置で替えると別の場所を消す）。消えていたら替えない
    func testReplacingFollowsTheItemNotThePosition() {
        let reordered = [TripDay(items: [s("b"), s("a"), s("c")])]
        XCTAssertEqual(TripPlanEdit.replacing(reordered, day: 0, item: 1, original: s("b"), with: s("z")),
                       [TripDay(items: [s("z"), s("a"), s("c")])])
        XCTAssertNil(TripPlanEdit.replacing([TripDay(items: [s("a"), s("c")])], day: 0, item: 1, original: s("b"), with: s("z")))
    }

    // MARK: - 日を消す

    func testOnlyDaysWithItemsAskBeforeRemoving() {
        XCTAssertTrue(TripPlanEdit.confirmsRemoving(TripDay(items: [s("a")])))
        XCTAssertFalse(TripPlanEdit.confirmsRemoving(TripDay()))
    }

    func testRemoveDayRefusesWhenTheDayChangedWhileAsking() throws {
        let removed = try XCTUnwrap(TripPlanEdit.removeDay(sample, at: 0, snapshot: sample))
        XCTAssertEqual(removed.map(ids), [["d"]])
        // 確かめている間に日程が変わった（1日目が消えて添字の先が別の日）→ 何もしない
        XCTAssertNil(TripPlanEdit.removeDay([sample[1]], at: 0, snapshot: sample))
        XCTAssertNil(TripPlanEdit.removeDay(sample, at: 2, snapshot: sample))
        // 同じ中身の日が2つ。確かめている間に片方が消えても、残りの日を消さない
        let twin = TripDay(items: [s("a")])
        XCTAssertNil(TripPlanEdit.removeDay([twin], at: 0, snapshot: [twin, twin]))
    }
}

// MARK: - 日付と日の数（2026-12-21）

extension TripPlanEditTests {
    private func day(_ id: String) -> TripDay { TripDay(items: [.spot(spotId: id, note: nil)]) }

    func testChangingDatesFitsTheDayCount() {
        let two = [day("a"), day("b")]
        // 4日へ延ばす: 空の日が後ろに2つ
        XCTAssertEqual(TripPlanEdit.fitting(two, start: "2026-12-24", end: "2026-12-27"), two + [TripDay(), TripDay()])
        // 縮める: 落とすのは後ろの空の日だけ
        XCTAssertEqual(TripPlanEdit.fitting(two + [TripDay(), TripDay()], start: "2026-12-24", end: "2026-12-26"), two + [TripDay()])
        XCTAssertEqual(TripPlanEdit.fitting(two, start: "2026-12-24", end: "2026-12-24"), two, "場所のある日を落とした")
        let gap = [day("a"), TripDay(), day("c"), TripDay()]
        XCTAssertEqual(TripPlanEdit.fitting(gap, start: "2026-12-24", end: "2026-12-24"), Array(gap.prefix(3)), "間の空の日は残す")
        // 同じ日数・日付が無い・片方だけ・前後が逆なら変えない
        XCTAssertEqual(TripPlanEdit.fitting(two, start: "2026-12-24", end: "2026-12-25"), two)
        XCTAssertEqual(TripPlanEdit.fitting(two, start: nil, end: nil), two)
        XCTAssertEqual(TripPlanEdit.fitting(two, start: "2026-12-24", end: nil), two)
        XCTAssertEqual(TripPlanEdit.fitting(two, start: "2026-12-25", end: "2026-12-20"), two)
        // 上限まで
        XCTAssertEqual(TripPlanEdit.fitting([], start: "2026-01-01", end: "2026-12-31").count, TripPlanService.daysMax)
    }

    func testAddingADayExtendsTheReturnDate() {
        let two = [day("a"), day("b")]
        let next = TripPlanEdit.addingDay(two, start: "2026-12-30", end: "2026-12-31")
        XCTAssertEqual(next?.days, two + [TripDay()])
        XCTAssertEqual(next?.end, "2027-01-01")
        // 足した日に日付が付く
        XCTAssertEqual(TripPlanText.dayDate(index: 2, day: TripDay(), start: "2026-12-30", end: next?.end), "2027-01-01")
        // まだ日付に余りがあれば帰着は動かさない・日付の無いプランは日だけ足す
        XCTAssertEqual(TripPlanEdit.addingDay([day("a")], start: "2026-12-30", end: "2026-12-31")?.end, "2026-12-31")
        XCTAssertEqual(TripPlanEdit.addingDay(two, start: nil, end: nil)?.days.count, 3)
        XCTAssertNil(TripPlanEdit.addingDay(two, start: nil, end: nil)?.end)
        XCTAssertNil(TripPlanEdit.addingDay(two, start: "2026-12-30", end: nil)?.end)
        XCTAssertNil(TripPlanEdit.addingDay(Array(repeating: TripDay(), count: TripPlanService.daysMax), start: nil, end: nil), "上限")
    }
}
