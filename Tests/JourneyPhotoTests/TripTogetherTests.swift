import XCTest
@testable import JourneyPhoto

/// みんなで埋める旅行プラン（2026-12-21・最高の案 16）。読み直す条件、仲間が足した場所、全部の日が埋まった合図
final class TripTogetherTests: XCTestCase {
    private func plan(rev: Int = 1, members: [String] = ["me", "mio"], days: [[TripItem]],
                      by: [String: String] = [:], start: String? = nil) -> TripPlan {
        TripPlan(planId: "p1", title: "週末の京都", startDate: start, days: days.map { TripDay(items: $0) },
                 share: TripShare(ownerId: "me", memberIds: members, rev: rev), addedBy: by)
    }
    private let kiyomizu = TripItem.spot(spotId: "sp_kiyomizu", note: nil)
    private let bamboo = TripItem.spot(spotId: "sp_bamboo", note: nil)
    private let nishiki = TripItem.location(slug: "nishiki", note: nil)

    /// 共有の仲間が自分のほかにもいて、前に出ていて、電波があるときだけ読み直す
    func testPollsOnlyWhileSharedActiveAndOnline() {
        let shared = plan(days: [[kiyomizu]])
        XCTAssertTrue(TripTogether.polls(plan: shared, offline: false, active: true))
        XCTAssertFalse(TripTogether.polls(plan: shared, offline: true, active: true), "圏外で読み直している")
        XCTAssertFalse(TripTogether.polls(plan: shared, offline: false, active: false), "裏で読み直している")
        XCTAssertFalse(TripTogether.polls(plan: plan(members: ["me"], days: [[kiyomizu]]), offline: false, active: true),
                       "1人だけのプランを読み直している")
        XCTAssertFalse(TripTogether.polls(plan: TripPlan(planId: "p", title: "一人旅"), offline: false, active: true))
        XCTAssertFalse(TripTogether.polls(plan: nil, offline: false, active: true))
    }

    /// 最初の2分は5秒おき、変わらない間が続いたら15秒おき
    func testIntervalSlowsDownWhenNothingChanges() {
        XCTAssertEqual(TripTogether.interval(quietRounds: 0), .seconds(5))
        XCTAssertEqual(TripTogether.interval(quietRounds: 23), .seconds(5))
        XCTAssertEqual(TripTogether.interval(quietRounds: 24), .seconds(15))
    }

    /// 手元で直している間は上書きしない
    func testDoesNotReplaceWhileEditing() {
        XCTAssertTrue(TripTogether.mayReplace(dirty: false, sending: false, hasProblem: false, reviewing: false))
        XCTAssertFalse(TripTogether.mayReplace(dirty: true, sending: false, hasProblem: false, reviewing: false))
        XCTAssertFalse(TripTogether.mayReplace(dirty: false, sending: true, hasProblem: false, reviewing: false))
        XCTAssertFalse(TripTogether.mayReplace(dirty: false, sending: false, hasProblem: true, reviewing: false))
        XCTAssertFalse(TripTogether.mayReplace(dirty: false, sending: false, hasProblem: false, reviewing: true))
    }

    func testChangedSeesRevDaysAndDates() {
        let a = plan(days: [[kiyomizu]])
        XCTAssertFalse(TripTogether.changed(before: a, after: a))
        XCTAssertTrue(TripTogether.changed(before: a, after: plan(rev: 2, days: [[kiyomizu]])))
        XCTAssertTrue(TripTogether.changed(before: a, after: plan(days: [[kiyomizu, bamboo]])))
        XCTAssertTrue(TripTogether.changed(before: a, after: plan(days: [[kiyomizu]], start: "2027-01-09")))
    }

    /// 新しく出てきた場所のうち、自分以外が足したものだけ
    func testNewFromOthersSkipsMineAndOldOnes() {
        let before = plan(days: [[kiyomizu], []], by: ["s:sp_kiyomizu": "mio"])
        let after = plan(rev: 2, days: [[kiyomizu, nishiki], [bamboo]],
                         by: ["s:sp_kiyomizu": "mio", "l:nishiki": "mio"])
        XCTAssertEqual(TripTogether.newFromOthers(before: before, after: after, me: "me"), ["l:nishiki"],
                       "前からある場所や、足した人の分からない場所に「新しい」が付いている")
        let mine = plan(rev: 2, days: [[kiyomizu], [bamboo]], by: ["s:sp_bamboo": "me"])
        XCTAssertEqual(TripTogether.newFromOthers(before: before, after: mine, me: "me"), [], "自分が足した場所に付いている")
    }

    /// 空いている日があった姿から全部埋まったときだけ。開いたときの読み込み（空から）は数えない
    func testJustFilledOnlyOnTheLastEmptyDay() {
        let half = [TripDay(items: [kiyomizu]), TripDay()]
        let full = [TripDay(items: [kiyomizu]), TripDay(items: [bamboo])]
        XCTAssertTrue(TripTogether.justFilled(before: half, after: full))
        XCTAssertFalse(TripTogether.justFilled(before: [], after: full), "開いたときの読み込みで出している")
        XCTAssertFalse(TripTogether.justFilled(before: full, after: full), "もう埋まっていたのに出している")
        XCTAssertFalse(TripTogether.justFilled(before: half, after: half))
        XCTAssertFalse(TripTogether.allFilled([]), "日の無いプランを埋まったと言っている")
    }

    /// 読み直しの答えは、読んでいる間に何も変わっていないときだけ映す（2026-12-22。足した場所や題が古い姿で消えていた）
    func testAnswerIsDroppedWhenSomethingChangedWhileReading() {
        let a = plan(days: [[kiyomizu]])
        let b = plan(rev: 2, days: [[kiyomizu, bamboo]])
        XCTAssertEqual(TripTogether.step(asked: a, now: a, fresh: b, mayReplace: true), .show(before: a, after: b))
        XCTAssertEqual(TripTogether.step(asked: a, now: a, fresh: b, mayReplace: false), .askAgain, "直しの上に重ねた")
        // 読んでいる間に自分の直しを送り終えた。届いた姿は自分の直しより前のもの
        let saved = plan(rev: 2, days: [[kiyomizu, nishiki]])
        XCTAssertEqual(TripTogether.step(asked: a, now: saved, fresh: a, mayReplace: true), .askAgain, "古い姿に戻した")
        XCTAssertEqual(TripTogether.step(asked: saved, now: saved, fresh: a, mayReplace: true), .askAgain, "前の版の姿に戻した")
        XCTAssertEqual(TripTogether.step(asked: a, now: a, fresh: a, mayReplace: true), .same)
        XCTAssertEqual(TripTogether.step(asked: a, now: a, fresh: nil, mayReplace: true), .same, "読めなかった回で上書きした")
    }

    func testWordsHaveNoMiddleDot() {
        for text in [TripTogether.filledToast, TripTogether.newMark] { XCTAssertFalse(text.contains("・"), text) }
    }
}
