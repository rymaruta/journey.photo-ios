import XCTest

/// 並び順を変える画面（2026-12-30 owner）: 長押しのメニューから開き、指で動かし、保存せずに閉じる。
/// 見本の利用者は鍵を持たないので、保存は試さない
final class PhotoArrangeUITests: JPUITestCase {

    func testArrangesPhotosFromTheMyPageMenu() throws {
        continueAfterFailure = false
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", "67d49a68-80f1-7083-b0e0-c767886ef868"]
        app.launchArguments += ["-foundingGift.done.67d49a68-80f1-7083-b0e0-c767886ef868", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 25) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20))
        tabBar.buttons.element(boundBy: 4).tap()

        let photo = app.buttons["mypage.photo"].firstMatch
        try XCTSkipUnless(photo.waitForExistence(timeout: 20), "自分の写真を読めなかった")
        if !photo.isHittable { app.swipeUp() }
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
