import XCTest

/// **マイページの写真を押すと、必ずその写真の詳細が開く**（2026-12-31 owner）。
/// 見本（`-JPStoreDemo`）の利用者に、写真 55枚、まとめて出した投稿、ピン留め、下書きを持たせて押す
final class MyPagePhotoTests: JPUITestCase {

    private static let userId = "5d0e5d0e-0000-4000-8000-000000000001"

    override func setUp() {
        continueAfterFailure = false
    }

    private func launchMyPage(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPStoreDemo", "YES", "-JPPreviewDisplayName", "わたしの旅"]
        app.launchArguments += ["-foundingGift.done.\(Self.userId)", "YES"]
        app.launchArguments += ["-JPPreviewMyPhotos", "55", "-JPPreviewDrafts", "YES"] + extra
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

    /// 「自分の写真 n」のマス
    private func cell(_ n: Int, _ app: XCUIApplication, id: String = "mypage.photo") -> XCUIElement {
        app.buttons.matching(identifier: id)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "自分の写真 \(n)。")).firstMatch
    }

    /// 押せる所まで送る
    private func reveal(_ element: XCUIElement, _ app: XCUIApplication) {
        var swipes = 0
        while !(element.exists && element.isHittable), swipes < 15 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(waitUntilStill(element, hittable: true), "送っても押せる所に出ない: \(element)")
    }

    private func assertOpened(_ n: Int, _ app: XCUIApplication, _ when: String) {
        XCTAssertTrue(app.buttons["photo.menu"].firstMatch.waitForExistence(timeout: 10), "\(when): 詳細が開かない")
        XCTAssertTrue(app.staticTexts["自分の写真 \(n)"].firstMatch.waitForExistence(timeout: 10),
                      "\(when): 押した写真と違う詳細が開いた")
    }

    private func back(_ app: XCUIApplication) {
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(waitUntilGone(app.buttons["photo.menu"].firstMatch), "詳細が閉じない")
    }

    /// 左端から払い、詳細が消えたか。指の状態の移り（`detail.pull.probe` の `trace`）を「[edgeSwipe]」の行で記録に残す
    /// （通った回も残し、落ちた回と比べる）
    private func edgeSwipe(_ app: XCUIApplication, _ name: String, y: CGFloat = 0.5, press: TimeInterval = 0.01,
                           velocity: XCUIGestureVelocity = .fast) -> Bool {
        let frame = app.frame
        let height = frame.minY + frame.height * y
        coordinate(CGPoint(x: frame.minX + 2, y: height), in: app)
            .press(forDuration: press, thenDragTo: coordinate(CGPoint(x: frame.maxX - 40, y: height), in: app),
                   withVelocity: velocity, thenHoldForDuration: 0)
        let gone = waitUntilGone(app.buttons["photo.menu"].firstMatch)
        let probe = app.descendants(matching: .any)["detail.pull.probe"].firstMatch
        print("[edgeSwipe] \(name): 戻った=\(gone)・目印=\((probe.exists ? probe.value as? String : nil) ?? "-")")
        return gone
    }

    /// 払っても戻らなかったときだけ、払い方を1つずつ変えて比べる。**試験は落ちたまま**（2026-12-31 iOS 26.5 で3回中2回戻らなかった。
    /// 試験の指の速さのせいか、人の指でも戻れないのかを記録で決める）
    private func compareEdgeSwipes(_ app: XCUIApplication) {
        _ = edgeSwipe(app, "同じ指でもう一度")
            || edgeSwipe(app, "人に近いゆっくりの指", press: 0.05, velocity: XCUIGestureVelocity(rawValue: 350))
            || edgeSwipe(app, "写真の下でゆっくりの指", y: 0.7, press: 0.05, velocity: XCUIGestureVelocity(rawValue: 350))
    }

    /// ピン留め（まとめて出した投稿の1枚）→ 戻ってすぐ別の写真 → 同じ写真をもう一度 → 端から払って戻って次 → 深く送った最後の1枚
    func testOpensEveryTimeFromPosts() {
        let app = launchMyPage(["-JPPreviewPullProbe", "YES"])
        XCTAssertTrue(app.buttons["mypage.drafts"].firstMatch.exists, "下書きの札が無い")
        for (n, when) in [(5, "ピン留めの1枚"), (1, "戻ってすぐ別の写真"), (1, "同じ写真をもう一度")] {
            reveal(cell(n, app), app)
            cell(n, app).tap()
            assertOpened(n, app, when)
            back(app)
        }

        reveal(cell(2, app), app)
        cell(2, app).tap()
        assertOpened(2, app, "端から払って戻る前")
        let closed = edgeSwipe(app, "1回目")
        if !closed { compareEdgeSwipes(app) }
        XCTAssertTrue(closed, "端から払っても戻らない")
        cell(1, app).tap()
        assertOpened(1, app, "端から払って戻ったあと")
        back(app)

        let last = cell(55, app)
        reveal(last, app)
        last.tap()
        assertOpened(55, app, "深く送ったあと")
        back(app)
        XCTAssertTrue(last.isHittable, "戻ったら格子の位置が変わった")
    }

    /// 測るだけ: 札を払って行って戻ったあと、写真が指で開くか
    func testProbeSwipeBackThenOpen() {
        for probe in [0, 1, 2] {
            let app = launchMyPage(["-JPProbePager", "\(probe)"])
            reveal(cell(1, app), app)
            app.swipeLeft()
            _ = waitUntilStill(cell(1, app), timeout: 3)
            print("[tabTouch] mypage probe=\(probe) away hittable=\(cell(1, app).exists && cell(1, app).isHittable)")
            app.swipeRight()
            let photo = cell(1, app)
            _ = waitUntilStill(photo)
            print("[tabTouch] mypage probe=\(probe) back hittable=\(photo.isHittable) frame=\(photo.frame)")
            coordinate(CGPoint(x: photo.frame.midX, y: photo.frame.midY), in: app).tap()
            print("[tabTouch] mypage probe=\(probe) tap opened=\(app.buttons["photo.menu"].firstMatch.waitForExistence(timeout: 6))")
            app.terminate()
        }
    }

    /// 押した指が左へ少しずれても開く（札の横の払いに取られない）
    func testOpensWhenFingerDriftsSideways() {
        let app = launchMyPage()
        let photo = cell(1, app)
        reveal(photo, app)
        let center = CGPoint(x: photo.frame.midX, y: photo.frame.midY)
        coordinate(center, in: app)
            .press(forDuration: 0.05, thenDragTo: coordinate(CGPoint(x: center.x - 14, y: center.y), in: app),
                   withVelocity: .slow, thenHoldForDuration: 0)
        assertOpened(1, app, "14pt 左へずれた押し")
    }

    /// 右上のしおりの「保存」に並ぶ写真も開く。戻ったあと、投稿の写真も開く
    func testOpensFromSavedAndBackToPosts() {
        let app = launchMyPage()
        reveal(cell(1, app), app)
        cell(1, app).tap()
        assertOpened(1, app, "はじめの1枚")
        let save = app.buttons["photo.save"].firstMatch
        reveal(save, app)
        save.tap()
        XCTAssertTrue(waitForPredicate(save, "selected == true"), "保存できない")
        back(app)

        let bookmark = app.buttons["mypage.savedButton"].firstMatch
        var swipes = 0
        while !bookmark.isHittable, swipes < 6 {
            app.swipeDown()
            swipes += 1
        }
        XCTAssertTrue(waitUntilStill(bookmark, hittable: true), "右上のしおりを押せない")
        bookmark.tap()
        let saved = cell(1, app, id: "mypage.saved.photo")
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "「保存」に写真が出ない")
        reveal(saved, app)
        saved.tap()
        assertOpened(1, app, "「保存」の写真")
        back(app)
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "戻ったら「保存」の画面でない")

        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(waitUntilGone(app.buttons["saved.tab.photos"].firstMatch), "「保存」が閉じない")
        reveal(cell(2, app), app)
        cell(2, app).tap()
        assertOpened(2, app, "「保存」から戻ったあと")
    }
}
