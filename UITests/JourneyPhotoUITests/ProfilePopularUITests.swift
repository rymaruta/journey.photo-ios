import XCTest

/// マイページの札「人気」（2026-12-31 owner）。見本（`-JPStoreDemo`）の利用者の写真 20枚のうち 14枚にいいねを付け、
/// 番号の大きい写真ほど多くする（並びは 14, 13, … 3）
final class ProfilePopularUITests: JPUITestCase {

    private static let userId = "5d0e5d0e-0000-4000-8000-000000000001"

    override func setUp() {
        continueAfterFailure = false
    }

    private func launchMyPage(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPStoreDemo", "YES", "-JPPreviewDisplayName", "わたしの旅"]
        app.launchArguments += ["-foundingGift.done.\(Self.userId)", "YES", "-JPPreviewMyPhotos", "20"]
        // いいねが 10 以上の写真があると、起動の少しあとに「この1枚をカバーにしますか？」（`CoverOfferView`）がマイページの上に出て、
        // 札が隠れる。その案内は `testCapturesCoverOffer` で見るので、ここでは「もう聞かない」を選んだ人にする
        app.launchArguments += ["-coverOffer.never.\(Self.userId)", "YES"]
        app.launchArguments += extra
        app.launch()
        let agree = app.buttons["legal.agree"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 25), "同意の画面が出ない")
        agree.tap()
        XCTAssertTrue(waitUntilGone(agree), "同意の画面が消えない")
        let myPage = app.tabBars.firstMatch.buttons.element(boundBy: 4)
        XCTAssertTrue(myPage.waitForExistence(timeout: 20), "タブが出ない")
        myPage.tap()
        XCTAssertTrue(app.buttons["mypage.photo"].firstMatch.waitForExistence(timeout: 20), "投稿の格子が出ない")
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 札を押すと、いいねの多い順に並ぶ。押した写真の詳細が開き、戻っても「人気」のまま
    func testPopularTabShowsMostLikedFirst() {
        let app = launchMyPage(["-JPPreviewMyLikes", "14"])
        let popular = app.buttons["profile.tab.popular"].firstMatch
        XCTAssertTrue(popular.waitForExistence(timeout: 10), "「人気」の札が出ない")
        let posts = app.buttons["profile.tab.posts"].firstMatch.frame
        XCTAssertGreaterThanOrEqual(popular.frame.minX, posts.maxX - 1, "「人気」が「投稿」の右に無い")
        popular.tap()

        let cells = app.buttons.matching(identifier: "profile.popular.photo")
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 10), "「人気」の格子が出ない")
        for (index, n) in [14, 13, 12].enumerated() {
            let label = cells.element(boundBy: index).label
            XCTAssertTrue(label.hasPrefix("自分の写真 \(n)。"), "\(index + 1)番目が「自分の写真 \(n)」でない: \(label)")
        }
        shoot(app, "14r-マイページ（人気の札）")

        XCTAssertGreaterThan(cells.element(boundBy: 0).frame.width, cells.element(boundBy: 1).frame.width * 1.9, "1枚目が大きくない")
        let second = cells.element(boundBy: 1)
        while !second.isHittable, app.buttons["mypage.edit"].firstMatch.isHittable { app.swipeUp() }
        XCTAssertTrue(waitUntilStill(second, hittable: true), "2番目の写真を押せる所まで送れない")
        second.tap()
        XCTAssertTrue(app.staticTexts["自分の写真 13"].firstMatch.waitForExistence(timeout: 10), "押した写真の詳細が開かない")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(waitUntilGone(app.buttons["photo.menu"].firstMatch), "詳細が閉じない")
        XCTAssertTrue(popular.isSelected, "戻ったら「人気」の札から外れた")
    }

    /// いいねの付いた写真が足りない人には札を出さない
    func testPopularTabStaysAwayWithoutLikes() {
        let app = launchMyPage(["-JPPreviewMyLikes", "2"])
        XCTAssertFalse(app.buttons["profile.tab.popular"].firstMatch.exists, "いいねが足りないのに「人気」の札が出る")
    }

    /// 大きい字でも札が読めて押せる
    func testPopularTabAtLargeText() {
        let app = launchMyPage(["-JPPreviewMyLikes", "14",
                                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        let popular = app.buttons["profile.tab.popular"].firstMatch
        XCTAssertTrue(popular.waitForExistence(timeout: 10), "「人気」の札が出ない")
        shoot(app, "14r-マイページ（人気の札、大きい字）")
        XCTAssertTrue(waitUntilStill(popular, hittable: true), "大きい字で「人気」の札を押せない")
        popular.tap()
        XCTAssertTrue(app.buttons["profile.popular.photo"].firstMatch.waitForExistence(timeout: 10), "「人気」の格子が出ない")
    }
}
