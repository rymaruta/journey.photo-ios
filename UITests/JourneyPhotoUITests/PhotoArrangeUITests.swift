import XCTest

/// 並び順を変える画面（2026-12-30 owner）: 長押しのメニューから開き、指で動かし、保存せずに閉じる。
/// 見本の利用者は鍵を持たないので、保存は試さない
final class PhotoArrangeUITests: JPUITestCase {

    private static let userId = "5d0e5d0e-0000-4000-8000-000000000001"

    /// 本番の人の写真では試さない（その人が並べ替えていると「元の順に戻す」が初めから押せる）。見本の利用者の20枚で試す
    func testArrangesPhotosFromTheMyPageMenu() throws {
        continueAfterFailure = false
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPStoreDemo", "YES", "-JPPreviewDisplayName", "わたしの旅", "-JPPreviewMyPhotos", "20"]
        app.launchArguments += ["-foundingGift.done.\(Self.userId)", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 25), "同意の画面が出ない")
        agree.tap()
        XCTAssertTrue(waitUntilGone(agree), "同意の画面が消えない")
        let myPage = app.tabBars.firstMatch.buttons.element(boundBy: 4)
        XCTAssertTrue(myPage.waitForExistence(timeout: 20), "タブが出ない")
        myPage.tap()

        let photo = app.buttons["mypage.photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20), "自分の写真が並ばない")
        while !photo.isHittable, app.buttons["mypage.edit"].firstMatch.isHittable { app.swipeUp() }
        XCTAssertTrue(waitUntilStill(photo, hittable: true), "写真を押せる所まで送れない")
        photo.press(forDuration: 1.2)
        let arrange = app.buttons["並び順を変える"].firstMatch
        XCTAssertTrue(arrange.waitForExistence(timeout: 5), "長押しのメニューに「並び順を変える」が無い")
        arrange.tap()

        let cells = app.descendants(matching: .any).matching(identifier: "photoArrange.photo")
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 10), "並べる画面に写真が出ない")
        let reset = app.buttons["photoArrange.reset"]
        XCTAssertFalse(reset.isEnabled, "まだ並べていないのに「元の順に戻す」が押せる")
        XCTAssertGreaterThanOrEqual(reset.frame.height, 43.5)
        cells.element(boundBy: 0).press(forDuration: 0.6, thenDragTo: cells.element(boundBy: 2), withVelocity: .slow,
                                        thenHoldForDuration: 0.5)
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: reset)
        waitForExpectations(timeout: 5)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "14r-並び順を変える"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["閉じる"].firstMatch.tap()
        app.buttons["保存せずに閉じる"].firstMatch.tap()
        XCTAssertTrue(cells.firstMatch.waitForNonExistence(timeout: 10), "保存せずに閉じられない")
    }
}
