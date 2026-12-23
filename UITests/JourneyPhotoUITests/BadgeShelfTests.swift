import XCTest

/// **バッジの4段と12種**（2026-12-22）。棚 → 手に取る → 裏返す → まだのバッジの札 → その分類だけの地図、と、新しい段の全画面。
/// 押して進めることを確かめ、途中の絵を残す。持ち物と進み具合は Debug の見本（`PreviewSession.badges`・`badgeStatus`）
final class BadgeShelfTests: JPUITestCase {

    private static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"

    func testShelfViewerAndLockedBadge() {
        let app = launch(["-JPPreviewBadges", "first:1,photos:3,spots:1,books:1,earlyUser:1,morning:4,evening:3,night:2,prefectures:1,mountain:2,shrine:1"])
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20))
        tabBar.buttons.element(boundBy: 4).tap()
        let nameLine = element(app, "mypage.nameLine"), link = element(app, "nameSide.shelf")
        XCTAssertTrue(nameLine.waitForExistence(timeout: 20))
        _ = waitUntilStill(nameLine, timeout: 6)
        nameLine.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 15), "名前の横の画面が開かない")
        reveal(link, in: app)
        link.tap()

        // 棚（上から）
        let evening = app.buttons["shelf.medal.evening"].firstMatch
        XCTAssertTrue(evening.waitForExistence(timeout: 15), "棚に夕方の光が無い")
        _ = waitUntilStill(evening)
        shoot(app, "棚（上）")

        // 手に取る → 押すと裏返る
        reveal(evening, in: app)
        evening.tap()
        let coin = element(app, "medalViewer.coin"), close = app.buttons["medalViewer.close"].firstMatch
        XCTAssertTrue(coin.waitForExistence(timeout: 15), "メダルの全画面が出ない")
        XCTAssertTrue(element(app, "medalViewer.steps").waitForExistence(timeout: 5), "銅・銀・金・虹の並びが無い")
        XCTAssertTrue(app.buttons["medalViewer.decorate"].firstMatch.isHittable, "飾るボタンが画面の外にある")
        _ = holdsFor(seconds: 3) { coin.exists }
        shoot(app, "手に取る（表）")
        coin.tap()
        _ = holdsFor(seconds: 3) { coin.exists }
        shoot(app, "手に取る（裏）")
        close.tap()
        XCTAssertTrue(waitUntilGone(close, timeout: 20), "メダルの全画面が閉じない")

        // まだのバッジ → 近くの城を地図で見る
        let castle = app.buttons["shelf.medal.castle"].firstMatch
        reveal(castle, in: app)
        shoot(app, "棚（下）")
        castle.tap()
        let map = app.buttons["lockedBadge.map"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10), "まだのバッジを押しても、もらい方の札が出ない")
        _ = waitUntilStill(map)
        shoot(app, "まだのバッジ（城）")
        map.tap()
        let filter = element(app, "map.place.clear")
        XCTAssertTrue(filter.waitForExistence(timeout: 20), "「近くの城を地図で見る」を押しても、城で絞った地図が出ない")
        XCTAssertTrue(pollUntil(timeout: 10) { filter.isHittable }, "地図の上に、前の画面が残っている")
        shoot(app, "城だけの地図")
    }

    func testNewTierIsShownOnce() {
        let app = launch(["-JPPreviewBadges", "evening:3", "-JPPreviewMedalEarned", "evening:3"])
        let close = app.buttons["medalEarned.close"].firstMatch
        XCTAssertTrue(pollUntil(timeout: 29) { close.exists && close.isHittable }, "新しい段の全画面が出ない")
        _ = holdsFor(seconds: 3) { close.exists }
        shoot(app, "新しい段になったとき")
        close.tap()
        XCTAssertTrue(waitUntilGone(close, timeout: 20), "新しい段の全画面が閉じない")
        XCTAssertTrue(holdsFor(seconds: 5) { !close.exists }, "閉じたのにもう一度出た")
    }

    // MARK: - 道具

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewBadgeStatus", "YES"] + extra
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 20) { agree.tap() }
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// 押せる所まで送る
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        _ = waitUntilStill(element)
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "86-バッジ-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
