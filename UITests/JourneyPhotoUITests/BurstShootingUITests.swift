import XCTest

/// **続けて撮って、いい1枚を選ぶ**（2026-12-22・板 Tz3New、Tz3New2）。
///
/// シミュレータにはカメラが無いので、「構図を重ねて撮る」のカメラを同梱の絵が撮れる見本に替えて開く
/// （`-JPPreviewBurst`・Debug のみ。写真アプリには保存しない）。ふつうに押すと1枚、押し続けると選ぶ画面、
/// 残した枚数が「投稿」に出る、までを本物の指の流れで確かめる
final class BurstShootingUITests: JPUITestCase {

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
        app.launchArguments += ["-JPPreviewBurst", "YES", "-composeGuide.burstHintShown", "NO"] + extra
        logMainStalls(app, "burst")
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

    func testHoldingTheShutterOpensTheChooserAndKeepsThePickedShots() {
        let app = launchCamera()

        // 押し続けられることを一度だけ伝える
        let shutter = app.buttons["composeGuide.shutter"].firstMatch
        XCTAssertTrue(waitForPredicate(shutter, "exists == true AND isEnabled == true AND isHittable == true"), "シャッターを押せない")
        let hint = app.descendants(matching: .any)["composeGuide.hint"].firstMatch
        XCTAssertTrue(waitForPredicate(hint, "label CONTAINS %@", ["押し続ける"], timeout: 5), "押し続けられることを伝えていない")
        shoot(app, "続けて撮る1（一度だけの案内）")

        // ふつうに押すと、今までどおり1枚だけ
        shutter.tap()
        let post = app.buttons["composeGuide.post"].firstMatch
        XCTAssertTrue(post.waitForExistence(timeout: 10), "1回押したのに「投稿」が出ない")
        XCTAssertEqual(post.label, "撮った写真を投稿する")
        let keep = app.buttons["burst.keep"].firstMatch
        XCTAssertFalse(keep.exists, "1回押しただけで選ぶ画面が出た")

        // 押し続けて離すと、選ぶ画面
        XCTAssertTrue(waitForPredicate(shutter, "isEnabled == true"), "続けて押せない")
        shutter.press(forDuration: 2)
        XCTAssertTrue(waitForPredicate(keep, "exists == true AND isHittable == true"), "押し続けて離したのに選ぶ画面が出ない")
        XCTAssertEqual(keep.label, "1枚を残す", "はじめに選んであるのは1枚")
        let thumbs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "burst.thumb."))
        XCTAssertGreaterThanOrEqual(thumbs.count, 2, "撮れた写真が並んでいない")
        let caption = app.descendants(matching: .any)["burst.caption"].firstMatch
        waitForPredicate(caption, "label CONTAINS %@", ["選んであります"], timeout: 10)
        shoot(app, "続けて撮る2（選ぶ画面）")

        // 残していない1枚を押すと足され、もう一度押すと外れる
        let extra = thumbs.matching(NSPredicate(format: "value == %@", "残さない")).firstMatch
        XCTAssertTrue(extra.exists, "残していない写真が無い")
        let picked = app.buttons[extra.identifier].firstMatch
        picked.tap()
        XCTAssertTrue(waitForPredicate(keep, "label == %@", ["2枚を残す"], timeout: 5), "押しても足されない: \(keep.label)")
        picked.tap()
        XCTAssertTrue(waitForPredicate(keep, "label == %@", ["1枚を残す"], timeout: 5), "もう一度押しても外れない: \(keep.label)")
        picked.tap()

        // 閉じようとすると、残していない写真が消えることを聞く
        app.buttons["burst.close"].firstMatch.tap()
        let closing = app.buttons["保存せずに閉じる"].firstMatch
        XCTAssertTrue(closing.waitForExistence(timeout: 5), "聞かずに閉じた")
        shoot(app, "続けて撮る3（閉じる前に聞く）")
        XCTAssertTrue(dismissOverlay(closing, in: app), "確かめを閉じられない")
        XCTAssertTrue(waitForPredicate(keep, "exists == true AND isHittable == true"), "選ぶ画面に戻らない")
        XCTAssertEqual(keep.label, "2枚を残す", "確かめを閉じたら選びが消えた")

        // 残すと、2枚が「投稿」に進める
        keep.tap()
        XCTAssertTrue(waitForPredicate(post, "label == %@", ["撮った写真2枚を投稿する"]), "残した2枚を投稿に進められない")
        shoot(app, "続けて撮る4（2枚を残した）")
    }
}
