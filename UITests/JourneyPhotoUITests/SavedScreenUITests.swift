import XCTest

/// マイページの右上のしおり → 「保存」の画面（2026-12-31 owner）。見本（`-JPStoreDemo`）の利用者に、行きたい場所を2か所持たせる
final class SavedScreenUITests: JPUITestCase {

    private static let userId = "5d0e5d0e-0000-4000-8000-000000000001"

    override func setUp() {
        continueAfterFailure = false
    }

    private func openSaved(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPStoreDemo", "YES", "-JPPreviewDisplayName", "わたしの旅"]
        app.launchArguments += ["-foundingGift.done.\(Self.userId)", "YES", "-JPPreviewMyPhotos", "20"]
        app.launchArguments += ["-journey-photo-wishlist:\(Self.userId)", "(\"SPOT-fushimi-inari-taisha\",\"SPOT-kinkakuji\")"]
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
        let bookmark = app.buttons["mypage.savedButton"].firstMatch
        XCTAssertTrue(waitUntilStill(bookmark, hittable: true), "右上のしおりを押せない")
        XCTAssertGreaterThanOrEqual(bookmark.frame.height, 44 - 0.01, "しおりが 44pt 未満")
        XCTAssertLessThanOrEqual(bookmark.frame.maxX, app.buttons["設定"].firstMatch.frame.minX, "しおりが設定の左に無い")
        shoot(app, "14s-マイページ（右上のしおり）\(extra.isEmpty ? "" : "、大きい字")")
        bookmark.tap()
        XCTAssertTrue(app.buttons["saved.tab.photos"].firstMatch.waitForExistence(timeout: 10), "「保存」の画面が開かない")
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func flag(_ name: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons["\(name)を行きたい場所から外す"].firstMatch
    }

    /// 測るだけ: 払って替えたあと「旅行プランに入れる」が押せない所と原因の候補
    func testProbeTripA() { probeTrip([(0, true), (3, true), (4, true)]) }
    func testProbeTripB() { probeTrip([(5, true), (6, true), (7, true)]) }
    func testProbeTripC() { probeTrip([(0, false), (0, true)]) }

    private func probeTrip(_ cases: [(Int, Bool)]) {
        for (probe, swipes) in cases {
            let app = openSaved(["-JPProbePager", "\(probe)"])
            let places = app.buttons["saved.tab.places"].firstMatch
            if swipes { app.swipeLeft() } else { places.tap() }
            _ = waitForPredicate(places, "selected == true")
            _ = flag("伏見稲荷大社", app).waitForExistence(timeout: 15)
            let trip = app.buttons[probe == 5 ? "probe.plain" : "mypage.wishlistTrip"].firstMatch
            _ = waitUntilStill(trip)
            let f = trip.frame
            let next = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["tripAdd.new", "tripCreate.toDraft"])).firstMatch
            print("[tripTouch] probe=\(probe) swipe=\(swipes) hittable=\(trip.isHittable) frame=\(f)")
            for (dx, dy) in [(0.5, 0.5), (0.05, 0.5), (0.95, 0.5), (0.5, 0.1), (0.5, 0.92)] {
                coordinate(CGPoint(x: f.minX + f.width * dx, y: f.minY + f.height * dy), in: app).tap()
                let opened = next.waitForExistence(timeout: 3)
                print("[tripTouch] probe=\(probe) swipe=\(swipes) at=\(dx),\(dy) opened=\(opened) title=\(app.navigationBars.firstMatch.identifier)")
                if opened || !trip.exists { break }
            }
            app.terminate()
        }
    }

    /// 写真 → 払って行きたい場所。「旅行プランに入れる」と「地図で見る」があり、旗で外して「元に戻す」で戻る
    func testWantToGoKeepsEverything() {
        let app = openSaved()
        XCTAssertTrue(app.buttons["mypage.likedPhotos"].firstMatch.exists, "「いいねした写真」の行が無い")
        shoot(app, "14t-保存（写真）")

        app.swipeLeft()
        let places = app.buttons["saved.tab.places"].firstMatch
        XCTAssertTrue(waitForPredicate(places, "selected == true"), "払っても「行きたい場所」に替わらない")
        let row = flag("伏見稲荷大社", app)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "行きたい場所の行が出ない")
        let trip = app.buttons["mypage.wishlistTrip"].firstMatch
        XCTAssertTrue(waitUntilStill(trip), "「旅行プランに入れる」が出ない")
        XCTAssertTrue(app.buttons["mypage.wishlistMap"].firstMatch.isHittable, "「地図で見る」を押せない")
        XCTAssertTrue(app.staticTexts["2か所"].firstMatch.exists, "場所の数が違う")
        shoot(app, "14u-保存（行きたい場所）")

        XCTAssertTrue(waitUntilStill(row, hittable: true), "旗を押せない")
        row.tap()
        XCTAssertTrue(waitUntilGone(row), "旗を押しても行が残る")
        let undo = app.buttons["元に戻す"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "「元に戻す」が出ない")
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10), "「元に戻す」で行が戻らない")
        XCTAssertTrue(flag("金閣寺", app).exists)

        // 払って替えたあとは、指で押せるのに `isHittable` が偽を返す（2026-12-31 に測った）。聞かずに、押して次の画面が出るかで見る
        XCTAssertTrue(waitUntilStill(trip))
        coordinate(CGPoint(x: trip.frame.midX, y: trip.frame.midY), in: app).tap()
        let next = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["tripAdd.new", "tripCreate.toDraft"])).firstMatch
        if !next.waitForExistence(timeout: 15) { noteWhatIsOnTop(app, tapped: trip) }
        XCTAssertTrue(next.exists, "「旅行プランに入れる」を押しても次の画面が出ない")
    }

    /// 大きい字でも、しおりから開いて2つの札を押せる
    func testOpensAtLargeText() {
        let app = openSaved(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        let places = app.buttons["saved.tab.places"].firstMatch
        XCTAssertTrue(waitUntilStill(places, hittable: true), "大きい字で「行きたい場所」の札を押せない")
        places.tap()
        XCTAssertTrue(flag("伏見稲荷大社", app).waitForExistence(timeout: 15), "行きたい場所の行が出ない")
        shoot(app, "14u-保存（行きたい場所、大きい字）")
    }
}
