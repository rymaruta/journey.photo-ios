import XCTest

/// **ホームの発見フィード**（頁31・2026-12-16）。「フィード | 一覧」の切り替えで、全画面の写真を縦にめくる。
///
/// 確かめること: (1) フィードで開くと写真のページ（無ければ空の状態）が出る (2) 上へ払うと次の写真へ進む
/// (3) 長押しでメニューが出る (4)「一覧」に切り替えると今までのホームに戻り、「フィード」でまた戻る。
/// 公開の写真を読むので、ページが1枚も出ない回（通信の都合）は絵だけ撮って抜ける
final class DiscoverFeedUITests: JPUITestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    /// 巡回（`ScreenshotTests`）と同じ、鍵を持たないログインの利用者
    private static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launchOnFeed() -> XCUIApplication {
        let app = XCUIApplication.jp()
        // `jp()` は既定で一覧を渡す。この試験だけフィードに替える（同じ鍵を2回渡さない）
        if let index = app.launchArguments.firstIndex(of: "-JPHomeSide"), index + 1 < app.launchArguments.count {
            app.launchArguments[index + 1] = "feed"
        }
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        return app
    }

    func testDiscoverFeedPagesAndSwitchesBackToList() {
        let app = launchOnFeed()
        let feedTab = app.buttons["home.side.feed"].firstMatch
        XCTAssertTrue(feedTab.waitForExistence(timeout: 30), "ホームの上に「フィード | 一覧」が出ていない")
        XCTAssertTrue(feedTab.isSelected, "フィードで開いていない")

        let page = app.descendants(matching: .any)["discover.page"].firstMatch
        let empty = app.descendants(matching: .any)["discover.empty"].firstMatch
        let landed = page.waitForExistence(timeout: 30) || empty.exists
        shoot(app, "31-発見フィード（開いたところ）")
        XCTAssertTrue(landed, "写真のページも空の状態も出ていない")
        guard page.exists else { return }

        // (1') 1枚が切り替えとタブバーの間にちょうど収まる
        let feed = app.descendants(matching: .any)["discover.feed"].firstMatch
        let top = assertOnePageFills(app, when: "開いたところ")

        // (2) 上へ払うと次の写真へ（ページの読み上げの名前が替わる）
        let firstLabel = page.label
        feed.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        // めくったあとも、前後の写真が少しも見えない（めくる幅と1枚の高さがずれていない）
        let topAfter = assertOnePageFills(app, when: "1枚めくった")
        if let top, let topAfter {
            XCTAssertEqual(topAfter, top, accuracy: 1, "1枚めくった: 写真の上端が開いたところからずれている")
        }
        let nextPage = app.descendants(matching: .any).matching(identifier: "discover.page")
            .allElementsBoundByIndex.first { $0.isHittable }
        shoot(app, "31-発見フィード（1枚めくった）")
        if let nextPage {
            XCTAssertNotEqual(nextPage.label, firstLabel, "上へ払っても次の写真に進んでいない")
        }

        // (3) 長押しでメニュー
        (nextPage ?? page).press(forDuration: 1.2)
        let detail = app.buttons["写真の詳細とコメント"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "長押しのメニューが出ていない")
        shoot(app, "31-発見フィード（長押しのメニュー）")
        // 閉じる（メニューの外を押す）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        Thread.sleep(forTimeInterval: 0.5)

        // (4) 一覧へ → フィードへ
        let listTab = app.buttons["home.side.list"].firstMatch
        XCTAssertTrue(listTab.waitForExistence(timeout: 5))
        listTab.tap()
        XCTAssertTrue(listTab.waitForSelected(timeout: 5), "「一覧」を押しても切り替わらない")
        shoot(app, "31-ホームの一覧")
        app.buttons["home.side.feed"].firstMatch.tap()
        XCTAssertTrue(app.buttons["home.side.feed"].firstMatch.waitForSelected(timeout: 5),
                      "「フィード」に戻らない")
    }
}

private extension DiscoverFeedUITests {
    /// 切り替えの下からタブバーの上まで（見えている所）にかかるページは1枚だけで、その1枚の下端はタブバーの上端。
    /// ScrollView の枠はタブバーの裏まで広がる（OS の作り）ので、枠ではなく見えている所で測る。上端を返す
    @discardableResult
    func assertOnePageFills(_ app: XCUIApplication, when: String,
                            file: StaticString = #filePath, line: UInt = #line) -> CGFloat? {
        let toggle = app.buttons["home.side.feed"].firstMatch.frame
        let tabBar = app.tabBars.firstMatch
        let bottom = tabBar.exists ? tabBar.frame.minY : app.frame.maxY
        let visible = CGRect(x: 0, y: toggle.maxY, width: app.frame.width, height: max(bottom - toggle.maxY, 0))
        // 写真のページと、新しい写真が尽きたところのページ
        let pages = NSPredicate(format: "identifier IN %@", ["discover.page", "discover.end"])
        let seen = app.descendants(matching: .any).matching(pages).allElementsBoundByIndex
            .map(\.frame).filter { $0.intersection(visible).height > 1 }
        XCTAssertEqual(seen.count, 1, "\(when): 見えている所にページが \(seen.count) 枚かかっている（前後の写真が覗いている）",
                       file: file, line: line)
        guard let only = seen.first else { return nil }
        XCTAssertGreaterThanOrEqual(only.minY, toggle.maxY - 1, "\(when): 写真が切り替えに重なっている", file: file, line: line)
        if tabBar.exists {
            XCTAssertEqual(only.maxY, bottom, accuracy: 1,
                           "\(when): 写真の下端がタブバーの上端と違う（\(only.maxY) と \(bottom)）", file: file, line: line)
        }
        return only.minY
    }
}

private extension XCUIElement {
    func waitForSelected(timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if exists && isSelected { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < end
        return exists && isSelected
    }
}
