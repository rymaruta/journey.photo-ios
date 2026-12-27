import XCTest

/// **ホームの発見フィード**（頁31・2026-12-16）。「一覧 | フィード」の切り替えで、全画面の写真を縦にめくる。
///
/// 確かめること: (1) フィードで開くと写真のページ（無ければ空の状態）が出る (2) 上へ払うと次の写真へ進む
/// (2') 題の行を押すと写真のページが開き、戻ると同じ写真 (3) 長押しでメニューが出る (4)「一覧」に切り替えると今までのホームに戻り、「フィード」でまた戻る。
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
        // 見えている写真の形（縦か横）と文字の段の左右の端、題の行の中心を、見えない要素 `discover.probe` に出す
        app.launchArguments += ["-JPDiscoverProbe", "YES"]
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
        XCTAssertTrue(feedTab.waitForExistence(timeout: 30), "ホームの上に「一覧 | フィード」が出ていない")
        XCTAssertTrue(feedTab.isSelected, "フィードで開いていない")
        // 並びは左に「一覧」、右に「フィード」（2026-12-16 owner「一覧が左、フィードは右」）
        let listTab = app.buttons["home.side.list"].firstMatch
        XCTAssertLessThanOrEqual(listTab.frame.maxX, feedTab.frame.minX + 1, "「一覧」が「フィード」の左にない")

        let page = app.descendants(matching: .any)["discover.page"].firstMatch
        let empty = app.descendants(matching: .any)["discover.empty"].firstMatch
        let landed = page.waitForExistence(timeout: 30) || empty.exists
        shoot(app, "31-発見フィード（開いたところ）")
        XCTAssertTrue(landed, "写真のページも空の状態も出ていない")
        guard page.exists else { return }

        // (1') 1枚が切り替えとタブバーの間にちょうど収まり、文字は左右とも画面の余白の内側。
        // 縦の写真と横の写真の両方で確かめるまで、めくりながら測る（2026-12-16 の 1.5.14、1.5.15 の実機の不具合）
        let feed = app.descendants(matching: .any)["discover.feed"].firstMatch
        let firstLabel = page.label
        guard let top = assertOnePageFills(app, when: "開いたところ") else { return }
        var shapes = Set<String>()
        assertTextInsideMargins(app, when: "開いたところ", shapes: &shapes)
        // 右の列のボタンは控えめな大きさで、押せる高さ 44 は保つ（2026-12-16 owner「ボタンもなんか大きすぎる」）
        for id in ["discover.wish", "discover.place", "discover.share"] {
            let button = app.buttons[id].firstMatch
            guard button.exists else { continue }
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(id) の押せる高さが 44 より低い")
            XCTAssertLessThanOrEqual(button.frame.width, 53, "\(id) が前の大きさのまま（幅 \(button.frame.width)）")
        }

        // (2) 上へ払うと次の写真へ（ページの読み上げの名前が替わる）
        var swipes = 0
        repeat {
            feed.swipeUp()
            swipes += 1
            Thread.sleep(forTimeInterval: 1)
            let when = "\(swipes)枚めくった"
            // めくったあとも、前後の写真が少しも見えない（めくる幅と1枚の高さがずれていない）
            if let topAfter = assertOnePageFills(app, when: when) {
                XCTAssertEqual(topAfter, top, accuracy: 1, "\(when): 写真の上端が開いたところからずれている")
            }
            assertTextInsideMargins(app, when: when, shapes: &shapes)
        } while swipes < 3 || (shapes.count < 2 && swipes < 14)
        print("発見フィードで測った写真の形: \(shapes.sorted().joined(separator: ", "))（\(swipes)枚めくった）")
        XCTAssertTrue(shapes.contains("portrait"), "縦の写真に当たらず、縦の写真の文字の位置を確かめられていない")
        XCTAssertTrue(shapes.contains("landscape"), "横の写真に当たらず、横の写真の文字の位置を確かめられていない")
        var nextPage = visiblePage(app)
        shoot(app, "31-発見フィード（1枚めくった）")
        if let nextPage {
            XCTAssertNotEqual(nextPage.label, firstLabel, "上へ払っても次の写真に進んでいない")
        }

        // (2') 題の行を押すと写真のページが開く。戻ると、見ていた写真のまま
        if let title = titleRowCenter(app) {
            let label = (nextPage ?? page).label
            app.coordinate(withNormalizedOffset: .zero).withOffset(title).tap() // ui-ratchet:allow 画面の左上を原点にして、測った題の行の中心を押す
            XCTAssertTrue(app.buttons["photo.like"].firstMatch.waitForExistence(timeout: 10),
                          "題の行を押しても写真のページが開かない")
            shoot(app, "31-発見フィード（題を押した先）")
            app.navigationBars.buttons["BackButton"].firstMatch.tap()
            XCTAssertTrue(pollUntil(timeout: 10, what: "写真のページから戻る") { visiblePage(app)?.label == label },
                          "戻ったら、見ていた写真と違う")
            nextPage = visiblePage(app)
        } else {
            XCTAssertNil(nextPage, "写真のページなのに題の行が出ていない")
        }

        // (3) 長押しでメニュー
        (nextPage ?? page).press(forDuration: 1.2)
        let detail = app.buttons["写真の詳細とコメント"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "長押しのメニューが出ていない")
        shoot(app, "31-発見フィード（長押しのメニュー）")
        // 閉じる（メニューの外を押す）。小さい iPhone（SE）は、メニューと写真の見本が画面の上まで来て
        // 1回目の押す所が見本に当たることがあるので、消えるまで外の別の所を押し直す（2026-12-16 の SE の回）
        for point in [CGVector(dx: 0.5, dy: 0.04), CGVector(dx: 0.06, dy: 0.5), CGVector(dx: 0.5, dy: 0.97)] {
            app.coordinate(withNormalizedOffset: point).tap()
            if detail.waitForNonExistence(timeout: 3) { break }
        }
        XCTAssertFalse(detail.exists, "長押しのメニューが閉じない")
        Thread.sleep(forTimeInterval: 0.5)

        // (4) 一覧へ → フィードへ
        XCTAssertTrue(listTab.waitForExistence(timeout: 5))
        XCTAssertTrue(listTab.isHittable, "「一覧」が押せる状態にない")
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

    /// 見えている写真のページ（ほかの頁や画面の裏にあるものは数えない）
    func visiblePage(_ app: XCUIApplication) -> XCUIElement? {
        app.descendants(matching: .any).matching(identifier: "discover.page")
            .allElementsBoundByIndex.first { $0.isHittable }
    }

    /// 見えている写真の題の行の中心（画面の座標）。写真のページでなければ nil
    func titleRowCenter(_ app: XCUIApplication) -> CGVector? {
        let value = app.descendants(matching: .any)["discover.probe"].firstMatch.value as? String ?? ""
        let numbers = value.split(separator: " ").suffix(2).compactMap { Double($0) }
        guard numbers.count == 2, let x = numbers.first, let y = numbers.last else { return nil }
        return CGVector(dx: x, dy: y)
    }

    /// 見えている写真の、場所名の段の左端と右の列の右端が、画面の左右の余白（16pt）の内側か。写真の形を `shapes` に足す
    func assertTextInsideMargins(_ app: XCUIApplication, when: String, shapes: inout Set<String>,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let probe = app.descendants(matching: .any)["discover.probe"].firstMatch
        guard probe.waitForExistence(timeout: 3), let value = probe.value as? String else {
            XCTFail("\(when): 測りの要素が無い", file: file, line: line)
            return
        }
        let parts = value.split(separator: " ").map(String.init)
        // 新しい写真が尽きたところのページ（文字の段が無い）は数えない
        guard parts.count == 5, let left = Double(parts[1]), let right = Double(parts[2]) else { return }
        shapes.insert(parts[0])
        let width = Double(app.frame.width)
        XCTAssertGreaterThanOrEqual(left, 16 - 1, "\(when)（\(parts[0])）: 場所名が左の余白の外に出ている（左端 \(left)）",
                                    file: file, line: line)
        XCTAssertLessThanOrEqual(right, width - 16 + 1,
                                 "\(when)（\(parts[0])）: 右の列が右の余白の外に出ている（右端 \(right)、画面の幅 \(width)）",
                                 file: file, line: line)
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
