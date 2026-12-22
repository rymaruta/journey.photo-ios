import XCTest

/// **ストーリー作成で文字を書く入口**（#404・2026-10-29、2026-12-22 に「文字」1つにまとめた）。
///
/// (1) 書いていない欄が写真の上に見えない (2) 写真の何も無い所を押すと、そのまま打つ画面が開く
/// (3) 書いて「完了」すると文字が残り、もう一度写真を押してもキーボードが出ない
/// (4) 右の「文字」は選ばせずに打つ画面を開き、「キャンセル」で何も残らない、を確かめる。
///
/// 見本の写真と曲（`-JPPreviewStorySong`・通信しない）で開く。**作る画面まで行けなかった回は落とさない**
/// （巡回の `testCapturesStorySongStickerStyles` と同じ抜け方）。開けた後の (1)〜(4) が見張り
final class StoryCaptionTests: JPUITestCase {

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

    /// 欄が見えているか（在って、高さが 1pt を超える）
    private static func isShown(_ element: XCUIElement) -> Bool {
        element.exists && element.frame.height > 1
    }

    private static func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < end
        return condition()
    }

    func testTappingThePhotoOrTheTextButtonStartsWriting() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewStorySong", "YES", "-story.songSticker.style", "glass"]
        // 入口の案内は出さない（押す所に被らないように）
        app.launchArguments += ["-story.captionHintShown", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return }
        tabBar.buttons.element(boundBy: 2).tap()
        let toStory = app.buttons["post.choice.story"].firstMatch
        guard toStory.waitForExistence(timeout: 5), toStory.isHittable else { return }
        toStory.tap()
        // 写真と曲の札が出たら、作る画面が描けている
        let sticker = app.descendants(matching: .any)["story.songSticker"].firstMatch
        guard sticker.waitForExistence(timeout: 20) else {
            shoot(app, "文字（作る画面が開けない）")
            return
        }
        Thread.sleep(forTimeInterval: 1)

        // (1) 空で打っていない欄は見えない
        let caption = app.descendants(matching: .any)["story.caption"].firstMatch
        shoot(app, "文字1（空の欄が見えない）")
        // 空の欄は画面の中に残して高さ0で隠す。
        // XCUI は高さ0の欄も「押せる」と答える（PR #405 の初回。画面写真では消えていた）ので、高さで見る
        XCTAssertFalse(Self.isShown(caption), "空の欄が写真の上に残っている")

        // (2) 写真の何も無い所（上の ✕ より下、真ん中の曲の札より上）を押すと、すぐ打つ画面が開く
        let done = app.buttons["story.typing.done"].firstMatch
        let photoTop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        photoTop.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5), "写真を押しても打つ画面が開かない")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "打つ画面が開いたのにキーボードが出ない")
        // 写真が1枚なので「すべてに入れる」は出ない
        XCTAssertFalse(app.buttons["story.typing.allShots"].exists)
        shoot(app, "文字2（写真を押して打つ画面）")

        // (3) 書いて「完了」→ 文字が残り、もう一度写真を押しても打つ画面は開かない
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard field.waitForExistence(timeout: 8) else {
            shoot(app, "文字（欄にピントが来ない）")
            XCTFail("打つ画面の欄にピントが来ない")
            return
        }
        app.typeText("Morning")
        done.tap()
        XCTAssertTrue(Self.waitUntil(timeout: 6) { !app.keyboards.firstMatch.exists && !done.exists }, "「完了」で閉じない")
        shoot(app, "文字3（置いた）")
        Thread.sleep(forTimeInterval: 0.5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.2)).tap()
        XCTAssertFalse(done.waitForExistence(timeout: 2), "もう文字があるのに、写真を触るたびに打つ画面が開く")

        // (4) 右の「文字」→ すぐ打つ画面。「キャンセル」で閉じる
        let rail = app.buttons["story.rail.text"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: 5))
        rail.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5), "「文字」を押してもすぐ書けない")
        app.buttons["story.typing.cancel"].firstMatch.tap()
        XCTAssertTrue(Self.waitUntil(timeout: 6) { !done.exists }, "「キャンセル」で閉じない")
    }
}
