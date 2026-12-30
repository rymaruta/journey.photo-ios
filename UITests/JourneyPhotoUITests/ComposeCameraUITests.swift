import XCTest

/// 写真を重ねて撮るカメラで撮って、写真に残す。
///
/// シミュレータにはカメラが無いので、同梱の絵が撮れる見本に替えて開く（`-JPPreviewComposeCamera`・Debug のみ。
/// 写真アプリには保存しない）
final class ComposeCameraUITests: JPUITestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    private static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 撮る画面を開く。「投稿」の一覧の「構図」のマスはカメラの無い端末では並ばないので、カメラが無くても開ける
    /// 設定の「構図一覧」→ 三分割 →「この構図で撮る」から入る（撮る画面も「投稿する」までの流れも同じ部品）
    private func openCamera(_ app: XCUIApplication, _ tabBar: XCUIElement) {
        tabBar.buttons.element(boundBy: 4).tap()
        let gear = app.buttons["設定"].firstMatch
        XCTAssertTrue(waitForPredicate(gear, "exists == true AND isHittable == true"), "マイページの設定を押せない")
        gear.tap()
        let catalog = app.buttons["settings.compositionCatalog"].firstMatch
        XCTAssertTrue(catalog.waitForExistence(timeout: 10), "設定に構図一覧の行が無い")
        let bottom = app.windows.firstMatch.frame.maxY - 80
        for _ in 0..<8 where !catalog.isHittable || catalog.frame.maxY > bottom { app.swipeUp(velocity: .slow) }
        waitUntilStill(catalog)
        catalog.tap()
        let thirds = app.buttons["composition.catalog.thirds"].firstMatch
        XCTAssertTrue(waitForPredicate(thirds, "exists == true AND isHittable == true"), "構図一覧に三分割が無い")
        thirds.tap()
        let shootButton = app.buttons["composition.explanation.shoot"].firstMatch
        XCTAssertTrue(waitForPredicate(shootButton, "exists == true AND isHittable == true"), "「この構図で撮る」が無い")
        shootButton.tap()
    }

    /// 見本のカメラで起動し、撮る画面を開く
    private func launchCamera(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewComposeCamera", "YES"] + extra
        logMainStalls(app, "composeCamera")
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 25) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "下のタブが出ない")
        openCamera(app, tabBar)
        return app
    }

    /// **写真への保存を断られていたら、消えない知らせから設定を開け、許可して戻ると押し直さずに保存する**
    /// （2026-12-26・`PhotoSaveCenter`）。許可は見本（`-JPPreviewPhotoSave allowedLater`・はじめは断られ、戻ったら許可されている）。
    /// 前は文が4秒で消えるだけだった
    func testDeniedSaveOffersSettingsAndSavesOnReturn() {
        let app = launchCamera(["-JPPreviewPhotoSave", "allowedLater"])
        let shutter = app.buttons["composeGuide.shutter"].firstMatch
        XCTAssertTrue(waitForPredicate(shutter, "exists == true AND isEnabled == true AND isHittable == true"), "シャッターを押せない")
        shutter.tap()
        let settings = app.buttons["photoSave.settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "断られたのに「設定を開く」が無い")
        XCTAssertGreaterThanOrEqual(settings.frame.height, 44, "「設定を開く」の当たりが 44pt 未満")
        shoot(app, "写真に保存できない（構図のカメラ）")
        // 前の文は4秒で消えた
        XCTAssertFalse(settings.waitForNonExistence(timeout: 6), "読んでいる間に消えた")
        XCTAssertTrue(shutter.isHittable, "知らせがシャッターに重なる")
        // 知らせを出したまま、もう1枚
        XCTAssertTrue(waitForPredicate(shutter, "isEnabled == true"), "続けて押せない")
        shutter.tap()
        XCTAssertTrue(waitForPredicate(shutter, "isEnabled == true"), "2枚目を撮り終えない")
        XCTAssertTrue(waitForPredicate(settings, "exists == true AND isHittable == true"), "2枚目で知らせが消えた")
        settings.tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(system.wait(for: .runningForeground, timeout: 15), "設定が開かない")
        app.activate()
        XCTAssertTrue(app.staticTexts["2件を写真に保存しました"].firstMatch.waitForExistence(timeout: 10), "許可して戻っても、撮った2枚を保存しない")
        shoot(app, "写真に保存できない（許可して戻った）")
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5))
        system.terminate()
    }

    /// 押し続けても1枚だけ撮れ、「投稿」に進める（続けて撮る画面は 2026-12-30 にやめた）
    func testHoldingTheShutterTakesOnePhoto() {
        let app = launchCamera()
        let shutter = app.buttons["composeGuide.shutter"].firstMatch
        XCTAssertTrue(waitForPredicate(shutter, "exists == true AND isEnabled == true AND isHittable == true"), "シャッターを押せない")
        shutter.press(forDuration: 1)
        let post = app.buttons["composeGuide.post"].firstMatch
        XCTAssertTrue(waitForPredicate(post, "exists == true AND isHittable == true"), "撮ったのに「投稿」が出ない")
        XCTAssertEqual(post.label, "撮った写真を投稿する")
        XCTAssertTrue(waitForPredicate(shutter, "isEnabled == true"), "次の1枚を撮れない")
        shoot(app, "写真を重ねて撮る（1枚撮った）")
    }
}
