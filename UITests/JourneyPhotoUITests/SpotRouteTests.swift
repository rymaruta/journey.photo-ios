import XCTest

/// **経路の画面**（2026-12-23）。観光スポットの地図の「経路」から開き、車、電車、現在地なし、圏外の形を撮る。
/// 時間と道すじは Debug の見本（`SpotRouteFixture`）で、地図の係にも位置の許可の窓にも触らない
final class SpotRouteTests: JPUITestCase {

    func testRouteScreen() {
        // 車（近くないので初めから選ばれている）→ 電車に替える → 閉じる
        let app = open("car")
        let car = app.buttons["spotRoute.mode.automobile"].firstMatch, train = app.buttons["spotRoute.mode.transit"].firstMatch
        XCTAssertTrue(car.waitForExistence(timeout: 10), "手段の札が無い")
        XCTAssertTrue(car.isSelected, "車が選ばれていない")
        XCTAssertTrue(app.buttons["Apple のマップで案内を始める"].firstMatch.isHittable, "案内のボタンが画面の外")
        shoot(app, "車")
        train.tap()
        XCTAssertTrue(waitForPredicate(train, "isSelected == true", timeout: 5), "電車に替わらない")
        XCTAssertTrue(app.buttons["Apple のマップで乗り換えを見る"].firstMatch.exists, "電車のボタンの言葉が違う")
        shoot(app, "電車")
        let close = app.buttons["spotRoute.close"].firstMatch
        close.tap()
        XCTAssertTrue(waitUntilGone(close), "閉じない")

        for (kind, name) in [("nolocation", "現在地を使っていない"), ("offline", "圏外")] {
            let app = open(kind)
            XCTAssertTrue(app.buttons["spotRoute.maps"].firstMatch.waitForExistence(timeout: 10), "\(name): 「Apple のマップで開く」が無い")
            XCTAssertEqual(app.buttons["spotRoute.useLocation"].firstMatch.exists, kind == "nolocation", name)
            shoot(app, name)
        }
    }

    private func open(_ kind: String) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "-JPSpotRouteFixture", kind]
        app.launch()
        let entry = app.buttons["spot.official.mapScreen.directions"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "観光スポットの地図の「経路」が無い")
        entry.tap()
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        // 画面が下から上がり終わり、下のボタンの枠が止まるまで。地図の絵（通信で届く）は、出たことを外から知る口が無いので待たない
        let maps = app.buttons["spotRoute.maps"].firstMatch
        XCTAssertTrue(waitUntilStill(maps), "\(name): 下のボタンの枠が止まらない")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "87-経路の画面（\(name)）"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
