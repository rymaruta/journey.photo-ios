import XCTest

/// 日常の写真（2026-12-31 owner）。見本（`-JPStoreDemo`）の利用者に、日常を5枚足す（`-JPPreviewMyDaily`）。
/// 付けない回は、日常の口の無いサーバーと同じで、日常の字がどこにも出ない
final class DailyUITests: JPUITestCase {

    private static let userId = "5d0e5d0e-0000-4000-8000-000000000001"

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(daily: Bool = true, count: Int = 5, tab: Int, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPStoreDemo", "YES", "-JPPreviewDisplayName", "わたしの旅", "-JPPreviewMyPhotos", "20"]
        app.launchArguments += ["-foundingGift.done.\(Self.userId)", "YES"]
        if daily { app.launchArguments += ["-JPPreviewMyDaily", "\(count)"] }
        app.launchArguments += extra
        app.launch()
        let agree = app.buttons["legal.agree"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 25), "同意の画面が出ない")
        agree.tap()
        XCTAssertTrue(waitUntilGone(agree), "同意の画面が消えない")
        let button = app.tabBars.firstMatch.buttons.element(boundBy: tab)
        XCTAssertTrue(button.waitForExistence(timeout: 20), "タブが出ない")
        button.tap()
        return app
    }

    /// 「日常」の札に日常だけが並び、長押しで旅へ移して、元に戻せる
    func testMyPageDailyTabAndMove() {
        let app = launch(tab: 4)
        let tab = app.buttons["profile.tab.daily"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "「日常」の札が出ない")
        shoot(app, "14d-マイページ（日常の札がある）")
        tab.tap()
        XCTAssertTrue(waitForPredicate(tab, "selected == true"), "「日常」の札が選ばれない")
        let photo = app.buttons.matching(identifier: "mypage.photo").matching(NSPredicate(format: "label CONTAINS '朝の散歩'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 10), "日常の写真が並ばない")
        shoot(app, "14d-マイページ（日常）")

        while !photo.isHittable, app.buttons["mypage.edit"].firstMatch.isHittable { app.swipeUp() }
        XCTAssertTrue(waitUntilStill(photo, hittable: true), "日常の写真を押せる所まで送れない")
        photo.press(forDuration: 1.2)
        let move = app.buttons["mypage.move"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 10), "長押しに「旅に移す」が出ない")
        XCTAssertTrue(move.label.contains("旅に移す"), move.label)
        move.tap()
        let undo = app.buttons["toast.undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "移したのに「元に戻す」が出ない")
        XCTAssertTrue(waitUntilGone(photo), "旅に移した写真が「日常」に残る")
        undo.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 10), "元に戻したのに「日常」に戻らない")
    }

    /// 日常が0枚でも、自分のページには「日常」の札がある。押すと次の一手が出て、「日常」を選んだ投稿が始まる
    func testEmptyDailyTabStartsADailyPost() {
        let app = launch(count: 0, tab: 4, ["-JPPreviewUploadSample", "YES"])
        let tab = app.buttons["profile.tab.daily"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "日常が0枚だと「日常」の札が出ない")
        tab.tap()
        let post = app.buttons["mypage.emptyDaily"].firstMatch
        XCTAssertTrue(post.waitForExistence(timeout: 10), "0枚のときの次の一手が出ない")
        shoot(app, "14d-日常（0枚）")
        post.tap()
        XCTAssertTrue(app.buttons["upload.thumb.0"].firstMatch.waitForExistence(timeout: 25), "投稿の画面（見本の1枚）が開かない")
        let daily = app.buttons["upload.kind.daily"].firstMatch
        XCTAssertTrue(daily.waitForExistence(timeout: 10) && daily.isSelected, "「日常」が選ばれていない")
        XCTAssertTrue(app.descendants(matching: .any)["upload.dailyCaption"].firstMatch.waitForExistence(timeout: 20), "「日常」を選んだ投稿が始まらない")
    }

    /// 「日常」の札で長押しから並べ替えを開くと、日常の5枚だけが並ぶ（旅の写真が混ざらない）
    func testDailyTabArrangesOnlyDaily() {
        let app = launch(tab: 4)
        let tab = app.buttons["profile.tab.daily"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "「日常」の札が出ない")
        tab.tap()
        let photo = app.buttons.matching(identifier: "mypage.photo").matching(NSPredicate(format: "label CONTAINS '朝の散歩'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 10), "日常の写真が並ばない")
        while !photo.isHittable, app.buttons["mypage.edit"].firstMatch.isHittable { app.swipeUp() }
        XCTAssertTrue(waitUntilStill(photo, hittable: true), "日常の写真を押せる所まで送れない")
        photo.press(forDuration: 1.2)
        let arrange = app.buttons["mypage.arrange"].firstMatch
        XCTAssertTrue(arrange.waitForExistence(timeout: 10), "日常の長押しに「並び順を変える」が無い")
        shoot(app, "14d-日常の長押しのメニュー")
        arrange.tap()
        let cells = app.descendants(matching: .any).matching(identifier: "photoArrange.photo")
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 10), "並べる画面に写真が出ない")
        XCTAssertEqual(cells.count, 5, "旅の写真が混ざっている")
        shoot(app, "14d-日常の並び順を変える")
    }

    /// ホームの上の「日常」。自分とフォロー中の人の日常だけが並ぶ
    func testHomeDaily() {
        let app = launch(tab: 0)
        let side = app.buttons["home.side.daily"].firstMatch
        XCTAssertTrue(side.waitForExistence(timeout: 20), "ホームの上に「日常」が出ない")
        XCTAssertGreaterThanOrEqual(side.frame.height, 44, "「日常」の的が 44pt 未満")
        side.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home.daily"].firstMatch.waitForExistence(timeout: 10), "日常の一覧が開かない")
        shoot(app, "1d-ホーム（日常）")
    }

    /// 投稿は旅から始まる。日常にすると、題と撮影地の欄が消えて、ひとことだけになる
    func testComposeSwitch() {
        let app = launch(tab: 2, ["-JPPreviewUploadSample", "YES"])
        XCTAssertTrue(app.buttons["upload.thumb.0"].firstMatch.waitForExistence(timeout: 25), "投稿の画面（見本の1枚）まで行けない")
        let daily = app.buttons["upload.kind.daily"].firstMatch, trip = app.buttons["upload.kind.trip"].firstMatch
        XCTAssertTrue(daily.waitForExistence(timeout: 20), "投稿の上に「日常」が出ない")
        XCTAssertTrue(trip.isSelected, "旅から始まらない")
        XCTAssertGreaterThanOrEqual(daily.frame.height, 44, "「日常」の的が 44pt 未満")
        shoot(app, "409d-投稿（旅）")
        XCTAssertTrue(waitForPredicate(daily, "enabled == true", timeout: 20), "写真を読み終えても切り替えられない")
        daily.tap()
        XCTAssertTrue(app.descendants(matching: .any)["upload.dailyCaption"].firstMatch.waitForExistence(timeout: 10), "ひとことの欄が出ない")
        XCTAssertFalse(app.textFields["upload.title"].firstMatch.exists, "日常に題の欄がある")
        XCTAssertTrue(waitForPredicate(app.buttons["upload.submit"].firstMatch, "label CONTAINS '日常に'"), "ボタンが行き先を言わない")
        shoot(app, "409d-投稿（日常）")
        trip.tap()
        XCTAssertTrue(app.textFields["upload.title"].firstMatch.waitForExistence(timeout: 10), "旅に戻しても題の欄が出ない")
    }

    /// 日常の口の無いサーバー: 日常の字を出さない
    func testOldServerShowsNoDaily() {
        let app = launch(daily: false, tab: 4)
        XCTAssertTrue(app.buttons["mypage.photo"].firstMatch.waitForExistence(timeout: 20), "投稿の格子が出ない")
        XCTAssertFalse(app.buttons["profile.tab.daily"].firstMatch.exists, "口が無いのに「日常」の札が出る")
        app.tabBars.firstMatch.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["home.side.feed"].firstMatch.waitForExistence(timeout: 20), "ホームの切り替えが出ない")
        XCTAssertFalse(app.buttons["home.side.daily"].firstMatch.exists, "口が無いのにホームに「日常」が出る")
    }
}
