import XCTest

/// 写真を見た人の数（2027-01-01 owner）。見本（`-JPStoreDemo`）の利用者の写真には「128」が出て、人の写真には出ない
final class PhotoViewCountUITests: JPUITestCase {

    private static let userId = "5d0e5d0e-0000-4000-8000-000000000001"

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPStoreDemo", "YES", "-JPPreviewDisplayName", "わたしの旅"]
        app.launchArguments += ["-foundingGift.done.\(Self.userId)", "YES", "-JPPreviewMyPhotos", "3"]
        app.launchArguments += extra
        app.launch()
        let agree = app.buttons["legal.agree"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 25), "同意の画面が出ない")
        agree.tap()
        XCTAssertTrue(waitUntilGone(agree), "同意の画面が消えない")
        return app
    }

    private func count(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["photo.viewCount"].firstMatch
    }

    private func openMine(_ app: XCUIApplication) {
        let myPage = app.tabBars.firstMatch.buttons.element(boundBy: 4)
        XCTAssertTrue(myPage.waitForExistence(timeout: 20), "タブが出ない")
        myPage.tap()
        let photo = app.buttons["mypage.photo"].firstMatch
        XCTAssertTrue(app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20), "マイページが出ない")
        // 大きい字では格子が画面のずっと下にあり、送るまで作られない
        for _ in 0..<15 where !(photo.waitForExistence(timeout: 1) && photo.isHittable) { app.swipeUp() }
        XCTAssertTrue(photo.waitForExistence(timeout: 10), "投稿の格子が出ない")
        XCTAssertTrue(waitUntilStill(photo, hittable: true), "自分の写真を押せる所まで送れない")
        photo.tap()
        XCTAssertTrue(app.buttons["photo.like"].firstMatch.waitForExistence(timeout: 15), "写真の詳細が開かない")
    }

    /// 自分の写真に数が出る（いいねの段のすぐ下・押せない）。人の写真には出ない
    func testCountShowsOnlyOnOwnPhoto() {
        let app = launch()
        let others = app.buttons.matching(identifier: "feed.photo")
            .matching(NSPredicate(format: "NOT (label BEGINSWITH %@)", "自分の写真")).firstMatch
        XCTAssertTrue(others.waitForExistence(timeout: 25), "ホームに人の写真が出ない")
        // 勢いの付かない短い引きで送る（払うと、探している写真を通り過ぎ続ける）
        for _ in 0..<15 where !others.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            waitUntilStill(others, timeout: 1, stablePolls: 2, hittable: true)
        }
        XCTAssertTrue(waitUntilStill(others, hittable: true), "人の写真を押せる所まで送れない")
        others.tap()
        XCTAssertTrue(app.buttons["photo.like"].firstMatch.waitForExistence(timeout: 15), "人の写真の詳細が開かない")
        XCTAssertFalse(count(app).waitForExistence(timeout: 3), "人の写真に見た人の数が出た")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(waitUntilGone(app.buttons["photo.menu"].firstMatch), "詳細が閉じない")

        openMine(app)
        XCTAssertTrue(count(app).waitForExistence(timeout: 10), "自分の写真に見た人の数が出ない")
        XCTAssertEqual(count(app).label, "128人が閲覧")
        XCTAssertFalse(app.buttons["photo.viewCount"].exists, "押せない数がボタンとして読まれる")
        XCTAssertGreaterThanOrEqual(count(app).frame.maxY, app.buttons["photo.like"].firstMatch.frame.maxY, "いいねの段の下に無い")
        shoot(app, "02v-写真の詳細（見た人の数）")
    }

    /// 大きい字でも、数がいいねの段と重ならない
    func testCountAtLargeText() {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        openMine(app)
        for _ in 0..<5 where !count(app).waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(count(app).waitForExistence(timeout: 10), "大きい字で見た人の数が出ない")
        shoot(app, "02v-写真の詳細（見た人の数、大きい字）")
    }
}
