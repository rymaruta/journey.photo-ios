import XCTest
@testable import JourneyPhoto

/// 押して出た物を見える所へ送る量（`ScrollRevealRule`・`jpRevealsWhenShown`）。
/// 2026-12-22 owner「旅行プラン削除するとき見切れてる」: 一番下の「削除」で開いた確かめの札の下が、画面の外に出ていた
final class ScrollRevealRuleTests: XCTestCase {
    private typealias R = ScrollRevealRule
    /// iPhone の画面 852、上のバーの下 103、下の余白（ホームの線）34
    private let top = 103.0
    private let bottom = R.visibleBottom(frameBottom: 852, insetBottom: 34, keyboardTop: nil)

    /// 報告の形: 札の頭は見えているが、「削除する」の途中で画面が終わる
    func testACardCutAtTheBottomComesFullyIntoView() {
        let delta = R.shift(rowTop: 760, rowBottom: 910, visibleTop: top, visibleBottom: bottom)
        XCTAssertGreaterThan(delta, 0, "札の下が切れているのに送らない")
        XCTAssertLessThanOrEqual(910 - delta, bottom - R.margin, "送っても札の下が隠れている")
        XCTAssertGreaterThanOrEqual(760 - delta, top + R.margin, "送りすぎて札の頭が上のバーに隠れる")
    }

    /// 札ぜんたいが見えていれば動かさない
    func testAVisibleCardDoesNotMove() {
        XCTAssertEqual(R.shift(rowTop: 300, rowBottom: 450, visibleTop: top, visibleBottom: bottom), 0)
    }

    /// 下に固定した帯とキーボードの裏も「見えていない」。どちらか高い方を見える下端にする
    func testTheBottomBarAndTheKeyboardCountAsHidden() {
        XCTAssertEqual(R.visibleBottom(frameBottom: 852, insetBottom: 34, keyboardTop: nil), 818)
        XCTAssertEqual(R.visibleBottom(frameBottom: 852, insetBottom: 34, keyboardTop: 516), 516, "キーボードの裏を見えていると数えた")
        XCTAssertEqual(R.visibleBottom(frameBottom: 852, insetBottom: 400, keyboardTop: 516), 452, "キーボードの上の帯の裏を見えていると数えた")
        let keyboard = R.visibleBottom(frameBottom: 852, insetBottom: 34, keyboardTop: 516)
        XCTAssertGreaterThan(R.shift(rowTop: 400, rowBottom: 550, visibleTop: top, visibleBottom: keyboard), 0)
    }

    /// 大きな文字で札が見える高さより高いときは、問い（札の頭）を見せる
    func testATallerThanScreenCardShowsItsHead() {
        let delta = R.shift(rowTop: 700, rowBottom: 1600, visibleTop: top, visibleBottom: bottom)
        XCTAssertEqual(700 - delta, top + R.margin, accuracy: 0.001)
    }

    /// 1回目に送ったあと利用者が送ったら、2回目で引き戻さない
    func testDoesNotFightTheUsersScroll() {
        XCTAssertTrue(R.mayAdjust(offset: 500, sentTo: nil))
        XCTAssertTrue(R.mayAdjust(offset: 500.4, sentTo: 500))
        XCTAssertFalse(R.mayAdjust(offset: 420, sentTo: 500), "利用者が送ったのに引き戻す")
    }
}
