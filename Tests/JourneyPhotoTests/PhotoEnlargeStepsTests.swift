import XCTest
@testable import JourneyPhoto

/// 拡大している間の大きめの絵の読み込み（2026-12-29）: 同時に1本だけ、読み終える前に広げても後から始まる
final class PhotoEnlargeStepsTests: XCTestCase {

    func testOnlyOneLoadRunsAtATime() {
        var steps = PhotoEnlargeSteps()
        steps.want(true)
        XCTAssertTrue(steps.begins(ready: true))
        for on in [false, true, false, true] {
            steps.want(on)
            XCTAssertFalse(steps.begins(ready: true), "走っている間に2本目を始めた")
        }
        XCTAssertEqual(steps.finished(larger: true, cancelled: true), .use, "終わったときに広げていれば使う")
        XCTAssertFalse(steps.begins(ready: true), "もう持っている")
        steps.want(false)
        XCTAssertFalse(steps.held, "等倍に戻したら捨てる")
        steps.want(true)
        XCTAssertTrue(steps.begins(ready: true))
    }

    func testWaitsForThePhoto() {
        var steps = PhotoEnlargeSteps()
        steps.want(true)
        XCTAssertFalse(steps.begins(ready: false))
        XCTAssertTrue(steps.begins(ready: true), "読み終えた後に始まらない")
    }

    func testCancelledAndUselessLoads() {
        var steps = PhotoEnlargeSteps()
        steps.want(true)
        XCTAssertTrue(steps.begins(ready: true))
        steps.want(false)
        XCTAssertEqual(steps.finished(larger: false, cancelled: true), .discard)
        steps.want(true)
        XCTAssertTrue(steps.begins(ready: true))
        XCTAssertEqual(steps.finished(larger: false, cancelled: true), .again, "取り消した後でまた広げていたら読み直す")
        XCTAssertTrue(steps.begins(ready: true))
        XCTAssertEqual(steps.finished(larger: false, cancelled: false), .discard)
        XCTAssertFalse(steps.begins(ready: true), "大きくならない写真を何度も読まない")
    }
}
